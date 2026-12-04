import Cocoa

/// A required tap's creation parameters, kept so the recovery window's check can try the same kind again.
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
}

/// Main-thread coordinator: failure suspends startup; only a fresh process retries initialization.
enum StartupRecovery {
    private static var policy = StartupRecoveryPolicy()
    private static var window: StartupRecoveryWindow?
    private(set) static var failureCount = 0
    private(set) static var retryDelay: TimeInterval?
    /// The first required tap this process could not create. Set on the main thread, where startup creates them.
    static var failedTap: InputTap?
    private static var canResume = false
    private static var checks = 0
    private static let checkQueue = DispatchQueue(label: "StartupRecovery.check", qos: .utility)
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

    static func failed(_ reason: String) {
        precondition(Thread.isMainThread)
        guard policy.beginFailure() else { return }
        Logger.error { "Mandatory input unavailable: \(reason)" }
        App.hideUi()
        KeyboardEvents.stopForRecovery()
        CursorEvents.stopForRecovery()
        TrackpadEvents.stopForRecovery()
        ScrollwheelEvents.stopForRecovery()
        #if DEBUG
        QaLifecycle.finishedLaunching = false
        #endif
        do {
            let record = try store.recordFailure(reason, at: uptime)
            failureCount = record.failures
            retryDelay = record.retryDelay
            canResume = record.canResume
        } catch {
            Logger.error { "Cannot persist recovery budget: \(error)" }
            retryDelay = nil
            canResume = false
        }
        guard let delay = retryDelay else { DispatchQueue.main.async { waitInWindow() }; return }
        Logger.warning { "Input recovery attempt \(failureCount)/\(StartupRecoveryRecord.maxFailures); restart in \(delay)s" }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard !App.isTerminating else { return }
            App.restart()
        }
    }

    static func becameReady() {
        precondition(Thread.isMainThread)
        policy.becameReady(at: uptime)
        guard let record = try? store.recordStart(at: uptime) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + StartupRecoveryPolicy.stableInterval) {
            guard !App.isTerminating, policy.canClear(at: uptime) else { return }
            do { try store.clear(ifUnchanged: record.generation) }
            catch { Logger.warning { "Cannot clear recovery budget: \(error)" } }
        }
    }

    static func retryManually() {
        do {
            try store.retryManually(at: uptime)
            window?.close()
            App.restart()
        } catch {
            Logger.error { "Cannot reset recovery budget: \(error)" }
            showWindow()
        }
    }

    private static func showWindow() {
        guard !App.isTerminating else { return }
        if window == nil { window = StartupRecoveryWindow() }
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private static func waitInWindow() {
        showWindow()
        if canResume { scheduleCheck() }
    }

    /// Nothing notifies when WindowServer would accept a tap again, so the window polls, one check at a time.
    private static func scheduleCheck() {
        let tap = failedTap
        DispatchQueue.main.asyncAfter(deadline: .now() + StartupRecoveryPolicy.checkDelay(after: checks)) {
            guard !App.isTerminating else { return }
            checks += 1
            checkQueue.async {
                let works = inputWorks(tap)
                DispatchQueue.main.async { works ? resume() : scheduleCheck() }
            }
        }
    }

    /// Off the main thread: both reads are synchronous IPC (tccd, WindowServer), which a busy system can stall.
    /// The tap is never added to a run loop, and is invalidated as soon as it exists.
    private static func inputWorks(_ tap: InputTap?) -> Bool {
        guard AccessibilityPermission.detect() == .granted else { return false }
        guard let tap else { return true }
        guard let port = tap.create(passThrough) else { return false }
        CFMachPortInvalidate(port)
        return true
    }

    private static func resume() {
        guard !App.isTerminating else { return }
        do {
            guard try store.recordResume(at: uptime) else { return }
            Logger.warning { "Input works again; restarting" }
            window?.close()
            App.restart()
        } catch {
            Logger.error { "Cannot persist automatic restart: \(error)" }
        }
    }

    #if DEBUG
    static var recordedFailuresForQa: Int { (try? store.read()?.failures) ?? 0 }

    static func configureForQa(control: String, recoverAfter: Int?) throws {
        guard QaLifecycle.enabled else { return }
        try store.retryManually(at: uptime)
        let defaults = UserDefaults(suiteName: QaLifecycle.defaultsSuite)!
        defaults.set(control, forKey: "qa.inputFailure")
        defaults.set(recoverAfter, forKey: "qa.inputRecoveryAfter")
        guard defaults.synchronize() else { throw CocoaError(.fileWriteUnknown) }
    }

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
