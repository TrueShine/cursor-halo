import Carbon.HIToolbox
import Foundation
import os
import Testing
@testable import HaloSettings

private final class MockHotkeyBackend: HotkeyBackend, @unchecked Sendable {
    struct Entry: Equatable {
        let identifier: UInt32
        let keyCode: UInt32
        let carbonModifiers: UInt32
    }

    private struct State {
        var callback: (@Sendable (UInt32) -> Void)?
        var nextHandleID: UInt64 = 1
        var entries: [HotkeyRegistrationHandle: Entry] = [:]
        var blockedCombos: Set<String> = []
        var failInstallWithStatus: OSStatus?
        var failRegisterWithStatus: OSStatus?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func blockCombo(keyCode: UInt32, carbonModifiers: UInt32) {
        state.withLock { _ = $0.blockedCombos.insert("\(keyCode):\(carbonModifiers)") }
    }

    func setInstallFailure(_ status: OSStatus?) {
        state.withLock { $0.failInstallWithStatus = status }
    }

    func setRegisterFailure(_ status: OSStatus?) {
        state.withLock { $0.failRegisterWithStatus = status }
    }

    func simulateHotKeyPress(identifier: UInt32) {
        let callback = state.withLock { $0.callback }
        callback?(identifier)
    }

    var activeRegistrationCount: Int {
        state.withLock { $0.entries.count }
    }

    func installEventHandler(_ onHotKeyPressed: @escaping @Sendable (UInt32) -> Void) throws {
        try state.withLock { current in
            if let status = current.failInstallWithStatus {
                throw HotkeyBackendError.osError(status: status)
            }
            current.callback = onHotKeyPressed
        }
    }

    func removeEventHandler() {
        state.withLock { $0.callback = nil }
    }

    func register(
        identifier: UInt32,
        keyCode: UInt32,
        carbonModifiers: UInt32
    ) throws -> HotkeyRegistrationHandle {
        try state.withLock { current in
            if let status = current.failRegisterWithStatus {
                throw HotkeyBackendError.osError(status: status)
            }
            let key = "\(keyCode):\(carbonModifiers)"
            if current.blockedCombos.contains(key) {
                throw HotkeyBackendError.conflict(status: OSStatus(eventHotKeyExistsErr))
            }
            if current.entries.values.contains(where: { $0.keyCode == keyCode && $0.carbonModifiers == carbonModifiers }) {
                throw HotkeyBackendError.conflict(status: OSStatus(eventHotKeyExistsErr))
            }
            let handle = HotkeyRegistrationHandle(rawID: current.nextHandleID)
            current.nextHandleID += 1
            current.entries[handle] = Entry(
                identifier: identifier,
                keyCode: keyCode,
                carbonModifiers: carbonModifiers
            )
            return handle
        }
    }

    func unregister(_ handle: HotkeyRegistrationHandle) {
        state.withLock { _ = $0.entries.removeValue(forKey: handle) }
    }
}

@Suite("HotkeyManager Tests")
struct HotkeyManagerTests {
    @Test("Registers all default shortcuts from docs/PLAN.md and dispatches events")
    func registersDefaultsAndDispatches() {
        let backend = MockHotkeyBackend()
        let manager = HotkeyManager(backend: backend)

        let triggered = OSAllocatedUnfairLock(initialState: [HotkeyAction]())
        manager.onTrigger = { action in
            triggered.withLock { $0.append(action) }
        }

        let errors = manager.registerDefaults()
        #expect(errors.isEmpty)
        #expect(backend.activeRegistrationCount == HotkeyAction.allCases.count)
        #expect(manager.registeredBindings == .default)

        backend.simulateHotKeyPress(identifier: HotkeyAction.toggleSpotlight.carbonIdentifier)
        backend.simulateHotKeyPress(identifier: HotkeyAction.presetPresentation.carbonIdentifier)

        #expect(triggered.withLock { $0 } == [.toggleSpotlight, .presetPresentation])

        manager.unregister(.toggleSpotlight)
        backend.simulateHotKeyPress(identifier: HotkeyAction.toggleSpotlight.carbonIdentifier)
        #expect(triggered.withLock { $0 } == [.toggleSpotlight, .presetPresentation])

        manager.unregisterAll()
        #expect(backend.activeRegistrationCount == 0)
    }

