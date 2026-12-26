import Foundation

/// Whether to tell the user that AltTab runs alongside Kycle, decided from facts `AltTabRunningNotice` gathers.
/// Accepting the offer to quit AltTab is not stored: it says Kycle should be the switcher, so AltTab coming back
/// gets the same offer. Declining is stored under `declinedKey` and silences the notice for good.
enum AltTabRunningNoticePolicy {
    /// Not an owned preference, so `Preferences.all` and the settings file never carry it. It survives "Reset
    /// settings" through `PreferencesMigrations.afterReplacingTheDomain`, and a settings file import like all but settings.
    static let declinedKey = "altTabRunningNoticeDeclined"

    enum Verdict: Equatable {
        case stayQuiet
        /// Onboarding or the switcher owns the screen; decide again once it is done.
        case later
        case show
    }

    struct Situation {
        var altTabIsRunning = true
        var declined = false
        var launchFinished = true
        var isShowing = false
        var onboardingInProgress = false
        var switcherIsOpen = false
    }

    static func verdict(_ s: Situation) -> Verdict {
        guard s.altTabIsRunning, !s.declined, s.launchFinished, !s.isShowing else { return .stayQuiet }
        guard !s.onboardingInProgress, !s.switcherIsOpen else { return .later }
        return .show
    }

    /// A build of Kycle that still carries AltTab's identifier would find itself, so it finds nothing.
    static func isAltTab(_ bundleIdentifier: String?, ownBundleIdentifier: String) -> Bool {
        bundleIdentifier == AltTabSettingsImport.bundleIdentifier && ownBundleIdentifier != AltTabSettingsImport.bundleIdentifier
    }
}
