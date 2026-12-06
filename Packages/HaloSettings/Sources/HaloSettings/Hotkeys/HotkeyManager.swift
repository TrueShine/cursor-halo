import Foundation
import os

/// Errors thrown when registering global hotkeys via `HotkeyManager`.
public enum HotkeyError: Error, Equatable, Sendable, LocalizedError {
    /// Non-function keys must include at least one primary modifier key (`⌃`, `⌥`, or `⌘`).
    /// Bare keys and Shift-only combinations (e.g. `⇧A`) are rejected to avoid hijacking normal typing.
    case modifierRequired(action: HotkeyAction, shortcut: HotkeyShortcut)
    /// Another Cursor Halo action is already registered with the same shortcut.
    case duplicateShortcut(
        action: HotkeyAction,
        conflictingAction: HotkeyAction,
        shortcut: HotkeyShortcut
    )
    /// Another application or the system already holds an exclusive registration for this shortcut.
    case systemConflict(action: HotkeyAction, shortcut: HotkeyShortcut, status: OSStatus)
    /// Carbon returned an unexpected `OSStatus` while registering the hotkey.
    case registrationFailed(action: HotkeyAction, shortcut: HotkeyShortcut, status: OSStatus)
    /// Installing the Carbon keyboard event handler failed.
    case eventHandlerInstallFailed(status: OSStatus)

    public var errorDescription: String? {
        switch self {
        case .modifierRequired(let action, let shortcut):
            return "Shortcut '\(shortcut.displayString)' for \(action.displayName) requires at least one primary modifier (⌃, ⌥, or ⌘)."
        case .duplicateShortcut(let action, let conflictingAction, let shortcut):
            return "Shortcut '\(shortcut.displayString)' for \(action.displayName) conflicts with \(conflictingAction.displayName)."
        case .systemConflict(let action, let shortcut, let status):
            return "Shortcut '\(shortcut.displayString)' for \(action.displayName) is already in use by another app or system shortcut (OSStatus \(status))."
        case .registrationFailed(let action, let shortcut, let status):
            return "Failed to register shortcut '\(shortcut.displayString)' for \(action.displayName) (OSStatus \(status))."
        case .eventHandlerInstallFailed(let status):
            return "Failed to install Carbon hotkey event handler (OSStatus \(status))."
        }
    }
}

/// Main-actor manager for global hotkey registration, unregistration, conflict detection, and dispatch.
///
/// Backed by `CarbonHotkeyBackend` (`RegisterEventHotKey`) by default, requiring no Accessibility
/// or Input Monitoring permissions.
@MainActor
public final class HotkeyManager {
    private struct Registration {
        let shortcut: HotkeyShortcut
        let handle: HotkeyRegistrationHandle
    }

    private struct CleanupBox: @unchecked Sendable {
        let backend: any HotkeyBackend
        let handles: [HotkeyRegistrationHandle]
    }

    private let backend: any HotkeyBackend
    private var registrations: [HotkeyAction: Registration] = [:]
    private var isEventHandlerInstalled: Bool = false
    private let trackedHandles = OSAllocatedUnfairLock(initialState: [HotkeyRegistrationHandle]())

    /// Handler invoked on `@MainActor` whenever a registered global hotkey is pressed.
    public var onTrigger: (@MainActor (HotkeyAction) -> Void)?

    public init(backend: any HotkeyBackend = CarbonHotkeyBackend()) {
        self.backend = backend
    }

