import Foundation
import os

public extension Notification.Name {
    /// Posted whenever `SettingsStore` updates its current `CursorHaloSettings`.
    static let cursorHaloSettingsDidChange = Notification.Name("com.trueshine.cursorhalo.settingsDidChange")
}

/// Errors thrown by `SettingsStore` write operations.
public enum SettingsStoreError: Error, Equatable, Sendable, LocalizedError {
    /// Stored data came from a newer schema version than this build supports.
    ///
    /// Writes are blocked to prevent overwriting newer user settings with defaults until
    /// `resetToDefaults()` or `importJSONData(_:)` is explicitly called.
    case futureVersionProtected(found: Int, supported: Int)

    public var errorDescription: String? {
        switch self {
        case .futureVersionProtected(let found, let supported):
            return "Persistence is blocked because stored settings use schema version \(found) (supported: \(supported)). Call resetToDefaults() or importJSONData(_:) after user confirmation."
        }
    }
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
///
/// Writes are ordered by generation within each store. Synchronous `UserDefaults` observers run
/// during the write and can reenter that store on the same thread. They must avoid waiting on
/// writes that depend on the current write returning.
public final class SettingsStore: @unchecked Sendable {
    public static let defaultStorageKey = "com.trueshine.cursorhalo.settings"

    private struct FutureVersionGuard: Equatable {
        let found: Int
        let supported: Int

        var writeError: SettingsStoreError {
            .futureVersionProtected(found: found, supported: supported)
        }
    }

    private struct StoredFutureVersion: Error {
        let protection: FutureVersionGuard
        let data: Data
        let generation: UInt64

        var error: SettingsMigrationError {
            .unsupportedFutureVersion(found: protection.found, supported: protection.supported)
        }
    }

    private struct State {
        struct PendingSave: @unchecked Sendable {
            let generation: UInt64
            let work: DispatchWorkItem
        }

        var settings: CursorHaloSettings
        var generation: UInt64 = 0
        var effectsReplacementRevision: UInt64 = 0
        var lastLoadError: Error?
        var lastBackupKey: String?
        var futureVersionGuard: FutureVersionGuard?
        var observers: [UUID: @Sendable (CursorHaloSettings) -> Void] = [:]
        var pendingSave: PendingSave?
    }

    private struct NotifyState {
        struct Payload {
            let generation: UInt64
            let settings: CursorHaloSettings
            let observers: [@Sendable (CursorHaloSettings) -> Void]
        }

        var isDraining: Bool = false
        var lastNotifiedGeneration: UInt64 = 0
        var pending: Payload?
    }

    private let userDefaults: UserDefaults
    private let storageKey: String
    private let migrator: SettingsMigrator
    private let notificationCenter: NotificationCenter
    private let saveQueue = DispatchQueue(label: "com.trueshine.cursorhalo.settings.save", qos: .utility)
    private let state: OSAllocatedUnfairLock<State>
    private let persistenceLock = NSRecursiveLock()
    private var lastPersistedGeneration: UInt64 = 0
    private let notifyState = OSAllocatedUnfairLock(initialState: NotifyState())

    /// Creates a `SettingsStore` backed by `userDefaults`.
    ///
    /// Existing stored data is decoded and migrated automatically. If stored data cannot be decoded
    /// or migrated:
    /// - The raw original bytes are backed up under `"\(storageKey).backup.<timestamp>"` (`lastBackupKey`).
    /// - `settings` falls back to `CursorHaloSettings.default` and `lastLoadError` records the failure.
    /// - When the failure is `SettingsMigrationError.unsupportedFutureVersion`, further writes are
    ///   blocked (`isWriteBlockedForFutureVersion == true`) until `resetToDefaults()` or
    ///   `importJSONData(_:)` is explicitly called.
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
        var backupKey: String?
        var futureGuard: FutureVersionGuard?
        var shouldPersistMigrated = false

