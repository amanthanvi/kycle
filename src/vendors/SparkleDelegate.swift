import Cocoa
import Sparkle

class SparkleDelegate: NSObject, SPUUpdaterDelegate {
    /// Outcome of a Sparkle update check from the app's point of view. We collapse "no update
    /// found" and "check failed" into `.upToDate` because every caller wants the same
    /// fallthrough behavior in both cases.
    enum UpdateCheckResult {
        case updateAvailable(SUAppcastItem)
        case upToDate
    }

    /// Session-scoped cache of the most recent update-check outcome. `nil` until the first
    /// check (any kind — feedback preflight, manual Preferences click, scheduled background)
    /// completes. Memory-only by design: a fresh app launch should re-check once.
    /// Always written through the Sparkle delegate callbacks below, so even a check we
    /// initiated for one purpose populates the cache for any later caller.
    var cachedResult: UpdateCheckResult?

    /// One-shot completion handler used by callers that want to drive UI (e.g. the feedback
    /// window's spinner). Cleared as soon as it fires, so each request gets exactly one
    /// callback. The cache update is independent of this listener — even if no one's
    /// subscribed, the result still lands in `cachedResult`.
    var onNextCheckCompletion: ((UpdateCheckResult) -> Void)?

    /// The feed is a release asset of the latest GitHub release. Until a release exists the request fails:
    /// a scheduled check stays silent (Sparkle only reports errors to the user once it has shown an update),
    /// a manual check shows Sparkle's "update error" alert, and the feedback preflight resolves as `.upToDate`
    /// through `didAbortWithError`. No feed parameters and no system profile are sent (`SUEnableSystemProfiling`
    /// is off in Info.plist), so the request carries nothing beyond Sparkle's User-Agent.
    func feedURLString(for updater: SPUUpdater) -> String? {
        return Endpoints.appcastUrl
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        store(.updateAvailable(item))
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        store(.upToDate)
    }

    /// Also fires after a valid update was found (e.g. the user cancels its installation); that result stands.
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        if case .updateAvailable = cachedResult { return }
        store(.upToDate)
    }

    private func store(_ result: UpdateCheckResult) {
        cachedResult = result
        let cb = onNextCheckCompletion
        onNextCheckCompletion = nil
        cb?(result)
    }
}
