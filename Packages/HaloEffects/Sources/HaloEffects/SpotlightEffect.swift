import QuartzCore

@MainActor public final class SpotlightEffect: CursorEffect {
    private static let tileBorder: CGFloat = 4

    public var settings: SpotlightSettings {
        didSet {
            guard settings != oldValue else { return }
            if surface.layer.superlayer != nil,
               settings.radius != oldValue.radius || settings.edgeSoftness != oldValue.edgeSoftness {
                updateTile()
            }
            updateColor()
            if isEnabled { updateMask() }
        }
    }
    public private(set) var isEnabled: Bool

    private let surface = EffectLayer(name: "HaloEffects.Spotlight")
    private let cutout = CALayer()
    private let covers = (0..<4).map { _ in CALayer() }
    private let tile = CALayer()
    private let hardCutout = CAShapeLayer()
    private var point: CGPoint?
    private var softRadius: CGFloat = 0
    private var maskBounds: CGRect?

    public init(settings: SpotlightSettings = .init(), enabled: Bool = false) {
        self.settings = settings
        isEnabled = enabled
        let opaque = CGColor(gray: 1, alpha: 1)
        let geometryActions = ["bounds": NSNull(), "position": NSNull()]
        cutout.actions = geometryActions
        cutout.masksToBounds = true
        tile.actions = geometryActions
        hardCutout.fillColor = opaque
        hardCutout.fillRule = .evenOdd
        tile.addSublayer(hardCutout)
        for cover in covers {
            cover.backgroundColor = opaque
            tile.addSublayer(cover)
        }
        cutout.addSublayer(tile)
        surface.layer.actions = ["mask": NSNull()]
        surface.layer.opacity = enabled ? 1 : 0
        surface.layer.layoutManager = SpotlightLayout(layer: surface.layer) { [weak self] in
            guard let self, self.maskBounds != self.surface.layer.bounds,
                  self.isEnabled || self.surface.layer.animation(forKey: "toggleFade") != nil else { return }
            self.updateMask()
        }
        updateColor()
    }

    public func attach(to layer: CALayer) {
        let needsTile = surface.layer.superlayer == nil || surface.layer.contentsScale != layer.contentsScale
        surface.attach(to: layer)
        if needsTile { updateTile() }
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
        if isEnabled, changed || maskBounds != surface.layer.bounds { updateMask() }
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
        let bounds = layer.bounds
        if bounds != maskBounds {
            maskBounds = bounds
            withoutImplicitAnimations {
                cutout.bounds = bounds
                cutout.position = CGPoint(x: bounds.midX, y: bounds.midY)
                sizeCovers(for: bounds.size)
            }
        }
        guard let point, bounds.insetBy(dx: -softRadius, dy: -softRadius).contains(point) else {
            if layer.mask != nil { layer.mask = nil }
            return
        }

        tile.position = point
        if layer.mask == nil { layer.mask = cutout }
    }

    private func sizeCovers(for size: CGSize) {
        let diameter = tile.bounds.width
        let width = size.width
        let height = size.height
        let overlap = Self.tileBorder / 2
        // Each cover extends one overlay dimension past the tile and overlaps its opaque border.
        covers[0].frame = CGRect(x: -width, y: -height, width: diameter + 2 * width, height: height + overlap)
        covers[1].frame = CGRect(
            x: -width, y: diameter - overlap, width: diameter + 2 * width, height: height + overlap
        )
        covers[2].frame = CGRect(x: -width, y: overlap / 2, width: width + overlap, height: diameter - overlap)
        covers[3].frame = CGRect(
            x: diameter - overlap, y: overlap / 2, width: width + overlap, height: diameter - overlap
        )
    }

    private func updateTile() {
        let clearRadius = clamped(settings.radius, to: 1...1200, fallback: 160)
        let softness = clamped(settings.edgeSoftness, to: 0...600, fallback: 40)
        softRadius = clearRadius + softness
        let scale = clamped(surface.layer.contentsScale, to: 1...3, fallback: 1)
        let image = softness > 0 ? Self.radialMask(clear: clearRadius, outer: softRadius, scale: scale) : nil
        let diameter = ((image == nil ? clearRadius : softRadius) + Self.tileBorder) * 2
        let bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        withoutImplicitAnimations {
            tile.bounds = bounds
            tile.contentsScale = scale
            tile.contents = image
            hardCutout.isHidden = image != nil
            sizeCovers(for: surface.layer.bounds.size)
            if image == nil {
                let path = CGMutablePath()
                path.addRect(bounds)
                path.addEllipse(in: circle(center: CGPoint(x: bounds.midX, y: bounds.midY), diameter: clearRadius * 2))
                hardCutout.frame = bounds
                hardCutout.contentsScale = surface.layer.contentsScale
                hardCutout.path = path
            }
        }
    }

    private static func radialMask(clear: CGFloat, outer: CGFloat, scale: CGFloat) -> CGImage? {
        let diameter = (outer + tileBorder) * 2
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
