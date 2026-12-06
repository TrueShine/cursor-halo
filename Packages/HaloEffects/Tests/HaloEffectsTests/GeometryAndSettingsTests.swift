import XCTest
@testable import HaloEffects

final class GeometryAndSettingsTests: XCTestCase {
    func testConvertsScreenPointsWithNegativeOriginsAndOptionalFlip() {
        let frame = CGRect(x: -1920, y: -300, width: 1920, height: 1080)
        let point = CGPoint(x: -1800, y: -200)

        XCTAssertEqual(OverlayCoordinates.localPoint(fromScreen: point, in: frame), CGPoint(x: 120, y: 100))
        XCTAssertEqual(OverlayCoordinates.localPoint(fromScreen: point, in: frame, flipped: true), CGPoint(x: 120, y: 980))
    }

    func testSharedScreenBoundaryHasOneOwner() {
        let left = CGRect(x: -100, y: 0, width: 100, height: 200)
        let right = CGRect(x: 0, y: 0, width: 400, height: 200)
        let point = CGPoint(x: 0, y: 10)

        XCTAssertNil(OverlayCoordinates.localPoint(fromScreen: point, in: left))
        XCTAssertEqual(OverlayCoordinates.localPoint(fromScreen: point, in: right), CGPoint(x: 0, y: 10))
        XCTAssertNil(OverlayCoordinates.localPoint(fromScreen: CGPoint(x: CGFloat.nan, y: 0), in: right))
    }

    func testParsesRGBAndRGBAHexInSRGB() throws {
        let rgb = try XCTUnwrap(HexColor.parse(" #0a84fF\n"))
        let rgba = try XCTUnwrap(HexColor.parse("10203080"))
        XCTAssertEqual(rgb.colorSpace?.name, CGColorSpace.sRGB)
        XCTAssertEqual(rgb.numberOfComponents, 4)
        XCTAssertEqual(rgba.numberOfComponents, 4)
        for (actual, expected) in zip(try XCTUnwrap(rgb.components), [10.0 / 255, 132.0 / 255, 1, 1]) {
            XCTAssertEqual(actual, expected, accuracy: 0.000001)
        }
        for (actual, expected) in zip(try XCTUnwrap(rgba.components), [16.0 / 255, 32.0 / 255, 48.0 / 255, 128.0 / 255]) {
            XCTAssertEqual(actual, expected, accuracy: 0.000001)
        }
    }

    func testRejectsMalformedHex() {
        for value in ["", "#FFF", "##123456", "+12345", "#12345Z", "0x1234", "#12 456", "１２３４５６", "#123456789"] {
            XCTAssertNil(HexColor.parse(value), value)
        }
    }

    func testConfigurationRoundTripsWithCustomHexAndStyles() throws {
        try checkRoundTrip(HighlightSettings(shape: .ring, colorHex: "#10AAF096", idleFadeDelay: 3))
        try checkRoundTrip(HighlightSettings())
        try checkRoundTrip(ClickRippleSettings(rightColorHex: "#CC6A00", duration: 0.85))
        try checkRoundTrip(SpotlightSettings(radius: 250, edgeSoftness: 0, colorHex: "#442255"))
        try checkRoundTrip(TrailSettings(style: .sparkles, colorHex: "#123456", rainbow: true, lifetime: 1.25))
    }

    private func checkRoundTrip<T: Codable & Equatable>(_ value: T, file: StaticString = #filePath, line: UInt = #line) throws {
        let encoded = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(T.self, from: encoded), value, file: file, line: line)
    }
}
