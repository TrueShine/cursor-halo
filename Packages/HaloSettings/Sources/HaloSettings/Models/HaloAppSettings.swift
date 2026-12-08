import Foundation

/// Target display selection mode for cursor effect overlays (`docs/PLAN.md` Section 3-2).
public enum DisplayTargetMode: Codable, Equatable, Hashable, Sendable {
    /// Render effects across all connected displays.
    case all
    /// Render effects only on displays whose `CGDirectDisplayID` appears in `displayIDs`.
    case selected([UInt32])
}

/// Root persisted settings model for Cursor Halo.
public struct CursorHaloSettings: Codable, Equatable, Hashable, Sendable {
    /// Global master toggle for all cursor effects.
    public var isMasterEnabled: Bool
    /// Legacy local preference used for the one-time migration to macOS Login Items.
    public var launchAtLogin: Bool
    /// Which connected displays should host effect overlays.
    public var displayTarget: DisplayTargetMode
    /// Current active effect settings (highlight, click ripple, spotlight, trail).
    public var effects: EffectSettings
    /// Identifier of the currently applied preset, if any.
    public var activePresetID: String?
    /// Built-in and user-defined presets.
    public var presets: [EffectPreset]
    /// Global hotkey bindings for actions and preset switching.
    public var hotkeys: HotkeyBindings

    public static let `default` = CursorHaloSettings()

    public init(
        isMasterEnabled: Bool = true,
        launchAtLogin: Bool = false,
        displayTarget: DisplayTargetMode = .all,
        effects: EffectSettings = EffectPreset.recording.effects,
        activePresetID: String? = BuiltInPresetID.recording.rawValue,
        presets: [EffectPreset] = EffectPreset.builtInDefaults,
        hotkeys: HotkeyBindings = .default
    ) {
        self.isMasterEnabled = isMasterEnabled
        self.launchAtLogin = launchAtLogin
        self.displayTarget = displayTarget
        self.effects = effects
        self.activePresetID = activePresetID
        self.presets = presets
        self.hotkeys = hotkeys
    }

    private enum CodingKeys: String, CodingKey {
        case isMasterEnabled, launchAtLogin, displayTarget, effects
        case activePresetID, presets, hotkeys
    }

    static let omitLegacyLoginPreference = CodingUserInfoKey(rawValue: "omitLegacyLoginPreference")!

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isMasterEnabled, forKey: .isMasterEnabled)
        if encoder.userInfo[Self.omitLegacyLoginPreference] == nil {
            try container.encode(launchAtLogin, forKey: .launchAtLogin)
        }
        try container.encode(displayTarget, forKey: .displayTarget)
        try container.encode(effects, forKey: .effects)
        try container.encodeIfPresent(activePresetID, forKey: .activePresetID)
        try container.encode(presets, forKey: .presets)
        try container.encode(hotkeys, forKey: .hotkeys)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = CursorHaloSettings.default
        self.isMasterEnabled = container.decodeLossy(
            Bool.self,
            forKey: .isMasterEnabled,
            default: defaults.isMasterEnabled
        )
        self.launchAtLogin = container.decodeLossy(
            Bool.self,
            forKey: .launchAtLogin,
            default: defaults.launchAtLogin
        )
        self.displayTarget = container.decodeLossy(
            DisplayTargetMode.self,
            forKey: .displayTarget,
            default: defaults.displayTarget
        )
        self.effects = container.decodeLossy(
            EffectSettings.self,
            forKey: .effects,
            default: defaults.effects
        )
        if container.contains(.activePresetID) {
            self.activePresetID = (try? container.decodeIfPresent(String.self, forKey: .activePresetID)) ?? nil
        } else {
            self.activePresetID = defaults.activePresetID
        }
        if container.contains(.presets) {
            let rawPresets = try container.decode([LossyDecodable<EffectPreset>].self, forKey: .presets)
            self.presets = rawPresets.compactMap(\.value)
        } else {
            self.presets = defaults.presets
        }
        self.hotkeys = container.decodeLossy(
            HotkeyBindings.self,
            forKey: .hotkeys,
            default: defaults.hotkeys
        )
    }

    /// The currently active preset if `activePresetID` matches an entry in `presets`.
    public var activePreset: EffectPreset? {
        guard let activePresetID else { return nil }
        return presets.first(where: { $0.id == activePresetID })
    }

    /// `true` when an active preset is selected and `effects` differs from that preset's saved effects.
    public var isActivePresetModified: Bool {
        guard let activePreset else { return false }
        return effects != activePreset.effects
    }

    /// Returns a sanitized copy with all numeric effect parameters clamped to valid ranges.
    public func clamped() -> CursorHaloSettings {
        CursorHaloSettings(
            isMasterEnabled: isMasterEnabled,
            launchAtLogin: launchAtLogin,
            displayTarget: displayTarget,
            effects: effects.clamped(),
            activePresetID: activePresetID,
            presets: presets.map { preset in
                EffectPreset(
                    id: preset.id,
                    name: preset.name,
                    isBuiltIn: preset.isBuiltIn,
                    effects: preset.effects.clamped(),
                    associatedBundleIDs: preset.associatedBundleIDs
                )
            },
            hotkeys: hotkeys
        )
    }
}
