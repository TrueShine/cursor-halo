import Carbon.HIToolbox
import Foundation
import Testing
@testable import HaloSettings

@MainActor
private final class MockHotkeyBackend: HotkeyBackend {
    struct Entry: Equatable {
        let identifier: UInt32
        let keyCode: UInt32
        let carbonModifiers: UInt32
    }

    private var callback: (@MainActor (UInt32) -> Void)?
    private var nextHandleID: UInt64 = 1
    private var entries: [HotkeyRegistrationHandle: Entry] = [:]
    private var blockedCombos: Set<String> = []
    private var failInstallWithStatus: OSStatus?
    private var failRegisterWithStatus: OSStatus?

    func blockCombo(keyCode: UInt32, carbonModifiers: UInt32) {
        blockedCombos.insert("\(keyCode):\(carbonModifiers)")
    }

    func setInstallFailure(_ status: OSStatus?) {
        failInstallWithStatus = status
    }

    func setRegisterFailure(_ status: OSStatus?) {
        failRegisterWithStatus = status
    }

    func simulateHotKeyPress(identifier: UInt32) {
        callback?(identifier)
    }

    var activeRegistrationCount: Int {
        entries.count
    }

    func installEventHandler(_ onHotKeyPressed: @escaping @MainActor (UInt32) -> Void) throws {
        if let status = failInstallWithStatus {
            throw HotkeyBackendError.osError(status: status)
        }
        callback = onHotKeyPressed
    }

    func removeEventHandler() {
        callback = nil
    }

    func register(
        identifier: UInt32,
        keyCode: UInt32,
        carbonModifiers: UInt32
    ) throws -> HotkeyRegistrationHandle {
        if let status = failRegisterWithStatus {
            throw HotkeyBackendError.osError(status: status)
        }
        let key = "\(keyCode):\(carbonModifiers)"
        if blockedCombos.contains(key) {
            throw HotkeyBackendError.conflict(status: OSStatus(eventHotKeyExistsErr))
        }
        if entries.values.contains(where: { $0.keyCode == keyCode && $0.carbonModifiers == carbonModifiers }) {
            throw HotkeyBackendError.conflict(status: OSStatus(eventHotKeyExistsErr))
        }
        let handle = HotkeyRegistrationHandle(rawID: nextHandleID)
        nextHandleID += 1
        entries[handle] = Entry(
            identifier: identifier,
            keyCode: keyCode,
            carbonModifiers: carbonModifiers
        )
        return handle
    }

    func unregister(_ handle: HotkeyRegistrationHandle) {
        entries.removeValue(forKey: handle)
    }
}

@Suite("HotkeyManager Tests")
@MainActor
struct HotkeyManagerTests {
    @Test("Registers all default shortcuts from docs/PLAN.md and dispatches events")
    func registersDefaultsAndDispatches() {
        let backend = MockHotkeyBackend()
        let manager = HotkeyManager(backend: backend)

        var triggered: [HotkeyAction] = []
        manager.onTrigger = { action in
            triggered.append(action)
        }

        let errors = manager.registerDefaults()
        #expect(errors.isEmpty)
        #expect(backend.activeRegistrationCount == HotkeyAction.allCases.count)
        #expect(manager.registeredBindings == .default)

        backend.simulateHotKeyPress(identifier: HotkeyAction.toggleSpotlight.carbonIdentifier)
        backend.simulateHotKeyPress(identifier: HotkeyAction.presetPresentation.carbonIdentifier)

        #expect(triggered == [.toggleSpotlight, .presetPresentation])

        manager.unregister(.toggleSpotlight)
        backend.simulateHotKeyPress(identifier: HotkeyAction.toggleSpotlight.carbonIdentifier)
        #expect(triggered == [.toggleSpotlight, .presetPresentation])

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

    @Test("apply(bindings:) swaps shortcuts cleanly, isolates per-action conflicts, and preserves failed action's previous shortcut")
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
        // toggleSpotlight keeps its previous working default shortcut!
        #expect(manager.registeredShortcut(for: .toggleSpotlight) == HotkeyAction.toggleSpotlight.defaultShortcut)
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

    @Test("Requires primary modifier (⌃/⌥/⌘) for non-function keys, but allows unmodified or Shift+function keys")
    func validatesModifierRequirement() throws {
        let backend = MockHotkeyBackend()
        let manager = HotkeyManager(backend: backend)

        let bareA = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: [])
        #expect(throws: HotkeyError.modifierRequired(action: .toggleMaster, shortcut: bareA)) {
            try manager.register(bareA, for: .toggleMaster)
        }

        let shiftA = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: [.shift])
        #expect(throws: HotkeyError.modifierRequired(action: .toggleMaster, shortcut: shiftA)) {
            try manager.register(shiftA, for: .toggleMaster)
        }

        let ctrlShiftA = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: [.control, .shift])
        try manager.register(ctrlShiftA, for: .toggleMaster)
        #expect(manager.registeredShortcut(for: .toggleMaster) == ctrlShiftA)

        let bareF5 = HotkeyShortcut(keyCode: UInt32(kVK_F5), modifiers: [])
        try manager.register(bareF5, for: .toggleHighlight)
        #expect(manager.registeredShortcut(for: .toggleHighlight) == bareF5)

        let shiftF5 = HotkeyShortcut(keyCode: UInt32(kVK_F5), modifiers: [.shift])
        try manager.register(shiftF5, for: .toggleSpotlight)
        #expect(manager.registeredShortcut(for: .toggleSpotlight) == shiftF5)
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
