import Foundation
import HaloCore
import HaloEffects
import HaloSettings
import XCTest

final class TrailSettingsTests: XCTestCase {
    func testLegacyTrailColorDecoding() throws {
        let defaults = try JSONDecoder().decode(HaloSettings.TrailSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(defaults.colorMode, .solid)

        for isRainbow in [false, true] {
            let legacy = #"{"effects":{"trail":{"isRainbow":\#(isRainbow),"lineWidth":12}}}"#
            let envelope = #"{"schemaVersion":1,"settings":\#(legacy)}"#
            for payload in [legacy, envelope] {
                let trail = try SettingsMigrator().decodeAndMigrate(Data(payload.utf8)).settings.effects.trail
                XCTAssertEqual(trail.colorMode, isRainbow ? .rainbow : .solid)
                XCTAssertEqual(trail.lineWidth, 12)
                let renderer = HaloEffects.TrailSettings(trail)
                XCTAssertEqual(renderer.rainbow, isRainbow)
                XCTAssertNil(renderer.gradientPreset)
            }
        }

        let unknown = Data(#"{"colorMode":"unknown","isRainbow":true,"lineWidth":20}"#.utf8)
        let fallback = try JSONDecoder().decode(HaloSettings.TrailSettings.self, from: unknown)
        XCTAssertEqual(fallback.colorMode, .rainbow)
        XCTAssertEqual(fallback.lineWidth, 20)
    }

    func testGradientSelectionPersistsAndMapsToRenderer() throws {
        let suite = "HaloCoreTests.trail.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let cases: [(HaloSettings.TrailSettings.ColorMode, HaloEffects.TrailSettings.GradientPreset)] = [
            (.sunset, .sunset), (.ocean, .ocean), (.aurora, .aurora), (.cottonCandy, .cottonCandy),
        ]
        let solidColor = try HaloSettings.HexColor(hex: "#12345680")
        for (mode, expectedPreset) in cases {
            let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
            try store.update {
                $0.effects.trail.color = solidColor
                $0.effects.trail.colorMode = mode
            }
            let reopened = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
            let trail = reopened.settings.effects.trail
            XCTAssertEqual(trail.colorMode, mode)
            XCTAssertEqual(trail.color, solidColor)
            XCTAssertEqual(HaloEffects.TrailSettings(trail).gradientPreset, expectedPreset)
        }
    }
}
