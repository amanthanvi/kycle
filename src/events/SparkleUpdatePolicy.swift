import Foundation

/// The order in which Kycle's update policy is written into Sparkle's two settings. Sparkle drops a write to
/// `automaticallyDownloadsUpdates` while automatic checks are off: `-[SPUUpdaterSettings
/// setAutomaticallyDownloadsUpdates:]` returns early unless `allowsAutomaticUpdates`, which is
/// `automaticallyChecksForUpdates` when Info.plist sets no `SUAllowsAutomaticUpdates`, as Kycle's does not. So the
/// downloads write goes while checks are on: after turning them on, before turning them off.
enum SparkleUpdatePolicy {
    enum Write: Equatable {
        case automaticallyChecksForUpdates(Bool)
        case automaticallyDownloadsUpdates(Bool)
    }

    static func writes(automaticallyChecks: Bool, automaticallyDownloads: Bool) -> [Write] {
        let checks = Write.automaticallyChecksForUpdates(automaticallyChecks)
        let downloads = Write.automaticallyDownloadsUpdates(automaticallyDownloads)
        return automaticallyChecks ? [checks, downloads] : [downloads, checks]
    }
}
