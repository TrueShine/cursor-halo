import AppKit
import HaloEffects

public struct OverlayMouseEvent {
    public let globalLocation: CGPoint
    public let clickButton: CursorButton?

    @MainActor public init(_ event: NSEvent) {
        self.init(type: event.type, locationInWindow: event.locationInWindow,
                  convertToScreen: event.window?.convertPoint(toScreen:))
    }

    init(type: NSEvent.EventType, locationInWindow: CGPoint, convertToScreen: ((CGPoint) -> CGPoint)? = nil) {
        globalLocation = convertToScreen?(locationInWindow) ?? locationInWindow
        switch type {
        case .leftMouseDown: clickButton = .left
        case .rightMouseDown: clickButton = .right
        default: clickButton = nil
        }
    }
}
