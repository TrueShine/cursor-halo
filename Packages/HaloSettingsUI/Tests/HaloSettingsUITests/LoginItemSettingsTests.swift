import AppKit
import HaloSettings
import ServiceManagement
import Testing
@testable import HaloSettingsUI

@MainActor
struct LoginItemSettingsTests {
    private static let oldSettings = Data(#"{"schemaVersion":1,"settings":{"launchAtLogin":true}}"#.utf8)
    private static let futureSettings = Data(#"{"schemaVersion":999,"settings":{"launchAtLogin":true}}"#.utf8)

    @Test(arguments: [SMAppService.Status.notRegistered, .notFound])
    func previousOptInMigratesOnce(from status: SMAppService.Status) throws {
        let fixture = try LoginItemFixture(status: status, savedSettings: Self.oldSettings)
        let previousSettings = fixture.store.settings

        let item = fixture.makeItem()
        #expect(fixture.service.requests.isEmpty)
        item.migrateLegacyPreference(from: fixture.store)
        #expect(fixture.service.requests == [true])
        #expect(item.status == .enabled)
        #expect(fixture.store.settings == previousSettings)

        fixture.service.status = .notRegistered
        fixture.makeItem().migrateLegacyPreference(from: fixture.store)
        #expect(fixture.service.requests == [true])
        #expect(fixture.service.status == .notRegistered)
    }

    @Test(arguments: [SMAppService.Status.enabled, .requiresApproval])
    func migrationPreservesAnExistingRegistration(status: SMAppService.Status) throws {
        let fixture = try LoginItemFixture(status: status)
        try fixture.store.update { $0.launchAtLogin = true }
        let item = fixture.makeItem()
        item.migrateLegacyPreference(from: fixture.store)

        #expect(item.status == status)
        #expect(fixture.service.requests.isEmpty)

        fixture.service.status = .notRegistered
        fixture.makeItem().migrateLegacyPreference(from: fixture.store)
        #expect(fixture.service.requests.isEmpty)
    }

    @Test
    func laterChangesToTheLegacyFieldDoNotRegisterAnItem() throws {
        let fixture = try LoginItemFixture()
        fixture.makeItem().migrateLegacyPreference(from: fixture.store)
        try fixture.store.update { $0.launchAtLogin = true }
        fixture.makeItem().migrateLegacyPreference(from: fixture.store)
        #expect(fixture.service.requests.isEmpty)
    }

    @Test
    func futureSettingsArePreservedAndDoNotTriggerRegistration() throws {
        let fixture = try LoginItemFixture(savedSettings: Self.futureSettings)

        fixture.makeItem().migrateLegacyPreference(from: fixture.store)
        #expect(fixture.store.isWriteBlockedForFutureVersion)
        #expect(fixture.defaults.data(forKey: SettingsStore.defaultStorageKey) == Self.futureSettings)
        #expect(fixture.service.requests.isEmpty)
    }

    @Test(arguments: [
        #"{"launchAtLogin":true,"isMasterEnabled":false}"#,
        #"{"schemaVersion":1,"settings":{"launchAtLogin":true,"isMasterEnabled":false}}"#,
    ])
    func importedOptInDoesNotFollowAPortableCopyToApplications(json: String) throws {
        let fixture = try LoginItemFixture()
        fixture.makeItem(inApplications: false).migrateLegacyPreference(from: fixture.store)
        try fixture.store.importJSONData(Data(json.utf8))
        #expect(fixture.service.requests.isEmpty)
        #expect(!fixture.store.settings.isMasterEnabled)

        let reopened = fixture.reopenStore()
        #expect(!reopened.settings.launchAtLogin)
        fixture.makeItem().migrateLegacyPreference(from: reopened)
        #expect(fixture.service.requests.isEmpty)
    }

    @Test
    func importPreservesAnOriginalLocalOptInUntilTheFirstInstalledLaunch() throws {
        let fixture = try LoginItemFixture(savedSettings: Self.oldSettings)
        fixture.makeItem(inApplications: false).migrateLegacyPreference(from: fixture.store)
        #expect(throws: SettingsMigrationError.unsupportedFutureVersion(found: 999, supported: 1)) {
            try fixture.store.importJSONData(Self.futureSettings)
        }
        #expect(fixture.defaults.data(forKey: SettingsStore.defaultStorageKey) == Self.oldSettings)

        let imported = Data(#"{"schemaVersion":1,"settings":{"launchAtLogin":false,"isMasterEnabled":false}}"#.utf8)
        try fixture.store.importJSONData(imported)
        #expect(fixture.service.requests.isEmpty)

        let reopened = fixture.reopenStore()
        #expect(reopened.settings.launchAtLogin)
        #expect(!reopened.settings.isMasterEnabled)
        fixture.makeItem().migrateLegacyPreference(from: reopened)
        fixture.makeItem().migrateLegacyPreference(from: fixture.reopenStore())
        #expect(fixture.service.requests == [true])
    }

    @Test
    func exportingAfterUnregisterOmitsTheOldOptIn() throws {
        let original = try LoginItemFixture(savedSettings: Self.oldSettings)
        let item = original.makeItem()
        item.migrateLegacyPreference(from: original.store)
        item.setEnabled(false)
        #expect(original.service.requests == [true, false])

        let exported = try original.store.exportJSONData()
        let envelope = try #require(JSONSerialization.jsonObject(with: exported) as? [String: Any])
        let settings = try #require(envelope["settings"] as? [String: Any])
        #expect(settings["launchAtLogin"] == nil)
        #expect(original.reopenStore().settings.launchAtLogin)

        let portableCopy = try LoginItemFixture()
        portableCopy.makeItem(inApplications: false).migrateLegacyPreference(from: portableCopy.store)
        try portableCopy.store.importJSONData(exported)
        #expect(portableCopy.service.requests.isEmpty)
        portableCopy.makeItem().migrateLegacyPreference(from: portableCopy.reopenStore())
        #expect(portableCopy.service.requests.isEmpty)
    }

    @Test
    func importAndRestartAfterMigrationDoNotRemoveAnEnabledItem() throws {
        let fixture = try LoginItemFixture(savedSettings: Self.oldSettings)
        fixture.makeItem().migrateLegacyPreference(from: fixture.store)
        #expect(fixture.service.status == .enabled)

        try fixture.store.importJSONData(Data(#"{"schemaVersion":1,"settings":{"launchAtLogin":false}}"#.utf8))
        #expect(fixture.service.requests == [true])
        fixture.makeItem().migrateLegacyPreference(from: fixture.reopenStore())
        #expect(fixture.service.requests == [true])
        #expect(fixture.service.status == .enabled)
    }

    @Test
    func importThatUnlocksFutureSettingsCannotScheduleALoginItem() throws {
        let fixture = try LoginItemFixture(savedSettings: Self.futureSettings)
        fixture.makeItem(inApplications: false).migrateLegacyPreference(from: fixture.store)
        #expect(fixture.store.isWriteBlockedForFutureVersion)

        try fixture.store.importJSONData(Self.oldSettings)
        #expect(!fixture.store.isWriteBlockedForFutureVersion)
        #expect(fixture.service.requests.isEmpty)
        fixture.makeItem().migrateLegacyPreference(from: fixture.reopenStore())
        #expect(fixture.service.requests.isEmpty)
    }

    @Test
    func developmentLaunchDoesNotConsumeMigration() throws {
        let fixture = try LoginItemFixture()
        try fixture.store.update { $0.launchAtLogin = true }
        fixture.makeItem(isBundled: false).migrateLegacyPreference(from: fixture.store)
        fixture.makeItem(inApplications: false).migrateLegacyPreference(from: fixture.store)
        #expect(fixture.service.requests.isEmpty)

        fixture.makeItem().migrateLegacyPreference(from: fixture.store)
        #expect(fixture.service.requests == [true])
    }

    @Test
    func explicitUnregisterInAnotherFolderPreventsLaterMigration() throws {
        let fixture = try LoginItemFixture(status: .enabled)
        try fixture.store.update { $0.launchAtLogin = true }

        fixture.makeItem(inApplications: false).setEnabled(false)
        fixture.makeItem().migrateLegacyPreference(from: fixture.store)
        #expect(fixture.service.requests == [false])
        #expect(fixture.service.status == .notRegistered)
    }

    @Test
    func failedMigrationIsVisibleAndCanBeRetriedFromSettings() throws {
        let fixture = try LoginItemFixture()
        try fixture.store.update { $0.launchAtLogin = true }
        fixture.service.operationError = TestServiceError.denied
        let item = fixture.makeItem()

        item.migrateLegacyPreference(from: fixture.store)
        item.refresh()
        #expect(!item.isRegistered)
        #expect(item.status == .notRegistered)
        #expect(item.failure?.contains("등록하지 못했습니다") == true)

        fixture.service.operationError = nil
        let restarted = fixture.makeItem()
        restarted.migrateLegacyPreference(from: fixture.store)
        #expect(fixture.service.requests == [true])
        restarted.setEnabled(true)
        #expect(fixture.service.requests == [true, true])
        #expect(restarted.status == .enabled)
        #expect(restarted.failure == nil)
    }

    @Test
    func registrationCanRequireApprovalAndStillBeRemoved() throws {
        let fixture = try LoginItemFixture()
        fixture.service.registrationStatus = .requiresApproval
        let item = fixture.makeItem()

        item.setEnabled(false)
        item.setEnabled(true)
        item.setEnabled(true)
        #expect(item.status == .requiresApproval)
        #expect(item.statusMessage.contains("로그인 시 실행되지 않습니다"))
        #expect(item.failure == nil)

        item.setEnabled(false)
        item.setEnabled(false)
        #expect(fixture.service.requests == [true, false])
        #expect(!item.isRegistered)
    }

    @Test
    func alreadyRegisteredAndAlreadyRemovedRacesUseTheResultingStatus() throws {
        let fixture = try LoginItemFixture()
        fixture.service.operationError = TestServiceError.denied
        fixture.service.changesStatusBeforeThrowing = true
        let item = fixture.makeItem()

        item.setEnabled(true)
        #expect(item.status == .enabled)
        #expect(item.failure == nil)
        item.setEnabled(false)
        #expect(item.status == .notRegistered)
        #expect(item.failure == nil)
    }

    @Test
    func failedUnregisterPreservesTheActualStatus() throws {
        let fixture = try LoginItemFixture(status: .enabled)
        fixture.service.operationError = TestServiceError.denied
        let item = fixture.makeItem()

        item.setEnabled(false)
        #expect(item.isRegistered)
        #expect(item.failure?.contains("등록 해제하지 못했습니다") == true)

        fixture.service.status = .notRegistered
        item.refresh()
        #expect(!item.isRegistered)
        #expect(item.failure == nil)
    }

    @Test
    func registrationWithoutAStatusChangeDoesNotShowAsEnabled() throws {
        let fixture = try LoginItemFixture(status: .notFound)
        fixture.service.registrationStatus = .notFound
        let item = fixture.makeItem()

        item.setEnabled(true)
        #expect(item.status == .notFound)
        #expect(!item.isRegistered)
        #expect(item.failure?.contains("확인하지 못했습니다") == true)
    }

    @Test
    func settingsWindowRefreshesAfterMacOSChangesTheItem() throws {
        let fixture = try LoginItemFixture(status: .enabled)
        try fixture.store.update { $0.launchAtLogin = true }
        let item = fixture.makeItem()
        let window = SettingsWindowController(store: fixture.store, hotkeys: HotkeyManager(), loginItem: item)
        let becameKey = Notification(name: NSWindow.didBecomeKeyNotification)

        window.windowDidBecomeKey(becameKey)
        #expect(item.status == .enabled)
        fixture.service.status = .requiresApproval
        window.windowDidBecomeKey(becameKey)
        #expect(item.status == .requiresApproval)
        #expect(item.statusMessage.contains("로그인 시 실행되지 않습니다"))
        fixture.service.status = .notRegistered
        window.windowDidBecomeKey(becameKey)
        #expect(item.status == .notRegistered)
        #expect(fixture.service.requests.isEmpty)
    }
}

@MainActor
private final class LoginItemFixture {
    private let suite = "LoginItemSettingsTests.\(UUID())"
    let defaults: UserDefaults
    let store: SettingsStore
    let service: TestLoginItemService

    init(status: SMAppService.Status = .notRegistered, savedSettings: Data? = nil) throws {
        defaults = try #require(UserDefaults(suiteName: suite))
        if let savedSettings { defaults.set(savedSettings, forKey: SettingsStore.defaultStorageKey) }
        store = SettingsStore(userDefaults: defaults)
        service = TestLoginItemService(status: status)
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    func makeItem(isBundled: Bool = true, inApplications: Bool = true) -> LoginItemSettings {
        LoginItemSettings(service: isBundled ? service : nil, defaults: defaults, canMigrate: inApplications)
    }

    func reopenStore() -> SettingsStore {
        SettingsStore(userDefaults: defaults)
    }
}

private enum TestServiceError: Error {
    case denied
}

@MainActor
private final class TestLoginItemService: LoginItemService {
    var status: SMAppService.Status
    var registrationStatus: SMAppService.Status = .enabled
    var operationError: TestServiceError?
    var changesStatusBeforeThrowing = false
    private(set) var requests: [Bool] = []

    init(status: SMAppService.Status) {
        self.status = status
    }

    func register() throws {
        try changeRegistration(true, to: registrationStatus)
    }

    func unregister() throws {
        try changeRegistration(false, to: .notRegistered)
    }

    private func changeRegistration(_ enabled: Bool, to newStatus: SMAppService.Status) throws {
        requests.append(enabled)
        if operationError == nil || changesStatusBeforeThrowing { status = newStatus }
        if let operationError { throw operationError }
    }
}
