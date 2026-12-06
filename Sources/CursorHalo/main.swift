// Cursor Halo — M0 기술 검증 프로토타입.
// 모니터마다 투명 오버레이 창 + 전역 마우스 모니터로 하이라이트 원 하나, 클릭 물결 하나.
import AppKit
import HaloCore

let highlightDiameter: CGFloat = 56
let highlightColor = NSColor(srgbRed: 1, green: 0.83, blue: 0, alpha: 0.35)   // #FFD400 35%
let rippleDiameter: CGFloat = 120
let rippleDuration: CFTimeInterval = 0.5
let leftClickColor = NSColor(srgbRed: 0.04, green: 0.52, blue: 1, alpha: 0.8)  // #0A84FF
let rightClickColor = NSColor(srgbRed: 1, green: 0.62, blue: 0.04, alpha: 0.8) // #FF9F0A

/// 화면 하나를 덮는 투명 창. 입력은 전부 아래 앱으로 통과.
final class OverlayWindow: NSWindow {
    let highlight = CAShapeLayer()
    private var shownAt: CGPoint?

    init(screen: NSScreen, level: NSWindow.Level) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // sharingType 은 기본값(.readOnly) 그대로 둔다 — .none 이면 화면 공유·캡처에서 빠진다.

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        contentView = view

        highlight.path = CGPath(ellipseIn: CGRect(x: -highlightDiameter / 2, y: -highlightDiameter / 2,
                                                  width: highlightDiameter, height: highlightDiameter), transform: nil)
        highlight.fillColor = highlightColor.cgColor
        highlight.isHidden = true
        view.layer!.addSublayer(highlight)
    }

    /// p: 이 창 기준 로컬 좌표(좌하단 원점). nil 이면 원이 이 화면에 걸치지 않음.
    /// 바뀐 게 없으면 레이어를 건드리지 않는다 (커서가 없는 화면은 이동 중에도 갱신 0회).
    func move(to p: CGPoint?) {
        guard p != shownAt else { return }
        shownAt = p
        highlight.isHidden = (p == nil)
        if let p { highlight.position = p }
    }

    func ripple(at p: CGPoint, color: NSColor) {
        let ring = CAShapeLayer()
        let r = rippleDiameter / 2
        ring.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: rippleDiameter, height: rippleDiameter), transform: nil)
        ring.fillColor = nil
        ring.strokeColor = color.cgColor
        ring.lineWidth = 4
        ring.position = p
        ring.opacity = 0
        contentView!.layer!.addSublayer(ring)

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.1
        scale.toValue = 1
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = rippleDuration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin()
        CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        ring.add(group, forKey: "ripple")
        CATransaction.commit()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var windows: [OverlayWindow] = []
    var frames: [CGRect] = []
    var monitor: Any?
    var localMonitor: Any?
    var level: NSWindow.Level = .statusBar
    let toggleItem = NSMenuItem(title: "효과 켜기", action: #selector(toggle), keyEquivalent: "")
    var levelItems: [NSMenuItem] = []

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem.button?.image = NSImage(systemSymbolName: "circle.circle", accessibilityDescription: "Cursor Halo")

        let menu = NSMenu()
        toggleItem.target = self
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        // M0 검증용: Zoom 툴바와 전체화면 표시 사이 균형을 오너가 직접 비교할 수 있게 창 레벨을 고른다.
        let levelMenu = NSMenu()
        for (title, lv) in [("floating (3)", NSWindow.Level.floating),
                            ("statusBar (25) — 기본", .statusBar),
                            ("screenSaver (1000)", .screenSaver)] {
            let item = NSMenuItem(title: title, action: #selector(pickLevel(_:)), keyEquivalent: "")
            item.target = self
            item.tag = lv.rawValue
            levelMenu.addItem(item)
            levelItems.append(item)
        }
        let levelRoot = NSMenuItem(title: "창 레벨", action: nil, keyEquivalent: "")
        levelRoot.submenu = levelMenu
        menu.addItem(levelRoot)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        menu.delegate = self
        statusItem.menu = menu

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.monitor != nil { self?.rebuildWindows() } }
        }
        setEnabled(true)
    }

    // 메뉴가 열려 있는 동안은 메뉴가 이벤트를 직접 추적하므로, 닫힐 때 커서 위치를 다시 맞춘다.
    func menuDidClose(_ menu: NSMenu) { if monitor != nil { handle(nil) } }

    @objc func toggle() { setEnabled(monitor == nil) }

    @objc func pickLevel(_ sender: NSMenuItem) {
        level = NSWindow.Level(rawValue: sender.tag)
        windows.forEach { $0.level = level }
        refreshMenu()
    }

    func setEnabled(_ on: Bool) {
        if on {
            rebuildWindows()
            // 마우스 이벤트만 받는 전역 모니터 — 키 입력을 쓰지 않으므로 손쉬운 사용 권한이 필요 없다.
            let mask: NSEvent.EventTypeMask = [
                .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                .leftMouseDown, .rightMouseDown,
            ]
            monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
            }
            // 전역 모니터는 이 앱(메뉴바 아이콘 등)으로 가는 이벤트를 못 보므로 로컬 모니터를 함께 둔다.
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
                return event
            }
        } else {
            [monitor, localMonitor].compactMap { $0 }.forEach(NSEvent.removeMonitor)
            monitor = nil
            localMonitor = nil
            windows.forEach { $0.orderOut(nil) }
            windows = []
        }
        refreshMenu()
    }

    func refreshMenu() {
        toggleItem.state = monitor == nil ? .off : .on
        levelItems.forEach { $0.state = $0.tag == level.rawValue ? .on : .off }
    }

    func rebuildWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows = NSScreen.screens.map { OverlayWindow(screen: $0, level: level) }
        frames = windows.map(\.frame)
        windows.forEach { $0.orderFrontRegardless() }
        handle(nil)
    }

    func moveHighlight(to global: CGPoint) {
        let spots = OverlayGeometry.placements(center: global, radius: highlightDiameter / 2, screens: frames)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, w) in windows.enumerated() { w.move(to: spots[i]) }
        CATransaction.commit()
    }

    /// 위치는 이벤트 자체에서 읽는다 (콜백 시점의 커서 위치가 아니라 클릭이 일어난 곳).
    /// 전역 모니터 이벤트는 window 가 nil 이라 locationInWindow 가 곧 전역 AppKit 좌표다.
    func handle(_ event: NSEvent?) {
        let global = event.map { e in e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? e.locationInWindow }
            ?? NSEvent.mouseLocation
        let color: NSColor
        switch event?.type {
        case .leftMouseDown?: color = leftClickColor
        case .rightMouseDown?: color = rightClickColor
        default: return moveHighlight(to: global)
        }
        moveHighlight(to: global)
        // 물결은 최대 크기 기준으로 걸치는 모든 화면에 같은 전역 중심으로 동시에 시작한다.
        for (i, p) in OverlayGeometry.placements(center: global, radius: rippleDiameter / 2 + 2, screens: frames) {
            windows[i].ripple(at: p, color: color)
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // Dock 아이콘 없음 (LSUIElement 와 같은 효과)
    app.run()
}
