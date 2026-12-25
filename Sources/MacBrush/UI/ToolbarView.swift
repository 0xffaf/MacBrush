import AppKit
import SwiftUI

private enum HUDTheme {
    static let primaryInk = Color(red: 0.11, green: 0.11, blue: 0.13).opacity(0.92)
    static let secondaryInk = Color(red: 0.11, green: 0.11, blue: 0.13).opacity(0.54)
    static let tertiaryInk = Color(red: 0.11, green: 0.11, blue: 0.13).opacity(0.40)
    static let hoverFill = Color.black.opacity(0.065)
    static let subtleFill = Color.black.opacity(0.045)
    static let rememberedFill = Color.black.opacity(0.095)
    static let hairline = Color.black.opacity(0.10)
    static let accentBlue = Color(red: 0.0, green: 0.478, blue: 1.0)
    static let accentOrange = Color(red: 1.0, green: 0.584, blue: 0.0)
    static let destructiveRed = Color(red: 0.89, green: 0.22, blue: 0.21)
}

@MainActor
private final class HoverStore: ObservableObject {
    @Published var hoveredID: String? = nil

    func set(_ id: String, inside: Bool) {
        if inside {
            if hoveredID != id { hoveredID = id }
        } else if hoveredID == id {
            hoveredID = nil
        }
    }
}

// MARK: - Main Fixed-Size Capsule Bar (Light Frosted Glass)

struct ToolbarMainBarView: View {
    @ObservedObject var state: AnnotationState
    @ObservedObject private var hover = HoverStore()

    var body: some View {
        HStack(spacing: 3) {
            dragGrip
            modeToggleButton
            groupDivider
            primaryToolStrip
            groupDivider
            colorAndWidthButton
            actionStrip
        }
        .padding(.leading, 6)
        .padding(.trailing, 7)
        .padding(.vertical, 6)
        .environment(\.colorScheme, .light)
        .fixedSize()
    }

