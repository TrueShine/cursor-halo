import CoreGraphics
import Foundation

/// Shared color lookup tables keep color conversion out of the trail's sampling loop.
public struct TrailPalette: Sendable {
    @MainActor public static let rainbow = TrailPalette(colors: (0..<2048).map { rainbowColor(phase: Double($0) / 2048) })

    private static let sunset = TrailPalette(stops: [0xA62C81, 0xF45155, 0xFFAD57, 0xFFD089, 0xF45155])
    private static let ocean = TrailPalette(stops: [0x2043AB, 0x008BC7, 0x12C7B0, 0x8EEDE2, 0x008BC7])
    private static let aurora = TrailPalette(stops: [0x7048EC, 0x3879F5, 0x3FDFC6, 0xB0F67B, 0x42B3D8])
    private static let cottonCandy = TrailPalette(stops: [0xF78CBB, 0xFFD1E8, 0xC9AEFF, 0x8ACFF5, 0xC9AEFF])

    private let colors: [CGColor]

    private init(colors: [CGColor]) {
        self.colors = colors
    }

    private init(stops: [UInt32]) {
        let components = stops.map { rgb in
            SIMD3<Double>(Double(rgb >> 16), Double((rgb >> 8) & 0xFF), Double(rgb & 0xFF)) / 255
        }
        // Include the transition back to the first stop so the repeating palette has no seam.
        let samplesPerStop = 256
        colors = components.indices.flatMap { index in
            let start = components[index]
            let end = components[(index + 1) % components.count]
            return (0..<samplesPerStop).map { sample in
                let rgb = start + (end - start) * (Double(sample) / Double(samplesPerStop))
                return CGColor(srgbRed: rgb.x, green: rgb.y, blue: rgb.z, alpha: 1)
            }
        }
    }

    public static func gradient(_ preset: TrailSettings.GradientPreset) -> TrailPalette {
        switch preset {
        case .sunset: sunset
        case .ocean: ocean
        case .aurora: aurora
        case .cottonCandy: cottonCandy
        }
    }

    public func color(at phase: Double) -> CGColor {
        let offset = Int(((phase - floor(phase)) * Double(colors.count)).rounded())
        return colors[offset % colors.count]
    }
}
