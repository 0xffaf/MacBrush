import AppKit
import Carbon.HIToolbox
import Foundation
import QuartzCore

@MainActor
final class CanvasView: NSView, NSTextFieldDelegate {
    private let state: AnnotationState

    private var elements: [AnnotationElement] = []
    private var activeElement: AnnotationElement?
    private var activeToolOverride: DrawingTool?
    private var dragStartPoint: CGPoint?
    private var lastDragPoint: CGPoint?
    private var selectedElementID: UUID?
    private var hasPushedDragUndo: Bool = false

    private var undoStack: [[AnnotationElement]] = []
    private var redoStack: [[AnnotationElement]] = []
    private var clickRipples: [ClickRipple] = []
    private var cursorLocation: CGPoint?

    private var trackingAreaRef: NSTrackingArea?
    private var animationTimer: Timer?
    private var brushPreviewUntil: TimeInterval = 0
    private var inlineTextField: NSTextField?
    private var inlineTextOrigin: CGPoint = .zero
    private var inlineTextColor: BrushColor = BrushColor.presets[0]

    var onHistoryChanged: ((_ canUndo: Bool, _ canRedo: Bool) -> Void)?
    var onRequestSaveThisCanvas: ((CanvasView) -> Void)?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(frame frameRect: NSRect, state: AnnotationState) {
        self.state = state
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        animationTimer?.invalidate()
        animationTimer = nil
    }

    func invalidateTimers() {
        animationTimer?.invalidate()
        animationTimer = nil
    }

    // MARK: - Tracking Areas

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    // MARK: - Rendering

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let now = CACurrentMediaTime()

        AnnotationRenderer.drawBoardBackground(mode: state.boardMode, in: context, bounds: bounds)

        for element in elements {
            AnnotationRenderer.draw(
                element: element,
                in: context,
                now: now,
                isSelected: element.id == selectedElementID
            )
        }

        if let activeElement {
            AnnotationRenderer.draw(
                element: activeElement,
                in: context,
                now: now,
                isSelected: false
            )
        }

        if state.isSpotlightEnabled {
            AnnotationRenderer.drawSpotlight(
                at: cursorLocation,
                radius: state.spotlightRadius,
                in: context,
                bounds: bounds
            )
        }

        if state.isCursorHaloEnabled {
            AnnotationRenderer.drawCursorHalo(
                at: cursorLocation,
                color: state.activeColor,
                in: context
            )
        }

        if !clickRipples.isEmpty {
            AnnotationRenderer.drawClickRipples(clickRipples, in: context, now: now)
        }

        if state.isDrawingMode && state.activeTool == .laser && activeElement == nil, let cursorLocation {
            AnnotationRenderer.drawLaserTip(
                at: cursorLocation,
                color: state.activeColor,
                baseWidth: state.lineWidth,
                in: context
            )
        }

