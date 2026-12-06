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
