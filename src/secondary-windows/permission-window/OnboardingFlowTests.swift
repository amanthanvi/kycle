import XCTest

final class OnboardingFlowTests: XCTestCase {
    func testInterruptedFirstLaunchResumesOnlyBeforeTheFirstSwitch() {
        XCTAssertEqual(OnboardingFlow.launch(fresh: true, shortcutUsed: false), .shortcut)
        XCTAssertEqual(OnboardingFlow.launch(fresh: true, shortcutUsed: true), .complete)
    }

    func testImportedAndUpgradedSettingsStillOpenOnce() {
        XCTAssertEqual(OnboardingFlow.launch(fresh: false, shortcutUsed: false), .settings)
        XCTAssertEqual(OnboardingFlow.launch(fresh: false, shortcutUsed: true), .settings)
    }

    func testDoneAndAppearanceDoNotRequireTheShortcut() {
        for exit in [OnboardingFlow.Exit.done, .appearance] {
            var exits = [OnboardingFlow.Exit]()
            let lesson = OnboardingFlow { exits.append($0) }
            lesson.dismiss(exit)
            lesson.dismiss(.done)
            XCTAssertFalse(lesson.canPresent)
            XCTAssertEqual(exits, [exit])
        }
    }

    func testSummonBlocksLatePresentationAndDiscoveryOnlyForThatSwitch() {
        var exits = [OnboardingFlow.Exit]()
        let lesson = OnboardingFlow { exits.append($0) }
        let first = SearchDiscoveryPolicy.Opportunity()
        let next = SearchDiscoveryPolicy.Opportunity()
        lesson.switcherWasSummoned(first)
        XCTAssertFalse(lesson.canPresent)
        XCTAssertFalse(first.schedule())
        lesson.dismiss(.appearance)
        lesson.switcherDidShowOrDismiss()
        lesson.switcherDidShowOrDismiss()
        lesson.switcherWasSummoned(next)
        XCTAssertTrue(next.schedule())
        XCTAssertTrue(exits.isEmpty)
        drainMainQueue()
        XCTAssertFalse(lesson.canPresent)
        XCTAssertEqual(exits, [.done])
    }

    func testQuickDismissalCompletesAfterFocusWithoutWaitingForDisplay() {
        var exits = [OnboardingFlow.Exit]()
        let lesson = OnboardingFlow { exits.append($0) }
        lesson.switcherWasSummoned(SearchDiscoveryPolicy.Opportunity())
        drainMainQueue()
        XCTAssertTrue(exits.isEmpty)
        lesson.switcherDidShowOrDismiss()
        XCTAssertTrue(exits.isEmpty)
        drainMainQueue()
        XCTAssertFalse(lesson.canPresent)
        XCTAssertEqual(exits, [.done])
    }

    func testReplacementCancelsAQueuedCompletion() {
        let lesson = OnboardingFlow { _ in XCTFail("Discarded onboarding cannot mark its replacement complete") }
        lesson.switcherWasSummoned(SearchDiscoveryPolicy.Opportunity())
        lesson.switcherDidShowOrDismiss()
        lesson.cancel()
        drainMainQueue()
        XCTAssertFalse(lesson.canPresent)
    }

    private func drainMainQueue() {
        let drained = expectation(description: "deferred cleanup")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 1)
    }
}
