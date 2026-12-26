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

// MARK: - Main Fixed-Size Capsule Bar (9 Core Units, ~266px wide)

struct ToolbarMainBarView: View {
    @ObservedObject var state: AnnotationState
    @ObservedObject private var hover = HoverStore()
    let onDoubleClickGrip: () -> Void
    let onSlotFrameChanged: (ToolGroup, CGRect) -> Void

    var body: some View {
        HStack(spacing: 2) {
            dragGrip
            modeToggleButton
            groupDivider
            compoundToolStrip
            groupDivider
            colorAndWidthButton
            undoButton
            moreButton
        }
        .padding(.leading, 4)
        .padding(.trailing, 5)
        .padding(.vertical, 5)
        .coordinateSpace(name: "toolbarBar")
        .environment(\.colorScheme, .light)
        .fixedSize()
    }

    // 1. Drag Handle (hold to drag, double-click to collapse into mini puck)
    private var dragGrip: some View {
        let isHovered = hover.hoveredID == "grip"
        return ZStack {
            VStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 3) {
                        Circle()
                            .fill(Color.black.opacity(isHovered ? 0.56 : 0.24))
                            .frame(width: 2.5, height: 2.5)
                        Circle()
                            .fill(Color.black.opacity(isHovered ? 0.56 : 0.24))
                            .frame(width: 2.5, height: 2.5)
                    }
                }
            }
            WindowDragHandle(onDoubleClick: onDoubleClickGrip)
        }
        .frame(width: 18, height: 27)
        .contentShape(Rectangle())
        .onHover { hover.set("grip", inside: $0) }
        .help("按住拖动 · 双击折叠成小浮球")
    }

    // 2. Mode Toggle Button (normal / drawing)
    private var modeToggleButton: some View {
        let isDrawing = state.isDrawingMode
        let isHovered = hover.hoveredID == "mode"
        return Button {
            state.closeDrawer()
            let next = !state.isDrawingMode
            state.setDrawingMode(next)
            state.showToast(next ? "绘制中：可在屏幕上标注" : "正常状态：鼠标正常使用")
        } label: {
            Image(systemName: isDrawing ? "hand.draw.fill" : "cursorarrow")
                .font(.system(size: 12, weight: isDrawing ? .semibold : .medium))
                .foregroundColor(isDrawing ? .white : HUDTheme.primaryInk.opacity(0.84))
                .frame(width: 26, height: 27)
                .background(
                    Circle()
                        .fill(
                            isDrawing
                                ? HUDTheme.accentBlue
                                : (isHovered ? Color.black.opacity(0.09) : Color.black.opacity(0.055))
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    isDrawing ? Color.white.opacity(0.25) : Color.black.opacity(0.06),
                                    lineWidth: 0.6
                                )
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { hover.set("mode", inside: $0) }
        .help(isDrawing ? "当前绘制中 · 点击回到正常状态 (⌃⌥G / Esc)" : "当前正常状态 · 点击开始绘制 (⌃⌥A)")
    }

    // 3-6. Compound Tool Slots (画笔组 / 图形组 / 标注组 / 消除组)
    private var compoundToolStrip: some View {
        HStack(spacing: 2) {
            ForEach(ToolGroup.allCases) { group in
                compoundSlot(for: group)
            }
        }
    }

    private func compoundSlot(for group: ToolGroup) -> some View {
        let slotTool = state.tool(for: group)
        let isActiveGroup = state.isDrawingMode && (state.activeTool.group == group)
        let isRememberedGroup = !state.isDrawingMode && (state.activeTool.group == group)
        let isMenuOpen = state.activeDrawer == .group(group)
        let key = "group_\(group.rawValue)"
        let isHovered = hover.hoveredID == key

        let bgColor: Color = {
            if isActiveGroup { return HUDTheme.accentBlue }
            if isMenuOpen { return Color.black.opacity(0.12) }
            if isHovered { return HUDTheme.hoverFill }
            if isRememberedGroup { return HUDTheme.rememberedFill }
            return Color.clear
        }()

        let iconColor: Color = isActiveGroup ? .white : HUDTheme.primaryInk
        let cornerBadgeColor: Color = isActiveGroup
            ? Color.white.opacity(0.86)
            : Color.black.opacity(isHovered || isMenuOpen ? 0.56 : 0.38)

        return ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(bgColor)

            Image(systemName: slotTool.systemImage)
                .font(.system(size: 13, weight: isActiveGroup ? .semibold : .medium))
                .foregroundColor(iconColor)
                .offset(x: -1, y: -0.5)

            // Subtle bottom-right triangle indicating dropdown menu
            CornerTriangle()
                .fill(cornerBadgeColor)
                .frame(width: 5, height: 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 3)
                .padding(.bottom, 3)

            // Native left/right-click interceptor (never leaks events to canvas underneath)
            ToolSlotInteractionView(
                onLeftClick: { state.handleGroupLeftClick(group) },
                onRightClick: { state.handleGroupRightClick(group) }
            )
        }
        .frame(width: 29, height: 27)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        onSlotFrameChanged(group, geo.frame(in: .named("toolbarBar")))
                    }
                    .onChange(of: geo.frame(in: .named("toolbarBar"))) { newFrame in
                        onSlotFrameChanged(group, newFrame)
                    }
            }
        )
        .onHover { hover.set(key, inside: $0) }
        .help("\(group.displayName)：\(slotTool.displayName)（\(slotTool.shortcutKey)）· 再点或右键展开")
    }

    // 7. Color & Width Button
    private var colorAndWidthButton: some View {
        let isOpen = state.activeDrawer == .colorAndWidth
        let isHovered = hover.hoveredID == "color"
        let dotSize = max(8.5, min(15.5, state.lineWidth + 4.5))

        return Button {
            state.toggleDrawer(.colorAndWidth)
        } label: {
            ZStack {
                Circle()
                    .fill(isOpen ? Color.black.opacity(0.11) : (isHovered ? HUDTheme.hoverFill : Color.clear))
                    .frame(width: 26, height: 27)

                Circle()
                    .strokeBorder(Color.black.opacity(0.18), lineWidth: 1)
                    .frame(width: 19, height: 19)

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
        .help("\(state.activeTool.displayName)颜色：\(state.activeColor.name) · 粗细 \(Int(state.lineWidth.rounded()))px（滚轮调粗细）")
    }

    // 8. Undo Button
    private var undoButton: some View {
        let disabled = !state.canUndo
        let isHovered = hover.hoveredID == "undo" && !disabled
        return Button {
            state.onUndo?()
        } label: {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(disabled ? Color.black.opacity(0.22) : HUDTheme.primaryInk)
                .frame(width: 26, height: 27)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isHovered ? HUDTheme.hoverFill : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hover.set("undo", inside: $0) }
        .help("撤销 (⌘Z)")
    }

    // 9. More Button (⋯)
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
                    .font(.system(size: 12, weight: (hasExtra || isOpen) ? .semibold : .medium))
                    .foregroundColor(hasExtra ? (state.isDrawingMode ? .white : HUDTheme.primaryInk) : HUDTheme.primaryInk)
                    .frame(width: 26, height: 27)

                if hasDemo {
                    Circle()
                        .fill(HUDTheme.accentOrange)
                        .frame(width: 5, height: 5)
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
        .help(hasExtra ? "更多工具与演示（当前：\(state.activeTool.displayName)）" : "更多工具 · 演示辅助 · 折叠 · 导出")
    }

    private var groupDivider: some View {
        Rectangle()
            .fill(HUDTheme.hairline)
            .frame(width: 0.75, height: 15)
            .padding(.horizontal, 1.5)
    }
}

private struct CornerTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Collapsed Mini Floating Puck (40x40)

struct CollapsedPuckView: View {
    @ObservedObject var state: AnnotationState
    let onExpand: () -> Void

    var body: some View {
        ZStack {
            if state.isDrawingMode {
                Circle()
                    .fill(HUDTheme.accentBlue)
                    .padding(4)
            }

            Image(systemName: "pencil.tip")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(state.isDrawingMode ? .white : HUDTheme.primaryInk)

            if state.hasActivePresentationFeature && !state.isDrawingMode {
                Circle()
                    .fill(HUDTheme.accentOrange)
                    .frame(width: 6, height: 6)
                    .offset(x: 9, y: -9)
            }

            PuckDragOrClickView(onClick: onExpand)
        }
        .frame(width: 40, height: 40)
        .environment(\.colorScheme, .light)
        .help("点击展开工具栏 · 按住拖动位置")
    }
}

// MARK: - Separate Drawer / Slot Dropdown Content

struct ToolbarDrawerContentView: View {
    @ObservedObject var state: AnnotationState
    let drawer: ToolbarDrawer
    @ObservedObject private var hover = HoverStore()

    var body: some View {
        Group {
            switch drawer {
            case .group(let group):
                groupDropdownView(group)
            case .moreTools:
                moreToolsDrawer
            case .colorAndWidth:
                colorAndWidthDrawer
            }
        }
        .padding(drawerPadding)
        .environment(\.colorScheme, .light)
        .fixedSize()
    }

    private var drawerPadding: CGFloat {
        if case .group = drawer { return 8 }
        return 14
    }

    // Anchored dropdown for compound tool slots
    private func groupDropdownView(_ group: ToolGroup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(group.displayName)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.3)
                .foregroundColor(HUDTheme.secondaryInk)
                .padding(.horizontal, 8)
                .padding(.top, 2)
                .padding(.bottom, 3)

            ForEach(group.tools) { tool in
                let isSelected = state.isDrawingMode && state.activeTool == tool
                let key = "dd_\(tool.rawValue)"
                let isHovered = hover.hoveredID == key

                Button {
                    state.activateTool(tool, enterDrawingMode: true)
                    state.closeDrawer()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: tool.systemImage)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .frame(width: 16)
                        Text(tool.displayName)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                        Spacer(minLength: 10)
                        Text(tool.shortcutKey)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundColor(isSelected ? Color.white.opacity(0.85) : HUDTheme.tertiaryInk)
                    }
                    .foregroundColor(isSelected ? .white : HUDTheme.primaryInk)
                    .padding(.horizontal, 9)
                    .frame(width: 146, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? HUDTheme.accentBlue : (isHovered ? HUDTheme.hoverFill : Color.clear))
                    )
                }
                .buttonStyle(.plain)
                .onHover { hover.set(key, inside: $0) }
            }

            if group == .erase {
                Rectangle()
                    .fill(HUDTheme.hairline)
                    .frame(height: 0.5)
                    .padding(.vertical, 3)
                    .padding(.horizontal, 4)

                let isClearHovered = hover.hoveredID == "dd_clear_all"
                Button {
                    // Instant action: clear canvas and close menu WITHOUT changing slot icon
                    state.onClearAll?()
                    state.closeDrawer()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "trash")
                            .font(.system(size: 12.5, weight: .medium))
                            .frame(width: 16)
                        Text("一键清空")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 10)
                        Text("X")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundColor(HUDTheme.destructiveRed.opacity(0.65))
                    }
                    .foregroundColor(HUDTheme.destructiveRed)
                    .padding(.horizontal, 9)
                    .frame(width: 146, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isClearHovered ? HUDTheme.destructiveRed.opacity(0.12) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .onHover { hover.set("dd_clear_all", inside: $0) }
            }
        }
    }

    // Updated More panel (only 马赛克 and 移动标注 in 更多工具)
    private var moreToolsDrawer: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("更多工具")

            HStack(spacing: 4) {
                ForEach(DrawingTool.extraTools) { tool in
                    extraToolTile(tool)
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
                    drawerActionTile(id: "act_quit", icon: "power", title: "退出", tintColor: HUDTheme.destructiveRed) {
                        state.onQuit?()
                    }
                    drawerActionTile(id: "act_collapse", icon: "arrow.down.right.and.arrow.up.left", title: "折叠条", tintColor: HUDTheme.accentBlue) {
                        state.setToolbarCollapsed(true)
                    }
                }
            }
        }
        .frame(width: 292)
    }

    private var colorAndWidthDrawer: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("\(state.activeTool.displayName) · 颜色与粗细")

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
            state.activateTool(tool, enterDrawingMode: true)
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
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .frame(height: 31)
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
        tintColor: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hover.hoveredID == id && !disabled
        let fg: Color = disabled
            ? Color.black.opacity(0.24)
            : (tintColor ?? HUDTheme.primaryInk)
        let baseBg: Color = {
            if let tintColor, !disabled {
                return tintColor.opacity(isHovered ? 0.16 : 0.09)
            }
            return isHovered ? HUDTheme.hoverFill : HUDTheme.subtleFill
        }()

        return Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: tintColor != nil ? .semibold : .medium))
                Text(title)
                    .font(.system(size: 11.5, weight: tintColor != nil ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundColor(fg)
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(baseBg)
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

// MARK: - Custom Precision Stroke Slider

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

// MARK: - Native AppKit Event Views

/// Handles both left-click (switch or toggle menu) and right-click (instant dropdown menu)
/// while completely swallowing events so nothing leaks onto the transparent canvas.
private struct ToolSlotInteractionView: NSViewRepresentable {
    let onLeftClick: () -> Void
    let onRightClick: () -> Void

    func makeNSView(context: Context) -> ToolSlotNSView {
        let view = ToolSlotNSView()
        view.onLeftClick = onLeftClick
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ nsView: ToolSlotNSView, context: Context) {
        nsView.onLeftClick = onLeftClick
        nsView.onRightClick = onRightClick
    }
}

private final class ToolSlotNSView: NSView {
    var onLeftClick: (() -> Void)?
    var onRightClick: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        onLeftClick?()
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }

    override func rightMouseUp(with event: NSEvent) {
        // Swallow to guarantee no system context menu or canvas passthrough.
    }
}

private struct WindowDragHandle: NSViewRepresentable {
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> DragHandleNSView {
        let view = DragHandleNSView()
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: DragHandleNSView, context: Context) {
        nsView.onDoubleClick = onDoubleClick
    }
}

private final class DragHandleNSView: NSView {
    var onDoubleClick: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        NSCursor.closedHand.push()
        window?.performDrag(with: event)
        NSCursor.pop()
    }

    override func rightMouseDown(with event: NSEvent) {
        // Swallow right-click on handle.
    }
}

