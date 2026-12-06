import AppKit
import QuartzCore
import XCTest
@testable import HaloEffects

final class RendererTests: XCTestCase {
    @MainActor func testHighlightUsesSettingAndDoesNotRestartFadeForDuplicatePoint() async throws {
        let host = makeHost()
        let effect = HighlightEffect(settings: .init(shape: .ring, idleFadeDelay: 3))
        effect.attach(to: host)
        let shape = try XCTUnwrap(host.sublayers?.first?.sublayers?.first as? CAShapeLayer)
        XCTAssertTrue(shape.isHidden)

        let point = CGPoint(x: 40, y: 70)
        effect.update(point: point, time: 10)
        XCTAssertFalse(shape.isHidden)
        XCTAssertEqual(shape.position, point)
        XCTAssertEqual(shape.contentsScale, 2)
        XCTAssertNotNil(shape.strokeColor)
        XCTAssertNil(shape.fillColor)
        XCTAssertEqual(shape.path?.boundingBoxOfPath.width, 52)
        let fade = try XCTUnwrap(shape.animation(forKey: "idleFade") as? CABasicAnimation)
        XCTAssertEqual(fade.duration, 0.3)
        XCTAssertEqual(fade.toValue as? Int, 0)
        effect.update(point: point, time: 23)
        XCTAssertEqual(shape.animation(forKey: "idleFade")?.beginTime, fade.beginTime)
        effect.handleClick(button: .left, point: point)
        XCTAssertGreaterThan(try XCTUnwrap(shape.animation(forKey: "idleFade")).beginTime, fade.beginTime)

        effect.settings.shape = .disc
        XCTAssertEqual(shape.path?.boundingBoxOfPath.width, 56)
        XCTAssertNotNil(shape.fillColor)
        effect.settings.idleFadeDelay = nil
        effect.update(point: CGPoint(x: 45, y: 70), time: 24)
        XCTAssertEqual(shape.opacity, 0.35)
        XCTAssertNil(shape.animationKeys())
        effect.setEnabled(false)
        XCTAssertTrue(shape.isHidden)
        XCTAssertNil(shape.animation(forKey: "idleFade"))
        effect.setEnabled(true)
        XCTAssertFalse(shape.isHidden)
        effect.clearCursor()
        XCTAssertTrue(shape.isHidden)
        effect.detach()
        XCTAssertTrue(host.sublayers?.isEmpty ?? true)
    }

    @MainActor func testRippleSeparatesButtonsAndDisablesPendingRings() async throws {
        let host = makeHost()
        let effect = ClickRippleEffect(settings: .init(duration: 0.75))
        effect.attach(to: host)
        effect.attach(to: host)
        let surface = try XCTUnwrap(host.sublayers?.first)
        XCTAssertEqual(host.sublayers?.count, 1)
        let point = CGPoint(x: 25, y: 90)

        effect.handleClick(button: .left, point: point)
        effect.handleClick(button: .right, point: point)
        effect.handleClick(button: .other, point: point)
        let rings = try XCTUnwrap(surface.sublayers as? [CAShapeLayer])
        XCTAssertEqual(rings.count, 2)
        XCTAssertEqual(rings.first?.strokeColor, HexColor.parse("#0A84FF"))
        XCTAssertEqual(rings.last?.strokeColor, HexColor.parse("#FF9F0A"))
        XCTAssertEqual(rings.first?.position, point)
        let key = try XCTUnwrap(rings.first?.animationKeys()?.first)
        XCTAssertEqual(rings.first?.animation(forKey: key)?.duration, 0.75)

        effect.setEnabled(false)
        effect.handleClick(button: .left, point: point)
        XCTAssertTrue(surface.sublayers?.isEmpty ?? true)
    }