        if let storedData = userDefaults.data(forKey: storageKey) {
            do {
                let result = try migrator.decodeAndMigrate(storedData)
                initialSettings = Self.normalize(result.settings)
                shouldPersistMigrated = result.didMigrate
            } catch {
                loadError = error
                backupKey = Self.backupRawData(storedData, in: userDefaults, storageKey: storageKey)
                if case let SettingsMigrationError.unsupportedFutureVersion(found, supported) = error {
                    futureGuard = FutureVersionGuard(found: found, supported: supported)
                }
                initialSettings = .default
            }
        }

        let initialGen: UInt64 = shouldPersistMigrated ? 1 : 0
        self.state = OSAllocatedUnfairLock(
            initialState: State(
                settings: initialSettings,
                generation: initialGen,
                lastLoadError: loadError,
                lastBackupKey: backupKey,
                futureVersionGuard: futureGuard
            )
        )

        if shouldPersistMigrated, let encoded = try? migrator.encode(initialSettings, prettyPrinted: false) {
            persistEncoded(encoded, generation: initialGen)
        }
    }

    /// The current settings snapshot.
    ///
    /// Assigning a new value clamps, normalizes, persists, and notifies observers.
    /// When `isWriteBlockedForFutureVersion` is `true`, assignments are ignored so newer
    /// on-disk data is never overwritten implicitly.
    public var settings: CursorHaloSettings {
        get {
            state.withLock { $0.settings }
        }
        set {
            let normalized = Self.normalize(newValue)
            guard let encoded = try? migrator.encode(normalized, prettyPrinted: false) else { return }

            let commit = state.withLock { current -> (UInt64, [@Sendable (CursorHaloSettings) -> Void])? in
                guard current.futureVersionGuard == nil else { return nil }
                current.settings = normalized
                current.generation += 1
                current.effectsReplacementRevision = current.generation
                return (current.generation, Array(current.observers.values))
            }

            guard let (generation, observers) = commit else { return }
            persistEncoded(encoded, generation: generation)
            notify(normalized, generation: generation, observers: observers)
        }
    }

    /// Non-nil if the most recent load on initialization encountered a decoding or migration error.
    public var lastLoadError: Error? {
        state.withLock { $0.lastLoadError }
    }

    /// `UserDefaults` key where raw unparseable or future-version data was backed up, if any.
    public var lastBackupKey: String? {
        state.withLock { $0.lastBackupKey }
    }

    /// `true` when loaded settings came from a newer schema version and writes are blocked
    /// until explicit confirmation via `resetToDefaults()` or `importJSONData(_:)`.
    public var isWriteBlockedForFutureVersion: Bool {
        state.withLock { $0.futureVersionGuard != nil }
    }

    /// Reads the settings and the revision of their last wholesale effect replacement together.
    public var effectEditingSnapshot: (settings: CursorHaloSettings, replacementRevision: UInt64) {
        state.withLock { ($0.settings, $0.effectsReplacementRevision) }
    }

    /// Commits an edit once, unless a preset or settings replacement has superseded its draft.
    /// Checks the stored schema before changing the in-memory settings or writing the edit.
    public func applyEffectEdits(
        replacementRevision: UInt64,
        _ transform: (inout EffectSettings) -> Void
    ) throws {
        try update(deferSave: false, replacementRevision: replacementRevision) { settings in
            transform(&settings.effects)
            settings.effects = settings.effects.clamped()
        }
    }

    /// Atomically mutates settings, persists the updated snapshot, and notifies observers.
    ///
    /// `transform` executes outside internal locks, so reading properties such as `store.settings`,
    /// `store.activePreset`, or `store.presets` inside `transform` is safe and will not deadlock.
    @discardableResult
    public func update(_ transform: (inout CursorHaloSettings) -> Void) throws -> CursorHaloSettings {
        try update(deferSave: false) { settings in
            transform(&settings)
            settings = Self.normalize(settings)
        }
    }

    /// Applies an effect edit immediately and saves after a pause in edits.
    /// Call `flushPendingChanges()` when the application terminates.
    public func updateLiveEffects(_ transform: (inout EffectSettings) -> Void) throws {
        try update(deferSave: true) { settings in
            transform(&settings.effects)
            settings.effects = settings.effects.clamped()
        }
    }

