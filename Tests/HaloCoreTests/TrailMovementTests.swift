import HaloCore
import HaloSettings
import QuartzCore
import XCTest

final class TrailMovementTests: XCTestCase {
    @MainActor private func makeOverlay() -> (OverlayEffects, CALayer) {
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        var settings = EffectSettings.default
        settings.highlight.isEnabled = true
        settings.trail.isEnabled = true
        return (OverlayEffects(frames: [host.bounds], layers: [host], settings: settings), host)
    }

    @MainActor func testLineKeepsTurnSamplesBetweenFramesWithoutMovingHighlightEarly() throws {
        let (overlay, host) = makeOverlay()
        let (oldOverlay, oldHost) = makeOverlay()
        let surface = try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Trail" })
        let highlight = try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Highlight" }?.sublayers?.first)
        let points = [CGPoint(x: 100, y: 100), CGPoint(x: 120, y: 120), CGPoint(x: 140, y: 100)]
        overlay.recordLineMovement(to: points[0], time: 1)
        overlay.renderMovement(to: points[0], time: 1)
        oldOverlay.move(to: points[0], time: 1)

        overlay.recordLineMovement(to: points[1], time: 1.01)
        overlay.recordLineMovement(to: points[2], time: 1.02)
        XCTAssertTrue(surface.sublayers?.isEmpty ?? true)
        XCTAssertEqual(highlight.position, points[0])
        overlay.renderMovement(to: points[2], time: 1.02)
        oldOverlay.move(to: points[2], time: 1.02)

        let oldSurface = try XCTUnwrap(oldHost.sublayers?.first { $0.name == "HaloEffects.Trail" })
        XCTAssertEqual(oldSurface.sublayers?.map(\.position), [CGPoint(x: 120, y: 100)])
        XCTAssertEqual(surface.sublayers?.map(\.position), [CGPoint(x: 110, y: 110), CGPoint(x: 130, y: 110)])
        XCTAssertEqual(highlight.position, points[2])
        XCTAssertTrue(surface.sublayers?.allSatisfy { $0.animation(forKey: "lifetime")?.duration == 0.6 } ?? false)
    }

    @MainActor func testLineBoundsWorkAfterStallAndDoesNotReplayWhenStationary() throws {
        let (overlay, host) = makeOverlay()
        let surface = try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Trail" })
        for tick in 0...80 {
            overlay.recordLineMovement(to: CGPoint(x: 30 + 2 * tick, y: 100), time: Double(tick) / 1_000)
        }
        let last = CGPoint(x: 190, y: 100)
        overlay.renderMovement(to: last, time: 0.08)
        XCTAssertEqual(surface.sublayers?.map(\.position.x), [134, 150, 166, 182])
        overlay.recordLineMovement(to: last, time: 0.2)
        overlay.renderMovement(to: last, time: 0.2)
        XCTAssertEqual(surface.sublayers?.map(\.zPosition), [1, 2, 3, 4])
    }

    @MainActor func testLeavingScreenBreaksLineBeforeNextRender() throws {
        let (overlay, host) = makeOverlay()
        let surface = try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Trail" })
        let points = [CGPoint(x: 360, y: 100), CGPoint(x: 380, y: 120), CGPoint(x: 420, y: 120),
                      CGPoint(x: 380, y: 160), CGPoint(x: 360, y: 180)]
        for (tick, point) in points.enumerated() {
            overlay.recordLineMovement(to: point, time: Double(tick) / 100)
        }
        overlay.renderMovement(to: points[4], time: 0.04)
        XCTAssertEqual(surface.sublayers?.map(\.position), [CGPoint(x: 370, y: 110), CGPoint(x: 370, y: 170)])
    }

    @MainActor func testDisablingLineOrSwitchingToSparklesDropsQueuedLine() throws {
        let (overlay, host) = makeOverlay()
        let surface = try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Trail" })
        let first = CGPoint(x: 100, y: 100)
        let second = CGPoint(x: 130, y: 100)
        overlay.recordLineMovement(to: first, time: 1)
        overlay.recordLineMovement(to: second, time: 1.01)

        var settings = EffectSettings.default
        overlay.apply(settings)
        overlay.renderMovement(to: second, time: 1.01)
        settings.trail.isEnabled = true
        overlay.apply(settings)
        overlay.renderMovement(to: second, time: 1.01)
        XCTAssertTrue(surface.sublayers?.isEmpty ?? true)

        overlay.recordLineMovement(to: first, time: 2)
        overlay.recordLineMovement(to: second, time: 2.01)
        settings.trail.style = .sparkleParticles
        overlay.apply(settings)
        overlay.recordLineMovement(to: first, time: 2.02)
        XCTAssertTrue(surface.sublayers?.isEmpty ?? true)
        overlay.renderMovement(to: second, time: 2.02)
        XCTAssertEqual(surface.sublayers?.map(\.position), [second])
        XCTAssertNotNil(surface.sublayers?.first?.animation(forKey: "drift"))
    }
}
