import Carbon.HIToolbox
import Foundation
import os

/// Opaque handle returned by a `HotkeyBackend` when a hotkey is registered.
public struct HotkeyRegistrationHandle: Hashable, Sendable {
    public let rawID: UInt64

    public init(rawID: UInt64) {
        self.rawID = rawID
    }
}

/// Low-level errors returned by a `HotkeyBackend`.
public enum HotkeyBackendError: Error, Equatable, Sendable {
    case conflict(status: OSStatus)
    case osError(status: OSStatus)
}

/// Abstraction over OS-level global hotkey registration so `HotkeyManager` can use Carbon
/// in production and deterministic mocks in unit tests.
public protocol HotkeyBackend: AnyObject, Sendable {
    func installEventHandler(_ onHotKeyPressed: @escaping @Sendable (UInt32) -> Void) throws
    func removeEventHandler()
    func register(
        identifier: UInt32,
        keyCode: UInt32,
        carbonModifiers: UInt32
    ) throws -> HotkeyRegistrationHandle
    func unregister(_ handle: HotkeyRegistrationHandle)
}

/// Carbon `RegisterEventHotKey`-based global hotkey backend.
///
/// Uses Carbon's `RegisterEventHotKey` / `InstallEventHandler`, which works globally
/// without requiring macOS Accessibility or Input Monitoring permissions.
public final class CarbonHotkeyBackend: HotkeyBackend, @unchecked Sendable {
    /// Four-character signature `'CHLO'` (Cursor Halo).
    public static let defaultSignature: OSType = 0x4348_4C4F

    private struct State: @unchecked Sendable {
        var eventHandlerRef: EventHandlerRef?
        var callback: (@Sendable (UInt32) -> Void)?
        var nextHandleID: UInt64 = 1
        var hotKeyRefs: [HotkeyRegistrationHandle: EventHotKeyRef] = [:]
    }

    private let signature: OSType
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init(signature: OSType = CarbonHotkeyBackend.defaultSignature) {
        self.signature = signature
    }

    deinit {
        let (refs, handlerRef) = state.withLockUnchecked { current -> ([EventHotKeyRef], EventHandlerRef?) in
            let allRefs = Array(current.hotKeyRefs.values)
            current.hotKeyRefs.removeAll()
            let handler = current.eventHandlerRef
            current.eventHandlerRef = nil
            current.callback = nil
            return (allRefs, handler)
        }
        for ref in refs {
            UnregisterEventHotKey(ref)
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
    }

    public func installEventHandler(_ onHotKeyPressed: @escaping @Sendable (UInt32) -> Void) throws {
        let needsInstall = state.withLock { current -> Bool in
            current.callback = onHotKeyPressed
            return current.eventHandlerRef == nil
        }

        guard needsInstall else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var handlerRef: EventHandlerRef?
        let userData = Unmanaged.passUnretained(self).toOpaque()

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            carbonHotKeyEventCallback,
            1,
            &eventType,
            userData,
            &handlerRef
        )

        guard status == noErr, let installedRef = handlerRef else {
            state.withLock { $0.callback = nil }
            throw HotkeyBackendError.osError(status: status)
        }

        state.withLockUnchecked { current in
            current.eventHandlerRef = installedRef
        }
    }

    public func removeEventHandler() {
        let handlerRef = state.withLockUnchecked { current -> EventHandlerRef? in
            let ref = current.eventHandlerRef
            current.eventHandlerRef = nil
            current.callback = nil
            return ref
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
    }

    public func register(
        identifier: UInt32,
        keyCode: UInt32,
        carbonModifiers: UInt32
    ) throws -> HotkeyRegistrationHandle {
        let hotKeyID = EventHotKeyID(signature: signature, id: identifier)
        var hotKeyRef: EventHotKeyRef?

        let status = RegisterEventHotKey(
            keyCode,
            carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive),
            &hotKeyRef
        )

        if status == OSStatus(eventHotKeyExistsErr) {
            throw HotkeyBackendError.conflict(status: status)
        }
        guard status == noErr, let registeredRef = hotKeyRef else {
            throw HotkeyBackendError.osError(status: status)
        }

        return state.withLockUnchecked { current in
            let handle = HotkeyRegistrationHandle(rawID: current.nextHandleID)
            current.nextHandleID += 1
            current.hotKeyRefs[handle] = registeredRef
            return handle
        }
    }

    public func unregister(_ handle: HotkeyRegistrationHandle) {
        let ref = state.withLockUnchecked { current -> EventHotKeyRef? in
            current.hotKeyRefs.removeValue(forKey: handle)
        }
        if let ref {
            UnregisterEventHotKey(ref)
        }
    }

    fileprivate func handleCarbonEvent(_ event: EventRef?) -> OSStatus {
        guard let event else { return OSStatus(eventNotHandledErr) }

        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )

        guard status == noErr, hotKeyID.signature == signature else {
            return OSStatus(eventNotHandledErr)
        }

        let callback = state.withLock { $0.callback }
        callback?(hotKeyID.id)
        return noErr
    }
}

private func carbonHotKeyEventCallback(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData else { return OSStatus(eventNotHandledErr) }
    let backend = Unmanaged<CarbonHotkeyBackend>.fromOpaque(userData).takeUnretainedValue()
    return backend.handleCarbonEvent(event)
}