    @MainActor func testRippleRadiusAndFadeTimelineForBothButtonsAndDirections() async throws {
        let host = makeHost()
        let effect = ClickRippleEffect(settings: .init(maximumDiameter: 108, duration: 0.75, lineWidth: 8, opacity: 0.6))
        effect.attach(to: host)
        let surface = try XCTUnwrap(host.sublayers?.first)

        for (reversed, button, startRadius, endRadius) in [
            (false, CursorButton.left, 9.0, 50.0), (false, .right, 50.0, 9.0),
            (true, .left, 50.0, 9.0), (true, .right, 9.0, 50.0),
        ] {
            effect.settings.reversesDirections = reversed
            effect.handleClick(button: button, point: CGPoint(x: 42, y: 50))
            let ring = try XCTUnwrap(surface.sublayers?.last as? CAShapeLayer)
            let radius = try XCTUnwrap(ring.path).boundingBoxOfPath.width / 2
            XCTAssertEqual(radius, 50)
            XCTAssertEqual(ring.lineWidth, 8)
            XCTAssertEqual(ring.opacity, 0)
            let timeline = try XCTUnwrap(ring.animation(forKey: "lifetime") as? CAAnimationGroup)
            let animations = try XCTUnwrap(timeline.animations as? [CABasicAnimation])
            let scale = try XCTUnwrap(animations.first { $0.keyPath == "transform.scale" })
            let fade = try XCTUnwrap(animations.first { $0.keyPath == "opacity" })
            XCTAssertEqual(timeline.duration, 0.75)
            XCTAssertEqual(scale.duration, timeline.duration)
            XCTAssertEqual(fade.duration, timeline.duration)
            XCTAssertNil(fade.timingFunction)
            XCTAssertNil(timeline.timingFunction)

            let scaleFrom = try XCTUnwrap(scale.fromValue as? Double)
            let scaleTo = try XCTUnwrap(scale.toValue as? Double)
            let fadeFrom = try XCTUnwrap(fade.fromValue as? Double)
            let fadeTo = try XCTUnwrap(fade.toValue as? Double)
            let timing = try XCTUnwrap(scale.timingFunction)
            var first = [Float](repeating: 0, count: 2)
            var second = first
            timing.getControlPoint(at: 1, values: &first)
            timing.getControlPoint(at: 2, values: &second)
            // Sample the scale animation at the midpoint of its cubic Bézier curve.
            let timeFraction = 0.125 + 0.375 * Double(first[0] + second[0])
            let scaleFraction = 0.125 + 0.375 * Double(first[1] + second[1])
            XCTAssertEqual(timeFraction * timeline.duration, 0.256875, accuracy: 0.00001)
            XCTAssertEqual(radius * scaleFrom, startRadius, accuracy: 0.00001)
            XCTAssertEqual(radius * (scaleFrom + (scaleTo - scaleFrom) * scaleFraction), 29.5, accuracy: 0.00001)
            XCTAssertEqual(radius * scaleTo, endRadius, accuracy: 0.00001)
            XCTAssertEqual(fadeFrom, 0.6, accuracy: 0.00001)
            XCTAssertEqual(fadeFrom + (fadeTo - fadeFrom) * timeFraction, 0.3945, accuracy: 0.00001)
            XCTAssertEqual(fadeTo, 0)
        }
    }

