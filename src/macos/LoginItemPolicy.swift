import Foundation

/// Which entries of the legacy login items list (`LSSharedFileList`) `LoginItem` may take over: only one whose
/// bookmark resolves to this very bundle. A name says nothing: a development build and the installed app are both
/// `Kycle.app`, and so is any other copy.
enum LoginItemPolicy {
    /// A development build touches no login item, whatever "Start at login" says: it must not start itself at every
    /// login, the launch agent it would remove is named after its bundle identifier, which may be the release one and
    /// so the installed app's, and taking over a legacy item would turn on a setting it never applies.
    static func managesLoginItems(isDevelopmentBuild: Bool) -> Bool {
        !isDevelopmentBuild
    }

    /// Paths only, never the disk: the item is resolved without mounting its volume (#5773), and resolving symlinks
    /// or reading its bundle would stat a path that may sit on a dead network share.
    static func isThisApp(_ resolvedItemUrl: URL?, appUrl: URL) -> Bool {
        guard let resolvedItemUrl, resolvedItemUrl.isFileURL else { return false }
        return resolvedItemUrl.path == appUrl.path
    }
}
