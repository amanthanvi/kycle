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

/// How the search reads one character. Each lookup is a bridged Foundation call per scalar, so none is made whose
/// answer follows from another: letters of either case are alphanumeric, whitespace is not (`testCharacterSetsNest`).
struct CharacterTraits {
    let isAlphaNum, isUpper, isLower, isWhitespace: Bool
    /// One character can fold to several, or to none.
    let folded: [(letter: Character, isAlphaNum: Bool)]

    init(_ c: Character) {
        func all(_ set: CharacterSet) -> Bool { c.unicodeScalars.allSatisfy { set.contains($0) } }
        isAlphaNum = all(.alphanumerics)
        isUpper = isAlphaNum && all(.uppercaseLetters)
        isLower = isAlphaNum && !isUpper && all(.lowercaseLetters)
        isWhitespace = !isAlphaNum && all(.whitespacesAndNewlines)
        folded = String(c).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .map { ($0, SearchText.isAlphaNum($0)) }
    }

    /// Titles repeat a small set of characters. The key is `ExactText` because É is an uppercase letter and
    /// E with a combining accent is not, while the two are equal as `Character`s.
    struct Cache {
        private var traits = [ExactText: CharacterTraits]()
        private let capacity: Int
        var count: Int { traits.count }

        init(capacity: Int = 4096) {
            self.capacity = capacity
        }

        subscript(c: Character) -> CharacterTraits {
            mutating get {
                let key = ExactText(String(c))
                if let known = traits[key] { return known }
                let new = CharacterTraits(c)
                if traits.count < capacity { traits[key] = new }
                return new
            }
        }
    }
}

struct SearchText {
    let original: String
    private(set) var chars = [Character]()
    private(set) var offsets = [Int]()
    private(set) var words = [Range<Int>]()
    private(set) var wholeWords = [Range<Int>]()
    private(set) var wordStarts = [Bool]()

    init(_ text: String) {
        var cache = CharacterTraits.Cache()
        self.init(text, &cache)
    }

    /// ASCII never reaches the cache.
    init(_ text: String, _ cache: inout CharacterTraits.Cache) {
        original = text
        let capacity = min(text.utf8.count, 512)
        chars.reserveCapacity(capacity)
        offsets.reserveCapacity(capacity)
        wordStarts.reserveCapacity(capacity)
        var word: Int?
        var wholeWord: Int?
        var afterAlphaNum = false
        var afterLower = false
        for (index, c) in text.enumerated() {
            if let byte = c.asciiValue {
                let upper = (65...90).contains(byte)
                let lower = (97...122).contains(byte)
                let alphaNum = upper || lower || (48...57).contains(byte)
                defer { (afterAlphaNum, afterLower) = (alphaNum, lower) }
                guard byte != 32, !(9...13).contains(byte) else { continue }
                let hardStart = alphaNum && !afterAlphaNum
                append(upper ? Character(UnicodeScalar(byte + 32)) : c, index, alphaNum,
                       hardStart || (upper && afterLower), hardStart, &word, &wholeWord)
                continue
            }
            let traits = cache[c]
            defer { (afterAlphaNum, afterLower) = (traits.isAlphaNum, traits.isLower) }
            guard !traits.isWhitespace else { continue }
            let hardStart = traits.isAlphaNum && !afterAlphaNum
            let start = hardStart || (traits.isUpper && afterLower)
            for (i, folded) in traits.folded.enumerated() {
                append(folded.letter, index, folded.isAlphaNum, i == 0 && start, i == 0 && hardStart, &word, &wholeWord)
            }
        }
        if let word { words.append(word..<chars.count) }
        if let wholeWord { wholeWords.append(wholeWord..<chars.count) }
    }

    /// "GitHub" has two initials for an acronym but is a single word for typo correction.
    private mutating func append(_ c: Character, _ index: Int, _ alphaNum: Bool, _ start: Bool, _ hardStart: Bool,
                                 _ word: inout Int?, _ wholeWord: inout Int?) {
        if start || !alphaNum {
            if let word { words.append(word..<chars.count) }
            word = start ? chars.count : nil
        }
        if hardStart || !alphaNum {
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
