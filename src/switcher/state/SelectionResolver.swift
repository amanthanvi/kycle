import Foundation

struct SelectionWindow: Equatable {
    let id: String
    let visible: Bool
    let lastFocusOrder: Int
    let isMinimized: Bool
    let isWindowlessApp: Bool
    /// Compare membership at the press. A tab group changing its representative can
    /// change focus without adding a window. The reducer's focus notification can
    /// also trail the first selection pass by 2 ms.
    var appearedAfterSummon = false
}

struct SelectionInputs: Equatable {
    let list: [SelectionWindow]
    let selectedIndex: Int
    let selectedTarget: String?
    /// Non-MRU order with a known frontmost app.
    let useLastFocusedRule: Bool
    /// Distinguishes added windows from replacements in `defaultPickIndexAsOfSummon`.
    let visibleCountAtSummon: Int
    /// Until the user chooses a window, `selectedTarget` tracks a provisional default.
    let userPickedSelection: Bool
    let searchActive: Bool
    /// Unknown attention defaults to true. A false negative here would select the
    /// window the user is already looking at.
    var currentWindowIsDrawn = true
    var removalFallback: SelectionRemovalFallback? = nil
}

/// Closing a window can bring another window of its app to the front before or after
/// the close notification. Record successors when the action starts so both orders select the
/// same window. See `testActionHeirIsTheSameWhicheverOrderFocusAndRemovalArrive`.
struct SelectionRemovalFallback: Equatable {
    let target: String
    /// Hidden tab siblings first (after closing one tab, the same window stays, drawn by another tab), then
    /// the visible windows after the target, then the ones before it, nearest first.
    let candidates: [String]
}

struct FrontmostAppWindow: Equatable {
    let visible: Bool
    let isWindowlessApp: Bool
    let isPhantom: Bool
    let isMinimized: Bool
}

enum CurrentWindowDrawEvidence: Equatable {
    case exactWindow(isDrawn: Bool)
    case application([FrontmostAppWindow])
    case unknown
}

/// Reset decisions also forget the user's choice and any pending removal fallback.
/// An empty result can clear the target and hover without resetting the session.
enum SelectionDecision: Equatable {
    case clearTargetAndHover
    case resetThenSelect(Int)
    case resetWithoutSelection
    case selectAt(Int)
}

enum SelectionResolver {
    /// A removal can shift both ends of a move before the next repaint. Check wrap and row
    /// boundaries against the same list as the move. Only a missing target falls back to its slot.
    static func cycle<Element>(in windows: [Element], from index: Int, target: String?, forward: Bool,
                               id: (Element) -> String, isVisible: (Element) -> Bool) -> (from: Int, to: Int)? {
        guard !windows.isEmpty else { return nil }
        let start = resolvedIndex(in: windows, at: index, target: target, id: id) ?? min(max(0, index), windows.count - 1)
        var next = start
        for _ in windows.indices {
            next += forward ? 1 : -1
            if next == windows.count { next = 0 }
            if next < 0 { next = windows.count - 1 }
            if isVisible(windows[next]) { return (start, next) }
        }
        return nil
    }

    /// A cached index is valid only while it still names the displayed window.
    static func resolvedIndex<Element>(in windows: [Element], at index: Int, target: String?,
                                       id: (Element) -> String) -> Int? {
        if windows.indices.contains(index), target == nil || id(windows[index]) == target { return index }
        guard let target else { return nil }
        return windows.firstIndex { id($0) == target }
    }

    static func selectedWindow<Element>(in windows: [Element], at index: Int, target: String?,
                                        id: (Element) -> String) -> Element? {
        resolvedIndex(in: windows, at: index, target: target, id: id).map { windows[$0] }
    }

    /// Reconcile the rendered selection with the current model. Search and default-selection rules take
    /// precedence until the user commits to a target. A visible neighbor replaces a missing target.
    static func decide(_ i: SelectionInputs) -> SelectionDecision {
        guard let first = i.list.firstIndex(where: \.visible) else { return .clearTargetAndHover }
        // Discovery and title updates can reorder the list after a keypress. Until the
        // user moves, a search defaults to the best match and a normal summon to the
        // previously focused window. Only an explicit choice follows its window by id.
        if i.selectedTarget == nil || !i.userPickedSelection {
            guard i.searchActive else { return resetInitialPick(i) }
            // No target: the query changed or the chosen result vanished. Forget that choice, or it would pin this pick.
            return i.selectedTarget == nil ? .resetThenSelect(first) : .selectAt(first)
        }
        if let targetIndex = findTarget(i.list, i.selectedTarget) {
            return .selectAt(targetIndex)
        }
        if let heir = removalHeir(i) { return .selectAt(heir) }
        // Keep the old slot if possible, moving backwards and wrapping around hidden windows.
        let closest = i.list.indices.last { $0 <= i.selectedIndex && i.list[$0].visible }
        return .selectAt(closest ?? i.list.lastIndex(where: \.visible) ?? first)
    }

