import XCTest
@testable import HaloEffects

final class TrailPointBufferTests: XCTestCase {
    func testRateLimitsMotionAndConnectsSamplesInOrder() {
        var buffer = TrailPointBuffer()
        let first = CGPoint(x: 10, y: 10)
        let skipped = CGPoint(x: 15, y: 10)
        let next = CGPoint(x: 25, y: 20)

        XCTAssertEqual(buffer.record(point: first, time: 0, interval: 0.125, lifetime: 1), .init(start: nil, end: first))
        XCTAssertNil(buffer.record(point: skipped, time: 0.0625, interval: 0.125, lifetime: 1))
        XCTAssertEqual(buffer.record(point: next, time: 0.125, interval: 0.125, lifetime: 1),
                       .init(start: first, end: next, intermediate: [skipped]))
        XCTAssertNil(buffer.record(point: next, time: 0.25, interval: 0.125, lifetime: 1))
    }

    func testDoesNotBridgeAnExpiredTrailOrAcceptOutOfOrderInput() {
        var buffer = TrailPointBuffer()
        let first = CGPoint(x: 10, y: 10)
        let next = CGPoint(x: 800, y: 10)

        XCTAssertNotNil(buffer.record(point: first, time: 5, interval: 0.125, lifetime: 1))
        XCTAssertNil(buffer.record(point: next, time: 4, interval: 0.125, lifetime: 1))
        XCTAssertNil(buffer.record(point: next, time: .infinity, interval: 0.125, lifetime: 1))
        XCTAssertEqual(buffer.record(point: next, time: 6, interval: 0.125, lifetime: 1), .init(start: nil, end: next))
    }

    func testOnlyNearbyEmissionsSupplyCurvatureAfterAStopOrExpiredTrail() throws {
        var buffer = TrailPointBuffer()
        let points = (0..<7).map { CGPoint(x: 20 * $0, y: $0 * $0) }
        for (index, time) in [0.0, 0.016, 0.032, 0.100, 0.116, 0.800, 0.816].enumerated() {
            let mark = try XCTUnwrap(buffer.record(point: points[index], time: time, interval: 1 / 60,
                                                    lifetime: 0.6, sampleFastMotion: true))
            XCTAssertEqual(mark.start, index == 0 || index == 5 ? nil : points[index - 1])
            XCTAssertEqual(mark.previous, index == 2 ? points[0] : nil)
        }
    }

    func testFastLineSamplingKeepsNormalRateForSlowMotionAndCapsFastMotion() {
        for inputRate in [60.0, 90, 120, 125, 250, 500, 1_000] {
            var slow = TrailPointBuffer()
            var fast = TrailPointBuffer()
            var standard = TrailPointBuffer()
            var previousFastTime = -Double.infinity
            var fastCount = 0
            for tick in 0...Int(inputRate) {
                let time = Double(tick) / inputRate
                let slowPoint = CGPoint(x: 100 * time, y: 20)
                let slowMark = slow.record(point: slowPoint, time: time, interval: 1 / 60, lifetime: 0.6,
                                           sampleFastMotion: true)
                XCTAssertEqual(slowMark, standard.record(point: slowPoint, time: time, interval: 1 / 60, lifetime: 0.6))
                let fastPoint = CGPoint(x: 1_600 * time, y: 20)
                if let mark = fast.record(point: fastPoint, time: time, interval: 1 / 60, lifetime: 0.6,
                                          sampleFastMotion: true) {
                    XCTAssertEqual(mark.end, fastPoint)
                    XCTAssertGreaterThanOrEqual(time - previousFastTime + 1e-12, 0.008)
                    previousFastTime = time
                    fastCount += 1
                }
            }
            XCTAssertEqual(fastCount, min(Int(inputRate), 125) + 1, "\(inputRate) Hz input")
        }
    }
}
