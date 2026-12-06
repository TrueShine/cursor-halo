import Foundation
import Testing
@testable import HaloSettings

@Suite("Settings Version Migration Tests")
struct SettingsMigrationTests {
    @Test("Migrates legacy unversioned v0 JSON to v1 preserving custom fields and filling missing defaults")
    func migratesLegacyV0ToV1() throws {
        let legacyV0JSON = """
        {
          "isMasterEnabled": false,
          "effects": {
            "highlight": {
              "diameter": 99,
              "color": "#00ff88"
            },
            "spotlight": {
              "isEnabled": true,
              "radius": 250
            }
          }
        }
        """

        let migrator = SettingsMigrator()
        let result = try migrator.decodeAndMigrate(Data(legacyV0JSON.utf8))

        #expect(result.originalVersion == 0)
        #expect(result.migratedVersion == 1)
        #expect(result.didMigrate == true)

        #expect(result.settings.isMasterEnabled == false)
        #expect(result.settings.effects.highlight.diameter == 99)
        #expect(result.settings.effects.highlight.color.hexString == "#00FF88")
        // Unspecified fields in legacy v0 inherit v1 defaults.
        #expect(result.settings.effects.highlight.opacity == 0.35)
        #expect(result.settings.effects.spotlight.isEnabled == true)
        #expect(result.settings.effects.spotlight.radius == 250)
        #expect(result.settings.presets.count == 3)
        #expect(result.settings.hotkeys == .default)
    }

    @Test("SettingsStore auto-migrates legacy v0 payload on init and upgrades persisted schemaVersion")
    func storeAutoMigratesAndPersistsUpgradedVersion() throws {
        let suiteName = "com.trueshine.cursorhalo.migration.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let legacyV0JSON = """
        {
          "launchAtLogin": true,
          "effects": {
            "trail": {
              "isEnabled": true,
              "style": "sparkleParticles"
            }
          }
        }
        """
        defaults.set(Data(legacyV0JSON.utf8), forKey: SettingsStore.defaultStorageKey)

        let store = SettingsStore(userDefaults: defaults, notificationCenter: NotificationCenter())
        #expect(store.lastLoadError == nil)
        #expect(store.settings.launchAtLogin == true)
        #expect(store.settings.effects.trail.isEnabled == true)
        #expect(store.settings.effects.trail.style == .sparkleParticles)

        // Verify stored bytes were rewritten with schemaVersion == 1.
        let upgradedData = try #require(defaults.data(forKey: SettingsStore.defaultStorageKey))
        let rawJSON = try #require(try JSONSerialization.jsonObject(with: upgradedData) as? [String: Any])
        #expect(rawJSON["schemaVersion"] as? Int == SettingsSchema.currentVersion)
    }

    @Test("Supports chaining custom multi-step migrations (v0 -> v1 -> v2 -> v3)")
    func chainsCustomMultiStepMigrations() throws {
        let v1ToV2 = ClosureMigrationStep(fromVersion: 1, toVersion: 2) { data in
            var root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            var settings = root["settings"] as! [String: Any]
            var effects = settings["effects"] as! [String: Any]
            var highlight = effects["highlight"] as! [String: Any]
            // Simulate a v2 migration doubling highlight diameter.
            let oldDiameter = (highlight["diameter"] as? Double) ?? 56.0
            highlight["diameter"] = oldDiameter * 2.0
            effects["highlight"] = highlight
            settings["effects"] = effects
            root["settings"] = settings
            root["schemaVersion"] = 2
            return try JSONSerialization.data(withJSONObject: root)
        }

        let v2ToV3 = ClosureMigrationStep(fromVersion: 2, toVersion: 3) { data in
            var root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            var settings = root["settings"] as! [String: Any]
            settings["launchAtLogin"] = true
            root["settings"] = settings
            root["schemaVersion"] = 3
            return try JSONSerialization.data(withJSONObject: root)
        }

        let migrator = SettingsMigrator(
            targetVersion: 3,
            steps: SettingsMigrator.defaultSteps + [v1ToV2, v2ToV3]
        )

        let legacyV0 = Data(#"{"effects":{"highlight":{"diameter":60}}}"#.utf8)
        let result = try migrator.decodeAndMigrate(legacyV0)

        #expect(result.originalVersion == 0)
        #expect(result.migratedVersion == 3)
        #expect(result.didMigrate == true)
        #expect(result.settings.effects.highlight.diameter == 120.0)
        #expect(result.settings.launchAtLogin == true)
    }

    @Test("Rejects future schema versions, missing steps, non-advancing steps, and invalid JSON")
    func errorCases() {
        let migrator = SettingsMigrator(targetVersion: 1)

        let futureJSON = Data(#"{"schemaVersion": 99, "settings": {}}"#.utf8)
        #expect(throws: SettingsMigrationError.unsupportedFutureVersion(found: 99, supported: 1)) {
            _ = try migrator.decodeAndMigrate(futureJSON)
        }

        let boolVersionJSON = Data(#"{"schemaVersion": true, "settings": {}}"#.utf8)
        #expect(throws: SettingsMigrationError.invalidJSON) {
            _ = try migrator.decodeAndMigrate(boolVersionJSON)
        }

        let floatVersionJSON = Data(#"{"schemaVersion": 1.5, "settings": {}}"#.utf8)
        #expect(throws: SettingsMigrationError.invalidJSON) {
            _ = try migrator.decodeAndMigrate(floatVersionJSON)
        }

        let negativeVersionJSON = Data(#"{"schemaVersion": -1, "settings": {}}"#.utf8)
        #expect(throws: SettingsMigrationError.invalidJSON) {
            _ = try migrator.decodeAndMigrate(negativeVersionJSON)
        }

        let arrayJSON = Data("[1, 2, 3]".utf8)
        #expect(throws: SettingsMigrationError.invalidJSON) {
            _ = try migrator.decodeAndMigrate(arrayJSON)
        }

        let gapMigrator = SettingsMigrator(targetVersion: 2, steps: SettingsMigrator.defaultSteps)
        let v1JSON = Data(#"{"schemaVersion": 1, "settings": {}}"#.utf8)
        #expect(throws: SettingsMigrationError.missingMigrationStep(from: 1, target: 2)) {
            _ = try gapMigrator.decodeAndMigrate(v1JSON)
        }

        let badStep = ClosureMigrationStep(fromVersion: 1, toVersion: 1) { $0 }
        let loopMigrator = SettingsMigrator(targetVersion: 2, steps: [badStep])
        #expect(throws: SettingsMigrationError.nonAdvancingMigrationStep(from: 1, to: 1)) {
            _ = try loopMigrator.decodeAndMigrate(v1JSON)
        }
    }
}
