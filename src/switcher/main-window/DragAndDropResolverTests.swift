import XCTest
import Cocoa

/// Synthetic events exercise the same routing as the global tap without posting input to the desktop.
final class DragAndDropResolverTests: XCTestCase {

    // MARK: - Drag targeting

    func testNoTargetReportsNoDrop() {
        XCTAssertEqual(DragAndDropResolver.dragOver(hasTarget: false, pastDeadzone: true, targetChanged: true, movedBeyondResetRadius: true), .noTarget)
    }

    func testTargetInDeadzoneLinksWithoutSelecting() {
        XCTAssertEqual(DragAndDropResolver.dragOver(hasTarget: true, pastDeadzone: false, targetChanged: true, movedBeyondResetRadius: true), .inDeadzone)
    }

    func testTargetChangeArmsTimer() {
        XCTAssertEqual(DragAndDropResolver.dragOver(hasTarget: true, pastDeadzone: true, targetChanged: true, movedBeyondResetRadius: false), .track(restartTimer: true))
    }

    func testSameTargetWithinRadiusKeepsTimerRunning() {
        XCTAssertEqual(DragAndDropResolver.dragOver(hasTarget: true, pastDeadzone: true, targetChanged: false, movedBeyondResetRadius: false), .track(restartTimer: false))
    }

    func testSameTargetBeyondRadiusRearmsTimer() {
        XCTAssertEqual(DragAndDropResolver.dragOver(hasTarget: true, pastDeadzone: true, targetChanged: false, movedBeyondResetRadius: true), .track(restartTimer: true))
    }

    // MARK: - Timer reset radius

    func testNoAnchorAlwaysRearms() {
        XCTAssertTrue(DragAndDropResolver.movedBeyondResetRadius(from: nil, to: CGPoint(x: 0, y: 0), resetRadius: 5))
    }

