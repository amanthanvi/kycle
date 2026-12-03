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
    static func developmentBuildRestoresOnExit(isCrashing: Bool, ownProcessIdentifier: Int32,
                                               releaseProcessIdentifiers: () -> [Int32]) -> Bool {
        isCrashing || releaseProcessIdentifiers().allSatisfy { $0 == ownProcessIdentifier }
    }
}

/// Makes an exit path's write to the setting the last one, without letting an exit path wait on a write that does not
/// end. On TERM, INT or HUP, `emergencyCleanup` writes it from the signal queue and then waits up to five seconds for
/// screen captures while the main thread runs on, so a re-apply after a quit (`reapplyCauses`) could otherwise switch ⌘⇥
/// off again just before the process ends.
final class NativeCommandTabWrites {
    /// How long an exit path waits for a write under way. A write is one or two WindowServer calls: a read of this
    /// setting took 34µs at the median and 55ms at worst over 2,000 calls (2026-12-03), so a write still running after
    /// these is stuck. A crash must not linger; a quit has the five-second capture drain after it.
    static let quitWait: TimeInterval = 1
    static let crashWait: TimeInterval = 0.25
    /// Guards the flag and the enter into `underWay`, never a write, so it is only ever held for a few instructions.
    private let state = NSLock()
    private var exitBegan = false
    private let underWay = DispatchGroup()

    var hasExitBegun: Bool {
        state.lock()
        defer { state.unlock() }
        return exitBegan
    }

    /// A write while the process runs; dropped once an exit path began.
    func whileRunning(_ write: () -> Void) {
        state.lock()
        guard !exitBegan else {
            state.unlock()
            return
        }
        underWay.enter()
        state.unlock()
        defer { underWay.leave() }
        write()
    }

    /// Drops every `whileRunning` write from here on, without waiting for one under way. The crash paths run this in a
    /// signal handler, possibly on a thread stopped anywhere, so even the lock is waited for no longer than `bound`.
    func close(waitingAtMost bound: TimeInterval) {
        let locked = state.lock(before: Date(timeIntervalSinceNow: bound))
        exitBegan = true
        if locked { state.unlock() }
    }

    /// Waits up to `bound` for writes under way, then runs `write`. A write still under way after the bound may land
    /// before or after this one. Every exit path that writes calls this, a second one included.
    func writeAtExit(waitingAtMost bound: TimeInterval, _ write: () -> Void) {
        _ = underWay.wait(timeout: .now() + bound)
        write()
    }
}
