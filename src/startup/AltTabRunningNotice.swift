import Cocoa

/// Tells the user, once Kycle is usable, that AltTab is running too and offers to quit it. The only thing Kycle
/// ever does to AltTab is `NSRunningApplication.terminate()`, the same polite request as its Quit menu item;
/// AltTab's settings, login item and bundle are left alone. The decisions are `AltTabRunningNoticePolicy`'s.
enum AltTabRunningNotice {
    private static var launchFinished = false
    private static var isShowing = false
    private static var isPending = false
    /// Lets the window the switcher or onboarding just focused settle before an alert takes focus from it.
    private static let settleDelay = DispatchTimeInterval.seconds(1)

    /// Called once launch has put up its own first-launch surfaces, so the notice follows them: a sheet on the
    /// first-launch Settings window, or a wait for onboarding to end.
    static func launchDidFinish() {
        guard isEnabled else { return }
        launchFinished = true
        evaluate(nil)
    }

    /// Called by the running-applications observer with the apps that outlived its debounce, so AltTab starting
    /// later (at login, by hand) gets the offer too.
    static func appsLaunched(_ apps: [NSRunningApplication]) {
        guard launchFinished, !declined else { return }
        evaluate(apps)
    }

    /// Called by the running-applications observer with the apps that quit. AltTab's quit turns the native
    /// command+tab back on for the whole session, so Kycle writes its own state again (`NativeCommandTabPolicy`).
    static func appsQuit(_ apps: [NSRunningApplication]) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard NativeCommandTabPolicy.reappliesAfterQuitOf(apps.map(\.bundleIdentifier), ownBundleIdentifier: App.bundleIdentifier) else { return }
            DispatchQueue.main.async {
                Logger.info { "AltTab quit; applying Kycle's command+tab state again" }
                ControlsTab.toggleNativeCommandTabIfNeeded()
            }
        }
    }

    /// Called when a switcher session or onboarding ends, which is what a `.later` verdict waits for.
    static func obstacleCleared() {
        guard isPending else { return }
        isPending = false
        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay) { evaluate(nil) }
    }

    private static var isEnabled: Bool {
        #if DEBUG
        // QA runs drive the app unattended, on machines where AltTab is often running.
        return !Preferences.qaPristine && !QaLifecycle.enabled
        #else
        return true
        #endif
    }

    private static var declined: Bool { UserDefaults.standard.bool(forKey: AltTabRunningNoticePolicy.declinedKey) }

    /// LaunchServices reads, thread safe per `NSWorkspace.h` (`src/main-thread-ipc.md`), so neither launch nor
    /// the observer waits on them. `launched` narrows the check to apps that just started.
    private static func evaluate(_ launched: [NSRunningApplication]?) {
        DispatchQueue.global(qos: .utility).async {
            if let launched, !launched.contains(where: isAltTab) { return }
            let running = !runningAltTabs().isEmpty
            DispatchQueue.main.async { decide(running) }
        }
    }

    private static func decide(_ altTabIsRunning: Bool) {
        let situation = AltTabRunningNoticePolicy.Situation(altTabIsRunning: altTabIsRunning, declined: declined,
            launchFinished: launchFinished, isShowing: isShowing, onboardingInProgress: OnboardingPopover.isInProgress,
            switcherIsOpen: SwitcherSession.isActive)
        switch AltTabRunningNoticePolicy.verdict(situation) {
        case .stayQuiet: return
        case .later: isPending = true
        case .show: show()
        }
    }

    private static func isAltTab(_ app: NSRunningApplication) -> Bool {
        AltTabRunningNoticePolicy.isAltTab(app.bundleIdentifier, ownBundleIdentifier: App.bundleIdentifier)
    }

    private static func runningAltTabs() -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: AltTabSettingsImport.bundleIdentifier).filter(isAltTab)
    }

    /// A sheet on Settings when it is on screen (the first launch after an import opens it), otherwise a
    /// standalone alert like the other launch-time alerts.
    private static func show() {
        isShowing = true
        Logger.info { "AltTab is running alongside Kycle; offering to quit it" }
        let settings = SettingsWindow.shared
        if settings?.isVisible != true { App.shared.activate(ignoringOtherApps: true) }
        makeAlert().present(attachedTo: settings) { response in
            isShowing = false
            answered(response)
        }
    }

    private static func answered(_ response: NSApplication.ModalResponse) {
        Logger.info { "answer:\(response.rawValue)" }
        if response == .alertSecondButtonReturn { UserDefaults.standard.set(true, forKey: AltTabRunningNoticePolicy.declinedKey) }
        guard response == .alertFirstButtonReturn else { return }
        DispatchQueue.global(qos: .userInitiated).async { runningAltTabs().forEach { $0.terminate() } }
    }

    private static func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = NSLocalizedString("AltTab is also running", comment: "Alert title when AltTab runs alongside Kycle")
        let conflict = NSLocalizedString("AltTab and Kycle respond to the same shortcuts, so both can open when you press them. Kycle can quit AltTab for you.",
            comment: "Alert when AltTab runs alongside Kycle")
        let loginTemplate = NSLocalizedString("To stop AltTab from opening at login, turn off “%@” in its settings, or remove it.",
            comment: "Alert when AltTab runs alongside Kycle; %@ is the “Start at login” setting, which AltTab names the same way")
        alert.informativeText = conflict + "\n\n" + String(format: loginTemplate, NSLocalizedString("Start at login", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Quit AltTab", comment: "Alert when AltTab runs alongside Kycle; asks AltTab to quit"))
        let keepButton = alert.addButton(withTitle: NSLocalizedString("Keep Both", comment: "Alert when AltTab runs alongside Kycle; leaves AltTab running and never asks again"))
        keepButton.keyEquivalent = "\u{1b}"
        return alert
    }
}