    func testWithinResetRadiusDoesNotRearm() {
        XCTAssertFalse(DragAndDropResolver.movedBeyondResetRadius(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 4, y: 0), resetRadius: 5))
    }

    func testAtResetRadiusRearms() {
        XCTAssertTrue(DragAndDropResolver.movedBeyondResetRadius(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 5, y: 0), resetRadius: 5))
        XCTAssertTrue(DragAndDropResolver.movedBeyondResetRadius(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 3, y: 4), resetRadius: 5))
    }

    func testBeyondResetRadiusRearms() {
        XCTAssertTrue(DragAndDropResolver.movedBeyondResetRadius(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 20, y: 10), resetRadius: 5))
    }

    // MARK: - Mouse presses

    private func mouse(_ type: CGEventType, _ button: CGMouseButton = .left, at point: CGPoint = .zero, number: Int64 = 0) -> CGEvent {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)!
        event.setIntegerValueField(.mouseEventNumber, value: number)
        return event
    }

    func testPassesThroughMouseUpForUnseenDown() {
        var presses = MousePresses()
        for event in [mouse(.leftMouseUp), mouse(.rightMouseUp, .right), mouse(.otherMouseUp, .center)] {
            XCTAssertEqual(presses.route(event) { _, _ in
                XCTFail("A foreign gesture should skip hit testing")
                return .background
            }, .forward)
        }
    }

    func testMenuKeepsReleaseAfterItCloses() {
        var presses = MousePresses()
        let down = mouse(.otherMouseDown, .center)
        let up = mouse(.otherMouseUp, .center)
        XCTAssertEqual(presses.route(down) { _, _ in nil }, .forward)
        XCTAssertEqual(presses.route(up) { _, _ in .background }, .forward)
        XCTAssertEqual(presses.route(down) { _, _ in .background }, .consume)
        XCTAssertEqual(presses.route(up) { _, _ in nil }, .consume)
        XCTAssertEqual(presses.route(up) { _, _ in .background }, .forward)
    }

    func testMenuReleaseCannotFinishAnotherMiddleClick() {
        var presses = MousePresses()
        let tile = NSView()
        let hit: MousePresses.Target = .control(tile, NSObject())
        XCTAssertEqual(presses.route(mouse(.otherMouseDown, .center, number: 201)) { _, _ in nil }, .forward)
        XCTAssertEqual(presses.route(mouse(.otherMouseDown, .center, number: 202)) { _, _ in hit }, .consume)
        XCTAssertEqual(presses.route(mouse(.otherMouseUp, .center, number: 201)) { _, _ in hit }, .forward)
        XCTAssertEqual(presses.route(mouse(.otherMouseUp, .center, number: 202)) { _, _ in hit }, .click(tile, button: 2))
    }

    func testOverlappingPressesKeepTheirOwnTargets() {
        var presses = MousePresses()
        let a = NSView()
        let b = NSView()
        let first: MousePresses.Target = .control(a, NSObject())
        let second: MousePresses.Target = .control(b, NSObject())
        XCTAssertEqual(presses.route(mouse(.leftMouseDown, number: 1)) { _, _ in first }, .consume)
        XCTAssertEqual(presses.route(mouse(.leftMouseDown, number: 2)) { _, _ in second }, .consume)
        XCTAssertEqual(presses.route(mouse(.leftMouseUp, number: 1)) { _, _ in first }, .click(a, button: 0))
        XCTAssertEqual(presses.route(mouse(.leftMouseUp, number: 2)) { _, _ in second }, .click(b, button: 0))
    }

    func testSimultaneousButtonsHaveSeparateOwners() {
        var presses = MousePresses()
        let tile = NSView()
        let window = NSObject()
        let hit: MousePresses.Target = .control(tile, window)
        XCTAssertEqual(presses.route(mouse(.otherMouseDown, .center)) { _, _ in hit }, .consume)
        XCTAssertEqual(presses.route(mouse(.leftMouseDown)) { _, _ in .outside }, .consume)
        XCTAssertEqual(presses.route(mouse(.rightMouseDown, .right)) { _, _ in nil }, .forward)
        XCTAssertEqual(presses.route(mouse(.leftMouseUp)) { _, _ in .outside }, .dismiss)
        XCTAssertEqual(presses.route(mouse(.rightMouseUp, .right)) { _, _ in .outside }, .forward)
        XCTAssertEqual(presses.route(mouse(.otherMouseUp, .center)) { _, _ in hit }, .click(tile, button: 2))
    }

    func testDelayedMouseEventsUseTheirRecordedScreenPoints() {
        var presses = MousePresses()
        let down = mouse(.otherMouseDown, .center, at: CGPoint(x: -120, y: 80))
        let up = mouse(.otherMouseUp, .center, at: CGPoint(x: 390, y: 240))
        let tile = NSView()
        let first = NSObject()
        let second = NSObject()
        var points = [CGPoint]()
        func hitTest(_ button: Int64, _ point: CGPoint) -> MousePresses.Target? {
            points.append(point)
            return .control(tile, point.x < 0 ? first : second)
        }
        XCTAssertEqual(presses.route(down, hitTest: hitTest), .consume)
        XCTAssertEqual(presses.route(up, hitTest: hitTest), .consume)
        XCTAssertEqual(points, [down.unflippedLocation, up.unflippedLocation])
    }

    func testPressOnlyMatchesTheSameControlAndWindow() {
        var presses = MousePresses()
        let tile = NSView()
        let window = NSObject()
        let hit: MousePresses.Target = .control(tile, window)
        func click(_ release: MousePresses.Target?) -> MousePresses.Action {
            XCTAssertEqual(presses.route(mouse(.leftMouseDown)) { _, _ in hit }, .consume)
            return presses.route(mouse(.leftMouseUp)) { _, _ in release }
        }
        XCTAssertEqual(click(hit), .click(tile, button: 0))
        XCTAssertEqual(click(.control(tile, NSObject())), .consume)
        XCTAssertEqual(click(.control(NSView(), window)), .consume)
        XCTAssertEqual(click(.outside), .consume)
        XCTAssertEqual(click(nil), .consume)
    }

    // MARK: - Drop validity

    func testDropNeedsTargetWindowBundleAndUrls() {
        XCTAssertTrue(DragAndDropResolver.canDrop(hasTarget: true, hasWindow: true, hasAppBundleURL: true, urlCount: 1))
    }

    func testNoTargetRejectsDrop() {
        XCTAssertFalse(DragAndDropResolver.canDrop(hasTarget: false, hasWindow: true, hasAppBundleURL: true, urlCount: 1))
    }

    func testNoWindowRejectsDrop() {
        XCTAssertFalse(DragAndDropResolver.canDrop(hasTarget: true, hasWindow: false, hasAppBundleURL: true, urlCount: 1))
    }

    func testNoBundleUrlRejectsDrop() {
        XCTAssertFalse(DragAndDropResolver.canDrop(hasTarget: true, hasWindow: true, hasAppBundleURL: false, urlCount: 1))
    }

    func testNoUrlsRejectsDrop() {
        XCTAssertFalse(DragAndDropResolver.canDrop(hasTarget: true, hasWindow: true, hasAppBundleURL: true, urlCount: 0))
    }

    // MARK: - Drag sequences

    func testUseCaseDragPresentWhenSwitcherAppears() {
        XCTAssertEqual(DragAndDropResolver.dragOver(hasTarget: true, pastDeadzone: false, targetChanged: true, movedBeyondResetRadius: true), .inDeadzone)
        XCTAssertEqual(DragAndDropResolver.dragOver(hasTarget: true, pastDeadzone: true, targetChanged: true, movedBeyondResetRadius: true), .track(restartTimer: true))
    }

    func testUseCaseDropOnTileConcludes() {
        var presses = MousePresses()
        XCTAssertEqual(presses.route(mouse(.leftMouseUp)) { _, _ in .background }, .forward)
        XCTAssertTrue(DragAndDropResolver.canDrop(hasTarget: true, hasWindow: true, hasAppBundleURL: true, urlCount: 1))
    }

    func testUseCaseReleaseOnPaddingEndsDragWithoutOpening() {
        var presses = MousePresses()
        XCTAssertEqual(presses.route(mouse(.leftMouseUp)) { _, _ in .background }, .forward)
        XCTAssertFalse(DragAndDropResolver.canDrop(hasTarget: false, hasWindow: false, hasAppBundleURL: false, urlCount: 1))
    }

    func testUseCaseAutoSelectTimerSurvivesJitterButRearmsOnMove() {
        XCTAssertEqual(DragAndDropResolver.dragOver(hasTarget: true, pastDeadzone: true, targetChanged: false, movedBeyondResetRadius: false), .track(restartTimer: false))
        XCTAssertEqual(DragAndDropResolver.dragOver(hasTarget: true, pastDeadzone: true, targetChanged: false, movedBeyondResetRadius: true), .track(restartTimer: true))
    }
}
