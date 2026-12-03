import Foundation

/// The native ⌘⇥ and ⌘⇧⇥ (`CGSSymbolicHotKey`) are one setting for the whole login session, not one per app: the
/// last process to write it wins, and it outlives that process. Kycle writes it from its shortcuts
/// (`ControlsTab.toggleNativeCommandTabIfNeeded`) and turns it back on when it exits; these decide what happens
/// around the other processes that write it too.
enum NativeCommandTabPolicy {
    /// The Release configuration's `PRODUCT_BUNDLE_IDENTIFIER` (`config/base.xcconfig`).
    static let releaseBundleIdentifier = "com.amanthanvi.kycle"

    /// AltTab turns both back on whenever it quits (`setNativeCommandTabEnabled(true)` in its
    /// `applicationWillTerminate`, AltTab 11.10.2 `src/App.swift`), including when Kycle asked it to. Kycle's
    /// shortcuts still claim them, so an AltTab among the apps that quit means Kycle writes its own state again.
    static func reappliesAfterQuitOf(_ bundleIdentifiers: [String?], ownBundleIdentifier: String) -> Bool {
        bundleIdentifiers.contains { AltTabRunningNoticePolicy.isAltTab($0, ownBundleIdentifier: ownBundleIdentifier) }
    }

    /// A development build that exits while the installed Kycle runs leaves the setting alone: turning it back on
    /// would give ⌘⇥ to macOS under the installed Kycle, which still claims it and has no reason to write it again.
    /// A process carrying the release identifier is the installed Kycle unless it is this one.
    static func developmentBuildRestoresOnExit(ownProcessIdentifier: Int32, releaseProcessIdentifiers: [Int32]) -> Bool {
        releaseProcessIdentifiers.allSatisfy { $0 == ownProcessIdentifier }
    }
}
