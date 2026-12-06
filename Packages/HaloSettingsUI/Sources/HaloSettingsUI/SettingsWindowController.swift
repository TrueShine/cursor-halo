import AppKit
import HaloSettings
import SwiftUI

/// Presents the SwiftUI settings window for the app's shared settings and hotkey manager.
@MainActor
public final class SettingsWindowController {
    private let model: SettingsModel
    private let appVersion: String?
    private var window: NSWindow?

    public init(store: SettingsStore, hotkeys: HotkeyManager, appVersion: String? = nil) {
        model = SettingsModel(store: store, hotkeys: hotkeys)
        self.appVersion = appVersion
    }

    public func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model, appVersion: appVersion))
            let settingsWindow = NSWindow(contentViewController: hosting)
            settingsWindow.title = "Cursor Halo 설정"
            settingsWindow.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            settingsWindow.isReleasedWhenClosed = false
            settingsWindow.contentMinSize = NSSize(width: 700, height: 460)
            settingsWindow.setContentSize(NSSize(width: 760, height: 530))
            settingsWindow.center()
            window = settingsWindow
        }

        model.refreshHotkeys()
        NSApp.activate()
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }
}