    @discardableResult
    private func update(
        deferSave: Bool,
        replacementRevision: UInt64? = nil,
        _ transform: (inout CursorHaloSettings) -> Void
    ) throws -> CursorHaloSettings {
        while true {
            let (baseSettings, baseGeneration, currentRevision) = try state.withLock { current in
                try Self.checkFutureVersionGuard(current.futureVersionGuard)
                return (current.settings, current.generation, current.effectsReplacementRevision)
            }
            if let replacementRevision, replacementRevision != currentRevision { return baseSettings }

            var copy = baseSettings
            transform(&copy)
            let updated = copy
            if replacementRevision != nil, updated == baseSettings { return baseSettings }
            let encoded = deferSave ? nil : try migrator.encode(updated, prettyPrinted: false)

            func commitAndPersist() throws -> (UInt64, [@Sendable (CursorHaloSettings) -> Void])? {
                let commit = try state.withLock { current -> (UInt64, [@Sendable (CursorHaloSettings) -> Void])? in
                    try Self.checkFutureVersionGuard(current.futureVersionGuard)
                    guard current.generation == baseGeneration else { return nil }
                    if deferSave, updated.effects == current.settings.effects {
                        return (current.generation, [])
                    }
                    current.settings = updated
                    current.generation += 1
                    if deferSave {
                        let generation = current.generation
                        let work = DispatchWorkItem { [weak self] in
                            try? self?.flushPendingChanges(expectedGeneration: generation)
                        }
                        current.pendingSave?.work.cancel()
                        current.pendingSave = State.PendingSave(generation: generation, work: work)
                        saveQueue.asyncAfter(deadline: .now() + .milliseconds(250), execute: work)
                    }
                    return (current.generation, Array(current.observers.values))
                }
                if let (generation, _) = commit, let encoded {
                    persistEncoded(encoded, generation: generation)
                }
                return commit
            }

            let commit: (UInt64, [@Sendable (CursorHaloSettings) -> Void])?
            if replacementRevision != nil {
                do {
                    commit = try persistenceLock.withLock {
                        guard state.withLock({ $0.generation == baseGeneration }) else { return nil }
                        // Reject newer bytes before publishing settings or notifying the app.
                        if let future = storedFutureVersion(expectedGeneration: baseGeneration) { throw future }
                        return try commitAndPersist()
                    }
                } catch let future as StoredFutureVersion {
                    recordLoadFailure(future.error, data: future.data, expectedGeneration: future.generation)
                    throw future.protection.writeError
                }
            } else {
                commit = try commitAndPersist()
            }

            if let (generation, observers) = commit {
                if generation != baseGeneration {
                    notify(updated, generation: generation, observers: observers)
                }
                return updated
            }
        }
    }

    /// Saves any outstanding live effect edits before returning.
    /// Checks the stored schema before writing. This check and write can interleave with writes
    /// from other stores or processes.
    public func flushPendingChanges() throws {
        try flushPendingChanges(expectedGeneration: nil)
    }

    private func flushPendingChanges(expectedGeneration: UInt64?) throws {
        let pending = try state.withLock { current -> (CursorHaloSettings, UInt64)? in
            guard let pending = current.pendingSave,
                  expectedGeneration == nil || pending.generation == expectedGeneration else { return nil }
            try Self.checkFutureVersionGuard(current.futureVersionGuard)
            return (current.settings, current.generation)
        }
        guard let (snapshot, generation) = pending else { return }
        let encoded = try migrator.encode(snapshot, prettyPrinted: false)
        let future = persistEncoded(encoded, generation: generation, checkingStoredVersion: true)
        try Self.checkFutureVersionGuard(future)
    }

    /// Saves the current in-memory settings to `UserDefaults`.
    public func save() throws {
        let (snapshot, generation) = try state.withLock { current -> (CursorHaloSettings, UInt64) in
            try Self.checkFutureVersionGuard(current.futureVersionGuard)
            current.generation += 1
            return (current.settings, current.generation)
        }
        let encoded = try migrator.encode(snapshot, prettyPrinted: false)
        persistEncoded(encoded, generation: generation)
    }

