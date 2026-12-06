import HaloEffects
import HaloSettings
import Foundation

// 두 패키지가 같은 이름의 설정 타입을 따로 갖고 있어 모듈 이름으로 구분한다.
// HaloSettings(저장·UI 쪽 모델) → HaloEffects(렌더러 입력) 한 방향 변환만 둔다.

public extension HaloEffects.HighlightSettings {
    init(_ s: HaloSettings.HighlightSettings) {
        self.init(shape: s.shape == .ring ? .ring : .disc, diameter: s.diameter, ringWidth: s.ringLineWidth,
                  colorHex: s.color.hexString, opacity: s.opacity,
                  idleFadeDelay: s.idleFade.isEnabled ? s.idleFade.delaySeconds : nil,
                  idleFadeDuration: s.idleFade.fadeDurationSeconds)
    }
}

public extension HaloEffects.ClickRippleSettings {
    init(_ s: HaloSettings.ClickRippleSettings) {
        self.init(leftColorHex: s.leftClickColor.hexString, rightColorHex: s.rightClickColor.hexString,
                  maximumDiameter: s.maxDiameter, duration: s.durationSeconds, lineWidth: s.lineWidth,
                  opacity: s.opacity, rainbow: s.isRainbow, reversesDirections: s.reversesDirections)
    }
}

public extension HaloEffects.SpotlightSettings {
    init(_ s: HaloSettings.SpotlightSettings) {
        self.init(radius: s.radius, darkness: s.dimOpacity, edgeSoftness: s.edgeSoftness,
                  colorHex: s.dimColor.hexString, fadeDuration: s.fadeDurationSeconds)
    }
}

public extension HaloEffects.TrailSettings {
    init(_ s: HaloSettings.TrailSettings) {
        self.init(style: s.style == .sparkleParticles ? .sparkles : .line, colorHex: s.color.hexString,
                  rainbow: s.isRainbow, lineWidth: s.lineWidth, particleSize: s.particleSize,
                  lifetime: s.lifetimeSeconds, particlesPerSecond: s.particleBirthRate, opacity: s.opacity,
                  gradientPreset: GradientPreset(rawValue: s.colorMode.rawValue))
    }
}

public extension CursorHaloSettings {
    /// 오버레이 창과 마우스 모니터를 띄울 필요가 있는지. 아무것도 안 그리면 전부 내려 CPU 0 을 보장한다.
    var showsEffects: Bool {
        let e = effects
        return isMasterEnabled
            && (e.highlight.isEnabled || e.clickRipple.isEnabled || e.spotlight.isEnabled || e.trail.isEnabled)
    }
}

public extension HotkeyAction {
    /// 이 동작이 적용하는 기본 프리셋 (토글 동작이면 nil).
    var preset: BuiltInPresetID? {
        switch self {
        case .presetRecording: return .recording
        case .presetPresentation: return .presentation
        case .presetDecorative: return .decorative
        default: return nil
        }
    }
}

public extension SettingsStore {
    /// 단축키와 메뉴가 공유하는 동작. 설정은 항상 스토어를 거쳐 바뀌고, 화면 반영은 관찰자가 한다.
    func perform(_ action: HotkeyAction) throws {
        if let preset = action.preset {
            try applyPreset(preset)
            return
        }
        try update { s in
            switch action {
            case .toggleMaster: s.isMasterEnabled.toggle()
            case .toggleHighlight: s.effects.highlight.isEnabled.toggle()
            case .toggleSpotlight: s.effects.spotlight.isEnabled.toggle()
            case .toggleTrail: s.effects.trail.isEnabled.toggle()
            case .presetRecording, .presetPresentation, .presetDecorative: break
            }
        }
    }
}

public extension DisplayTargetMode {
    /// 연결된 화면 ID(`CGDirectDisplayID`) 가운데 효과를 그릴 화면의 index.
    /// 선택 모드는 선택∩연결만 그린다. 비었으면(전부 해제·선택 모니터 분리) 빈 배열 — 오버레이를 띄우지 않고
    /// 메뉴에 안내한다. 선택에서 뺀 화면(예: 공유하지 않는 개인 화면)에 효과를 몰래 되살리지 않기 위해서다.
    func screenIndexes(connected ids: [UInt32]) -> [Int] {
        guard case let .selected(chosen) = self else { return Array(ids.indices) }
        return ids.indices.filter { chosen.contains(ids[$0]) }
    }
}

public extension SettingsStore {
    /// 미래 버전 설정 보호 중에는 저장된 원본과 다른 기본값으로 화면을 덮거나 단축키를 점유하지 않는다.
    /// (쓰기가 막혀 있어 켠 효과를 끌 수도 없기 때문.) 메뉴에 경고만 띄운다.
    var isSuspended: Bool { isWriteBlockedForFutureVersion }
    var shouldShowEffects: Bool { !isSuspended && settings.showsEffects }
    var requestedHotkeys: HotkeyBindings { isSuspended ? HotkeyBindings() : settings.hotkeys }
}

/// 허용될 때만 실제 백엔드에 단축키를 등록한다. 앱은 미래 버전 보호 중 허용하지 않아,
/// 앱·설정 창 어느 경로에서 등록을 시도해도 순간 점유조차 일어나지 않는다.
@MainActor
public final class GatedHotkeyBackend: HotkeyBackend {
    /// 보류 중 등록 시도에 돌려주는 상태 (Carbon paramErr).
    public static let suspendedStatus: OSStatus = -50
    private let inner: any HotkeyBackend
    private let isAllowed: @MainActor () -> Bool

    public init(_ inner: any HotkeyBackend, isAllowed: @escaping @MainActor () -> Bool) {
        self.inner = inner
        self.isAllowed = isAllowed
    }

    public func installEventHandler(_ onHotKeyPressed: @escaping @MainActor @Sendable (UInt32) -> Void) throws {
        try inner.installEventHandler(onHotKeyPressed)
    }

    public func removeEventHandler() { inner.removeEventHandler() }

    public func register(identifier: UInt32, keyCode: UInt32, carbonModifiers: UInt32) throws -> HotkeyRegistrationHandle {
        guard isAllowed() else { throw HotkeyBackendError.osError(status: Self.suspendedStatus) }
        return try inner.register(identifier: identifier, keyCode: keyCode, carbonModifiers: carbonModifiers)
    }

    public func unregister(_ handle: HotkeyRegistrationHandle) { inner.unregister(handle) }
}

public extension HotkeyManager {
    /// 요청한 바인딩과 실제 등록 상태가 다르면(설정이 바뀌었거나 앞서 등록이 실패했으면) 다시 맞춘다.
    /// 다른 앱이 키를 놓아 주면 다음 호출에서 실패했던 단축키가 등록된다. 반환값은 지금도 실패 중인 항목.
    @discardableResult
    func sync(_ requested: HotkeyBindings) -> [HotkeyAction: HotkeyError] {
        registeredBindings == requested ? [:] : apply(bindings: requested)
    }
}
