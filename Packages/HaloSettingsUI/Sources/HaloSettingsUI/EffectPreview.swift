import HaloSettings
import SwiftUI
import class HaloEffects.ClickRippleEffect
import enum HaloEffects.CursorButton
import struct HaloEffects.TrailPalette
import struct HaloEffects.TrailSettings

enum PreviewEffect {
    case highlight, clickRipple, spotlight, trail
}

struct EffectPreviewPanel: View {
    let effect: PreviewEffect
    let model: SettingsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt: Date?

    var body: some View {
        let sample = EffectPreview(effect: effect, settings: model.previewEffects)
        let playbackDeadline = startedAt?.addingTimeInterval(sample.playbackDuration)
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("미리보기")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !reduceMotion {
                    Button("샘플 재생", systemImage: "play") { startedAt = .now }
                        .labelStyle(.titleAndIcon)
                }
                Button("적용", action: model.applyEffectEdits)
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.hasEffectEdits)
                    .help("미리보기에서 조절한 효과 설정을 실제 효과에 적용하고 저장합니다.")
                    .accessibilityHint("미리보기에서 조절한 효과 설정을 실제 효과에 적용하고 저장합니다.")
            }
            Group {
                if let startedAt, !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                        sample.scene(at: max(0, timeline.date.timeIntervalSince(startedAt)))
                    }
                } else {
                    sample.scene()
                }
            }
            .frame(height: 96)
            .clipShape(.rect(cornerRadius: 6))
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .task(id: playbackDeadline) {
            guard let playbackDeadline else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, playbackDeadline.timeIntervalSinceNow)))
                startedAt = nil
            } catch {
                // Switching tabs or restarting playback cancels this timer.
            }
        }
        .onDisappear { startedAt = nil }
    }
}

/// A small, local sample with a fixed path and a bounded number of drawing operations.
struct EffectPreview {
    let effect: PreviewEffect
    let settings: EffectSettings

    private var idleDelay: Double { settings.highlight.idleFade.delaySeconds / 20 }

    var playbackDuration: Double {
        switch effect {
        case .highlight:
            settings.highlight.idleFade.isEnabled ? 1.3 + idleDelay + settings.highlight.idleFade.fadeDurationSeconds : 1.3
        case .clickRipple: 0.8 + settings.clickRipple.durationSeconds
        case .spotlight: 1.3 + settings.spotlight.fadeDurationSeconds
        case .trail: 1.3 + settings.trail.lifetimeSeconds
        }
    }

    @MainActor func scene(at elapsed: Double? = nil) -> some View {
        let palette: TrailPalette? = if effect != .trail {
            nil
        } else if let gradient = HaloEffects.TrailSettings.GradientPreset(rawValue: settings.trail.colorMode.rawValue) {
            .gradient(gradient)
        } else {
            settings.trail.isRainbow ? .rainbow : nil
        }
        return Canvas { context, size in
            var grid = Path()
            for x in stride(from: 12.0, to: size.width, by: 18) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: 12.0, to: size.height, by: 18) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(.secondary.opacity(0.17)), lineWidth: 0.5)
            let path = Path { path in
                path.addLines((0...20).map { position(at: Double($0) / 20, in: size) })
            }
            context.stroke(path, with: .color(.secondary.opacity(0.24)), lineWidth: 1)

            let progress = elapsed.map { min($0, 1) } ?? 0.62
            let cursor = position(at: progress, in: size)
            switch effect {
            case .highlight: drawHighlight(in: context, at: cursor, elapsed: elapsed)
            case .clickRipple: drawRipples(in: context, size: size, elapsed: elapsed)
            case .spotlight: drawSpotlight(in: context, size: size, at: cursor, elapsed: elapsed)
            case .trail: drawTrail(in: context, size: size, progress: progress, elapsed: elapsed, palette: palette)
            }
            var pointer = Path()
            pointer.addLines([
                cursor, CGPoint(x: cursor.x + 1, y: cursor.y + 15),
                CGPoint(x: cursor.x + 5, y: cursor.y + 10), CGPoint(x: cursor.x + 11, y: cursor.y + 10),
            ])
            pointer.closeSubpath()
            context.fill(pointer, with: .color(.white))
            context.stroke(pointer, with: .color(.black.opacity(0.8)), lineWidth: 1)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func position(at progress: Double, in size: CGSize) -> CGPoint {
        CGPoint(x: size.width * (0.32 + 0.36 * progress), y: size.height * (0.5 + 0.15 * sin(.pi * 2 * progress)))
    }

    private func circle(at point: CGPoint, diameter: Double) -> Path {
        Path(ellipseIn: CGRect(x: point.x - diameter / 2, y: point.y - diameter / 2,
                              width: diameter, height: diameter))
    }

