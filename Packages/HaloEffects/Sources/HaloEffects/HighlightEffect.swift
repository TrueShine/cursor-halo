import QuartzCore

@MainActor public final class HighlightEffect: CursorEffect {
    public var settings: HighlightSettings {
        didSet {
            guard settings != oldValue else { return }
            applyStyle()
            render()
        }
    }
    public private(set) var isEnabled: Bool

    private let surface = EffectLayer(name: "HaloEffects.Highlight")
    private let shape = CAShapeLayer()
    private var point: CGPoint?
    private var visibleOpacity: Float = 0

    public init(settings: HighlightSettings = .init(), enabled: Bool = true) {
        self.settings = settings
        isEnabled = enabled
        shape.isHidden = true
        surface.layer.addSublayer(shape)
        applyStyle()
    }

    public func attach(to layer: CALayer) {
        let moved = surface.layer.superlayer !== layer
        surface.attach(to: layer)
        withoutImplicitAnimations { shape.contentsScale = layer.contentsScale }
        if moved { render() }
    }

    public func detach() {
        clearCursor()
        surface.detach()
    }

    public func update(point: CGPoint, time: TimeInterval) {
        guard point.isFinite, point != self.point else { return }
        self.point = point
        if isEnabled { render() }
    }

    public func handleClick(button: CursorButton, point: CGPoint) {
        guard point.isFinite else { return }
        self.point = point
        if isEnabled { render() }
    }

    public func clearCursor() {
        guard point != nil else { return }
        point = nil
        render()
    }

    public func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        render()
    }

    private func render() {
        withoutImplicitAnimations {
            shape.removeAnimation(forKey: "idleFade")
            guard isEnabled, let point, surface.layer.superlayer != nil else {
                shape.isHidden = true
                return
            }

            shape.position = point
            shape.isHidden = false
            shape.opacity = visibleOpacity

            if let delay = settings.idleFadeDelay, visibleOpacity > 0 {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = visibleOpacity
                fade.toValue = 0
                fade.beginTime = shape.convertTime(
                    CACurrentMediaTime() + clamped(delay, to: 0...3600, fallback: 3), from: nil
                )
                fade.duration = clamped(settings.idleFadeDuration, to: 0.01...10, fallback: 0.3)
                fade.fillMode = .backwards
                shape.opacity = 0
                shape.add(fade, forKey: "idleFade")
            }
        }
    }

    private func applyStyle() {
        let diameter = clamped(settings.diameter, to: 1...2000, fallback: 56)
        let width = clamped(settings.ringWidth, to: 0.1...(diameter / 2), fallback: min(4, diameter / 2))
        let color = HexColor.parse(settings.colorHex) ?? CGColor(srgbRed: 1, green: 212/255, blue: 0, alpha: 1)
        let isRing = settings.shape == .ring
        let center = CGPoint(x: diameter / 2, y: diameter / 2)
        visibleOpacity = Float(clamped(settings.opacity, to: 0...1, fallback: 0.35))
        withoutImplicitAnimations {
            shape.bounds = CGRect(origin: .zero, size: CGSize(width: diameter, height: diameter))
            shape.path = CGPath(ellipseIn: circle(center: center, diameter: isRing ? diameter - width : diameter), transform: nil)
            shape.fillColor = isRing ? nil : color
            shape.strokeColor = isRing ? color : nil
            shape.lineWidth = width
        }
    }
}
