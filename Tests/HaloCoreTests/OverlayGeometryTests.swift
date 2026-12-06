import XCTest
import HaloCore

final class OverlayGeometryTests: XCTestCase {
    // 이 저장소 작업 Mac 배치: 주 모니터 위에 보조 모니터, 보조 원점이 음수
    let screens = [CGRect(x: 0, y: 0, width: 2336, height: 1510),
                   CGRect(x: -118, y: -1600, width: 2560, height: 1600)]

    func testCenterOfSecondaryMapsToItsLocalCenter() {
        let p = OverlayGeometry.placements(center: CGPoint(x: 1162, y: -800), radius: 28, screens: screens)
        XCTAssertEqual(p, [1: CGPoint(x: 1280, y: 800)])
    }

    func testNearBoundaryDrawsOnBothScreens() {
        // 경계(y=0) 2pt 위: 원 아래쪽 26pt 가 보조 모니터로 넘어간다
        let p = OverlayGeometry.placements(center: CGPoint(x: 500, y: 2), radius: 28, screens: screens)
        XCTAssertEqual(p[0], CGPoint(x: 500, y: 2))
        XCTAssertEqual(p[1], CGPoint(x: 618, y: 1602))
    }

    func testFarFromBoundaryDrawsOnOneScreen() {
        let p = OverlayGeometry.placements(center: CGPoint(x: 500, y: 700), radius: 60, screens: screens)
        XCTAssertEqual(p, [0: CGPoint(x: 500, y: 700)])
    }

    func testOffAllScreensDrawsNothing() {
        XCTAssertTrue(OverlayGeometry.placements(center: CGPoint(x: 5000, y: 5000), radius: 28, screens: screens).isEmpty)
    }
}
