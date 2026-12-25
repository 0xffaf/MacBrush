import SwiftUI

struct ShortcutsHUDView: View {
    @ObservedObject var state: AnnotationState

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "keyboard")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(red: 0.0, green: 0.478, blue: 1.0))
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(red: 0.0, green: 0.478, blue: 1.0).opacity(0.12))
                    )
                Text("MacBrush 快捷键")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(red: 0.11, green: 0.11, blue: 0.13).opacity(0.92))
                Spacer()
                Button {
                    state.setShortcutsHUDVisible(false)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color.black.opacity(0.55))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.black.opacity(0.07)))
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .top, spacing: 26) {
                shortcutColumn(
                    title: "全局热键",
                    items: [
                        ("⌃⌥A", "切换绘制模式"),
                        ("⌃⌥G", "回到正常状态"),
                        ("⌃⌥L", "聚光灯模式"),
                        ("⌃⌥W", "循环白板 / 黑板"),
                        ("⌃⌥X", "清空全部标注")
                    ]
                )

                shortcutColumn(
                    title: "工具与配色",
                    items: [
                        ("F / P", "画笔"),
                        ("H / L", "荧光笔 / 激光笔"),
                        ("A / I", "箭头 / 直线"),
                        ("R / C", "矩形 / 圆形"),
                        ("T / N", "文字 / 序号徽章"),
                        ("M", "马赛克遮挡"),
                        ("V / E", "移动标注 / 橡皮"),
                        ("1 – 6", "预设色 / 彩虹色"),
                        ("[ / ] / 滚轮", "减小 / 增大线宽")
                    ]
                )

                shortcutColumn(
                    title: "修饰键与操作",
                    items: [
                        ("⇧", "15° 吸附 / 正圆正方"),
                        ("⌥", "矩形圆形半透明填充"),
                        ("⌘", "临时移动标注"),
                        ("⌃", "临时自动渐隐"),
                        ("W / B", "白板 / 黑板开关"),
                        ("S / G", "聚光灯 / 回到正常"),
                        ("⌘Z / ⇧⌘Z", "撤销 / 重做"),
                        ("⌘S / ⇧⌘C", "保存 / 复制 PNG"),
                        ("Tab / ?", "工具栏 / 本指南"),
                        ("X / ⌫ / Esc", "清屏 / 关闭 / 正常")
                    ]
                )
            }
        }
        .padding(24)
        .environment(\.colorScheme, .light)
        .fixedSize()
    }

    private func shortcutColumn(title: String, items: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.4)
                .foregroundColor(Color.black.opacity(0.45))
                .padding(.bottom, 2)

            ForEach(Array(items.enumerated()), id: \.offset) { _, pair in
                HStack(spacing: 10) {
                    Text(pair.0)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundColor(Color(red: 0.11, green: 0.11, blue: 0.13).opacity(0.86))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(Color.black.opacity(0.06))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                        .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
                                )
                        )
                        .frame(minWidth: 78, alignment: .leading)

                    Text(pair.1)
                        .font(.system(size: 12))
                        .foregroundColor(Color(red: 0.11, green: 0.11, blue: 0.13).opacity(0.82))
                }
            }
        }
    }
}
