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

/// Main-actor abstraction over OS-level global hotkey registration so `HotkeyManager` can use
/// Carbon in production and deterministic mocks in unit tests.
@MainActor
public protocol HotkeyBackend: AnyObject, Sendable {
    func installEventHandler(_ onHotKeyPressed: @escaping @MainActor (UInt32) -> Void) throws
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
/// Uses Carbon's `RegisterEventHotKey` / `InstallEventHandler` on `@MainActor` (`GetApplicationEventTarget()`),
/// which works globally without requiring macOS Accessibility or Input Monitoring permissions.
@MainActor
public final class CarbonHotkeyBackend: HotkeyBackend {
    /// Four-character signature `'CHLO'` (Cursor Halo).
    public static let defaultSignature: OSType = 0x4348_4C4F

    private struct CarbonCleanupPayload: @unchecked Sendable {
        var hotKeyRefs: [EventHotKeyRef]
        var eventHandlerRef: EventHandlerRef?

        func releaseAll() {
            for ref in hotKeyRefs {
                UnregisterEventHotKey(ref)
            }
            if let eventHandlerRef {
                RemoveEventHandler(eventHandlerRef)
            }
        }
    }

    private struct Storage: @unchecked Sendable {
        var eventHandlerRef: EventHandlerRef?
        var hotKeyRefs: [HotkeyRegistrationHandle: EventHotKeyRef] = [:]
    }

    private let signature: OSType
    private let storage = OSAllocatedUnfairLock(initialState: Storage())
    private var callback: (@MainActor (UInt32) -> Void)?
    private var nextHandleID: UInt64 = 1

    public init(signature: OSType = CarbonHotkeyBackend.defaultSignature) {
        self.signature = signature
    }

    deinit {
        let payload = storage.withLockUnchecked { current -> CarbonCleanupPayload in
            let refs = Array(current.hotKeyRefs.values)
            current.hotKeyRefs.removeAll()
            let handler = current.eventHandlerRef
            current.eventHandlerRef = nil
            return CarbonCleanupPayload(hotKeyRefs: refs, eventHandlerRef: handler)
        }
        guard !payload.hotKeyRefs.isEmpty || payload.eventHandlerRef != nil else { return }
        if Thread.isMainThread {
            payload.releaseAll()
        } else {
            DispatchQueue.main.async {
                payload.releaseAll()
            }
        }
    }

    public func installEventHandler(_ onHotKeyPressed: @escaping @MainActor (UInt32) -> Void) throws {
        callback = onHotKeyPressed

        let alreadyInstalled = storage.withLockUnchecked { $0.eventHandlerRef != nil }
        guard !alreadyInstalled else { return }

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
            callback = nil
            throw HotkeyBackendError.osError(status: status)
        }

        storage.withLockUnchecked { current in
            current.eventHandlerRef = installedRef
        }
    }

    public func removeEventHandler() {
        callback = nil
        let handlerRef = storage.withLockUnchecked { current -> EventHandlerRef? in
            let ref = current.eventHandlerRef
            current.eventHandlerRef = nil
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

        let handle = HotkeyRegistrationHandle(rawID: nextHandleID)
        nextHandleID += 1
        storage.withLockUnchecked { current in
            current.hotKeyRefs[handle] = registeredRef
        }
        return handle
    }

    public func unregister(_ handle: HotkeyRegistrationHandle) {
        let ref = storage.withLockUnchecked { current -> EventHotKeyRef? in
            current.hotKeyRefs.removeValue(forKey: handle)
        }
        if let ref {
            UnregisterEventHotKey(ref)
        }
    }

    fileprivate func handleCarbonHotKey(signature incomingSignature: OSType, identifier: UInt32) -> OSStatus {
        guard incomingSignature == signature else {
            return OSStatus(eventNotHandledErr)
        }
        callback?(identifier)
        return noErr
    }
}

private func carbonHotKeyEventCallback(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }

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
    guard status == noErr else { return OSStatus(eventNotHandledErr) }

    let incomingSignature = hotKeyID.signature
    let identifier = hotKeyID.id
    let backend = Unmanaged<CarbonHotkeyBackend>.fromOpaque(userData).takeUnretainedValue()
    return MainActor.assumeIsolated {
        backend.handleCarbonHotKey(signature: incomingSignature, identifier: identifier)
    }
}