    deinit {
        let handles = trackedHandles.withLock { current -> [HotkeyRegistrationHandle] in
            let copy = current
            current.removeAll()
            return copy
        }
        let box = CleanupBox(backend: backend, handles: handles)
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                for handle in box.handles {
                    box.backend.unregister(handle)
                }
                box.backend.removeEventHandler()
            }
        } else {
            DispatchQueue.main.async {
                for handle in box.handles {
                    box.backend.unregister(handle)
                }
                box.backend.removeEventHandler()
            }
        }
    }

    /// Currently active registered bindings.
    public var registeredBindings: HotkeyBindings {
        var map: [HotkeyAction: HotkeyShortcut] = [:]
        for (action, registration) in registrations {
            map[action] = registration.shortcut
        }
        return HotkeyBindings(map)
    }

    /// Returns the currently registered shortcut for `action`, if any.
    public func registeredShortcut(for action: HotkeyAction) -> HotkeyShortcut? {
        registrations[action]?.shortcut
    }

    /// Registers a global shortcut for `action`.
    ///
    /// - Requires at least one primary modifier (`⌃`, `⌥`, or `⌘`) for non-function keys.
    /// - Checks for duplicate assignments across other registered actions.
    /// - If `action` was already registered with another shortcut, replaces it and restores
    ///   the previous registration if registering the new shortcut fails.
    public func register(_ shortcut: HotkeyShortcut, for action: HotkeyAction) throws {
        if !shortcut.isFunctionKey && !shortcut.modifiers.containsPrimaryModifier {
            throw HotkeyError.modifierRequired(action: action, shortcut: shortcut)
        }

        for (otherAction, registration) in registrations where otherAction != action {
            if registration.shortcut == shortcut {
                throw HotkeyError.duplicateShortcut(
                    action: action,
                    conflictingAction: otherAction,
                    shortcut: shortcut
                )
            }
        }

        let existingForAction = registrations[action]
        if existingForAction?.shortcut == shortcut {
            return
        }

        try ensureEventHandlerInstalled()

        if let previous = existingForAction {
            backend.unregister(previous.handle)
            registrations.removeValue(forKey: action)
            syncTrackedHandles()
        }

        do {
            let handle = try backend.register(
                identifier: action.carbonIdentifier,
                keyCode: shortcut.keyCode,
                carbonModifiers: shortcut.modifiers.carbonFlags
            )
            registrations[action] = Registration(shortcut: shortcut, handle: handle)
            syncTrackedHandles()
        } catch let backendError as HotkeyBackendError {
            if let previous = existingForAction,
               let restoredHandle = try? backend.register(
                   identifier: action.carbonIdentifier,
                   keyCode: previous.shortcut.keyCode,
                   carbonModifiers: previous.shortcut.modifiers.carbonFlags
               ) {
                registrations[action] = Registration(
                    shortcut: previous.shortcut,
                    handle: restoredHandle
                )
                syncTrackedHandles()
            }

            switch backendError {
            case .conflict(let status):
                throw HotkeyError.systemConflict(action: action, shortcut: shortcut, status: status)
            case .osError(let status):
                throw HotkeyError.registrationFailed(action: action, shortcut: shortcut, status: status)
            }
        }
    }

    /// Unregisters the global shortcut for `action`, if currently registered.
    public func unregister(_ action: HotkeyAction) {
        guard let removed = registrations.removeValue(forKey: action) else { return }
        backend.unregister(removed.handle)
        syncTrackedHandles()
    }

    /// Unregisters all currently registered global shortcuts.
    public func unregisterAll() {
        let handles = registrations.values.map(\.handle)
        registrations.removeAll()
        syncTrackedHandles()
        for handle in handles {
            backend.unregister(handle)
        }
    }

    /// Registers all default shortcuts defined in `docs/PLAN.md` Section 2-2.
    ///
    /// Returns a map of any actions that failed to register (empty when all succeeded).
    @discardableResult
    public func registerDefaults() -> [HotkeyAction: HotkeyError] {
        apply(bindings: .default)
    }

    /// Synchronizes registered global hotkeys with `bindings`.
    ///
    /// - Actions absent from `bindings` are unregistered.
    /// - Swapping shortcuts between two or more actions is handled without self-conflict.
    /// - If registering a replacement shortcut fails (e.g. system conflict, duplicate, or invalid
    ///   modifiers), the action's previous working shortcut is preserved/restored whenever possible.
    /// - Returns a dictionary of per-action errors (empty when every binding succeeded).
    @discardableResult
    public func apply(bindings: HotkeyBindings) -> [HotkeyAction: HotkeyError] {
        let previousShortcuts: [HotkeyAction: HotkeyShortcut] = registrations.mapValues(\.shortcut)

        // 1. Unregister explicitly removed actions.
        for action in previousShortcuts.keys where bindings[action] == nil {
            unregister(action)
        }

        // 2. Only pre-unregister actions whose old shortcut is requested as another action's
        //    new shortcut (e.g. swapping two shortcuts), so non-swapped replacements keep their
        //    previous shortcut intact for atomic restore on failure.
        let requestedNewShortcuts = Set(
            HotkeyAction.allCases.compactMap { action -> HotkeyShortcut? in
                guard let desired = bindings[action], desired != previousShortcuts[action] else {
                    return nil
                }
                return desired
            }
        )

        var displacedPrevious: [HotkeyAction: HotkeyShortcut] = [:]
        for (action, oldShortcut) in previousShortcuts
        where bindings[action] != nil && bindings[action] != oldShortcut {
            if requestedNewShortcuts.contains(oldShortcut) {
                displacedPrevious[action] = oldShortcut
                unregister(action)
            }
        }

        // 3. Apply each configured binding independently.
        var errors: [HotkeyAction: HotkeyError] = [:]
        for action in HotkeyAction.allCases {
            guard let shortcut = bindings[action] else { continue }
            do {
                try register(shortcut, for: action)
            } catch let error as HotkeyError {
                errors[action] = error
            } catch {
                errors[action] = .registrationFailed(action: action, shortcut: shortcut, status: -1)
            }
        }

        // 4. Roll back any displaced action whose new registration failed if its old shortcut is free.
        for (action, oldShortcut) in displacedPrevious where errors[action] != nil {
            if registrations[action] == nil {
                try? register(oldShortcut, for: action)
            }
        }

        return errors
    }

    private func ensureEventHandlerInstalled() throws {
        guard !isEventHandlerInstalled else { return }

        do {
            try backend.installEventHandler { [weak self] identifier in
                self?.dispatchHotKey(identifier: identifier)
            }
        } catch let backendError as HotkeyBackendError {
            switch backendError {
            case .conflict(let status), .osError(let status):
                throw HotkeyError.eventHandlerInstallFailed(status: status)
            }
        }

        isEventHandlerInstalled = true
    }

    private func dispatchHotKey(identifier: UInt32) {
        guard let action = HotkeyAction(carbonIdentifier: identifier),
              registrations[action] != nil else {
            return
        }
        onTrigger?(action)
    }

    private func syncTrackedHandles() {
        let currentHandles = registrations.values.map(\.handle)
        trackedHandles.withLock { $0 = currentHandles }
    }
}
