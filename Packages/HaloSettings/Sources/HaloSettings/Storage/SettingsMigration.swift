import Foundation

/// Schema versioning constants for persisted `CursorHaloSettings`.
public enum SettingsSchema {
    /// Current persisted JSON schema version.
    public static let currentVersion: Int = 1
}

/// Versioned envelope written to `UserDefaults` and JSON export files.
public struct VersionedSettingsEnvelope: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let settings: CursorHaloSettings

    public init(schemaVersion: Int = SettingsSchema.currentVersion, settings: CursorHaloSettings) {
        self.schemaVersion = schemaVersion
        self.settings = settings
    }
}

/// Errors thrown while decoding or migrating persisted settings payloads.
public enum SettingsMigrationError: Error, Equatable, Sendable, LocalizedError {
    case invalidJSON
    case unsupportedFutureVersion(found: Int, supported: Int)
    case missingMigrationStep(from: Int, target: Int)
    case nonAdvancingMigrationStep(from: Int, to: Int)
    case migrationFailed(from: Int, to: Int, reason: String)

    public var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "Persisted settings payload is not a valid JSON object."
        case .unsupportedFutureVersion(let found, let supported):
            return "Settings schema version \(found) is newer than supported version \(supported)."
        case .missingMigrationStep(let from, let target):
            return "No migration step found from schema version \(from) toward \(target)."
        case .nonAdvancingMigrationStep(let from, let to):
            return "Migration step from version \(from) to \(to) does not advance the schema version."
        case .migrationFailed(let from, let to, let reason):
            return "Migration from version \(from) to \(to) failed: \(reason)"
        }
    }
}

/// Result of decoding and migrating persisted settings data.
public struct SettingsMigrationResult: Equatable, Sendable {
    public let settings: CursorHaloSettings
    public let originalVersion: Int
    public let migratedVersion: Int

    public var didMigrate: Bool {
        originalVersion != migratedVersion
    }

    public init(settings: CursorHaloSettings, originalVersion: Int, migratedVersion: Int) {
        self.settings = settings
        self.originalVersion = originalVersion
        self.migratedVersion = migratedVersion
    }
}

/// A single version-to-version JSON payload migration step.
public protocol SettingsMigrationStep: Sendable {
    var fromVersion: Int { get }
    var toVersion: Int { get }
    func migrate(_ data: Data) throws -> Data
}

/// Convenience closure-backed migration step for registering custom upgrades.
public struct ClosureMigrationStep: SettingsMigrationStep {
    public let fromVersion: Int
    public let toVersion: Int
    private let handler: @Sendable (Data) throws -> Data

    public init(
        fromVersion: Int,
        toVersion: Int,
        migrate: @escaping @Sendable (Data) throws -> Data
    ) {
        self.fromVersion = fromVersion
        self.toVersion = toVersion
        self.handler = migrate
    }

    public func migrate(_ data: Data) throws -> Data {
        try handler(data)
    }
}

/// Migrates unversioned legacy v0 settings JSON into the v1 `VersionedSettingsEnvelope` format.
public struct LegacyV0ToV1Migration: SettingsMigrationStep {
    public let fromVersion: Int = 0
    public let toVersion: Int = 1

    public init() {}

    public func migrate(_ data: Data) throws -> Data {
        guard let rawObject = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SettingsMigrationError.invalidJSON
        }

        // Start from encoded v1 default settings so missing legacy keys receive valid defaults.
        let defaultData = try JSONEncoder().encode(CursorHaloSettings.default)
        guard let defaultObject = try JSONSerialization.jsonObject(with: defaultData) as? [String: Any] else {
            throw SettingsMigrationError.migrationFailed(from: 0, to: 1, reason: "Unable to serialize default settings.")
        }

        var overlay = rawObject
        overlay.removeValue(forKey: "schemaVersion")
        let mergedSettings = Self.deepMerge(base: defaultObject, overlay: overlay)

        let envelope: [String: Any] = [
            "schemaVersion": 1,
            "settings": mergedSettings
        ]
        return try JSONSerialization.data(withJSONObject: envelope, options: [])
    }

    private static func deepMerge(base: [String: Any], overlay: [String: Any]) -> [String: Any] {
        var merged = base
        for (key, value) in overlay {
            if let overlayDict = value as? [String: Any],
               let baseDict = merged[key] as? [String: Any] {
                merged[key] = deepMerge(base: baseDict, overlay: overlayDict)
            } else {
                merged[key] = value
            }
        }
        return merged
    }
}

