import Foundation
import os

public extension Notification.Name {
    /// Posted whenever `SettingsStore` updates its persisted `CursorHaloSettings`.
    static let cursorHaloSettingsDidChange = Notification.Name("com.trueshine.cursorhalo.settingsDidChange")
}

/// Token representing an active settings observer registered with `SettingsStore`.
///
/// Releasing the token automatically cancels the observation.
public final class SettingsObservationToken: @unchecked Sendable {
    private let cancelAction: OSAllocatedUnfairLock<(@Sendable () -> Void)?>

    init(cancel: @escaping @Sendable () -> Void) {
        self.cancelAction = OSAllocatedUnfairLock(initialState: cancel)
    }

    public func cancel() {
        let action = cancelAction.withLock { state -> (@Sendable () -> Void)? in
            let current = state
            state = nil
            return current
        }
        action?()
    }

    deinit {
        cancel()
    }
}

/// Persists, loads, migrates, and manages `CursorHaloSettings` and presets in `UserDefaults`.
public final class SettingsStore: @unchecked Sendable {
    public static let defaultStorageKey = "com.trueshine.cursorhalo.settings"

    private struct State {
        var settings: CursorHaloSettings
        var lastLoadError: Error?
        var observers: [UUID: @Sendable (CursorHaloSettings) -> Void] = [:]
    }

    private let userDefaults: UserDefaults
    private let storageKey: String
    private let migrator: SettingsMigrator
    private let notificationCenter: NotificationCenter
    private let state: OSAllocatedUnfairLock<State>

    /// Creates a `SettingsStore` backed by `userDefaults`.
    ///
    /// Existing stored data is decoded and migrated automatically. If stored data is corrupted or
    /// incompatible, `settings` falls back to `CursorHaloSettings.default` and `lastLoadError`
    /// records the failure instead of crashing.
    public init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = SettingsStore.defaultStorageKey,
        migrator: SettingsMigrator = SettingsMigrator(),
        notificationCenter: NotificationCenter = .default
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.migrator = migrator
        self.notificationCenter = notificationCenter

        var initialSettings = CursorHaloSettings.default
        var loadError: Error?
        var shouldPersistMigrated = false

        if let storedData = userDefaults.data(forKey: storageKey) {
            do {
                let result = try migrator.decodeAndMigrate(storedData)
                initialSettings = Self.ensuringBuiltInPresets(in: result.settings)
                shouldPersistMigrated = result.didMigrate
            } catch {
                loadError = error
                initialSettings = .default
            }
        }

        self.state = OSAllocatedUnfairLock(
            initialState: State(settings: initialSettings, lastLoadError: loadError)
        )

