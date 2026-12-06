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
        XCTAssertEqual(buffer.record(point: next, time: 0.125, interval: 0.125, lifetime: 1), .init(start: first, end: next))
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
