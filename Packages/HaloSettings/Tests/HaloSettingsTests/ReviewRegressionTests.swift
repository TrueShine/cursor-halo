import Carbon.HIToolbox
import Foundation
import os
import Testing
@testable import HaloSettings

@MainActor
private final class RegressionMockHotkeyBackend: HotkeyBackend {
    private var nextHandleID: UInt64 = 1
    private var active: [HotkeyRegistrationHandle: (keyCode: UInt32, modifiers: UInt32)] = [:]
    private var blockedCombos: Set<String> = []

    func block(keyCode: UInt32, carbonModifiers: UInt32) {
        blockedCombos.insert("\(keyCode):\(carbonModifiers)")
    }

    func installEventHandler(_ onHotKeyPressed: @escaping @MainActor (UInt32) -> Void) throws {}
    func removeEventHandler() {}

    func register(
        identifier: UInt32,
        keyCode: UInt32,
        carbonModifiers: UInt32
    ) throws -> HotkeyRegistrationHandle {
        let key = "\(keyCode):\(carbonModifiers)"
        if blockedCombos.contains(key) {
            throw HotkeyBackendError.conflict(status: OSStatus(eventHotKeyExistsErr))
        }
        if active.values.contains(where: { $0.keyCode == keyCode && $0.modifiers == carbonModifiers }) {
            throw HotkeyBackendError.conflict(status: OSStatus(eventHotKeyExistsErr))
        }
        let handle = HotkeyRegistrationHandle(rawID: nextHandleID)
        nextHandleID += 1
        active[handle] = (keyCode, carbonModifiers)
        return handle
    }

    func unregister(_ handle: HotkeyRegistrationHandle) {
        active.removeValue(forKey: handle)
    }
}