    private var dragGrip: some View {
        let isHovered = hover.hoveredID == "grip"
        return ZStack {
            VStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 3) {
                        Circle()
                            .fill(Color.black.opacity(isHovered ? 0.52 : 0.22))
                            .frame(width: 2.3, height: 2.3)
                        Circle()
                            .fill(Color.black.opacity(isHovered ? 0.52 : 0.22))
                            .frame(width: 2.3, height: 2.3)
                    }
                }
            }
            WindowDragHandle()
        }
        .frame(width: 18, height: 27)
        .contentShape(Rectangle())
        .onHover { hover.set("grip", inside: $0) }
        .help("按住拖动工具栏")
    }

    private var modeToggleButton: some View {
        let isDrawing = state.isDrawingMode
        let isHovered = hover.hoveredID == "mode"
        return Button {
            let next = !state.isDrawingMode
            state.setDrawingMode(next)
            state.showToast(next ? "绘制中：可在屏幕上标注" : "正常状态：鼠标正常使用")
        } label: {
            HStack(spacing: 5) {
                if isDrawing {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 5.5, height: 5.5)
                } else {
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(HUDTheme.secondaryInk)
                }
                Text(isDrawing ? "绘制" : "正常")
                    .font(.system(size: 12, weight: isDrawing ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundColor(isDrawing ? .white : HUDTheme.primaryInk)
            .padding(.horizontal, 9)
            .frame(height: 27)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        isDrawing
                            ? HUDTheme.accentBlue
                            : (isHovered ? Color.black.opacity(0.09) : Color.black.opacity(0.055))
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                isDrawing ? Color.white.opacity(0.28) : Color.black.opacity(0.07),
                                lineWidth: 0.6
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hover.set("mode", inside: $0) }
        .help(isDrawing ? "回到正常状态 (⌃⌥G / Esc)" : "进入绘制模式 (⌃⌥A)")
    }

    private var primaryToolStrip: some View {
        HStack(spacing: 1) {
            ForEach(DrawingTool.primaryTools) { tool in
                let key = "tool_\(tool.rawValue)"
                let isSelected = state.isDrawingMode && state.activeTool == tool
                let isRemembered = !state.isDrawingMode && state.activeTool == tool
                let isHovered = hover.hoveredID == key

                Button {
                    state.activeTool = tool
                    if !state.isDrawingMode {
                        state.setDrawingMode(true)
                    }
                    state.closeDrawer()
                } label: {
                    Image(systemName: tool.systemImage)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(isSelected ? .white : HUDTheme.primaryInk)
                        .frame(width: 27, height: 27)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(
                                    isSelected
                                        ? HUDTheme.accentBlue
                                        : (isHovered
                                            ? HUDTheme.hoverFill
                                            : (isRemembered ? HUDTheme.rememberedFill : Color.clear))
                                )
                        )
                }
                .buttonStyle(.plain)
                .onHover { hover.set(key, inside: $0) }
                .help(tool.tooltip)
            }
        }
    }

    private var colorAndWidthButton: some View {
        let isOpen = state.activeDrawer == .colorAndWidth
        let isHovered = hover.hoveredID == "color"
        let dotSize = max(9, min(16, state.lineWidth + 5.0))

        return Button {
            state.toggleDrawer(.colorAndWidth)
        } label: {
            ZStack {
                Circle()
                    .fill(isOpen ? Color.black.opacity(0.10) : (isHovered ? HUDTheme.hoverFill : Color.clear))
                    .frame(width: 27, height: 27)

                Circle()
                    .strokeBorder(Color.black.opacity(0.18), lineWidth: 1)
                    .frame(width: 20, height: 20)

                if state.activeColor.isRainbow {
                    Circle()
                        .fill(
                            AngularGradient(
                                colors: [.red, .orange, .yellow, .green, .blue, .purple, .red],
                                center: .center
                            )
                        )
                        .frame(width: dotSize, height: dotSize)
                } else {
                    Circle()
                        .fill(state.activeColor.swiftUIColor)
                        .frame(width: dotSize, height: dotSize)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hover.set("color", inside: $0) }
        .help("颜色与线宽（画布直接滚轮可调粗细）· \(state.activeColor.name) \(Int(state.lineWidth))px")
    }

    private var actionStrip: some View {
        HStack(spacing: 1) {
            iconButton(
                id: "undo",
                systemImage: "arrow.uturn.backward",
                tooltip: "撤销 (⌘Z)",
                disabled: !state.canUndo
            ) {
                state.onUndo?()
            }

            iconButton(
                id: "clear",
                systemImage: "trash",
                tooltip: "清屏 / 删除 (X / ⌫)",
                disabled: false
            ) {
                state.onClearAll?()
            }

            moreButton
        }
    }

    private var moreButton: some View {
        let hasExtra = DrawingTool.extraTools.contains(state.activeTool)
        let hasDemo = state.hasActivePresentationFeature
        let isOpen = state.activeDrawer == .moreTools
        let isHovered = hover.hoveredID == "more"

        return Button {
            state.toggleDrawer(.moreTools)
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: hasExtra ? state.activeTool.systemImage : "ellipsis")
                    .font(.system(size: 12.5, weight: (hasExtra || isOpen) ? .semibold : .medium))
                    .foregroundColor(hasExtra ? (state.isDrawingMode ? .white : HUDTheme.primaryInk) : HUDTheme.primaryInk)
                    .frame(width: 27, height: 27)

                if hasDemo {
                    Circle()
                        .fill(HUDTheme.accentOrange)
                        .frame(width: 5.5, height: 5.5)
                        .offset(x: -3, y: 3)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        hasExtra
                            ? (state.isDrawingMode ? HUDTheme.accentBlue : HUDTheme.rememberedFill)
                            : (isOpen ? Color.black.opacity(0.11) : (isHovered ? HUDTheme.hoverFill : Color.clear))
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hover.set("more", inside: $0) }
        .help(hasExtra ? "更多工具与演示（当前：\(state.activeTool.displayName)）" : "更多工具 · 演示辅助 · 导出")
    }

    private var groupDivider: some View {
        Rectangle()
            .fill(HUDTheme.hairline)
            .frame(width: 0.75, height: 16)
            .padding(.horizontal, 1.5)
    }

    private func iconButton(
        id: String,
        systemImage: String,
        tooltip: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hover.hoveredID == id && !disabled
        return Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(
                    disabled
                        ? Color.black.opacity(0.22)
                        : HUDTheme.primaryInk
                )
                .frame(width: 27, height: 27)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isHovered ? HUDTheme.hoverFill : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hover.set(id, inside: $0) }
        .help(tooltip)
    }
}

// MARK: - Separate Drawer Panel Content (Light Frosted Glass)

struct ToolbarDrawerContentView: View {
    @ObservedObject var state: AnnotationState
    let drawer: ToolbarDrawer
    @ObservedObject private var hover = HoverStore()

    var body: some View {
        Group {
            switch drawer {
            case .moreTools:
                moreToolsDrawer
            case .colorAndWidth:
                colorAndWidthDrawer
            }
        }
        .padding(14)
        .environment(\.colorScheme, .light)
        .fixedSize()
    }

    private var moreToolsDrawer: some View {
        let tools = DrawingTool.extraTools
        let row1 = Array(tools.prefix(3))
        let row2 = Array(tools.dropFirst(3))

        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader("更多工具")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(row1) { tool in extraToolTile(tool) }
                }
                HStack(spacing: 4) {
                    ForEach(row2) { tool in extraToolTile(tool) }
                }
            }

            drawerDivider

            sectionHeader("演示辅助")

            VStack(spacing: 2) {
                presentationRow(
                    id: "fade",
                    icon: "sparkles",
                    title: "自动渐隐",
                    subtitle: "新笔画 \(String(format: "%.1f", state.autoFadeDuration)) 秒后自动淡出",
                    isOn: state.autoFadeEnabled
                ) {
                    state.toggleAutoFade()
                }

                presentationRow(
                    id: "spotlight",
                    icon: "flashlight.on.fill",
                    title: "聚光灯",
                    subtitle: "压暗留亮圈 · 滚轮调大小 (⌃⌥L)",
                    isOn: state.isSpotlightEnabled
                ) {
                    state.toggleSpotlight()
                }

                presentationRow(
                    id: "halo",
                    icon: "scope",
                    title: "光标光环与波纹",
                    subtitle: "正常使用电脑时也实时跟随",
                    isOn: state.isCursorHaloEnabled
                ) {
                    state.toggleCursorHalo()
                }
            }

            boardSegmentedControl

            drawerDivider

            sectionHeader("操作")

            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    drawerActionTile(id: "act_redo", icon: "arrow.uturn.forward", title: "重做", disabled: !state.canRedo) {
                        state.onRedo?()
                    }
                    drawerActionTile(id: "act_save", icon: "square.and.arrow.down", title: "保存 PNG") {
                        state.onSnapshotSave?()
                    }
                    drawerActionTile(id: "act_copy", icon: "doc.on.doc", title: "复制图") {
                        state.onSnapshotCopy?()
                    }
                }
                HStack(spacing: 4) {
                    drawerActionTile(id: "act_keys", icon: "keyboard", title: "快捷键") {
                        state.closeDrawer()
                        state.setShortcutsHUDVisible(!state.showShortcutsHUD)
                    }
                    drawerActionTile(id: "act_hide", icon: "eye.slash", title: "隐藏条") {
                        state.setToolbarVisible(false)
                    }
                    drawerActionTile(id: "act_quit", icon: "power", title: "退出", isDestructive: true) {
                        state.onQuit?()
                    }
                }
            }
        }
        .frame(width: 308)
    }

    private var colorAndWidthDrawer: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("墨水颜色与粗细")

            HStack(spacing: 11) {
                ForEach(BrushColor.presets) { preset in
                    let isSelected = state.activeColor.id == preset.id
                    Button {
                        state.activeColor = preset
                    } label: {
                        ZStack {
                            if isSelected {
                                Circle()
                                    .strokeBorder(Color.black.opacity(0.65), lineWidth: 1.6)
                                    .frame(width: 28, height: 28)
                            }

                            if preset.isRainbow {
                                Circle()
                                    .fill(
                                        AngularGradient(
                                            colors: [.red, .orange, .yellow, .green, .blue, .purple, .red],
                                            center: .center
                                        )
                                    )
                                    .frame(width: 21, height: 21)
                            } else {
                                Circle()
                                    .fill(preset.swiftUIColor)
                                    .frame(width: 21, height: 21)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.black.opacity(0.10), lineWidth: 0.6)
                                    )
                            }
                        }
                        .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .help("\(preset.name) (\(preset.id))")
                }
            }

            HStack(spacing: 10) {
                PrecisionStrokeSlider(
                    value: $state.lineWidth,
                    range: 1.5...24.0,
                    tint: state.activeColor.isRainbow ? HUDTheme.accentBlue : state.activeColor.swiftUIColor
                )
                .frame(width: 186, height: 20)

                Text("\(Int(state.lineWidth.rounded()))px")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(HUDTheme.secondaryInk)
                    .frame(width: 34, alignment: .trailing)
            }

            HStack(spacing: 6) {
                ForEach(AnnotationState.widthPresets, id: \.self) { w in
                    let isSelected = abs(state.lineWidth - w) < 0.25
                    Button {
                        state.lineWidth = w
                    } label: {
                        Circle()
                            .fill(isSelected ? HUDTheme.accentBlue : Color.black.opacity(0.55))
                            .frame(width: max(4.5, min(13, w * 0.92)), height: max(4.5, min(13, w * 0.92)))
                            .frame(width: 52, height: 26)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isSelected ? HUDTheme.accentBlue.opacity(0.14) : HUDTheme.subtleFill)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(isSelected ? HUDTheme.accentBlue.opacity(0.35) : Color.clear, lineWidth: 0.7)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func extraToolTile(_ tool: DrawingTool) -> some View {
        let key = "extra_\(tool.rawValue)"
        let isSelected = state.activeTool == tool
        let isHovered = hover.hoveredID == key

        return Button {
            state.activeTool = tool
            if !state.isDrawingMode {
                state.setDrawingMode(true)
            }
            state.closeDrawer()
            if tool == .select {
                state.showToast("移动标注：拖动已画图形（⌃⌥G 回到正常）")
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tool.systemImage)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(isSelected ? .white : HUDTheme.primaryInk)
                    .frame(width: 15)
                Text(tool.displayName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(isSelected ? .white : HUDTheme.primaryInk)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(tool.shortcutKey)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundColor(isSelected ? Color.white.opacity(0.85) : HUDTheme.tertiaryInk)
            }
            .padding(.horizontal, 8)
            .frame(width: 100, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? HUDTheme.accentBlue : (isHovered ? HUDTheme.hoverFill : HUDTheme.subtleFill))
            )
        }
        .buttonStyle(.plain)
        .onHover { hover.set(key, inside: $0) }
    }

    private func drawerActionTile(
        id: String,
        icon: String,
        title: String,
        disabled: Bool = false,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hover.hoveredID == id && !disabled
        let fg: Color = disabled
            ? Color.black.opacity(0.24)
            : (isDestructive ? HUDTheme.destructiveRed : HUDTheme.primaryInk)

        return Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .medium))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundColor(fg)
            .padding(.horizontal, 8)
            .frame(width: 100, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isHovered
                            ? (isDestructive ? HUDTheme.destructiveRed.opacity(0.12) : HUDTheme.hoverFill)
                            : HUDTheme.subtleFill
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hover.set(id, inside: $0) }
    }

    private func presentationRow(
        id: String,
        icon: String,
        title: String,
        subtitle: String,
        isOn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hover.hoveredID == "row_\(id)"
        return Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(isOn ? HUDTheme.accentOrange : HUDTheme.primaryInk.opacity(0.80))
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isOn ? HUDTheme.accentOrange.opacity(0.15) : HUDTheme.subtleFill)
                    )

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(HUDTheme.primaryInk)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundColor(HUDTheme.secondaryInk)
                        .lineLimit(1)
                }

                Spacer(minLength: 10)

                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule(style: .continuous)
                        .fill(isOn ? HUDTheme.accentOrange : Color.black.opacity(0.15))
                        .frame(width: 32, height: 18)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 14, height: 14)
                        .padding(2)
                        .shadow(color: Color.black.opacity(0.20), radius: 2, y: 1)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? HUDTheme.hoverFill : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { hover.set("row_\(id)", inside: $0) }
    }

    private var boardSegmentedControl: some View {
        HStack(spacing: 2) {
            ForEach(BoardMode.allCases) { mode in
                let isSelected = state.boardMode == mode
                Button {
                    state.setBoardMode(mode)
                } label: {
                    Text(mode == .transparent ? "透明" : mode.displayName)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(isSelected ? HUDTheme.primaryInk : HUDTheme.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? Color.white : Color.clear)
                                .shadow(color: isSelected ? Color.black.opacity(0.12) : .clear, radius: 2, y: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.black.opacity(0.06))
        )
        .frame(maxWidth: .infinity)
    }

    private var drawerDivider: some View {
        Rectangle()
            .fill(HUDTheme.hairline)
            .frame(height: 0.5)
            .padding(.vertical, 1)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.4)
            .foregroundColor(HUDTheme.secondaryInk)
            .padding(.leading, 4)
    }
}

