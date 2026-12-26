import AppKit
import SwiftUI

/// Fixed-size main floating capsule toolbar (~265px wide, 9 core units).
/// Never resizes when drawers open, toasts appear, or lineWidth scrolls — eliminating all flicker.
@MainActor
final class ToolbarPanel: NSPanel {
    private let glassView: GlassBackgroundView
    private let hostingView: NSHostingView<ToolbarMainBarView>
    private(set) var slotFrames: [ToolGroup: CGRect] = [:]
    var onMoved: (() -> Void)?

    init(state: AnnotationState) {
        self.glassView = GlassBackgroundView(cornerRadius: 20, isCapsule: true, tintAlpha: 0.64)
        var capturedFrames: [ToolGroup: CGRect] = [:]
        weak var weakPanel: ToolbarPanel?

        let root = ToolbarMainBarView(
            state: state,
            onDoubleClickGrip: {
                state.setToolbarCollapsed(true)
            },
            onSlotFrameChanged: { group, rect in
                if let panel = weakPanel {
                    panel.slotFrames[group] = rect
                } else {
                    capturedFrames[group] = rect
                }
            }
        )
        self.hostingView = NSHostingView(rootView: root)
        if #available(macOS 13.0, *) {
            self.hostingView.sizingOptions = [.intrinsicContentSize]
        }

        let initialSize = Self.measure(hosting: hostingView)
        super.init(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        weakPanel = self
        self.slotFrames = capturedFrames

        self.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = false

        glassView.frame = NSRect(origin: .zero, size: initialSize)
        hostingView.frame = glassView.bounds
        hostingView.autoresizingMask = [.width, .height]
        glassView.addSubview(hostingView)
        self.contentView = glassView

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowDidMove),
            name: NSWindow.didMoveNotification,
            object: self
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func rightMouseDown(with event: NSEvent) {
        // Swallow right-clicks on capsule background so they never leak to the canvas underneath.
    }

    @objc private func handleWindowDidMove() {
        onMoved?()
    }

    func positionAtBottomCenter(of screen: NSScreen) {
        let size = Self.measure(hosting: hostingView)
        let visible = screen.visibleFrame
        let origin = CGPoint(
            x: (visible.midX - size.width * 0.5).rounded(),
            y: (visible.minY + 24).rounded()
        )
        setFrame(NSRect(origin: origin, size: size), display: true)
        invalidateShadow()
        onMoved?()
    }

    func slotFrame(for group: ToolGroup) -> CGRect? {
        if let rect = slotFrames[group], rect.width > 4 {
            return rect
        }
        // Safe deterministic fallback if SwiftUI geometry callback hasn't fired yet
        let index: CGFloat
        switch group {
        case .stroke: index = 0
        case .shape: index = 1
        case .annotation: index = 2
        case .erase: index = 3
        }
        return CGRect(x: 58 + index * 31, y: 5, width: 29, height: 27)
    }

    private static func measure(hosting: NSHostingView<ToolbarMainBarView>) -> CGSize {
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        if fitting.width > 10 && fitting.height > 10 {
            return CGSize(width: ceil(fitting.width), height: ceil(fitting.height))
        }
        return CGSize(width: 272, height: 37)
    }
}

/// Separate floating drawer / slot dropdown panel anchored cleanly to the main toolbar.
/// Group dropdowns open below the matching slot (and auto-flip above if near screen bottom).
@MainActor
final class DrawerPanel: NSPanel {
    private let glassView: GlassBackgroundView
    private let hostingView: NSHostingView<ToolbarDrawerContentView>
    private let state: AnnotationState
    private var currentDrawer: ToolbarDrawer?
    private var currentSlotRect: CGRect?