    @Test("Detects internal duplicate shortcut conflicts")
    func detectsInternalDuplicateConflict() throws {
        let backend = MockHotkeyBackend()
        let manager = HotkeyManager(backend: backend)

        let shortcut = HotkeyAction.toggleMaster.defaultShortcut
        try manager.register(shortcut, for: .toggleMaster)

        #expect(throws: HotkeyError.duplicateShortcut(
            action: .toggleHighlight,
            conflictingAction: .toggleMaster,
            shortcut: shortcut
        )) {
            try manager.register(shortcut, for: .toggleHighlight)
        }
    }

    @Test("Returns systemConflict error and restores previous shortcut when replacing fails")
    func detectsSystemConflictAndRestoresPrevious() throws {
        let backend = MockHotkeyBackend()
        let manager = HotkeyManager(backend: backend)

        let original = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: [.control, .option])
        let blocked = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_S), modifiers: [.control, .option])
        backend.blockCombo(keyCode: blocked.keyCode, carbonModifiers: blocked.modifiers.carbonFlags)

        try manager.register(original, for: .toggleMaster)

        #expect(throws: HotkeyError.systemConflict(
            action: .toggleMaster,
            shortcut: blocked,
            status: OSStatus(eventHotKeyExistsErr)
        )) {
            try manager.register(blocked, for: .toggleMaster)
        }

        // Previous shortcut was restored automatically.
        #expect(manager.registeredShortcut(for: .toggleMaster) == original)
        #expect(backend.activeRegistrationCount == 1)
    }

    @Test("apply(bindings:) swaps shortcuts cleanly and isolates per-action conflicts")
    func applySwapsAndIsolatesConflicts() {
        let backend = MockHotkeyBackend()
        let manager = HotkeyManager(backend: backend)

        _ = manager.registerDefaults()

        // Swap toggleMaster and toggleHighlight, remove toggleTrail, and block toggleSpotlight.
        var updated = HotkeyBindings.default
        updated[.toggleMaster] = HotkeyAction.toggleHighlight.defaultShortcut
        updated[.toggleHighlight] = HotkeyAction.toggleMaster.defaultShortcut
        updated[.toggleTrail] = nil

        let blockedShortcut = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_Z), modifiers: [.control, .option])
        backend.blockCombo(keyCode: blockedShortcut.keyCode, carbonModifiers: blockedShortcut.modifiers.carbonFlags)
        updated[.toggleSpotlight] = blockedShortcut

        let errors = manager.apply(bindings: updated)
        #expect(errors.count == 1)
        #expect(errors[.toggleSpotlight] == .systemConflict(
            action: .toggleSpotlight,
            shortcut: blockedShortcut,
            status: OSStatus(eventHotKeyExistsErr)
        ))
        #expect(manager.registeredShortcut(for: .toggleMaster) == HotkeyAction.toggleHighlight.defaultShortcut)
        #expect(manager.registeredShortcut(for: .toggleHighlight) == HotkeyAction.toggleMaster.defaultShortcut)
        #expect(manager.registeredShortcut(for: .toggleTrail) == nil)
    }

    @Test("apply(bindings:) reports duplicate shortcut within the same bindings map")
    func applyReportsDuplicateWithinBindings() {
        let backend = MockHotkeyBackend()
        let manager = HotkeyManager(backend: backend)

        let shared = HotkeyAction.toggleMaster.defaultShortcut
        var bindings = HotkeyBindings()
        bindings[.toggleMaster] = shared
        bindings[.toggleHighlight] = shared

        let errors = manager.apply(bindings: bindings)
        #expect(errors.count == 1)
        #expect(errors[.toggleHighlight] == .duplicateShortcut(
            action: .toggleHighlight,
            conflictingAction: .toggleMaster,
            shortcut: shared
        ))
        #expect(manager.registeredShortcut(for: .toggleMaster) == shared)
        #expect(manager.registeredShortcut(for: .toggleHighlight) == nil)
    }

    @Test("Requires at least one modifier for non-function keys, but allows unmodified function keys")
    func validatesModifierRequirement() throws {
        let backend = MockHotkeyBackend()
        let manager = HotkeyManager(backend: backend)

        let bareA = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: [])
        #expect(throws: HotkeyError.modifierRequired(action: .toggleMaster, shortcut: bareA)) {
            try manager.register(bareA, for: .toggleMaster)
        }

        let bareF5 = HotkeyShortcut(keyCode: UInt32(kVK_F5), modifiers: [])
        try manager.register(bareF5, for: .toggleMaster)
        #expect(manager.registeredShortcut(for: .toggleMaster) == bareF5)
    }

    @Test("Surfaces event handler installation failure")
    func surfacesEventHandlerInstallFailure() {
        let backend = MockHotkeyBackend()
        backend.setInstallFailure(-50)
        let manager = HotkeyManager(backend: backend)

        #expect(throws: HotkeyError.eventHandlerInstallFailed(status: -50)) {
            try manager.register(HotkeyAction.toggleMaster.defaultShortcut, for: .toggleMaster)
        }
    }

    @Test("Real CarbonHotkeyBackend registers, detects exclusive conflict, and unregisters cleanly")
    func realCarbonBackendRegisterConflictAndUnregister() throws {
        let shortcut = HotkeyShortcut(
            keyCode: UInt32(kVK_F19),
            modifiers: [.control, .option, .shift, .command]
        )

        let manager1 = HotkeyManager(backend: CarbonHotkeyBackend(signature: 0x4348_5431))
        let manager2 = HotkeyManager(backend: CarbonHotkeyBackend(signature: 0x4348_5432))
        defer {
            manager1.unregisterAll()
            manager2.unregisterAll()
        }

        try manager1.register(shortcut, for: .toggleMaster)
        #expect(manager1.registeredShortcut(for: .toggleMaster) == shortcut)

        // Second Carbon registration for the same exclusive shortcut must fail with systemConflict.
        #expect(throws: HotkeyError.systemConflict(
            action: .toggleMaster,
            shortcut: shortcut,
            status: OSStatus(eventHotKeyExistsErr)
        )) {
            try manager2.register(shortcut, for: .toggleMaster)
        }

        // After unregistering from manager1, manager2 can now claim it cleanly.
        manager1.unregister(.toggleMaster)
        try manager2.register(shortcut, for: .toggleMaster)
        #expect(manager2.registeredShortcut(for: .toggleMaster) == shortcut)
    }
}
