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

    func testTurningAutoInstallOffLeavesNoDownloadsFlagBehind() {
        var sparkle = Sparkle(checks: true, storedDownloads: true)
        SparkleUpdatePolicy.writes(automaticallyChecks: false, automaticallyDownloads: false).forEach { sparkle.apply($0) }
        XCTAssertFalse(sparkle.storedDownloads)
    }
}
