import ImageIO
import QuartzCore
import UniformTypeIdentifiers

// From Packages/HaloEffects:
// swiftc -O -parse-as-library Sources/HaloEffects/*.swift Benchmarks/TrailJoin.swift -o /tmp/halo-trail-join
// /tmp/halo-trail-join /tmp/trail-joins.png
@main struct TrailJoin {
    private static let width = 240
    private static let height = 180
    private static let interval: TimeInterval = 1 / 60

    @MainActor static func main() throws {
        let modes: [(String, TrailSettings)] = [
            ("solid", .init(colorHex: "#FF2D92", lineWidth: 32, lifetime: 1, opacity: 0.5)),
            ("rainbow", .init(rainbow: true, lineWidth: 32, lifetime: 1, opacity: 0.5)),
            ("ocean", .init(lineWidth: 32, lifetime: 1, opacity: 0.5, gradientPreset: .ocean)),
        ]
        if let output = CommandLine.arguments.dropFirst().first {
            try writeComparison(modes: modes.map(\.1), to: URL(fileURLWithPath: output))
        }

        let paths: [(String, [CGPoint])] = [
            ("curve", (0..<6000).map { index in
                let phase = Double(index) / 60
                return CGPoint(x: 120 + 90 * sin(phase * 4), y: 90 + 65 * cos(phase * 4))
            }),
            ("reversal", (0..<6000).map { index in
                let offset = index % 40
                let x = offset <= 20 ? offset : 40 - offset
                return CGPoint(x: 30 + x * 9, y: 90 + (offset / 20) * 3)
            }),
        ]
        for (name, settings) in modes {
            for (path, points) in paths {
                let samples = (0..<6).map { _ in updateCost(settings: settings, points: points) }
                let median = samples.dropFirst().sorted()[2]
                let raster = rasterCost(settings: settings, points: points.prefix(360))
                print(String(format: "%@ %@ %.2f µs/update (median of 5 runs, %d samples/run)",
                             name, path, median, points.count))
                print(String(format: "%@ %@ %.2f µs/offscreen frame (median, 50 sampled frames)",
                             name, path, raster))
                fflush(stdout)
            }
        }
    }

    @MainActor private static func updateCost(settings: TrailSettings, points: [CGPoint]) -> Double {
        let (host, effect) = makeTrail(settings: settings)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let start = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        for (index, point) in points.enumerated() {
            let time = Double(index) * interval
            host.timeOffset = time
            effect.update(point: point, time: time)
        }
        CATransaction.commit()
        let elapsed = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - start
        return Double(elapsed) / Double(points.count) / 1_000
    }

    @MainActor private static func writeComparison(modes: [TrailSettings], to url: URL) throws {
        let paths: [[CGPoint]] = [
            [CGPoint(x: 25, y: 45), CGPoint(x: 115, y: 130), CGPoint(x: 200, y: 65)],
            [CGPoint(x: 25, y: 65), CGPoint(x: 195, y: 130), CGPoint(x: 80, y: 122)],
            [CGPoint(x: 25, y: 85), CGPoint(x: 195, y: 85), CGPoint(x: 80, y: 85)],
        ]
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width * paths.count, height: height * modes.count,
                                bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.10, green: 0.11, blue: 0.15, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width * paths.count, height: height * modes.count))

        for (row, settings) in modes.enumerated() {
            for (column, points) in paths.enumerated() {
                let (host, effect) = makeTrail(settings: settings)
                for (index, point) in points.enumerated() {
                    let time = Double(index) * 0.2
                    host.timeOffset = time
                    effect.update(point: point, time: time)
                }
                sampleFade(in: host, at: 0.55)
                context.saveGState()
                context.translateBy(x: Double(column * width), y: Double((modes.count - 1 - row) * height))
                host.render(in: context)
                context.restoreGState()
            }
        }
        guard let image = context.makeImage(),
              let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
    }

    @MainActor private static func rasterCost(settings: TrailSettings, points: ArraySlice<CGPoint>) -> Double {
        let (host, effect) = makeTrail(settings: settings)
        let context = CGContext(data: nil, width: width * 2, height: height * 2, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: 2, y: 2)
        var samples: [UInt64] = []
        for (index, point) in points.enumerated() {
            let time = Double(index) * interval
            host.timeOffset = time
            effect.update(point: point, time: time)
            guard index >= 60, index.isMultiple(of: 6) else { continue }
            sampleFade(in: host, at: time)
            let start = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
            context.clear(host.bounds)
            host.render(in: context)
            samples.append(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - start)
        }
        return Double(samples.sorted()[samples.count / 2]) / 1_000
    }

    @MainActor private static func sampleFade(in host: CALayer, at time: TimeInterval) {
        // CALayer.render(in:) uses model values, so apply each animation's interpolated opacity explicitly.
        for mark in host.sublayers?.first?.sublayers ?? [] {
            guard let fade = mark.animation(forKey: "lifetime") as? CABasicAnimation,
                  let startOpacity = fade.fromValue as? Double else { continue }
            let remaining = 1 - (time - fade.beginTime) / fade.duration
            mark.opacity = Float(startOpacity * max(0, remaining))
        }
    }

    @MainActor private static func makeTrail(settings: TrailSettings) -> (CALayer, TrailEffect) {
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        host.contentsScale = 2
        host.speed = 0
        let effect = TrailEffect(settings: settings, enabled: true)
        effect.attach(to: host)
        return (host, effect)
    }
}
