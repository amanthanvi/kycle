import Cocoa

/// A required tap's creation parameters, kept so the recovery window's check can try a tap of the same kind.
struct InputTap {
    let control: String
    let location: CGEventTapLocation
    let options: CGEventTapOptions
    let mask: CGEventMask

    func create(_ callback: @escaping CGEventTapCallBack) -> CFMachPort? {
        #if DEBUG
        guard !StartupRecovery.shouldFail(control) else { return nil }
        #endif
        return CGEvent.tapCreate(tap: location, place: .headInsertEventTap, options: options,
            eventsOfInterest: mask, callback: callback, userInfo: nil)
    }

    /// A listen-only tap at the same place for the same events. An active one that nothing services would sit in the
    /// path of the user's input, Try again's click included, for as long as this thread is not scheduled (#5911 in
    /// `TrackpadEvents` is the same mechanism). So this shows that WindowServer accepts a tap from this process, not that
    /// it would accept the exact tap that failed. macOS 27.2 can return a listen-only tap that is born disabled while it
    /// refuses the active one (upstream AltTab #6160), so only an enabled tap counts.
    func listenerIsAccepted(_ callback: @escaping CGEventTapCallBack) -> Bool {
        guard let port = InputTap(control: control, location: location, options: .listenOnly, mask: mask).create(callback) else { return false }
        let enabled = CGEvent.tapIsEnabled(tap: port)
        CFMachPortInvalidate(port)
        return enabled
    }
}

