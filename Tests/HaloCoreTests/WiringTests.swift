import HaloCore
import HaloEffects
import HaloSettings
import QuartzCore
import XCTest

final class SettingsBridgeTests: XCTestCase {
    func testPresentationPresetMapsToRenderers() {
        let e = EffectPreset.presentation.effects
        let h = HaloEffects.HighlightSettings(e.highlight)
        XCTAssertEqual(h.diameter, 80)
        XCTAssertEqual(h.colorHex, "#FFD400")
        XCTAssertEqual(h.opacity, 0.30)
        XCTAssertEqual(h.idleFadeDelay, 3)       // 정지 페이드 켬 → 지연 전달
        XCTAssertEqual(HaloEffects.ClickRippleSettings(e.clickRipple).maximumDiameter, 160)
        let sp = HaloEffects.SpotlightSettings(e.spotlight)
        XCTAssertEqual(sp.radius, 200)
        XCTAssertEqual(sp.darkness, 0.55)
    }

    func testEnumAndOptionalMapping() {
        let d = EffectPreset.decorative.effects
        let t = HaloEffects.TrailSettings(d.trail)
        XCTAssertEqual(t.style, .sparkles)
        XCTAssertTrue(t.rainbow)
        XCTAssertTrue(HaloEffects.ClickRippleSettings(d.clickRipple).rainbow)
        XCTAssertNil(HaloEffects.HighlightSettings(EffectPreset.recording.effects.highlight).idleFadeDelay)

        var ring = HaloSettings.HighlightSettings()
        ring.shape = .ring
        ring.color = try! HexColor(hex: "#11223380")
        let h = HaloEffects.HighlightSettings(ring)
        XCTAssertEqual(h.shape, .ring)
        XCTAssertNotNil(HaloEffects.HexColor.parse(h.colorHex))   // 알파 포함 HEX 도 렌더러가 읽는다
    }

    func testShowsEffectsNeedsMasterAndAnyEffect() {
        var s = CursorHaloSettings()
        XCTAssertTrue(s.showsEffects)
        s.isMasterEnabled = false
        XCTAssertFalse(s.showsEffects)
        s.isMasterEnabled = true
        s.effects.highlight.isEnabled = false
        s.effects.clickRipple.isEnabled = false
        XCTAssertFalse(s.showsEffects)
        s.effects.trail.isEnabled = true
        XCTAssertTrue(s.showsEffects)
    }
}

final class StorePerformTests: XCTestCase {
    var defaults: UserDefaults!
    var store: SettingsStore!

    override func setUp() {
        let suite = "HaloCoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
    }

    func testTogglesFlipOnlyTheirSwitch() throws {
        let before = store.settings
        try store.perform(.toggleMaster)
        try store.perform(.toggleHighlight)
        try store.perform(.toggleSpotlight)
        try store.perform(.toggleTrail)
        let after = store.settings
        XCTAssertEqual(after.isMasterEnabled, !before.isMasterEnabled)
        XCTAssertEqual(after.effects.highlight.isEnabled, !before.effects.highlight.isEnabled)
        XCTAssertEqual(after.effects.spotlight.isEnabled, !before.effects.spotlight.isEnabled)
        XCTAssertEqual(after.effects.trail.isEnabled, !before.effects.trail.isEnabled)
        XCTAssertEqual(after.effects.clickRipple, before.effects.clickRipple)
    }

    func testPresetActionsApplyPresetAndNotifyObservers() throws {
        let seen = Box()
        let token = store.addObserver { seen.value = $0.activePresetID }
        try store.perform(.presetDecorative)
        XCTAssertEqual(store.settings.activePresetID, BuiltInPresetID.decorative.rawValue)
        XCTAssertEqual(store.settings.effects, EffectPreset.decorative.effects)
        XCTAssertEqual(seen.value, BuiltInPresetID.decorative.rawValue)
        try store.perform(.presetPresentation)
        XCTAssertEqual(store.settings.effects.highlight.diameter, 80)
        token.cancel()
    }

    func testEveryActionHasDefaultShortcutFromPlan() {
        // PLAN 2-2: ⌃⌥A/H/S/T, ⌃⌥1/2/3 — 앱은 store.settings.hotkeys 를 그대로 등록한다.
        let labels = HotkeyAction.allCases.map { CursorHaloSettings().hotkeys[$0]?.displayString }
        XCTAssertEqual(labels, ["⌃⌥A", "⌃⌥H", "⌃⌥S", "⌃⌥T", "⌃⌥1", "⌃⌥2", "⌃⌥3"])
    }

