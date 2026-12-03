import Foundation

/// The native ⌘⇥ and ⌘⇧⇥ (`CGSSymbolicHotKey`) are one setting for the whole login session, not one per app: the
/// last process to write it wins, and it outlives that process. Kycle writes it from its shortcuts
/// (`ControlsTab.toggleNativeCommandTabIfNeeded`) and turns it back on when it exits; these decide what happens
/// around the other processes that write it too.
enum NativeCommandTabPolicy {
    /// `PRODUCT_BUNDLE_IDENTIFIER` of the Release and Debug configurations, read back from `config/` by
    /// `testTheIdentifiersMatchTheBuildConfigurations`.
    static let releaseBundleIdentifier = "com.amanthanvi.kycle"
    static let developmentBundleIdentifier = "com.amanthanvi.kycle.dev"
    static let kycleBundleIdentifiers: Set<String> = [releaseBundleIdentifier, developmentBundleIdentifier]

    /// The apps among those that just quit that may have left the setting wrong for this instance's shortcuts, so this
    /// instance writes its own state again when there is any:
    /// - AltTab turns both keys back on whenever it quits (`setNativeCommandTabEnabled(true)` in its
    ///   `applicationWillTerminate`, AltTab 11.10.2 `src/App.swift`), including when Kycle asked it to, but not when it
    ///   is killed. That is wrong for this instance when its own state turns a key off. When its state leaves both
    ///   keys on, writing it again only matters for an AltTab killed with a key off, and only when no other Kycle
    ///   runs: beside one, the write would race that one's.
    /// - Another Kycle (the installed app and a development build, whichever quits first) wrote the setting for its
    ///   own shortcuts, which this one cannot see, and may turn it back on as it quits. This process is never among
    ///   the apps that quit, so a Kycle identifier there is always another instance.
    static func reapplyCauses(amongQuit bundleIdentifiers: [String?], ownBundleIdentifier: String, ownStateTurnsAKeyOff: Bool,
                              anotherKycleRuns: Bool) -> [String] {
        let altTabIsACause = ownStateTurnsAKeyOff || !anotherKycleRuns
        return bundleIdentifiers.compactMap { $0 }.filter {
            kycleBundleIdentifiers.contains($0) || (altTabIsACause && AltTabRunningNoticePolicy.isAltTab($0, ownBundleIdentifier: ownBundleIdentifier))
        }
    }

    /// Whether an app with this identifier is one whose quit `reapplyCauses` can count: a Kycle or an AltTab.
    static func quitMayCauseAReapply(_ bundleIdentifier: String, ownBundleIdentifier: String) -> Bool {
        kycleBundleIdentifiers.contains(bundleIdentifier) || AltTabRunningNoticePolicy.isAltTab(bundleIdentifier, ownBundleIdentifier: ownBundleIdentifier)
    }

    /// Whether `reapplyCauses` needs to know if another Kycle runs, given the candidates it picked as if it did: only for
    /// an AltTab among them, since another Kycle quitting is a cause whatever the answer.
    static func needsToKnowWhetherAnotherKycleRuns(amongCandidates candidates: [String]) -> Bool {
        candidates.contains { !kycleBundleIdentifiers.contains($0) }
    }

    /// Whether a Kycle other than this process runs, from the processes carrying a Kycle identifier: one that has
    /// terminated does not count, nor does this one.
    static func anotherKycleRuns(_ kycles: [(processIdentifier: Int32, isRunning: Bool)], ownProcessIdentifier: Int32) -> Bool {
        kycles.contains { $0.isRunning && $0.processIdentifier != ownProcessIdentifier }
    }

    /// A development build that exits while the installed Kycle runs leaves the setting alone. It cannot see the
    /// installed Kycle's shortcuts: leaving it is right when those claim ⌘⇥, and when they do not, the installed
    /// Kycle writes its own state again once it sees this build gone (`reapplyCauses`). A process carrying
    /// the release identifier is the installed Kycle unless it is this one.
    ///
    /// A crash turns ⌘⇥ back on without asking who else runs: the crash may have stopped a thread inside
    /// LaunchServices, so the lookup could hang instead of crashing. On is the safer default: a ⌘⇥ left off with
    /// nothing bound to it stays dead, while an installed Kycle that claims it writes it again.
    ///
    /// `releaseProcessIdentifiers` is nil when the lookup did not answer within its bound (`lookUp(within:)`): the
    /// development build then restores, as on a crash.
    static func developmentBuildRestoresOnExit(isCrashing: Bool, ownProcessIdentifier: Int32,
                                               releaseProcessIdentifiers: () -> [Int32]?) -> Bool {
        guard !isCrashing, let releaseProcessIdentifiers = releaseProcessIdentifiers() else { return true }
        return releaseProcessIdentifiers.allSatisfy { $0 == ownProcessIdentifier }
    }

    /// `lookup`'s answer, made on another thread and waited for at most `bound`; nil when it has not answered by then. An
    /// exit path asks LaunchServices this way, so a lookup that hangs costs it the bound and no more. The lookup is left
    /// to finish or not on its own thread.
    static func lookUp<Answer>(within bound: TimeInterval, _ lookup: @escaping () -> Answer) -> Answer? {
        let box = LookUpAnswer<Answer>()
        let answered = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            box.answer = lookup()
            answered.signal()
        }
        guard answered.wait(timeout: .now() + bound) == .success else { return nil }
        return box.answer
    }
}