@Suite("PR #2 Review Bug Reproduction & Regression Tests")
struct ReviewRegressionTests {
    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "com.trueshine.cursorhalo.regression.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (defaults, suiteName)
    }

    // Bug #1 [High]: Future-version payload must be backed up and NOT overwritten by subsequent writes
    @Test("Bug #1: Future schemaVersion payload is backed up, preserved on disk, and blocks writes until explicit reset")
    func bug1FutureVersionNotOverwritten() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let futurePayload = Data(#"{"schemaVersion": 2, "settings": {"isMasterEnabled": true, "customFutureField": "keep-me"}}"#.utf8)
        defaults.set(futurePayload, forKey: SettingsStore.defaultStorageKey)

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        #expect(store.lastLoadError != nil)
        #expect(store.isWriteBlockedForFutureVersion == true)

        // Original payload must be backed up under a backup key.
        let backupKey = try #require(store.lastBackupKey)
        #expect(backupKey.hasPrefix("\(SettingsStore.defaultStorageKey).backup."))
        #expect(defaults.data(forKey: backupKey) == futurePayload)

        // Throwing writes must throw futureVersionProtected and leave UserDefaults untouched.
        #expect(throws: SettingsStoreError.futureVersionProtected(found: 2, supported: 1)) {
            _ = try store.update { $0.isMasterEnabled = false }
        }
        #expect(defaults.data(forKey: SettingsStore.defaultStorageKey) == futurePayload)

        // Non-throwing settings setter must also leave UserDefaults untouched.
        var modified = store.settings
        modified.isMasterEnabled = false
        store.settings = modified
        #expect(defaults.data(forKey: SettingsStore.defaultStorageKey) == futurePayload)

        // Explicit user-confirmed reset lifts protection while keeping backup intact.
        try store.resetToDefaults()
        #expect(store.isWriteBlockedForFutureVersion == false)
        #expect(defaults.data(forKey: backupKey) == futurePayload)
        try store.update { $0.isMasterEnabled = false }
        #expect(store.settings.isMasterEnabled == false)
    }

    @Test("Bug #1b: Corrupted JSON is backed up before any subsequent write overwrites primary key")
    func bug1CorruptedDataBackedUpBeforeWrite() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let corrupted = Data("{corrupted-bytes".utf8)
        defaults.set(corrupted, forKey: SettingsStore.defaultStorageKey)

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        #expect(store.lastLoadError != nil)
        #expect(store.isWriteBlockedForFutureVersion == false)
        let backupKey = try #require(store.lastBackupKey)
        #expect(defaults.data(forKey: backupKey) == corrupted)

        try store.update { $0.effects.highlight.diameter = 123 }
        #expect(defaults.data(forKey: backupKey) == corrupted)
    }

    // Bug #2 [High]: Missing or single invalid field must not wipe entire settings
    @Test("Bug #2: Missing field, invalid HEX, unknown enum, and corrupted preset preserve valid settings")
    func bug2LenientDecodingPreservesOtherFields() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let storeA = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        try storeA.update { $0.effects.highlight.diameter = 177 }
        let userPreset = try storeA.saveUserPreset(name: "보존될 프리셋")

        // Corrupt several individual fields inside v1 JSON:
        // 1) Delete launchAtLogin
        // 2) Set an invalid HEX color on clickRipple.leftClickColor
        // 3) Set an unknown future enum case on trail.style
        // 4) Append a corrupted preset entry alongside the valid user preset
        let rawData = try #require(defaults.data(forKey: SettingsStore.defaultStorageKey))
        var root = try #require(try JSONSerialization.jsonObject(with: rawData) as? [String: Any])
        var settingsObj = try #require(root["settings"] as? [String: Any])
        settingsObj.removeValue(forKey: "launchAtLogin")

        var effects = try #require(settingsObj["effects"] as? [String: Any])
        var ripple = try #require(effects["clickRipple"] as? [String: Any])
        ripple["leftClickColor"] = "NOT_A_HEX"
        effects["clickRipple"] = ripple
        var trail = try #require(effects["trail"] as? [String: Any])
        trail["style"] = "futureNeonStyle"
        effects["trail"] = trail
        settingsObj["effects"] = effects

        var presets = try #require(settingsObj["presets"] as? [Any])
        presets.append(["id": "", "name": 12345]) // malformed preset element
        settingsObj["presets"] = presets

        root["settings"] = settingsObj
        let modifiedData = try JSONSerialization.data(withJSONObject: root)
        defaults.set(modifiedData, forKey: SettingsStore.defaultStorageKey)

        let storeB = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        #expect(storeB.lastLoadError == nil)
        #expect(storeB.settings.effects.highlight.diameter == 177)
        #expect(storeB.settings.launchAtLogin == false)
        #expect(storeB.settings.effects.clickRipple.leftClickColor == .leftClickDefault)
        #expect(storeB.settings.effects.trail.style == .line)
        #expect(storeB.presets.contains(where: { $0.id == userPreset.id && $0.name == "보존될 프리셋" }))
    }

    // Bug #3 [High]: Renaming a preset via overwritePreset(id:name:) must NOT overwrite its effects
    @Test("Bug #3: overwritePreset with name or bundleIDs only preserves existing effects")
    func bug3RenamePresetPreservesEffects() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        try store.update { $0.effects.highlight.diameter = 150 }
        let presetA = try store.saveUserPreset(name: "A")

        // Switch to recording preset (diameter = 56).
        try store.applyPreset(.recording)
        #expect(store.settings.effects.highlight.diameter == 56)

        // Rename preset A without passing effects.
        let renamed = try store.overwritePreset(id: presetA.id, name: "B")
        #expect(renamed.name == "B")
        #expect(renamed.effects.highlight.diameter == 150)

        // Updating associatedBundleIDs without passing effects must also preserve effects.
        let updatedMeta = try store.overwritePreset(id: presetA.id, associatedBundleIDs: ["us.zoom.xos"])
        #expect(updatedMeta.associatedBundleIDs == ["us.zoom.xos"])
        #expect(updatedMeta.effects.highlight.diameter == 150)

        // Explicit overwritePresetWithCurrentEffects intentionally captures current active effects (56).
        let overwritten = try store.overwritePresetWithCurrentEffects(id: presetA.id)
        #expect(overwritten.effects.highlight.diameter == 56)
    }

    // Bug #4 [Medium]: Concurrent updates must leave UserDefaults consistent with in-memory state
    @Test("Bug #4: Concurrent updates keep persisted UserDefaults consistent with in-memory state")
    func bug4ConcurrentUpdatesStayConsistentWithDisk() async {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())

        var mismatches = 0
        for trial in 0..<15 {
            await withTaskGroup(of: Void.self) { group in
                for step in 1...40 {
                    let diameter = Double(20 + ((trial * 40 + step) % 180))
                    group.addTask {
                        _ = try? store.update { $0.effects.highlight.diameter = diameter }
                    }
                }
            }
            let reloaded = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
            if reloaded.settings.effects.highlight.diameter != store.settings.effects.highlight.diameter {
                mismatches += 1
            }
        }
        #expect(mismatches == 0)
    }

    // Bug #5 [Medium]: Reading store properties inside update closure must not deadlock/abort
    @Test("Bug #5: Reading store inside update closure succeeds without re-entrant lock crash")
    func bug5ReentrantReadInsideUpdateClosure() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        try store.applyPreset(.presentation)

        try store.update { settings in
            let active = store.activePreset
            let current = store.settings
            let allPresets = store.presets
            #expect(active?.id == BuiltInPresetID.presentation.rawValue)
            #expect(current.effects.highlight.diameter == 80)
            #expect(allPresets.count == 3)
            settings.effects.highlight.diameter = (active?.effects.highlight.diameter ?? 56) + 10
        }

        #expect(store.settings.effects.highlight.diameter == 90)
    }

    // Bug #6 [Medium]: Shift-only non-function key (e.g. ⇧A) must be rejected
    @Test("Bug #6: Shift-only non-function key shortcut is rejected")
    @MainActor
    func bug6ShiftOnlyLetterRejected() {
        let backend = RegressionMockHotkeyBackend()
        let manager = HotkeyManager(backend: backend)

        let shiftA = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: [.shift])
        #expect(throws: HotkeyError.modifierRequired(action: .toggleMaster, shortcut: shiftA)) {
            try manager.register(shiftA, for: .toggleMaster)
        }
    }

    // Bug #7 [Medium]: apply(bindings:) must restore previous shortcut when replacement conflicts
    @Test("Bug #7: apply(bindings:) preserves previous shortcut when new shortcut conflicts")
    @MainActor
    func bug7ApplyRestoresPreviousShortcutOnConflict() throws {
        let backend = RegressionMockHotkeyBackend()
        let manager = HotkeyManager(backend: backend)

        let original = HotkeyAction.toggleMaster.defaultShortcut
        try manager.register(original, for: .toggleMaster)

        let blocked = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_Z), modifiers: [.control, .option])
        backend.block(keyCode: blocked.keyCode, carbonModifiers: blocked.modifiers.carbonFlags)

        var bindings = HotkeyBindings()
        bindings[.toggleMaster] = blocked
        let errors = manager.apply(bindings: bindings)

        #expect(errors[.toggleMaster] == .systemConflict(
            action: .toggleMaster,
            shortcut: blocked,
            status: OSStatus(eventHotKeyExistsErr)
        ))
        #expect(manager.registeredShortcut(for: .toggleMaster) == original)
    }

    // Low #9: Imported JSON presets are deduplicated and isBuiltIn is recomputed from BuiltInPresetID
    @Test("Low #9: Imported presets deduplicate IDs and enforce canonical isBuiltIn flags")
    func low9ImportedPresetsValidated() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        let craftedJSON = """
        {
          "schemaVersion": 1,
          "settings": {
            "presets": [
              { "id": "builtin.recording", "name": "녹화용", "isBuiltIn": false, "effects": {} },
              { "id": "builtin.recording", "name": "중복 녹화용", "isBuiltIn": false, "effects": {} },
              { "id": "custom.fakeBuiltIn", "name": "위조 기본 프리셋", "isBuiltIn": true, "effects": {} },
              { "id": "custom.fakeBuiltIn", "name": "중복 커스텀", "isBuiltIn": true, "effects": {} }
            ]
          }
        }
        """

        let imported = try store.importJSONData(Data(craftedJSON.utf8))
        let recordingPresets = imported.presets.filter { $0.id == BuiltInPresetID.recording.rawValue }
        #expect(recordingPresets.count == 1)
        #expect(recordingPresets.first?.isBuiltIn == true)

        let customPresets = imported.presets.filter { $0.id == "custom.fakeBuiltIn" }
        #expect(customPresets.count == 1)
        #expect(customPresets.first?.isBuiltIn == false)

        // Built-in remains protected; spoofed custom preset can be deleted.
        #expect(throws: PresetError.cannotDeleteBuiltInPreset(id: BuiltInPresetID.recording.rawValue)) {
            try store.deleteUserPreset(id: BuiltInPresetID.recording.rawValue)
        }
        try store.deleteUserPreset(id: "custom.fakeBuiltIn")
        #expect(store.presets.contains(where: { $0.id == "custom.fakeBuiltIn" }) == false)
    }

    // Low #10: Deep recursive merge in v0->v1 migration preserves nested defaults
    @Test("Low #10: v0->v1 deep merge preserves partial nested objects like highlight.idleFade")
    func low10DeepMergeInV0Migration() throws {
        let v0PartialNested = """
        {
          "effects": {
            "highlight": {
              "idleFade": {
                "isEnabled": true,
                "delaySeconds": 5.0
              }
            }
          }
        }
        """

        let result = try SettingsMigrator().decodeAndMigrate(Data(v0PartialNested.utf8))
        #expect(result.didMigrate == true)
        #expect(result.settings.effects.highlight.idleFade.isEnabled == true)
        #expect(result.settings.effects.highlight.idleFade.delaySeconds == 5.0)
        #expect(result.settings.effects.highlight.idleFade.fadeDurationSeconds == 0.3)
    }

    // Low #11: isActivePresetModified tracks dirty state against activePreset.effects
    @Test("Low #11: isActivePresetModified reflects divergence from the active preset")
    func low11ActivePresetModifiedState() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        #expect(store.isActivePresetModified == false)

        try store.update { $0.effects.highlight.diameter = 100 }
        #expect(store.isActivePresetModified == true)
        #expect(store.settings.isActivePresetModified == true)

        try store.overwritePresetWithCurrentEffects(id: BuiltInPresetID.recording.rawValue)
        #expect(store.isActivePresetModified == false)

        try store.update { $0.effects.highlight.diameter = 120 }
        #expect(store.isActivePresetModified == true)

        try store.applyPreset(.recording)
        #expect(store.isActivePresetModified == false)
    }

    // Follow-up #1: Non-array `presets` fails decoding, sets lastLoadError, and creates a backup
    @Test("Follow-up #1: Non-array presets value records lastLoadError and backs up original data")
    func followUp1NonArrayPresetsCreatesBackupAndSetsLastLoadError() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let badPresetsPayload = Data(
            #"{"schemaVersion": 1, "settings": {"presets": {"broken": true}, "effects": {"highlight": {"diameter": 155}}}}"#.utf8
        )
        defaults.set(badPresetsPayload, forKey: SettingsStore.defaultStorageKey)

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        #expect(store.lastLoadError != nil)
        let backupKey = try #require(store.lastBackupKey)
        #expect(defaults.data(forKey: backupKey) == badPresetsPayload)
        #expect(store.settings == .default)

        // Explicit reload also surfaces the DecodingError rather than silently replacing presets.
        #expect(throws: DecodingError.self) {
            _ = try store.reload()
        }
    }

    // Follow-up #2: Repeated init/reload on identical unparseable/future-version data creates only one backup key
    @Test("Follow-up #2: Identical failed payload reuses a single backup key across launches and reloads")
    func followUp2BackupDeduplicatedForIdenticalPayload() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let futurePayload = Data(#"{"schemaVersion": 9, "settings": {"futureKey": "v9"}}"#.utf8)
        defaults.set(futurePayload, forKey: SettingsStore.defaultStorageKey)

        let prefix = "\(SettingsStore.defaultStorageKey).backup."
        let backupKeys: () -> [String] = {
            defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }.sorted()
        }

        // Launch multiple times and call reload repeatedly against the exact same future-version bytes.
        let store1 = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        let firstKey = try #require(store1.lastBackupKey)
        let store2 = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        let store3 = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        _ = try? store3.reload()
        _ = try? store3.reload()

        #expect(store2.lastBackupKey == firstKey)
        #expect(store3.lastBackupKey == firstKey)
        #expect(backupKeys() == [firstKey])
        #expect(defaults.data(forKey: firstKey) == futurePayload)

        // If a DIFFERENT failed payload appears later, a second backup key is created without clobbering the first.
        let differentPayload = Data(#"{"schemaVersion": 10, "settings": {"futureKey": "v10"}}"#.utf8)
        defaults.set(differentPayload, forKey: SettingsStore.defaultStorageKey)
        let store4 = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        let secondKey = try #require(store4.lastBackupKey)
        #expect(secondKey != firstKey)
        #expect(backupKeys().count == 2)
        #expect(defaults.data(forKey: firstKey) == futurePayload)
        #expect(defaults.data(forKey: secondKey) == differentPayload)
    }
}
