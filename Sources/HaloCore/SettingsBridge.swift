import HaloEffects
import HaloSettings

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
                  opacity: s.opacity, rainbow: s.isRainbow)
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
                  lifetime: s.lifetimeSeconds, particlesPerSecond: s.particleBirthRate, opacity: s.opacity)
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
