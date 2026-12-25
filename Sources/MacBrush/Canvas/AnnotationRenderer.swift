import AppKit
import CoreGraphics
import Foundation

enum AnnotationRenderer {
    static func drawBoardBackground(mode: BoardMode, in context: CGContext, bounds: CGRect) {
        switch mode {
        case .transparent:
            return

        case .whiteboard:
            context.saveGState()
            context.setFillColor(NSColor(srgbRed: 0.980, green: 0.980, blue: 0.988, alpha: 1.0).cgColor)
            context.fill(bounds)
            drawDotGrid(
                in: context,
                bounds: bounds,
                spacing: 28,
                radius: 1.15,
                color: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.09).cgColor
            )
            context.restoreGState()

        case .blackboard:
            context.saveGState()
            context.setFillColor(NSColor(srgbRed: 0.110, green: 0.118, blue: 0.141, alpha: 1.0).cgColor)
            context.fill(bounds)
            drawDotGrid(
                in: context,
                bounds: bounds,
                spacing: 28,
                radius: 1.15,
                color: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.08).cgColor
            )
            context.restoreGState()
        }
    }

    private static func drawDotGrid(
        in context: CGContext,
        bounds: CGRect,
        spacing: CGFloat,
        radius: CGFloat,
        color: CGColor
    ) {
        context.setFillColor(color)
        var y = bounds.minY + spacing
        while y < bounds.maxY {
            var x = bounds.minX + spacing
            while x < bounds.maxX {
                let dot = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                context.fillEllipse(in: dot)
                x += spacing
            }
            y += spacing
        }
    }

    static func draw(
        element: AnnotationElement,
        in context: CGContext,
        now: TimeInterval,
        isSelected: Bool
    ) {
        let opacity = element.alpha(at: now)
        guard opacity > 0.005 else { return }

        context.saveGState()
        context.setAlpha(opacity)

        switch element.kind {
        case .freehand(let points):
            drawFreehand(points: points, color: element.color, baseWidth: element.lineWidth, in: context)

        case .highlighter(let points):
            drawHighlighter(points: points, color: element.color, baseWidth: element.lineWidth, in: context)

        case .laser(let points):
            context.setAlpha(1.0)
            drawLaser(points: points, color: element.color, baseWidth: element.lineWidth, now: now, in: context)

        case .arrow(let start, let end):
            drawArrow(from: start, to: end, color: element.color, lineWidth: element.lineWidth, in: context)

        case .line(let start, let end):
            drawLine(from: start, to: end, color: element.color, lineWidth: element.lineWidth, in: context)

        case .rectangle(let rect):
            drawRectangle(rect: rect, color: element.color, lineWidth: element.lineWidth, filled: element.filled, in: context)

        case .ellipse(let rect):
            drawEllipse(rect: rect, color: element.color, lineWidth: element.lineWidth, filled: element.filled, in: context)

        case .text(let position, let content, let fontSize):
            drawText(content, at: position, fontSize: fontSize, color: element.color, in: context)

        case .stepBadge(let center, let number):
            drawStepBadge(number: number, center: center, color: element.color, lineWidth: element.lineWidth, in: context)

        case .mosaic(let rect, let seed):
            drawMosaic(rect: rect, seed: seed, in: context)
        }

        context.restoreGState()

        if isSelected {
            drawSelectionBox(around: element.boundingBox(), in: context)
        }
    }

    // MARK: - Freehand / Highlighter / Laser

    private static func drawFreehand(
        points: [StrokePoint],
        color: BrushColor,
        baseWidth: CGFloat,
        in context: CGContext
    ) {
        guard !points.isEmpty else { return }
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        if points.count == 1 {
            let r = baseWidth * 0.5
            let c = points[0].location
            context.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            return
        }

        if points.count == 2 {
            context.setLineWidth(baseWidth)
            context.move(to: points[0].location)
            context.addLine(to: points[1].location)
            context.strokePath()
            return
        }

        var prevWidth = baseWidth
        var prevMid = points[0].location
        for i in 1..<(points.count - 1) {
            let prev = points[i - 1]
            let curr = points[i]
            let next = points[i + 1]
            let nextMid = CGPoint(x: (curr.location.x + next.location.x) * 0.5, y: (curr.location.y + next.location.y) * 0.5)
            let w = StrokeSmoother.effectiveWidth(
                baseWidth: baseWidth,
                previous: prev,
                current: curr,
                smoothedPreviousWidth: prevWidth
            )
            context.beginPath()
            context.setLineWidth(w)
            context.move(to: prevMid)
            context.addQuadCurve(to: nextMid, control: curr.location)
            context.strokePath()

            prevMid = nextMid
            prevWidth = w
        }

        if let last = points.last {
            context.beginPath()
            context.setLineWidth(prevWidth)
            context.move(to: prevMid)
            context.addLine(to: last.location)
            context.strokePath()
        }
    }

    private static func drawHighlighter(
        points: [StrokePoint],
        color: BrushColor,
        baseWidth: CGFloat,
        in context: CGContext
    ) {
        guard !points.isEmpty else { return }
        let path = StrokeSmoother.smoothedPath(from: points)
        context.saveGState()
        context.setStrokeColor(color.nsColor.withAlphaComponent(0.35).cgColor)
        context.setLineCap(.square)
        context.setLineJoin(.round)
        context.setLineWidth(max(14.0, baseWidth * 3.8))
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
    }

    static func drawLaserTip(
        at center: CGPoint,
        color: BrushColor,
        baseWidth: CGFloat,
        in context: CGContext
    ) {
        context.saveGState()
        let glowRadius = max(7.0, baseWidth * 1.9)
        let coreRadius = max(3.5, baseWidth * 0.75)

        context.setShadow(offset: .zero, blur: 16.0, color: color.nsColor.withAlphaComponent(0.95).cgColor)
        context.setFillColor(color.nsColor.withAlphaComponent(0.45).cgColor)
        context.fillEllipse(in: CGRect(x: center.x - glowRadius, y: center.y - glowRadius, width: glowRadius * 2, height: glowRadius * 2))

        context.setShadow(offset: .zero, blur: 8.0, color: color.cgColor)
        context.setFillColor(NSColor.white.cgColor)
        context.fillEllipse(in: CGRect(x: center.x - coreRadius, y: center.y - coreRadius, width: coreRadius * 2, height: coreRadius * 2))
        context.restoreGState()
    }

    private static func drawLaser(
        points: [StrokePoint],
        color: BrushColor,
        baseWidth: CGFloat,
        now: TimeInterval,
        in context: CGContext
    ) {
        let trailLife: TimeInterval = 0.70
        let alive = points.filter { (now - $0.timestamp) <= trailLife }
        guard !alive.isEmpty else { return }

        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)

        if alive.count >= 2 {
            for i in 1..<alive.count {
                let p0 = alive[i - 1]
                let p1 = alive[i]
                let age = now - p1.timestamp
                let life = max(0.0, min(1.0, 1.0 - age / trailLife))
                let eased = life * life

                // Outer neon beam segment
                context.setShadow(offset: .zero, blur: 10.0 * eased, color: color.nsColor.withAlphaComponent(0.85 * eased).cgColor)
                context.setStrokeColor(color.nsColor.withAlphaComponent(0.55 * eased).cgColor)
                context.setLineWidth(max(1.5, baseWidth * 2.2 * eased))
                context.beginPath()
                context.move(to: p0.location)
                context.addLine(to: p1.location)
                context.strokePath()

                // Hot white inner core segment
                context.setShadow(offset: .zero, blur: 0, color: nil)
                context.setStrokeColor(NSColor.white.withAlphaComponent(0.92 * eased).cgColor)
                context.setLineWidth(max(0.8, baseWidth * 0.65 * eased))
                context.beginPath()
                context.move(to: p0.location)
                context.addLine(to: p1.location)
                context.strokePath()
            }
        }

        if let tip = alive.last?.location {
            drawLaserTip(at: tip, color: color, baseWidth: baseWidth, in: context)
        }
        context.restoreGState()
    }

    // MARK: - Vector Shapes

    private static func drawLine(
        from start: CGPoint,
        to end: CGPoint,
        color: BrushColor,
        lineWidth: CGFloat,
        in context: CGContext
    ) {
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.move(to: start)
        context.addLine(to: end)
        context.strokePath()
    }

    private static func drawArrow(
        from start: CGPoint,
        to end: CGPoint,
        color: BrushColor,
        lineWidth: CGFloat,
        in context: CGContext
    ) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 1 else { return }

        let angle = atan2(dy, dx)
        let headLength = min(length * 0.45, max(16.0, lineWidth * 4.2))
        let headWidth = headLength * 0.62

        let shaftEnd = CGPoint(
            x: end.x - cos(angle) * headLength * 0.68,
            y: end.y - sin(angle) * headLength * 0.68
        )

        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)

        context.move(to: start)
        context.addLine(to: shaftEnd)
        context.strokePath()

        let wing1 = CGPoint(
            x: end.x - cos(angle) * headLength + sin(angle) * headWidth * 0.5,
            y: end.y - sin(angle) * headLength - cos(angle) * headWidth * 0.5
        )
        let wing2 = CGPoint(
            x: end.x - cos(angle) * headLength - sin(angle) * headWidth * 0.5,
            y: end.y - sin(angle) * headLength + cos(angle) * headWidth * 0.5
        )
        let notch = CGPoint(
            x: end.x - cos(angle) * headLength * 0.78,
            y: end.y - sin(angle) * headLength * 0.78
        )

        context.beginPath()
        context.move(to: end)
        context.addLine(to: wing1)
        context.addLine(to: notch)
        context.addLine(to: wing2)
        context.closePath()
        context.fillPath()
    }

    private static func drawRectangle(
        rect rawRect: CGRect,
        color: BrushColor,
        lineWidth: CGFloat,
        filled: Bool,
        in context: CGContext
    ) {
        let rect = rawRect.standardized
        let radius = min(10.0, min(rect.width, rect.height) * 0.16)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

        if filled {
            context.setFillColor(color.nsColor.withAlphaComponent(0.22).cgColor)
            context.addPath(path)
            context.fillPath()
        }

        context.setStrokeColor(color.cgColor)
        context.setLineWidth(lineWidth)
        context.setLineJoin(.round)
        context.addPath(path)
        context.strokePath()
    }

    private static func drawEllipse(
        rect rawRect: CGRect,
        color: BrushColor,
        lineWidth: CGFloat,
        filled: Bool,
        in context: CGContext
    ) {
        let rect = rawRect.standardized
        if filled {
            context.setFillColor(color.nsColor.withAlphaComponent(0.22).cgColor)
            context.fillEllipse(in: rect)
        }
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(lineWidth)
        context.strokeEllipse(in: rect)
    }

    // MARK: - Text, Step Badge & Mosaic

    private static func drawText(
        _ text: String,
        at position: CGPoint,
        fontSize: CGFloat,
        color: BrushColor,
        in context: CGContext
    ) {
        guard !text.isEmpty else { return }
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color.nsColor
        ]
        let attrString = NSAttributedString(string: text, attributes: attributes)
        let textSize = attrString.size()

        let pillRect = CGRect(
            x: position.x - 8,
            y: position.y - 4,
            width: textSize.width + 16,
            height: textSize.height + 8
        )
        let pillBg = color.needsDarkBackground
            ? NSColor(srgbRed: 0.10, green: 0.10, blue: 0.13, alpha: 0.86)
            : NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.88)

        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 8, cornerHeight: 8, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 2), blur: 8, color: NSColor.black.withAlphaComponent(0.18).cgColor)
        context.setFillColor(pillBg.cgColor)
        context.addPath(pillPath)
        context.fillPath()
        context.restoreGState()

        context.setStrokeColor(color.nsColor.withAlphaComponent(0.32).cgColor)
        context.setLineWidth(1.0)
        context.addPath(pillPath)
        context.strokePath()

        attrString.draw(at: position)
    }

    private static func drawStepBadge(
        number: Int,
        center: CGPoint,
        color: BrushColor,
        lineWidth: CGFloat,
        in context: CGContext
    ) {
        let radius = max(15.0, lineWidth * 2.2 + 8.0)
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: NSColor.black.withAlphaComponent(0.28).cgColor)
        context.setFillColor(color.cgColor)
        context.fillEllipse(in: rect)
        context.restoreGState()

        context.setStrokeColor(NSColor.white.cgColor)
        context.setLineWidth(2.6)
        context.strokeEllipse(in: rect)

        let fontSize = radius * 1.05
        let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let label = "\(number)"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let attr = NSAttributedString(string: label, attributes: attributes)
        let size = attr.size()
        attr.draw(at: CGPoint(x: center.x - size.width * 0.5, y: center.y - size.height * 0.5 - 0.5))
    }

    private static func drawMosaic(
        rect rawRect: CGRect,
        seed: UInt64,
        in context: CGContext
    ) {
        let rect = rawRect.standardized
        guard rect.width >= 4, rect.height >= 4 else { return }

        let corner = min(8.0, min(rect.width, rect.height) * 0.2)
        let clipPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

        context.saveGState()
        context.addPath(clipPath)
        context.clip()

        let tileSize: CGFloat = 12.0
        var state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
        var y = rect.minY
        while y < rect.maxY {
            var x = rect.minX
            while x < rect.maxX {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let v = CGFloat((state >> 48) & 0xFF) / 255.0
                let shade = 0.22 + v * 0.54
                let tint = CGFloat((state >> 40) & 0xFF) / 255.0
                let r = shade + (tint - 0.5) * 0.08
                let g = shade + (tint - 0.5) * 0.06
                let b = shade + 0.05
                context.setFillColor(NSColor(srgbRed: r, green: g, blue: b, alpha: 0.96).cgColor)
                context.fill(CGRect(x: x, y: y, width: tileSize + 0.5, height: tileSize + 0.5))
                x += tileSize
            }
            y += tileSize
        }

        context.restoreGState()

        context.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
        context.setLineWidth(1.0)
        context.addPath(clipPath)
        context.strokePath()
    }

    // MARK: - Selection & Presentation Overlays

    static func drawSelectionBox(around rect: CGRect, in context: CGContext) {
        context.saveGState()
        let path = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        context.setStrokeColor(NSColor.systemBlue.cgColor)
        context.setLineWidth(1.6)
        context.setLineDash(phase: 0, lengths: [6, 4])
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
    }

    static func drawSpotlight(
        at center: CGPoint?,
        radius: CGFloat,
        in context: CGContext,
        bounds: CGRect
    ) {
        guard let center else { return }
        context.saveGState()

        let path = CGMutablePath()
        path.addRect(bounds)
        let cutout = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        path.addEllipse(in: cutout)

        context.setFillColor(NSColor.black.withAlphaComponent(0.58).cgColor)
        context.addPath(path)
        context.fillPath(using: .evenOdd)

        context.setStrokeColor(NSColor.white.withAlphaComponent(0.75).cgColor)
        context.setLineWidth(2.2)
        context.strokeEllipse(in: cutout)

        context.restoreGState()
    }

    static func drawCursorHalo(at center: CGPoint?, color: BrushColor, in context: CGContext) {
        guard let center else { return }
        let radius: CGFloat = 22.0
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.saveGState()
        context.setFillColor(color.nsColor.withAlphaComponent(0.16).cgColor)
        context.fillEllipse(in: rect)
        context.setStrokeColor(color.nsColor.withAlphaComponent(0.88).cgColor)
        context.setLineWidth(2.2)
        context.strokeEllipse(in: rect)
        context.restoreGState()
    }

    static func drawBrushSizePreview(
        at center: CGPoint?,
        lineWidth: CGFloat,
        color: BrushColor,
        alpha: CGFloat,
        in context: CGContext
    ) {
        guard let center, alpha > 0.01 else { return }
        let radius = max(3.0, lineWidth * 0.5)
        let circleRect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )

        context.saveGState()
        context.setAlpha(alpha)

        // Exact stroke diameter preview dot + subtle crisp rim
        context.setFillColor(color.nsColor.withAlphaComponent(0.45).cgColor)
        context.fillEllipse(in: circleRect)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.92).cgColor)
        context.setLineWidth(1.5)
        context.strokeEllipse(in: circleRect)

        // Compact numeric readout pill slightly offset from cursor
        let label = "\(Int(lineWidth.rounded()))px"
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        let attr = NSAttributedString(
            string: label,
            attributes: [.font: font, .foregroundColor: NSColor.white]
        )
        let textSize = attr.size()
        let pillWidth = textSize.width + 12
        let pillHeight = textSize.height + 6
        let pillRect = CGRect(
            x: center.x + radius + 10,
            y: center.y - pillHeight * 0.5,
            width: pillWidth,
            height: pillHeight
        )
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillHeight * 0.5, cornerHeight: pillHeight * 0.5, transform: nil)
        context.setFillColor(NSColor(srgbRed: 0.08, green: 0.085, blue: 0.105, alpha: 0.84).cgColor)
        context.addPath(pillPath)
        context.fillPath()
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
        context.setLineWidth(0.75)
        context.addPath(pillPath)
        context.strokePath()

        attr.draw(at: CGPoint(x: pillRect.minX + 6, y: pillRect.minY + 3))
        context.restoreGState()
    }

    static func drawClickRipples(_ ripples: [ClickRipple], in context: CGContext, now: TimeInterval) {
        for ripple in ripples {
            let p = ripple.progress(at: now)
            guard p < 1.0 else { continue }
            let eased = 1.0 - pow(1.0 - p, 2.0)
            let radius = 12.0 + eased * 38.0
            let alpha = (1.0 - p) * 0.85
            let rect = CGRect(
                x: ripple.center.x - radius,
                y: ripple.center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            context.saveGState()
            context.setStrokeColor(ripple.color.nsColor.withAlphaComponent(alpha).cgColor)
            context.setLineWidth(2.8 * (1.0 - p * 0.5))
            context.strokeEllipse(in: rect)
            context.restoreGState()
        }
    }
}
