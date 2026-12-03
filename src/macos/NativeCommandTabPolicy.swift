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
    private static let kycleBundleIdentifiers: Set<String?> = [releaseBundleIdentifier, developmentBundleIdentifier]

    /// The apps among those that just quit that may have left the setting wrong for this instance's shortcuts, so this
    /// instance writes its own state again when there is any:
    /// - AltTab turns both keys back on whenever it quits (`setNativeCommandTabEnabled(true)` in its
    ///   `applicationWillTerminate`, AltTab 11.10.2 `src/App.swift`), including when Kycle asked it to. Not a cause for
    ///   an instance with no shortcut registered (still waiting for its permissions): its state is both keys on, which
    ///   AltTab just wrote, and writing it again would race another Kycle that claims ⌘⇥.
    /// - Another Kycle (the installed app and a development build, whichever quits first) wrote the setting for its
    ///   own shortcuts, which this one cannot see, and may turn it back on as it quits. This process is never among
    ///   the apps that quit, so a Kycle identifier there is always another instance.
    static func reapplyCauses(amongQuit bundleIdentifiers: [String?], ownBundleIdentifier: String, hasShortcuts: Bool) -> [String] {
        bundleIdentifiers.compactMap { $0 }.filter {
            kycleBundleIdentifiers.contains($0) || (hasShortcuts && AltTabRunningNoticePolicy.isAltTab($0, ownBundleIdentifier: ownBundleIdentifier))
        }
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

/// Makes an exit path's write to the setting the last one. On TERM, INT or HUP, `emergencyCleanup` writes it from the
/// signal queue and then waits up to five seconds for screen captures while the main thread runs on, so a re-apply
/// after a quit (`reapplyCauses`) could switch ⌘⇥ off again just before the process ends.
final class NativeCommandTabWrites {
    /// Recursive: the crash paths run on the crashing thread, which may be inside a write.
    private let lock = NSRecursiveLock()
    private var exitBegan = false

    var hasExitBegun: Bool {
        lock.lock()
        defer { lock.unlock() }
        return exitBegan
    }

    /// A write while the process runs; dropped once an exit path began.
    func whileRunning(_ write: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !exitBegan else { return }
        write()
    }

    /// Ends `whileRunning` writes, then runs `write`, which may decide to write nothing. A write already under way on
    /// another thread finishes first.
    func atExit(_ write: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        exitBegan = true
        write()
    }
}