    init(state: AnnotationState) {
        self.state = state
        self.glassView = GlassBackgroundView(cornerRadius: 14, isCapsule: false, tintAlpha: 0.78)
        self.hostingView = NSHostingView(rootView: ToolbarDrawerContentView(state: state, drawer: .moreTools))
        if #available(macOS 13.0, *) {
            self.hostingView.sizingOptions = [.intrinsicContentSize]
        }

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 140),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = false

        glassView.frame = NSRect(x: 0, y: 0, width: 200, height: 140)
        hostingView.frame = glassView.bounds
        hostingView.autoresizingMask = [.width, .height]
        glassView.addSubview(hostingView)
        self.contentView = glassView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func mouseDown(with event: NSEvent) {
        // Intercept clicks on empty drawer background so they never leak to the canvas.
    }

    override func rightMouseDown(with event: NSEvent) {
        // Intercept right-clicks on empty drawer background so they never leak to the canvas.
    }

    func update(
        for drawer: ToolbarDrawer?,
        anchoredTo anchorFrame: NSRect,
        slotRectInToolbar: CGRect?,
        on screen: NSScreen?
    ) {
        currentDrawer = drawer
        currentSlotRect = slotRectInToolbar

        guard let drawer else {
            orderOut(nil)
            return
        }

        hostingView.rootView = ToolbarDrawerContentView(state: state, drawer: drawer)
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let size = CGSize(
            width: ceil(max(132, fitting.width)),
            height: ceil(max(56, fitting.height))
        )

        let origin = computeOrigin(
            drawer: drawer,
            size: size,
            anchorFrame: anchorFrame,
            slotRectInToolbar: slotRectInToolbar,
            on: screen
        )

        setFrame(NSRect(origin: origin, size: size), display: true)
        glassView.layoutSubtreeIfNeeded()
        invalidateShadow()
        orderFrontRegardless()
    }

    func reposition(anchoredTo anchorFrame: NSRect, slotRectInToolbar: CGRect?, on screen: NSScreen?) {
        guard isVisible, let drawer = currentDrawer else { return }
        if let slotRectInToolbar {
            currentSlotRect = slotRectInToolbar
        }
        let origin = computeOrigin(
            drawer: drawer,
            size: frame.size,
            anchorFrame: anchorFrame,
            slotRectInToolbar: currentSlotRect,
            on: screen
        )
        setFrameOrigin(origin)
    }

    private func computeOrigin(
        drawer: ToolbarDrawer,
        size: CGSize,
        anchorFrame: NSRect,
        slotRectInToolbar: CGRect?,
        on screen: NSScreen?
    ) -> CGPoint {
        let gap: CGFloat = 8
        var x: CGFloat
        var y: CGFloat

        switch drawer {
        case .group:
            // Align horizontally to the corresponding slot, prefer BELOW and auto-flip ABOVE.
            if let slotRect = slotRectInToolbar {
                x = anchorFrame.minX + slotRect.minX
            } else {
                x = anchorFrame.midX - size.width * 0.5
            }
            y = anchorFrame.minY - gap - size.height

            if let visible = screen?.visibleFrame {
                if y < visible.minY + 8 {
                    y = anchorFrame.maxY + gap
                }
            }

        case .colorAndWidth, .moreTools:
            x = anchorFrame.midX - size.width * 0.5
            y = anchorFrame.maxY + gap

            if let visible = screen?.visibleFrame {
                if y + size.height > visible.maxY - 8 {
                    y = anchorFrame.minY - gap - size.height
                }
            }
        }

        if let visible = screen?.visibleFrame {
            let minX = visible.minX + 8
            let maxX = max(minX, visible.maxX - size.width - 8)
            x = min(max(x, minX), maxX)

            let minY = visible.minY + 8
            let maxY = max(minY, visible.maxY - size.height - 8)
            y = min(max(y, minY), maxY)
        }

        return CGPoint(x: x.rounded(), y: y.rounded())
    }
}

/// Separate click-through pill panel for transient status notifications.
@MainActor
final class ToastPanel: NSPanel {
    private let glassView: GlassBackgroundView
    private let hostingView: NSHostingView<ToastPillContentView>