/// Main-thread coordinator: failure suspends startup; only a fresh process retries initialization.
enum StartupRecovery {
    private static var policy = StartupRecoveryPolicy()
    private static var window: StartupRecoveryWindow?
    private(set) static var failureCount = 0
    private(set) static var retryDelay: TimeInterval?
    /// The first required tap this process could not create. Set on the main thread, where startup creates them.
    static var failedTap: InputTap?
    /// The generation of this process's failure while its window checks; nil once it stops.
    private static var checkingFor: UUID?
    private static var checks = 0
    /// Restarts after a check that the episode had spent when this window opened.
    private static var resumesSpent = 0
    /// Touched only on `checkQueue`.
    private static var lastCheck: StartupRecoveryCheck?
    private static let checkQueue = DispatchQueue(label: "StartupRecovery.check", qos: .userInitiated)
    private static let passThrough: CGEventTapCallBack = { _, _, event, _ in Unmanaged.passUnretained(event) }
    static var isRecovering: Bool { policy.failed }
    static var directory: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(App.bundleIdentifier)
        #if DEBUG
        if let session = QaLifecycle.session { return root.appendingPathComponent("qa/" + session) }
        #endif
        return root
    }
    private static var store: StartupRecoveryStore { StartupRecoveryStore(directory: directory) }
    private static var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
    static var history: String? { store.history() }
    /// Whether a readable record of this boot was on disk when the first permission check before startup asked.
    static let hadRecordAtLaunch = (try? store.read()) != nil

    static func note(_ event: String) { store.note(event, at: uptime) }

    static func failed(_ reason: String) {
        precondition(Thread.isMainThread)
        guard policy.beginFailure() else { return }
        let control = failedTap?.control ?? reason
        Logger.error { "Mandatory input unavailable: \(control)" }
        App.hideUi()
        KeyboardEvents.stopForRecovery()
        ControlsTab.toggleNativeCommandTabIfNeeded()
        CursorEvents.stopForRecovery()
        TrackpadEvents.stopForRecovery()
        ScrollwheelEvents.stopForRecovery()
        #if DEBUG
        QaLifecycle.finishedLaunching = false
        #endif
        let record = recordFailure(control)
        let next = StartupRecoveryPolicy.afterFailure(record)
        failureCount = record?.failures ?? 0
        retryDelay = next.delay
        if failedTap != nil { noteAccessibility() }
        guard let delay = next.delay else {
            let resumes = record?.resumes ?? 0
            DispatchQueue.main.async { waitInWindow(checking: next.checks ? record?.generation : nil, resumes: resumes) }
            return
        }
        Logger.warning { "Input recovery attempt \(failureCount)/\(record?.maxFailures ?? 0); restart in \(delay)s" }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard !App.isTerminating else { return }
            App.restart()
        }
    }

    static func becameReady() {
        precondition(Thread.isMainThread)
        policy.becameReady(at: uptime)
        guard let mark = try? store.recordStart(at: uptime) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + StartupRecoveryPolicy.stableInterval) {
            guard !App.isTerminating, policy.canClear(at: uptime) else { return }
            do { try store.clear(mark, at: uptime) }
            catch { Logger.warning { "Cannot clear recovery budget: \(error)" } }
        }
    }

    static func retryManually() {
        checkingFor = nil
        do {
            try store.retryManually(at: uptime)
            window?.close()
            App.restart()
        } catch {
            Logger.error { "Cannot reset recovery budget: \(error)" }
            showWindow()
        }
    }

    /// Reopening Kycle (Finder, Spotlight, the Dock) while it recovers: no Settings window for a restart to kill.
    static func reopen() {
        guard window?.isVisible == true else { return }
        showWindow()
    }

    private static func recordFailure(_ control: String) -> StartupRecoveryRecord? {
        do { return try store.recordFailure(control, at: uptime) } catch {
            Logger.error { "Cannot persist recovery budget: \(error)" }
            return nil
        }
    }

    /// Tells "WindowServer refused the tap" from "Accessibility was not answering" in the log.
    private static func noteAccessibility() {
        checkQueue.async {
            let granted = AccessibilityPermission.detect() == .granted
            note("after the failure: accessibility \(granted ? "granted" : "not granted")")
        }
    }

    private static func showWindow() {
        guard !App.isTerminating else { return }
        if window == nil { window = StartupRecoveryWindow() }
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private static func waitInWindow(checking generation: UUID?, resumes: Int) {
        showWindow()
        checkingFor = generation
        resumesSpent = resumes
        scheduleCheck()
    }

    /// Nothing notifies when WindowServer would accept a tap again, so the window polls, one check at a time. A TCC
    /// change does notify, and this process listens for it, but only for Accessibility; the 5 s cadence covers the first
    /// two minutes either way.
    private static func scheduleCheck() {
        guard let generation = checkingFor else { return }
        let tap = failedTap
        DispatchQueue.main.asyncAfter(deadline: .now() + StartupRecoveryPolicy.checkDelay(after: checks, resumes: resumesSpent)) {
            guard !App.isTerminating, checkingFor == generation else { return }
            checks += 1
            checkQueue.async {
                let next = check(tap, generation)
                DispatchQueue.main.async { carryOn(next, generation) }
            }
        }
    }

    /// Off the main thread: the reads are synchronous IPC (tccd, WindowServer), which a busy system can stall, and
    /// reading the record or spending a restart takes the store's file lock.
    private static func check(_ tap: InputTap?, _ generation: UUID) -> StartupRecoveryNext {
        guard StartupRecoveryPolicy.stillChecks(try? store.read(), for: generation) else {
            note("checks stopped: record changed")
            return .stop
        }
        let result = StartupRecoveryPolicy.check(accessibility: { AccessibilityPermission.detect() == .granted },
            tap: tap.map { tap in { tap.listenerIsAccepted(passThrough) } })
        if let line = StartupRecoveryPolicy.checkNote(result, after: lastCheck) { note(line) }
        lastCheck = result
        return StartupRecoveryPolicy.afterCheck(result) {
            do { return try store.recordResume(of: generation, at: uptime) } catch {
                Logger.error { "Cannot persist automatic restart: \(error)" }
                throw error
            }
        }
    }

    /// A Try again or a Quit that ran first wins: it ended the checks or the process.
    private static func carryOn(_ next: StartupRecoveryNext, _ generation: UUID) {
        guard !App.isTerminating, checkingFor == generation else { return }
        switch next {
        case .checkAgain: scheduleCheck()
        case .stop: checkingFor = nil
        case .restart:
            Logger.warning { "Input works again; restarting" }
            window?.close()
            App.restart()
        }
    }

    #if DEBUG
    static var recordedFailuresForQa: Int { (try? store.read()?.failures) ?? 0 }

    static func configureForQa(control: String, recoverAfter: Int?) throws {
        guard QaLifecycle.enabled else { return }
        try store.resetForQa()
        let defaults = UserDefaults(suiteName: QaLifecycle.defaultsSuite)!
        defaults.set(control, forKey: "qa.inputFailure")
        defaults.set(recoverAfter, forKey: "qa.inputRecoveryAfter")
        guard defaults.synchronize() else { throw CocoaError(.fileWriteUnknown) }
    }

    /// The count stops at the record's last failure, so a `recoverAfter` above it can never be reached.
    static func shouldFail(_ control: String) -> Bool {
        guard QaLifecycle.enabled else { return false }
        let defaults = UserDefaults(suiteName: QaLifecycle.defaultsSuite)!
        guard defaults.string(forKey: "qa.inputFailure") == control else { return false }
        let count = (try? store.read()?.failures) ?? 0
        let recoverAfter = defaults.object(forKey: "qa.inputRecoveryAfter") as? Int
        return recoverAfter.map { count < $0 } ?? true
    }
    #endif
}

final class StartupRecoveryWindow: NSWindow {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 480, height: 220), styleMask: [.titled], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        title = "Kycle"
        let title = NSTextField(wrappingLabelWithString: NSLocalizedString("Kycle couldn’t start.", comment: ""))
        title.font = .boldSystemFont(ofSize: 15)
        let message = NSTextField(wrappingLabelWithString: NSLocalizedString("Kycle couldn’t access the keyboard or mouse. You can try again or quit Kycle.", comment: ""))
        let retry = NSButton(title: NSLocalizedString("Try again", comment: ""), target: self, action: #selector(retryClicked))
        retry.bezelStyle = .rounded
        retry.keyEquivalent = "\r"
        let quit = NSButton(title: String(format: NSLocalizedString("Quit %@", comment: ""), "Kycle"), target: NSApp, action: #selector(NSApplication.terminate(_:)))
        quit.bezelStyle = .rounded
        quit.keyEquivalent = "\u{1b}"
        let buttons = NSStackView(views: [quit, retry])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        let stack = NSStackView(views: [title, message, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView!.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: contentView!.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: contentView!.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: contentView!.bottomAnchor, constant: -24),
            message.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    @objc private func retryClicked() { StartupRecovery.retryManually() }
}
