// Cursor Halo — M0 기술 검증 프로토타입.
// 모니터마다 투명 오버레이 창 + 전역 마우스 모니터로 하이라이트 원 하나, 클릭 물결 하나.
import AppKit

let highlightDiameter: CGFloat = 56
let highlightColor = NSColor(srgbRed: 1, green: 0.83, blue: 0, alpha: 0.35)   // #FFD400 35%
let rippleDiameter: CGFloat = 120
let rippleDuration: CFTimeInterval = 0.5
let leftClickColor = NSColor(srgbRed: 0.04, green: 0.52, blue: 1, alpha: 0.8)  // #0A84FF
let rightClickColor = NSColor(srgbRed: 1, green: 0.62, blue: 0.04, alpha: 0.8) // #FF9F0A

/// 화면 하나를 덮는 투명 창. 입력은 전부 아래 앱으로 통과.
final class OverlayWindow: NSWindow {
    let highlight = CAShapeLayer()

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

    /// p: 이 창 기준 로컬 좌표(좌하단 원점). nil 이면 커서가 이 화면에 없음.
    func move(to p: CGPoint?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlight.isHidden = (p == nil)
        if let p { highlight.position = p }
        CATransaction.commit()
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
final class AppDelegate: NSObject, NSApplicationDelegate {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var windows: [OverlayWindow] = []
    var monitor: Any?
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
        statusItem.menu = menu

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.monitor != nil { self?.rebuildWindows() } }
        }
        setEnabled(true)
    }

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
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [
                .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                .leftMouseDown, .rightMouseDown,
            ]) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
            }
        } else {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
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
        windows.forEach { $0.orderFrontRegardless() }
        handle(nil)
    }

    /// NSEvent.mouseLocation 은 전역 좌표(주 모니터 좌하단 원점, 모든 모니터 공통).
    /// 각 창의 frame.origin 을 빼면 그 창의 로컬 좌표가 된다.
    func handle(_ event: NSEvent?) {
        let global = NSEvent.mouseLocation
        for w in windows {
            let inside = NSMouseInRect(global, w.frame, false)
            let local = CGPoint(x: global.x - w.frame.minX, y: global.y - w.frame.minY)
            w.move(to: inside ? local : nil)
            guard inside, let event else { continue }
            switch event.type {
            case .leftMouseDown: w.ripple(at: local, color: leftClickColor)
            case .rightMouseDown: w.ripple(at: local, color: rightClickColor)
            default: break
            }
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