    init() {
        self.glassView = GlassBackgroundView(cornerRadius: 14, isCapsule: true, tintAlpha: 0.78)
        self.hostingView = NSHostingView(rootView: ToastPillContentView(message: ""))
        if #available(macOS 13.0, *) {
            self.hostingView.sizingOptions = [.intrinsicContentSize]
        }

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 180, height: 28),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 3)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = true

        glassView.frame = NSRect(x: 0, y: 0, width: 180, height: 28)
        hostingView.frame = glassView.bounds
        hostingView.autoresizingMask = [.width, .height]
        glassView.addSubview(hostingView)
        self.contentView = glassView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func update(message: String?, anchoredTo anchorFrame: NSRect, on screen: NSScreen?) {
        guard let message, !message.isEmpty else {
            orderOut(nil)
            return
        }

        hostingView.rootView = ToastPillContentView(message: message)
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let size = CGSize(
            width: ceil(max(80, fitting.width)),
            height: ceil(max(26, fitting.height))
        )

        let origin = computeOrigin(size: size, anchorFrame: anchorFrame, on: screen)
        setFrame(NSRect(origin: origin, size: size), display: true)
        glassView.layoutSubtreeIfNeeded()
        invalidateShadow()
        orderFrontRegardless()
    }

    func reposition(anchoredTo anchorFrame: NSRect, on screen: NSScreen?) {
        guard isVisible else { return }
        let origin = computeOrigin(size: frame.size, anchorFrame: anchorFrame, on: screen)
        setFrameOrigin(origin)
    }

    private func computeOrigin(size: CGSize, anchorFrame: NSRect, on screen: NSScreen?) -> CGPoint {
        let gap: CGFloat = 10
        var x = anchorFrame.midX - size.width * 0.5
        var y = anchorFrame.maxY + gap

        if let visible = screen?.visibleFrame {
            let minX = visible.minX + 8
            let maxX = max(minX, visible.maxX - size.width - 8)
            x = min(max(x, minX), maxX)
            if y + size.height > visible.maxY - 8 {
                y = max(visible.minY + 8, anchorFrame.minY - gap - size.height)
            }
        }
        return CGPoint(x: x.rounded(), y: y.rounded())
    }
}

/// Tiny 40x40 floating frosted-glass puck shown when the toolbar is collapsed for 24/7 docking.
/// Click to expand back to the full toolbar; drag to park anywhere along a screen edge.
@MainActor
final class CollapsedPuckPanel: NSPanel {
    private let glassView: GlassBackgroundView
    private let hostingView: NSHostingView<CollapsedPuckView>
    private var hasPositioned: Bool = false

    init(state: AnnotationState, onExpand: @escaping () -> Void) {
        self.glassView = GlassBackgroundView(cornerRadius: 20, isCapsule: true, tintAlpha: 0.72)
        self.hostingView = NSHostingView(rootView: CollapsedPuckView(state: state, onExpand: onExpand))

        let size = CGSize(width: 40, height: 40)
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = false

        glassView.frame = NSRect(origin: .zero, size: size)
        hostingView.frame = glassView.bounds
        hostingView.autoresizingMask = [.width, .height]
        glassView.addSubview(hostingView)
        self.contentView = glassView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func showNear(toolbarFrame: NSRect, on screen: NSScreen?) {
        if !hasPositioned {
            let size = frame.size
            var x = toolbarFrame.maxX - size.width
            var y = toolbarFrame.midY - size.height * 0.5
            if let visible = screen?.visibleFrame {
                x = min(max(x, visible.minX + 10), visible.maxX - size.width - 10)
                y = min(max(y, visible.minY + 10), visible.maxY - size.height - 10)
            }
            setFrameOrigin(CGPoint(x: x.rounded(), y: y.rounded()))
            hasPositioned = true
        }
        invalidateShadow()
        orderFrontRegardless()
    }

    func resetPosition(on screen: NSScreen) {
        hasPositioned = false
        let size = frame.size
        let visible = screen.visibleFrame
        let origin = CGPoint(
            x: (visible.maxX - size.width - 18).rounded(),
            y: (visible.minY + 24).rounded()
        )
        setFrameOrigin(origin)
        hasPositioned = true
    }
}
