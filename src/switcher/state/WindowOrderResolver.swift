import Foundation

/// A search only needs these two facts. Building the full WindowState would also resolve
/// tab membership and phantom windows on every keystroke.
struct SearchRank: Comparable {
    let relevance: Double
    let lastFocusOrder: Int

    static func < (lhs: SearchRank, rhs: SearchRank) -> Bool {
        if lhs.relevance != rhs.relevance { return lhs.relevance > rhs.relevance }
        return lhs.lastFocusOrder < rhs.lastFocusOrder
    }
}

enum OrderSortType: Equatable { case recentlyFocused, recentlyCreated, alphabetical, space }

struct OrderWindow: Equatable {
    let isWindowlessApp: Bool
    let isHidden: Bool
    let isMinimized: Bool
    let isOnAllSpaces: Bool
    let firstSpace: Int?
    let lastFocusOrder: Int
    let creationOrder: Int
    let appName: String
    let title: String
}

struct ApplicationRepresentativeCandidate: Equatable {
    let id: String
    let isCurrentAttention: Bool
    let isLastAttention: Bool
    let isMainWindow: Bool
    let lastFocusOrder: Int
    let creationOrder: Int
}

enum ApplicationRepresentativeResolver {
    static func pick(_ candidates: [ApplicationRepresentativeCandidate], stableId: String?) -> String? {
        guard !candidates.isEmpty else { return nil }
        if let current = best(candidates.filter { $0.isCurrentAttention }) { return current.id }
        if let stableId, candidates.contains(where: { $0.id == stableId }) { return stableId }
        if let attended = best(candidates.filter { $0.isLastAttention }) { return attended.id }
        if let main = best(candidates.filter { $0.isMainWindow }) { return main.id }
        return best(candidates)?.id
    }

    private static func best(_ candidates: [ApplicationRepresentativeCandidate])
        -> ApplicationRepresentativeCandidate? {
        candidates.min {
            if $0.lastFocusOrder != $1.lastFocusOrder { return $0.lastFocusOrder < $1.lastFocusOrder }
            if $0.creationOrder != $1.creationOrder { return $0.creationOrder > $1.creationOrder }
            return $0.id < $1.id
        }
    }
}

enum WindowOrderResolver {
    static func isOrderedBefore(_ a: OrderWindow, _ b: OrderWindow,
                                windowlessAtEnd: Bool = false, hiddenAtEnd: Bool = false, minimizedAtEnd: Bool = false,
                                sortType: OrderSortType = .recentlyFocused) -> Bool {
        if windowlessAtEnd && a.isWindowlessApp != b.isWindowlessApp { return b.isWindowlessApp }
        if hiddenAtEnd && a.isHidden != b.isHidden { return b.isHidden }
        if minimizedAtEnd && a.isMinimized != b.isMinimized { return b.isMinimized }
        switch sortType {
        case .recentlyFocused: return a.lastFocusOrder < b.lastFocusOrder
        case .recentlyCreated: return a.creationOrder > b.creationOrder
        case .alphabetical: return alphabetical(a, b)
        case .space:
            if a.isOnAllSpaces != b.isOnAllSpaces { return a.isOnAllSpaces }
            if !a.isOnAllSpaces && a.firstSpace != b.firstSpace {
                guard let first = a.firstSpace else { return false }
                guard let second = b.firstSpace else { return true }
                return first < second
            }
            return alphabetical(a, b)
        }
    }

    private static func alphabetical(_ a: OrderWindow, _ b: OrderWindow) -> Bool {
        let app = a.appName.localizedStandardCompare(b.appName)
        if app != .orderedSame { return app == .orderedAscending }
        let title = a.title.localizedStandardCompare(b.title)
        if title != .orderedSame { return title == .orderedAscending }
        return a.lastFocusOrder < b.lastFocusOrder
    }
}
