import Foundation
import os

/// Errors thrown when registering global hotkeys via `HotkeyManager`.
public enum HotkeyError: Error, Equatable, Sendable, LocalizedError {
    /// Non-function keys must include at least one modifier key (`⌃`, `⌥`, `⇧`, or `⌘`).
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
            return "Shortcut '\(shortcut.displayString)' for \(action.displayName) requires at least one modifier key."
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

/// Manages global hotkey registration, unregistration, conflict detection, and action dispatch.
///
/// Backed by `CarbonHotkeyBackend` (`RegisterEventHotKey`) by default, requiring no Accessibility
/// or Input Monitoring permissions.
public final class HotkeyManager: @unchecked Sendable {
    private struct Registration {
        let shortcut: HotkeyShortcut
        let handle: HotkeyRegistrationHandle
    }

    private struct State {
        var registrations: [HotkeyAction: Registration] = [:]
        var isEventHandlerInstalled: Bool = false
        var onTrigger: (@Sendable (HotkeyAction) -> Void)?
    }

    private let backend: any HotkeyBackend
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init(backend: any HotkeyBackend = CarbonHotkeyBackend()) {
        self.backend = backend
    }

    deinit {
        unregisterAll()
        backend.removeEventHandler()
    }

    /// Handler invoked whenever a registered global hotkey is pressed.
    public var onTrigger: (@Sendable (HotkeyAction) -> Void)? {
        get { state.withLock { $0.onTrigger } }
        set { state.withLock { $0.onTrigger = newValue } }
    }

    /// Currently active registered bindings.
    public var registeredBindings: HotkeyBindings {
        state.withLock { current in
            var map: [HotkeyAction: HotkeyShortcut] = [:]
            for (action, registration) in current.registrations {
                map[action] = registration.shortcut
            }
            return HotkeyBindings(map)
        }
    }

    /// Returns the currently registered shortcut for `action`, if any.
    public func registeredShortcut(for action: HotkeyAction) -> HotkeyShortcut? {
        state.withLock { $0.registrations[action]?.shortcut }
    }

    /// Registers a global shortcut for `action`.
    ///
    /// - Validates modifier requirements for non-function keys.
    /// - Checks for duplicate assignments across other registered actions.
    /// - If `action` was already registered with another shortcut, replaces it atomically and
    ///   restores the previous registration if registering the new shortcut fails.
    public func register(_ shortcut: HotkeyShortcut, for action: HotkeyAction) throws {
        if shortcut.modifiers.isEmpty && !shortcut.isFunctionKey {
            throw HotkeyError.modifierRequired(action: action, shortcut: shortcut)
        }

        // Check internal conflicts and inspect any existing registration for this action.
        let existingForAction: Registration? = try state.withLock { current in
            for (otherAction, registration) in current.registrations where otherAction != action {
                if registration.shortcut == shortcut {
                    throw HotkeyError.duplicateShortcut(
                        action: action,
                        conflictingAction: otherAction,
                        shortcut: shortcut
                    )
                }
            }
            return current.registrations[action]
        }

        // No-op if the exact same shortcut is already registered for this action.
        if existingForAction?.shortcut == shortcut {
            return
        }

        try ensureEventHandlerInstalled()

        // If replacing an existing registration for the same action, unregister it first so
        // Carbon does not treat re-registration with the same ID as a conflict.
        if let previous = existingForAction {
            backend.unregister(previous.handle)
            state.withLock { current in
                _ = current.registrations.removeValue(forKey: action)
            }
        }

        do {
            let handle = try backend.register(
                identifier: action.carbonIdentifier,
                keyCode: shortcut.keyCode,
                carbonModifiers: shortcut.modifiers.carbonFlags
            )
            state.withLock { current in
                current.registrations[action] = Registration(shortcut: shortcut, handle: handle)
            }
        } catch let backendError as HotkeyBackendError {
            // Attempt to restore previous shortcut on failure.
            if let previous = existingForAction,
               let restoredHandle = try? backend.register(
                   identifier: action.carbonIdentifier,
                   keyCode: previous.shortcut.keyCode,
                   carbonModifiers: previous.shortcut.modifiers.carbonFlags
               ) {
                state.withLock { current in
                    current.registrations[action] = Registration(
                        shortcut: previous.shortcut,
                        handle: restoredHandle
                    )
                }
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
        let removed = state.withLock { current -> Registration? in
            current.registrations.removeValue(forKey: action)
        }
        if let removed {
            backend.unregister(removed.handle)
        }
    }

    /// Unregisters all currently registered global shortcuts.
    public func unregisterAll() {
        let handles = state.withLock { current -> [HotkeyRegistrationHandle] in
            let all = current.registrations.values.map(\.handle)
            current.registrations.removeAll()
            return all
        }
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
    /// Actions missing from `bindings` are unregistered. Each action in `bindings` is registered
    /// independently so a conflict on one shortcut does not prevent other shortcuts from registering.
    /// Returns a dictionary of per-action errors (empty when every binding succeeded).
    @discardableResult
    public func apply(bindings: HotkeyBindings) -> [HotkeyAction: HotkeyError] {
        // First unregister actions that were removed or whose shortcut changed,
        // so swapping two actions' shortcuts in a single apply() never self-conflicts.
        let toUnregister: [HotkeyAction] = state.withLock { current in
            current.registrations.compactMap { action, registration in
                bindings[action] == registration.shortcut ? nil : action
            }
        }
        for action in toUnregister {
            unregister(action)
        }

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
        return errors
    }

    private func ensureEventHandlerInstalled() throws {
        let alreadyInstalled = state.withLock { $0.isEventHandlerInstalled }
        guard !alreadyInstalled else { return }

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

        state.withLock { $0.isEventHandlerInstalled = true }
    }

    private func dispatchHotKey(identifier: UInt32) {
        guard let action = HotkeyAction(carbonIdentifier: identifier) else { return }
        let handler = state.withLock { current -> (@Sendable (HotkeyAction) -> Void)? in
            guard current.registrations[action] != nil else { return nil }
            return current.onTrigger
        }
        handler?(action)
    }
}
