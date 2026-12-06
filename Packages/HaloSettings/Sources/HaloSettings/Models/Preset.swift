import Foundation

/// Identifiers for the three built-in presets defined in `docs/PLAN.md`.
public enum BuiltInPresetID: String, Codable, CaseIterable, Hashable, Sendable {
    case recording = "builtin.recording"
    case presentation = "builtin.presentation"
    case decorative = "builtin.decorative"

    /// Default factory preset for this built-in identifier.
    public var defaultPreset: EffectPreset {
        switch self {
        case .recording:
            return .recording
        case .presentation:
            return .presentation
        case .decorative:
            return .decorative
        }
    }
}

/// Errors thrown during preset management operations.
public enum PresetError: Error, Equatable, Sendable, LocalizedError {
    case presetNotFound(id: String)
    case cannotDeleteBuiltInPreset(id: String)
    case emptyPresetName
    case duplicatePresetID(id: String)

    public var errorDescription: String? {
        switch self {
        case .presetNotFound(let id):
            return "Preset not found: '\(id)'."
        case .cannotDeleteBuiltInPreset(let id):
            return "Built-in preset '\(id)' cannot be deleted."
        case .emptyPresetName:
            return "Preset name must not be empty."
        case .duplicatePresetID(let id):
            return "A preset with identifier '\(id)' already exists."
        }
    }
}