    @MainActor func testSpotlightUsesCutoutAndCachesItsGradientDuringMotion() async throws {
        let host = makeHost()
        let effect = SpotlightEffect(settings: .init(radius: 40, edgeSoftness: 0, fadeDuration: 0))
        effect.attach(to: host)
        effect.update(point: CGPoint(x: 50, y: 50), time: 1)
        let surface = try XCTUnwrap(host.sublayers?.first)
        XCTAssertEqual(surface.opacity, 0)

        effect.setEnabled(true)
        let mask = try XCTUnwrap(surface.mask)
        let tile = try XCTUnwrap(mask.sublayers?.last)
        let hardCutout = try XCTUnwrap(tile.sublayers?.first as? CAShapeLayer)
        let path = try XCTUnwrap(hardCutout.path)
        XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 80, y: 50)), 0, accuracy: 0.01)
        XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 100, y: 50)), 0.6, accuracy: 0.02)
        XCTAssertEqual(surface.backgroundColor?.alpha ?? 0, 0.6, accuracy: 0.01)
        effect.update(point: CGPoint(x: 51.25, y: 50.5), time: 1.5)
        XCTAssertTrue(path === hardCutout.path)

        effect.settings.edgeSoftness = 12
        let gradient = try XCTUnwrap(tile.contents) as AnyObject
        XCTAssertEqual(CFGetTypeID(gradient), CGImage.typeID)
        XCTAssertTrue(hardCutout.isHidden)
        effect.update(point: CGPoint(x: 80, y: 50), time: 2)
        XCTAssertTrue(gradient === (try XCTUnwrap(tile.contents) as AnyObject))
        XCTAssertEqual(tile.position, CGPoint(x: 80, y: 50))

        host.bounds.size.width = 400
        effect.attach(to: host)
        XCTAssertEqual(mask.bounds.size.width, 400)
        effect.clearCursor()
        XCTAssertNil(surface.mask)
        effect.setEnabled(false)
        XCTAssertEqual(surface.opacity, 0)
    }

    @MainActor func testSpotlightResizesItsCutoutWithoutCursorEvents() async throws {
        let host = makeHost()
        let effect = SpotlightEffect(settings: .init(radius: 40, edgeSoftness: 0), enabled: true)
        let point = CGPoint(x: 60, y: 60)
        effect.attach(to: host)
        effect.update(point: point, time: 1)
        let surface = try XCTUnwrap(host.sublayers?.first)
        let mask = try XCTUnwrap(surface.mask)
        host.layoutIfNeeded()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.bounds.size = CGSize(width: 400, height: 300)
        host.layoutIfNeeded()
        CATransaction.commit()

        XCTAssertEqual(surface.bounds.size, CGSize(width: 400, height: 300))
        XCTAssertEqual(mask.bounds.size, surface.bounds.size)
        XCTAssertEqual(try alpha(in: host, at: point), 0, accuracy: 0.01)
        XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 399, y: 299)), 0.6, accuracy: 0.02)

        effect.setEnabled(false)
        XCTAssertNotNil(surface.animation(forKey: "toggleFade"))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.bounds.size = CGSize(width: 480, height: 350)
        host.layoutIfNeeded()
        CATransaction.commit()

        XCTAssertEqual(mask.bounds.size, CGSize(width: 480, height: 350))
        XCTAssertEqual(try alpha(in: mask, at: CGPoint(x: 479, y: 349)), 1, accuracy: 0.02)
    }

    @MainActor func testSpotlightRebuildsLargeGradientAtTheOverlayScale() async throws {
        let host = makeHost()
        host.contentsScale = 1
        let effect = SpotlightEffect(settings: .init(radius: 600, edgeSoftness: 40), enabled: true)
        effect.attach(to: host)
        effect.update(point: CGPoint(x: 50, y: 50), time: 1)
        let edge = try XCTUnwrap(host.sublayers?.first?.mask?.sublayers?.last)
        XCTAssertEqual(try imageWidth(of: edge), 1288)

        host.contentsScale = 2
        effect.attach(to: host)
        XCTAssertEqual(try imageWidth(of: edge), 2576)
        XCTAssertEqual(edge.contentsScale, 2)
    }

    @MainActor func testSpotlightSharesLiveGeometryAndKeepsItsTileDuringAppearanceEdits() async throws {
        let hosts = [makeHost(), makeHost()]
        let effects = hosts.map { host in
            let effect = SpotlightEffect(settings: .init(radius: 40, edgeSoftness: 20, fadeDuration: 0), enabled: true)
            effect.attach(to: host)
            effect.update(point: CGPoint(x: 140, y: 110), time: 1)
            return effect
        }
        let tiles = try hosts.map { try XCTUnwrap($0.sublayers?.first?.mask?.sublayers?.last) }
        let initial = try XCTUnwrap(tiles[0].contents) as AnyObject
        XCTAssertTrue(initial === (try XCTUnwrap(tiles[1].contents) as AnyObject))

        effects[0].settings.darkness = 0.8
        effects[0].settings.fadeDuration = 0.4
        XCTAssertTrue(initial === (try XCTUnwrap(tiles[0].contents) as AnyObject))
        XCTAssertEqual(try alpha(in: hosts[0], at: CGPoint(x: 210, y: 110)), 0.8, accuracy: 0.02)

        effects[0].settings.fadeDuration = 0
        effects[0].setEnabled(false)
        effects[0].settings.radius = 80
        XCTAssertTrue(initial === (try XCTUnwrap(tiles[0].contents) as AnyObject))
        effects[0].setEnabled(true)
        XCTAssertFalse(initial === (try XCTUnwrap(tiles[0].contents) as AnyObject))
        XCTAssertEqual(try alpha(in: hosts[0], at: CGPoint(x: 210, y: 110)), 0, accuracy: 0.01)
    }

    @MainActor func testSpotlightSharesMasksAcrossInterleavedDisplayScales() async throws {
        let hosts = [CGFloat(2), 1, 2].map { scale in
            let host = makeHost()
            host.contentsScale = scale
            return host
        }
        let effects = hosts.map { host in
            let effect = SpotlightEffect(settings: .init(radius: 40, edgeSoftness: 20), enabled: true)
            effect.attach(to: host)
            effect.update(point: CGPoint(x: 140, y: 110), time: 1)
            return effect
        }
        let tiles = try hosts.map { try XCTUnwrap($0.sublayers?.first?.mask?.sublayers?.first) }
        let initial = try tiles.map { try XCTUnwrap($0.contents) as AnyObject }
        XCTAssertTrue(initial[0] === initial[2])
        XCTAssertFalse(initial[0] === initial[1])
        XCTAssertEqual(try tiles.map { try imageWidth(of: $0) }, [256, 128, 256])

        for effect in effects { effect.settings.radius = 80 }
        let resized = try tiles.map { try XCTUnwrap($0.contents) as AnyObject }
        XCTAssertTrue(resized[0] === resized[2])
        XCTAssertFalse(resized[0] === resized[1])
        XCTAssertFalse(resized[0] === initial[0])
        XCTAssertEqual(try tiles.map { try imageWidth(of: $0) }, [416, 208, 416])
    }

    @MainActor func testTrailDrawsBothStylesAndDoesNotBridgeAfterLeavingDisplay() async throws {
        let host = makeHost()
        let effect = TrailEffect(enabled: true)
        effect.attach(to: host)
        let surface = try XCTUnwrap(host.sublayers?.first)
        effect.update(point: CGPoint(x: 10, y: 25), time: 1)
        XCTAssertTrue(surface.sublayers?.isEmpty ?? true)
        effect.update(point: CGPoint(x: 15, y: 25), time: 1.05)
        let segment = try XCTUnwrap(surface.sublayers?.first as? CAShapeLayer)
        XCTAssertEqual(segment.bounds.size, CGSize(width: 13, height: 8))
        XCTAssertEqual(segment.cornerRadius, 4)
        XCTAssertNil(segment.path)

        effect.clearCursor()
        effect.update(point: CGPoint(x: 100, y: 25), time: 1.1)
        XCTAssertEqual(surface.sublayers?.count, 1)
        effect.settings.style = .sparkles
        XCTAssertTrue(surface.sublayers?.isEmpty ?? true)
        effect.update(point: CGPoint(x: 110, y: 25), time: 1.2)
        let particle = try XCTUnwrap(surface.sublayers?.first as? CAShapeLayer)
        XCTAssertNotNil(particle.fillColor)
        XCTAssertEqual(particle.bounds.width, 6)
        let key = try XCTUnwrap(particle.animationKeys()?.first)
        XCTAssertEqual(particle.animation(forKey: key)?.duration, 0.6)
        effect.setEnabled(false)
        XCTAssertTrue(surface.sublayers?.isEmpty ?? true)
    }

    @MainActor func testTrailStylePreviewKeepsSamplesAndInFlightMarksWhileEditingWidth() async throws {
        let host = makeHost()
        let effect = TrailEffect(enabled: true)
        effect.attach(to: host)
        let surface = try XCTUnwrap(host.sublayers?.first)

        effect.update(point: CGPoint(x: 10, y: 20), time: 1)
        effect.settings.lineWidth = 12
        effect.update(point: CGPoint(x: 15, y: 20), time: 1.05)
        let original = try XCTUnwrap(surface.sublayers?.first as? CAShapeLayer)
        XCTAssertEqual(original.bounds.height, 12)

        effect.settings.lineWidth = 18
        effect.settings.colorHex = "#123456"
        effect.update(point: CGPoint(x: 25, y: 20), time: 1.1)
        let marks = try XCTUnwrap(surface.sublayers as? [CAShapeLayer])
        XCTAssertEqual(marks.count, 2)
        XCTAssertTrue(marks.first === original)
        XCTAssertEqual(marks.last?.bounds.size, CGSize(width: 28, height: 18))
        XCTAssertEqual(marks.last?.backgroundColor, HexColor.parse("#123456"))
    }

    @MainActor func testTrailSamplesAtSixtyHertzAndReusesLayersAcrossStyles() async throws {
        let host = makeHost()
        let effect = TrailEffect(enabled: true)
        effect.attach(to: host)
        let surface = try XCTUnwrap(host.sublayers?.first)
        for tick in 0...4 {
            effect.update(point: CGPoint(x: tick * 3, y: tick * 4), time: 100 + Double(tick) / 120)
        }
        let segments = try XCTUnwrap(surface.sublayers as? [CAShapeLayer])
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments[0].position, CGPoint(x: 3, y: 4))
        XCTAssertEqual(segments[0].bounds.size, CGSize(width: 18, height: 8))
        XCTAssertEqual(segments[0].affineTransform().a, 0.6, accuracy: 0.001)

        effect.settings.style = .sparkles
        effect.update(point: CGPoint(x: 30, y: 40), time: 101)
        let sparkle = try XCTUnwrap(surface.sublayers?.first as? CAShapeLayer)
        XCTAssertTrue(sparkle === segments[0])
        XCTAssertEqual(sparkle.affineTransform(), .identity)
        XCTAssertNil(sparkle.backgroundColor)
        XCTAssertNotNil(sparkle.path)
        XCTAssertEqual(sparkle.animation(forKey: "drift")?.duration, 0.6)
    }

    @MainActor func testTrailPoolStaysBoundedWhenEverySlotIsAnimating() async throws {
        let host = makeHost()
        let effect = TrailEffect(
            settings: .init(style: .sparkles, lifetime: 2, particlesPerSecond: 120), enabled: true
        )
        effect.attach(to: host)
        let surface = try XCTUnwrap(host.sublayers?.first)
        for tick in 0..<256 {
            effect.update(point: CGPoint(x: tick, y: 20), time: Double(tick) / 120)
        }
        let first = try XCTUnwrap(surface.sublayers?.first)
        effect.update(point: CGPoint(x: 256, y: 20), time: 256.0 / 120)
        XCTAssertEqual(surface.sublayers?.count, 256)
        XCTAssertTrue(surface.sublayers?.first === first)
        XCTAssertEqual(first.zPosition, 257)
        XCTAssertEqual(first.position, CGPoint(x: 256, y: 20))
        effect.setEnabled(false)
        XCTAssertTrue(surface.sublayers?.isEmpty ?? true)
        XCTAssertNil(first.animation(forKey: "lifetime"))
    }

    @MainActor func testShortLivedTrailStillConnectsSamplesAtHighInputRates() async throws {
        let host = makeHost()
        let effect = TrailEffect(settings: .init(lifetime: 0.01), enabled: true)
        effect.attach(to: host)
        effect.update(point: CGPoint(x: 20, y: 20), time: 0)
        effect.update(point: CGPoint(x: 30, y: 20), time: 1.0 / 120)
        let mark = try XCTUnwrap(host.sublayers?.first?.sublayers?.first)
        XCTAssertEqual(mark.position, CGPoint(x: 25, y: 20))
        XCTAssertEqual(mark.animation(forKey: "lifetime")?.duration, 0.01)
    }

    @MainActor func testTwentyMillisecondTrailConnectsAtNinetyAndOneHundredHertz() async throws {
        for rate in [90.0, 100.0] {
            let host = makeHost()
            let effect = TrailEffect(settings: .init(lifetime: 0.02), enabled: true)
            effect.attach(to: host)
            let surface = try XCTUnwrap(host.sublayers?.first)
            effect.update(point: CGPoint(x: 0, y: 20), time: 0)
            for tick in 1..<20 {
                effect.update(point: CGPoint(x: tick, y: 20), time: Double(tick) / rate)
                let mark = surface.sublayers?.max { $0.zPosition < $1.zPosition }
                XCTAssertEqual(mark?.zPosition, CGFloat(tick), "\(rate) Hz, tick \(tick)")
                XCTAssertEqual(mark?.position.x, CGFloat(tick) - 0.5)
            }
        }
    }

    @MainActor func testReusedTrailSlotUpdatesRetinaScaleWithoutAnimatingIt() async throws {
        let host = makeHost()
        host.contentsScale = 1
        host.speed = 0
        host.timeOffset = 1
        let effect = TrailEffect(enabled: true)
        effect.attach(to: host)
        effect.update(point: CGPoint(x: 20, y: 20), time: 0)
        effect.update(point: CGPoint(x: 30, y: 20), time: 0.05)
        let surface = try XCTUnwrap(host.sublayers?.first)
        let mark = try XCTUnwrap(surface.sublayers?.first)
        XCTAssertEqual(mark.contentsScale, 1)

        host.timeOffset = 2
        host.contentsScale = 2
        effect.attach(to: host)
        effect.update(point: CGPoint(x: 40, y: 20), time: 0.1)
        XCTAssertEqual(surface.sublayers?.count, 1)
        XCTAssertTrue(surface.sublayers?.first === mark)
        XCTAssertEqual(mark.contentsScale, 2)
        XCTAssertTrue(mark.actions?["contentsScale"] is NSNull)
        XCTAssertNil(mark.animation(forKey: "contentsScale"))
    }

    @MainActor func testSpotlightCoversFractionalTileSeamsAtBothScales() async throws {
        for scale: CGFloat in [1, 2] {
            let host = makeHost()
            host.contentsScale = scale
            let effect = SpotlightEffect(settings: .init(radius: 20, edgeSoftness: 20), enabled: true)
            effect.attach(to: host)
            effect.update(point: CGPoint(x: -5.25, y: 60.5), time: 1)

            XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 0, y: 60), scale: scale), 0, accuracy: 0.01)
            for x in stride(from: 35.0, through: 41.0, by: 0.5) {
                XCTAssertEqual(try alpha(in: host, at: CGPoint(x: x, y: 60), scale: scale), 0.6, accuracy: 0.02)
            }
            for y in stride(from: 99.0, through: 107.0, by: 0.5) {
                XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 34, y: y), scale: scale), 0.6, accuracy: 0.02)
            }
            effect.update(point: CGPoint(x: -100, y: 60), time: 2)
            XCTAssertNil(host.sublayers?.first?.mask)
            XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 0, y: 60), scale: scale), 0.6, accuracy: 0.02)
        }
    }

    @MainActor func testSpotlightPixelsTransitionFromClearToDim() async throws {
        let host = makeHost()
        let effect = SpotlightEffect(settings: .init(radius: 20, edgeSoftness: 20), enabled: true)
        effect.attach(to: host)
        effect.update(point: CGPoint(x: 100, y: 55), time: 1)

        XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 100, y: 55)), 0, accuracy: 0.01)
        XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 130, y: 55)), 0.3, accuracy: 0.05)
        XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 141, y: 55)), 0.6, accuracy: 0.02)
        XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 300, y: 55)), 0.6, accuracy: 0.02)

        host.isGeometryFlipped = true
        effect.attach(to: host)
        XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 100, y: 184)), 0, accuracy: 0.01)
        XCTAssertEqual(try alpha(in: host, at: CGPoint(x: 100, y: 55)), 0.6, accuracy: 0.02)
    }

    @MainActor func testTransientMarksDisappearAfterTheirAnimationsFinish() async throws {
        guard !NSScreen.screens.isEmpty else { throw XCTSkip("Requires a WindowServer display.") }
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 40, height: 40),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.hasShadow = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 40, height: 40))
        view.wantsLayer = true
        window.contentView = view
        window.orderBack(nil)
        defer { window.close() }

        let host = try XCTUnwrap(view.layer)
        let duration: TimeInterval = 0.5
        let ripple = ClickRippleEffect(settings: .init(duration: duration))
        let trail = TrailEffect(settings: .init(style: .sparkles, lifetime: duration), enabled: true)
        ripple.attach(to: host)
        trail.attach(to: host)
        // Both transient layers stay clipped outside the transparent window.
        let point = CGPoint(x: -100, y: -100)
        ripple.handleClick(button: .left, point: point)
        trail.update(point: point, time: 1)
        XCTAssertEqual(host.sublayers?.compactMap { $0.sublayers?.count }, [1, 1])
        let particle = try XCTUnwrap(host.sublayers?.last?.sublayers?.first)

        let start = CACurrentMediaTime()
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(host.sublayers?.compactMap { $0.sublayers?.count }, [1, 1])
        XCTAssertNotNil(host.sublayers?.first?.sublayers?.first?.presentation())

        let deadline = start + duration + 2
        while (host.sublayers?.first?.sublayers?.isEmpty == false || particle.animation(forKey: "lifetime") != nil),
              CACurrentMediaTime() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(host.sublayers?.first?.sublayers?.isEmpty ?? true)
        XCTAssertNil(particle.animation(forKey: "lifetime"))
        XCTAssertEqual(particle.presentation()?.opacity ?? particle.opacity, 0)
        XCTAssertGreaterThanOrEqual(CACurrentMediaTime() - start, duration - 0.025)
        trail.update(point: CGPoint(x: -101, y: -100), time: 2)
        XCTAssertTrue(host.sublayers?.last?.sublayers?.first === particle)
        XCTAssertEqual(Set(particle.animationKeys() ?? []), ["drift", "lifetime"])
    }

    @MainActor private func imageWidth(of layer: CALayer) throws -> Int {
        let image = try XCTUnwrap(layer.contents) as AnyObject
        guard CFGetTypeID(image) == CGImage.typeID else {
            XCTFail("Expected the layer contents to be a CGImage")
            return 0
        }
        return (image as! CGImage).width
    }

    @MainActor private func alpha(in layer: CALayer, at point: CGPoint, scale: CGFloat = 1) throws -> Double {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -point.x, y: -point.y)
        layer.render(in: context)
        return Double(try XCTUnwrap(context.data).load(fromByteOffset: 3, as: UInt8.self)) / 255
    }

    @MainActor private func makeHost() -> CALayer {
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: 320, height: 240)
        host.contentsScale = 2
        return host
    }
}
