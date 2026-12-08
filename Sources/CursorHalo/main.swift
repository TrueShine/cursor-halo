// Cursor Halo — 메뉴바 앱 본체.
// SettingsStore 가 단일 진실 원천: 메뉴·단축키는 스토어만 바꾸고, 화면 반영은 스토어 관찰자(apply)가 한다.
import AppKit
import HaloCore
import HaloEffects
import HaloSettings
import HaloSettingsUI

/// 화면 하나를 덮는 투명 창. 입력은 전부 아래 앱으로 통과. 그리기는 HaloEffects 렌더러가 레이어에 한다.
final class OverlayWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // sharingType 은 기본값(.readOnly) 그대로 둔다 — .none 이면 화면 공유·캡처에서 빠진다.

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer!.contentsScale = screen.backingScaleFactor
        contentView = view
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = SettingsStore()
    lazy var hotkeys = HotkeyManager(backend: GatedHotkeyBackend(CarbonHotkeyBackend()) { [store] in !store.isSuspended })
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var observation: SettingsObservationToken?
    var windows: [OverlayWindow] = []
    var effects: OverlayEffects?
    var monitors: [Any] = []
    var hotkeyErrors: [HotkeyAction: HotkeyError] = [:]
    private var lastRequestedHotkeys: HotkeyBindings?
    private lazy var loginItem = LoginItemSettings()
    lazy var settingsWindow = SettingsWindowController(
        store: store,
        hotkeys: hotkeys,
        appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        loginItem: loginItem
    )
    var shownTarget: DisplayTargetMode?
    /// 화면 갱신은 표시 프레임 간격에 한 번 한다. 간격 안의 선형 트레일 샘플은 따로 보관한다.
    /// 상시 타이머·디스플레이 링크는 두지 않는다.
    var frameInterval: CFTimeInterval = 1.0 / 60
    var lastMoveAt: CFTimeInterval = 0
    var pendingMove: CGPoint?
    private var pendingLineAt: TimeInterval?
    private var moveFlush: (deadline: TimeInterval, item: DispatchWorkItem)?

    func applicationDidFinishLaunching(_ note: Notification) {
        loginItem.migrateLegacyPreference(from: store)
        statusItem.button?.image = NSImage(systemSymbolName: "circle.circle", accessibilityDescription: "Cursor Halo")
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu

        hotkeys.onTrigger = { [weak self] action in self?.perform(action) }
        // 메인에서 확정한 설정은 같은 틱에 반영한다.
        observation = store.addObserver { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.apply() }
            } else {
                DispatchQueue.main.async { self?.apply() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            // 모니터 연결·해제: 선택한 모니터가 돌아오거나 사라질 수 있으니 처음부터 다시 맞춘다.
            MainActor.assumeIsolated { self?.stop(); self?.apply() }
        }
        apply()
    }

    func applicationWillTerminate(_ note: Notification) {
        try? store.flushPendingChanges()
    }

    /// 스토어의 현재 설정을 화면·단축키에 맞춘다. 몇 번 불려도 결과가 같다.
    func apply() {
        let settings = store.settings
        let suspended = store.isSuspended
        let requested = suspended ? HotkeyBindings() : settings.hotkeys
        if requested != lastRequestedHotkeys {
            lastRequestedHotkeys = requested
            hotkeyErrors = hotkeys.sync(requested)
        }
        guard !suspended, settings.showsEffects else {
            if effects != nil || !monitors.isEmpty { stop() }
            return
        }
        if monitors.isEmpty || settings.displayTarget != shownTarget {
            guard !targetScreens().isEmpty else { return stop() }
        }
        if monitors.isEmpty {
            start()
        } else if settings.displayTarget != shownTarget {
            rebuildWindows()
        } else {
            effects?.apply(settings.effects)
            if pendingLineAt != nil, effects?.isLineMovementEnabled != true {
                pendingLineAt = nil
                scheduleMoveFlush()
            }
        }
    }

    func perform(_ action: HotkeyAction) {
        // 미래 버전 설정 보호 중이면 쓰기가 막혀 throw — 메뉴에 이미 안내가 떠 있다.
        try? store.perform(action)
    }

    // MARK: 오버레이·마우스

    func start() {
        rebuildWindows()
        // 마우스 이벤트만 받는 전역 모니터 — 키 입력을 쓰지 않으므로 손쉬운 사용 권한이 필요 없다.
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .rightMouseDown,
        ]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
            },
            // 전역 모니터는 이 앱(메뉴바 아이콘 등)으로 가는 이벤트를 못 보므로 로컬 모니터를 함께 둔다.
            NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
                return event
            },
        ].compactMap { $0 }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        tearDownWindows()
    }

    func tearDownWindows() {
        pendingMove = nil
        pendingLineAt = nil
        cancelMoveFlush()
        effects?.detach()
        effects = nil
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }

    func rebuildWindows() {
        tearDownWindows()
        windows = targetScreens().map { OverlayWindow(screen: $0) }
        shownTarget = store.settings.displayTarget
        effects = OverlayEffects(frames: windows.map(\.frame), layers: windows.map { $0.contentView!.layer! },
                                 settings: store.settings.effects)
        windows.forEach { $0.orderFrontRegardless() }
        // 가장 빠른 화면 기준. 입력 타이밍 흔들림으로 제때 온 이동까지 미루지 않게 20 % 여유를 둔다.
        let fps = windows.compactMap { $0.screen?.maximumFramesPerSecond }.max() ?? 60
        frameInterval = 0.8 / Double(max(fps, 1))
        handle(nil)
    }

    func applyMove(_ global: CGPoint) {
        cancelMoveFlush()
        pendingMove = nil
        lastMoveAt = ProcessInfo.processInfo.systemUptime
        pendingLineAt = effects?.renderMovement(to: global, time: CACurrentMediaTime(), lineTime: lastMoveAt)
        scheduleMoveFlush()
    }

    private func cancelMoveFlush() {
        moveFlush?.item.cancel()
        moveFlush = nil
    }

    private func scheduleMoveFlush() {
        let nextFrame = lastMoveAt + frameInterval
        let deadline = pendingMove != nil ? nextFrame : pendingLineAt.map { max(nextFrame, $0) }
        guard deadline != moveFlush?.deadline else { return }
        cancelMoveFlush()
        guard let deadline else { return }
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.flushMove() }
        }
        moveFlush = (deadline, item)
        let delay = max(0, deadline - ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func flushMove() {
        moveFlush = nil
        if let pendingMove { return applyMove(pendingMove) }
        // A still-pending endpoint gets one frame even when no more move events arrive.
        guard let pendingLineAt else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now >= pendingLineAt {
            self.pendingLineAt = effects?.renderLineMovement(at: now)
        }
        scheduleMoveFlush()
    }

    /// 위치는 이벤트 자체에서 읽는다 (콜백 시점의 커서 위치가 아니라 클릭이 일어난 곳).
    /// 전역 모니터 이벤트는 window 가 nil 이라 locationInWindow 가 곧 전역 AppKit 좌표다.
    func handle(_ event: NSEvent?) {
        guard let effects else { return }
        let input = event.map(OverlayMouseEvent.init)
        let global = input?.globalLocation ?? NSEvent.mouseLocation
        let button = input?.clickButton
        switch button {
        case .some: break
        case nil where event == nil:
            effects.clearLineCursor(at: ProcessInfo.processInfo.systemUptime)
        default:
            if let event { effects.recordLineMovement(to: global, time: event.timestamp) }
            let nextFrame = lastMoveAt + frameInterval
            guard nextFrame > ProcessInfo.processInfo.systemUptime else { return applyMove(global) }
            // 다른 효과에 쓸 최신 좌표를 남기고 간격이 끝날 때 한 번 반영.
            pendingMove = global
            scheduleMoveFlush()
            return
        }
        // 클릭(과 시작·메뉴 닫힘 같은 위치 맞춤)은 기다리지 않고 바로 반영한다. 대기 중 이동은 버린다.
        applyMove(global)
        if let button { effects.click(button, at: global) }
    }

    // MARK: 메뉴 — 열 때마다 스토어에서 다시 그린다.

    func menuNeedsUpdate(_ menu: NSMenu) {
        // 메뉴를 열 때마다 실패한 단축키를 다시 등록해 본다 (다른 앱이 키를 놓았을 수 있다).
        hotkeyErrors = hotkeys.sync(store.requestedHotkeys)
        let s = store.settings
        let blocked = store.isWriteBlockedForFutureVersion
        menu.removeAllItems()

        if blocked {
            for line in ["⚠︎ 더 최신 버전에서 저장된 설정이 있어", "   변경 내용이 저장되지 않습니다. 앱을 업데이트하세요."] {
                menu.addItem(withTitle: line, action: nil, keyEquivalent: "").isEnabled = false
            }
            menu.addItem(.separator())
        } else if s.isMasterEnabled, targetScreens().isEmpty {
            for line in ["⚠︎ 선택한 대상 모니터가 연결돼 있지 않아", "   효과를 표시하지 않습니다. 설정 > 일반에서 바꾸세요."] {
                menu.addItem(withTitle: line, action: nil, keyEquivalent: "").isEnabled = false
            }
            menu.addItem(.separator())
        }

        func add(_ title: String, on: Bool, hotkey: HotkeyAction?, _ run: @escaping () -> Void) {
            let item = ClosureMenuItem(title: title, run: run)
            item.state = on ? .on : .off
            item.isEnabled = !blocked
            if let hotkey, hotkeyErrors[hotkey] == nil, let shortcut = s.hotkeys[hotkey] {
                item.showShortcut(shortcut)
            }
            menu.addItem(item)
        }

        add("전체 켜기", on: s.isMasterEnabled, hotkey: .toggleMaster) { [weak self] in self?.perform(.toggleMaster) }
        menu.addItem(.separator())
        add("하이라이트", on: s.effects.highlight.isEnabled, hotkey: .toggleHighlight) { [weak self] in
            self?.perform(.toggleHighlight)
        }
        add("클릭 물결", on: s.effects.clickRipple.isEnabled, hotkey: nil) { [weak self] in
            _ = try? self?.store.update { $0.effects.clickRipple.isEnabled.toggle() }
        }
        add("스포트라이트", on: s.effects.spotlight.isEnabled, hotkey: .toggleSpotlight) { [weak self] in
            self?.perform(.toggleSpotlight)
        }
        add("트레일", on: s.effects.trail.isEnabled, hotkey: .toggleTrail) { [weak self] in self?.perform(.toggleTrail) }
        menu.addItem(.separator())

        let presetMenu = NSMenu()
        presetMenu.autoenablesItems = false
        for preset in s.presets {
            let item = ClosureMenuItem(title: preset.name) { [weak self] in _ = try? self?.store.applyPreset(id: preset.id) }
            item.state = preset.id == s.activePresetID ? (s.isActivePresetModified ? .mixed : .on) : .off
            item.isEnabled = !blocked
            if let action = HotkeyAction.allCases.first(where: { $0.preset?.rawValue == preset.id }),
               hotkeyErrors[action] == nil, let shortcut = s.hotkeys[action] {
                item.showShortcut(shortcut)
            }
            presetMenu.addItem(item)
        }
        let presetRoot = NSMenuItem(title: "프리셋", action: nil, keyEquivalent: "")
        presetRoot.submenu = presetMenu
        menu.addItem(presetRoot)

        if !hotkeyErrors.isEmpty {
            menu.addItem(.separator())
            for action in HotkeyAction.allCases where hotkeyErrors[action] != nil {
                let key = s.hotkeys[action]?.displayString ?? ""
                menu.addItem(withTitle: "단축키 등록 실패: \(key) \(action.displayName)", action: nil,
                             keyEquivalent: "").isEnabled = false
            }
        }

        menu.addItem(.separator())
        // 미래 버전 보호 중에도 연다 — 설정 창에서 초기화·가져오기로 보호를 풀 수 있다.
        let settingsItem = ClosureMenuItem(title: "설정…") { [weak self] in self?.showSettings() }
        settingsItem.keyEquivalent = ","
        menu.addItem(settingsItem)
        let quit = NSMenuItem(title: "종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    func showSettings() {
        // 미래 버전 보호 중이면 창이 단축키 등록을 시도해도 GatedHotkeyBackend 가 거절한다.
        settingsWindow.show()
    }

    /// 저장된 대상 모니터 가운데 지금 연결된 화면.
    func targetScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        let ids = screens.map { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0 }
        return store.settings.displayTarget.screenIndexes(connected: ids).map { screens[$0] }
    }

    // 메뉴가 열려 있는 동안은 메뉴가 이벤트를 직접 추적하므로, 닫힐 때 커서 위치를 다시 맞춘다.
    func menuDidClose(_ menu: NSMenu) { handle(nil) }
}

/// target/action 대신 클로저를 붙이는 메뉴 항목.
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { run() }

    /// 전역 단축키를 메뉴 오른쪽에 표시만 한다. 글자 하나로 표현되는 키(A–Z, 0–9)만 표시할 수 있다.
    func showShortcut(_ shortcut: HotkeyShortcut) {
        let label = HotkeyShortcut.keyLabel(for: shortcut.keyCode)
        guard label.count == 1, label.first!.isASCII else { return }
        keyEquivalent = label.lowercased()
        var mask: NSEvent.ModifierFlags = []
        if shortcut.modifiers.contains(.control) { mask.insert(.control) }
        if shortcut.modifiers.contains(.option) { mask.insert(.option) }
        if shortcut.modifiers.contains(.shift) { mask.insert(.shift) }
        if shortcut.modifiers.contains(.command) { mask.insert(.command) }
        keyEquivalentModifierMask = mask
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // Dock 아이콘 없음 (LSUIElement 와 같은 효과)
    app.run()
}