// MARK: - Separate Click-Through Toast Pill

struct ToastPillContentView: View {
    let message: String

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(HUDTheme.accentBlue)
                .frame(width: 5.5, height: 5.5)
            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(HUDTheme.primaryInk)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 6)
        .environment(\.colorScheme, .light)
        .fixedSize()
    }
}

// MARK: - Custom Precision Stroke Slider (Light Apple Pencil Style)

private struct PrecisionStrokeSlider: View {
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let fraction = min(1, max(0, (value - range.lowerBound) / (range.upperBound - range.lowerBound)))
            let thumbX = fraction * (width - 16) + 8

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.black.opacity(0.12))
                    .frame(height: 5)

                Capsule(style: .continuous)
                    .fill(tint)
                    .frame(width: max(6, thumbX), height: 5)

                Circle()
                    .fill(Color.white)
                    .frame(width: 15, height: 15)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.black.opacity(0.12), lineWidth: 0.6)
                    )
                    .shadow(color: Color.black.opacity(0.18), radius: 2.5, y: 1)
                    .position(x: thumbX, y: geo.size.height * 0.5)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let clampedX = min(max(8, gesture.location.x), width - 8)
                        let pct = (clampedX - 8) / max(1, width - 16)
                        let raw = range.lowerBound + pct * (range.upperBound - range.lowerBound)
                        value = (raw * 2).rounded() / 2
                    }
            )
        }
    }
}

// MARK: - Native AppKit Drag Handle

private struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> DragHandleNSView {
        DragHandleNSView()
    }

    func updateNSView(_ nsView: DragHandleNSView, context: Context) {}
}

private final class DragHandleNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        NSCursor.closedHand.push()
        window?.performDrag(with: event)
        NSCursor.pop()
    }
}
