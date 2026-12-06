import HaloCore
import HaloEffects
import HaloSettings
import QuartzCore
import XCTest

/// PR #5 리뷰 발견 1~4 재현 테스트.
@MainActor
final class RerouteOnApplyTests: XCTestCase {
    // 주 모니터 위에 보조 모니터, 경계는 y = 0
    let frames = [CGRect(x: 0, y: 0, width: 2336, height: 1510), CGRect(x: -118, y: -1600, width: 2560, height: 1600)]
    lazy var layers: [CALayer] = frames.map { f in
        let l = CALayer()
        l.frame = CGRect(origin: .zero, size: f.size)
        return l
    }

    func surface(_ i: Int, _ name: String) -> CALayer { layers[i].sublayers!.first { $0.name == name }! }
    func highlightVisible(_ i: Int) -> Bool { !surface(i, "HaloEffects.Highlight").sublayers!.first!.isHidden }

    // 발견 1: 경계 위 33pt 에 정지한 채 지름 56 → 80 (⌃⌥2 발표 프리셋) — 원 아래쪽이 보조 화면으로 넘어간다.
    func testHighlightGrowingAcrossBoundaryWhileStillReroutes() {
        var e = EffectPreset.recording.effects
        e.trail.isEnabled = true
        let fx = OverlayEffects(frames: frames, layers: layers, settings: e)
        fx.move(to: CGPoint(x: 500, y: 33), time: 1)
        fx.click(.left, at: CGPoint(x: 500, y: 33))
        XCTAssertFalse(highlightVisible(1))
        let trailMarks = (0..<2).map { surface($0, "HaloEffects.Trail").sublayers?.count ?? 0 }
        let ripples = (0..<2).map { surface($0, "HaloEffects.ClickRipple").sublayers?.count ?? 0 }

        e.highlight.diameter = 80
        fx.apply(e)
        XCTAssertTrue(highlightVisible(0))
        XCTAssertTrue(highlightVisible(1), "커서를 움직이지 않아도 커진 원이 보조 화면에 걸쳐야 한다")
        // 재라우팅은 트레일 점을 만들거나 클릭을 재생하지 않는다.
        XCTAssertEqual((0..<2).map { surface($0, "HaloEffects.Trail").sublayers?.count ?? 0 }, trailMarks)
        XCTAssertEqual((0..<2).map { surface($0, "HaloEffects.ClickRipple").sublayers?.count ?? 0 }, ripples)
    }

    func testSpotlightRadiusGrowingAcrossBoundaryWhileStillReroutes() {
        var e = EffectPreset.recording.effects
        e.spotlight.isEnabled = true
        e.spotlight.radius = 60
        e.spotlight.edgeSoftness = 0
        let fx = OverlayEffects(frames: frames, layers: layers, settings: e)
        fx.move(to: CGPoint(x: 500, y: 100), time: 1)
        XCTAssertNil(surface(1, "HaloEffects.Spotlight").mask, "구멍이 안 걸친 화면은 전체가 어둡다")

        e.spotlight.radius = 150
        fx.apply(e)
        XCTAssertNotNil(surface(1, "HaloEffects.Spotlight").mask, "반경을 늘리면 정지 중에도 보조 화면에 구멍이 생겨야 한다")
    }

    // 꺼진 효과는 이동 순회에서 빠지지만, 다시 켜면 마지막 위치에 바로 나타난다.
    func testDisabledEffectSkippedWhileMovingAppearsAtLatestPointWhenEnabled() {
        var e = EffectPreset.recording.effects
        e.highlight.isEnabled = false
        let fx = OverlayEffects(frames: frames, layers: layers, settings: e)
        fx.move(to: CGPoint(x: 500, y: 700), time: 1)
        fx.move(to: CGPoint(x: 500, y: -800), time: 2)
        e.highlight.isEnabled = true
        fx.apply(e)
        XCTAssertFalse(highlightVisible(0))
        XCTAssertTrue(highlightVisible(1))
    }
}

final class DisplayTargetTests: XCTestCase {
    // 발견 2: 저장된 대상 모니터만 고른다.
    func testSelectedDisplaysFilterConnectedScreens() {
        let ids: [UInt32] = [1, 4, 7]
        XCTAssertEqual(DisplayTargetMode.all.screenIndexes(connected: ids), [0, 1, 2])
        XCTAssertEqual(DisplayTargetMode.selected([4]).screenIndexes(connected: ids), [1])
        XCTAssertEqual(DisplayTargetMode.selected([7, 1, 99]).screenIndexes(connected: ids), [0, 2])
    }

    // 재검증 1: 선택이 비었거나 선택한 모니터가 모두 분리되면 다른 화면으로 되살리지 않는다(오버레이 없음 + 메뉴 안내).
    func testEmptyOrDisconnectedSelectionShowsNoScreen() {
        XCTAssertEqual(DisplayTargetMode.selected([]).screenIndexes(connected: [1, 4]), [])
        XCTAssertEqual(DisplayTargetMode.selected([99]).screenIndexes(connected: [1, 4]), [])
        XCTAssertEqual(DisplayTargetMode.selected([4]).screenIndexes(connected: []), [])
        XCTAssertEqual(DisplayTargetMode.all.screenIndexes(connected: [1, 4]), [0, 1])
    }
}

