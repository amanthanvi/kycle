import Foundation

/// The native ⌘⇥ and ⌘⇧⇥ (`CGSSymbolicHotKey`) are one switch each for the whole login session, not one per app: the
/// last process to write a key wins it, and it outlives that process. Kycle writes them from its shortcuts
/// (`ControlsTab.toggleNativeCommandTabIfNeeded`), and every Kycle, development or installed, turns both back on on
/// every exit it handles; these decide what happens around the other processes that write them too.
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
    ///   own shortcuts, which this one cannot see, and turns it back on as it quits, or leaves it as it was if it is
    ///   killed. This process is never among the apps that quit, so a Kycle identifier there is always another
    ///   instance.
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
}

/// The identifiers of the running apps whose quit may call for a re-apply (Kycles and AltTab), read while each runs. An
/// app that has quit reports no identifier unless it was read while it was alive (macOS 27.2.1: `bundleIdentifier` is nil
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

/// Makes an exit path's write to the setting the last one, without letting an exit path wait on a write that does not
/// end, or on any lock. On TERM, INT or HUP, `emergencyExit` writes it from the signal queue, before `emergencyCleanup`
/// waits up to five seconds for screen captures while the rest of the process runs on, so a re-apply after a quit
/// (`reapplyCauses`) could otherwise switch ⌘⇥ off again just before the process ends.
final class NativeCommandTabWrites {
    /// How long an exit path waits for a write under way. A write is one or two WindowServer calls: a read of this
    /// setting took 34µs at the median and 55ms at worst over 2,000 calls (2026-12-03), so a write still running after
    /// these is stuck. A crash must not linger; a quit has the five-second capture drain after it.
    static let quitWait: TimeInterval = 1
    static let crashWait: TimeInterval = 0.25
    /// `words[0]` counts the writes made while running that are registered and not yet finished, `words[1]` is 1 once
    /// an exit path began; `words[2]` counts the exit paths' own writes registered and not yet finished, `words[3]` is
    /// 1 once an exit that writes nothing began. All four are only read and written through `AtomicWord.h`, whose
    /// operations are sequentially consistent: a write raises its count before it reads its flag, and the exit sets the
    /// flag before it reads the count, so when the two meet, either the write sees the flag and drops itself, or the
    /// exit sees the count and waits for it. Nothing here takes a lock, which the crash handler, a signal handler, must
    /// not do.
    private let words = UnsafeMutablePointer<Int>.allocate(capacity: 4)
    private var underWay: UnsafeMutablePointer<Int> { words }
    private var exitBegan: UnsafeMutablePointer<Int> { words + 1 }
    private var exitWritesUnderWay: UnsafeMutablePointer<Int> { words + 2 }
    private var exitWithoutWritingBegan: UnsafeMutablePointer<Int> { words + 3 }
    /// Runs in a write between raising the count and reading the flag, where a test pauses it.
    private let afterRegistering: () -> Void
    /// The writes made while the process runs: they are WindowServer calls, kept off the main thread
    /// (`src/main-thread-ipc.md`), on one serial queue, so they land in the order they were asked for.
    private let queue = DispatchQueue(label: "native-command-tab", qos: .userInitiated)

    init(afterRegistering: @escaping () -> Void = {}) {
        words.initialize(repeating: 0, count: 4)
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

    /// Waits up to `bound` for the writes made while running that are under way, then runs `write`. A write still under
    /// way after the bound may land before or after this one. Every exit path that writes calls this, a second one
    /// included; it does not wait for another exit path's write. `write` itself runs without a bound: it is what gives
    /// ⌘⇥ back. It is registered while it runs, for an exit that writes nothing to wait for, and dropped if such an
    /// exit began first, which may already be ending the process.
    func writeAtExit(waitingAtMost bound: TimeInterval, _ write: () -> Void) {
        writeAtExit(waitingAtMost: bound, afterRegistering: {}, write)
    }

    /// `afterRegistering` runs between counting the write under way and reading the flag, where a test pauses it. A
    /// parameter, not a stored closure like `whileRunning`'s, so that the crash path calls it without retaining anything.
    func writeAtExit(waitingAtMost bound: TimeInterval, afterRegistering: () -> Void, _ write: () -> Void) {
        waitForWritesUnderWay(atMost: bound, includingExitWrites: false)
        _ = AtomicWordAdd(exitWritesUnderWay, 1)
        defer { _ = AtomicWordAdd(exitWritesUnderWay, -1) }
        afterRegistering()
        guard AtomicWordLoad(exitWithoutWritingBegan) == 0 else { return }
        write()
    }

    /// For an exit path that does not give ⌘⇥ back: closes, then waits up to `bound` for the writes under way, an exit
    /// path's included, so that the process does not end between the calls of one write. It writes nothing.
    func closeWithoutWriting(waitingAtMost bound: TimeInterval) {
        close()
        AtomicWordStore(exitWithoutWritingBegan, 1)
        waitForWritesUnderWay(atMost: bound, includingExitWrites: true)
    }

    /// The crash handler runs this, so it reads the time with `clock_gettime` and pauses with `poll`, both on POSIX's
    /// list of calls safe in a signal handler, though neither is on the shorter list in macOS's `sigaction(2)`; a lock, a
    /// semaphore or a dispatch group is on neither.
    private func waitForWritesUnderWay(atMost bound: TimeInterval, includingExitWrites: Bool) {
        let deadline = Self.monotonicNanoseconds() + UInt64(bound * 1_000_000_000)
        while writesUnderWay(includingExitWrites), Self.monotonicNanoseconds() < deadline {
            _ = poll(nil, 0, 1)
        }
    }

    /// Without `||` and `&&`, whose right side is a closure that a Debug build retains `self` for.
    private func writesUnderWay(_ includingExitWrites: Bool) -> Bool {
        if AtomicWordLoad(underWay) > 0 { return true }
        guard includingExitWrites else { return false }
        return AtomicWordLoad(exitWritesUnderWay) > 0
    }

    private static func monotonicNanoseconds() -> UInt64 {
        var now = timespec()
        _ = clock_gettime(CLOCK_MONOTONIC, &now)
        return UInt64(now.tv_sec) * 1_000_000_000 + UInt64(now.tv_nsec)
    }
}
