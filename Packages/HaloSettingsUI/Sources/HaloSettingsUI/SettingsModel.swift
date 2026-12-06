import Foundation
import HaloSettings
import Observation
import SwiftUI

@MainActor
@Observable
final class SettingsModel {
    private struct SliderEdit: Equatable {
        let original: Double
        let value: Double
    }

    let store: SettingsStore
    private let hotkeys: HotkeyManager
    @ObservationIgnored private var observation: SettingsObservationToken?
    @ObservationIgnored private var suspendedBindings: HotkeyBindings?
    @ObservationIgnored private var effectsReplacementRevision: UInt64
    private var sliderEdits: [WritableKeyPath<EffectSettings, Double>: SliderEdit] = [:]
    private var clickDirectionEdit: Bool?

    private(set) var settings: CursorHaloSettings
    private(set) var isWriteProtected: Bool
    private(set) var recordingAction: HotkeyAction?
    private(set) var registrationErrors: [HotkeyAction: HotkeyError] = [:]
    private var lastAttempt: (action: HotkeyAction, error: HotkeyError)?
    var operationError: String?

    init(store: SettingsStore, hotkeys: HotkeyManager) {
        self.store = store
        self.hotkeys = hotkeys
        let snapshot = store.effectEditingSnapshot
        settings = snapshot.settings
        effectsReplacementRevision = snapshot.replacementRevision
        isWriteProtected = store.isWriteBlockedForFutureVersion
        observation = store.addObserver { [weak self] _ in
            Task { @MainActor in self?.refreshFromStore() }
        }
        refreshFromStore()
    }

    func binding<Value: Equatable>(_ keyPath: WritableKeyPath<CursorHaloSettings, Value>) -> Binding<Value> {
        Binding {
            self.settings[keyPath: keyPath]
        } set: { newValue in
            guard self.store.settings[keyPath: keyPath] != newValue else { return }
            self.perform {
                try self.store.update { $0[keyPath: keyPath] = newValue }
            }
        }
    }

    func sliderBinding(_ keyPath: WritableKeyPath<EffectSettings, Double>) -> Binding<Double> {
        Binding {
            self.sliderEdits[keyPath]?.value ?? self.settings.effects[keyPath: keyPath]
        } set: { newValue in
            guard !self.isWriteProtected else { return }
            let original = self.settings.effects[keyPath: keyPath]
            let edit = newValue == original ? nil : SliderEdit(original: original, value: newValue)
            guard self.sliderEdits[keyPath] != edit else { return }
            self.sliderEdits[keyPath] = edit
        }
    }

    var clickDirectionBinding: Binding<Bool> {
        Binding {
            self.clickDirectionEdit ?? self.settings.effects.clickRipple.reversesDirections
        } set: { newValue in
            guard !self.isWriteProtected else { return }
            let current = self.settings.effects.clickRipple.reversesDirections
            self.clickDirectionEdit = newValue == current ? nil : newValue
        }
    }

    var hasEffectEdits: Bool { !sliderEdits.isEmpty || clickDirectionEdit != nil }

    var previewEffects: EffectSettings {
        var preview = settings.effects
        for (keyPath, edit) in sliderEdits { preview[keyPath: keyPath] = edit.value }
        if let clickDirectionEdit { preview.clickRipple.reversesDirections = clickDirectionEdit }
        return preview.clamped()
    }

    func applyEffectEdits() {
        refreshFromStore()
        guard hasEffectEdits else { return }
        let edits = sliderEdits
        let clickDirection = clickDirectionEdit
        do {
            try store.applyEffectEdits(replacementRevision: effectsReplacementRevision) { effects in
                for (keyPath, edit) in edits where effects[keyPath: keyPath] == edit.original {
                    effects[keyPath: keyPath] = edit.value
                }
                if let clickDirection { effects.clickRipple.reversesDirections = clickDirection }
            }
            discardEffectEdits()
        } catch {
            reportError(error, fallback: "효과 설정을 적용하지 못했습니다. 다시 시도해 주세요.")
        }
        refreshFromStore()
    }

    func discardEffectEdits() {
        if !sliderEdits.isEmpty { sliderEdits.removeAll() }
        if clickDirectionEdit != nil { clickDirectionEdit = nil }
    }

    func applyPreset(_ id: String) {
        perform { try store.applyPreset(id: id) }
    }

    func savePreset(name: String) {
        perform { try store.saveUserPreset(name: name) }
    }

    func renamePreset(_ id: String, name: String) {
        perform { try store.overwritePreset(id: id, name: name) }
    }

    func deletePreset(_ id: String) {
        perform { try store.deleteUserPreset(id: id) }
    }

    func overwritePreset(_ id: String) {
        perform { try store.overwritePresetWithCurrentEffects(id: id) }
    }

