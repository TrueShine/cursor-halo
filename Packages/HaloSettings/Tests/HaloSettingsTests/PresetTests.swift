import Foundation
import Testing
@testable import HaloSettings

@Suite("Preset Management Tests")
struct PresetTests {
    private func makeStore() -> (SettingsStore, UserDefaults, String) {
        let suiteName = "com.trueshine.cursorhalo.presets.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        return (store, defaults, suiteName)
    }

    @Test("Three built-in presets match docs/PLAN.md Section 2-3")
    func builtInPresetsMatchPlan() {
        let recording = EffectPreset.recording
        #expect(recording.isBuiltIn == true)
        #expect(recording.effects.highlight.isEnabled == true)
        #expect(recording.effects.highlight.diameter == 56.0)
        #expect(recording.effects.highlight.opacity == 0.35)
        #expect(recording.effects.highlight.idleFade.isEnabled == false)
        #expect(recording.effects.clickRipple.isEnabled == true)
        #expect(recording.effects.clickRipple.maxDiameter == 120.0)
        #expect(recording.effects.clickRipple.durationSeconds == 0.5)
        #expect(recording.effects.spotlight.isEnabled == false)
        #expect(recording.effects.trail.isEnabled == false)

        let presentation = EffectPreset.presentation
        #expect(presentation.isBuiltIn == true)
        #expect(presentation.effects.highlight.isEnabled == true)
        #expect(presentation.effects.highlight.diameter == 80.0)
        #expect(presentation.effects.highlight.opacity == 0.30)
        #expect(presentation.effects.highlight.idleFade.isEnabled == true)
        #expect(presentation.effects.highlight.idleFade.delaySeconds == 3.0)
        #expect(presentation.effects.clickRipple.isEnabled == true)
        #expect(presentation.effects.clickRipple.maxDiameter == 160.0)
        #expect(presentation.effects.clickRipple.durationSeconds == 0.6)
        #expect(presentation.effects.spotlight.isEnabled == false)
        #expect(presentation.effects.spotlight.radius == 200.0)
        #expect(presentation.effects.spotlight.dimOpacity == 0.55)
        #expect(presentation.effects.trail.isEnabled == false)

        let decorative = EffectPreset.decorative
        #expect(decorative.isBuiltIn == true)
        #expect(decorative.effects.highlight.isEnabled == false)
        #expect(decorative.effects.highlight.idleFade.isEnabled == false)
        #expect(decorative.effects.clickRipple.isEnabled == true)
        #expect(decorative.effects.clickRipple.isRainbow == true)
        #expect(decorative.effects.spotlight.isEnabled == false)
        #expect(decorative.effects.trail.isEnabled == true)
        #expect(decorative.effects.trail.style == .sparkleParticles)
        #expect(decorative.effects.trail.isRainbow == true)
    }

    @Test("Applying built-in presets updates active effects and persists")
    func applyBuiltInPresets() throws {
        let (store, defaults, suiteName) = makeStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        try store.applyPreset(.presentation)
        #expect(store.activePreset?.id == BuiltInPresetID.presentation.rawValue)
        #expect(store.settings.effects == EffectPreset.presentation.effects)

        try store.applyPreset(.decorative)
        #expect(store.activePreset?.id == BuiltInPresetID.decorative.rawValue)
        #expect(store.settings.effects.trail.isEnabled == true)
        #expect(store.settings.effects.highlight.isEnabled == false)

        // Verify persistence across reload.
        let reloaded = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        #expect(reloaded.activePreset?.id == BuiltInPresetID.decorative.rawValue)
        #expect(reloaded.settings.effects == EffectPreset.decorative.effects)
    }

    @Test("User presets can be saved, overwritten, applied, and deleted")
    func userPresetLifecycle() throws {
        let (store, defaults, suiteName) = makeStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        try store.update { settings in
            settings.effects.highlight.diameter = 140
            settings.effects.spotlight.isEnabled = true
            settings.effects.spotlight.radius = 280
        }

        let created = try store.saveUserPreset(
            name: "  라이브 코딩  ",
            associatedBundleIDs: ["com.apple.dt.Xcode"]
        )
        #expect(created.name == "라이브 코딩")
        #expect(created.isBuiltIn == false)
        #expect(created.effects.highlight.diameter == 140)
        #expect(created.associatedBundleIDs == ["com.apple.dt.Xcode"])
        #expect(store.activePreset?.id == created.id)
        #expect(store.presets.count == 4)

        // Switch away, then re-apply user preset.
        try store.applyPreset(.recording)
        #expect(store.settings.effects.highlight.diameter == 56)

        try store.applyPreset(id: created.id)
        #expect(store.settings.effects.highlight.diameter == 140)
        #expect(store.settings.effects.spotlight.radius == 280)

        // Overwrite name and effects.
        var updatedEffects = created.effects
        updatedEffects.highlight.diameter = 92
        let modified = try store.overwritePreset(
            id: created.id,
            name: "데모용",
            effects: updatedEffects
        )
        #expect(modified.name == "데모용")
        #expect(store.settings.effects.highlight.diameter == 92)

        // Delete user preset.
        try store.deleteUserPreset(id: created.id)
        #expect(store.presets.count == 3)
        #expect(store.activePreset == nil)
    }

    @Test("Protects built-in presets from deletion and supports resetting modified built-ins")
    func builtInProtectionAndReset() throws {
        let (store, defaults, suiteName) = makeStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(throws: PresetError.cannotDeleteBuiltInPreset(id: BuiltInPresetID.recording.rawValue)) {
            try store.deleteUserPreset(id: BuiltInPresetID.recording.rawValue)
        }

        #expect(throws: PresetError.emptyPresetName) {
            _ = try store.saveUserPreset(name: "   ")
        }

        #expect(throws: PresetError.presetNotFound(id: "missing")) {
            _ = try store.applyPreset(id: "missing")
        }

        // Customize built-in presentation preset, then reset it to factory defaults.
        try store.applyPreset(.presentation)
        var customEffects = EffectPreset.presentation.effects
        customEffects.highlight.diameter = 150
        try store.overwritePreset(id: BuiltInPresetID.presentation.rawValue, effects: customEffects)
        #expect(store.settings.effects.highlight.diameter == 150)

        let restored = try store.resetBuiltInPreset(.presentation)
        #expect(restored == EffectPreset.presentation)
        #expect(store.settings.effects.highlight.diameter == 80)
    }
}
