import HaloEffects
import HaloSettings
import QuartzCore

/// 모니터마다 HaloEffects 렌더러 4종을 붙이고, 전역 좌표 마우스 입력을 화면별 로컬 좌표로 나눠 준다.
/// 경계 처리는 OverlayGeometry 그대로: 효과가 걸치는 화면에는 모두 그리고, 안 걸치는 화면은 건드리지 않는다.
@MainActor public final class OverlayEffects {
    @MainActor public final class Screen {
        public let frame: CGRect
        public let spotlight = SpotlightEffect()
        public let trail = TrailEffect()
        public let highlight = HighlightEffect()
        public let ripple = ClickRippleEffect()
        /// 아래에서 위로 쌓는 순서.
        public var all: [any CursorEffect] { [spotlight, trail, highlight, ripple] }

        init(frame: CGRect, layer: CALayer) {
            self.frame = frame
            all.forEach { $0.attach(to: layer) }
        }
    }

    public let screens: [Screen]
    private var settings = EffectSettings.default

    /// frames[i] 는 전역 AppKit 좌표의 화면 프레임, layers[i] 는 그 화면 오버레이 창의 루트 레이어.
    public init(frames: [CGRect], layers: [CALayer], settings: EffectSettings) {
        screens = zip(frames, layers).map { Screen(frame: $0, layer: $1) }
        apply(settings)
    }

    public func apply(_ settings: EffectSettings) {
        self.settings = settings
        for s in screens {
            s.highlight.settings = .init(settings.highlight)
            s.ripple.settings = .init(settings.clickRipple)
            s.spotlight.settings = .init(settings.spotlight)
            s.trail.settings = .init(settings.trail)
            s.highlight.setEnabled(settings.highlight.isEnabled)
            s.ripple.setEnabled(settings.clickRipple.isEnabled)
            s.spotlight.setEnabled(settings.spotlight.isEnabled)
            s.trail.setEnabled(settings.trail.isEnabled)
        }
    }

    public func move(to global: CGPoint, time: TimeInterval) {
        let h = settings.highlight, sp = settings.spotlight, tr = settings.trail
        route(global, radius: h.diameter / 2, \.highlight, time: time)
        route(global, radius: sp.radius + sp.edgeSoftness, \.spotlight, time: time)
        route(global, radius: max(tr.lineWidth, tr.particleSize), \.trail, time: time)
    }

    public func click(_ button: CursorButton, at global: CGPoint) {
        let r = settings.clickRipple
        let spots = OverlayGeometry.placements(center: global, radius: r.maxDiameter / 2 + r.lineWidth,
                                               screens: screens.map(\.frame))
        for (i, p) in spots { screens[i].ripple.handleClick(button: button, point: p) }
    }

    public func detach() {
        screens.forEach { $0.all.forEach { $0.detach() } }
    }

    private func route(_ global: CGPoint, radius: Double, _ effect: KeyPath<Screen, some CursorEffect>,
                       time: TimeInterval) {
        let spots = OverlayGeometry.placements(center: global, radius: radius, screens: screens.map(\.frame))
        for (i, s) in screens.enumerated() {
            // 렌더러가 같은 좌표·이미 비운 상태면 스스로 무시하므로 커서 없는 화면은 레이어 갱신 0회.
            if let p = spots[i] { s[keyPath: effect].update(point: p, time: time) }
            else { s[keyPath: effect].clearCursor() }
        }
    }
}
