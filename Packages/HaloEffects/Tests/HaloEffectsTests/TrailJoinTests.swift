import QuartzCore
import XCTest
@testable import HaloEffects

final class TrailJoinTests: XCTestCase {
    @MainActor func testRecordedArcBendsBetweenSamplesAndRendersItsEndpointOnTheSameFrame() async throws {
        let points = [-0.675, -0.225, 0.225].map { angle in
            CGPoint(x: 110 + 80 * sin(angle), y: 45 + 80 * cos(angle))
        }
        for mode in [TrailSettings(), .init(rainbow: true), .init(gradientPreset: .ocean)] {
            let host = CALayer()
            host.bounds = CGRect(x: 0, y: 0, width: 220, height: 200)
            host.contentsScale = 2
            host.speed = 0
            let effect = TrailEffect(settings: mode, enabled: true)
            effect.attach(to: host)

            for (time, point) in [(0.0, points[0]), (0.016, points[1]), (0.020, CGPoint(x: 110, y: 125)),
                                  (0.032, points[2])] {
                effect.recordLineMovement(point: point, time: time)
            }
            host.timeOffset = 0.032
            XCTAssertNil(effect.renderRecordedLine(at: 0.032))
            let marks = try XCTUnwrap(host.sublayers?.first?.sublayers as? [CAShapeLayer])
            XCTAssertEqual(marks.count, 2)
            for mark in marks {
                let fade = try XCTUnwrap(mark.animation(forKey: "lifetime") as? CABasicAnimation)
                mark.opacity = Float(try XCTUnwrap(fade.fromValue as? Double))
            }
            let newest = try XCTUnwrap(marks.last)
            XCTAssertEqual(try XCTUnwrap(newest.animation(forKey: "lifetime")).duration, 0.6, accuracy: 1e-9)
            let endpoint = try pixel(in: host, at: points[2])
            XCTAssertEqual(endpoint[3], 204)
            let join = try pixel(in: host, at: points[1])
            XCTAssertEqual(join, endpoint)
            marks[0].isHidden = true
            XCTAssertEqual(try pixel(in: host, at: points[1]), join)
            // The ideal arc reaches y=125 at x=110, while the straight chord stays below y=123.
            XCTAssertGreaterThan(try pixel(in: host, at: CGPoint(x: 110, y: 128))[3], 175)
            XCTAssertLessThan(try pixel(in: host, at: CGPoint(x: 110, y: 120))[3], 20)
        }
    }

    @MainActor func testIntermediateStraightInputPreventsABowAfterATurnAndOnRetracing() async throws {
        for (width, length, lastY) in [(8.0, 120.0, 120.0), (40.0, 120.0, 120.0),
                                      (8.0, 120.0, 119.5), (40.0, 120.0, 119.5),
                                      (40.0, 960.0, 119.5)] {
            let host = CALayer()
            host.bounds = CGRect(x: 0, y: 0, width: 180 + length, height: 200)
            host.contentsScale = 2
            host.speed = 0
            let effect = TrailEffect(settings: .init(lineWidth: width), enabled: true)
            effect.attach(to: host)

            let start = CGPoint(x: 100, y: 120)
            let end = CGPoint(x: 100 + length, y: 120)
            effect.recordLineMovement(point: CGPoint(x: 32, y: 160), time: 0)
            effect.recordLineMovement(point: start, time: 0.010)
            for index in 1...6 {
                let point = CGPoint(x: 100 + length * Double(index) / 8, y: 120)
                effect.recordLineMovement(point: point, time: 0.010 + Double(index) / 1_000)
            }
            effect.recordLineMovement(point: CGPoint(x: end.x - 1, y: lastY), time: 0.017)
            effect.recordLineMovement(point: end, time: 0.019)

            let surface = try XCTUnwrap(host.sublayers?.first)
            for retracing in [false, true] {
                let (frame, sampleTime, point) = retracing ? (0.128, 0.028, start) : (0.019, 0.019, end)
                if retracing {
                    effect.recordLineMovement(point: point, time: sampleTime)
                }
                host.timeOffset = sampleTime
                XCTAssertNil(effect.renderRecordedLine(at: sampleTime))
                let marks = try XCTUnwrap(surface.sublayers as? [CAShapeLayer])
                XCTAssertEqual(marks.count, retracing ? 3 : 2)
                for mark in marks {
                    let fade = try XCTUnwrap(mark.animation(forKey: "lifetime") as? CABasicAnimation)
                    let initial = try XCTUnwrap(fade.fromValue as? Double)
                    mark.opacity = Float(initial * max(0, 1 - (frame - fade.beginTime) / fade.duration))
                }
                let midX = start.x + length / 2
                let outside = CGPoint(x: midX, y: 119.5 - width * 0.625)
                let inside = CGPoint(x: midX, y: retracing ? 120 : 120 + width / 2 - 1.5)
                XCTAssertEqual(try pixel(in: host, at: outside)[3], 0)
                XCTAssertGreaterThan(try pixel(in: host, at: inside)[3], 160)
                XCTAssertGreaterThan(try pixel(in: host, at: point)[3], 160)
            }
        }
    }

