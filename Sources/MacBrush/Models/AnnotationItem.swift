import CoreGraphics
import Foundation
import QuartzCore

struct StrokePoint: Equatable {
    var location: CGPoint
    var pressure: CGFloat
    var timestamp: TimeInterval
}

struct ClickRipple: Identifiable {
    let id: UUID
    let center: CGPoint
    let createdAt: TimeInterval
    let color: BrushColor
    let duration: TimeInterval = 0.55

    func progress(at now: TimeInterval) -> CGFloat {
        let elapsed = now - createdAt
        return CGFloat(max(0.0, min(1.0, elapsed / duration)))
    }

    func isExpired(at now: TimeInterval) -> Bool {
        (now - createdAt) >= duration
    }
}

struct AnnotationElement: Identifiable {
    enum Kind {
        case freehand([StrokePoint])
        case highlighter([StrokePoint])
        case laser([StrokePoint])
        case arrow(start: CGPoint, end: CGPoint)
        case line(start: CGPoint, end: CGPoint)
        case rectangle(CGRect)
        case ellipse(CGRect)
        case text(position: CGPoint, content: String, fontSize: CGFloat)
        case stepBadge(center: CGPoint, number: Int)
        case mosaic(CGRect, seed: UInt64)
    }

    let id: UUID
    var kind: Kind
    var color: BrushColor
    var lineWidth: CGFloat
    var createdAt: TimeInterval
    var fadeDuration: TimeInterval?
    var filled: Bool

    init(
        id: UUID = UUID(),
        kind: Kind,
        color: BrushColor,
        lineWidth: CGFloat,
        createdAt: TimeInterval = CACurrentMediaTime(),
        fadeDuration: TimeInterval? = nil,
        filled: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.color = color
        self.lineWidth = lineWidth
        self.createdAt = createdAt
        self.fadeDuration = fadeDuration
        self.filled = filled
    }

    func alpha(at now: TimeInterval) -> CGFloat {
        guard let fadeDuration else { return 1.0 }
        let elapsed = now - createdAt
        if elapsed >= fadeDuration {
            return 0.0
        }
        let fadeWindow: TimeInterval = min(0.6, fadeDuration * 0.45)
        let holdTime = fadeDuration - fadeWindow
        if elapsed <= holdTime {
            return 1.0
        }
        let ratio = (elapsed - holdTime) / max(0.001, fadeWindow)
        let eased = 1.0 - (ratio * ratio)
        return CGFloat(max(0.0, min(1.0, eased)))
    }

    func isExpired(at now: TimeInterval) -> Bool {
        guard let fadeDuration else { return false }
        return (now - createdAt) >= fadeDuration
    }

    func boundingBox() -> CGRect {
        switch kind {
        case .freehand(let points), .highlighter(let points), .laser(let points):
            guard let first = points.first else { return .zero }
            var minX = first.location.x
            var maxX = first.location.x
            var minY = first.location.y
            var maxY = first.location.y
            for p in points.dropFirst() {
                minX = min(minX, p.location.x)
                maxX = max(maxX, p.location.x)
                minY = min(minY, p.location.y)
                maxY = max(maxY, p.location.y)
            }
            let pad = max(8.0, lineWidth * 1.4)
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                .insetBy(dx: -pad, dy: -pad)

        case .arrow(let start, let end), .line(let start, let end):
            let minX = min(start.x, end.x)
            let minY = min(start.y, end.y)
            let pad = max(10.0, lineWidth * 2.2)
            return CGRect(x: minX, y: minY, width: abs(end.x - start.x), height: abs(end.y - start.y))
                .insetBy(dx: -pad, dy: -pad)

        case .rectangle(let rect), .ellipse(let rect), .mosaic(let rect, _):
            let std = rect.standardized
            return std.insetBy(dx: -max(6.0, lineWidth), dy: -max(6.0, lineWidth))

        case .text(let position, let content, let fontSize):
            let width = max(48.0, CGFloat(content.count) * fontSize * 0.68 + 20.0)
            let height = fontSize * 1.55 + 10.0
            return CGRect(x: position.x - 8, y: position.y - 4, width: width, height: height)

        case .stepBadge(let center, _):
            let radius = max(15.0, lineWidth * 2.2 + 8.0)
            return CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        }
    }

