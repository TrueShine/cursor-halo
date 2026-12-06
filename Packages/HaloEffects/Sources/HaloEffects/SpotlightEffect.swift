import QuartzCore

@MainActor public final class SpotlightEffect: CursorEffect {
    private static let tileBorder: CGFloat = 4
    private struct BitmapGeometry: Equatable {
        let clear: CGFloat
        let outer: CGFloat
        let scale: CGFloat
    }
    private final class CachedBitmap {
        let geometry: BitmapGeometry
        weak var image: CGImage?

        init(geometry: BitmapGeometry, image: CGImage) {
            self.geometry = geometry
            self.image = image
        }
    }

    // Keep recent geometries for mixed-scale displays. The layers own the images.
    private static let bitmapCacheCapacity = 3
    private static var cachedBitmaps: [CachedBitmap] = []

    public var settings: SpotlightSettings {
        didSet {
            guard settings != oldValue else { return }
            if settings.radius != oldValue.radius || settings.edgeSoftness != oldValue.edgeSoftness {
                tileNeedsUpdate = true
                if isEnabled { updateMask() }
            }
            if settings.colorHex != oldValue.colorHex || settings.darkness != oldValue.darkness {
                updateColor()
            }
        }
    }
    public private(set) var isEnabled: Bool

    private let surface = EffectLayer(name: "HaloEffects.Spotlight")
    private let cutout = CALayer()
    private let covers = (0..<4).map { _ in CALayer() }
    private let tile = CALayer()
    private let hardCutout = CAShapeLayer()
    private var point: CGPoint?
    private var tileNeedsUpdate = true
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
        if surface.layer.contentsScale != layer.contentsScale { tileNeedsUpdate = true }
        surface.attach(to: layer)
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
        let clearRadius = clamped(settings.radius, to: 1...1200, fallback: 160)
        let softness = clamped(settings.edgeSoftness, to: 0...600, fallback: 40)
        let softRadius = clearRadius + softness
        guard let point, bounds.insetBy(dx: -softRadius, dy: -softRadius).contains(point) else {
            if layer.mask != nil { layer.mask = nil }
            return
        }

        if tileNeedsUpdate {
            updateTile(clearRadius: clearRadius, softness: softness)
            tileNeedsUpdate = false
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

    private func updateTile(clearRadius: CGFloat, softness: CGFloat) {
        let softRadius = clearRadius + softness
        let scale = clamped(surface.layer.contentsScale, to: 1...3, fallback: 1)
        let geometry = BitmapGeometry(clear: clearRadius, outer: softRadius, scale: scale)
        let image = softness > 0 ? Self.radialMask(for: geometry) : nil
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

    private static func radialMask(for geometry: BitmapGeometry) -> CGImage? {
        if let image = cachedBitmaps.first(where: { $0.geometry == geometry })?.image { return image }
        let diameter = (geometry.outer + tileBorder) * 2
        // Bound each grayscale+alpha bitmap to 32 MiB.
        let pixels = min(Int(ceil(diameter * geometry.scale)), 4096)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return nil }

        // Only the feathered annulus needs per-pixel math. Sample one quadrant and
        // mirror its rows and columns. Both channels store alpha (premultiplied white).
        let pixelsPerPoint = CGFloat(pixels) / diameter
        let innerPixels = geometry.clear * pixelsPerPoint
        let outerPixels = geometry.outer * pixelsPerPoint
        let innerSquared = innerPixels * innerPixels
        let outerSquared = outerPixels * outerPixels
        let alphaPerPixel = 255 / (outerPixels - innerPixels)
        let last = pixels - 1
        let midpoint = CGFloat(last) / 2
        let half = (pixels + 1) / 2
        let bytesPerRow = context.bytesPerRow
        for y in 0..<half {
            let dy = midpoint - CGFloat(y)
            let dySquared = dy * dy
            let row = data.advanced(by: y * bytesPerRow)
            memset(row, 255, pixels * 2)
            if dySquared < outerSquared {
                let softStart = Int(ceil(midpoint - sqrt(outerSquared - dySquared)))
                let clearStart = dySquared < innerSquared
                    ? Int(ceil(midpoint - sqrt(innerSquared - dySquared))) : half
                if clearStart < half {
                    memset(row.advanced(by: clearStart * 2), 0, (pixels - clearStart * 2) * 2)
                }
                let samples = row.assumingMemoryBound(to: UInt16.self)
                for x in softStart..<clearStart {
                    let dx = midpoint - CGFloat(x)
                    let distance = sqrt(dx * dx + dySquared)
                    let alpha = UInt16(min(255, max(0, (distance - innerPixels) * alphaPerPixel + 0.5)))
                    let sample = alpha * 0x0101
                    samples[x] = sample
                    samples[last - x] = sample
                }
            }
            if y != last - y { memcpy(data.advanced(by: (last - y) * bytesPerRow), row, pixels * 2) }
        }
        guard let image = context.makeImage() else { return nil }
        cachedBitmaps.removeAll { $0.image == nil }
        if cachedBitmaps.count == bitmapCacheCapacity { cachedBitmaps.removeFirst() }
        cachedBitmaps.append(CachedBitmap(geometry: geometry, image: image))
        return image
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
