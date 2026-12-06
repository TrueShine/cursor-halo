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

        effect.settings.shape = .disc
        XCTAssertEqual(shape.path?.boundingBoxOfPath.width, 56)
        XCTAssertNotNil(shape.fillColor)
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

    @MainActor func testSpotlightUsesCutoutAndCachesItsGradientDuringMotion() async throws {
        let host = makeHost()
        let effect = SpotlightEffect(settings: .init(radius: 40, edgeSoftness: 0, fadeDuration: 0))
        effect.attach(to: host)
        effect.update(point: CGPoint(x: 50, y: 50), time: 1)
        let surface = try XCTUnwrap(host.sublayers?.first)
        XCTAssertEqual(surface.opacity, 0)

        effect.setEnabled(true)
        let mask = try XCTUnwrap(surface.mask)
        let outside = try XCTUnwrap(mask.sublayers?.first as? CAShapeLayer)
        let path = try XCTUnwrap(outside.path)
        XCTAssertFalse(path.contains(CGPoint(x: 80, y: 50), using: .evenOdd))
        XCTAssertTrue(path.contains(CGPoint(x: 100, y: 50), using: .evenOdd))
        XCTAssertEqual(surface.backgroundColor?.alpha ?? 0, 0.6, accuracy: 0.01)

        effect.settings.edgeSoftness = 12
        let edge = try XCTUnwrap(mask.sublayers?.last)
        let gradient = try XCTUnwrap(edge.contents) as AnyObject
        XCTAssertEqual(CFGetTypeID(gradient), CGImage.typeID)
        XCTAssertFalse(edge.isHidden)
        effect.update(point: CGPoint(x: 80, y: 50), time: 2)
        XCTAssertTrue(gradient === (try XCTUnwrap(edge.contents) as AnyObject))
        XCTAssertEqual(edge.position, CGPoint(x: 80, y: 50))

        host.bounds.size.width = 400
        effect.attach(to: host)
        XCTAssertEqual(mask.bounds.size.width, 400)
        effect.clearCursor()
        XCTAssertNil(surface.mask)
        effect.setEnabled(false)
        XCTAssertEqual(surface.opacity, 0)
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
        XCTAssertEqual(segment.lineWidth, 8)
        XCTAssertEqual(segment.path?.boundingBoxOfPath.width, 5)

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

    @MainActor func testTransientLayersAreRemovedAfterTheirAnimationsFinish() async throws {
        let host = makeHost()
        let ripple = ClickRippleEffect(settings: .init(duration: 0.02))
        let trail = TrailEffect(settings: .init(style: .sparkles, lifetime: 0.02), enabled: true)
        ripple.attach(to: host)
        trail.attach(to: host)
        ripple.handleClick(button: .left, point: CGPoint(x: 20, y: 20))
        trail.update(point: CGPoint(x: 20, y: 20), time: 1)
        XCTAssertEqual(host.sublayers?.compactMap { $0.sublayers?.count }, [1, 1])

        CATransaction.flush()
        let deadline = CACurrentMediaTime() + 1
        while host.sublayers?.contains(where: { !($0.sublayers?.isEmpty ?? true) }) == true,
              CACurrentMediaTime() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(host.sublayers?.allSatisfy { $0.sublayers?.isEmpty ?? true } == true)
    }

    @MainActor private func alpha(in layer: CALayer, at point: CGPoint) throws -> Double {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        ))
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
