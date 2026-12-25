import XCTest
import Cocoa

final class OnActionExtensionTests: XCTestCase {

    // MARK: - Getter round-trip

    func testGetterReturnsNilWhenUnset() {
        let control = NSControl()
        XCTAssertNil(control.onAction)
    }

    func testGetterReturnsClosureAfterSet() {
        let control = NSControl()
        control.onAction = { _ in }
        XCTAssertNotNil(control.onAction,
            "regression: getter must return the stored closure")
    }

    func testGetterReturnsSameClosureThatSetterStored() {
        let control = NSControl()
        var calls = 0
        control.onAction = { _ in calls += 1 }
        control.onAction?(control)
        XCTAssertEqual(calls, 1)
    }

    // MARK: - Target/action plumbing

    func testSetterConfiguresTargetAndAction() {
        let control = NSControl()
        control.onAction = { _ in }
        XCTAssertNotNil(control.target)
        XCTAssertNotNil(control.action)
    }

    func testSetterReplacesPreviousClosure() {
        let control = NSControl()
        var firstCalls = 0
        var secondCalls = 0
        control.onAction = { _ in firstCalls += 1 }
        control.onAction = { _ in secondCalls += 1 }
        control.onAction?(control)
        XCTAssertEqual(firstCalls, 0, "old closure should not fire after a new one is set")
        XCTAssertEqual(secondCalls, 1)
    }

    /// AppKit invokes the wired action via the target/action pair, NOT by calling the stored
    /// closure directly. The other tests exercise the getter path (`control.onAction?(c)`); this
    /// pins the `SelectorWrapper.callClosure` indirection that is what AppKit actually triggers
    /// when a click hits the control.
    func testActionFiresClosureViaTargetActionPlumbing() {
        let control = NSControl()
        var calls = 0
        var receivedSender: AnyObject? = nil
        control.onAction = { sender in
            calls += 1
            receivedSender = sender
        }
        // AppKit's real call site is `[target performSelector:action with:sender]`. Using
        // perform(_:with:) here matches what the runtime does, going through SelectorWrapper.
        _ = control.target?.perform(control.action!, with: control)
        XCTAssertEqual(calls, 1,
            "SelectorWrapper.callClosure must forward the target/action invocation to the stored closure.")
        XCTAssertTrue(receivedSender === control,
            "The sender forwarded to the closure must be the control AppKit invoked the action on.")
    }

    func testSettingNilClearsTargetAndAction() {
        let control = NSControl()
        control.onAction = { _ in }
        control.onAction = nil
        XCTAssertNil(control.target)
        XCTAssertNil(control.action)
        XCTAssertNil(control.onAction)
    }
}