        if now < brushPreviewUntil, let cursorLocation {
            let remaining = brushPreviewUntil - now
            let previewAlpha = CGFloat(min(1.0, remaining / 0.25))
            AnnotationRenderer.drawBrushSizePreview(
                at: cursorLocation,
                lineWidth: state.lineWidth,
                color: state.activeColor,
                alpha: previewAlpha,
                in: context
            )
        }
    }

    func renderForSnapshot(into context: CGContext, bounds: CGRect) {
        let now = CACurrentMediaTime()
        AnnotationRenderer.drawBoardBackground(mode: state.boardMode, in: context, bounds: bounds)
        for element in elements {
            AnnotationRenderer.draw(element: element, in: context, now: now, isSelected: false)
        }
        if let activeElement {
            AnnotationRenderer.draw(element: activeElement, in: context, now: now, isSelected: false)
        }
    }

    // MARK: - Public Actions

    func undo() {
        commitInlineTextIfNeeded()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(elements)
        elements = previous
        selectedElementID = nil
        notifyHistoryChanged()
        needsDisplay = true
    }

    func redo() {
        commitInlineTextIfNeeded()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(elements)
        elements = next
        selectedElementID = nil
        notifyHistoryChanged()
        needsDisplay = true
    }

    func clearAll() {
        cancelInlineText()
        guard !elements.isEmpty || activeElement != nil else { return }
        pushUndoSnapshot()
        elements.removeAll()
        activeElement = nil
        selectedElementID = nil
        clickRipples.removeAll()
        stopAnimationTimerIfIdle()
        needsDisplay = true
    }

    func resetCursorIfNeeded() {
        if state.isDrawingMode {
            NSCursor.crosshair.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    func hasElements() -> Bool {
        !elements.isEmpty
    }

    struct CanvasSnapshot {
        let elements: [AnnotationElement]
        let undoStack: [[AnnotationElement]]
        let redoStack: [[AnnotationElement]]
    }

    func exportSnapshotState() -> CanvasSnapshot {
        CanvasSnapshot(elements: elements, undoStack: undoStack, redoStack: redoStack)
    }

    func restoreSnapshotState(_ snapshot: CanvasSnapshot) {
        elements = snapshot.elements
        undoStack = snapshot.undoStack
        redoStack = snapshot.redoStack
        if elements.contains(where: { $0.fadeDuration != nil }) {
            ensureAnimationTimer()
        }
        notifyHistoryChanged()
        needsDisplay = true
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func setGlobalCursorLocation(_ point: CGPoint?) {
        let changed = (cursorLocation != point)
        cursorLocation = point
        if changed && (state.isSpotlightEnabled || state.isCursorHaloEnabled) {
            needsDisplay = true
        }
    }

    func triggerClickRipple(at point: CGPoint) {
        guard state.isCursorHaloEnabled else { return }
        cursorLocation = point
        clickRipples.append(
            ClickRipple(
                id: UUID(),
                center: point,
                createdAt: CACurrentMediaTime(),
                color: state.activeColor
            )
        )
        ensureAnimationTimer()
        needsDisplay = true
    }

    func commitPendingInlineText() {
        commitInlineTextIfNeeded()
    }

    private func nextStepNumber(for color: BrushColor) -> Int {
        let maxExisting = elements.compactMap { element -> Int? in
            guard case .stepBadge(_, let number) = element.kind,
                  element.color.id == color.id else {
                return nil
            }
            return number
        }.max() ?? 0
        return maxExisting + 1
    }

    // MARK: - Mouse Events

    override func mouseMoved(with event: NSEvent) {
        cursorLocation = convert(event.locationInWindow, from: nil)
        if state.isSpotlightEnabled || state.isCursorHaloEnabled || (state.isDrawingMode && state.activeTool == .laser) {
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if state.isSpotlightEnabled || state.isCursorHaloEnabled || (state.isDrawingMode && state.activeTool == .laser) {
            cursorLocation = nil
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        cursorLocation = point

        if state.isCursorHaloEnabled {
            clickRipples.append(ClickRipple(id: UUID(), center: point, createdAt: CACurrentMediaTime(), color: state.activeColor))
            ensureAnimationTimer()
        }

        // If user clicks outside active inline text editor, commit it first.
        if inlineTextField != nil {
            commitInlineTextIfNeeded()
            return
        }

        let effectiveTool: DrawingTool = event.modifierFlags.contains(.command) ? .select : state.activeTool
        activeToolOverride = effectiveTool
        dragStartPoint = point
        lastDragPoint = point
        hasPushedDragUndo = false

        let now = CACurrentMediaTime()
        let pressure = CGFloat(event.pressure)
        let forceAutoFade = state.autoFadeEnabled || event.modifierFlags.contains(.control)
        let fadeTime: TimeInterval? = forceAutoFade ? state.autoFadeDuration : nil

        switch effectiveTool {
        case .pen:
            let strokeColor = state.resolveStrokeColor()
            let strokePoint = StrokePoint(location: point, pressure: pressure, timestamp: now)
            activeElement = AnnotationElement(
                kind: .freehand([strokePoint]),
                color: strokeColor,
                lineWidth: state.lineWidth,
                createdAt: now,
                fadeDuration: fadeTime
            )

        case .highlighter:
            let strokeColor = state.resolveStrokeColor()
            let strokePoint = StrokePoint(location: point, pressure: pressure, timestamp: now)
            activeElement = AnnotationElement(
                kind: .highlighter([strokePoint]),
                color: strokeColor,
                lineWidth: state.lineWidth,
                createdAt: now,
                fadeDuration: fadeTime
            )

        case .laser:
            let strokeColor = state.resolveStrokeColor()
            let strokePoint = StrokePoint(location: point, pressure: pressure, timestamp: now)
            activeElement = AnnotationElement(
                kind: .laser([strokePoint]),
                color: strokeColor,
                lineWidth: state.lineWidth,
                createdAt: now,
                fadeDuration: 0.72
            )
            ensureAnimationTimer()

        case .arrow:
            activeElement = AnnotationElement(
                kind: .arrow(start: point, end: point),
                color: state.resolveStrokeColor(),
                lineWidth: state.lineWidth,
                createdAt: now,
                fadeDuration: fadeTime
            )

        case .line:
            activeElement = AnnotationElement(
                kind: .line(start: point, end: point),
                color: state.resolveStrokeColor(),
                lineWidth: state.lineWidth,
                createdAt: now,
                fadeDuration: fadeTime
            )

        case .rectangle:
            let filled = event.modifierFlags.contains(.option)
            activeElement = AnnotationElement(
                kind: .rectangle(CGRect(origin: point, size: .zero)),
                color: state.resolveStrokeColor(),
                lineWidth: state.lineWidth,
                createdAt: now,
                fadeDuration: fadeTime,
                filled: filled
            )

        case .ellipse:
            let filled = event.modifierFlags.contains(.option)
            activeElement = AnnotationElement(
                kind: .ellipse(CGRect(origin: point, size: .zero)),
                color: state.resolveStrokeColor(),
                lineWidth: state.lineWidth,
                createdAt: now,
                fadeDuration: fadeTime,
                filled: filled
            )

        case .text:
            beginInlineText(at: point)

        case .stepBadge:
            if fadeTime == nil {
                pushUndoSnapshot()
            }
            let badgeColor = state.resolveStrokeColor()
            let badgeNumber = nextStepNumber(for: badgeColor)
            let badge = AnnotationElement(
                kind: .stepBadge(center: point, number: badgeNumber),
                color: badgeColor,
                lineWidth: state.lineWidth,
                createdAt: now,
                fadeDuration: fadeTime
            )
            elements.append(badge)
            if fadeTime != nil { ensureAnimationTimer() }

        case .mosaic:
            let seed = UInt64.random(in: 1...UInt64.max)
            activeElement = AnnotationElement(
                kind: .mosaic(CGRect(origin: point, size: .zero), seed: seed),
                color: state.activeColor,
                lineWidth: state.lineWidth,
                createdAt: now,
                fadeDuration: nil
            )

        case .select:
            if let hitIndex = elements.lastIndex(where: { $0.hitTest(point: point) }) {
                selectedElementID = elements[hitIndex].id
            } else {
                selectedElementID = nil
            }

        case .eraser:
            eraseAt(point: point)
        }

        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        cursorLocation = point
        let tool = activeToolOverride ?? state.activeTool
        let now = CACurrentMediaTime()
        let pressure = CGFloat(event.pressure)

        switch tool {
        case .pen:
            guard var current = activeElement, case .freehand(var pts) = current.kind else { return }
            pts.append(StrokePoint(location: point, pressure: pressure, timestamp: now))
            current.kind = .freehand(pts)
            activeElement = current

        case .highlighter:
            guard var current = activeElement, case .highlighter(var pts) = current.kind else { return }
            pts.append(StrokePoint(location: point, pressure: pressure, timestamp: now))
            current.kind = .highlighter(pts)
            activeElement = current

        case .laser:
            guard var current = activeElement, case .laser(var pts) = current.kind else { return }
            pts.append(StrokePoint(location: point, pressure: pressure, timestamp: now))
            pts.removeAll { (now - $0.timestamp) > 0.72 }
            current.kind = .laser(pts)
            current.createdAt = now
            activeElement = current

        case .arrow:
            guard var current = activeElement, let start = dragStartPoint else { return }
            let end = event.modifierFlags.contains(.shift) ? StrokeSmoother.snapLine(from: start, to: point) : point
            current.kind = .arrow(start: start, end: end)
            activeElement = current

        case .line:
            guard var current = activeElement, let start = dragStartPoint else { return }
            let end = event.modifierFlags.contains(.shift) ? StrokeSmoother.snapLine(from: start, to: point) : point
            current.kind = .line(start: start, end: end)
            activeElement = current

        case .rectangle:
            guard var current = activeElement, let start = dragStartPoint else { return }
            let rect = event.modifierFlags.contains(.shift)
                ? StrokeSmoother.snapSquareRect(from: start, to: point)
                : StrokeSmoother.normalizedRect(from: start, to: point)
            current.kind = .rectangle(rect)
            current.filled = event.modifierFlags.contains(.option)
            activeElement = current

        case .ellipse:
            guard var current = activeElement, let start = dragStartPoint else { return }
            let rect = event.modifierFlags.contains(.shift)
                ? StrokeSmoother.snapSquareRect(from: start, to: point)
                : StrokeSmoother.normalizedRect(from: start, to: point)
            current.kind = .ellipse(rect)
            current.filled = event.modifierFlags.contains(.option)
            activeElement = current

        case .mosaic:
            guard var current = activeElement,
                  case .mosaic(_, let seed) = current.kind,
                  let start = dragStartPoint else { return }
            let rect = StrokeSmoother.normalizedRect(from: start, to: point)
            current.kind = .mosaic(rect, seed: seed)
            activeElement = current

        case .select:
            guard let id = selectedElementID,
                  let last = lastDragPoint,
                  let idx = elements.firstIndex(where: { $0.id == id }) else { return }
            if !hasPushedDragUndo {
                pushUndoSnapshot()
                hasPushedDragUndo = true
            }
            let delta = CGSize(width: point.x - last.x, height: point.y - last.y)
            elements[idx].translate(by: delta)

        case .eraser:
            eraseAt(point: point)

        case .text, .stepBadge:
            break
        }

        lastDragPoint = point
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let completed = activeElement {
            let shouldKeep = shouldKeepElement(completed)
            if shouldKeep {
                if completed.fadeDuration == nil {
                    pushUndoSnapshot()
                }
                elements.append(completed)
                if completed.fadeDuration != nil {
                    ensureAnimationTimer()
                }
            }
            activeElement = nil
        }
        activeToolOverride = nil
        dragStartPoint = nil
        lastDragPoint = nil
        hasPushedDragUndo = false
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        let deltaY = event.scrollingDeltaY
        guard abs(deltaY) > 0.01 else {
            super.scrollWheel(with: event)
            return
        }

        // When Spotlight is active, plain scroll adjusts the spotlight radius
        // and Option+scroll adjusts line width.
        if state.isSpotlightEnabled && !event.modifierFlags.contains(.option) {
            let step: CGFloat = event.hasPreciseScrollingDeltas ? deltaY * 1.6 : (deltaY > 0 ? 18.0 : -18.0)
            state.spotlightRadius += step
            needsDisplay = true
            return
        }

        // Otherwise, plain mouse scroll directly adjusts brush/shape/text line width
        // with a live cursor-side preview ring (no toolbar resize/flicker).
        cursorLocation = convert(event.locationInWindow, from: nil)
        let rawStep: CGFloat = event.hasPreciseScrollingDeltas ? deltaY * 0.16 : (deltaY > 0 ? 1.5 : -1.5)
        let nextWidth = min(24.0, max(1.5, ((state.lineWidth + rawStep) * 2.0).rounded() / 2.0))
        if nextWidth != state.lineWidth {
            state.lineWidth = nextWidth
        }
        brushPreviewUntil = CACurrentMediaTime() + 0.85
        ensureAnimationTimer()
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        commitInlineTextIfNeeded()
        activeElement = nil

        let point = convert(event.locationInWindow, from: nil)
        let hitID = elements.last(where: { $0.hitTest(point: point, tolerance: 12.0) })?.id

        let menu = NSMenu(title: "MacBrush")
        menu.autoenablesItems = false

        let exitItem = NSMenuItem(title: "退出绘制（回到正常）", action: #selector(ctxExitDrawing), keyEquivalent: "")
        exitItem.target = self
        menu.addItem(exitItem)

        if let hitID {
            let deleteOneItem = NSMenuItem(title: "删除此标注", action: #selector(ctxDeleteElement(_:)), keyEquivalent: "")
            deleteOneItem.representedObject = hitID
            deleteOneItem.target = self
            menu.addItem(deleteOneItem)
        }

        menu.addItem(.separator())

        let undoItem = NSMenuItem(title: "撤销", action: #selector(ctxUndo), keyEquivalent: "")
        undoItem.target = self
        undoItem.isEnabled = !undoStack.isEmpty
        menu.addItem(undoItem)

        let redoItem = NSMenuItem(title: "重做", action: #selector(ctxRedo), keyEquivalent: "")
        redoItem.target = self
        redoItem.isEnabled = !redoStack.isEmpty
        menu.addItem(redoItem)

        let clearItem = NSMenuItem(title: "一键清空全部标注", action: #selector(ctxClearAll), keyEquivalent: "")
        clearItem.target = self
        clearItem.isEnabled = !elements.isEmpty
        menu.addItem(clearItem)

        menu.addItem(.separator())

        for tool in DrawingTool.primaryTools {
            let item = NSMenuItem(title: tool.displayName, action: #selector(ctxSelectTool(_:)), keyEquivalent: "")
            item.representedObject = tool.rawValue
            item.state = (state.activeTool == tool) ? .on : .off
            item.target = self
            menu.addItem(item)
        }

        let moreMenuItem = NSMenuItem(title: "更多工具", action: nil, keyEquivalent: "")
        let moreSubmenu = NSMenu()
        moreSubmenu.autoenablesItems = false
        for tool in DrawingTool.extraTools {
            let item = NSMenuItem(title: tool.displayName, action: #selector(ctxSelectTool(_:)), keyEquivalent: "")
            item.representedObject = tool.rawValue
            item.state = (state.activeTool == tool) ? .on : .off
            item.target = self
            moreSubmenu.addItem(item)
        }
        moreMenuItem.submenu = moreSubmenu
        menu.addItem(moreMenuItem)

        menu.addItem(.separator())

        let fadeItem = NSMenuItem(title: "自动渐隐（新笔画）", action: #selector(ctxToggleAutoFade), keyEquivalent: "")
        fadeItem.state = state.autoFadeEnabled ? .on : .off
        fadeItem.target = self
        menu.addItem(fadeItem)

        let spotItem = NSMenuItem(title: "聚光灯", action: #selector(ctxToggleSpotlight), keyEquivalent: "")
        spotItem.state = state.isSpotlightEnabled ? .on : .off
        spotItem.target = self
        menu.addItem(spotItem)

        let haloItem = NSMenuItem(title: "光标光环与波纹", action: #selector(ctxToggleHalo), keyEquivalent: "")
        haloItem.state = state.isCursorHaloEnabled ? .on : .off
        haloItem.target = self
        menu.addItem(haloItem)

        let saveItem = NSMenuItem(title: "保存标注 PNG…", action: #selector(ctxSavePNG), keyEquivalent: "")
        saveItem.target = self
        menu.addItem(saveItem)

        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func ctxExitDrawing() {
        state.setDrawingMode(false)
        state.showToast("正常状态：鼠标正常使用")
    }

    @objc private func ctxDeleteElement(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let idx = elements.firstIndex(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        elements.remove(at: idx)
        if selectedElementID == id {
            selectedElementID = nil
        }
        needsDisplay = true
    }

    @objc private func ctxUndo() {
        undo()
    }

    @objc private func ctxRedo() {
        redo()
    }

    @objc private func ctxClearAll() {
        clearAll()
    }

    @objc private func ctxSelectTool(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let tool = DrawingTool(rawValue: raw) else { return }
        state.activeTool = tool
        if tool == .select {
            state.showToast("移动标注：拖动已画图形（⌃⌥G 回到正常）")
        }
    }

    @objc private func ctxToggleAutoFade() {
        state.toggleAutoFade()
    }

    @objc private func ctxToggleSpotlight() {
        state.toggleSpotlight()
    }

    @objc private func ctxToggleHalo() {
        state.toggleCursorHalo()
    }

    @objc private func ctxSavePNG() {
        onRequestSaveThisCanvas?(self)
    }

    // MARK: - Keyboard Events

    override func keyDown(with event: NSEvent) {
        // Let active text field handle typing directly
        if inlineTextField != nil {
            super.keyDown(with: event)
            return
        }

        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if mods.contains(.command) {
            switch chars {
            case "z":
                if mods.contains(.shift) {
                    redo()
                } else {
                    undo()
                }
                return
            case "s":
                state.onSnapshotSave?()
                return
            case "c":
                if mods.contains(.shift) {
                    state.onSnapshotCopy?()
                    return
                }
            default:
                break
            }
        }

        switch Int(event.keyCode) {
        case kVK_Escape:
            if state.showShortcutsHUD {
                state.setShortcutsHUDVisible(false)
            } else if state.activeDrawer != nil {
                state.closeDrawer()
            } else {
                state.setDrawingMode(false)
            }
            return
        case kVK_Delete, kVK_ForwardDelete:
            if let id = selectedElementID, let idx = elements.firstIndex(where: { $0.id == id }) {
                pushUndoSnapshot()
                elements.remove(at: idx)
                selectedElementID = nil
                needsDisplay = true
            } else {
                clearAll()
            }
            return
        case kVK_Tab:
            state.setToolbarVisible(!state.showToolbar)
            return
        default:
            break
        }

        switch chars {
        case "f", "p": state.activeTool = .pen
        case "h": state.activeTool = .highlighter
        case "l": state.activeTool = .laser
        case "a": state.activeTool = .arrow
        case "i": state.activeTool = .line
        case "r": state.activeTool = .rectangle
        case "c", "o": state.activeTool = .ellipse
        case "t": state.activeTool = .text
        case "n": state.activeTool = .stepBadge
        case "m": state.activeTool = .mosaic
        case "v": state.activeTool = .select
        case "e": state.activeTool = .eraser
        case "1": state.selectColor(presetIndex: 0)
        case "2": state.selectColor(presetIndex: 1)
        case "3": state.selectColor(presetIndex: 2)
        case "4": state.selectColor(presetIndex: 3)
        case "5": state.selectColor(presetIndex: 4)
        case "6": state.selectColor(presetIndex: 5)
        case "[":
            state.adjustLineWidth(delta: -1.5)
            brushPreviewUntil = CACurrentMediaTime() + 0.85
            ensureAnimationTimer()
            needsDisplay = true
        case "]":
            state.adjustLineWidth(delta: 1.5)
            brushPreviewUntil = CACurrentMediaTime() + 0.85
            ensureAnimationTimer()
            needsDisplay = true
        case "w": state.toggleBoardMode(.whiteboard)
        case "b": state.toggleBoardMode(.blackboard)
        case "s": state.toggleSpotlight()
        case "g": state.setDrawingMode(false)
        case "x": clearAll()
        case "/", "?": state.setShortcutsHUDVisible(!state.showShortcutsHUD)
        default:
            super.keyDown(with: event)
        }
    }

    // MARK: - Inline Text Editor

    private func beginInlineText(at point: CGPoint) {
        commitInlineTextIfNeeded()
        let fontSize = max(16.0, state.lineWidth * 3.6 + 6.0)
        let color = state.resolveStrokeColor()

        let field = NSTextField(frame: CGRect(x: point.x, y: point.y - 4, width: 280, height: fontSize + 14))
        field.font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        field.textColor = color.nsColor
        field.backgroundColor = color.needsDarkBackground
            ? NSColor(srgbRed: 0.10, green: 0.10, blue: 0.13, alpha: 0.90)
            : NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92)
        field.drawsBackground = true
        field.isBordered = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.focusRingType = .exterior
        field.placeholderString = "输入文字，回车确认..."
        field.delegate = self
        field.target = self
        field.action = #selector(inlineTextSubmitted(_:))

        addSubview(field)
        window?.makeFirstResponder(field)

        inlineTextField = field
        inlineTextOrigin = point
        inlineTextColor = color
    }

    @objc private func inlineTextSubmitted(_ sender: NSTextField) {
        commitInlineTextIfNeeded()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitInlineTextIfNeeded()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelInlineText()
            return true
        }
        return false
    }

    private func commitInlineTextIfNeeded() {
        guard let field = inlineTextField else { return }
        let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let fontSize = field.font?.pointSize ?? 20.0
        let origin = inlineTextOrigin
        let color = inlineTextColor
        let forceAutoFade = state.autoFadeEnabled

        inlineTextField = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(self)

        guard !trimmed.isEmpty else { return }
        pushUndoSnapshot()
        let textElement = AnnotationElement(
            kind: .text(position: origin, content: trimmed, fontSize: fontSize),
            color: color,
            lineWidth: state.lineWidth,
            createdAt: CACurrentMediaTime(),
            fadeDuration: forceAutoFade ? state.autoFadeDuration : nil
        )
        elements.append(textElement)
        if forceAutoFade { ensureAnimationTimer() }
        needsDisplay = true
    }

    private func cancelInlineText() {
        guard let field = inlineTextField else { return }
        inlineTextField = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
    }

    // MARK: - Helpers

    private func eraseAt(point: CGPoint) {
        if let idx = elements.lastIndex(where: { $0.hitTest(point: point, tolerance: 14.0) }) {
            if !hasPushedDragUndo {
                pushUndoSnapshot()
                hasPushedDragUndo = true
            }
            let removed = elements.remove(at: idx)
            if removed.id == selectedElementID {
                selectedElementID = nil
            }
        }
    }

    private func shouldKeepElement(_ element: AnnotationElement) -> Bool {
        switch element.kind {
        case .arrow(let s, let e), .line(let s, let e):
            return hypot(e.x - s.x, e.y - s.y) >= 4.0
        case .rectangle(let r), .ellipse(let r), .mosaic(let r, _):
            let std = r.standardized
            return std.width >= 4.0 || std.height >= 4.0
        default:
            return true
        }
    }

    private func pushUndoSnapshot() {
        undoStack.append(elements)
        if undoStack.count > 100 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
        notifyHistoryChanged()
    }

    private func notifyHistoryChanged() {
        onHistoryChanged?(!undoStack.isEmpty, !redoStack.isEmpty)
    }

    // MARK: - On-Demand 60fps Fade Animation Timer

    private func ensureAnimationTimer() {
        guard animationTimer == nil else { return }
        animationTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickAnimations()
            }
        }
    }

    private func tickAnimations() {
        let now = CACurrentMediaTime()
        elements.removeAll { $0.isExpired(at: now) }
        clickRipples.removeAll { $0.isExpired(at: now) }

        if !hasActiveAnimations() {
            stopAnimationTimerIfIdle()
        }
        needsDisplay = true
    }

    private func hasActiveAnimations() -> Bool {
        if !clickRipples.isEmpty { return true }
        if CACurrentMediaTime() < brushPreviewUntil { return true }
        if activeElement?.fadeDuration != nil { return true }
        return elements.contains { $0.fadeDuration != nil }
    }

    private func stopAnimationTimerIfIdle() {
        guard !hasActiveAnimations() else { return }
        animationTimer?.invalidate()
        animationTimer = nil
    }
}
