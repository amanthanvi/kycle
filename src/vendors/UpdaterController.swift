import Cocoa
import Sparkle

/// Sparkle's `SPUStandardUpdaterController`, which can't be given a user driver, with ours in its place. Main thread only.
final class UpdaterController {
    let updater: SPUUpdater
    private let userDriver = UpdaterUserDriver(hostBundle: .main, delegate: nil)

    /// Sparkle references `delegate` weakly.
    init(delegate: SPUUpdaterDelegate) {
        updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: userDriver, delegate: delegate)
    }

    /// Does nothing once started. It only fails in a build whose Sparkle settings are wrong.
    func startUpdater() {
        do { try updater.start() } catch {
            Logger.error { "The updater failed to start: \(error)" }
            userDriver.showUpdaterError(error) {}
        }
    }

    // periphery:ignore:parameters sender - same signature as Sparkle's controller
    func checkForUpdates(_ sender: Any?) {
        updater.checkForUpdates()
    }
}

/// Sparkle calls its user driver from main-queue blocks, and these three run an app-modal alert before they return. What
/// follows an alert waits for `acknowledgement`, not for the return, so each can open a moment later.
private final class UpdaterUserDriver: SPUStandardUserDriver {
    override func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        RunLoop.performOutsideMainQueue { super.showUpdaterError(error, acknowledgement: acknowledgement) }
    }

    override func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        RunLoop.performOutsideMainQueue { super.showUpdateNotFoundWithError(error, acknowledgement: acknowledgement) }
    }

    override func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        RunLoop.performOutsideMainQueue { super.showUpdateInstalledAndRelaunched(relaunched, acknowledgement: acknowledgement) }
    }
}
