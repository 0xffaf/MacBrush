import Combine
import Foundation

enum ToolbarDrawer: Equatable {
    case group(ToolGroup)
    case moreTools
    case colorAndWidth
}

@MainActor
final class AnnotationState: ObservableObject {
    private static let toolColorsDefaultsKey = "MacBrush.toolColors.v1"
    private static let lastGroupToolsDefaultsKey = "MacBrush.lastGroupTools.v1"

    @Published var activeTool: DrawingTool = .pen {
        didSet {
            if let group = activeTool.group, lastToolByGroup[group] != activeTool {
                lastToolByGroup[group] = activeTool
            }
        }
    }
    @Published var lastToolByGroup: [ToolGroup: DrawingTool] = AnnotationState.loadInitialGroupTools() {
        didSet {
            saveGroupTools()
        }
    }
    @Published var toolColors: [DrawingTool: BrushColor] = AnnotationState.loadInitialToolColors() {
        didSet {
            saveToolColors()
        }
    }

    var activeColor: BrushColor {
        get { toolColors[activeTool] ?? BrushColor.presets[0] }
        set { toolColors[activeTool] = newValue }
    }
    @Published var lineWidth: CGFloat = 4.0 {
        didSet {
            let clamped = min(24.0, max(1.5, lineWidth))
            if clamped != lineWidth {
                lineWidth = clamped
            }
        }
    }

    @Published var isOverlayVisible: Bool = true
    @Published var isDrawingMode: Bool = false
    @Published var autoFadeEnabled: Bool = false
    @Published var autoFadeDuration: TimeInterval = 2.5
    @Published var isSpotlightEnabled: Bool = false
    @Published var spotlightRadius: CGFloat = 130.0 {
        didSet {
            let clamped = min(320.0, max(60.0, spotlightRadius))
            if clamped != spotlightRadius {
                spotlightRadius = clamped
            }
        }
    }
    @Published var isCursorHaloEnabled: Bool = false
    @Published var boardMode: BoardMode = .transparent
    @Published var showToolbar: Bool = true
    @Published var isToolbarCollapsed: Bool = false
    @Published var showShortcutsHUD: Bool = false
    @Published var activeDrawer: ToolbarDrawer? = nil
    @Published var statusToast: String? = nil
    @Published var canUndo: Bool = false
    @Published var canRedo: Bool = false

    static let widthPresets: [CGFloat] = [3, 5, 9, 14]

    private var rainbowIndex: Int = 0
    private var toastWorkItem: DispatchWorkItem?

    var hasActivePresentationFeature: Bool {
        autoFadeEnabled || isSpotlightEnabled || isCursorHaloEnabled || boardMode != .transparent
    }

    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onClearAll: (() -> Void)?
    var onSnapshotSave: (() -> Void)?
    var onSnapshotCopy: (() -> Void)?
    var onToggleDrawingMode: ((Bool) -> Void)?
    var onBoardModeChanged: ((BoardMode) -> Void)?
    var onOverlayNeedsRefresh: (() -> Void)?
    var onToolbarVisibilityChanged: ((Bool) -> Void)?
    var onToolbarCollapsedChanged: ((Bool) -> Void)?
    var onShortcutsHUDChanged: ((Bool) -> Void)?
    var onCursorTrackingChanged: (() -> Void)?
    var onDrawerChanged: ((ToolbarDrawer?) -> Void)?
    var onToastChanged: ((String?) -> Void)?
    var onQuit: (() -> Void)?

    private static func defaultGroupTools() -> [ToolGroup: DrawingTool] {
        [
            .stroke: .pen,
            .shape: .arrow,
            .annotation: .text,
            .erase: .eraser
        ]
    }

    private static func loadInitialGroupTools() -> [ToolGroup: DrawingTool] {
        var result = defaultGroupTools()
        guard let stored = UserDefaults.standard.dictionary(forKey: lastGroupToolsDefaultsKey) as? [String: String] else {
            return result
        }
        for (rawGroup, rawTool) in stored {
            guard let group = ToolGroup(rawValue: rawGroup),
                  let tool = DrawingTool(rawValue: rawTool),
                  group.tools.contains(tool) else {
                continue
            }
            result[group] = tool
        }
        return result
    }

    private func saveGroupTools() {
        var dict: [String: String] = [:]
        for (group, tool) in lastToolByGroup {
            dict[group.rawValue] = tool.rawValue
        }
        UserDefaults.standard.set(dict, forKey: Self.lastGroupToolsDefaultsKey)
    }

    func tool(for group: ToolGroup) -> DrawingTool {
        lastToolByGroup[group] ?? group.defaultTool
    }

    func activateTool(_ tool: DrawingTool, enterDrawingMode: Bool = true) {
        activeTool = tool
        if let group = tool.group {
            lastToolByGroup[group] = tool
        }
        if enterDrawingMode && !isDrawingMode {
            setDrawingMode(true)
        }
    }

    func handleGroupLeftClick(_ group: ToolGroup) {
        let isGroupActive = isDrawingMode && (activeTool.group == group)
        if isGroupActive {
            toggleDrawer(.group(group))
        } else {
            closeDrawer()
            activateTool(tool(for: group), enterDrawingMode: true)
        }
    }

    func handleGroupRightClick(_ group: ToolGroup) {
        toggleDrawer(.group(group))
    }

