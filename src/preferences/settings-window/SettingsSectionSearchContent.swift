import Cocoa

/// A Settings section's searchable content, split into a fixed **base** captured during the
/// section's build-time `SettingsSearchIndex.indexed { }` scope and a replaceable **dynamic** part
/// for content that is rebuilt while the section is already live.
///
/// Why the split exists: most controls are built once, so the push-based index harvested at build
/// time stays valid for the session. But ControlsTab's shortcut sidebar rows ("Shortcut 1",
/// "Shortcut 2", …) are torn down and recreated by `refreshShortcutRows` — which runs *outside* the
/// build scope (via `preferenceChanged`, the +/- buttons, input-source changes, …). Their inline `registerSearchContent` no-ops there (no active builder), and the
/// section's base targets keep pointing at the now-removed labels, so a query like "sho" stopped
/// lighting up the rebuilt rows. Sections that manage such rows skip them in the build-time walk
/// (so they never land in `base`) and re-publish them here via `setDynamic` after every rebuild —
/// a wholesale swap that leaves no stale targets behind and makes freshly-added rows searchable.
final class SettingsSectionSearchContent {
    private let baseStrings: [String]
    private let baseTargets: [SettingsSearchHighlightTarget]
    private var dynamicStrings: [String] = []
    private var dynamicTargets: [SettingsSearchHighlightTarget] = []

    init(strings: [String] = [], targets: [SettingsSearchHighlightTarget] = []) {
        baseStrings = strings
        baseTargets = targets
    }

    /// Replace the dynamic part wholesale. Called after a section rebuilds its sidebar rows, with
    /// the strings + highlight targets freshly registered from the *current* rows. Replacing (not
    /// appending) is the whole point: targets for removed rows are dropped, so no stale highlight
    /// targets accumulate and `searchableStrings` never reports rows that no longer exist.
    func setDynamic(strings: [String], targets: [SettingsSearchHighlightTarget]) {
        dynamicStrings = strings
        dynamicTargets = targets
    }

    var searchableStrings: [String] { baseStrings + dynamicStrings }
    var highlightTargets: [SettingsSearchHighlightTarget] { baseTargets + dynamicTargets }

    /// True when the query is empty (everything matches) or any base/dynamic string or highlight
    /// target matches it. Drives whether the section stays visible in filtered search results.
    func matches(_ query: String) -> Bool {
        if SettingsSearch.isQueryEmpty(query) { return true }
        if searchableStrings.contains(where: { SettingsSearch.match(query, in: $0) != nil }) { return true }
        return highlightTargets.contains { $0.hasMatch(query) }
    }

    /// Where the section's first match sits, to bring into view when the section is picked during a search: the
    /// highlighted view that comes first in reading order. Hidden views do not count, so call this after
    /// `highlightMatches`, which shows the rows behind a disclosure it opens; nor do views no longer in `section`, which a
    /// target outlives when the rows it highlighted are rebuilt. Text matched without a highlight of its own (a plain
    /// button's title) has no place here.
    func firstMatch(_ query: String, in section: NSView, rightToLeft: Bool) -> NSView? {
        let views = highlightTargets.filter { $0.hasMatch(query) }.compactMap(\.view)
            .filter { $0.isDescendant(of: section) && !$0.isHiddenOrHasHiddenAncestor }
        let positions = views.map { Self.readingPosition(of: $0, in: section) }
        return Self.firstInReadingOrder(positions, rightToLeft: rightToLeft).map { views[$0] }
    }

    /// Where `view` sits in `space`'s layout, top-down: its frame, or for a view inside a scroll view within `space`,
    /// that scroll view's frame followed by the view's frame in the scroll view's document, and so on inward. So a
    /// list's scroll offset never moves its rows above the list, or below what follows it.
    static func readingPosition(of view: NSView, in space: NSView) -> [CGRect] {
        var position = [CGRect]()
        var current = view
        while let scrollView = current.enclosingScrollView, scrollView !== space, scrollView.isDescendant(of: space),
              let document = scrollView.documentView {
            position.insert(topDownFrame(of: current, in: document), at: 0)
            current = scrollView
        }
        position.insert(topDownFrame(of: current, in: space), at: 0)
        return position
    }

    private static func topDownFrame(of view: NSView, in container: NSView) -> CGRect {
        let frame = view.convert(view.bounds, to: container)
        guard !container.isFlipped else { return frame }
        return CGRect(x: frame.minX, y: container.bounds.height - frame.maxY, width: frame.width, height: frame.height)
    }

    /// Two frames whose top edges or centres are this close sit on one row: a label and the taller control beside it.
    static let rowTolerance: CGFloat = 4

    /// The index of the position a reader reaches first (`readingPosition`), compared level by level: the higher row,
    /// then on one row the leading edge, which is the right one in a right-to-left language. On a full tie, the earlier.
    static func firstInReadingOrder(_ positions: [[CGRect]], rightToLeft: Bool) -> Int? {
        positions.indices.min { comesFirst(positions[$0], positions[$1], rightToLeft: rightToLeft) }
    }

    private static func comesFirst(_ a: [CGRect], _ b: [CGRect], rightToLeft: Bool) -> Bool {
        for (frameA, frameB) in zip(a, b) {
            let oneRow = abs(frameA.minY - frameB.minY) <= rowTolerance || abs(frameA.midY - frameB.midY) <= rowTolerance
            guard oneRow else { return frameA.minY < frameB.minY }
            let leadingA = rightToLeft ? -frameA.maxX : frameA.minX
            let leadingB = rightToLeft ? -frameB.maxX : frameB.minX
            guard leadingA == leadingB else { return leadingA < leadingB }
        }
        return false
    }

    func highlightMatches(_ query: String) {
        highlightTargets.forEach { $0.updateHighlight(query) }
    }

    func clearHighlights() {
        highlightTargets.forEach { $0.clear() }
    }
}
