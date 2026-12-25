import Foundation

/// Swift strings compare canonically. Two equal strings can have different UTF-16 offsets
/// and different scalar case boundaries, so a cached layout or match needs the exact spelling.
struct ExactText: Hashable {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    static func == (lhs: ExactText, rhs: ExactText) -> Bool {
        lhs.text.utf8.elementsEqual(rhs.text.utf8)
    }

    func hash(into hasher: inout Hasher) {
        var text = text
        text.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
    }
}

/// One search per switcher session. Windows often share an app name, and selection, layout and
/// drawing all ask about the same title. Cache misses as well as hits until the next edit.
final class Search {
    enum Selection { case preserve, reset }

    struct Result {
        let app: MatchResult?
        let title: MatchResult?

        var relevance: Double {
            max(Double(app?.score ?? 0) * 1.02, Double(title?.score ?? 0))
        }
    }

    private struct Entry {
        let text: SearchText
        let revision: Int
        let match: MatchResult?
    }

    private var entries = [ExactText: Entry]()
    private var characters = CharacterTraits.Cache()
    private let capacity: Int
    private var revision = 0
    private var matcher: SearchMatcher?
    private(set) var query = ""
    var entryCount: Int { entries.count }
    var isActive: Bool { matcher != nil }

    init(capacity: Int = 4096) {
        self.capacity = capacity
    }

    /// Apply the decision at edit time. A second shortcut can clear the query and
    /// cycle again before the first frame, so a delayed reset would undo that move.
    @discardableResult
    func update(_ query: String) -> Selection {
        guard ExactText(query) != ExactText(self.query) else { return .preserve }
        let previous = matcher?.query.chars ?? []
        self.query = query
        revision += 1
        let next = SearchMatcher(query)
        matcher = next.query.chars.isEmpty ? nil : next
        return next.query.chars == previous ? .preserve : .reset
    }

    func result(appName: String?, title: String) -> Result {
        Result(app: appName.flatMap(match), title: match(title))
    }

    func match(_ text: String) -> MatchResult? {
        guard let matcher, !text.isEmpty else { return nil }
        // A bridged non-ASCII title is not contiguous UTF-8, so each read below would transcode it again.
        var text = text
        text.makeContiguousUTF8()
        let key = ExactText(text)
        let entry = entries[key]
        if let entry, entry.revision == revision { return entry.match }
        let prepared = entry?.text ?? SearchText(text, &characters)
        let match = matcher.match(prepared)
        if entry == nil && entries.count >= capacity { entries.removeAll(keepingCapacity: true) }
        entries[key] = Entry(text: prepared, revision: revision, match: match)
        return match
    }
}
