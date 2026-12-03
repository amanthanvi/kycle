import XCTest

final class SparkleUpdatePolicyTests: XCTestCase {
    /// Sparkle's two settings as `SPUUpdaterSettings.m` keeps them, without `SUAllowsAutomaticUpdates` in Info.plist:
    /// a downloads write is dropped while checks are off, and downloads are on only while checks are on too.
    private struct Sparkle {
        var checks: Bool
        /// `SUAutomaticallyUpdate` in the defaults.
        var storedDownloads: Bool
        var downloads: Bool { checks && storedDownloads }

        mutating func apply(_ write: SparkleUpdatePolicy.Write) {
            switch write {
            case .automaticallyChecksForUpdates(let on): checks = on
            case .automaticallyDownloadsUpdates(let on): if checks { storedDownloads = on }
            }
        }

        /// How `UserDefaultsEvents` reads the policy back from Sparkle at launch.
        var policy: String { downloads ? "auto-install" : checks ? "check" : "off" }
    }

    private let policies = [("off", false, false), ("check", true, false), ("auto-install", true, true)]

    /// Whatever Sparkle held before, including a stored downloads flag left from an earlier auto-install, every policy
    /// lands as chosen and reads back the same at the next launch.
    func testEveryPolicyLandsFromEveryStartingState() {
        for checks in [false, true] {
            for storedDownloads in [false, true] {
                for (name, automaticallyChecks, automaticallyDownloads) in policies {
                    var sparkle = Sparkle(checks: checks, storedDownloads: storedDownloads)
                    SparkleUpdatePolicy.writes(automaticallyChecks: automaticallyChecks, automaticallyDownloads: automaticallyDownloads)
                        .forEach { sparkle.apply($0) }
                    XCTAssertEqual(sparkle.policy, name, "from checks:\(checks) stored downloads:\(storedDownloads)")
                }
            }
        }
    }

    /// Turning auto-install off clears Sparkle's stored downloads flag as well, so checks turned back on by anything
    /// other than this policy do not bring automatic installs back with them.
    func testTurningAutoInstallOffLeavesNoDownloadsFlagBehind() {
        var sparkle = Sparkle(checks: true, storedDownloads: true)
        SparkleUpdatePolicy.writes(automaticallyChecks: false, automaticallyDownloads: false).forEach { sparkle.apply($0) }
        XCTAssertFalse(sparkle.storedDownloads)
        sparkle.apply(.automaticallyChecksForUpdates(true))
        XCTAssertEqual(sparkle.policy, "check")
    }
}