    private func drawHighlight(in context: GraphicsContext, at cursor: CGPoint, elapsed: Double?) {
        let highlight = settings.highlight
        let fade = highlight.idleFade
        let idle = max(0, (elapsed ?? 0) - 1 - idleDelay)
        let visibility = fade.isEnabled ? 1 - min(idle / fade.fadeDurationSeconds, 1) : 1
        let color = highlight.color.swiftUIColor.opacity(highlight.opacity * visibility)
        let shape = circle(at: cursor, diameter: highlight.diameter * 0.38)
        if highlight.shape == .ring {
            context.stroke(shape, with: .color(color), lineWidth: highlight.ringLineWidth * 0.38)
        } else {
            context.fill(shape, with: .color(color))
        }
    }

    struct RippleFrame {
        let button: CursorButton
        let location: Double
        let progress: Double
        let scale: Double
        let opacity: Double
    }

    func rippleFrames(at elapsed: Double?) -> [RippleFrame] {
        let ripple = settings.clickRipple
        let clicks: [(button: CursorButton, location: Double)] = [(.left, 0.24), (.right, 0.76)]
        return clicks.compactMap { button, location in
            let age = elapsed.map { $0 - location } ?? 0.62 * ripple.durationSeconds
            guard age >= 0, age < ripple.durationSeconds,
                  let direction = ClickRippleEffect.Direction(button: button, reversed: ripple.reversesDirections)
            else { return nil }
            let progress = age / ripple.durationSeconds
            let (start, end) = direction.scales
            return RippleFrame(button: button, location: location, progress: progress,
                               scale: start + (end - start) * progress, opacity: ripple.opacity * (1 - progress))
        }
    }

    private func drawRipples(in context: GraphicsContext, size: CGSize, elapsed: Double?) {
        let ripple = settings.clickRipple
        for frame in rippleFrames(at: elapsed) {
            let color = frame.button == .left ? ripple.leftClickColor : ripple.rightClickColor
            let shape = circle(at: position(at: frame.location, in: size), diameter: ripple.maxDiameter * frame.scale * 0.24)
            let tint = ripple.isRainbow ? Color(hue: frame.progress, saturation: 0.85, brightness: 1) : color.swiftUIColor
            context.stroke(shape, with: .color(tint.opacity(frame.opacity)),
                           lineWidth: max(0.6, ripple.lineWidth * 0.38))
        }
    }

    private func drawSpotlight(in context: GraphicsContext, size: CGSize, at cursor: CGPoint, elapsed: Double?) {
        let spot = settings.spotlight
        let radius = 6 + spot.radius * 0.06
        let edge = spot.edgeSoftness * 0.10
        let visibility = elapsed.map { spot.fadeDurationSeconds > 0 ? min($0 / spot.fadeDurationSeconds, 1) : 1 } ?? 1
        let color = spot.dimColor.swiftUIColor.opacity(spot.dimOpacity * visibility)
        let bounds = Path(CGRect(origin: .zero, size: size))
        if edge > 0 {
            context.fill(bounds, with: .radialGradient(Gradient(colors: [color.opacity(0), color]),
                                                       center: cursor, startRadius: radius, endRadius: radius + edge))
        } else {
            var outside = bounds
            outside.addPath(circle(at: cursor, diameter: 2 * radius))
            context.fill(outside, with: .color(color), style: FillStyle(eoFill: true))
        }
    }

    private func drawTrail(
        in context: GraphicsContext, size: CGSize, progress: Double, elapsed: Double?, palette: TrailPalette?
    ) {
        let trail = settings.trail
        let age = max(0, (elapsed ?? 0) - 1)
        let length = trail.lifetimeSeconds * 0.32
        let isLine = trail.style == .line
        let segments = isLine ? 22 : Int(4 + trail.particleBirthRate / 8)
        let start = max(0, progress - length)
        guard progress > start else { return }
        for index in 0..<segments {
            let fraction = Double(index + 1) / Double(segments)
            let t = start + (progress - start) * fraction
            let remaining = 1 - age / trail.lifetimeSeconds - (progress - t) / length
            guard remaining > 0 else { continue }
            let color = palette.map { Color(cgColor: $0.color(at: fraction)) } ?? trail.color.swiftUIColor
            let shading = GraphicsContext.Shading.color(color.opacity(trail.opacity * remaining))
            let point = position(at: t, in: size)
            if isLine {
                let previous = position(at: t - (progress - start) / Double(segments), in: size)
                context.stroke(Path { $0.addLines([previous, point]) }, with: shading,
                               style: StrokeStyle(lineWidth: trail.lineWidth * 0.45, lineCap: .round))
            } else {
                let offset = CGPoint(x: point.x, y: point.y + 9 * sin(Double(index) * 2.4))
                context.fill(circle(at: offset, diameter: trail.particleSize * 0.55), with: shading)
            }
        }
    }
}
