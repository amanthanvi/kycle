import Foundation

/// One Dock read can serve every window of an app. A failed read leaves the previous
/// badges intact. A successful read with no labels clears them.
struct DockBadges {
    private let labels: [URL: String?]

    init?(_ items: [(URL?, String?)]) {
        let apps = items.compactMap { url, label in url.map { ($0, label) } }
        guard !apps.isEmpty else { return nil }
        // Keep the first Dock item for a URL, including an explicitly absent badge.
        labels = Dictionary(apps, uniquingKeysWith: { first, _ in first })
    }

    func label(for bundleURL: URL?, isRegular: Bool) -> String? {
        guard isRegular, let bundleURL else { return nil }
        return labels[bundleURL] ?? nil
    }
}