    /// Reloads and migrates settings from `UserDefaults`, preserving current settings on failure.
    @discardableResult
    public func reload() throws -> CursorHaloSettings {
        do {
            try flushPendingChanges()
        } catch SettingsStoreError.futureVersionProtected(let found, let supported) {
            throw SettingsMigrationError.unsupportedFutureVersion(found: found, supported: supported)
        }
        let snapshot: CursorHaloSettings
        let encoded: Data?
        if let storedData = userDefaults.data(forKey: storageKey) {
            let result: SettingsMigrationResult
            do {
                result = try migrator.decodeAndMigrate(storedData)
            } catch {
                recordLoadFailure(error, data: storedData)
                throw error
            }
            snapshot = Self.normalize(result.settings)
            encoded = result.didMigrate ? try migrator.encode(snapshot, prettyPrinted: false) : nil
        } else {
            snapshot = .default
            encoded = nil
        }

        func commit() -> NotifyState.Payload {
            state.withLock { current in
                current.settings = snapshot
                current.lastLoadError = nil
                current.futureVersionGuard = nil
                current.generation += 1
                current.effectsReplacementRevision = current.generation
                return NotifyState.Payload(
                    generation: current.generation,
                    settings: snapshot,
                    observers: Array(current.observers.values)
                )
            }
        }

        let change: NotifyState.Payload
        if let encoded {
            do {
                change = try persistenceLock.withLock {
                    // Check storage before publishing a migrated snapshot to memory.
                    let generation = state.withLock { $0.generation }
                    if let future = storedFutureVersion(expectedGeneration: generation) { throw future }
                    let change = commit()
                    persistEncoded(encoded, generation: change.generation)
                    return change
                }
            } catch let future as StoredFutureVersion {
                recordLoadFailure(future.error, data: future.data, expectedGeneration: future.generation)
                throw future.error
            }
        } else {
            change = commit()
        }
        notify(change.settings, generation: change.generation, observers: change.observers)
        return snapshot
    }

    /// Resets all settings and presets back to factory defaults, lifting any future-version write lock.
    public func resetToDefaults() throws {
        let defaults = CursorHaloSettings.default
        let encoded = try migrator.encode(defaults, prettyPrinted: false)
        let (generation, observers) = state.withLock { current -> (UInt64, [@Sendable (CursorHaloSettings) -> Void]) in
            current.settings = defaults
            current.lastLoadError = nil
            current.futureVersionGuard = nil
            current.generation += 1
            current.effectsReplacementRevision = current.generation
            return (current.generation, Array(current.observers.values))
        }
        persistEncoded(encoded, generation: generation)
        notify(defaults, generation: generation, observers: observers)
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
        state.withLock { $0.settings.activePreset }
    }

    /// `true` when an active preset is selected and current `settings.effects` differs from it.
    public var isActivePresetModified: Bool {
        state.withLock { $0.settings.isActivePresetModified }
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

        let (createdPreset, updated, generation, observers) = try state.withLock {
            current -> (EffectPreset, CursorHaloSettings, UInt64, [@Sendable (CursorHaloSettings) -> Void]) in
            try Self.checkFutureVersionGuard(current.futureVersionGuard)
            if current.settings.presets.contains(where: { $0.id == id }) {
                throw PresetError.duplicatePresetID(id: id)
            }
            let capturedEffects = (effects ?? current.settings.effects).clamped()
            let preset = EffectPreset(
                id: id,
                name: trimmedName,
                isBuiltIn: BuiltInPresetID(rawValue: id) != nil,
                effects: capturedEffects,
                associatedBundleIDs: associatedBundleIDs
            )
            current.settings.presets.append(preset)
            if activate {
                current.settings.effects = capturedEffects
                current.settings.activePresetID = preset.id
            }
            current.generation += 1
            if activate && effects != nil { current.effectsReplacementRevision = current.generation }
            return (preset, current.settings, current.generation, Array(current.observers.values))
        }

        let encoded = try migrator.encode(updated, prettyPrinted: false)
        persistEncoded(encoded, generation: generation)
        notify(updated, generation: generation, observers: observers)
        return createdPreset
    }

