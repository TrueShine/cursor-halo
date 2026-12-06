import QuartzCore

@MainActor public final class TrailEffect: CursorEffect {
    private struct Slot {
        let layer: CAShapeLayer
        var reusableAt = -Double.infinity
    }

    private static let markActions: [String: any CAAction] = [
        "bounds": NSNull(), "position": NSNull(), "transform": NSNull(), "zPosition": NSNull(),
        "cornerRadius": NSNull(), "backgroundColor": NSNull(), "fillColor": NSNull(), "path": NSNull(),
        "contentsScale": NSNull(),
    ]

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
    private let fade = CABasicAnimation(keyPath: "opacity")
    private let drift = CABasicAnimation(keyPath: "position")
    private var slots: [Slot] = []
    private var sequence: CGFloat = 0
    private var buffer = TrailPointBuffer()
    private var baseColor = CGColor(srgbRed: 1, green: 45/255, blue: 146/255, alpha: 1)
    private var palette: TrailPalette?
    private var palettePeriod: TimeInterval = 1.5
    private var lifetime: TimeInterval = 0.6
    private var interval: TimeInterval = 1 / 60
    private var width: CGFloat = 8
    private var size: CGFloat = 6
    private var opacity: Double = 0.8
    private var sparklePath: CGPath?

    public init(settings: TrailSettings = .init(), enabled: Bool = false) {
        self.settings = settings
        isEnabled = enabled
        fade.toValue = 0
        drift.timingFunction = CAMediaTimingFunction(name: .easeOut)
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
        let isLine = settings.style == .line
        if isLine, mark.start == nil { return }

        let color = palette?.color(at: time.truncatingRemainder(dividingBy: palettePeriod) / palettePeriod)
            ?? baseColor
        guard color.alpha > 0 else { return }

        let now = surface.layer.convertTime(CACurrentMediaTime(), from: nil)
        let index = acquireSlot(at: now)
        let layer = slots[index].layer
        let scale = surface.layer.contentsScale
        if layer.contentsScale != scale { layer.contentsScale = scale }
        if isLine, let start = mark.start {
            drawLine(on: layer, from: start, to: mark.end, color: color)
        } else {
            drawSparkle(on: layer, at: mark.end, color: color)
            let angle = time.truncatingRemainder(dividingBy: 1) * 23 * .pi
            drift.fromValue = mark.end
            drift.toValue = CGPoint(x: mark.end.x + cos(angle) * size * 2, y: mark.end.y + sin(angle) * size * 2)
        }

        sequence += 1
        layer.zPosition = sequence
        slots[index].reusableAt = now + lifetime
        if layer.superlayer == nil { surface.layer.addSublayer(layer) }
        if !isLine {
            drift.beginTime = now
            layer.add(drift, forKey: "drift")
        }
        fade.beginTime = now
        layer.add(fade, forKey: "lifetime")
    }

    private func applyStyle() {
        let rate = clamped(settings.particlesPerSecond, to: 1...120, fallback: 60)
        lifetime = clamped(settings.lifetime, to: 0.01...2, fallback: 0.6)
        // A tick just before the 60 Hz deadline can delay emission by another tick.
        let lineRate: Double = lifetime <= 1 / 30 ? 120 : 60
        interval = 1 / (settings.style == .line ? lineRate : rate)
        width = clamped(settings.lineWidth, to: 0.1...100, fallback: 8)
        let newSize = clamped(settings.particleSize, to: 0.1...100, fallback: 6)
        if newSize != size || sparklePath == nil {
            size = newSize
            sparklePath = makeSparklePath()
        }
        opacity = clamped(settings.opacity, to: 0...1, fallback: 0.8)
        baseColor = HexColor.parse(settings.colorHex) ?? CGColor(srgbRed: 1, green: 45/255, blue: 146/255, alpha: 1)
        if let preset = settings.gradientPreset {
            palette = TrailPalette.gradient(preset)
            palettePeriod = lifetime
        } else {
            palette = settings.rainbow ? .rainbow : nil
            palettePeriod = 1.5
        }
        fade.fromValue = opacity
        fade.duration = lifetime
        drift.duration = lifetime
    }

    private func drawLine(on layer: CAShapeLayer, from start: CGPoint, to end: CGPoint, color: CGColor) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        if layer.path != nil {
            layer.path = nil
            layer.fillColor = nil
        }
        // A rotated capsule has the same round caps as a stroked segment.
        layer.bounds = CGRect(x: 0, y: 0, width: hypot(dx, dy) + width, height: width)
        layer.position = CGPoint(x: start.x + dx / 2, y: start.y + dy / 2)
        if layer.cornerRadius != width / 2 { layer.cornerRadius = width / 2 }
        if layer.backgroundColor != color { layer.backgroundColor = color }
        layer.setAffineTransform(CGAffineTransform(rotationAngle: atan2(dy, dx)))
    }

    private func drawSparkle(on layer: CAShapeLayer, at point: CGPoint, color: CGColor) {
        if layer.cornerRadius != 0 {
            layer.cornerRadius = 0
            layer.backgroundColor = nil
            layer.setAffineTransform(.identity)
        }
        if layer.bounds.width != size || layer.bounds.height != size || layer.path == nil {
            layer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            layer.path = sparklePath
        }
        if layer.fillColor != color { layer.fillColor = color }
        layer.position = point
    }

    private func makeSparklePath() -> CGPath {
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

        return path
    }

    private func acquireSlot(at time: TimeInterval) -> Int {
        // Model opacity is zero once Core Animation finishes, so the slot can stay attached.
        if let index = slots.firstIndex(where: { $0.reusableAt <= time }) { return index }
        if slots.count == 256 {
            // Bound bursts even if event timestamps advance faster than the animation clock.
            return slots.indices.min { slots[$0].layer.zPosition < slots[$1].layer.zPosition }!
        }
        let layer = CAShapeLayer()
        layer.opacity = 0
        layer.actions = Self.markActions
        slots.append(Slot(layer: layer))
        return slots.count - 1
    }

    private func removeMarks() {
        for index in slots.indices {
            slots[index].reusableAt = -.infinity
            slots[index].layer.removeAllAnimations()
            slots[index].layer.removeFromSuperlayer()
        }
        sequence = 0
    }
}
