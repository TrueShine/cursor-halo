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
    /// 마지막으로 받은 커서 전역 좌표. 정지 중 크기·반경이 바뀌면 이 좌표로 걸치는 화면을 다시 계산한다.
    private var lastGlobal: CGPoint?
    private var lastLineInputTime = -Double.infinity

    public var isLineMovementEnabled: Bool {
        settings.trail.isEnabled && settings.trail.style == .line && settings.trail.opacity > 0
    }

    /// frames[i] 는 전역 AppKit 좌표의 화면 프레임, layers[i] 는 그 화면 오버레이 창의 루트 레이어.
    public init(frames: [CGRect], layers: [CALayer], settings: EffectSettings) {
        screens = zip(frames, layers).map { Screen(frame: $0, layer: $1) }
        apply(settings, previous: nil)
    }

    public func apply(_ settings: EffectSettings) {
        guard settings != self.settings else { return }
        apply(settings, previous: self.settings)
    }

    private func apply(_ settings: EffectSettings, previous: EffectSettings?) {
        let wasRecordingLine = isLineMovementEnabled
        self.settings = settings
        if wasRecordingLine, !isLineMovementEnabled {
            screens.forEach { $0.trail.discardRecordedLine() }
        }
        let highlight = previous?.highlight == settings.highlight ? nil : HaloEffects.HighlightSettings(settings.highlight)
        let ripple = previous?.clickRipple == settings.clickRipple ? nil : HaloEffects.ClickRippleSettings(settings.clickRipple)
        let spotlight = previous?.spotlight == settings.spotlight ? nil : HaloEffects.SpotlightSettings(settings.spotlight)
        let trail = previous?.trail == settings.trail ? nil : HaloEffects.TrailSettings(settings.trail)
        // 정지 중에도 크기가 변하거나 효과가 켜지면 최신 위치에서 화면 경계를 다시 계산한다.
        let placeHighlight = settings.highlight.isEnabled
            && (previous?.highlight.diameter != settings.highlight.diameter || previous?.highlight.isEnabled != true)
        let placeSpotlight = settings.spotlight.isEnabled
            && (previous?.spotlight.radius != settings.spotlight.radius
                || previous?.spotlight.edgeSoftness != settings.spotlight.edgeSoftness || previous?.spotlight.isEnabled != true)
        batched {
            for s in screens {
                if let highlight {
                    s.highlight.settings = highlight
                    if placeHighlight, let g = lastGlobal { place(s.highlight, g, radius: highlightRadius, s.frame, time: 0) }
                    s.highlight.setEnabled(settings.highlight.isEnabled)
                }
                if let ripple {
                    s.ripple.settings = ripple
                    s.ripple.setEnabled(settings.clickRipple.isEnabled)
                }
                if let spotlight {
                    if placeSpotlight, let g = lastGlobal { place(s.spotlight, g, radius: spotlightRadius, s.frame, time: 0) }
                    s.spotlight.settings = spotlight
                    s.spotlight.setEnabled(settings.spotlight.isEnabled)
                }
                if let trail {
                    s.trail.settings = trail
                    s.trail.setEnabled(settings.trail.isEnabled)
                }
            }
        }
    }

    public func recordLineMovement(to global: CGPoint, time: TimeInterval) {
        guard isLineMovementEnabled, global.x.isFinite, global.y.isFinite, time.isFinite,
              time >= lastLineInputTime else { return }
        lastLineInputTime = time
        let radius = trailRadius
        for s in screens {
            if let point = OverlayGeometry.localPoint(center: global, radius: radius, frame: s.frame) {
                s.trail.recordLineMovement(point: point, time: time)
            } else {
                s.trail.clearCursor()
            }
        }
    }

    public func clearLineCursor(at time: TimeInterval? = nil) {
        guard settings.trail.style == .line else { return }
        if let time, time.isFinite { lastLineInputTime = max(lastLineInputTime, time) }
        screens.forEach { $0.trail.discardRecordedLine() }
    }

    public func move(to global: CGPoint, time: TimeInterval) {
        move(to: global, time: time, lineTime: nil)
    }

    @discardableResult
    public func renderMovement(to global: CGPoint, time: TimeInterval, lineTime: TimeInterval? = nil) -> TimeInterval? {
        // The app supplies event-clock time separately from Core Animation media time.
        move(to: global, time: time, lineTime: lineTime ?? time)
    }

    public func renderLineMovement(at time: TimeInterval) -> TimeInterval? {
        guard isLineMovementEnabled, time.isFinite else { return nil }
        return batched { flushLineMovement(at: time) }
    }

    @discardableResult
    private func move(to global: CGPoint, time: TimeInterval, lineTime: TimeInterval?) -> TimeInterval? {
        lastGlobal = global
        let h = settings.highlight.isEnabled, sp = settings.spotlight.isEnabled, tr = settings.trail.isEnabled
        guard h || sp || tr else { return nil }
        let rh = highlightRadius, rs = spotlightRadius, rt = trailRadius
        return batched {
            for s in screens {
                if h { place(s.highlight, global, radius: rh, s.frame, time: time) }
                if sp { place(s.spotlight, global, radius: rs, s.frame, time: time) }
                if tr, lineTime == nil || settings.trail.style != .line {
                    place(s.trail, global, radius: rt, s.frame, time: time)
                }
            }
            guard let lineTime, lineTime.isFinite, isLineMovementEnabled else { return nil }
            return flushLineMovement(at: lineTime)
        }
    }

    private func flushLineMovement(at time: TimeInterval) -> TimeInterval? {
        var deadline: TimeInterval?
        for s in screens {
            if let next = s.trail.renderRecordedLine(at: time) {
                // One trailing frame can finish every screen, even if their sampling deadlines differ.
                deadline = max(deadline ?? next, next)
            }
        }
        return deadline
    }

    public func click(_ button: CursorButton, at global: CGPoint) {
        guard settings.clickRipple.isEnabled else { return }
        let r = settings.clickRipple.maxDiameter / 2 + settings.clickRipple.lineWidth
        batched {
            for s in screens {
                if let p = OverlayGeometry.localPoint(center: global, radius: r, frame: s.frame) {
                    s.ripple.handleClick(button: button, point: p)
                }
            }
        }
    }

    public func detach() {
        screens.forEach { $0.all.forEach { $0.detach() } }
    }

    private var highlightRadius: CGFloat { settings.highlight.diameter / 2 }
    private var spotlightRadius: CGFloat { settings.spotlight.radius + settings.spotlight.edgeSoftness }
    private var trailRadius: CGFloat { max(settings.trail.lineWidth, settings.trail.particleSize) }

    /// 렌더러가 같은 좌표·이미 비운 상태면 스스로 무시하므로 커서 없는 화면은 레이어 갱신 0회.
    private func place(_ effect: some CursorEffect, _ global: CGPoint, radius: CGFloat, _ frame: CGRect,
                       time: TimeInterval) {
        if let p = OverlayGeometry.localPoint(center: global, radius: radius, frame: frame) {
            effect.update(point: p, time: time)
        } else {
            effect.clearCursor()
        }
    }

    /// 렌더러마다 여는 트랜잭션을 바깥 하나로 묶어 입력 한 건당 렌더 서버 커밋을 한 번으로 줄인다.
    private func batched<Result>(_ body: () -> Result) -> Result {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        return body()
    }
}
