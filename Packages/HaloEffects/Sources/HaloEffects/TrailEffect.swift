import QuartzCore

@MainActor public final class TrailEffect: CursorEffect {
    private struct Slot {
        let layer: CAShapeLayer
        var reusableAt = -Double.infinity
        var line: Line?
    }

    private struct Line {
        let fromSurface: CGAffineTransform
        var path: CGPath
        var bounds: CGRect
    }

    private static let markActions: [String: any CAAction] = [
        "bounds": NSNull(), "position": NSNull(), "transform": NSNull(), "zPosition": NSNull(),
        "cornerRadius": NSNull(), "backgroundColor": NSNull(), "fillColor": NSNull(), "path": NSNull(),
        "contentsScale": NSNull(),
    ]
    private static let maxCurveTurnTangent = tan(CGFloat.pi / 5)

    public var settings: TrailSettings {
        didSet {
            guard settings != oldValue else { return }
            applyStyle()
            if opacity == 0 { pendingLines.removeAll(keepingCapacity: true) }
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
    private var pendingLines: [(mark: TrailPointBuffer.Mark, time: TimeInterval)] = []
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

    /// Discard unrendered movement when the app resynchronizes the cursor position.
    public func discardRecordedLine() {
        clearCursor()
        pendingLines.removeAll(keepingCapacity: true)
    }

    public func update(point: CGPoint, time: TimeInterval) {
        guard isEnabled, surface.layer.superlayer != nil, opacity > 0,
              let mark = buffer.record(point: point, time: time, interval: interval, lifetime: lifetime) else { return }
        if settings.style == .line, mark.start == nil { return }
        drawMark(mark, time: time)
    }

    /// Capture delivered cursor positions separately from the overlay's render cadence.
    public func recordLineMovement(point: CGPoint, time: TimeInterval) {
        guard isEnabled, settings.style == .line, surface.layer.superlayer != nil, opacity > 0,
              let mark = buffer.record(point: point, time: time, interval: interval, lifetime: lifetime,
                                       sampleFastMotion: true) else { return }
        enqueueLine(mark, time: time)
    }

    private func enqueueLine(_ mark: TrailPointBuffer.Mark, time: TimeInterval) {
        guard mark.start != nil else { return }
        // If rendering stalls, keep the newest segments and bound work on the next frame.
        if pendingLines.count == 4 { pendingLines.removeFirst() }
        pendingLines.append((mark, time))
    }

    public func renderRecordedLine(at time: TimeInterval) -> TimeInterval? {
        var deadline = buffer.lineEndpointDeadline(interval: interval, lifetime: lifetime)
        if let due = deadline, due <= time {
            if let endpoint = buffer.finishLine(at: time, interval: interval, lifetime: lifetime) {
                enqueueLine(endpoint.mark, time: endpoint.time)
            }
            deadline = nil
        }
        for line in pendingLines {
            let remaining = min(lifetime, line.time + lifetime - time)
            if remaining > 0 {
                drawMark(line.mark, time: line.time, remaining: remaining)
            }
        }
        pendingLines.removeAll(keepingCapacity: true)
        return deadline
    }

    private func drawMark(_ mark: TrailPointBuffer.Mark, time: TimeInterval, remaining: TimeInterval? = nil) {
        let color = palette?.color(at: time.truncatingRemainder(dividingBy: palettePeriod) / palettePeriod)
            ?? baseColor
        guard color.alpha > 0 else { return }

        let now = surface.layer.convertTime(CACurrentMediaTime(), from: nil)
        let duration = remaining ?? lifetime
        let expiresAt = now + duration
        let index = acquireSlot(at: now)
        let layer = slots[index].layer
        let scale = surface.layer.contentsScale
        if layer.contentsScale != scale { layer.contentsScale = scale }
        let isLine = settings.style == .line
        let end = mark.end
        if isLine, let start = mark.start {
            let line = drawLine(on: layer, mark: mark, from: start, color: color)
            trimOlderLines(overlapping: line, excluding: index, at: now, expiresAt: expiresAt)
            slots[index].line = line
        } else {
            drawSparkle(on: layer, at: end, color: color)
            let angle = time.truncatingRemainder(dividingBy: 1) * 23 * .pi
            drift.fromValue = end
            drift.toValue = CGPoint(x: end.x + cos(angle) * size * 2, y: end.y + sin(angle) * size * 2)
        }

        sequence += 1
        layer.zPosition = sequence
        slots[index].reusableAt = expiresAt
        if layer.superlayer == nil { surface.layer.addSublayer(layer) }
        if !isLine {
            drift.beginTime = now
            layer.add(drift, forKey: "drift")
        }
        fade.fromValue = opacity * (duration / lifetime)
        fade.duration = duration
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
        drift.duration = lifetime
    }

    private func drawLine(on layer: CAShapeLayer, mark: TrailPointBuffer.Mark, from start: CGPoint,
                          color: CGColor) -> Line {
        let end = mark.end
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        let center = CGPoint(x: start.x / 2 + end.x / 2, y: start.y / 2 + end.y / 2)
        if let centerline = shapedCenterline(mark, from: start, center: center,
                                            direction: CGVector(dx: dx / length, dy: dy / length), length: length) {
            let path = centerline.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
            let bounds = path.boundingBoxOfPath
            var fromSurface = CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY)
            layer.setAffineTransform(.identity)
            layer.bounds = CGRect(origin: .zero, size: bounds.size)
            layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
            layer.cornerRadius = 0
            layer.backgroundColor = nil
            layer.fillColor = color
            layer.path = path.copy(using: &fromSurface)
            return Line(fromSurface: fromSurface, path: path, bounds: bounds)
        }
        if layer.path != nil {
            layer.path = nil
            layer.fillColor = nil
        }
        // A rotated capsule has the same round caps as a stroked segment.
        let bounds = CGRect(x: 0, y: 0, width: length + width, height: width)
        layer.bounds = bounds
        layer.position = center
        if layer.cornerRadius != width / 2 { layer.cornerRadius = width / 2 }
        if layer.backgroundColor != color { layer.backgroundColor = color }
        // A retraced segment must use the same capsule path in either direction.
        let angle = dx < 0 || (dx == 0 && dy < 0) ? atan2(-dy, -dx) : atan2(dy, dx)
        let rotation = CGAffineTransform(rotationAngle: angle)
        layer.setAffineTransform(rotation)

        var toSurface = CGAffineTransform(translationX: -bounds.midX, y: -bounds.midY)
            .concatenating(rotation)
            .concatenating(CGAffineTransform(translationX: center.x, y: center.y))
        let path = CGPath(roundedRect: bounds, cornerWidth: width / 2, cornerHeight: width / 2,
                          transform: &toSurface)
        return Line(fromSurface: toSurface.inverted(), path: path, bounds: path.boundingBoxOfPath)
    }

    private func shapedCenterline(_ mark: TrailPointBuffer.Mark, from start: CGPoint, center: CGPoint,
                                  direction: CGVector, length: CGFloat) -> CGPath? {
        guard mark.previous != nil || !mark.intermediate.isEmpty else { return nil }
        // Adjacent displays can have different sample history. Use the shared chord at their edges.
        let interior = surface.layer.bounds.insetBy(dx: width, dy: width)
        guard interior.contains(start), interior.contains(mark.end) else { return nil }
        let offset = mark.previous.flatMap {
            curveOffset(previous: $0, start: start, end: mark.end, direction: direction, length: length)
        }

        var fitsCurve = true
        var followsChord = true
        var maxDisplacement: CGFloat = 0
        var lastFraction: CGFloat = 0
        for point in mark.intermediate {
            guard interior.contains(point) else { return nil }
            let dx = point.x - start.x
            let dy = point.y - start.y
            let fraction = (dx * direction.dx + dy * direction.dy) / length
            let displacement = dx * direction.dy - dy * direction.dx
            maxDisplacement = max(maxDisplacement, abs(displacement))
            if fraction < lastFraction || fraction > 1 {
                followsChord = false
                fitsCurve = false
            }
            if let offset, abs(displacement - 2 * fraction * (1 - fraction) * offset) > 0.25 {
                fitsCurve = false
            }
            lastFraction = fraction
        }

        // A near-end observation gives little information about the middle. Bound the whole bend
        // by observed displacement, with a two-point limit when there are no intermediate inputs.
        let supportedBend = mark.intermediate.isEmpty ? 2 : (maxDisplacement > 0.125 ? maxDisplacement + 0.25 : 0)
        if let offset, fitsCurve, abs(offset) / 2 <= supportedBend {
            let path = CGMutablePath()
            path.move(to: start)
            path.addQuadCurve(to: mark.end, control: CGPoint(x: center.x + direction.dy * offset,
                                                            y: center.y - direction.dx * offset))
            return path
        }
        guard !followsChord || maxDisplacement > 0.5 else { return nil }
        // A single arc cannot follow a change in curvature or a reversal. Keep those observations
        // in one stroked path so they share one layer, opacity and lifetime.
        let path = CGMutablePath()
        path.move(to: start)
        appendObservedLines(mark.intermediate[...], from: start, to: mark.end, on: path)
        return path
    }

    private func appendObservedLines(_ points: ArraySlice<CGPoint>, from start: CGPoint, to end: CGPoint,
                                     on path: CGMutablePath) {
        // Keep retained observations within half a point of the simplified centerline.
        var distanceSquared: CGFloat = 0.5 * 0.5
        var farthest: Int?
        for index in points.indices {
            let distance = TrailPointBuffer.squaredDistance(points[index], from: start, to: end)
            if distance > distanceSquared {
                distanceSquared = distance
                farthest = index
            }
        }
        guard let farthest else {
            path.addLine(to: end)
            return
        }
        let point = points[farthest]
        appendObservedLines(points[..<farthest], from: start, to: point, on: path)
        appendObservedLines(points[(farthest + 1)...], from: point, to: end, on: path)
    }

    private func curveOffset(previous: CGPoint, start: CGPoint, end: CGPoint,
                             direction: CGVector, length: CGFloat) -> CGFloat? {
        let dx = start.x - previous.x
        let dy = start.y - previous.y
        let priorLength = hypot(dx, dy)
        let cross = dx / priorLength * direction.dy - dy / priorLength * direction.dx
        let dot = dx / priorLength * direction.dx + dy / priorLength * direction.dy
        // Keep sharp turns, including retraced segments, on their original chords.
        guard dot * Self.maxCurveTurnTangent > abs(cross) else { return nil }

        // The circle through the three samples estimates the bend without waiting for a future sample.
        let sine = cross * (length / hypot(end.x - previous.x, end.y - previous.y))
        let offset = length / 2 * sine / sqrt(1 - sine * sine)
        // Skip subpixel bends. Bound the centerline's sideways movement to a quarter of the width.
        guard abs(offset) >= 0.25, width / 2 >= 0.25 else { return nil }
        return min(width / 2, max(-width / 2, offset))
    }

    private func trimOlderLines(overlapping line: Line, excluding newest: Int, at time: TimeInterval,
                                expiresAt: TimeInterval) {
        for index in slots.indices where index != newest {
            // Keep a prior mark intact if it will outlast the new one.
            guard slots[index].reusableAt > time, slots[index].reusableAt <= expiresAt,
                  var older = slots[index].line, older.bounds.intersects(line.bounds) else { continue }

            let remainder = older.path.subtracting(line.path)
            let layer = slots[index].layer
            if let color = layer.backgroundColor {
                layer.fillColor = color
                layer.backgroundColor = nil
            }
            // The newer mark owns the overlapping pixels. Drawing both would compound their alpha.
            var fromSurface = older.fromSurface
            layer.path = remainder.copy(using: &fromSurface)
            older.path = remainder
            older.bounds = remainder.boundingBoxOfPath
            slots[index].line = older
        }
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
        pendingLines.removeAll(keepingCapacity: true)
        for index in slots.indices {
            slots[index].reusableAt = -.infinity
            slots[index].line = nil
            slots[index].layer.path = nil
            slots[index].layer.removeAllAnimations()
            slots[index].layer.removeFromSuperlayer()
        }
        sequence = 0
    }
}
