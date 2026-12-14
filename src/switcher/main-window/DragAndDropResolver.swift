import Cocoa

/// The tap only owns releases for downs it consumed in this switcher session.
/// A drag or pan can have started in another app before the switcher appeared.
struct MousePresses {
    enum Target {
        case background
        case outside
        case control(NSView, AnyObject)
    }

    enum Action: Equatable {
        case forward
        case consume
        case dismiss
        case click(NSView, button: Int64)
    }

    /// Core Graphics gives a matching down and up the same event number.
    /// A second press of the same button can arrive before the first release.
    private struct PressID: Hashable {
        let button: Int64
        let number: Int64
    }

    private var consumed = [PressID: Target]()

    /// A delayed callback can run after the pointer moved to another window.
    /// Use the recorded AppKit screen point for every hit test. A nil hit belongs to AppKit.
    mutating func route(_ event: CGEvent, hitTest: (Int64, NSPoint) -> Target?) -> Action {
        let id = PressID(button: event.getIntegerValueField(.mouseEventButtonNumber),
                         number: event.getIntegerValueField(.mouseEventNumber))
        switch event.type {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                let target = hitTest(id.button, event.unflippedLocation)
                consumed[id] = target
                return target == nil ? .forward : .consume
            case .leftMouseUp, .rightMouseUp, .otherMouseUp:
                guard let down = consumed.removeValue(forKey: id) else { return .forward }
                guard let up = hitTest(id.button, event.unflippedLocation) else { return .consume }
                return release(down, up, button: id.button)
            default: return .forward
        }
    }

    private func release(_ down: Target, _ up: Target, button: Int64) -> Action {
        switch (down, up) {
            case (.background, .outside), (.outside, .outside):
                return button == CGMouseButton.left.rawValue ? .dismiss : .consume
            case let (.control(view, window), .control(currentView, currentWindow)):
                // Both tiles and traffic lights can be reassigned while a button is held.
                guard view === currentView, window === currentWindow else { return .consume }
                return .click(view, button: button)
            default: return .consume
        }
    }
}

/// AppKit's drag destination uses these decisions for targeting, timing and accepting files.
enum DragAndDropResolver {
    enum DragOver: Equatable {
        case noTarget
        case inDeadzone
        case track(restartTimer: Bool)
    }

    /// A file already in flight when the switcher opens can be dropped immediately.
    /// Wait for deliberate movement before selecting a tile or starting its timer.
    static func dragOver(hasTarget: Bool, pastDeadzone: Bool, targetChanged: Bool, movedBeyondResetRadius: Bool) -> DragOver {
        guard hasTarget else { return .noTarget }
        guard pastDeadzone else { return .inDeadzone }
        return .track(restartTimer: targetChanged || movedBeyondResetRadius)
    }

    /// Small movements within one tile leave the timer running.
    static func movedBeyondResetRadius(from anchor: CGPoint?, to location: CGPoint, resetRadius: CGFloat) -> Bool {
        guard let anchor else { return true }
        return hypot(location.x - anchor.x, location.y - anchor.y) >= resetRadius
    }

    static func canDrop(hasTarget: Bool, hasWindow: Bool, hasAppBundleURL: Bool, urlCount: Int) -> Bool {
        hasTarget && hasWindow && hasAppBundleURL && urlCount > 0
    }
}
