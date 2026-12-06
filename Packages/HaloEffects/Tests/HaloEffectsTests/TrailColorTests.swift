import QuartzCore
import XCTest
@testable import HaloEffects

final class TrailColorTests: XCTestCase {
    @MainActor func testGradientPresetsInterpolateAlongTheLine() async throws {
        let sunset = try lineColors(settings: .init(lifetime: 1, gradientPreset: .sunset), times: [0, 0.1, 0.2, 1])
        let ocean = try lineColors(settings: .init(lifetime: 1, gradientPreset: .ocean), times: [0, 0.1, 0.2, 1])

        XCTAssertEqual(sunset[0], HexColor.parse("#A62C81"))
        XCTAssertEqual(sunset[2], HexColor.parse("#F45155"))
        XCTAssertEqual(ocean[0], HexColor.parse("#2043AB"))
        XCTAssertEqual(ocean[2], HexColor.parse("#008BC7"))
        for colors in [sunset, ocean] {
            let start = try XCTUnwrap(colors[0].components)
            let middle = try XCTUnwrap(colors[1].components)
            let end = try XCTUnwrap(colors[2].components)
            for channel in 0..<3 {
                XCTAssertEqual(middle[channel], (start[channel] + end[channel]) / 2, accuracy: 0.001)
            }
            XCTAssertTrue(colors[0] === colors[3])
        }
    }

    @MainActor func testSolidAndRainbowKeepTheirColorsAndGradientsColorParticles() async throws {
        let times = [0.0, 0.375]
        let solid = try lineColors(settings: .init(colorHex: "#12345680"), times: times)
        XCTAssertEqual(solid, Array(repeating: try XCTUnwrap(HexColor.parse("#12345680")), count: times.count))
        let rainbow = try lineColors(settings: .init(rainbow: true), times: times)
        XCTAssertEqual(rainbow, times.map { rainbowColor(phase: $0 / 1.5) })

        for (preset, firstStop) in [(TrailSettings.GradientPreset.aurora, "#7048EC"), (.cottonCandy, "#F78CBB")] {
            let host = makeHost()
            let effect = TrailEffect(settings: .init(style: .sparkles, gradientPreset: preset), enabled: true)
            effect.attach(to: host)
            effect.update(point: CGPoint(x: 10, y: 10), time: 0)
            let sparkle = try XCTUnwrap(host.sublayers?.first?.sublayers?.first as? CAShapeLayer)
            XCTAssertEqual(sparkle.fillColor, HexColor.parse(firstStop))
            XCTAssertNotNil(sparkle.path)
        }
    }

    @MainActor private func lineColors(settings: TrailSettings, times: [TimeInterval]) throws -> [CGColor] {
        let host = makeHost()
        let effect = TrailEffect(settings: settings, enabled: true)
        effect.attach(to: host)
        effect.update(point: CGPoint(x: 0, y: 20), time: -0.05)
        for (index, time) in times.enumerated() {
            effect.update(point: CGPoint(x: (index + 1) * 20, y: 20), time: time)
        }
        let marks = try XCTUnwrap(host.sublayers?.first?.sublayers)
        return try marks.map { try XCTUnwrap($0.backgroundColor ?? ($0 as? CAShapeLayer)?.fillColor) }
    }

    @MainActor private func makeHost() -> CALayer {
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: 120, height: 40)
        return host
    }
}
