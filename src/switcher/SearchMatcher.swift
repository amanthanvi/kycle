import Foundation

struct MatchResult: Equatable {
    enum Tier: Int {
        case exact = 1000, prefix = 800, wordPrefix = 600, substring = 400, acronym = 200, fuzzy = 100
    }

    let tier: Tier
    let score: Int
    /// Character offsets in the original string. An acronym highlights just its initials.
    let spans: [Range<Int>]
}

struct SearchText {
    let original: String
    private(set) var chars = [Character]()
    private(set) var offsets = [Int]()
    private(set) var words = [Range<Int>]()
    private(set) var wholeWords = [Range<Int>]()
    private(set) var wordStarts = [Bool]()

    init(_ text: String) {
        original = text
        let capacity = min(text.utf8.count, 512)
        chars.reserveCapacity(capacity)
        offsets.reserveCapacity(capacity)
        wordStarts.reserveCapacity(capacity)
        var previous: Character?
        var word: Int?
        var wholeWord: Int?
        for (index, c) in text.enumerated() {
            defer { previous = c }
            guard !Self.isWhitespace(c) else { continue }
            let hardStart = Self.isAlphaNum(c) && !(previous.map(Self.isAlphaNum) ?? false)
            let start = hardStart || (Self.isUpper(c) && previous.map(Self.isLower) == true)
            if let byte = c.asciiValue {
                let folded = (65...90).contains(byte) ? Character(UnicodeScalar(byte + 32)) : c
                append(folded, index, start, hardStart, &word, &wholeWord)
            } else {
                let folded = String(c).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                for (i, letter) in folded.enumerated() {
                    append(letter, index, i == 0 && start, i == 0 && hardStart, &word, &wholeWord)
                }
            }
        }
        if let word { words.append(word..<chars.count) }
        if let wholeWord { wholeWords.append(wholeWord..<chars.count) }
    }

    /// "GitHub" has two initials for an acronym but is a single word for typo correction.
    private mutating func append(_ c: Character, _ index: Int, _ start: Bool, _ hardStart: Bool,
                                 _ word: inout Int?, _ wholeWord: inout Int?) {
        let separator = !Self.isAlphaNum(c)
        if start || separator {
            if let word { words.append(word..<chars.count) }
            word = start ? chars.count : nil
        }
        if hardStart || separator {
            if let wholeWord { wholeWords.append(wholeWord..<chars.count) }
            wholeWord = hardStart ? chars.count : nil
        }
        wordStarts.append(start)
        chars.append(c)
        offsets.append(index)
    }

    func originalRange(_ span: Range<Int>) -> Range<Int> {
        offsets[span.lowerBound]..<(offsets[span.upperBound - 1] + 1)
    }

    static func isAlphaNum(_ c: Character) -> Bool {
        if let byte = c.asciiValue {
            return (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
        }
        return c.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
    }

    private static func isUpper(_ c: Character) -> Bool {
        if let byte = c.asciiValue { return (65...90).contains(byte) }
        return c.unicodeScalars.allSatisfy { CharacterSet.uppercaseLetters.contains($0) }
    }

    private static func isLower(_ c: Character) -> Bool {
        if let byte = c.asciiValue { return (97...122).contains(byte) }
        return c.unicodeScalars.allSatisfy { CharacterSet.lowercaseLetters.contains($0) }
    }

    private static func isWhitespace(_ c: Character) -> Bool {
        if let byte = c.asciiValue { return byte == 32 || (9...13).contains(byte) }
        return c.unicodeScalars.allSatisfy { CharacterSet.whitespacesAndNewlines.contains($0) }
    }
}

struct SearchMatcher {
    let query: SearchText
    private let caseQuery: [Character]?

    init(_ query: String) {
        self.query = SearchText(query)
        caseQuery = query.contains(where: \.isUppercase) ? Array(query) : nil
    }

    func match(_ text: SearchText) -> MatchResult? {
        let q = query.chars
        let t = text.chars
        guard !q.isEmpty, !t.isEmpty else { return nil }
        if t.starts(with: q) {
            return result(q.count == t.count ? .exact : .prefix, text, 0..<q.count)
        }
        for word in text.words where word.lowerBound > 0 && word.count >= q.count {
            if t[word].starts(with: q) {
                return result(.wordPrefix, text, word.lowerBound..<(word.lowerBound + q.count))
            }
        }
        if q.count < t.count {
            for i in 1...(t.count - q.count) where t[i...].starts(with: q) {
                return result(.substring, text, i..<(i + q.count))
            }
        }
        if let initials = acronym(in: text) {
            return result(.acronym, text, initials[0]..<(initials[initials.count - 1] + 1), initials: initials)
        }
        guard q.count >= 3 else { return nil }
        return fuzzyMatch(in: text)
    }

    private func acronym(in text: SearchText) -> [Int]? {
        guard text.words.count >= query.chars.count else { return nil }
        var initials = [Int]()
        for word in text.words where text.chars[word.lowerBound] == query.chars[initials.count] {
            initials.append(word.lowerBound)
            if initials.count == query.chars.count { return initials }
        }
        return nil
    }

    private func fuzzyMatch(in text: SearchText) -> MatchResult? {
        let length = query.chars.count
        let limit = length <= 9 ? 1 : 2
        let minimum = length - limit
        var best: MatchResult?
        for word in text.wholeWords where word.count >= minimum {
            let distances = WordDistance.prefixDistances(query.chars, text.chars[word], limit: limit)
            for i in distances.indices where distances[i] <= limit {
                let penalty = 25 * distances[i] + min(30, 5 * (word.count - i))
                let span = word.lowerBound..<(word.lowerBound + i)
                let candidate = result(.fuzzy, text, span, penalty: penalty)
                if candidate.score > (best?.score ?? 0) { best = candidate }
            }
        }
        return best
    }

    private func result(_ tier: MatchResult.Tier, _ text: SearchText, _ span: Range<Int>,
                        initials: [Int]? = nil, penalty: Int = 0) -> MatchResult {
        let start = span.lowerBound
        let end = span.upperBound
        let boundary = start == 0 || text.wordStarts[start]
        var score = tier.rawValue - penalty + max(0, 60 - start)
        if boundary { score += 15 }
        if boundary && tier != .acronym && tier != .fuzzy,
           end == text.chars.count || text.wordStarts[end] || !SearchText.isAlphaNum(text.chars[end]) {
            score += 10
        }
        let coverage = Double(30 * query.chars.count) / Double(text.chars.count)
        score += min(30, Int(coverage.rounded()))
        if let caseQuery, tier != .fuzzy {
            score += caseBonus(caseQuery, text, start, initials)
        }
        let spans = initials?.map { text.originalRange($0..<($0 + 1)) } ?? [text.originalRange(span)]
        return MatchResult(tier: tier, score: score, spans: spans)
    }

    private func caseBonus(_ originalQuery: [Character], _ text: SearchText, _ start: Int, _ initials: [Int]?) -> Int {
        let original = Array(text.original)
        var bonus = 0
        for i in query.chars.indices {
            let offset = query.offsets[i]
            // A single character like ß can fold into several consecutive letters.
            if initials == nil, i > 0, offset == query.offsets[i - 1] { continue }
            let position = initials?[i] ?? (start + i)
            if originalQuery[offset] == original[text.offsets[position]] { bonus += 5 }
            if bonus == 30 { break }
        }
        return bonus
    }
}
