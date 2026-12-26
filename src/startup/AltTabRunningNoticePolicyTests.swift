import XCTest

final class AltTabRunningNoticePolicyTests: XCTestCase {
    private typealias Situation = AltTabRunningNoticePolicy.Situation

    func testTheNoticeShowsOnceKycleIsUsableAndAltTabIsRunning() {
        XCTAssertEqual(AltTabRunningNoticePolicy.verdict(Situation()), .show)
    }

    func testWithoutAltTabRunningThereIsNothingToSay() {
        XCTAssertEqual(AltTabRunningNoticePolicy.verdict(Situation(altTabIsRunning: false)), .stayQuiet)
    }

    func testAUserWhoDeclinedIsNeverAskedAgain() {
        XCTAssertEqual(AltTabRunningNoticePolicy.verdict(Situation(declined: true)), .stayQuiet)
        XCTAssertEqual(AltTabRunningNoticePolicy.verdict(Situation(declined: true, onboardingInProgress: true)), .stayQuiet)
    }

    func testANoticeOnScreenIsNotStackedWithASecondOne() {
        XCTAssertEqual(AltTabRunningNoticePolicy.verdict(Situation(isShowing: true)), .stayQuiet)
    }

    func testOnboardingAndTheSwitcherAreNotInterrupted() {
        XCTAssertEqual(AltTabRunningNoticePolicy.verdict(Situation(onboardingInProgress: true)), .later)
        XCTAssertEqual(AltTabRunningNoticePolicy.verdict(Situation(switcherIsOpen: true)), .later)
    }

    func testTheDeclinedAnswerSurvivesReplacingTheDomain() {
        let suiteName = "com.amanthanvi.kycle.tests.alttab-running-notice"
        let defaults = TestDefaults.make(suiteName)
        PreferencesMigrations.defaults = defaults
        defer {
            PreferencesMigrations.defaults = .standard
            TestDefaults.tearDown(defaults, suiteName)
        }
        XCTAssertNil(PreferencesMigrations.afterReplacingTheDomain[AltTabRunningNoticePolicy.declinedKey], "no answer, nothing to keep")
        defaults.set(true, forKey: AltTabRunningNoticePolicy.declinedKey)
        XCTAssertEqual(PreferencesMigrations.afterReplacingTheDomain[AltTabRunningNoticePolicy.declinedKey], true)
    }
}
