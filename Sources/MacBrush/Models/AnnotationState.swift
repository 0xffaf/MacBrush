import Combine
import Foundation

enum ToolbarDrawer: Equatable {
    case moreTools
    case colorAndWidth
}

@MainActor
final class AnnotationState: ObservableObject {
    @Published var activeTool: DrawingTool = .pen
    @Published var activeColor: BrushColor = BrushColor.presets[0]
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
    @Published var nextStepNumber: Int = 1
    @Published var showToolbar: Bool = true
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
    var onShortcutsHUDChanged: ((Bool) -> Void)?
    var onCursorTrackingChanged: (() -> Void)?
    var onDrawerChanged: ((ToolbarDrawer?) -> Void)?
    var onToastChanged: ((String?) -> Void)?
    var onQuit: (() -> Void)?

    func resolveStrokeColor() -> BrushColor {
        if activeColor.isRainbow {
            rainbowIndex += 1
            return BrushColor.fromHue(index: rainbowIndex)
        }
        return activeColor
    }

    func selectColor(presetIndex: Int) {
        guard presetIndex >= 0 && presetIndex < BrushColor.presets.count else { return }
        activeColor = BrushColor.presets[presetIndex]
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
        showToast(autoFadeEnabled ? "自动渐隐已开（新笔画 \(secs)s 后淡出）" : "自动渐隐已关（永久保留）")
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