    /// Updates an existing preset's `name`, `effects`, and/or `associatedBundleIDs`.
    ///
    /// Only non-`nil` parameters are modified: passing `effects: nil` preserves the preset's
    /// existing effect values. To overwrite a preset with the currently active `settings.effects`,
    /// pass `effects: store.settings.effects` or call `overwritePresetWithCurrentEffects(id:)`.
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

        let (modifiedPreset, updated, generation, observers) = try state.withLock {
            current -> (EffectPreset, CursorHaloSettings, UInt64, [@Sendable (CursorHaloSettings) -> Void]) in
            try Self.checkFutureVersionGuard(current.futureVersionGuard)
            guard let index = current.settings.presets.firstIndex(where: { $0.id == id }) else {
                throw PresetError.presetNotFound(id: id)
            }
            var target = current.settings.presets[index]
            if let name {
                target.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let effects {
                target.effects = effects.clamped()
            }
            if let associatedBundleIDs {
                target.associatedBundleIDs = associatedBundleIDs
            }
            current.settings.presets[index] = target
            current.generation += 1
            if effects != nil, current.settings.activePresetID == id {
                if current.settings.effects != target.effects {
                    current.effectsReplacementRevision = current.generation
                }
                current.settings.effects = target.effects
            }
            return (target, current.settings, current.generation, Array(current.observers.values))
        }

        let encoded = try migrator.encode(updated, prettyPrinted: false)
        persistEncoded(encoded, generation: generation)
        notify(updated, generation: generation, observers: observers)
        return modifiedPreset
    }

    /// Explicitly overwrites an existing preset's saved effects with the current `settings.effects`.
    @discardableResult
    public func overwritePresetWithCurrentEffects(
        id: String,
        name: String? = nil,
        associatedBundleIDs: [String]? = nil
    ) throws -> EffectPreset {
        let currentEffects = state.withLock { $0.settings.effects }
        return try overwritePreset(
            id: id,
            name: name,
            effects: currentEffects,
            associatedBundleIDs: associatedBundleIDs
        )
    }

    /// Applies the preset with the given identifier to `settings.effects` and sets `activePresetID`.
    @discardableResult
    public func applyPreset(id: String) throws -> EffectPreset {
        let (appliedPreset, updated, generation, observers) = try state.withLock {
            current -> (EffectPreset, CursorHaloSettings, UInt64, [@Sendable (CursorHaloSettings) -> Void]) in
            try Self.checkFutureVersionGuard(current.futureVersionGuard)
            guard let preset = current.settings.presets.first(where: { $0.id == id }) else {
                throw PresetError.presetNotFound(id: id)
            }
            current.settings.effects = preset.effects.clamped()
            current.settings.activePresetID = preset.id
            current.generation += 1
            current.effectsReplacementRevision = current.generation
            return (preset, current.settings, current.generation, Array(current.observers.values))
        }

        let encoded = try migrator.encode(updated, prettyPrinted: false)
        persistEncoded(encoded, generation: generation)
        notify(updated, generation: generation, observers: observers)
        return appliedPreset
    }

    /// Convenience overload for applying one of the three built-in presets.
    @discardableResult
    public func applyPreset(_ builtIn: BuiltInPresetID) throws -> EffectPreset {
        try applyPreset(id: builtIn.rawValue)
    }

    /// Deletes a user-defined preset. Throws `PresetError.cannotDeleteBuiltInPreset` for built-in presets.
    public func deleteUserPreset(id: String) throws {
        let (updated, generation, observers) = try state.withLock {
            current -> (CursorHaloSettings, UInt64, [@Sendable (CursorHaloSettings) -> Void]) in
            try Self.checkFutureVersionGuard(current.futureVersionGuard)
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
            current.generation += 1
            return (current.settings, current.generation, Array(current.observers.values))
        }

        let encoded = try migrator.encode(updated, prettyPrinted: false)
        persistEncoded(encoded, generation: generation)
        notify(updated, generation: generation, observers: observers)
    }