    func resetBuiltInPreset(_ id: BuiltInPresetID) {
        perform { try store.resetBuiltInPreset(id) }
    }

    func resetToDefaults() {
        perform { try store.resetToDefaults() }
    }

    func refreshHotkeys() {
        guard recordingAction == nil else { return }
        registrationErrors = hotkeys.apply(bindings: store.settings.hotkeys)
    }

    func beginRecording(_ action: HotkeyAction) {
        guard !isWriteProtected else { return }
        lastAttempt = nil
        if recordingAction == nil {
            // Carbon consumes our registered shortcuts before AppKit can record them.
            suspendedBindings = hotkeys.registeredBindings
            hotkeys.unregisterAll()
        }
        recordingAction = action
    }

    func cancelRecording() {
        guard recordingAction != nil else { return }
        recordingAction = nil
        if let suspendedBindings {
            self.suspendedBindings = nil
            hotkeys.apply(bindings: suspendedBindings)
        }
        refreshHotkeys()
    }

    func record(_ shortcut: HotkeyShortcut) {
        guard let action = recordingAction else { return }
        cancelRecording()

        let previous = hotkeys.registeredShortcut(for: action)
        do {
            // Persisted shortcuts can conflict even when one failed OS registration.
            let saved = store.settings.hotkeys
            if let conflict = HotkeyAction.allCases.first(where: { $0 != action && saved[$0] == shortcut }) {
                throw HotkeyError.duplicateShortcut(action: action, conflictingAction: conflict, shortcut: shortcut)
            }
            try hotkeys.register(shortcut, for: action)
            do {
                try store.update { $0.hotkeys[action] = shortcut }
                refreshFromStore()
                registrationErrors[action] = nil
            } catch {
                hotkeys.unregister(action)
                if let previous { try hotkeys.register(previous, for: action) }
                throw error
            }
        } catch let error as HotkeyError {
            lastAttempt = (action, error)
        } catch {
            reportError(error, fallback: "단축키를 저장하지 못했습니다. 다시 시도해 주세요.")
        }
    }

    func clearShortcut(_ action: HotkeyAction) {
        cancelRecording()
        lastAttempt = nil
        perform { try store.update { $0.hotkeys[action] = nil } }
    }

    func shortcutError(for action: HotkeyAction) -> HotkeyError? {
        if lastAttempt?.action == action { return lastAttempt?.error }
        return registrationErrors[action]
    }

    func perform(
        errorMessage: String = "설정을 저장하지 못했습니다. 다시 시도해 주세요.",
        _ operation: () throws -> Void
    ) {
        do {
            try operation()
        } catch {
            reportError(error, fallback: errorMessage)
        }
        refreshFromStore()
    }

    private func reportError(_ error: any Error, fallback: String) {
        operationError =
            switch error {
            case SettingsStoreError.futureVersionProtected:
                "더 최신 버전에서 저장한 설정은 변경할 수 없습니다. 앱을 업데이트하거나 설정을 재설정해 주세요."
            case SettingsMigrationError.unsupportedFutureVersion:
                "더 최신 버전에서 만든 설정 파일입니다. 앱을 업데이트한 뒤 다시 가져와 주세요."
            case is SettingsMigrationError:
                "설정 파일을 읽을 수 없습니다. Cursor Halo에서 내보낸 JSON 파일을 선택해 주세요."
            case PresetError.presetNotFound:
                "프리셋을 찾을 수 없습니다. 목록에서 다시 선택해 주세요."
            case PresetError.cannotDeleteBuiltInPreset:
                "기본 프리셋은 삭제할 수 없습니다."
            case PresetError.emptyPresetName:
                "프리셋 이름을 입력해 주세요."
            case PresetError.duplicatePresetID:
                "프리셋을 저장하지 못했습니다. 다시 시도해 주세요."
            default:
                fallback
            }
    }

    private func refreshFromStore() {
        let snapshot = store.effectEditingSnapshot
        let updated = snapshot.settings
        if effectsReplacementRevision != snapshot.replacementRevision {
            effectsReplacementRevision = snapshot.replacementRevision
            discardEffectEdits()
        } else if updated.effects != settings.effects, hasEffectEdits {
            let validEdits = sliderEdits.filter { updated.effects[keyPath: $0.key] == $0.value.original }
            if validEdits != sliderEdits { sliderEdits = validEdits }
            if clickDirectionEdit == updated.effects.clickRipple.reversesDirections { clickDirectionEdit = nil }
        }
        let bindingsChanged = updated.hotkeys != settings.hotkeys
        if updated != settings { settings = updated }
        let protected = store.isWriteBlockedForFutureVersion
        if protected != isWriteProtected { isWriteProtected = protected }
        if bindingsChanged {
            lastAttempt = nil
            if recordingAction == nil {
                refreshHotkeys()
            } else {
                cancelRecording()
            }
        }
    }
}
