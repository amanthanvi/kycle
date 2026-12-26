import Cocoa

/// A section keeps the controls built with it. The sidebar rows and editors of Controls and Exceptions
/// change their text afterwards, so those views must be replaced together after every change.
final class SettingsSectionSearchContent {
    private let baseStrings: [String]
    private let baseTargets: [SettingsSearchHighlightTarget]
    private var dynamicStrings: [String] = []
    private var dynamicTargets: [SettingsSearchHighlightTarget] = []

    init(strings: [String] = [], targets: [SettingsSearchHighlightTarget] = []) {
        baseStrings = strings
        // A factory and the walk of the finished section can register the same view. Keep the walk's
        // entry first because it sees the final segment labels. Disclosure actions have no view.
        var seen = Set<ObjectIdentifier>()
        baseTargets = targets.filter { target in
            guard let view = target.view else { return true }
            return seen.insert(ObjectIdentifier(view)).inserted
        }
    }

    /// The outgoing targets are cleared first: their views can still be shown, with other text, and nothing else
    /// would remove the highlight.
    func setDynamic(strings: [String], targets: [SettingsSearchHighlightTarget]) {
        dynamicTargets.forEach { $0.clear() }
        dynamicStrings = strings
        dynamicTargets = targets
    }

    var searchableStrings: [String] { baseStrings + dynamicStrings }
    var highlightTargets: [SettingsSearchHighlightTarget] { baseTargets + dynamicTargets }

    /// True when the query is empty (everything matches) or any base/dynamic string or highlight
    /// target matches it. Drives whether the section stays visible in filtered search results.
    func matches(_ query: SettingsSearch) -> Bool {
        if query.isEmpty { return true }
        if searchableStrings.contains(where: query.matches) { return true }
        return highlightTargets.contains { $0.hasMatch(query) }
    }

    /// Where the section's first match sits, to bring into view when the section is picked during a search: the
    /// highlighted view that comes first in reading order. Hidden views do not count, so call this after
    /// `highlightMatches`, which shows the rows behind a disclosure it opens; nor do views no longer in `section`, which a
    /// target outlives from a rebuild of its rows to the refresh that follows. A shown control matched without a highlight of its own (a
    /// plain button) counts through its place (`SettingsSearchHighlight.targetOrPlace`).
    func firstMatch(_ query: SettingsSearch, in section: NSView, rightToLeft: Bool) -> NSView? {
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

    /// A frame whose top edge or centre is this close to the topmost frame's sits on its row: a label and the taller
    /// control beside it.
    static let rowTolerance: CGFloat = 4

    /// The index of the position a reader reaches first (`readingPosition`): of the topmost frame's row, the leading
    /// frame, which is the right one in a right-to-left language. The row is measured from the topmost frame alone,
    /// since "within the tolerance" chains: with frames 4 points apart in turn, the first and the third are not on one
    /// row. Of frames level in top and leading edge, the topmost is the shorter; width cannot change the row, which is
    /// measured from that frame's top and centre. In the row, frames level on both counts go to the shorter, then the
    /// narrower, so the answer does not depend on the order the positions come in, unless two frames are the same.
    /// Positions are compared level by level: matches whose frames are the same at one level, the rows of one list, are
    /// told apart at the next. On a full tie, the earlier.
    static func firstInReadingOrder(_ positions: [[CGRect]], rightToLeft: Bool) -> Int? {
        firstOnTopRow(among: Array(positions.indices), positions, level: 0, rightToLeft: rightToLeft)
    }

    private static func firstOnTopRow(among candidates: [Int], _ positions: [[CGRect]], level: Int, rightToLeft: Bool) -> Int? {
        if let container = candidates.first(where: { positions[$0].count <= level }) { return container }
        func frame(_ index: Int) -> CGRect { positions[index][level] }
        func leading(_ index: Int) -> CGFloat { rightToLeft ? -frame(index).maxX : frame(index).minX }
        func size(_ index: Int) -> (CGFloat, CGFloat) { (frame(index).height, frame(index).width) }
        guard let topmost = candidates.min(by: { (frame($0).minY, leading($0), frame($0).height) < (frame($1).minY, leading($1), frame($1).height) })
        else { return nil }
        let row = candidates.filter {
            abs(frame($0).minY - frame(topmost).minY) <= rowTolerance || abs(frame($0).midY - frame(topmost).midY) <= rowTolerance
        }
        guard let first = row.min(by: { (leading($0), frame($0).minY, size($0).0, size($0).1) < (leading($1), frame($1).minY, size($1).0, size($1).1) })
        else { return nil }
        let sameFrame = row.filter { frame($0) == frame(first) }
        return sameFrame.count > 1 ? firstOnTopRow(among: sameFrame, positions, level: level + 1, rightToLeft: rightToLeft) : first
    }

    /// Whether a click in the Settings sidebar brings the selected section's first match back: one released on the
    /// row selected once it is over, as it is drawn: its one column, which the selection highlight fills
    /// (`clickedRow` is -1 below the rows, `clickedColumn` -1 beside the sidebar and in the 10-point margin at each
    /// end of a row). A click on the row already selected changes no selection, so no notice of one reaches
    /// `SettingsWindow`, which then scrolls as for a pick in the filtered sidebar; a click that selected another row
    /// has scrolled there already, and scrolls to the same place again. Only while a query is active; with none,
    /// such a click does nothing, as on main.
    static func clickScrollsToFirstMatch(clickedRow: Int, clickedColumn: Int, selectedRow: Int, query: SettingsSearch) -> Bool {
        clickedRow >= 0 && clickedColumn >= 0 && clickedRow == selectedRow && !query.isEmpty
    }

    func highlightMatches(_ query: SettingsSearch) {
        highlightTargets.forEach { $0.updateHighlight(query) }
    }

    /// After `setDynamic`. The base is left alone: its text is the same, and one of its targets opens a disclosure that
    /// may have been closed by hand since the search.
    func highlightDynamicMatches(_ query: SettingsSearch) {
        dynamicTargets.forEach { $0.updateHighlight(query) }
    }

    func clearHighlights() {
        highlightTargets.forEach { $0.clear() }
    }
}
