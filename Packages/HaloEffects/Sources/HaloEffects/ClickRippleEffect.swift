import AppKit
import QuartzCore

@MainActor public final class ClickRippleEffect: CursorEffect {
    public enum Direction: Sendable {
        case outward, inward

        public init?(button: CursorButton, reversed: Bool) {
            switch button {
            case .left: self = reversed ? .inward : .outward
            case .right: self = reversed ? .outward : .inward
            case .other: return nil
            }
        }

        public var scales: (start: Double, end: Double) {
            self == .outward ? (0.18, 1) : (1, 0.18)
        }
    }

    public var settings: ClickRippleSettings
    public private(set) var isEnabled: Bool

    private let surface = EffectLayer(name: "HaloEffects.ClickRipple")

    public init(settings: ClickRippleSettings = .init(), enabled: Bool = true) {
        self.settings = settings
        isEnabled = enabled
    }

    public func attach(to layer: CALayer) {
        if surface.layer.superlayer !== layer { removeRipples() }
        surface.attach(to: layer)
    }

    public func detach() {
        removeRipples()
        surface.detach()
    }

    public func update(point: CGPoint, time: TimeInterval) {}

    public func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        if !enabled { removeRipples() }
    }

    public func handleClick(button: CursorButton, point: CGPoint) {
        guard isEnabled, point.isFinite, surface.layer.superlayer != nil,
              let direction = Direction(button: button, reversed: settings.reversesDirections) else { return }
        let isLeft = button == .left
        let color: CGColor
        if isLeft {
            color = HexColor.parse(settings.leftColorHex) ?? CGColor(srgbRed: 10/255, green: 132/255, blue: 1, alpha: 1)
        } else {
            color = HexColor.parse(settings.rightColorHex) ?? CGColor(srgbRed: 1, green: 159/255, blue: 10/255, alpha: 1)
        }

        let diameter = clamped(settings.maximumDiameter, to: 1...2000, fallback: 120)
        let width = clamped(settings.lineWidth, to: 0.1...(diameter / 2), fallback: min(4, diameter / 2))
        let duration = clamped(settings.duration, to: 0.01...10, fallback: 0.5)
        let opacity = clamped(settings.opacity, to: 0...1, fallback: 0.8)
        guard opacity > 0, color.alpha > 0 || settings.rainbow else { return }

        let ring = CAShapeLayer()
        ring.contentsScale = surface.layer.contentsScale
        ring.bounds = CGRect(origin: .zero, size: CGSize(width: diameter, height: diameter))
        ring.position = point
        ring.path = CGPath(ellipseIn: circle(center: CGPoint(x: diameter / 2, y: diameter / 2), diameter: diameter - width), transform: nil)
        ring.lineWidth = width
        ring.fillColor = nil
        ring.strokeColor = color
        ring.opacity = 0

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = direction.scales.start
        scale.toValue = direction.scales.end
        scale.duration = duration
        scale.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = opacity
        fade.toValue = 0
        fade.duration = duration

        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = duration
        if settings.rainbow {
            let hues = CAKeyframeAnimation(keyPath: "strokeColor")
            let offset = isLeft ? 0.6 : 0.1
            hues.values = (0...6).map { rainbowColor(phase: offset + Double($0) / 6) }
            hues.duration = duration
            group.animations?.append(hues)
        }

        // Keep burst input bounded even while WindowServer is catching up.
        if let ripples = surface.layer.sublayers, ripples.count >= 64 {
            ripples.first?.removeFromSuperlayer()
        }
        animateAndRemove(group, on: ring, in: surface.layer)
    }

    private func removeRipples() {
        surface.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
    }
}

@MainActor func rainbowColor(phase: Double) -> CGColor {
    NSColor(calibratedHue: phase - floor(phase), saturation: 0.8, brightness: 1, alpha: 1).cgColor
}
