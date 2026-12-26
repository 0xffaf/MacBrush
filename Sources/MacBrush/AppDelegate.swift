import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = AnnotationState()
    private let hotKeyManager = GlobalHotKeyManager()

    private var statusItem: NSStatusItem!
    private var annotationPanels: [AnnotationPanel] = []
    private var toolbarPanel: ToolbarPanel!
    private var puckPanel: CollapsedPuckPanel!
    private var drawerPanel: DrawerPanel!
    private var toastPanel: ToastPanel!
    private var shortcutsHUDPanel: ShortcutsHUDPanel!

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var drawerDismissGlobalMonitor: Any?
    private var drawerDismissLocalMonitor: Any?

    // Menu items kept in sync with state
    private var drawingMenuItem: NSMenuItem!
    private var ghostMenuItem: NSMenuItem!
    private var spotlightMenuItem: NSMenuItem!
    private var haloMenuItem: NSMenuItem!
    private var autoFadeMenuItem: NSMenuItem!
    private var toolbarMenuItem: NSMenuItem!
    private var collapseMenuItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        wireStateCallbacks()
        setupStatusItem()
        rebuildAnnotationPanels()
        setupFloatingPanels()
        setupGlobalHotKeys()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOverlaysNeedReorder),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOverlaysNeedReorder),
            name: NSApplication.didUnhideNotification,
            object: nil
        )
        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(
            self,
            selector: #selector(handleOverlaysNeedReorder),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        wsCenter.addObserver(
            self,
            selector: #selector(handleOverlaysNeedReorder),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )

        // Start in Ghost/Passthrough mode with toolbar ready
        state.setDrawingMode(false)
        syncMenuStates()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopPointerMonitors()
        stopDrawerDismissMonitors()
        hotKeyManager.unregisterAll()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    // MARK: - Wiring

    private func wireStateCallbacks() {
        state.onToggleDrawingMode = { [weak self] enabled in
            self?.applyDrawingMode(enabled)
        }
        state.onBoardModeChanged = { [weak self] _ in
            self?.refreshAllCanvases()
            self?.syncMenuStates()
        }
        state.onOverlayNeedsRefresh = { [weak self] in
            self?.refreshAllCanvases()
            self?.syncMenuStates()
        }
        state.onUndo = { [weak self] in
            self?.primaryCanvas()?.undo()
        }
        state.onRedo = { [weak self] in
            self?.primaryCanvas()?.redo()
        }
        state.onClearAll = { [weak self] in
            self?.clearAllCanvases()
        }
        state.onSnapshotSave = { [weak self] in
            guard let self else { return }
            self.exportSnapshot(saveToFile: true, specificCanvas: nil)
        }
        state.onSnapshotCopy = { [weak self] in
            guard let self else { return }
            self.exportSnapshot(saveToFile: false, specificCanvas: nil)
        }
        state.onToolbarVisibilityChanged = { [weak self] visible in
            guard let self else { return }
            if visible {
                if self.state.isToolbarCollapsed {
                    let targetScreen = self.puckPanel.screen ?? self.toolbarPanel.screen ?? self.activeScreen()
                    self.puckPanel.showNear(toolbarFrame: self.toolbarPanel.frame, on: targetScreen)
                } else {
                    self.toolbarPanel.orderFrontRegardless()
                }
            } else {
                self.drawerPanel.orderOut(nil)
                self.toastPanel.orderOut(nil)
                self.toolbarPanel.orderOut(nil)
                self.puckPanel.orderOut(nil)
            }
            self.syncMenuStates()
        }
        state.onToolbarCollapsedChanged = { [weak self] collapsed in
            guard let self else { return }
            if collapsed {
                self.drawerPanel.orderOut(nil)
                self.toastPanel.orderOut(nil)
                self.stopDrawerDismissMonitors()
                self.toolbarPanel.orderOut(nil)
                let targetScreen = self.toolbarPanel.screen ?? self.activeScreen()
                self.puckPanel.showNear(toolbarFrame: self.toolbarPanel.frame, on: targetScreen)
            } else {
                self.puckPanel.orderOut(nil)
                if self.state.showToolbar {
                    self.toolbarPanel.orderFrontRegardless()
                }
            }
            self.syncMenuStates()
        }
        state.onDrawerChanged = { [weak self] drawer in
            guard let self else { return }
            let targetScreen = self.toolbarPanel.screen ?? self.activeScreen()
            let slotRect: CGRect? = {
                if case .group(let group) = drawer {
                    return self.toolbarPanel.slotFrame(for: group)
                }
                return nil
            }()
            self.drawerPanel.update(
                for: drawer,
                anchoredTo: self.toolbarPanel.frame,
                slotRectInToolbar: slotRect,
                on: targetScreen
            )
            self.syncToastPosition()
            if drawer != nil {
                self.startDrawerDismissMonitors()
            } else {
                self.stopDrawerDismissMonitors()
            }
        }
        state.onToastChanged = { [weak self] message in
            guard let self else { return }
            let anchorFrame = self.drawerPanel.isVisible ? self.drawerPanel.frame : self.toolbarPanel.frame
            let targetScreen = self.toolbarPanel.screen ?? self.activeScreen()
            self.toastPanel.update(message: message, anchoredTo: anchorFrame, on: targetScreen)
            self.syncMenuStates()
        }
        state.onCursorTrackingChanged = { [weak self] in
            self?.updatePointerMonitors()
        }
        state.onShortcutsHUDChanged = { [weak self] visible in
            guard let self else { return }
            if visible {
                let screen = self.activeScreen() ?? NSScreen.main ?? NSScreen.screens[0]
                self.shortcutsHUDPanel.center(on: screen)
                self.shortcutsHUDPanel.makeKeyAndOrderFront(nil)
            } else {
                self.shortcutsHUDPanel.orderOut(nil)
            }
        }
        state.onQuit = {
            NSApp.terminate(nil)
        }
    }

    // MARK: - Panels & Multi-Monitor

    private func rebuildAnnotationPanels() {
        // Preserve drawings, undo, and redo history per display ID so display refreshes
        // or sleep/wake events never wipe annotations off the screen.
        var savedByScreenID: [CGDirectDisplayID: CanvasView.CanvasSnapshot] = [:]
        var savedByIndex: [Int: CanvasView.CanvasSnapshot] = [:]
        for (idx, panel) in annotationPanels.enumerated() {
            let snap = panel.canvasView.exportSnapshotState()
            if !snap.elements.isEmpty || !snap.undoStack.isEmpty || !snap.redoStack.isEmpty {
                savedByIndex[idx] = snap
                if let screenID = Self.displayID(for: panel.screen) {
                    savedByScreenID[screenID] = snap
                }
            }
            panel.canvasView.invalidateTimers()
            panel.canvasView.onHistoryChanged = nil
            panel.canvasView.onRequestSaveThisCanvas = nil
            panel.orderOut(nil)
            panel.close()
        }
        annotationPanels.removeAll()

        for (idx, screen) in NSScreen.screens.enumerated() {
            let panel = AnnotationPanel(screen: screen, state: state)
            panel.canvasView.onHistoryChanged = { [weak self] _, _ in
                self?.syncHistoryState()
            }
            panel.canvasView.onRequestSaveThisCanvas = { [weak self] canvas in
                self?.exportSnapshot(saveToFile: true, specificCanvas: canvas)
            }
            if let screenID = Self.displayID(for: screen), let snap = savedByScreenID[screenID] {
                panel.canvasView.restoreSnapshotState(snap)
            } else if let snap = savedByIndex[idx] {
                panel.canvasView.restoreSnapshotState(snap)
            }
            panel.setDrawingActive(state.isDrawingMode)
            annotationPanels.append(panel)
        }
        syncHistoryState()
    }

    private static func displayID(for screen: NSScreen?) -> CGDirectDisplayID? {
        guard let num = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return CGDirectDisplayID(num.uint32Value)
    }

    @objc private func handleOverlaysNeedReorder() {
        for panel in annotationPanels {
            panel.orderFrontRegardless()
            panel.canvasView.needsDisplay = true
        }
        if state.showToolbar {
            if state.isToolbarCollapsed {
                puckPanel.orderFrontRegardless()
            } else {
                toolbarPanel.orderFrontRegardless()
                if drawerPanel.isVisible {
                    drawerPanel.orderFrontRegardless()
                }
            }
        }
    }

    private func setupFloatingPanels() {
        toolbarPanel = ToolbarPanel(state: state)
        puckPanel = CollapsedPuckPanel(state: state) { [weak self] in
            self?.state.setToolbarCollapsed(false)
        }
        drawerPanel = DrawerPanel(state: state)
        toastPanel = ToastPanel()

        toolbarPanel.onMoved = { [weak self] in
            guard let self else { return }
            let targetScreen = self.toolbarPanel.screen ?? self.activeScreen()
            let slotRect: CGRect? = {
                if case .group(let group) = self.state.activeDrawer {
                    return self.toolbarPanel.slotFrame(for: group)
                }
                return nil
            }()
            self.drawerPanel.reposition(
                anchoredTo: self.toolbarPanel.frame,
                slotRectInToolbar: slotRect,
                on: targetScreen
            )
            self.syncToastPosition()
        }

        if let screen = activeScreen() {
            toolbarPanel.positionAtBottomCenter(of: screen)
            puckPanel.resetPosition(on: screen)
        }
        toolbarPanel.orderFrontRegardless()
        puckPanel.orderOut(nil)
        drawerPanel.orderOut(nil)
        toastPanel.orderOut(nil)

        shortcutsHUDPanel = ShortcutsHUDPanel(state: state)
        shortcutsHUDPanel.orderOut(nil)
    }

    private func syncToastPosition() {
        guard toastPanel.isVisible else { return }
        let anchorFrame = drawerPanel.isVisible ? drawerPanel.frame : toolbarPanel.frame
        let targetScreen = toolbarPanel.screen ?? activeScreen()
        toastPanel.reposition(anchoredTo: anchorFrame, on: targetScreen)
    }

    @objc private func handleScreenParametersChanged() {
        rebuildAnnotationPanels()
        if let screen = activeScreen() {
            toolbarPanel.positionAtBottomCenter(of: screen)
            puckPanel.resetPosition(on: screen)
            if state.showShortcutsHUD {
                shortcutsHUDPanel.center(on: screen)
            }
        }
    }

    private func applyDrawingMode(_ enabled: Bool) {
        if !enabled {
            for panel in annotationPanels {
                panel.canvasView.commitPendingInlineText()
            }
        }
        for panel in annotationPanels {
            panel.setDrawingActive(enabled)
        }
        if enabled, let screen = activeScreen() {
            if let activePanel = annotationPanels.first(where: { $0.screen == screen }) {
                activePanel.makeKeyAndOrderFront(nil)
                activePanel.makeFirstResponder(activePanel.canvasView)
            }
        }
        syncHistoryState()
        updatePointerMonitors()
        updateStatusIcon(isDrawing: enabled)
        syncMenuStates()
    }

    private func syncHistoryState() {
        let canvas = primaryCanvas()
        state.canUndo = canvas?.canUndo ?? false
        state.canRedo = canvas?.canRedo ?? false
    }

    // MARK: - Global Pointer Tracking (Spotlight / Halo in Ghost Mode)

    private func updatePointerMonitors() {
        let needed = state.isSpotlightEnabled || state.isCursorHaloEnabled
        if needed {
            startPointerMonitors()
            propagateGlobalCursor(NSEvent.mouseLocation)
        } else {
            stopPointerMonitors()
            for panel in annotationPanels {
                panel.canvasView.setGlobalCursorLocation(nil)
            }
        }
    }

    private func startPointerMonitors() {
        guard globalMouseMonitor == nil else { return }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown]
        ) { [weak self] event in
            let screenPoint = NSEvent.mouseLocation
            let isClick = (event.type == .leftMouseDown)
            Task { @MainActor in
                guard let self else { return }
                self.propagateGlobalCursor(screenPoint, triggerRipple: isClick)
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged]
        ) { [weak self] event in
            let screenPoint = NSEvent.mouseLocation
            Task { @MainActor in
                self?.propagateGlobalCursor(screenPoint, triggerRipple: false)
            }
            return event
        }
    }

    private func stopPointerMonitors() {
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
        if let monitor = localMouseMonitor {
            NSEvent.removeMonitor(monitor)
            localMouseMonitor = nil
        }
    }

    // MARK: - Click-Outside Auto-Dismiss for Drawers

    private func startDrawerDismissMonitors() {
        guard drawerDismissGlobalMonitor == nil && drawerDismissLocalMonitor == nil else { return }

        drawerDismissGlobalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            let pt = NSEvent.mouseLocation
            Task { @MainActor in
                guard let self, self.state.activeDrawer != nil else { return }
                let insideDrawer = self.drawerPanel.isVisible && self.drawerPanel.frame.contains(pt)
                let insideToolbar = self.toolbarPanel.isVisible && self.toolbarPanel.frame.contains(pt)
                if !insideDrawer && !insideToolbar {
                    self.state.closeDrawer()
                }
            }
        }

        drawerDismissLocalMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self, self.state.activeDrawer != nil else { return event }
            let win = event.window
            if win === self.drawerPanel || win === self.toolbarPanel {
                return event
            }
            self.state.closeDrawer()
            return event
        }
    }

    private func stopDrawerDismissMonitors() {
        if let monitor = drawerDismissGlobalMonitor {
            NSEvent.removeMonitor(monitor)
            drawerDismissGlobalMonitor = nil
        }
        if let monitor = drawerDismissLocalMonitor {
            NSEvent.removeMonitor(monitor)
            drawerDismissLocalMonitor = nil
        }
    }

    private func propagateGlobalCursor(_ screenPoint: CGPoint, triggerRipple: Bool = false) {
        for panel in annotationPanels {
            if panel.frame.contains(screenPoint) {
                let winPoint = panel.convertPoint(fromScreen: screenPoint)
                let viewPoint = panel.canvasView.convert(winPoint, from: nil)
                panel.canvasView.setGlobalCursorLocation(viewPoint)
                if triggerRipple && !state.isDrawingMode {
                    panel.canvasView.triggerClickRipple(at: viewPoint)
                }
            } else {
                panel.canvasView.setGlobalCursorLocation(nil)
            }
        }
    }

    private func refreshAllCanvases() {
        for panel in annotationPanels {
            panel.canvasView.needsDisplay = true
        }
    }

    private func clearAllCanvases() {
        for panel in annotationPanels {
            panel.canvasView.clearAll()
        }
    }

    private func exportSnapshot(saveToFile: Bool, specificCanvas: CanvasView?) {
        state.closeDrawer()
        guard let targetCanvas = specificCanvas ?? resolveExportCanvas(saveToFile: saveToFile) else { return }

        if saveToFile {
            let savedLevels = annotationPanels.map { ($0, $0.level) }
            let toolbarWasVisible = state.showToolbar
            SnapshotExporter.saveToFile(
                from: targetCanvas,
                willPresentModal: {
                    for (panel, _) in savedLevels {
                        panel.level = .normal
                        panel.ignoresMouseEvents = true
                    }
                    if toolbarWasVisible {
                        self.drawerPanel.orderOut(nil)
                        self.toastPanel.orderOut(nil)
                        self.toolbarPanel.orderOut(nil)
                        self.puckPanel.orderOut(nil)
                    }
                },
                didDismissModal: {
                    for (panel, level) in savedLevels {
                        panel.level = level
                        panel.ignoresMouseEvents = !self.state.isDrawingMode
                    }
                    if toolbarWasVisible {
                        if self.state.isToolbarCollapsed {
                            self.puckPanel.orderFrontRegardless()
                        } else {
                            self.toolbarPanel.orderFrontRegardless()
                        }
                    }
                }
            )
        } else {
            if SnapshotExporter.copyToClipboard(from: targetCanvas) {
                state.showToast("已复制标注 PNG 到剪贴板")
            }
        }
    }

    private func resolveExportCanvas(saveToFile: Bool) -> CanvasView? {
        guard annotationPanels.count > 1 else {
            return annotationPanels.first?.canvasView
        }

        let annotatedPanels = annotationPanels.filter { $0.canvasView.hasElements() }
        if annotatedPanels.count == 1 {
            return annotatedPanels[0].canvasView
        }

        // Multiple screens have annotations (or none do): let the user pick explicitly.
        if saveToFile && annotatedPanels.count > 1 {
            let savedLevels = annotationPanels.map { ($0, $0.level) }
            let toolbarWasVisible = state.showToolbar
            for (panel, _) in savedLevels {
                panel.level = .normal
                panel.ignoresMouseEvents = true
            }
            if toolbarWasVisible {
                drawerPanel.orderOut(nil)
                toastPanel.orderOut(nil)
                toolbarPanel.orderOut(nil)
                puckPanel.orderOut(nil)
            }

            let alert = NSAlert()
            alert.messageText = "选择要保存的屏幕"
            alert.informativeText = "检测到多块显示器上都有标注，请选择保存哪一块："
            for (idx, panel) in annotatedPanels.enumerated() {
                let name = panel.screen?.localizedName ?? "显示器 \(idx + 1)"
                alert.addButton(withTitle: name)
            }
            alert.addButton(withTitle: "取消")

            NSApp.activate(ignoringOtherApps: true)
            let response = alert.runModal()

            for (panel, level) in savedLevels {
                panel.level = level
                panel.ignoresMouseEvents = !state.isDrawingMode
            }
            if toolbarWasVisible {
                if state.isToolbarCollapsed {
                    puckPanel.orderFrontRegardless()
                } else {
                    toolbarPanel.orderFrontRegardless()
                }
            }

            let pickedIndex = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            if pickedIndex >= 0 && pickedIndex < annotatedPanels.count {
                return annotatedPanels[pickedIndex].canvasView
            }
            return nil
        }

        return primaryCanvas()
    }

    private func primaryCanvas() -> CanvasView? {
        if let screen = activeScreen(),
           let panel = annotationPanels.first(where: { $0.screen == screen }) {
            return panel.canvasView
        }
        return annotationPanels.first?.canvasView
    }

    private func activeScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    // MARK: - Global Hotkeys

    private func setupGlobalHotKeys() {
        hotKeyManager.registerDefaults(
            onToggleDrawing: { [weak self] in
                guard let self else { return }
                self.state.setDrawingMode(!self.state.isDrawingMode)
            },
            onToggleGhost: { [weak self] in
                guard let self else { return }
                self.state.setDrawingMode(false)
            },
            onToggleSpotlight: { [weak self] in
                guard let self else { return }
                self.state.toggleSpotlight()
            },
            onCycleBoard: { [weak self] in
                guard let self else { return }
                self.state.cycleBoardMode()
            },
            onClearAll: { [weak self] in
                self?.clearAllCanvases()
            }
        )
    }

    // MARK: - Status Bar Menu

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateStatusIcon(isDrawing: false)

        let menu = NSMenu()
        menu.autoenablesItems = false

        drawingMenuItem = NSMenuItem(title: "进入绘制模式", action: #selector(menuToggleDrawing), keyEquivalent: "a")
        drawingMenuItem.keyEquivalentModifierMask = [.control, .option]
        drawingMenuItem.target = self
        menu.addItem(drawingMenuItem)

        ghostMenuItem = NSMenuItem(title: "正常状态（保留标注）", action: #selector(menuEnableGhost), keyEquivalent: "g")
        ghostMenuItem.keyEquivalentModifierMask = [.control, .option]
        ghostMenuItem.target = self
        menu.addItem(ghostMenuItem)

        menu.addItem(.separator())

        spotlightMenuItem = NSMenuItem(title: "聚光灯模式", action: #selector(menuToggleSpotlight), keyEquivalent: "l")
        spotlightMenuItem.keyEquivalentModifierMask = [.control, .option]
        spotlightMenuItem.target = self
        menu.addItem(spotlightMenuItem)

        haloMenuItem = NSMenuItem(title: "光标光环与点击波纹", action: #selector(menuToggleHalo), keyEquivalent: "")
        haloMenuItem.target = self
        menu.addItem(haloMenuItem)

        autoFadeMenuItem = NSMenuItem(title: "自动渐隐墨水", action: #selector(menuToggleAutoFade), keyEquivalent: "")
        autoFadeMenuItem.target = self
        menu.addItem(autoFadeMenuItem)

        let boardMenuItem = NSMenuItem(title: "画布模式", action: nil, keyEquivalent: "")
        let boardSubmenu = NSMenu()
        for mode in BoardMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(menuSelectBoardMode(_:)), keyEquivalent: "")
            item.representedObject = mode.rawValue
            item.target = self
            boardSubmenu.addItem(item)
        }
        boardMenuItem.submenu = boardSubmenu
        menu.addItem(boardMenuItem)

        menu.addItem(.separator())

        toolbarMenuItem = NSMenuItem(title: "显示浮动工具栏", action: #selector(menuToggleToolbar), keyEquivalent: "")
        toolbarMenuItem.target = self
        menu.addItem(toolbarMenuItem)

        collapseMenuItem = NSMenuItem(title: "折叠成小浮球", action: #selector(menuToggleCollapse), keyEquivalent: "")
        collapseMenuItem.target = self
        menu.addItem(collapseMenuItem)

        let resetToolbarItem = NSMenuItem(title: "重置工具栏位置", action: #selector(menuResetToolbarPosition), keyEquivalent: "")
        resetToolbarItem.target = self
        menu.addItem(resetToolbarItem)

        let clearItem = NSMenuItem(title: "清空全部标注", action: #selector(menuClearAll), keyEquivalent: "x")
        clearItem.keyEquivalentModifierMask = [.control, .option]
        clearItem.target = self
        menu.addItem(clearItem)

        let saveItem = NSMenuItem(title: "保存 PNG 快照...", action: #selector(menuSaveSnapshot), keyEquivalent: "s")
        saveItem.keyEquivalentModifierMask = [.command]
        saveItem.target = self
        menu.addItem(saveItem)

        let copyItem = NSMenuItem(title: "复制 PNG 到剪贴板", action: #selector(menuCopySnapshot), keyEquivalent: "c")
        copyItem.keyEquivalentModifierMask = [.command, .shift]
        copyItem.target = self
        menu.addItem(copyItem)

        menu.addItem(.separator())

        let shortcutsItem = NSMenuItem(title: "快捷键速查指南", action: #selector(menuToggleShortcuts), keyEquivalent: "/")
        shortcutsItem.keyEquivalentModifierMask = []
        shortcutsItem.target = self
        menu.addItem(shortcutsItem)

        let quitItem = NSMenuItem(title: "退出 MacBrush", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func updateStatusIcon(isDrawing: Bool) {
        guard let button = statusItem?.button else { return }
        let symbolName = isDrawing ? "pencil.circle.fill" : "pencil.and.outline"
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "MacBrush")
        image?.isTemplate = !isDrawing
        button.image = image
        button.toolTip = isDrawing ? "MacBrush — 绘制中" : "MacBrush — 正常状态"
    }

    private func syncMenuStates() {
        drawingMenuItem?.title = state.isDrawingMode ? "退出绘制（回到正常）" : "进入绘制模式"
        drawingMenuItem?.state = state.isDrawingMode ? .on : .off
        ghostMenuItem?.state = state.isDrawingMode ? .off : .on
        spotlightMenuItem?.state = state.isSpotlightEnabled ? .on : .off
        haloMenuItem?.state = state.isCursorHaloEnabled ? .on : .off
        autoFadeMenuItem?.state = state.autoFadeEnabled ? .on : .off
        toolbarMenuItem?.state = state.showToolbar ? .on : .off
        collapseMenuItem?.state = state.isToolbarCollapsed ? .on : .off
        collapseMenuItem?.title = state.isToolbarCollapsed ? "展开工具栏" : "折叠成小浮球"
    }

    // MARK: - Menu Actions

    @objc private func menuToggleDrawing() {
        state.setDrawingMode(!state.isDrawingMode)
    }

    @objc private func menuEnableGhost() {
        state.setDrawingMode(false)
    }

    @objc private func menuToggleSpotlight() {
        state.toggleSpotlight()
    }

    @objc private func menuToggleHalo() {
        state.toggleCursorHalo()
    }

    @objc private func menuToggleAutoFade() {
        state.toggleAutoFade()
        syncMenuStates()
    }

    @objc private func menuSelectBoardMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = BoardMode(rawValue: raw) else { return }
        state.setBoardMode(mode)
    }

    @objc private func menuToggleToolbar() {
        state.setToolbarVisible(!state.showToolbar)
    }

    @objc private func menuToggleCollapse() {
        state.setToolbarCollapsed(!state.isToolbarCollapsed)
    }

    @objc private func menuResetToolbarPosition() {
        state.closeDrawer()
        state.setToolbarCollapsed(false)
        state.setToolbarVisible(true)
        if let screen = activeScreen() {
            toolbarPanel.positionAtBottomCenter(of: screen)
            puckPanel.resetPosition(on: screen)
        }
    }

    @objc private func menuClearAll() {
        clearAllCanvases()
    }

    @objc private func menuSaveSnapshot() {
        state.onSnapshotSave?()
    }

    @objc private func menuCopySnapshot() {
        state.onSnapshotCopy?()
    }

    @objc private func menuToggleShortcuts() {
        state.setShortcutsHUDVisible(!state.showShortcutsHUD)
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