    @MainActor func testDenseSShapedInputFollowsTheObservedPathAtEitherWidth() async throws {
        for width in [8.0, 40.0] {
            let host = CALayer()
            host.bounds = CGRect(x: 0, y: 0, width: 300, height: 200)
            host.speed = 0
            let effect = TrailEffect(settings: .init(lineWidth: width), enabled: true)
            effect.attach(to: host)
            effect.recordLineMovement(point: CGPoint(x: 32, y: 160), time: 0)
            effect.recordLineMovement(point: CGPoint(x: 100, y: 120), time: 0.010)
            for (index, y) in [121, 124, 126, 128, 127, 123, 116].enumerated() {
                let point = CGPoint(x: 115 + 15 * index, y: y)
                effect.recordLineMovement(point: point, time: 0.011 + Double(index) / 1_000)
            }
            effect.recordLineMovement(point: CGPoint(x: 220, y: 120), time: 0.019)
            host.timeOffset = 0.019
            XCTAssertNil(effect.renderRecordedLine(at: 0.019))
            let marks = try XCTUnwrap(host.sublayers?.first?.sublayers)
            XCTAssertEqual(marks.count, 2)
            marks.last?.opacity = 0.8
            XCTAssertGreaterThan(try pixel(in: host, at: CGPoint(x: 160, y: 128 + width / 2 - 2))[3], 175)
            XCTAssertEqual(try pixel(in: host, at: CGPoint(x: 160, y: 116 - width / 2))[3], 0)
        }
    }