    func testWritesBlockedForFutureVersion() throws {
        let suite = "HaloCoreTests.future.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.set(Data(#"{"schemaVersion":999,"settings":{}}"#.utf8), forKey: SettingsStore.defaultStorageKey)
        let blocked = SettingsStore(userDefaults: d, notificationCenter: NotificationCenter())
        XCTAssertTrue(blocked.isWriteBlockedForFutureVersion)
        XCTAssertThrowsError(try blocked.perform(.toggleHighlight))
        XCTAssertThrowsError(try blocked.perform(.presetRecording))
        d.removePersistentDomain(forName: suite)
    }
}

private final class Box: @unchecked Sendable { var value: String? }

@MainActor
final class OverlayEffectsTests: XCTestCase {
    // 주 모니터 위에 보조 모니터 (OverlayGeometryTests 와 같은 배치)
    let frames = [CGRect(x: 0, y: 0, width: 2336, height: 1510), CGRect(x: -118, y: -1600, width: 2560, height: 1600)]
    lazy var layers: [CALayer] = frames.map { f in
        let l = CALayer()
        l.frame = CGRect(origin: .zero, size: f.size)
        return l
    }

    func make(_ e: EffectSettings = EffectPreset.recording.effects) -> OverlayEffects {
        OverlayEffects(frames: frames, layers: layers, settings: e)
    }

    /// 화면 i 하이라이트 원이 보이는지 (HaloEffects 가 이름 붙인 레이어 안의 도형).
    func highlightVisible(_ i: Int) -> Bool {
        let surface = layers[i].sublayers!.first { $0.name == "HaloEffects.Highlight" }!
        return !(surface.sublayers!.first!.isHidden)
    }

    func ripples(_ i: Int) -> Int {
        layers[i].sublayers!.first { $0.name == "HaloEffects.ClickRipple" }!.sublayers?.count ?? 0
    }

    func testAttachesFourRenderersPerScreenInOrder() {
        _ = make()
        for l in layers {
            XCTAssertEqual(l.sublayers?.map(\.name), ["HaloEffects.Spotlight", "HaloEffects.Trail",
                                                      "HaloEffects.Highlight", "HaloEffects.ClickRipple"])
        }
    }

    func testHighlightFollowsCursorAcrossBoundary() {
        let fx = make()
        fx.move(to: CGPoint(x: 500, y: 700), time: 1)
        XCTAssertTrue(highlightVisible(0))
        XCTAssertFalse(highlightVisible(1))
        fx.move(to: CGPoint(x: 500, y: 2), time: 2)   // 경계에 걸침 → 양쪽
        XCTAssertTrue(highlightVisible(0))
        XCTAssertTrue(highlightVisible(1))
        fx.move(to: CGPoint(x: 500, y: -800), time: 3)
        XCTAssertFalse(highlightVisible(0))
        XCTAssertTrue(highlightVisible(1))
    }

    func testClickRipplesOnEveryScreenItTouches() {
        let fx = make()
        fx.click(.left, at: CGPoint(x: 500, y: 700))
        XCTAssertEqual([ripples(0), ripples(1)], [1, 0])
        fx.click(.right, at: CGPoint(x: 500, y: 10))
        XCTAssertEqual([ripples(0), ripples(1)], [2, 1])
    }

    func testApplyTogglesAndRestylesImmediately() {
        let fx = make()
        fx.move(to: CGPoint(x: 500, y: 700), time: 1)
        var e = EffectPreset.recording.effects
        e.highlight.isEnabled = false
        e.spotlight.isEnabled = true
        e.clickRipple.isEnabled = false
        fx.apply(e)
        XCTAssertFalse(highlightVisible(0))
        XCTAssertTrue(fx.screens.allSatisfy { $0.spotlight.isEnabled && !$0.ripple.isEnabled })
        fx.click(.left, at: CGPoint(x: 500, y: 700))
        XCTAssertEqual(ripples(0), 0)

        e.highlight.isEnabled = true
        e.highlight.diameter = 120
        fx.apply(e)
        XCTAssertTrue(highlightVisible(0))   // 커서가 멈춰 있어도 켜는 즉시 마지막 위치에 보인다
        XCTAssertEqual(fx.screens[0].highlight.settings.diameter, 120)
    }

    func testDetachRemovesAllLayers() {
        make().detach()
        XCTAssertTrue(layers.allSatisfy { ($0.sublayers ?? []).isEmpty })
    }
}
