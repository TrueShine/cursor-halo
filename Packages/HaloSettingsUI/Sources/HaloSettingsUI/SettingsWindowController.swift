import AppKit
import HaloSettings
import SwiftUI

/// Presents the SwiftUI settings window for the app's shared settings and hotkey manager.
@MainActor
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    let model: SettingsModel
    private let appVersion: String?
    private var window: NSWindow?

    public init(store: SettingsStore, hotkeys: HotkeyManager, appVersion: String? = nil) {
        model = SettingsModel(store: store, hotkeys: hotkeys)
        self.appVersion = appVersion
    }

    public func show() {
        let window = window ?? makeWindow()
        self.window = window

        model.refreshHotkeys()
        NSApp.activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func makeWindow(selectedTab: SettingsView.Tab = .general) -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsView(
            model: model, appVersion: appVersion, selectedTab: selectedTab
        ))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Cursor Halo 설정"
        window.delegate = self
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 700, height: 460)
        window.setContentSize(NSSize(width: 760, height: 530))
        window.center()
        return window
    }

    public func windowWillClose(_ notification: Notification) {
        model.discardSliderEdits()
    }
}
