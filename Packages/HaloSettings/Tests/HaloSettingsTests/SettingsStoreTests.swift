import Foundation
import os
import Testing
@testable import HaloSettings

@Suite("SettingsStore Persistence Tests")
struct SettingsStoreTests {
    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "com.trueshine.cursorhalo.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (defaults, suiteName)
    }

    @Test func clickDirectionPersistsAcrossReloadImportPresetsAndReset() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults)
        try store.update { $0.effects.clickRipple.reversesDirections = true }
        let preset = try store.saveUserPreset(name: "Reverse click directions")
        let exported = try store.exportJSONData()

        let reopened = SettingsStore(userDefaults: defaults)
        #expect(reopened.settings.effects.clickRipple.reversesDirections)
        #expect(reopened.activePreset?.effects.clickRipple.reversesDirections == true)
        try reopened.applyPreset(.recording)
        #expect(!reopened.settings.effects.clickRipple.reversesDirections)
        try reopened.applyPreset(id: preset.id)
        #expect(reopened.settings.effects.clickRipple.reversesDirections)
        try reopened.resetToDefaults()
        #expect(!reopened.settings.effects.clickRipple.reversesDirections)
        try reopened.importJSONData(exported)
        #expect(SettingsStore(userDefaults: defaults).settings.effects.clickRipple.reversesDirections)
    }

    @Test func legacyClickDirectionDefaultsForImportedSettingsAndPresets() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults)
        let legacy = Data("""
            {"schemaVersion":1,"settings":{
                "effects":{"clickRipple":{"maxDiameter":175,"isEnabled":false}},
                "presets":[{"id":"custom","name":"Legacy","effects":{"clickRipple":{"maxDiameter":220}}}]
            }}
            """.utf8)
        try store.update { $0.effects.clickRipple.reversesDirections = true }
        try store.importJSONData(legacy)
        let reopened = SettingsStore(userDefaults: defaults)
        #expect(!reopened.settings.effects.clickRipple.reversesDirections)
        #expect(!reopened.settings.effects.clickRipple.isEnabled)
        #expect(reopened.settings.effects.clickRipple.maxDiameter == 175)
        try reopened.applyPreset(id: "custom")
        #expect(!reopened.settings.effects.clickRipple.reversesDirections)
        #expect(reopened.settings.effects.clickRipple.maxDiameter == 220)
    }

    private final class DefaultsObserver: NSObject {
        let onChange: () -> Void

        init(onChange: @escaping () -> Void) {
            self.onChange = onChange
        }

        override func observeValue(
            forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?,
            context: UnsafeMutableRawPointer?
        ) {
            onChange()
        }
    }

    @Test func savingAnotherKeyFromSynchronousDefaultsObserver() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let outer = SettingsStore(userDefaults: defaults, storageKey: "outer")
        let inner = SettingsStore(userDefaults: defaults, storageKey: "inner")
        let expected = try SettingsMigrator().encode(inner.settings)
        var callbackCount = 0
        let observer = DefaultsObserver {
            callbackCount += 1
            #expect(throws: Never.self) { try inner.save() }
            #expect(defaults.data(forKey: "inner") == expected)
        }
        defaults.addObserver(observer, forKeyPath: "outer", options: [.new], context: nil)
        defer { defaults.removeObserver(observer, forKeyPath: "outer") }

        try outer.save()

        #expect(callbackCount == 1)
        let outerData = try SettingsMigrator().encode(outer.settings)
        #expect(defaults.data(forKey: "outer") == outerData)
    }

    @Test(arguments: [(true, false), (false, false), (false, true)])
    func synchronousDefaultsObserverCanWaitForAnotherStore(sameDomain: Bool, sameKey: Bool) throws {
        let (outerDefaults, outerSuite) = makeIsolatedDefaults()
        let innerSuite = sameDomain ? outerSuite : "\(outerSuite).peer"
        let outerKey = "outer-\(UUID())"
        let innerKey = sameKey ? outerKey : "inner-\(UUID())"
        let innerDefaults = try #require(UserDefaults(suiteName: innerSuite))
        defer {
            outerDefaults.removePersistentDomain(forName: outerSuite)
            if !sameDomain { innerDefaults.removePersistentDomain(forName: innerSuite) }
        }
        let outer = SettingsStore(userDefaults: outerDefaults, storageKey: outerKey)
        let inner = SettingsStore(userDefaults: innerDefaults, storageKey: innerKey)
        let writerQueue = DispatchQueue(label: "HaloSettingsTests.defaultsWriter")
        let writer = DispatchGroup()
        var callbackCount = 0
        let observer = DefaultsObserver {
            callbackCount += 1
            writerQueue.async(group: writer) {
                #expect(throws: Never.self) { try inner.save() }
            }
            #expect(writer.wait(timeout: .now() + .seconds(2)) == .success)
        }
        outerDefaults.addObserver(observer, forKeyPath: outerKey, options: [.new], context: nil)
        defer { outerDefaults.removeObserver(observer, forKeyPath: outerKey) }

        try outer.save()

        // Drain the writer before removing either domain, including when the callback timed out.
        try #require(writer.wait(timeout: .now() + .seconds(2)) == .success)
        #expect(callbackCount == 1)
        let outerData = try SettingsMigrator().encode(outer.settings)
        let innerData = try SettingsMigrator().encode(inner.settings)
        #expect(outerDefaults.data(forKey: outerKey) == outerData)
        #expect(innerDefaults.data(forKey: innerKey) == innerData)
    }

    @Test func concurrentLiveEditsImmediateEditsAndFlushesPreserveLatestSettings() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults)

        DispatchQueue.concurrentPerform(iterations: 3) { operation in
            for value in 401...430 {
                #expect(throws: Never.self) {
                    switch operation {
                    case 0: try store.updateLiveEffects { $0.spotlight.radius = Double(value) }
                    case 1: try store.update { $0.effects.trail.isEnabled = value.isMultiple(of: 2) }
                    default: try store.flushPendingChanges()
                    }
                }
            }
        }

        try store.flushPendingChanges()
        #expect(store.settings.effects.spotlight.radius == 430)
        #expect(store.settings.effects.trail.isEnabled)
        #expect(SettingsStore(userDefaults: defaults).settings == store.settings)
    }

    @Test func presetSelectedDuringAnEffectCommitSupersedesTheDraft() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults)
        let draftRevision = store.effectEditingSnapshot.replacementRevision
        let deliveries = OSAllocatedUnfairLock(initialState: 0)
        let token = store.addObserver { _ in deliveries.withLock { $0 += 1 } }
        defer { token.cancel() }

        // Replace the effects between transformation and the store's compare-and-commit.
        try store.applyEffectEdits(replacementRevision: draftRevision) { effects in
            #expect(throws: Never.self) { try store.applyPreset(.presentation) }
            effects.highlight.diameter = 133
        }

        #expect(store.settings.effects == EffectPreset.presentation.effects)
        #expect(SettingsStore(userDefaults: defaults).settings == store.settings)
        #expect(deliveries.withLock { $0 } == 1)
    }

    @Test("Saves and loads settings across store instances via UserDefaults")
    func saveAndLoadRoundTrip() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let storeA = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        try storeA.update { settings in
            settings.isMasterEnabled = false
            settings.launchAtLogin = true
            settings.effects.highlight.diameter = 110
            settings.effects.highlight.shape = .ring
            settings.effects.spotlight.isEnabled = true
            settings.effects.spotlight.radius = 240
            settings.effects.trail.isEnabled = true
            settings.effects.trail.style = .sparkleParticles
            settings.effects.trail.isRainbow = true
        }

        let storeB = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        #expect(storeB.lastLoadError == nil)
        #expect(storeB.settings == storeA.settings)
        #expect(storeB.settings.effects.highlight.diameter == 110)
        #expect(storeB.settings.effects.spotlight.isEnabled == true)
        #expect(storeB.settings.effects.trail.style == .sparkleParticles)
    }

    @Test func liveEditsNotifyImmediatelyAndFlushLatestValueForQuit() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        let observed = OSAllocatedUnfairLock(initialState: [Double]())
        let token = store.addObserver { settings in
            observed.withLock { $0.append(settings.effects.spotlight.radius) }
        }
        defer { token.cancel() }

        for radius in 401...600 {
            try store.updateLiveEffects { $0.spotlight.radius = Double(radius) }
        }
        #expect(observed.withLock { $0 } == (401...600).map(Double.init))
        #expect(defaults.data(forKey: SettingsStore.defaultStorageKey) == nil)

        try store.flushPendingChanges()
        #expect(SettingsStore(userDefaults: defaults).settings == store.settings)
        #expect(observed.withLock { $0.count } == 200)
    }

    @Test func liveEditsSaveAfterPauseAndPreserveLaterCommittedChanges() async throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults)
        try store.updateLiveEffects { $0.highlight.diameter = 70 }
        try store.updateLiveEffects { $0.highlight.diameter = 90 }

        let clock = ContinuousClock()
        let timeout = clock.now + .seconds(5)
        while defaults.data(forKey: SettingsStore.defaultStorageKey) == nil, clock.now < timeout {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(SettingsStore(userDefaults: defaults).settings.effects.highlight.diameter == 90)

        try store.updateLiveEffects { $0.highlight.diameter = 100 }
        try store.update { $0.isMasterEnabled = false }
        #expect(SettingsStore(userDefaults: defaults).settings == store.settings)

        try store.updateLiveEffects { $0.highlight.diameter = 110 }
        try store.resetToDefaults()
        try await Task.sleep(for: .milliseconds(350))
        try store.flushPendingChanges()
        #expect(SettingsStore(userDefaults: defaults).settings == .default)
    }

    @Test func liveEditsCannotOverwriteFutureVersion() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let data = Data(#"{"schemaVersion":999,"settings":{}}"#.utf8)
        defaults.set(data, forKey: SettingsStore.defaultStorageKey)
        let store = SettingsStore(userDefaults: defaults)

        #expect(throws: SettingsStoreError.futureVersionProtected(found: 999, supported: SettingsSchema.currentVersion)) {
            try store.updateLiveEffects { $0.spotlight.radius = 300 }
        }
        try store.flushPendingChanges()
        #expect(defaults.data(forKey: SettingsStore.defaultStorageKey) == data)
    }

    @Test func reloadPreservesFutureVersionWrittenWhileLiveEditIsPending() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults)
        let future = try saveFutureVersion(in: suite, whileEditing: store)
        let error = SettingsMigrationError.unsupportedFutureVersion(found: 999, supported: SettingsSchema.currentVersion)

        #expect(throws: error) { try store.reload() }
        #expect(store.lastLoadError as? SettingsMigrationError == error)
        #expect(store.isWriteBlockedForFutureVersion)
        let backupKey = try #require(store.lastBackupKey)
        #expect(defaults.data(forKey: backupKey) == future)
        #expect(defaults.data(forKey: SettingsStore.defaultStorageKey) == future)
    }

    @Test func reloadFlushesPendingLiveEditsWithSupportedStorage() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults)
        try store.save()
        try store.updateLiveEffects { $0.spotlight.radius = 550 }

        #expect(try store.reload().effects.spotlight.radius == 550)
        #expect(SettingsStore(userDefaults: defaults).settings == store.settings)
    }

    enum ReloadScenario: CaseIterable {
        case success, futureAlreadyStored, futureDuringMigration, futureAfterEditDuringMigration
    }

    @Test(arguments: ReloadScenario.allCases)
    func reloadPublishesSettingsOnlyOnSuccess(_ scenario: ReloadScenario) throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let newerMigrator = SettingsMigrator(targetVersion: 999)
        let newer = SettingsStore(userDefaults: defaults, migrator: newerMigrator)
        let edit = OSAllocatedUnfairLock<(@Sendable () throws -> Void)?>(initialState: nil)
        let migration = ClosureMigrationStep(fromVersion: 0, toVersion: 1) { data in
            let editSettings = edit.withLock { $0 }
            try editSettings?()
            if scenario == .futureDuringMigration || scenario == .futureAfterEditDuringMigration {
                try newer.save()
            }
            return try LegacyV0ToV1Migration().migrate(data)
        }
        let center = NotificationCenter()
        let store = SettingsStore(userDefaults: defaults, migrator: .init(steps: [migration]), notificationCenter: center)
        try store.update { $0.effects.spotlight.radius = 444 }
        let before = store.settings
        let callbacks = OSAllocatedUnfairLock(initialState: [CursorHaloSettings]())
        let notifications = OSAllocatedUnfairLock(initialState: [CursorHaloSettings?]())
        let observation = store.addObserver { snapshot in
            callbacks.withLock { $0.append(snapshot) }
        }
        let notification = center.addObserver(forName: .cursorHaloSettingsDidChange, object: store, queue: nil) { note in
            let snapshot = note.userInfo?["settings"] as? CursorHaloSettings
            notifications.withLock { $0.append(snapshot) }
        }
        defer {
            observation.cancel()
            center.removeObserver(notification)
        }

        if scenario == .futureAfterEditDuringMigration {
            edit.withLock { action in
                action = { [weak store] in
                    try store?.update { $0.effects.spotlight.radius = 445 }
                }
            }
        }
        let key = SettingsStore.defaultStorageKey
        if scenario == .futureAlreadyStored {
            try newer.save()
        } else {
            defaults.set(Data(#"{"isMasterEnabled":false}"#.utf8), forKey: key)
        }

        if scenario == .success {
            let reloaded = try store.reload()
            #expect(reloaded.effects.spotlight.radius == 160)
            #expect(!reloaded.isMasterEnabled)
            #expect(store.settings == reloaded)
            let persisted = try #require(defaults.data(forKey: key))
            #expect(try SettingsMigrator().detectSchemaVersion(in: persisted) == SettingsSchema.currentVersion)
            #expect(SettingsStore(userDefaults: defaults).settings == reloaded)
            #expect(callbacks.withLock { $0 } == [reloaded])
            #expect(notifications.withLock { $0 } == [reloaded])
            return
        }

        let error = SettingsMigrationError.unsupportedFutureVersion(found: 999, supported: SettingsSchema.currentVersion)
        #expect(throws: error) { try store.reload() }
        var expected = before
        let expectedNotifications: [CursorHaloSettings]
        if scenario == .futureAfterEditDuringMigration {
            expected.effects.spotlight.radius = 445
            expectedNotifications = [expected]
        } else {
            expectedNotifications = []
        }
        #expect(store.settings == expected)
        #expect(callbacks.withLock { $0 } == expectedNotifications)
        #expect(notifications.withLock { $0 } == expectedNotifications.map(Optional.some))
        #expect(store.lastLoadError as? SettingsMigrationError == error)
        #expect(store.isWriteBlockedForFutureVersion)
        let future = try newerMigrator.encode(newer.settings)
        #expect(defaults.data(forKey: key) == future)
        let backupKey = try #require(store.lastBackupKey)
        #expect(defaults.data(forKey: backupKey) == future)
    }

    @Test func quittingWithPendingLiveEditsPreservesFutureVersion() throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults)
        let future = try saveFutureVersion(in: suite, whileEditing: store)

        #expect(throws: SettingsStoreError.futureVersionProtected(found: 999, supported: SettingsSchema.currentVersion)) {
            try store.flushPendingChanges()
        }
        #expect(store.isWriteBlockedForFutureVersion)
        #expect(defaults.data(forKey: SettingsStore.defaultStorageKey) == future)
        let backupKey = try #require(store.lastBackupKey)
        #expect(defaults.data(forKey: backupKey) == future)

        try store.resetToDefaults()
        try store.flushPendingChanges()
        #expect(SettingsStore(userDefaults: defaults).settings == .default)
    }

    @Test func idleSavePreservesFutureVersionWrittenWhileLiveEditIsPending() async throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(userDefaults: defaults)
        let future = try saveFutureVersion(in: suite, whileEditing: store)
        let clock = ContinuousClock()
        let timeout = clock.now + .seconds(5)
        while !store.isWriteBlockedForFutureVersion,
              defaults.data(forKey: SettingsStore.defaultStorageKey) == future,
              clock.now < timeout {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(store.isWriteBlockedForFutureVersion)
        #expect(defaults.data(forKey: SettingsStore.defaultStorageKey) == future)
        let backupKey = try #require(store.lastBackupKey)
        #expect(defaults.data(forKey: backupKey) == future)
        try store.flushPendingChanges()
    }

    private func saveFutureVersion(in suite: String, whileEditing store: SettingsStore) throws -> Data {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let newer = SettingsStore(userDefaults: defaults, migrator: SettingsMigrator(targetVersion: 999))
        try store.updateLiveEffects { $0.spotlight.radius = 550 }
        try newer.save()
        return try #require(defaults.data(forKey: SettingsStore.defaultStorageKey))
    }

    @Test("Notifies closure observers and NotificationCenter without deadlocking on re-entrant reads")
    func notifiesObserversAndCancelsCleanly() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let center = NotificationCenter()
        let store = SettingsStore(userDefaults: defaults, notificationCenter: center)

        let closureHits = OSAllocatedUnfairLock(initialState: [Double]())
        let notificationHits = OSAllocatedUnfairLock(initialState: 0)

        let ncObserver = center.addObserver(
            forName: .cursorHaloSettingsDidChange,
            object: store,
            queue: nil
        ) { _ in
            notificationHits.withLock { $0 += 1 }
        }
        defer { center.removeObserver(ncObserver) }

        let token = store.addObserver { updated in
            // Re-entrant read of store.settings must not deadlock.
            let current = store.settings
            #expect(current == updated)
            closureHits.withLock { $0.append(updated.effects.highlight.diameter) }
        }

        try store.update { $0.effects.highlight.diameter = 72 }
        token.cancel()
        try store.update { $0.effects.highlight.diameter = 96 }

        #expect(closureHits.withLock { $0 } == [72])
        #expect(notificationHits.withLock { $0 } == 2)
    }

    @Test("Falls back to defaults on corrupted UserDefaults data while reload throws")
    func handlesCorruptedStorageSafely() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(Data("{not-valid-json".utf8), forKey: SettingsStore.defaultStorageKey)

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        #expect(store.lastLoadError != nil)
        #expect(store.settings == .default)

        #expect(throws: SettingsMigrationError.invalidJSON) {
            _ = try store.reload()
        }
    }

    @Test("Exports and imports JSON payloads cleanly")
    func exportAndImportJSON() throws {
        let (defaultsA, suiteA) = makeIsolatedDefaults()
        let (defaultsB, suiteB) = makeIsolatedDefaults()
        defer {
            defaultsA.removePersistentDomain(forName: suiteA)
            defaultsB.removePersistentDomain(forName: suiteB)
        }

        let storeA = SettingsStore(userDefaults: defaultsA, notificationCenter: NotificationCenter())
        try storeA.update {
            $0.effects.clickRipple.maxDiameter = 180
            $0.effects.clickRipple.isRainbow = true
        }
        let exported = try storeA.exportJSONData(prettyPrinted: true)

        let storeB = SettingsStore(userDefaults: defaultsB, notificationCenter: NotificationCenter())
        let imported = try storeB.importJSONData(exported)
        #expect(imported == storeA.settings)
        #expect(storeB.settings.effects.clickRipple.maxDiameter == 180)
        #expect(storeB.settings.effects.clickRipple.isRainbow == true)
    }

    @Test("Reset to defaults clears customized values and persists defaults")
    func resetToDefaults() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        try store.update { $0.isMasterEnabled = false }
        try store.resetToDefaults()

        #expect(store.settings == .default)
        let reloaded = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        #expect(reloaded.settings == .default)
    }
}
