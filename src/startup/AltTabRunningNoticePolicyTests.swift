import XCTest

final class AltTabRunningNoticePolicyTests: XCTestCase {
    private typealias Situation = AltTabRunningNoticePolicy.Situation

    func testTheNoticeShowsOnceKycleIsUsableAndAltTabIsRunning() {
        XCTAssertEqual(AltTabRunningNoticePolicy.verdict(Situation()), .show)
    }

    func testWithoutAltTabRunningThereIsNothingToSay() {
        XCTAssertEqual(AltTabRunningNoticePolicy.verdict(Situation(altTabIsRunning: false)), .stayQuiet)
    }

    func testNothingShowsBeforeLaunchHasFinished() {
        XCTAssertEqual(AltTabRunningNoticePolicy.verdict(Situation(launchFinished: false)), .stayQuiet)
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

    func testOnlyAnotherAppCarryingAltTabsIdentifierCounts() {
        let altTab = AltTabSettingsImport.bundleIdentifier
        XCTAssertTrue(AltTabRunningNoticePolicy.isAltTab(altTab, ownBundleIdentifier: "com.amanthanvi.kycle"))
        XCTAssertFalse(AltTabRunningNoticePolicy.isAltTab("com.apple.finder", ownBundleIdentifier: "com.amanthanvi.kycle"))
        XCTAssertFalse(AltTabRunningNoticePolicy.isAltTab(nil, ownBundleIdentifier: "com.amanthanvi.kycle"))
        XCTAssertFalse(AltTabRunningNoticePolicy.isAltTab(altTab, ownBundleIdentifier: altTab), "a build still carrying AltTab's identifier would find itself")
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
        XCTAssertFalse(Preferences.ownedKeys.contains(AltTabRunningNoticePolicy.declinedKey), "not exported or imported as a setting")
    }
}
