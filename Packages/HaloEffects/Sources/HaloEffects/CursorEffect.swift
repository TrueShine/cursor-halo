import Foundation
import QuartzCore

public enum CursorButton: String, Codable, Sendable {
    case left, right, other
}

/// A renderer for one display. Points are in overlay-local logical points.
@MainActor public protocol CursorEffect: AnyObject {
    var isEnabled: Bool { get }
    func attach(to layer: CALayer)
    func detach()
    /// Pass a monotonically increasing time in seconds with each mouse event.
    func update(point: CGPoint, time: TimeInterval)
    func handleClick(button: CursorButton, point: CGPoint)
    /// Call when the cursor leaves this overlay.
    func clearCursor()
    func setEnabled(_ enabled: Bool)
}

public extension CursorEffect {
    func handleClick(button: CursorButton, point: CGPoint) {}
    func clearCursor() {}
}

public enum OverlayCoordinates {
    /// Converts AppKit screen coordinates using the display's frame in points.
    /// The screen's top edge is included and its bottom edge is excluded.
    public static func localPoint(
        fromScreen point: CGPoint, in frame: CGRect, flipped: Bool = false
    ) -> CGPoint? {
        guard point.isFinite, frame.origin.isFinite, frame.width.isFinite, frame.height.isFinite,
              NSMouseInRect(point, frame, false) else { return nil }
        return CGPoint(
            x: point.x - frame.minX,
            y: flipped ? frame.maxY - point.y : point.y - frame.minY
        )
    }
}

extension CGPoint {
    var isFinite: Bool { x.isFinite && y.isFinite }
}

@MainActor final class EffectLayer {
    let layer: CALayer

    init(name: String) {
        layer = CALayer()
        layer.name = name
        layer.masksToBounds = true
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
    }

    func attach(to parent: CALayer) {
        withoutImplicitAnimations {
            layer.frame = parent.bounds
            layer.contentsScale = parent.contentsScale
            layer.isGeometryFlipped = parent.isGeometryFlipped
            if layer.superlayer !== parent {
                parent.addSublayer(layer)
            }
        }
    }

    func detach() {
        layer.removeFromSuperlayer()
    }
}

@MainActor func withoutImplicitAnimations(_ changes: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    changes()
}

func clamped(_ value: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
    value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
}

func circle(center: CGPoint, diameter: CGFloat) -> CGRect {
    let radius = diameter / 2
    return CGRect(x: center.x - radius, y: center.y - radius, width: diameter, height: diameter)
}

/// Each transient layer owns its bounded Core Animation animation and removes itself on completion.
@MainActor func animateAndRemove(_ animation: CAAnimation, on layer: CALayer, in parent: CALayer) {
    withoutImplicitAnimations {
        CATransaction.setCompletionBlock { [weak layer] in
            layer?.removeFromSuperlayer()
        }
        parent.addSublayer(layer)
        layer.add(animation, forKey: "lifetime")
    }
}
