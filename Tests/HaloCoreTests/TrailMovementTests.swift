import HaloCore
import HaloSettings
import QuartzCore
import XCTest

final class TrailMovementTests: XCTestCase {
    @MainActor private func makeOverlay(lifetime: TimeInterval = 0.6) -> (OverlayEffects, CALayer) {
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        var settings = EffectSettings.default
        settings.highlight.isEnabled = true
        settings.trail.isEnabled = true
        settings.trail.lifetimeSeconds = lifetime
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
        let durations = try XCTUnwrap(surface.sublayers).compactMap { $0.animation(forKey: "lifetime")?.duration }
        XCTAssertEqual(durations.count, 2)
        XCTAssertEqual(durations[0], 0.59, accuracy: 1e-9)
        XCTAssertEqual(durations[1], 0.60, accuracy: 1e-9)
    }

    @MainActor func testTerminalPointRendersOnAvailableFrameOrOneTrailingFrame() throws {
        for frameAt in [0.02, 0.8 / 30] {
            let (overlay, host) = makeOverlay()
            let surface = try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Trail" })
            let samples = [(0.0, 100.0), (0.008, 120), (0.016, 140), (0.017, 150)]
            for (time, x) in samples {
                overlay.recordLineMovement(to: CGPoint(x: x, y: 100), time: time)
            }
            let endpoint = CGPoint(x: 150, y: 100)
            let deadline = overlay.renderMovement(to: endpoint, time: frameAt)
            if frameAt < 0.025 {
                let due = try XCTUnwrap(deadline)
                XCTAssertEqual(due, 0.025, accuracy: 1e-9)
                XCTAssertEqual(surface.sublayers?.map(\.position.x), [110, 130])
                overlay.recordLineMovement(to: endpoint, time: 0.024)
                XCTAssertNil(overlay.renderLineMovement(at: due))
                overlay.recordLineMovement(to: CGPoint(x: 170, y: 100), time: due + 0.001)
                XCTAssertNotNil(overlay.renderMovement(to: CGPoint(x: 170, y: 100), time: due + 0.001))
            } else {
                XCTAssertNil(deadline)
                overlay.recordLineMovement(to: endpoint, time: 0.05)
                XCTAssertNil(overlay.renderMovement(to: endpoint, time: 0.05))
            }
            XCTAssertEqual(surface.sublayers?.map(\.position.x), [110, 130, 145])
        }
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

    @MainActor func testInvalidOrOlderSamplesCannotResetScreenState() throws {
        let (overlay, host) = makeOverlay()
        let surface = try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Trail" })
        let samples: [(Double, Double)] = [(1, 100), (1.010, 130), (0.9, 600), (0.92, 200), (0.93, 230),
                                           (.infinity, 600), (1.050, .infinity), (1.020, 160), (1.030, 600),
                                           (1.028, 210), (1.040, 250), (1.050, 280)]
        for (time, x) in samples {
            overlay.recordLineMovement(to: CGPoint(x: x, y: 100), time: time)
        }
        XCTAssertNil(overlay.renderMovement(to: CGPoint(x: 280, y: 100), time: 1.050))
        XCTAssertEqual(surface.sublayers?.map(\.position.x), [115, 145, 265])
    }

    @MainActor func testTrailingFrameDrainsBothScreensAtTheirSharedBoundary() throws {
        let roots = [CALayer(), CALayer()]
        roots.forEach { $0.bounds = CGRect(x: 0, y: 0, width: 400, height: 300) }
        let frames = [roots[0].bounds.offsetBy(dx: -400, dy: 0), roots[1].bounds]
        var settings = EffectSettings.default
        settings.trail.isEnabled = true
        let overlay = OverlayEffects(frames: frames, layers: roots, settings: settings)
        let surfaces = try roots.map { host in
            try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Trail" })
        }
        for (time, x) in [(0.0, -15.0), (0.004, 2), (0.008, 4), (0.009, -5)] {
            overlay.recordLineMovement(to: CGPoint(x: x, y: 100), time: time)
        }
        let deadline = try XCTUnwrap(overlay.renderMovement(to: CGPoint(x: -5, y: 100), time: 0.012))
        XCTAssertEqual(deadline, 0.009 + 1 / 60, accuracy: 1e-9)
        XCTAssertNil(overlay.renderLineMovement(at: deadline))
        XCTAssertEqual(surfaces.map { $0.sublayers?.map(\.position.x) ?? [] }, [[394.5, 399.5], [-1.5]])
    }

    @MainActor func testShallowTurnUsesTheSameChordOnBothSidesOfTheScreenBoundary() throws {
        let roots = [CALayer(), CALayer()]
        roots.forEach { $0.bounds = CGRect(x: 0, y: 0, width: 400, height: 300) }
        var settings = EffectSettings.default
        settings.trail.isEnabled = true
        let overlay = OverlayEffects(frames: [roots[0].bounds.offsetBy(dx: -400, dy: 0), roots[1].bounds],
                                     layers: roots, settings: settings)
        let path = [CGPoint(x: -30, y: 80), CGPoint(x: -7, y: 100), CGPoint(x: 7, y: 105)]
        for (index, point) in path.enumerated() {
            overlay.recordLineMovement(to: point, time: Double(index) * 0.016)
        }
        XCTAssertNil(overlay.renderMovement(to: path[2], time: 0.032))

        let marks = try roots.map { host in
            let surface = try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Trail" })
            return try XCTUnwrap(surface.sublayers?.last as? CAShapeLayer)
        }
        XCTAssertNil(marks[0].path)
        XCTAssertNil(marks[1].path)
        XCTAssertEqual(marks[0].position, CGPoint(x: 400, y: 102.5))
        XCTAssertEqual(marks[1].position, CGPoint(x: 0, y: 102.5))
        XCTAssertEqual(marks[0].affineTransform(), marks[1].affineTransform())
    }

    @MainActor func testQueuedLinesExpireFromInputTimeAndOnlyFadeForTheRemainingTime() throws {
        let (overlay, host) = makeOverlay(lifetime: 0.2)
        let surface = try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Trail" })
        let first = CGPoint(x: 100, y: 100)
        let second = CGPoint(x: 130, y: 100)
        overlay.recordLineMovement(to: first, time: 1)
        overlay.recordLineMovement(to: second, time: 1.009)
        XCTAssertNil(overlay.renderMovement(to: second, time: 1.30))
        XCTAssertTrue(surface.sublayers?.isEmpty ?? true)

        overlay.recordLineMovement(to: first, time: 2)
        overlay.recordLineMovement(to: second, time: 2.01)
        XCTAssertNil(overlay.renderMovement(to: second, time: 2.11))
        let fade = try XCTUnwrap(surface.sublayers?.first?.animation(forKey: "lifetime") as? CABasicAnimation)
        XCTAssertEqual(fade.duration, 0.1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(fade.fromValue as? Double), 0.4, accuracy: 1e-9)
    }

    @MainActor func testResynchronizationDropsQueuedLinesAndTheTerminalPoint() throws {
        let (overlay, host) = makeOverlay()
        let surface = try XCTUnwrap(host.sublayers?.first { $0.name == "HaloEffects.Trail" })
        for (time, point) in [(0.0, CGPoint(x: 100, y: 100)), (0.004, CGPoint(x: 110, y: 105)),
                              (0.008, CGPoint(x: 120, y: 100)), (0.009, CGPoint(x: 130, y: 100))] {
            overlay.recordLineMovement(to: point, time: time)
        }
        overlay.clearLineCursor(at: 0.010)
        overlay.recordLineMovement(to: CGPoint(x: 160, y: 100), time: 0.0095)
        overlay.recordLineMovement(to: CGPoint(x: 180, y: 100), time: 0.020)
        XCTAssertNil(overlay.renderMovement(to: CGPoint(x: 180, y: 100), time: 0.020))
        XCTAssertTrue(surface.sublayers?.isEmpty ?? true)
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
