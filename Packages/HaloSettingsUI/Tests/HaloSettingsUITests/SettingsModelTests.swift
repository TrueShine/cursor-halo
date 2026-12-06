import Carbon.HIToolbox
import Foundation
import HaloSettings
import Observation
import Testing

@testable import HaloSettingsUI

@MainActor
struct SettingsModelTests {
    @Test func sliderBindingPersistsEveryChange() throws {
        let fixture = try Fixture()
        let diameter = fixture.model.binding(\.effects.highlight.diameter)
        for value in [74.0, 83.0, 125.0] {
            diameter.wrappedValue = value
            #expect(fixture.store.settings.effects.highlight.diameter == value)
            #expect(fixture.reopenedStore().settings.effects.highlight.diameter == value)
        }

        diameter.wrappedValue = 800
        #expect(diameter.wrappedValue == HighlightSettings.diameterRange.upperBound)
        #expect(fixture.store.settings.effects.clickRipple == EffectPreset.recording.effects.clickRipple)
        #expect(fixture.model.settings.isActivePresetModified)
    }

    @Test func settingsChangedOutsideWindowRefreshItsBindings() async throws {
        let fixture = try Fixture()
        let (updates, continuation) = AsyncStream<Void>.makeStream()
        withObservationTracking {
            _ = fixture.model.settings
        } onChange: {
            continuation.yield(())
            continuation.finish()
        }

        _ = try await Task.detached {
            try fixture.store.applyPreset(.presentation)
        }.value
        for await _ in updates {
            #expect(fixture.model.settings.activePresetID == BuiltInPresetID.presentation.rawValue)
            #expect(fixture.model.binding(\.effects.spotlight.radius).wrappedValue == 200)
        }
    }

    @Test func hexDraftLeavesInvalidInputVisibleAndKeepsTheSavedColor() throws {
        let fixture = try Fixture()
        let color = fixture.model.binding(\.effects.highlight.color)
        var draft = HexColorDraft(color: color.wrappedValue)

        let initialColor = color.wrappedValue
        if let parsed = draft.edit("#zz1234") { color.wrappedValue = parsed }
        #expect(draft.isInvalid)
        #expect(draft.text == "#zz1234")
        #expect(fixture.store.settings.effects.highlight.color == initialColor)
        draft.finishEditing()
        #expect(draft.text == "#zz1234")

        let parsed = draft.edit("#0a84ff80")
        let valid = try #require(parsed)
        color.wrappedValue = valid
        draft.synchronize(with: color.wrappedValue)
        #expect(!draft.isInvalid)
        #expect(draft.text == "#0a84ff80")
        #expect(fixture.reopenedStore().settings.effects.highlight.color.hexString == "#0A84FF80")
        draft.finishEditing()
        #expect(draft.text == "#0A84FF80")
    }

    @Test func pickerAndExternalColorsReplaceStaleHexText() throws {
        let fixture = try Fixture()
        let color = fixture.model.binding(\.effects.highlight.color)
        var draft = HexColorDraft(color: color.wrappedValue)
        _ = draft.edit("#invalid")

        let picked = try HexColor(hex: "#1a2b3c80")
        color.wrappedValue = try HexColor(nsColor: picked.nsColor)
        draft.replace(with: color.wrappedValue)
        #expect(!draft.isInvalid)
        #expect(draft.text == "#1A2B3C80")
        #expect(fixture.store.settings.effects.highlight.color == picked)

        fixture.model.applyPreset(BuiltInPresetID.presentation.rawValue)
        draft.synchronize(with: color.wrappedValue)
        #expect(draft.text == EffectPreset.presentation.effects.highlight.color.hexString)
    }

    @Test func presetLifecyclePreservesSavedEffectsOnRenameAndTracksEdits() throws {
        let fixture = try Fixture()
        let model = fixture.model
        for preset in BuiltInPresetID.allCases {
            model.applyPreset(preset.rawValue)
            #expect(model.settings.activePresetID == preset.rawValue)
            #expect(model.settings.effects == preset.defaultPreset.effects)
            #expect(!model.settings.isActivePresetModified)
        }

        let size = model.binding(\.effects.highlight.diameter)
        size.wrappedValue = 112
        model.savePreset(name: "  라이브 데모  ")
        let preset = try #require(model.settings.activePreset)
        #expect(!preset.isBuiltIn)
        #expect(preset.name == "라이브 데모")
        #expect(!model.settings.isActivePresetModified)

        size.wrappedValue = 140
        model.renamePreset(preset.id, name: "발표 리허설")
        #expect(model.settings.activePreset?.name == "발표 리허설")
        #expect(model.settings.activePreset?.effects.highlight.diameter == 112)
        #expect(model.settings.isActivePresetModified)
        model.overwritePreset(preset.id)
        #expect(model.settings.activePreset?.effects.highlight.diameter == 140)
        #expect(!model.settings.isActivePresetModified)

        model.deletePreset(preset.id)
        #expect(!model.settings.presets.contains { $0.id == preset.id })
        #expect(model.settings.activePreset == nil)
        #expect(fixture.reopenedStore().presets.count == BuiltInPresetID.allCases.count)
    }

