/// Each insertion, deletion, substitution or adjacent transposition costs one edit.
/// A character can participate in one transposition (optimal string alignment distance).
enum WordDistance {
    static func distance(_ lhs: [Character], _ rhs: [Character]) -> Int {
        // Replacing the common length and inserting the rest always fits this bound.
        let row = prefixDistances(lhs, rhs[...], limit: max(lhs.count, rhs.count))
        return row[rhs.count]
    }

    /// The last row of the bounded edit-distance table scores every eligible prefix of a word.
    /// A transposition reaches back two rows. No other rows need to survive a step.
    static func prefixDistances(_ query: [Character], _ word: ArraySlice<Character>, limit: Int) -> ArraySlice<Int> {
        let minimum = max(0, query.count - limit)
        let maximum = min(word.count, query.count + limit)
        guard minimum <= maximum else { return [] }
        var previous = Array(0...maximum)
        var older = Array(repeating: limit + 1, count: maximum + 1)
        var row = older
        let start = word.startIndex
        for i in query.indices {
            let low = max(0, i - limit)
            let high = min(maximum, i + 1 + limit)
            row[low] = low == 0 ? i + 1 : limit + 1
            var smallest = row[low]
            for j in low..<high {
                let cost = query[i] == word[start + j] ? 0 : 1
                var edits = min(previous[j] + cost, previous[j + 1] + 1, row[j] + 1)
                if i > 0, j > 0, query[i] == word[start + j - 1], query[i - 1] == word[start + j] {
                    edits = min(edits, older[j - 1] + 1)
                }
                row[j + 1] = edits
                smallest = min(smallest, edits)
            }
            guard smallest <= limit else { return [] }
            swap(&older, &previous)
            swap(&previous, &row)
        }
        return previous[minimum...maximum]
    }
}