    private static func defaultToolColors() -> [DrawingTool: BrushColor] {
        [
            .pen: BrushColor.presets[0],         // 红色
            .highlighter: BrushColor.presets[2], // 黄色
            .laser: BrushColor.presets[0],       // 红色
            .arrow: BrushColor.presets[0],       // 红色
            .line: BrushColor.presets[0],        // 红色
            .rectangle: BrushColor.presets[2],   // 黄色
            .ellipse: BrushColor.presets[1],     // 橙色
            .text: BrushColor.presets[3],        // 绿色
            .stepBadge: BrushColor.presets[3],   // 绿色
            .mosaic: BrushColor.presets[0],
            .select: BrushColor.presets[4],
            .eraser: BrushColor.presets[0]
        ]
    }

    private static func loadInitialToolColors() -> [DrawingTool: BrushColor] {
        var result = defaultToolColors()
        guard let stored = UserDefaults.standard.dictionary(forKey: toolColorsDefaultsKey) as? [String: Int] else {
            return result
        }
        for (rawTool, colorID) in stored {
            guard let tool = DrawingTool(rawValue: rawTool),
                  let preset = BrushColor.presets.first(where: { $0.id == colorID }) else {
                continue
            }
            result[tool] = preset
        }
        return result
    }

    private func saveToolColors() {
        var dict: [String: Int] = [:]
        for (tool, color) in toolColors {
            dict[tool.rawValue] = color.id
        }
        UserDefaults.standard.set(dict, forKey: Self.toolColorsDefaultsKey)
    }

    func resolveStrokeColor() -> BrushColor {
        let current = activeColor
        if current.isRainbow {
            rainbowIndex += 1
            return BrushColor.fromHue(index: rainbowIndex)
        }
        return current
    }

    func selectColor(presetIndex: Int) {
        guard presetIndex >= 0 && presetIndex < BrushColor.presets.count else { return }
        toolColors[activeTool] = BrushColor.presets[presetIndex]
    }

    func adjustLineWidth(delta: CGFloat) {
        lineWidth = min(24.0, max(1.5, lineWidth + delta))
    }

    func setDrawingMode(_ enabled: Bool) {
        isDrawingMode = enabled
        onToggleDrawingMode?(enabled)
    }

    func setBoardMode(_ mode: BoardMode) {
        boardMode = mode
        onBoardModeChanged?(mode)
        onOverlayNeedsRefresh?()
        showToast("画布：\(mode.displayName)")
    }

    func toggleBoardMode(_ target: BoardMode) {
        let next: BoardMode = (boardMode == target) ? .transparent : target
        setBoardMode(next)
    }

    func cycleBoardMode() {
        setBoardMode(boardMode.next())
    }

    func toggleSpotlight() {
        isSpotlightEnabled.toggle()
        onCursorTrackingChanged?()
        showToast(isSpotlightEnabled ? "聚光灯已开（滚轮调大小）" : "聚光灯已关")
    }

    func toggleCursorHalo() {
        isCursorHaloEnabled.toggle()
        onCursorTrackingChanged?()
        showToast(isCursorHaloEnabled ? "光标光环与波纹已开" : "光标光环已关")
    }

    func toggleAutoFade() {
        autoFadeEnabled.toggle()
        let secs = String(format: "%.1f", autoFadeDuration)
        if autoFadeEnabled {
            var autoSwitched = false
            if !activeTool.supportsAutoFade {
                activateTool(.pen, enterDrawingMode: true)
                autoSwitched = true
            } else if !isDrawingMode {
                setDrawingMode(true)
            }
            if autoSwitched {
                showToast("自动渐隐已开 · 已切至画笔（\(secs)s 淡出）")
            } else {
                showToast("自动渐隐已开（新笔画 \(secs)s 后淡出）")
            }
        } else {
            showToast("自动渐隐已关（永久保留）")
        }
    }

    func toggleDrawer(_ drawer: ToolbarDrawer) {
        activeDrawer = (activeDrawer == drawer) ? nil : drawer
        onDrawerChanged?(activeDrawer)
    }

    func closeDrawer() {
        guard activeDrawer != nil else { return }
        activeDrawer = nil
        onDrawerChanged?(nil)
    }

    func showToast(_ message: String, duration: TimeInterval = 2.0) {
        toastWorkItem?.cancel()
        statusToast = message
        onToastChanged?(message)

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.statusToast = nil
                self.onToastChanged?(nil)
            }
        }
        toastWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func setToolbarCollapsed(_ collapsed: Bool) {
        guard isToolbarCollapsed != collapsed else { return }
        isToolbarCollapsed = collapsed
        if collapsed {
            activeDrawer = nil
            onDrawerChanged?(nil)
            statusToast = nil
            onToastChanged?(nil)
        }
        onToolbarCollapsedChanged?(collapsed)
    }

    func setToolbarVisible(_ visible: Bool) {
        showToolbar = visible
        if !visible {
            activeDrawer = nil
            onDrawerChanged?(nil)
            statusToast = nil
            onToastChanged?(nil)
        }
        onToolbarVisibilityChanged?(visible)
    }

    func setShortcutsHUDVisible(_ visible: Bool) {
        showShortcutsHUD = visible
        onShortcutsHUDChanged?(visible)
    }
}
