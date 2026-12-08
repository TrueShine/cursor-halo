import Foundation
import HaloSettings
import Observation
import ServiceManagement

@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

/// Device-local registration for the Cursor Halo app bundle.
@MainActor
@Observable
public final class LoginItemSettings {
    private static let migrationKey = "com.trueshine.cursorhalo.didMigrateLoginItem"
    private let service: (any LoginItemService)?
    private let defaults: UserDefaults
    private let canMigrate: Bool

    private(set) var status: SMAppService.Status?
    private(set) var failure: String?

    public convenience init() {
        let bundle = Bundle.main
        let url = bundle.bundleURL.resolvingSymlinksInPath()
        let isUsableBundle =
            url.pathExtension == "app"
            && (bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String) == "APPL"
            && !url.pathComponents.contains("AppTranslocation")
        let applications = FileManager.default.urls(
            for: .applicationDirectory, in: [.localDomainMask, .userDomainMask]
        )
        self.init(
            service: isUsableBundle ? SMAppService.mainApp : nil,
            defaults: .standard,
            canMigrate: applications.contains { url.path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }
        )
    }

    init(service: (any LoginItemService)?, defaults: UserDefaults, canMigrate: Bool) {
        self.service = service
        self.defaults = defaults
        self.canMigrate = canMigrate
    }

    public func migrateLegacyPreference(from store: SettingsStore) {
        guard service != nil, canMigrate, !defaults.bool(forKey: Self.migrationKey) else { return }
        // Consume the legacy preference before the call. A failed or interrupted attempt must
        // not cause a later startup to register an item the user has since removed.
        defaults.set(true, forKey: Self.migrationKey)
        guard !store.isWriteBlockedForFutureVersion, store.settings.launchAtLogin else { return }
        refresh()
        // mainApp can report .notFound when there is no item to look up.
        guard status == .notRegistered || status == .notFound else { return }
        setEnabled(true)
    }

    var canChange: Bool { service != nil }
    var isRegistered: Bool { status == .enabled || status == .requiresApproval }

    var statusMessage: String {
        switch status {
        case .enabled: "macOS에 등록되어 로그인 시 실행됩니다."
        case .requiresApproval: "승인이 필요합니다. 시스템 설정에서 허용할 때까지 로그인 시 실행되지 않습니다."
        case .notRegistered: "macOS에 등록되어 있지 않습니다."
        case .notFound: "macOS에서 로그인 항목을 찾을 수 없습니다."
        case nil: "CursorHalo.app을 응용 프로그램 폴더로 옮긴 뒤 다시 여세요."
        @unknown default: "macOS 로그인 항목의 상태를 확인할 수 없습니다."
        }
    }

    func refresh() {
        let current = service?.status
        if current != status { failure = nil }
        status = current
    }

    func setEnabled(_ enabled: Bool) {
        guard let service else { return }
        // An explicit toggle also takes precedence over legacy settings for portable copies.
        if !defaults.bool(forKey: Self.migrationKey) {
            defaults.set(true, forKey: Self.migrationKey)
        }
        refresh()
        failure = nil
        guard isRegistered != enabled else { return }
        let operation = enabled ? "등록" : "등록 해제"
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            refresh()
            if isRegistered != enabled {
                failure = "로그인 항목을 \(operation)하지 못했습니다. \(error.localizedDescription)"
            }
            return
        }
        refresh()
        if isRegistered != enabled {
            failure = "macOS에서 로그인 항목 \(operation)을 확인하지 못했습니다. 다시 시도해 주세요."
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
