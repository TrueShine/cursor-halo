import AppKit
import HaloEffects
import HaloSettings
import QuartzCore
import XCTest
@testable import HaloCore
@testable import HaloSettingsUI

final class ClickRippleInputTests: XCTestCase {
    @MainActor func testGlobalAndLocalMouseDownReachTheCorrectRippleAtTheEventLocation() async throws {
        let host = CALayer()
        let frame = CGRect(x: -500, y: 100, width: 500, height: 400)
        let effects = OverlayEffects(frames: [frame], layers: [host], settings: .default)

        func route(_ input: OverlayMouseEvent) {
            if let button = input.clickButton { effects.click(button, at: input.globalLocation) }
        }

        route(OverlayMouseEvent(type: .leftMouseDown, locationInWindow: CGPoint(x: -410, y: 170)))
        let windowPoint = CGPoint(x: 20, y: 35)
        route(OverlayMouseEvent(type: .rightMouseDown, locationInWindow: windowPoint) { point in
            XCTAssertEqual(point, windowPoint)
            return CGPoint(x: point.x - 350, y: point.y + 210)
        })
        for type in [NSEvent.EventType.otherMouseDown, .rightMouseUp, .leftMouseDragged, .mouseMoved] {
            route(OverlayMouseEvent(type: type, locationInWindow: CGPoint(x: -410, y: 170)))
        }

        let rippleLayer = try XCTUnwrap(host.sublayers?.last)
        let rings = try XCTUnwrap(rippleLayer.sublayers as? [CAShapeLayer])
        XCTAssertEqual(rings.count, 2)
        XCTAssertEqual(rings.first?.position, CGPoint(x: 90, y: 70))
        XCTAssertEqual(rings.last?.position, CGPoint(x: 170, y: 145))
        XCTAssertEqual(rings.first?.strokeColor, HaloEffects.HexColor.parse("#0A84FF"))
        XCTAssertEqual(rings.last?.strokeColor, HaloEffects.HexColor.parse("#FF9F0A"))
        XCTAssertEqual(try startScale(of: XCTUnwrap(rings.first)), 0.18)
        XCTAssertEqual(try startScale(of: XCTUnwrap(rings.last)), 1)

        var reversed = EffectSettings.default
        reversed.clickRipple.reversesDirections = true
        effects.apply(reversed)
        route(OverlayMouseEvent(type: .leftMouseDown, locationInWindow: CGPoint(x: -410, y: 170)))
        route(OverlayMouseEvent(type: .rightMouseDown, locationInWindow: CGPoint(x: -330, y: 245)))
        let reversedRings = try XCTUnwrap(rippleLayer.sublayers?.suffix(2))
        XCTAssertEqual(try startScale(of: XCTUnwrap(reversedRings.first)), 1)
        XCTAssertEqual(try startScale(of: XCTUnwrap(reversedRings.last)), 0.18)
    }

    @MainActor func testClickDirectionChangesPreviewBeforeApplyAndOverlayAfterApply() async throws {
        let suite = "ClickRippleInputTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults)
        let model = SettingsModel(store: store, hotkeys: HotkeyManager(backend: FakeBackend()))
        let host = CALayer()
        let frame = CGRect(x: -500, y: 100, width: 500, height: 400)
        let effects = OverlayEffects(frames: [frame], layers: [host], settings: store.settings.effects)
        let observation = store.addObserver { settings in
            MainActor.assumeIsolated { effects.apply(settings.effects) }
        }
        defer { observation.cancel() }
        let surface = try XCTUnwrap(host.sublayers?.last)

        func actualScales() throws -> [Double] {
            try [NSEvent.EventType.leftMouseDown, .rightMouseDown].map { type in
                let input = OverlayMouseEvent(type: type, locationInWindow: CGPoint(x: -410, y: 170))
                effects.click(try XCTUnwrap(input.clickButton), at: input.globalLocation)
                return try startScale(of: XCTUnwrap(surface.sublayers?.last))
            }
        }

        func checkPreview(outward: Bool) throws {
            let preview = EffectPreview(effect: .clickRipple, settings: model.previewEffects)
            let leftStart = preview.rippleFrames(at: 0.24).map(\.scale)
            let leftLater = preview.rippleFrames(at: 0.44).map(\.scale)
            let rightStart = preview.rippleFrames(at: 0.76).map(\.scale)
            let rightLater = preview.rippleFrames(at: 0.96).map(\.scale)
            XCTAssertEqual(leftStart, [outward ? 0.18 : 1])
            XCTAssertEqual(rightStart, [outward ? 1 : 0.18])
            XCTAssertEqual(try XCTUnwrap(leftStart.first) < XCTUnwrap(leftLater.first), outward)
            XCTAssertEqual(try XCTUnwrap(rightStart.first) < XCTUnwrap(rightLater.first), !outward)
        }

        try checkPreview(outward: true)
        model.clickDirectionBinding.wrappedValue = true
        try checkPreview(outward: false)
        XCTAssertEqual(try actualScales(), [0.18, 1])
        XCTAssertFalse(SettingsStore(userDefaults: defaults).settings.effects.clickRipple.reversesDirections)

        model.applyEffectEdits()
        try checkPreview(outward: false)
        XCTAssertEqual(try actualScales(), [1, 0.18])
        XCTAssertTrue(SettingsStore(userDefaults: defaults).settings.effects.clickRipple.reversesDirections)
        XCTAssertFalse(model.hasEffectEdits)
    }

    private func startScale(of ring: CALayer) throws -> Double {
        let timeline = try XCTUnwrap(ring.animation(forKey: "lifetime") as? CAAnimationGroup)
        let scale = timeline.animations?.compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "transform.scale" }
        return try XCTUnwrap(scale?.fromValue as? Double)
    }
}
