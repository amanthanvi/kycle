import Cocoa
import Carbon.HIToolbox.Events

class CursorEvents {
    static func stopForRecovery() {
        shouldBeEnabled = false
        SwitcherSession.current?.mousePresses = MousePresses()
        if let eventTap { CFMachPortInvalidate(eventTap) }
    }

    private static var eventTap: CFMachPort!
    private static var shouldBeEnabled: Bool!
    static var deadZoneInitialPosition: CGPoint?
    static var isAllowedToMouseHover = true

    static func toggle(_ enabled: Bool) {
        guard enabled != shouldBeEnabled else { return }
        shouldBeEnabled = enabled
        if !enabled {
            deadZoneInitialPosition = nil
            SwitcherSession.current?.mousePresses = MousePresses()
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: enabled)
        }
    }

    static func reEnableTapIfNeeded() {
        if CGEvent.reEnableTapIfNeeded(eventTap, wanted: shouldBeEnabled) {
            SwitcherSession.current?.mousePresses = MousePresses()
            Logger.warning { "" }
        }
    }

    static func observe() {
        let eventMask = [CGEventType.leftMouseDown, CGEventType.leftMouseUp, CGEventType.rightMouseDown, CGEventType.rightMouseUp, CGEventType.otherMouseDown, CGEventType.otherMouseUp, CGEventType.mouseMoved].reduce(CGEventMask(0), { $0 | (1 << $1.rawValue) })
        eventTap = CGEvent.createRequiredTap(control: "mouse",
            tap: .cgSessionEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: handleEvent,
            // AppKit hit testing requires the main thread.
            runLoop: CFRunLoopGetMain())
        if eventTap != nil {
            toggle(false)
        }
    }

    private static let handleEvent: CGEventTapCallBack = { _, type, cgEvent, _ in
        switch type {
            case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp:
                guard let session = SwitcherSession.current else { break }
                switch session.mousePresses.route(cgEvent, hitTest: hitTest) {
                    case .forward: return Unmanaged.passUnretained(cgEvent)
                    case .consume: break
                    case .dismiss: App.hideUi()
                    case .click(let control, let button): click(control, button: button)
                }
                return nil
            case .mouseMoved:
                if SwitcherSession.isActive, isAllowedToReactToPointerMovement(cgEvent.location) {
                    TilesView.thumbnailOverView.updateHover(at: cgEvent.unflippedLocation)
                }
            case .tapDisabledByUserInput, .tapDisabledByTimeout:
                SwitcherSession.current?.mousePresses = MousePresses()
                if shouldBeEnabled { CGEvent.tapEnable(tap: eventTap!, enable: true) }
            default: break
        }
        return Unmanaged.passUnretained(cgEvent)
    }

    private static func hitTest(_ button: Int64, at screenPoint: NSPoint) -> MousePresses.Target? {
        guard !ContextMenuEvents.isMenuOpen else { return nil }
        let point = TilesPanel.shared.convertPoint(fromScreen: screenPoint)
        let inside = TilesPanel.shared.contentLayoutRect.contains(point)
        if button == CGMouseButton.right.rawValue { return inside ? nil : .background }
        guard button == CGMouseButton.left.rawValue || button == CGMouseButton.center.rawValue else { return .background }
        if TilesView.hasMarkedText() || SearchDiscoveryHint.shared.contains(screenPoint) || isInsideSearchField(point) {
            return button == CGMouseButton.left.rawValue ? nil : .background
        }
        guard inside else { return .outside }
        let overlay = TilesView.thumbnailOverView
        let location = overlay.convert(point, from: nil)
        if button == CGMouseButton.left.rawValue, let control = overlay.findButton(location), let window = control.destination {
            return .control(control, window)
        }
        guard let tile = overlay.findTarget(location), let window = tile.destination else { return .background }
        return .control(tile, window)
    }

    private static func click(_ control: NSView, button: Int64) {
        if let light = control as? TrafficLightButton {
            light.onClick()
            return
        }
        guard let tile = control as? TileView, let window = tile.destination else { return }
        if button == CGMouseButton.left.rawValue {
            tile.activate()
        } else if button == CGMouseButton.center.rawValue {
            Windows.commitToActionTarget(window, closesOneTab: !window.isWindowlessApp)
            window.isWindowlessApp ? window.application.quit() : window.close()
        }
    }

    private static func isInsideSearchField(_ panelPoint: NSPoint) -> Bool {
        let field = TilesView.searchField
        guard TilesView.isSearchEditing, field.window === TilesPanel.shared else { return false }
        return field.bounds.contains(field.convert(panelPoint, from: nil))
    }

    static func resetDeadzone() {
        deadZoneInitialPosition = nil
        isAllowedToMouseHover = false
    }

    static func isAllowedToReactToPointerMovement(_ location: CGPoint) -> Bool {
        updateDeadzoneSituation(location)
        return isAllowedToMouseHover
    }

    /// when using the trackpad, the user may swipe with a slight mistake. This will create a small cursor movement
    /// we ignore those, as they are not intended. Intended movements will be larger and not ignored
    private static func updateDeadzoneSituation(_ location: CGPoint) {
        guard let deadZoneInitialPosition else {
            deadZoneInitialPosition = location
            isAllowedToMouseHover = false
            return
        }
        let deltaX = location.x - deadZoneInitialPosition.x
        let deltaY = location.y - deadZoneInitialPosition.y
        if hypot(deltaX, deltaY) > 25 { isAllowedToMouseHover = true }
    }
}