/// The identifiers of the running apps whose quit may call for a re-apply (Kycles and AltTab), read while each runs. An
/// app that has quit reports no identifier unless it was read while it was alive (macOS 27.2: `bundleIdentifier` is nil
/// on the object the quit notification carries), and nothing else in Kycle reads it before app discovery, which waits
/// for the permissions. So the quit watcher records each app as it appears and looks a quit up here by object, as
/// `Applications.removeRunningApplications` matches quits. An app that quits before its identifier was read is unknown.
struct NativeCommandTabQuitIdentifiers<App> {
    private var recorded = [(app: App, bundleIdentifier: String)]()
    private let isSameApp: (App, App) -> Bool

    init(isSameApp: @escaping (App, App) -> Bool) {
        self.isSameApp = isSameApp
    }

    /// Keeps each app among `running` whose identifier may cause a re-apply, once.
    mutating func record(_ running: [(app: App, bundleIdentifier: String?)], ownBundleIdentifier: String) {
        for (app, bundleIdentifier) in running {
            guard let bundleIdentifier, NativeCommandTabPolicy.quitMayCauseAReapply(bundleIdentifier, ownBundleIdentifier: ownBundleIdentifier),
                  !recorded.contains(where: { isSameApp($0.app, app) }) else { continue }
            recorded.append((app, bundleIdentifier))
        }
    }

    /// The identifier recorded for each app in `quit`, nil for an app that was not recorded; the apps are forgotten.
    mutating func identifiers(ofQuit quit: [App]) -> [String?] {
        quit.map { app in
            recorded.firstIndex { isSameApp($0.app, app) }.map { recorded.remove(at: $0).bundleIdentifier }
        }
    }
}

/// Hands `NativeCommandTabPolicy.lookUp`'s answer from the lookup's thread to the waiting one, after its semaphore.
private final class LookUpAnswer<Answer> {
    var answer: Answer?
}

/// Makes an exit path's write to the setting the last one, without letting an exit path wait on a write that does not
/// end, or on any lock. On TERM, INT or HUP, `emergencyCleanup` writes it from the signal queue and then waits up to five
/// seconds for screen captures while the rest of the process runs on, so a re-apply after a quit (`reapplyCauses`) could
/// otherwise switch ⌘⇥ off again just before the process ends.
final class NativeCommandTabWrites {
    /// How long an exit path waits for a write under way. A write is one or two WindowServer calls: a read of this
    /// setting took 34µs at the median and 55ms at worst over 2,000 calls (2026-12-03), so a write still running after
    /// these is stuck. A crash must not linger; a quit has the five-second capture drain after it.
    static let quitWait: TimeInterval = 1
    static let crashWait: TimeInterval = 0.25
    /// `words[0]` counts the writes registered and not yet finished, `words[1]` is 1 once an exit path began. Both are
    /// only read and written through `AtomicWord.h`, whose operations are sequentially consistent: a write raises the
    /// count before it reads the flag, and an exit path sets the flag before it reads the count, so when the two meet,
    /// either the write sees the flag and drops itself, or the exit path sees the count and waits for it. Nothing here
    /// takes a lock, which the crash handler, a signal handler, must not do.
    private let words = UnsafeMutablePointer<Int>.allocate(capacity: 2)
    private var underWay: UnsafeMutablePointer<Int> { words }
    private var exitBegan: UnsafeMutablePointer<Int> { words + 1 }
    /// Runs in a write between raising the count and reading the flag, where a test pauses it.
    private let afterRegistering: () -> Void
    /// The writes made while the process runs: they are WindowServer calls, kept off the main thread
    /// (`src/main-thread-ipc.md`), on one serial queue, so they land in the order they were asked for.
    private let queue = DispatchQueue(label: "native-command-tab", qos: .userInitiated)

    init(afterRegistering: @escaping () -> Void = {}) {
        words.initialize(repeating: 0, count: 2)
        self.afterRegistering = afterRegistering
    }

    deinit {
        words.deallocate()
    }

    var hasExitBegun: Bool {
        AtomicWordLoad(exitBegan) != 0
    }

    /// A write while the process runs, made on the queue after every write asked for before it; dropped once an exit
    /// path began. Asked for from the main thread, where the state to write is computed, so their order is its order.
    func enqueue(_ write: @escaping () -> Void) {
        queue.async { self.whileRunning(write) }
    }

    /// A write made here and now while the process runs; dropped once an exit path began.
    func whileRunning(_ write: () -> Void) {
        _ = AtomicWordAdd(underWay, 1)
        defer { _ = AtomicWordAdd(underWay, -1) }
        afterRegistering()
        guard AtomicWordLoad(exitBegan) == 0 else { return }
        write()
    }

    /// Drops every `whileRunning` write from here on. It waits for nothing.
    func close() {
        AtomicWordStore(exitBegan, 1)
    }

    /// Waits up to `bound` for the writes under way, then runs `write`. A write still under way after the bound may land
    /// before or after this one. Every exit path that writes calls this, a second one included. It polls with
    /// `nanosleep`, since a lock, a semaphore or a dispatch group is not safe in a signal handler. `write` itself runs
    /// without a bound: it is what gives ⌘⇥ back.
    func writeAtExit(waitingAtMost bound: TimeInterval, _ write: () -> Void) {
        let deadline = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + UInt64(bound * 1_000_000_000)
        var pause = timespec(tv_sec: 0, tv_nsec: 1_000_000)
        while AtomicWordLoad(underWay) > 0, clock_gettime_nsec_np(CLOCK_UPTIME_RAW) < deadline {
            nanosleep(&pause, nil)
        }
        write()
    }
}
