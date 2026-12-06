import Foundation
import HaloSettings
import Observation
import SwiftUI

@MainActor
@Observable
final class SettingsModel {
    let store: SettingsStore
    private let hotkeys: HotkeyManager
    @ObservationIgnored private var observation: SettingsObservationToken?
    @ObservationIgnored private var suspendedBindings: HotkeyBindings?

    private(set) var settings: CursorHaloSettings
    private(set) var isWriteProtected: Bool
    private(set) var recordingAction: HotkeyAction?
    private(set) var registrationErrors: [HotkeyAction: HotkeyError] = [:]
    private var lastAttempt: (action: HotkeyAction, error: HotkeyError)?
    var operationError: String?

    init(store: SettingsStore, hotkeys: HotkeyManager) {
        self.store = store
        self.hotkeys = hotkeys
        settings = store.settings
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
            operationError = error.localizedDescription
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

    func perform(_ operation: () throws -> Void) {
        do {
            try operation()
        } catch {
            operationError = error.localizedDescription
        }
        refreshFromStore()
    }

    private func refreshFromStore() {
        let updated = store.settings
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