    @MainActor func testClosedExcursionIsNotReplayedAfterPause() async throws {
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: 300, height: 200)
        host.speed = 0
        let effect = TrailEffect(enabled: true)
        effect.attach(to: host)
        let anchor = CGPoint(x: 100, y: 120)
        let outside = CGPoint(x: 102.5, y: 114)
        let end = CGPoint(x: 160, y: 120)
        for (time, point) in [(0.0, CGPoint(x: 66, y: 120)), (0.016, anchor), (0.020, CGPoint(x: 100, y: 113)),
                              (0.024, CGPoint(x: 105, y: 115)), (0.028, anchor)] {
            effect.recordLineMovement(point: point, time: time)
        }
        for time in [0.030, 0.499] {
            host.timeOffset = time
            XCTAssertNil(effect.renderRecordedLine(at: time))
            XCTAssertEqual(try pixel(in: host, at: outside)[3], 0)
        }
        effect.recordLineMovement(point: end, time: 0.500)
        host.timeOffset = 0.500
        XCTAssertNil(effect.renderRecordedLine(at: 0.500))
        let marks = try XCTUnwrap(host.sublayers?.first?.sublayers)
        XCTAssertEqual(marks.count, 2)
        marks.last?.opacity = 0.8
        XCTAssertEqual(try pixel(in: host, at: outside)[3], 0)
        XCTAssertEqual(try pixel(in: host, at: end)[3], 204)
    }

    @MainActor func testDenseBurstPreservesALateBendWithoutAddingLayers() async throws {
        for count in [32, 64] {
            let host = CALayer()
            host.bounds = CGRect(x: 0, y: 0, width: 300, height: 200)
            host.speed = 0
            let effect = TrailEffect(enabled: true)
            effect.attach(to: host)
            effect.recordLineMovement(point: CGPoint(x: 64, y: 120), time: 0)
            for index in 0...count {
                let phase = Double(index) / Double(count)
                let y = 120 + max(0, 1 - abs(phase - 0.75) / 0.20) * 36
                effect.recordLineMovement(point: CGPoint(x: 100 + 128 * phase, y: y), time: 0.016 + phase * 0.008)
            }
            host.timeOffset = 0.024
            XCTAssertNil(effect.renderRecordedLine(at: 0.024))
            let marks = try XCTUnwrap(host.sublayers?.first?.sublayers)
            XCTAssertEqual(marks.count, 2)
            marks.last?.opacity = 0.8
            XCTAssertEqual(try pixel(in: host, at: CGPoint(x: 196, y: 156))[3], 204)
            XCTAssertEqual(try pixel(in: host, at: CGPoint(x: 196, y: 120))[3], 0)
        }
    }

    @MainActor func testTerminalArcFadesAndRestartAndReversalUseStraightMarks() async throws {
        let points = [-0.675, -0.225, 0.225, 0.675].map { angle in
            CGPoint(x: 110 + 80 * sin(angle), y: 45 + 80 * cos(angle))
        }
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: 220, height: 200)
        host.speed = 0
        let effect = TrailEffect(enabled: true)
        effect.attach(to: host)
        let surface = try XCTUnwrap(host.sublayers?.first)
        for (point, time) in zip(points, [0.0, 0.016, 0.020]) {
            effect.recordLineMovement(point: point, time: time)
        }
        host.timeOffset = 0.020
        let deadline = try XCTUnwrap(effect.renderRecordedLine(at: 0.020))
        XCTAssertEqual(deadline, 0.028, accuracy: 1e-9)
        XCTAssertEqual(surface.sublayers?.count, 1)
        host.timeOffset = deadline
        XCTAssertNil(effect.renderRecordedLine(at: deadline))
        let endpoint = try XCTUnwrap(surface.sublayers?.last as? CAShapeLayer)
        XCTAssertNotNil(endpoint.path)
        let fade = try XCTUnwrap(endpoint.animation(forKey: "lifetime") as? CABasicAnimation)
        XCTAssertEqual(fade.duration, 0.592, accuracy: 1e-9)
        endpoint.opacity = Float(try XCTUnwrap(fade.fromValue as? Double))
        XCTAssertGreaterThan(try pixel(in: host, at: points[2])[3], 195)

        effect.recordLineMovement(point: points[2], time: 0.040)
        XCTAssertNil(effect.renderRecordedLine(at: 0.040))
        XCTAssertEqual(surface.sublayers?.count, 2)
        for (point, time) in [(points[3], 0.046), (points[2], 0.062), (CGPoint(x: 160, y: 165), 0.078)] {
            effect.recordLineMovement(point: point, time: time)
            host.timeOffset = time
            XCTAssertNil(effect.renderRecordedLine(at: time))
            let newest = try XCTUnwrap(surface.sublayers?.last as? CAShapeLayer)
            XCTAssertNil(newest.path)
            newest.opacity = 0.8
            XCTAssertEqual(try pixel(in: host, at: point)[3], 204)
        }
    }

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
