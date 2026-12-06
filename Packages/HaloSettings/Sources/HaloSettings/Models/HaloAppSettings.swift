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
    /// Whether Cursor Halo should launch automatically at login (default: `false`).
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