    @Test func failedPresetOperationsAreReported() throws {
        let fixture = try Fixture()
        let initial = fixture.model.settings
        fixture.model.savePreset(name: "  ")
        #expect(fixture.model.operationError != nil)
        #expect(fixture.model.settings == initial)
        fixture.model.operationError = nil

        fixture.model.deletePreset(BuiltInPresetID.recording.rawValue)
        #expect(fixture.model.operationError != nil)
        #expect(fixture.store.settings == initial)
    }

    @Test func shortcutRecordingRejectsShiftLettersAndConflicts() throws {
        let fixture = try Fixture()
        let model = fixture.model
        let action = HotkeyAction.toggleMaster
        model.refreshHotkeys()
        model.beginRecording(action)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == nil)

        let shiftOnly = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_J), modifiers: [.shift])
        model.record(shiftOnly)
        #expect(model.shortcutError(for: action) == .modifierRequired(action: action, shortcut: shiftOnly))
        #expect(fixture.hotkeys.registeredShortcut(for: action) == action.defaultShortcut)

        let conflictingAction = HotkeyAction.toggleHighlight
        model.beginRecording(action)
        model.record(conflictingAction.defaultShortcut)
        #expect(
            model.shortcutError(for: action)
                == .duplicateShortcut(
                    action: action, conflictingAction: conflictingAction, shortcut: conflictingAction.defaultShortcut
                ))

        let blocked = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_J), modifiers: [.control, .option])
        fixture.backend.blocked = blocked
        model.beginRecording(action)
        model.record(blocked)
        #expect(
            model.shortcutError(for: action)
                == .systemConflict(
                    action: action, shortcut: blocked, status: OSStatus(eventHotKeyExistsErr)
                ))
        #expect(fixture.store.settings.hotkeys[action] == action.defaultShortcut)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == action.defaultShortcut)
    }

    @Test func shortcutCanBeCancelledRecordedAndCleared() throws {
        let fixture = try Fixture()
        let model = fixture.model
        let action = HotkeyAction.toggleMaster
        model.refreshHotkeys()
        model.beginRecording(action)
        model.cancelRecording()
        #expect(model.recordingAction == nil)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == action.defaultShortcut)

        let shortcut = HotkeyShortcut(keyCode: UInt32(kVK_F8), modifiers: [])
        model.beginRecording(action)
        model.record(shortcut)
        #expect(fixture.reopenedStore().settings.hotkeys[action] == shortcut)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == shortcut)

        model.clearShortcut(action)
        #expect(fixture.reopenedStore().settings.hotkeys[action] == nil)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == nil)
    }

    @Test func cancellingRecordingRestoresWorkingFallbackShortcut() throws {
        let fixture = try Fixture()
        let action = HotkeyAction.toggleMaster
        let blocked = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_J), modifiers: [.control, .option])
        fixture.model.refreshHotkeys()
        fixture.backend.blocked = blocked
        try fixture.store.update { $0.hotkeys[action] = blocked }
        fixture.model.refreshHotkeys()
        #expect(fixture.hotkeys.registeredShortcut(for: action) == action.defaultShortcut)

        fixture.model.beginRecording(action)
        fixture.model.beginRecording(.toggleHighlight)
        fixture.model.cancelRecording()

        #expect(fixture.store.settings.hotkeys[action] == blocked)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == action.defaultShortcut)
        #expect(
            fixture.model.shortcutError(for: action)
                == .systemConflict(
                    action: action, shortcut: blocked, status: OSStatus(eventHotKeyExistsErr)
                ))
    }
}

@MainActor
private final class Fixture {
    private let suite = "HaloSettingsUITests.\(UUID())"
    private let defaults: UserDefaults
    let store: SettingsStore
    let backend: TestHotkeyBackend
    let hotkeys: HotkeyManager
    let model: SettingsModel

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
        store = SettingsStore(userDefaults: defaults)
        backend = TestHotkeyBackend()
        hotkeys = HotkeyManager(backend: backend)
        model = SettingsModel(store: store, hotkeys: hotkeys)
    }

    func reopenedStore() -> SettingsStore {
        SettingsStore(userDefaults: defaults)
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }
}

@MainActor
private final class TestHotkeyBackend: HotkeyBackend {
    var blocked: HotkeyShortcut?
    private var nextID: UInt64 = 0

    func installEventHandler(_ onHotKeyPressed: @escaping @MainActor (UInt32) -> Void) throws {}
    func removeEventHandler() {}
    func unregister(_ handle: HotkeyRegistrationHandle) {}

    func register(identifier: UInt32, keyCode: UInt32, carbonModifiers: UInt32) throws -> HotkeyRegistrationHandle {
        if blocked == HotkeyShortcut(keyCode: keyCode, modifiers: .init(carbonFlags: carbonModifiers)) {
            throw HotkeyBackendError.conflict(status: OSStatus(eventHotKeyExistsErr))
        }
        nextID += 1
        return HotkeyRegistrationHandle(rawID: nextID)
    }
}