/// Distinguishes a quick click (expand toolbar) from a drag (reposition mini puck).
private struct PuckDragOrClickView: NSViewRepresentable {
    let onClick: () -> Void

    func makeNSView(context: Context) -> PuckControlNSView {
        let view = PuckControlNSView()
        view.onClick = onClick
        return view
    }

    func updateNSView(_ nsView: PuckControlNSView, context: Context) {
        nsView.onClick = onClick
    }
}

private final class PuckControlNSView: NSView {
    var onClick: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let startScreenPoint = NSEvent.mouseLocation
        let startOrigin = window.frame.origin
        var dragged = false

        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp {
                break
            }
            let current = NSEvent.mouseLocation
            let dx = current.x - startScreenPoint.x
            let dy = current.y - startScreenPoint.y
            if !dragged && hypot(dx, dy) >= 4.0 {
                dragged = true
                NSCursor.closedHand.push()
            }
            if dragged {
                var newOrigin = CGPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)
                if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
                    newOrigin.x = min(max(newOrigin.x, visible.minX + 6), visible.maxX - window.frame.width - 6)
                    newOrigin.y = min(max(newOrigin.y, visible.minY + 6), visible.maxY - window.frame.height - 6)
                }
                window.setFrameOrigin(newOrigin)
            }
        }

        if dragged {
            NSCursor.pop()
        } else {
            onClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        // Swallow right-click on puck.
    }
}
