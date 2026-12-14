import Foundation

/// The full accessibility label and the ranges to paint come from the same snapshot.
/// Omit either name when the title preference only shows the other one.
struct TileTitle {
    let text: String
    let spans: [Range<Int>]?

    init(appName: String?, windowTitle: String?, result: Search.Result?) {
        guard let appName else {
            text = windowTitle ?? ""
            spans = result.map { $0.title?.spans ?? [] }
            return
        }
        guard let windowTitle, windowTitle != appName else {
            text = appName
            spans = result.map { $0.app?.spans ?? [] }
            return
        }
        let combined = appName + " - " + windowTitle
        text = combined
        spans = result.map { match in
            let app = match.app?.spans ?? []
            guard let title = match.title else { return app }
            // A leading combining mark can join the separator's trailing space.
            let offset = combined.count - windowTitle.count
            return app + title.spans.map { ($0.lowerBound + offset)..<($0.upperBound + offset) }
        }
    }
}

/// Search spans count Characters in the full title. AppKit colors UTF-16 ranges in the
/// clipped title. Keep the conversion with the measured text so it survives a query edit.
struct TileTitleLayout {
    enum Truncation { case head, middle, tail }

    let text: String
    private let hidden: Range<Int>
    private let offsets: [Int]
    private let count: Int

    init(_ title: String, width: CGFloat, truncation: Truncation, measure: (String) -> CGFloat) {
        guard width > 0, !title.isEmpty else {
            text = ""
            count = 0
            hidden = 0..<0
            offsets = [0]
            return
        }
        let chars = Array(title)
        count = chars.count
        let cut = measure(title) <= width ? 0..<0 : Self.cut(chars, width, truncation, measure)
        hidden = cut
        text = cut.isEmpty ? title : Self.clipped(chars, cut)
        // A leading combining mark may join the ellipsis. Measure each original piece
        // separately so the offsets still index the same characters as the search.
        var ends = [0]
        ends.reserveCapacity(chars.count - cut.count + 2)
        for c in chars[..<cut.lowerBound] { ends.append(ends.last! + c.utf16.count) }
        if !cut.isEmpty { ends.append(ends.last! + 1) }
        for c in chars[cut.upperBound...] { ends.append(ends.last! + c.utf16.count) }
        offsets = ends
    }

    func highlights(_ spans: [Range<Int>]) -> [NSRange] {
        spans.compactMap {
            let span = $0.clamped(to: 0..<count)
            guard !span.isEmpty else { return nil }
            let start = offsets[visibleIndex(span.lowerBound)]
            let end = offsets[visibleIndex(span.upperBound - 1) + 1]
            return NSRange(location: start, length: end - start)
        }
    }

    private func visibleIndex(_ index: Int) -> Int {
        guard !hidden.isEmpty, index >= hidden.lowerBound else { return index }
        return index < hidden.upperBound ? hidden.lowerBound : index - hidden.count + 1
    }

    private static func cut(_ chars: [Character], _ width: CGFloat, _ truncation: Truncation,
                            _ measure: (String) -> CGFloat) -> Range<Int> {
        func hiddenRange(keeping kept: Int) -> Range<Int> {
            let removed = chars.count - kept
            switch truncation {
            case .head: return 0..<removed
            case .tail: return kept..<chars.count
            case .middle:
                let left = min(kept, (chars.count + 1) / 2 - removed / 2)
                return left..<(left + removed)
            }
        }
        var low = 0
        var high = chars.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if measure(clipped(chars, hiddenRange(keeping: mid))) <= width {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return hiddenRange(keeping: low)
    }

    private static func clipped(_ chars: [Character], _ cut: Range<Int>) -> String {
        String(chars[..<cut.lowerBound]) + "…" + String(chars[cut.upperBound...])
    }
}
