import CoreGraphics
import Foundation

enum StrokeSmoother {
    static func smoothedPath(from points: [StrokePoint]) -> CGMutablePath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first.location)

        if points.count == 1 {
            path.addLine(to: CGPoint(x: first.location.x + 0.25, y: first.location.y + 0.25))
            return path
        }

        if points.count == 2 {
            path.addLine(to: points[1].location)
            return path
        }

        for i in 1..<(points.count - 1) {
            let current = points[i].location
            let next = points[i + 1].location
            let mid = CGPoint(x: (current.x + next.x) * 0.5, y: (current.y + next.y) * 0.5)
            path.addQuadCurve(to: mid, control: current)
        }

        if let last = points.last {
            path.addLine(to: last.location)
        }
        return path
    }

    /// Computes dynamic stroke width from tablet/trackpad pressure when present,
    /// otherwise simulates ink taper inversely from pointer velocity.
    static func effectiveWidth(
        baseWidth: CGFloat,
        previous: StrokePoint,
        current: StrokePoint,
        smoothedPreviousWidth: CGFloat
    ) -> CGFloat {
        let target: CGFloat
        if current.pressure > 0.01 {
            let clampedPressure = min(1.0, max(0.15, current.pressure))
            target = baseWidth * (0.45 + clampedPressure * 1.15)
        } else {
            let dt = max(0.004, current.timestamp - previous.timestamp)
            let dist = hypot(current.location.x - previous.location.x, current.location.y - previous.location.y)
            let velocity = dist / CGFloat(dt) // points per second
            let normalized = min(1.0, max(0.0, velocity / 1800.0))
            let factor = 1.28 - normalized * 0.62 // slow = thicker (1.28x), fast = thinner (0.66x)
            target = baseWidth * factor
        }
        // Exponential moving average to eliminate jitter
        return smoothedPreviousWidth * 0.68 + target * 0.32
    }

    /// Snaps a line/arrow endpoint to 15-degree increments relative to start.
    static func snapLine(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0.5 else { return end }
        let angle = atan2(dy, dx)
        let increment = CGFloat.pi / 12.0 // 15°
        let snapped = (angle / increment).rounded() * increment
        return CGPoint(
            x: start.x + cos(snapped) * length,
            y: start.y + sin(snapped) * length
        )
    }

    /// Constrains rectangle/ellipse drag to a 1:1 square/circle anchored at start.
    static func snapSquareRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let side = max(abs(dx), abs(dy))
        let signedX = dx >= 0 ? side : -side
        let signedY = dy >= 0 ? side : -side
        return CGRect(
            x: min(start.x, start.x + signedX),
            y: min(start.y, start.y + signedY),
            width: side,
            height: side
        )
    }

    static func normalizedRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }
}