    func hitTest(point: CGPoint, tolerance: CGFloat = 12.0) -> Bool {
        switch kind {
        case .freehand(let points), .highlighter(let points), .laser(let points):
            let effectiveTol = tolerance + lineWidth * 0.7
            if points.count == 1, let only = points.first {
                return hypot(point.x - only.location.x, point.y - only.location.y) <= effectiveTol
            }
            for i in 1..<points.count {
                if Self.distanceFromPoint(point, toSegmentStart: points[i - 1].location, end: points[i].location) <= effectiveTol {
                    return true
                }
            }
            return false

        case .arrow(let start, let end), .line(let start, let end):
            return Self.distanceFromPoint(point, toSegmentStart: start, end: end) <= (tolerance + lineWidth * 0.8)

        case .rectangle(let rawRect):
            let rect = rawRect.standardized
            if filled {
                return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
            }
            let outer = rect.insetBy(dx: -tolerance, dy: -tolerance)
            let inner = rect.insetBy(dx: tolerance, dy: tolerance)
            return outer.contains(point) && (inner.isNull || inner.isEmpty || !inner.contains(point))

        case .ellipse(let rawRect):
            let rect = rawRect.standardized
            guard rect.width > 1 && rect.height > 1 else {
                return hypot(point.x - rect.midX, point.y - rect.midY) <= tolerance
            }
            let rx = rect.width / 2.0
            let ry = rect.height / 2.0
            let nx = (point.x - rect.midX) / rx
            let ny = (point.y - rect.midY) / ry
            let dist = hypot(nx, ny)
            if filled {
                return dist <= 1.0 + (tolerance / max(1.0, min(rx, ry)))
            }
            let band = tolerance / max(1.0, min(rx, ry))
            return abs(dist - 1.0) <= band

        case .text:
            return boundingBox().insetBy(dx: -4, dy: -4).contains(point)

        case .stepBadge(let center, _):
            let radius = max(15.0, lineWidth * 2.2 + 8.0) + tolerance * 0.4
            return hypot(point.x - center.x, point.y - center.y) <= radius

        case .mosaic(let rawRect, _):
            return rawRect.standardized.insetBy(dx: -4, dy: -4).contains(point)
        }
    }

    mutating func translate(by delta: CGSize) {
        switch kind {
        case .freehand(var points):
            for i in points.indices {
                points[i].location.x += delta.width
                points[i].location.y += delta.height
            }
            kind = .freehand(points)

        case .highlighter(var points):
            for i in points.indices {
                points[i].location.x += delta.width
                points[i].location.y += delta.height
            }
            kind = .highlighter(points)

        case .laser(var points):
            for i in points.indices {
                points[i].location.x += delta.width
                points[i].location.y += delta.height
            }
            kind = .laser(points)

        case .arrow(let start, let end):
            kind = .arrow(
                start: CGPoint(x: start.x + delta.width, y: start.y + delta.height),
                end: CGPoint(x: end.x + delta.width, y: end.y + delta.height)
            )

        case .line(let start, let end):
            kind = .line(
                start: CGPoint(x: start.x + delta.width, y: start.y + delta.height),
                end: CGPoint(x: end.x + delta.width, y: end.y + delta.height)
            )

        case .rectangle(let rect):
            kind = .rectangle(rect.offsetBy(dx: delta.width, dy: delta.height))

        case .ellipse(let rect):
            kind = .ellipse(rect.offsetBy(dx: delta.width, dy: delta.height))

        case .text(let position, let content, let fontSize):
            kind = .text(
                position: CGPoint(x: position.x + delta.width, y: position.y + delta.height),
                content: content,
                fontSize: fontSize
            )

        case .stepBadge(let center, let number):
            kind = .stepBadge(
                center: CGPoint(x: center.x + delta.width, y: center.y + delta.height),
                number: number
            )

        case .mosaic(let rect, let seed):
            kind = .mosaic(rect.offsetBy(dx: delta.width, dy: delta.height), seed: seed)
        }
    }

    private static func distanceFromPoint(_ p: CGPoint, toSegmentStart a: CGPoint, end b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSq = dx * dx + dy * dy
        if lengthSq < 0.0001 {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0.0, min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSq))
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        return hypot(p.x - projX, p.y - projY)
    }
}
