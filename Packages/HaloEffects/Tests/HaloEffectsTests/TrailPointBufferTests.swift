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
}
