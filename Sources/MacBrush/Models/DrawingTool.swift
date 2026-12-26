import AppKit
import SwiftUI

enum ToolGroup: String, CaseIterable, Identifiable {
    case stroke
    case shape
    case annotation
    case erase

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .stroke: return "画笔组"
        case .shape: return "图形组"
        case .annotation: return "标注组"
        case .erase: return "消除组"
        }
    }

    var defaultTool: DrawingTool {
        switch self {
        case .stroke: return .pen
        case .shape: return .arrow
        case .annotation: return .text
        case .erase: return .eraser
        }
    }

    var tools: [DrawingTool] {
        switch self {
        case .stroke: return [.pen, .highlighter, .laser]
        case .shape: return [.arrow, .rectangle, .ellipse, .line]
        case .annotation: return [.text, .stepBadge]
        case .erase: return [.eraser]
        }
    }
}

enum DrawingTool: String, CaseIterable, Identifiable {
    case pen
    case highlighter
    case laser
    case arrow
    case line
    case rectangle
    case ellipse
    case text
    case stepBadge
    case mosaic
    case select
    case eraser

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pen: return "画笔"
        case .highlighter: return "荧光笔"
        case .laser: return "激光笔"
        case .arrow: return "箭头"
        case .line: return "直线"
        case .rectangle: return "矩形"
        case .ellipse: return "圆形"
        case .text: return "文字"
        case .stepBadge: return "序号"
        case .mosaic: return "马赛克"
        case .select: return "移动标注"
        case .eraser: return "橡皮擦"
        }
    }

    var group: ToolGroup? {
        switch self {
        case .pen, .highlighter, .laser: return .stroke
        case .arrow, .rectangle, .ellipse, .line: return .shape
        case .text, .stepBadge: return .annotation
        case .eraser: return .erase
        case .mosaic, .select: return nil
        }
    }

    var supportsAutoFade: Bool {
        switch self {
        case .pen, .highlighter, .arrow, .line, .rectangle, .ellipse, .text, .stepBadge:
            return true
        case .laser, .mosaic, .select, .eraser:
            return false
        }
    }

    static let primaryTools: [DrawingTool] = [
        .pen, .highlighter, .laser, .arrow, .rectangle, .text, .stepBadge, .eraser
    ]

    static let extraTools: [DrawingTool] = [
        .mosaic, .select
    ]

    var systemImage: String {
        switch self {
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .laser: return "smallcircle.filled.circle"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "t.square"
        case .stepBadge: return "1.circle.fill"
        case .mosaic: return "checkerboard.rectangle"
        case .select: return "arrow.up.and.down.and.arrow.left.and.right"
        case .eraser: return "eraser.fill"
        }
    }

    var shortcutKey: String {
        switch self {
        case .pen: return "F"
        case .highlighter: return "H"
        case .laser: return "L"
        case .arrow: return "A"
        case .line: return "I"
        case .rectangle: return "R"
        case .ellipse: return "C"
        case .text: return "T"
        case .stepBadge: return "N"
        case .mosaic: return "M"
        case .select: return "V"
        case .eraser: return "E"
        }
    }

    var tooltip: String {
        "\(displayName) (\(shortcutKey))"
    }
}

enum BoardMode: String, CaseIterable, Identifiable {
    case transparent
    case whiteboard
    case blackboard

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .transparent: return "透明覆盖"
        case .whiteboard: return "白板"
        case .blackboard: return "黑板"
        }
    }

    var systemImage: String {
        switch self {
        case .transparent: return "rectangle.dashed"
        case .whiteboard: return "rectangle.fill"
        case .blackboard: return "rectangle.inset.filled"
        }
    }

    func next() -> BoardMode {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .transparent }
        return all[(idx + 1) % all.count]
    }
}

struct BrushColor: Equatable, Identifiable {
    let id: Int
    let name: String
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let alpha: CGFloat
    let isRainbow: Bool

    init(
        id: Int,
        name: String,
        red: CGFloat,
        green: CGFloat,
        blue: CGFloat,
        alpha: CGFloat = 1.0,
        isRainbow: Bool = false
    ) {
        self.id = id
        self.name = name
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
        self.isRainbow = isRainbow
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    var luminance: CGFloat {
        0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    var needsDarkBackground: Bool {
        luminance > 0.68
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: Double(red), green: Double(green), blue: Double(blue), opacity: Double(alpha))
    }

    var cgColor: CGColor {
        nsColor.cgColor
    }

    static let presets: [BrushColor] = [
        BrushColor(id: 1, name: "红色", red: 1.0, green: 0.231, blue: 0.188),
        BrushColor(id: 2, name: "橙色", red: 1.0, green: 0.584, blue: 0.0),
        BrushColor(id: 3, name: "黄色", red: 1.0, green: 0.800, blue: 0.0),
        BrushColor(id: 4, name: "绿色", red: 0.204, green: 0.780, blue: 0.349),
        BrushColor(id: 5, name: "蓝色", red: 0.0, green: 0.478, blue: 1.0),
        BrushColor(id: 6, name: "彩虹", red: 0.686, green: 0.322, blue: 0.871, isRainbow: true)
    ]

    static func fromHue(index: Int) -> BrushColor {
        let hue = CGFloat((index * 47) % 360) / 360.0
        let ns = NSColor(hue: hue, saturation: 0.86, brightness: 0.96, alpha: 1.0)
            .usingColorSpace(.sRGB) ?? NSColor.systemPurple
        return BrushColor(
            id: 6,
            name: "彩虹",
            red: ns.redComponent,
            green: ns.greenComponent,
            blue: ns.blueComponent,
            alpha: 1.0,
            isRainbow: true
        )
    }
}