    /// The caller clears any explicit choice before applying the initial pick.
    static func initialPickIndex(_ i: SelectionInputs) -> Int? {
        if i.useLastFocusedRule, let idx = getLastFocusedOrderWindowIndex(i.list) {
            return idx
        }
        if i.list.count >= 2 && i.list[0].isMinimized && i.list[1].isMinimized {
            return i.list[0].visible ? 0 : nil
        }
        return defaultPickIndexAsOfSummon(i.list, i.visibleCountAtSummon, i.currentWindowIsDrawn)
    }

    /// Normally the second visible window is the previous one. If the current window
    /// is filtered out, the first visible window is already the previous one (#5941).
    ///
    /// Recompute as discovery settles. Skip a newcomer only to the extent the visible
    /// list grew. In Finder, selecting a previously untracked tab can add a window and
    /// hide its sibling at the same time. Skipping that replacement would overshoot.
    /// See `testInitialPickDoesNotStepOverANewcomerThatReplacedADrawnWindow`.
    static func defaultPickIndexAsOfSummon(_ list: [SelectionWindow], _ visibleCountAtSummon: Int,
                                           _ currentWindowIsDrawn: Bool = true) -> Int? {
        var arrivals = max(0, list.count(where: \.visible) - visibleCountAtSummon)
        var first: Int?
        for index in list.indices where list[index].visible {
            if arrivals > 0 && list[index].appearedAfterSummon {
                arrivals -= 1
                continue
            }
            if !currentWindowIsDrawn || first != nil { return index }
            first = index
        }
        if let first { return first }
        // Every visible window arrived after the summon.
        return currentWindowIsDrawn ? secondVisibleIndex(list) : list.firstIndex(where: \.visible)
    }

    /// A hidden background tab can occupy index zero even when the current window
    /// is the first one drawn. Count visible positions. See `testCycleFromZeroBehavior`.
    static func secondVisibleIndex(_ list: [SelectionWindow]) -> Int? {
        guard let first = list.firstIndex(where: \.visible) else { return nil }
        return list[(first + 1)...].firstIndex(where: \.visible) ?? first
    }

    /// Returns the index of the visible non-windowless window with the lowest `lastFocusOrder`.
    static func getLastFocusedOrderWindowIndex(_ list: [SelectionWindow]) -> Int? {
        var bestIndex: Int? = nil
        var bestOrder = Int.max
        for (idx, w) in list.enumerated() {
            if !w.isWindowlessApp && w.visible && w.lastFocusOrder < bestOrder {
                bestOrder = w.lastFocusOrder
                bestIndex = idx
            }
        }
        return bestIndex
    }

    /// macOS can keep an app frontmost after its last window closes or minimizes (#5960).
    /// Only a real window that could be on screen is evidence that a filter hid the
    /// current window (#5941). Otherwise keep the ordinary second-window default.
    static func currentWindowIsDrawn(_ frontmostAppWindows: [FrontmostAppWindow]) -> Bool {
        let candidates = frontmostAppWindows.filter { !$0.isWindowlessApp && !$0.isPhantom && !$0.isMinimized }
        guard !candidates.isEmpty else { return true }
        return candidates.contains { $0.visible }
    }

    static func currentWindowIsDrawn(_ evidence: CurrentWindowDrawEvidence) -> Bool {
        switch evidence {
        case .exactWindow(let isDrawn): return isDrawn
        case .application(let windows): return currentWindowIsDrawn(windows)
        case .unknown: return true
        }
    }

    static func removalFallback(_ list: [SelectionWindow], target: String, tabSiblings: [String]) -> SelectionRemovalFallback? {
        guard let index = list.firstIndex(where: { $0.id == target }) else { return nil }
        let after = list[(index + 1)...].filter { $0.visible }.map { $0.id }
        let before = list[..<index].reversed().filter { $0.visible }.map { $0.id }
        let hiddenSiblings = tabSiblings.filter { id in list.contains { $0.id == id && !$0.visible } }
        return SelectionRemovalFallback(target: target, candidates: hiddenSiblings + after + before)
    }

    private static func removalHeir(_ i: SelectionInputs) -> Int? {
        guard let fallback = i.removalFallback, fallback.target == i.selectedTarget else { return nil }
        return fallback.candidates.lazy.compactMap { findTarget(i.list, $0) }.first
    }

    /// Find the user's chosen window by id, returning its current index if visible.
    static func findTarget(_ list: [SelectionWindow], _ targetId: String?) -> Int? {
        guard let targetId else { return nil }
        return list.firstIndex { $0.id == targetId && $0.visible }
    }

    // MARK: - Internal

    private static func resetInitialPick(_ i: SelectionInputs) -> SelectionDecision {
        if let idx = initialPickIndex(i) {
            return .resetThenSelect(idx)
        }
        return .resetWithoutSelection
    }

    /// An insertion can leave the hover index in bounds but pointing to a neighbor.
    static func reanchorHover(target: String?, in ids: [String]) -> Int? {
        guard let target else { return nil }
        return ids.firstIndex(of: target)
    }

}