@MainActor
private final class FakeBackend: HotkeyBackend {
    var blocked: Set<UInt32> = []    // 다른 앱이 점유한 keyCode
    var registerCalls = 0
    private var next: UInt64 = 0

    func installEventHandler(_ onHotKeyPressed: @escaping @MainActor (UInt32) -> Void) throws {}
    func removeEventHandler() {}
    func register(identifier: UInt32, keyCode: UInt32, carbonModifiers: UInt32) throws -> HotkeyRegistrationHandle {
        registerCalls += 1
        if blocked.contains(keyCode) { throw HotkeyBackendError.conflict(status: -9878) }
        next += 1
        return HotkeyRegistrationHandle(rawID: next)
    }
    func unregister(_ handle: HotkeyRegistrationHandle) {}
}

@MainActor
final class HotkeySyncTests: XCTestCase {
    // 발견 3: 외부 충돌이 풀리면 실패했던 단축키가 다시 등록된다. 요청 == 실제면 아무것도 안 한다.
    func testFailedShortcutIsRetriedOnNextSync() {
        let backend = FakeBackend()
        let manager = HotkeyManager(backend: backend)
        let masterKey = HotkeyAction.toggleMaster.defaultShortcut.keyCode
        backend.blocked = [masterKey]

        let first = manager.sync(.default)
        XCTAssertEqual(Array(first.keys), [.toggleMaster])
        XCTAssertNil(manager.registeredShortcut(for: .toggleMaster))

        backend.blocked = []
        XCTAssertTrue(manager.sync(.default).isEmpty)
        XCTAssertEqual(manager.registeredBindings, .default)

        let calls = backend.registerCalls
        XCTAssertTrue(manager.sync(.default).isEmpty)
        XCTAssertEqual(backend.registerCalls, calls, "이미 맞으면 다시 등록하지 않는다")
    }

    // 발견 4: 미래 버전 보호 중엔 렌더링·단축키 등록을 보류한다.
    func testSuspendedStoreShowsNothingAndRequestsNoHotkeys() {
        let suite = "HaloCoreTests.suspend.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        d.set(Data(#"{"schemaVersion":999,"settings":{"isMasterEnabled":false}}"#.utf8),
              forKey: SettingsStore.defaultStorageKey)
        let store = SettingsStore(userDefaults: d, notificationCenter: NotificationCenter())
        XCTAssertTrue(store.settings.showsEffects, "보호 중 메모리 설정은 기본값(켜짐)이라 그대로 쓰면 안 된다")
        XCTAssertTrue(store.isSuspended)
        XCTAssertFalse(store.shouldShowEffects)
        XCTAssertEqual(store.requestedHotkeys, HotkeyBindings())

        let manager = HotkeyManager(backend: FakeBackend())
        manager.sync(.default)
        manager.sync(store.requestedHotkeys)
        XCTAssertEqual(manager.registeredBindings, HotkeyBindings(), "보호 상태로 바뀌면 점유한 단축키를 놓는다")
    }

    // 재검증 2: 보호 중에는 어떤 경로(설정 창의 refreshHotkeys 와 같은 apply)로도 실제 등록이 일어나지 않는다.
    func testGatedBackendNeverRegistersWhileSuspended() {
        let suite = "HaloCoreTests.gate.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        d.set(Data(#"{"schemaVersion":999,"settings":{}}"#.utf8), forKey: SettingsStore.defaultStorageKey)
        let store = SettingsStore(userDefaults: d, notificationCenter: NotificationCenter())
        let inner = FakeBackend()
        let manager = HotkeyManager(backend: GatedHotkeyBackend(inner) { !store.isSuspended })

        let errors = manager.apply(bindings: store.settings.hotkeys)   // 설정 창이 여는 순간 하는 호출과 같다
        XCTAssertEqual(inner.registerCalls, 0, "실제 백엔드에 등록 시도가 한 번도 가지 않아야 한다")
        XCTAssertEqual(manager.registeredBindings, HotkeyBindings())
        XCTAssertEqual(Set(errors.keys), Set(HotkeyAction.allCases))

        try! store.resetToDefaults()                                    // 보호 해제 → 다음 동기화에서 등록
        XCTAssertTrue(manager.sync(store.requestedHotkeys).isEmpty)
        XCTAssertEqual(inner.registerCalls, HotkeyAction.allCases.count)
        XCTAssertEqual(manager.registeredBindings, .default)
    }

    func testNormalStoreRequestsSavedHotkeys() {
        let suite = "HaloCoreTests.normal.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: d, notificationCenter: NotificationCenter())
        XCTAssertFalse(store.isSuspended)
        XCTAssertTrue(store.shouldShowEffects)
        XCTAssertEqual(store.requestedHotkeys, .default)
    }
}