    /// Restores a built-in preset back to its factory defaults from `docs/PLAN.md`.
    @discardableResult
    public func resetBuiltInPreset(_ builtIn: BuiltInPresetID) throws -> EffectPreset {
        let factory = builtIn.defaultPreset
        let (updated, generation, observers) = try state.withLock {
            current -> (CursorHaloSettings, UInt64, [@Sendable (CursorHaloSettings) -> Void]) in
            try Self.checkFutureVersionGuard(current.futureVersionGuard)
            if let index = current.settings.presets.firstIndex(where: { $0.id == factory.id }) {
                current.settings.presets[index] = factory
            } else {
                current.settings.presets.insert(factory, at: 0)
            }
            current.generation += 1
            if current.settings.activePresetID == factory.id {
                current.settings.effects = factory.effects
                current.effectsReplacementRevision = current.generation
            }
            return (current.settings, current.generation, Array(current.observers.values))
        }

        let encoded = try migrator.encode(updated, prettyPrinted: false)
        persistEncoded(encoded, generation: generation)
        notify(updated, generation: generation, observers: observers)
        return factory
    }

    // MARK: - JSON Import / Export

    /// Exports portable settings as a versioned JSON payload.
    public func exportJSONData(prettyPrinted: Bool = true) throws -> Data {
        let snapshot = state.withLock { $0.settings }
        return try migrator.encodeForExport(snapshot, prettyPrinted: prettyPrinted)
    }

    /// Imports portable settings from JSON while preserving the local login migration preference.
    @discardableResult
    public func importJSONData(_ data: Data) throws -> CursorHaloSettings {
        let result = try migrator.decodeAndMigrate(data)
        let normalized = Self.normalize(result.settings)
        let (updated, encoded, generation, observers) = try state.withLock { current in
            // Only a preference already saved on this Mac can drive the login item migration.
            var updated = normalized
            updated.launchAtLogin = current.settings.launchAtLogin
            let encoded = try migrator.encode(updated)
            current.settings = updated
            current.lastLoadError = nil
            current.futureVersionGuard = nil
            current.generation += 1
            current.effectsReplacementRevision = current.generation
            return (updated, encoded, current.generation, Array(current.observers.values))
        }
        persistEncoded(encoded, generation: generation)
        notify(updated, generation: generation, observers: observers)
        return updated
    }

    // MARK: - Private Helpers

    private static func checkFutureVersionGuard(_ guardState: FutureVersionGuard?) throws {
        if let guardState {
            throw guardState.writeError
        }
    }

    @discardableResult
    private func persistEncoded(
        _ data: Data,
        generation: UInt64,
        checkingStoredVersion: Bool = false
    ) -> FutureVersionGuard? {
        // Serialize writes from this store. Recursion lets synchronous defaults observers
        // save again on the writer's thread. Backups run outside this lock.
        let future = persistenceLock.withLock { () -> StoredFutureVersion? in
            guard generation > lastPersistedGeneration else { return nil }
            if checkingStoredVersion, let future = storedFutureVersion(expectedGeneration: generation) {
                return future
            }
            // Publish the generation before set can invoke an observer that saves a newer one.
            lastPersistedGeneration = generation
            userDefaults.set(data, forKey: storageKey)
            return nil
        }
        if let future {
            recordLoadFailure(future.error, data: future.data, expectedGeneration: future.generation)
            return future.protection
        }
        state.withLock { current in
            guard let pending = current.pendingSave, pending.generation <= generation else { return }
            pending.work.cancel()
            current.pendingSave = nil
        }
        return nil
    }

    private func storedFutureVersion(expectedGeneration: UInt64) -> StoredFutureVersion? {
        guard let data = userDefaults.data(forKey: storageKey),
              let version = try? migrator.detectSchemaVersion(in: data),
              version > migrator.targetVersion else { return nil }
        return StoredFutureVersion(
            protection: FutureVersionGuard(found: version, supported: migrator.targetVersion),
            data: data,
            generation: expectedGeneration
        )
    }

