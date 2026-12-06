import QuartzCore

@MainActor public final class SpotlightEffect: CursorEffect {
    public var settings: SpotlightSettings {
        didSet {
            guard settings != oldValue else { return }
            if surface.layer.superlayer != nil,
               settings.radius != oldValue.radius || settings.edgeSoftness != oldValue.edgeSoftness {
                updateGradient()
            }
            updateColor()
            if isEnabled { updateMask() }
        }
    }
    public private(set) var isEnabled: Bool

    private let surface = EffectLayer(name: "HaloEffects.Spotlight")
    private let cutout = CALayer()
    private let outside = CAShapeLayer()
    private let edge = CALayer()
    private var point: CGPoint?
    private var clearRadius: CGFloat = 0
    private var softRadius: CGFloat = 0
    private var maskBounds: CGRect?

    public init(settings: SpotlightSettings = .init(), enabled: Bool = false) {
        self.settings = settings
        isEnabled = enabled
        outside.fillColor = CGColor(gray: 1, alpha: 1)
        outside.fillRule = .evenOdd
        cutout.addSublayer(outside)
        cutout.addSublayer(edge)
        surface.layer.opacity = enabled ? 1 : 0
        surface.layer.layoutManager = SpotlightLayout(layer: surface.layer) { [weak self] in
            guard let self, self.maskBounds != self.surface.layer.bounds,
                  self.isEnabled || self.surface.layer.animation(forKey: "toggleFade") != nil else { return }
            self.updateMask()
        }
        updateColor()
    }

    public func attach(to layer: CALayer) {
        let needsGradient = surface.layer.superlayer == nil || surface.layer.contentsScale != layer.contentsScale
        surface.attach(to: layer)
        if needsGradient { updateGradient() }
        if isEnabled || surface.layer.animation(forKey: "toggleFade") != nil { updateMask() }
    }

    public func detach() {
        point = nil
        surface.detach()
        withoutImplicitAnimations {
            surface.layer.removeAllAnimations()
            surface.layer.mask = nil
        }
    }

    public func update(point: CGPoint, time: TimeInterval) {
        guard point.isFinite else { return }
        let changed = point != self.point
        self.point = point
        if isEnabled, changed || cutout.frame != surface.layer.bounds { updateMask() }
    }

    public func handleClick(button: CursorButton, point: CGPoint) {
        update(point: point, time: 0)
    }

    public func clearCursor() {
        guard point != nil else { return }
        point = nil
        if isEnabled { updateMask() }
    }

    public func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        if enabled { updateMask() }
        let layer = surface.layer
        let from = layer.presentation()?.opacity ?? layer.opacity
        let to: Float = enabled ? 1 : 0
        let duration = clamped(settings.fadeDuration, to: 0...10, fallback: 0.2)
        withoutImplicitAnimations {
            layer.removeAnimation(forKey: "toggleFade")
            layer.opacity = to
            if layer.superlayer != nil, from != to, duration > 0 {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = from
                fade.toValue = to
                fade.duration = duration
                layer.add(fade, forKey: "toggleFade")
            }
        }
    }

    private func updateColor() {
        let color = HexColor.parse(settings.colorHex) ?? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        let darkness = clamped(settings.darkness, to: 0...0.95, fallback: 0.6)
        withoutImplicitAnimations {
            surface.layer.backgroundColor = color.copy(alpha: color.alpha * darkness)
        }
    }

    private func updateMask() {
        let layer = surface.layer
        guard layer.superlayer != nil else { return }
        maskBounds = layer.bounds
        withoutImplicitAnimations {
            guard let point, layer.bounds.insetBy(dx: -softRadius, dy: -softRadius).contains(point) else {
                layer.mask = nil
                return
            }

            // The opaque part of the gradient overlaps the cutout by two points.
            // Combining them as a mask keeps the seam at the same darkness.
            let isSoft = edge.contents != nil
            let holeRadius = isSoft ? softRadius + 2 : clearRadius
            let path = CGMutablePath()
            path.addRect(layer.bounds)
            path.addEllipse(in: circle(center: point, diameter: holeRadius * 2))
            if cutout.frame != layer.bounds {
                cutout.frame = layer.bounds
                outside.frame = cutout.bounds
            }
            if outside.contentsScale != layer.contentsScale {
                outside.contentsScale = layer.contentsScale
            }
            outside.path = path
            edge.isHidden = !isSoft
            edge.frame = circle(center: point, diameter: (softRadius + 4) * 2)
            if layer.mask == nil { layer.mask = cutout }
        }
    }

    private func updateGradient() {
        clearRadius = clamped(settings.radius, to: 1...1200, fallback: 160)
        let softness = clamped(settings.edgeSoftness, to: 0...600, fallback: 40)
        softRadius = clearRadius + softness
        let scale = clamped(surface.layer.contentsScale, to: 1...3, fallback: 1)
        let image = softness > 0 ? Self.radialMask(clear: clearRadius, outer: softRadius, scale: scale) : nil
        withoutImplicitAnimations {
            edge.contentsScale = scale
            edge.contents = image
        }
    }

    private static func radialMask(clear: CGFloat, outer: CGFloat, scale: CGFloat) -> CGImage? {
        let diameter = (outer + 4) * 2
        // Bound the cached grayscale+alpha bitmap to 32 MiB.
        let pixels = min(Int(ceil(diameter * scale)), 4096)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let gradient = CGGradient(
            colorSpace: colorSpace, colorComponents: [1, 0, 1, 1], locations: [0, 1], count: 2
        ) else { return nil }

        let pixelsPerPoint = CGFloat(pixels) / diameter
        let center = CGPoint(x: CGFloat(pixels) / 2, y: CGFloat(pixels) / 2)
        context.drawRadialGradient(
            gradient, startCenter: center, startRadius: clear * pixelsPerPoint, endCenter: center,
            endRadius: outer * pixelsPerPoint, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        return context.makeImage()
    }
}

private final class SpotlightLayout: NSObject, CALayoutManager {
    private let modelLayerID: ObjectIdentifier
    private let onLayout: @MainActor @Sendable () -> Void

    init(layer: CALayer, onLayout: @escaping @MainActor @Sendable () -> Void) {
        modelLayerID = ObjectIdentifier(layer)
        self.onLayout = onLayout
    }

    func layoutSublayers(of layer: CALayer) {
        // Keep layout of presentation copies from accessing the main-actor model.
        guard ObjectIdentifier(layer) == modelLayerID else { return }
        MainActor.assumeIsolated(onLayout)
    }
}
