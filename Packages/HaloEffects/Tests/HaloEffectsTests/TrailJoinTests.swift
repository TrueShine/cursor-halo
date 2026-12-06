import QuartzCore
import XCTest
@testable import HaloEffects

final class TrailJoinTests: XCTestCase {
    @MainActor func testThickTranslucentTurnsUseTheNewestMarkAtTheJoin() async throws {
        let paths: [[CGPoint]] = [
            [CGPoint(x: 20, y: 80), CGPoint(x: 120, y: 80), CGPoint(x: 170, y: 140)],
            [CGPoint(x: 20, y: 80), CGPoint(x: 120, y: 80), CGPoint(x: 70, y: 85)],
            [CGPoint(x: 20, y: 80), CGPoint(x: 120, y: 80), CGPoint(x: 70, y: 80)],
        ]
        let modes: [TrailSettings] = [.init(), .init(rainbow: true), .init(gradientPreset: .ocean)]
        for path in paths {
            for mode in modes {
                var settings = mode
                settings.lineWidth = 32
                settings.lifetime = 1
                settings.opacity = 0.5

                let host = CALayer()
                host.bounds = CGRect(x: 0, y: 0, width: 220, height: 200)
                host.speed = 0
                let effect = TrailEffect(settings: settings, enabled: true)
                effect.attach(to: host)
                for (index, point) in path.enumerated() {
                    let time = Double(index) / 4
                    host.timeOffset = time
                    effect.update(point: point, time: time)
                }
                let marks = try XCTUnwrap(host.sublayers?.first?.sublayers)
                XCTAssertEqual(marks.count, 2)
                let newest = try XCTUnwrap(marks.last)
                let latestColor = try XCTUnwrap(newest.backgroundColor)
                let previous = try XCTUnwrap(marks.first)
                if settings.rainbow || settings.gradientPreset != nil {
                    let previousColor = (previous as? CAShapeLayer)?.fillColor ?? previous.backgroundColor
                    XCTAssertNotEqual(previousColor, latestColor)
                }

                for time in [0.5, 0.9, 1.24, 1.26] {
                    for mark in marks {
                        let fade = try XCTUnwrap(mark.animation(forKey: "lifetime") as? CABasicAnimation)
                        let initialOpacity = try XCTUnwrap(fade.fromValue as? Double)
                        mark.opacity = Float(initialOpacity * max(0, 1 - (time - fade.beginTime) / fade.duration))
                    }
                    let joined = try pixel(in: host, at: path[1])
                    XCTAssertEqual(Double(joined[3]) / 255, Double(newest.opacity), accuracy: 1 / 255)
                    previous.isHidden = true
                    XCTAssertEqual(joined, try pixel(in: host, at: path[1]))
                    previous.isHidden = false

                    let tail = try pixel(in: host, at: path[0])
                    XCTAssertEqual(Double(tail[3]) / 255, Double(previous.opacity), accuracy: 1 / 255)
                }
            }
        }
    }

    @MainActor func testAFullReversalReusesTheCoveredMarkAfterItFades() async throws {
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: 220, height: 200)
        host.speed = 0
        let effect = TrailEffect(settings: .init(lineWidth: 32, lifetime: 1), enabled: true)
        effect.attach(to: host)

        effect.update(point: CGPoint(x: 20, y: 80), time: 0)
        host.timeOffset = 0.25
        effect.update(point: CGPoint(x: 120, y: 80), time: 0.25)
        host.timeOffset = 0.5
        effect.update(point: CGPoint(x: 20, y: 80), time: 0.5)

        let surface = try XCTUnwrap(host.sublayers?.first)
        let covered = try XCTUnwrap(surface.sublayers?.first as? CAShapeLayer)
        XCTAssertNil(covered.backgroundColor)
        XCTAssertTrue(try XCTUnwrap(covered.path).isEmpty)

        host.timeOffset = 1.3
        effect.update(point: CGPoint(x: 20, y: 130), time: 1.3)
        XCTAssertTrue(surface.sublayers?.first === covered)
        XCTAssertNil(covered.path)
        XCTAssertNotNil(covered.backgroundColor)
    }

    @MainActor private func pixel(in layer: CALayer, at point: CGPoint) throws -> [UInt8] {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: space, bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue |
                                                 CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0.5 - point.x, y: 0.5 - point.y)
        layer.render(in: context)
        let data = try XCTUnwrap(context.data)
        return Array(UnsafeRawBufferPointer(start: data, count: 4))
    }
}
