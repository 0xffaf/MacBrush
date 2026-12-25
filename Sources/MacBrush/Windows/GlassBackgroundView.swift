import AppKit
import SwiftUI

/// Native AppKit bright frosted-glass backing view (`NSVisualEffectView`, `.aqua`, `.active`)
/// paired with a clean translucent white tint and dual-layer machined specular rim
/// so it looks crisp on BOTH dark wallpapers and bright white documents, with zero flicker.
@MainActor
final class GlassBackgroundView: NSVisualEffectView {
    private let tintLayer = CALayer()
    private let innerRimLayer = CAShapeLayer()
    private let outerBorderLayer = CAShapeLayer()
    private var cornerRadius: CGFloat
    private var isCapsule: Bool
    private var lastMaskSize: CGSize = .zero

    init(cornerRadius: CGFloat, isCapsule: Bool = false, tintAlpha: CGFloat = 0.64) {
        self.cornerRadius = cornerRadius
        self.isCapsule = isCapsule
        super.init(frame: .zero)

        self.appearance = NSAppearance(named: .aqua)
        self.material = .popover
        self.blendingMode = .behindWindow
        self.state = .active
        self.isEmphasized = true
        self.wantsLayer = true

        tintLayer.backgroundColor = NSColor(srgbRed: 0.975, green: 0.980, blue: 0.992, alpha: tintAlpha).cgColor
        tintLayer.actions = ["bounds": NSNull(), "position": NSNull(), "path": NSNull()]
        layer?.addSublayer(tintLayer)

        innerRimLayer.fillColor = NSColor.clear.cgColor
        innerRimLayer.strokeColor = NSColor.white.withAlphaComponent(0.72).cgColor
        innerRimLayer.lineWidth = 1.0
        innerRimLayer.actions = ["bounds": NSNull(), "position": NSNull(), "path": NSNull()]
        layer?.addSublayer(innerRimLayer)

        outerBorderLayer.fillColor = NSColor.clear.cgColor
        outerBorderLayer.strokeColor = NSColor.black.withAlphaComponent(0.10).cgColor
        outerBorderLayer.lineWidth = 0.75
        outerBorderLayer.actions = ["bounds": NSNull(), "position": NSNull(), "path": NSNull()]
        layer?.addSublayer(outerBorderLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        guard bounds.width > 2 && bounds.height > 2 else { return }

        let effectiveRadius = isCapsule ? (bounds.height * 0.5) : min(cornerRadius, min(bounds.width, bounds.height) * 0.5)
        if lastMaskSize != bounds.size {
            self.maskImage = Self.makeRoundedMask(size: bounds.size, radius: effectiveRadius)
            lastMaskSize = bounds.size
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = bounds
        tintLayer.cornerRadius = effectiveRadius
        tintLayer.cornerCurve = .continuous

        let innerBounds = bounds.insetBy(dx: 1.0, dy: 1.0)
        let innerRadius = max(0, effectiveRadius - 1.0)
        innerRimLayer.frame = bounds
        innerRimLayer.path = CGPath(
            roundedRect: innerBounds,
            cornerWidth: innerRadius,
            cornerHeight: innerRadius,
            transform: nil
        )

        let outerBounds = bounds.insetBy(dx: 0.4, dy: 0.4)
        let outerRadius = max(0, effectiveRadius - 0.4)
        outerBorderLayer.frame = bounds
        outerBorderLayer.path = CGPath(
            roundedRect: outerBounds,
            cornerWidth: outerRadius,
            cornerHeight: outerRadius,
            transform: nil
        )
        CATransaction.commit()
    }

    private static func makeRoundedMask(size: CGSize, radius: CGFloat) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            path.fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}