        if shouldPersistMigrated {
            try? persist(initialSettings)
        }
    }

    /// The current settings snapshot. Setting this property clamps, persists, and notifies observers.
    public var settings: CursorHaloSettings {
        get {
            state.withLock { $0.settings }
        }
        set {
            let normalized = Self.ensuringBuiltInPresets(in: newValue.clamped())
            let observers = state.withLock { current -> [@Sendable (CursorHaloSettings) -> Void] in
                current.settings = normalized
                return Array(current.observers.values)
            }
            try? persist(normalized)
            notify(normalized, observers: observers)
        }
    }

    /// Non-nil if the most recent automatic load on initialization encountered a decoding or migration error.
    public var lastLoadError: Error? {
        state.withLock { $0.lastLoadError }
    }

    /// Atomically mutates settings, persists the updated snapshot, and notifies observers.
    @discardableResult
    public func update(_ transform: (inout CursorHaloSettings) -> Void) throws -> CursorHaloSettings {
        let (updated, observers) = state.withLockUnchecked { current -> (CursorHaloSettings, [@Sendable (CursorHaloSettings) -> Void]) in
            var copy = current.settings
            transform(&copy)
            let normalized = Self.ensuringBuiltInPresets(in: copy.clamped())
            current.settings = normalized
            return (normalized, Array(current.observers.values))
        }
        try persist(updated)
        notify(updated, observers: observers)
        return updated
    }

    /// Saves the current in-memory settings to `UserDefaults`.
    public func save() throws {
        let snapshot = state.withLock { $0.settings }
        try persist(snapshot)
    }

    /// Reloads and migrates settings from `UserDefaults`, throwing on decoding or migration failure.
    @discardableResult
    public func reload() throws -> CursorHaloSettings {
        guard let storedData = userDefaults.data(forKey: storageKey) else {
            let defaults = CursorHaloSettings.default
            let observers = state.withLock { current -> [@Sendable (CursorHaloSettings) -> Void] in
                current.settings = defaults
                current.lastLoadError = nil
                return Array(current.observers.values)
            }
            notify(defaults, observers: observers)
            return defaults
        }

        let result = try migrator.decodeAndMigrate(storedData)
        let normalized = Self.ensuringBuiltInPresets(in: result.settings)
        if result.didMigrate {
            try persist(normalized)
        }
        let observers = state.withLock { current -> [@Sendable (CursorHaloSettings) -> Void] in
            current.settings = normalized
            current.lastLoadError = nil
            return Array(current.observers.values)
        }
        notify(normalized, observers: observers)
        return normalized
    }

    /// Resets all settings and presets back to factory defaults and persists them.
    public func resetToDefaults() throws {
        let defaults = CursorHaloSettings.default
        let observers = state.withLock { current -> [@Sendable (CursorHaloSettings) -> Void] in
            current.settings = defaults
            current.lastLoadError = nil
            return Array(current.observers.values)
        }
        try persist(defaults)
        notify(defaults, observers: observers)
    }

    /// Registers a closure invoked whenever settings change.
    public func addObserver(
        _ handler: @escaping @Sendable (CursorHaloSettings) -> Void
    ) -> SettingsObservationToken {
        let id = UUID()
        state.withLock { current in
            current.observers[id] = handler
        }
        return SettingsObservationToken { [weak self] in
            self?.state.withLock { current in
                _ = current.observers.removeValue(forKey: id)
            }
        }
    }

    // MARK: - Preset Management

    /// All available presets (built-in + user-defined).
    public var presets: [EffectPreset] {
        state.withLock { $0.settings.presets }
    }

    /// The currently active preset, if `settings.activePresetID` matches an existing preset.
    public var activePreset: EffectPreset? {
        state.withLock { current in
            guard let id = current.settings.activePresetID else { return nil }
            return current.settings.presets.first(where: { $0.id == id })
        }
    }

    /// Saves a new user preset (capturing current `settings.effects` when `effects` is `nil`).
    @discardableResult
    public func saveUserPreset(
        name: String,
        effects: EffectSettings? = nil,
        associatedBundleIDs: [String] = [],
        id: String = UUID().uuidString,
        activate: Bool = true
    ) throws -> EffectPreset {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw PresetError.emptyPresetName
        }

        let (createdPreset, updated, observers) = try state.withLock { current -> (EffectPreset, CursorHaloSettings, [@Sendable (CursorHaloSettings) -> Void]) in
            if current.settings.presets.contains(where: { $0.id == id }) {
                throw PresetError.duplicatePresetID(id: id)
            }
            let capturedEffects = (effects ?? current.settings.effects).clamped()
            let preset = EffectPreset(
                id: id,
                name: trimmedName,
                isBuiltIn: false,
                effects: capturedEffects,
                associatedBundleIDs: associatedBundleIDs
            )
            current.settings.presets.append(preset)
            if activate {
                current.settings.effects = capturedEffects
                current.settings.activePresetID = preset.id
            }
            return (preset, current.settings, Array(current.observers.values))
        }

        try persist(updated)
        notify(updated, observers: observers)
        return createdPreset
    }

    /// Overwrites an existing preset's effects, name, and/or associated bundle IDs.
    ///
    /// Built-in presets may be customized/overwritten and restored later via `resetBuiltInPreset(id:)`.
    @discardableResult
    public func overwritePreset(
        id: String,
        name: String? = nil,
        effects: EffectSettings? = nil,
        associatedBundleIDs: [String]? = nil
    ) throws -> EffectPreset {
        if let name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                throw PresetError.emptyPresetName
            }
        }

        let (modifiedPreset, updated, observers) = try state.withLock { current -> (EffectPreset, CursorHaloSettings, [@Sendable (CursorHaloSettings) -> Void]) in
            guard let index = current.settings.presets.firstIndex(where: { $0.id == id }) else {
                throw PresetError.presetNotFound(id: id)
            }
            var target = current.settings.presets[index]
            if let name {
                target.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            target.effects = (effects ?? current.settings.effects).clamped()
            if let associatedBundleIDs {
                target.associatedBundleIDs = associatedBundleIDs
            }
            current.settings.presets[index] = target
            if current.settings.activePresetID == id {
                current.settings.effects = target.effects
            }
            return (target, current.settings, Array(current.observers.values))
        }

        try persist(updated)
        notify(updated, observers: observers)
        return modifiedPreset
    }

    /// Applies the preset with the given identifier to `settings.effects` and sets `activePresetID`.
    @discardableResult
    public func applyPreset(id: String) throws -> EffectPreset {
        let (appliedPreset, updated, observers) = try state.withLock { current -> (EffectPreset, CursorHaloSettings, [@Sendable (CursorHaloSettings) -> Void]) in
            guard let preset = current.settings.presets.first(where: { $0.id == id }) else {
                throw PresetError.presetNotFound(id: id)
            }
            current.settings.effects = preset.effects.clamped()
            current.settings.activePresetID = preset.id
            return (preset, current.settings, Array(current.observers.values))
        }

        try persist(updated)
        notify(updated, observers: observers)
        return appliedPreset
    }

    /// Convenience overload for applying one of the three built-in presets.
    @discardableResult
    public func applyPreset(_ builtIn: BuiltInPresetID) throws -> EffectPreset {
        try applyPreset(id: builtIn.rawValue)
    }

    /// Deletes a user-defined preset. Throws `PresetError.cannotDeleteBuiltInPreset` for built-in presets.
    public func deleteUserPreset(id: String) throws {
        let (updated, observers) = try state.withLock { current -> (CursorHaloSettings, [@Sendable (CursorHaloSettings) -> Void]) in
            guard let index = current.settings.presets.firstIndex(where: { $0.id == id }) else {
                throw PresetError.presetNotFound(id: id)
            }
            if current.settings.presets[index].isBuiltIn {
                throw PresetError.cannotDeleteBuiltInPreset(id: id)
            }
            current.settings.presets.remove(at: index)
            if current.settings.activePresetID == id {
                current.settings.activePresetID = nil
            }
            return (current.settings, Array(current.observers.values))
        }

        try persist(updated)
        notify(updated, observers: observers)
    }

    /// Restores a built-in preset back to its factory defaults from `docs/PLAN.md`.
    @discardableResult
    public func resetBuiltInPreset(_ builtIn: BuiltInPresetID) throws -> EffectPreset {
        let factory = builtIn.defaultPreset
        let (updated, observers) = state.withLock { current -> (CursorHaloSettings, [@Sendable (CursorHaloSettings) -> Void]) in
            if let index = current.settings.presets.firstIndex(where: { $0.id == factory.id }) {
                current.settings.presets[index] = factory
            } else {
                current.settings.presets.insert(factory, at: 0)
            }
            if current.settings.activePresetID == factory.id {
                current.settings.effects = factory.effects
            }
            return (current.settings, Array(current.observers.values))
        }

        try persist(updated)
        notify(updated, observers: observers)
        return factory
    }

    // MARK: - JSON Import / Export

    /// Exports current settings as a versioned JSON payload.
    public func exportJSONData(prettyPrinted: Bool = true) throws -> Data {
        let snapshot = state.withLock { $0.settings }
        return try migrator.encode(snapshot, prettyPrinted: prettyPrinted)
    }

    /// Imports settings from JSON data (running any required schema migrations), persists, and notifies observers.
    @discardableResult
    public func importJSONData(_ data: Data) throws -> CursorHaloSettings {
        let result = try migrator.decodeAndMigrate(data)
        let normalized = Self.ensuringBuiltInPresets(in: result.settings)
        let observers = state.withLock { current -> [@Sendable (CursorHaloSettings) -> Void] in
            current.settings = normalized
            current.lastLoadError = nil
            return Array(current.observers.values)
        }
        try persist(normalized)
        notify(normalized, observers: observers)
        return normalized
    }

    // MARK: - Private Helpers

    private func persist(_ snapshot: CursorHaloSettings) throws {
        let data = try migrator.encode(snapshot, prettyPrinted: false)
        userDefaults.set(data, forKey: storageKey)
    }

    private func notify(
        _ snapshot: CursorHaloSettings,
        observers: [@Sendable (CursorHaloSettings) -> Void]
    ) {
        for observer in observers {
            observer(snapshot)
        }
        notificationCenter.post(
            name: .cursorHaloSettingsDidChange,
            object: self,
            userInfo: ["settings": snapshot]
        )
    }

    private static func ensuringBuiltInPresets(in settings: CursorHaloSettings) -> CursorHaloSettings {
        var copy = settings
        let existingIDs = Set(copy.presets.map(\.id))
        var missingBuiltIns: [EffectPreset] = []
        for builtIn in EffectPreset.builtInDefaults where !existingIDs.contains(builtIn.id) {
            missingBuiltIns.append(builtIn)
        }
        if !missingBuiltIns.isEmpty {
            copy.presets.insert(contentsOf: missingBuiltIns, at: 0)
        }
        return copy
    }
}
