import QuartzCore

@MainActor public final class TrailEffect: CursorEffect {
    public var settings: TrailSettings {
        didSet {
            guard settings != oldValue else { return }
            applyStyle()
            if settings.style != oldValue.style {
                clearCursor()
                removeMarks()
            }
        }
    }
    public private(set) var isEnabled: Bool

    private let surface = EffectLayer(name: "HaloEffects.Trail")
    private var buffer = TrailPointBuffer()
    private var baseColor = CGColor(srgbRed: 1, green: 45/255, blue: 146/255, alpha: 1)
    private var lifetime: TimeInterval = 0.6
    private var interval: TimeInterval = 1 / 60
    private var width: CGFloat = 8
    private var size: CGFloat = 6
    private var opacity: Double = 0.8

    public init(settings: TrailSettings = .init(), enabled: Bool = false) {
        self.settings = settings
        isEnabled = enabled
        applyStyle()
    }

    public func attach(to layer: CALayer) {
        if surface.layer.superlayer !== layer {
            clearCursor()
            removeMarks()
        }
        surface.attach(to: layer)
    }

    public func detach() {
        clearCursor()
        removeMarks()
        surface.detach()
    }

    public func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        if !enabled {
            clearCursor()
            removeMarks()
        }
    }

    public func clearCursor() {
        buffer = TrailPointBuffer()
    }

    public func update(point: CGPoint, time: TimeInterval) {
        guard isEnabled, surface.layer.superlayer != nil, opacity > 0,
              let mark = buffer.record(point: point, time: time, interval: interval, lifetime: lifetime) else { return }

        let color = settings.rainbow ? rainbowColor(phase: time.truncatingRemainder(dividingBy: 1.5) / 1.5) : baseColor
        guard color.alpha > 0 else { return }

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = opacity
        fade.toValue = 0
        fade.duration = lifetime

        switch settings.style {
        case .line:
            guard let start = mark.start else { return }
            show(line(from: start, to: mark.end, color: color), animation: fade)
        case .sparkles:
            let particle = sparkle(at: mark.end, color: color)
            let angle = time.truncatingRemainder(dividingBy: 1) * 23 * .pi
            let drift = CABasicAnimation(keyPath: "position")
            drift.fromValue = mark.end
            drift.toValue = CGPoint(x: mark.end.x + cos(angle) * size * 2, y: mark.end.y + sin(angle) * size * 2)
            drift.duration = lifetime
            drift.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let group = CAAnimationGroup()
            group.duration = lifetime
            group.animations = [fade, drift]
            show(particle, animation: group)
        }
    }

    private func applyStyle() {
        let rate = clamped(settings.particlesPerSecond, to: 1...120, fallback: 60)
        interval = settings.style == .line ? 1 / 120 : 1 / rate
        lifetime = clamped(settings.lifetime, to: 0.01...2, fallback: 0.6)
        width = clamped(settings.lineWidth, to: 0.1...100, fallback: 8)
        size = clamped(settings.particleSize, to: 0.1...100, fallback: 6)
        opacity = clamped(settings.opacity, to: 0...1, fallback: 0.8)
        baseColor = HexColor.parse(settings.colorHex) ?? CGColor(srgbRed: 1, green: 45/255, blue: 146/255, alpha: 1)
    }

    private func line(from start: CGPoint, to end: CGPoint, color: CGColor) -> CAShapeLayer {
        let frame = CGRect(
            x: min(start.x, end.x) - width / 2, y: min(start.y, end.y) - width / 2,
            width: abs(start.x - end.x) + width, height: abs(start.y - end.y) + width
        )
        let path = CGMutablePath()
        path.move(to: CGPoint(x: start.x - frame.minX, y: start.y - frame.minY))
        path.addLine(to: CGPoint(x: end.x - frame.minX, y: end.y - frame.minY))

        let segment = CAShapeLayer()
        segment.frame = frame
        segment.path = path
        segment.fillColor = nil
        segment.strokeColor = color
        segment.lineWidth = width
        segment.lineCap = .round
        return segment
    }

    private func sparkle(at point: CGPoint, color: CGColor) -> CAShapeLayer {
        let path = CGMutablePath()
        let inset = size * 0.33
        let center = size / 2
        path.addLines(between: [
            CGPoint(x: center, y: size),
            CGPoint(x: size - inset, y: size - inset),
            CGPoint(x: size, y: center),
            CGPoint(x: size - inset, y: inset),
            CGPoint(x: center, y: 0),
            CGPoint(x: inset, y: inset),
            CGPoint(x: 0, y: center),
            CGPoint(x: inset, y: size - inset),
        ])
        path.closeSubpath()

        let particle = CAShapeLayer()
        particle.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        particle.position = point
        particle.path = path
        particle.fillColor = color
        return particle
    }

    private func show(_ mark: CAShapeLayer, animation: CAAnimation) {
        mark.contentsScale = surface.layer.contentsScale
        mark.opacity = 0
        if let marks = surface.layer.sublayers, marks.count >= 256 {
            marks.first?.removeFromSuperlayer()
        }
        animateAndRemove(animation, on: mark, in: surface.layer)
    }

    private func removeMarks() {
        surface.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
    }
}