    private func recordLoadFailure(_ error: Error, data: Data, expectedGeneration: UInt64? = nil) {
        let backupKey = Self.backupRawData(data, in: userDefaults, storageKey: storageKey)
        state.withLock { current in
            guard expectedGeneration == nil || current.generation == expectedGeneration else { return }
            current.lastLoadError = error
            current.lastBackupKey = backupKey
            if case let SettingsMigrationError.unsupportedFutureVersion(found, supported) = error {
                current.futureVersionGuard = FutureVersionGuard(found: found, supported: supported)
                current.pendingSave?.work.cancel()
                current.pendingSave = nil
            }
        }
    }

    private func notify(
        _ snapshot: CursorHaloSettings,
        generation: UInt64,
        observers: [@Sendable (CursorHaloSettings) -> Void]
    ) {
        let shouldStartDraining = notifyState.withLock { current -> Bool in
            guard generation > current.lastNotifiedGeneration else { return false }
            if let pending = current.pending, generation <= pending.generation {
                return false
            }
            current.pending = NotifyState.Payload(
                generation: generation,
                settings: snapshot,
                observers: observers
            )
            if current.isDraining {
                return false
            }
            current.isDraining = true
            return true
        }

        guard shouldStartDraining else { return }

        while true {
            let nextPayload = notifyState.withLock { current -> NotifyState.Payload? in
                guard let payload = current.pending else {
                    current.isDraining = false
                    return nil
                }
                current.pending = nil
                current.lastNotifiedGeneration = payload.generation
                return payload
            }

            guard let payload = nextPayload else { return }
            for observer in payload.observers {
                observer(payload.settings)
            }
            notificationCenter.post(
                name: .cursorHaloSettingsDidChange,
                object: self,
                userInfo: ["settings": payload.settings]
            )
        }
    }

    private static func backupRawData(
        _ data: Data,
        in userDefaults: UserDefaults,
        storageKey: String
    ) -> String {
        let prefix = "\(storageKey).backup."
        let existingMatches = userDefaults.dictionaryRepresentation().compactMap { key, value -> String? in
            guard key.hasPrefix(prefix), let existingData = value as? Data, existingData == data else {
                return nil
            }
            return key
        }.sorted()

        if let reusableKey = existingMatches.first {
            return reusableKey
        }

        let timestampMs = Int64((Date().timeIntervalSince1970 * 1000.0).rounded())
        var candidate = "\(prefix)\(timestampMs)"
        var suffix = 1
        while userDefaults.object(forKey: candidate) != nil {
            candidate = "\(prefix)\(timestampMs).\(suffix)"
            suffix += 1
        }
        userDefaults.set(data, forKey: candidate)
        return candidate
    }

    /// Clamps numeric fields, deduplicates presets, recomputes `isBuiltIn` from `BuiltInPresetID`,
    /// and ensures all three built-in presets are present.
    private static func normalize(_ settings: CursorHaloSettings) -> CursorHaloSettings {
        var copy = settings.clamped()

        var seenIDs = Set<String>()
        var sanitizedPresets: [EffectPreset] = []
        sanitizedPresets.reserveCapacity(copy.presets.count)

        for preset in copy.presets {
            guard seenIDs.insert(preset.id).inserted else { continue }
            let isBuiltIn = BuiltInPresetID(rawValue: preset.id) != nil
            sanitizedPresets.append(
                EffectPreset(
                    id: preset.id,
                    name: preset.name,
                    isBuiltIn: isBuiltIn,
                    effects: preset.effects.clamped(),
                    associatedBundleIDs: preset.associatedBundleIDs
                )
            )
        }

        var missingBuiltIns: [EffectPreset] = []
        for builtIn in EffectPreset.builtInDefaults where !seenIDs.contains(builtIn.id) {
            missingBuiltIns.append(builtIn)
        }
        if !missingBuiltIns.isEmpty {
            sanitizedPresets.insert(contentsOf: missingBuiltIns, at: 0)
        }

        copy.presets = sanitizedPresets
        if let activeID = copy.activePresetID,
           !sanitizedPresets.contains(where: { $0.id == activeID }) {
            copy.activePresetID = nil
        }
        return copy
    }
}