/// Handles schema version inspection, multi-step migration, encoding, and decoding of settings payloads.
public struct SettingsMigrator: Sendable {
    public let targetVersion: Int
    public let steps: [any SettingsMigrationStep]

    public static var defaultSteps: [any SettingsMigrationStep] {
        [LegacyV0ToV1Migration()]
    }

    public init(
        targetVersion: Int = SettingsSchema.currentVersion,
        steps: [any SettingsMigrationStep] = Self.defaultSteps
    ) {
        self.targetVersion = targetVersion
        self.steps = steps
    }

    /// Encodes settings inside a versioned envelope at `targetVersion`.
    public func encode(_ settings: CursorHaloSettings, prettyPrinted: Bool = false) throws -> Data {
        try encode(settings, prettyPrinted: prettyPrinted, forExport: false)
    }

    func encodeForExport(_ settings: CursorHaloSettings, prettyPrinted: Bool) throws -> Data {
        try encode(settings, prettyPrinted: prettyPrinted, forExport: true)
    }

    private func encode(_ settings: CursorHaloSettings, prettyPrinted: Bool, forExport: Bool) throws -> Data {
        let encoder = JSONEncoder()
        if forExport { encoder.userInfo[CursorHaloSettings.omitLegacyLoginPreference] = true }
        var formatting: JSONEncoder.OutputFormatting = [.sortedKeys]
        if prettyPrinted {
            formatting.insert(.prettyPrinted)
        }
        encoder.outputFormatting = formatting
        let envelope = VersionedSettingsEnvelope(
            schemaVersion: targetVersion,
            settings: settings.clamped()
        )
        return try encoder.encode(envelope)
    }

    /// Inspects the schema version of `data`, runs any needed migration steps up to `targetVersion`,
    /// and decodes the resulting `CursorHaloSettings`.
    public func decodeAndMigrate(_ data: Data) throws -> SettingsMigrationResult {
        let originalVersion = try detectSchemaVersion(in: data)

        if originalVersion > targetVersion {
            throw SettingsMigrationError.unsupportedFutureVersion(
                found: originalVersion,
                supported: targetVersion
            )
        }

        var workingData = data
        var currentVersion = originalVersion

        while currentVersion < targetVersion {
            guard let step = steps.first(where: { $0.fromVersion == currentVersion }) else {
                throw SettingsMigrationError.missingMigrationStep(
                    from: currentVersion,
                    target: targetVersion
                )
            }
            guard step.toVersion > currentVersion && step.toVersion <= targetVersion else {
                throw SettingsMigrationError.nonAdvancingMigrationStep(
                    from: step.fromVersion,
                    to: step.toVersion
                )
            }

            do {
                workingData = try step.migrate(workingData)
            } catch let error as SettingsMigrationError {
                throw error
            } catch {
                throw SettingsMigrationError.migrationFailed(
                    from: step.fromVersion,
                    to: step.toVersion,
                    reason: error.localizedDescription
                )
            }

            currentVersion = step.toVersion
        }

        let envelope = try JSONDecoder().decode(VersionedSettingsEnvelope.self, from: workingData)
        return SettingsMigrationResult(
            settings: envelope.settings.clamped(),
            originalVersion: originalVersion,
            migratedVersion: currentVersion
        )
    }

    func detectSchemaVersion(in data: Data) throws -> Int {
        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw SettingsMigrationError.invalidJSON
        }

        guard let dictionary = parsed as? [String: Any] else {
            throw SettingsMigrationError.invalidJSON
        }

        guard let versionValue = dictionary["schemaVersion"] else {
            return 0
        }

        // JSONSerialization returns NSNumber for both numbers and booleans; distinguish CFBoolean explicitly.
        guard let number = versionValue as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else {
            throw SettingsMigrationError.invalidJSON
        }

        let intValue = number.intValue
        guard Double(intValue) == number.doubleValue, intValue >= 0 else {
            throw SettingsMigrationError.invalidJSON
        }
        return intValue
    }
}