/// A named snapshot of all four effect settings, supporting built-in and user-defined presets.
public struct EffectPreset: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var name: String
    public let isBuiltIn: Bool
    public var effects: EffectSettings
    /// Reserved for future per-app automatic preset switching (`docs/PLAN.md` Section 5).
    public var associatedBundleIDs: [String]

    public init(
        id: String = UUID().uuidString,
        name: String,
        isBuiltIn: Bool = false,
        effects: EffectSettings,
        associatedBundleIDs: [String] = []
    ) {
        self.id = id
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.effects = effects.clamped()
        self.associatedBundleIDs = associatedBundleIDs
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, isBuiltIn, effects, associatedBundleIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawID = try container.decode(String.self, forKey: .id)
        let rawName = try container.decode(String.self, forKey: .name)
        let trimmedID = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty, !trimmedName.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .id,
                in: container,
                debugDescription: "EffectPreset requires non-empty id and name."
            )
        }
        self.id = trimmedID
        self.name = trimmedName
        self.isBuiltIn = container.decodeLossy(
            Bool.self,
            forKey: .isBuiltIn,
            default: BuiltInPresetID(rawValue: trimmedID) != nil
        )
        self.effects = container.decodeLossy(EffectSettings.self, forKey: .effects, default: .default).clamped()
        self.associatedBundleIDs = container.decodeLossy(
            [String].self,
            forKey: .associatedBundleIDs,
            default: []
        )
    }

    // MARK: - Built-in Defaults (docs/PLAN.md Section 2-3)

    /// 녹화용 프리셋: 하이라이트 56pt 노랑 35%, 클릭 물결 120pt 0.5초, 스포트라이트/트레일/정지 페이드 끔.
    public static let recording = EffectPreset(
        id: BuiltInPresetID.recording.rawValue,
        name: "녹화용",
        isBuiltIn: true,
        effects: EffectSettings(
            highlight: HighlightSettings(
                isEnabled: true,
                shape: .filledCircle,
                diameter: 56.0,
                ringLineWidth: 4.0,
                color: .highlightDefault,
                opacity: 0.35,
                idleFade: HighlightSettings.IdleFade(
                    isEnabled: false,
                    delaySeconds: 3.0,
                    fadeDurationSeconds: 0.3
                )
            ),
            clickRipple: ClickRippleSettings(
                isEnabled: true,
                leftClickColor: .leftClickDefault,
                rightClickColor: .rightClickDefault,
                isRainbow: false,
                maxDiameter: 120.0,
                durationSeconds: 0.5,
                lineWidth: 4.0,
                opacity: 0.80
            ),
            spotlight: SpotlightSettings(
                isEnabled: false,
                radius: 160.0,
                dimOpacity: 0.60,
                edgeSoftness: 40.0,
                dimColor: .spotlightDimDefault,
                fadeDurationSeconds: 0.2
            ),
            trail: TrailSettings(
                isEnabled: false,
                style: .line,
                color: .trailDefault,
                isRainbow: false,
                lineWidth: 8.0,
                particleSize: 6.0,
                lifetimeSeconds: 0.6,
                particleBirthRate: 60.0,
                opacity: 0.80
            )
        )
    )

    /// 발표용(Zoom) 프리셋: 하이라이트 80pt 노랑 30% + 정지 페이드(3초), 클릭 물결 160pt 0.6초,
    /// 스포트라이트 끔(반경 200pt, 어둡기 55% 준비), 트레일 끔.
    public static let presentation = EffectPreset(
        id: BuiltInPresetID.presentation.rawValue,
        name: "발표용 (Zoom)",
        isBuiltIn: true,
        effects: EffectSettings(
            highlight: HighlightSettings(
                isEnabled: true,
                shape: .filledCircle,
                diameter: 80.0,
                ringLineWidth: 4.0,
                color: .highlightDefault,
                opacity: 0.30,
                idleFade: HighlightSettings.IdleFade(
                    isEnabled: true,
                    delaySeconds: 3.0,
                    fadeDurationSeconds: 0.3
                )
            ),
            clickRipple: ClickRippleSettings(
                isEnabled: true,
                leftClickColor: .leftClickDefault,
                rightClickColor: .rightClickDefault,
                isRainbow: false,
                maxDiameter: 160.0,
                durationSeconds: 0.6,
                lineWidth: 4.0,
                opacity: 0.80
            ),
            spotlight: SpotlightSettings(
                isEnabled: false,
                radius: 200.0,
                dimOpacity: 0.55,
                edgeSoftness: 40.0,
                dimColor: .spotlightDimDefault,
                fadeDurationSeconds: 0.2
            ),
            trail: TrailSettings(
                isEnabled: false,
                style: .line,
                color: .trailDefault,
                isRainbow: false,
                lineWidth: 8.0,
                particleSize: 6.0,
                lifetimeSeconds: 0.6,
                particleBirthRate: 60.0,
                opacity: 0.80
            )
        )
    )

    /// 꾸미기용 프리셋: 하이라이트/스포트라이트 끔, 클릭 물결(무지개) 켬, 트레일(반짝이 파티클, 무지개) 켬.
    public static let decorative = EffectPreset(
        id: BuiltInPresetID.decorative.rawValue,
        name: "꾸미기용",
        isBuiltIn: true,
        effects: EffectSettings(
            highlight: HighlightSettings(
                isEnabled: false,
                shape: .filledCircle,
                diameter: 56.0,
                ringLineWidth: 4.0,
                color: .highlightDefault,
                opacity: 0.35,
                idleFade: HighlightSettings.IdleFade(
                    isEnabled: false,
                    delaySeconds: 3.0,
                    fadeDurationSeconds: 0.3
                )
            ),
            clickRipple: ClickRippleSettings(
                isEnabled: true,
                leftClickColor: .leftClickDefault,
                rightClickColor: .rightClickDefault,
                isRainbow: true,
                maxDiameter: 120.0,
                durationSeconds: 0.5,
                lineWidth: 4.0,
                opacity: 0.80
            ),
            spotlight: SpotlightSettings(
                isEnabled: false,
                radius: 160.0,
                dimOpacity: 0.60,
                edgeSoftness: 40.0,
                dimColor: .spotlightDimDefault,
                fadeDurationSeconds: 0.2
            ),
            trail: TrailSettings(
                isEnabled: true,
                style: .sparkleParticles,
                color: .trailDefault,
                isRainbow: true,
                lineWidth: 8.0,
                particleSize: 6.0,
                lifetimeSeconds: 0.6,
                particleBirthRate: 60.0,
                opacity: 0.80
            )
        )
    )

    /// All built-in presets in standard menu order.
    public static let builtInDefaults: [EffectPreset] = [
        .recording,
        .presentation,
        .decorative
    ]
}
