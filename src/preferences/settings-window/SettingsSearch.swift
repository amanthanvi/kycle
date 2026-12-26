import Foundation

fileprivate struct SettingsSearchToken {
    let normalized: [Character]
    let normalizedToOriginal: [Int]
}

/// One query for filtering, highlighting and scrolling. A label often participates in all three.
/// Cache hits and misses by the current text so a rebuilt or edited row can never reuse stale ranges.
final class SettingsSearch {
    private struct TokenMatch {
        let score: Double
        let ranges: [Range<Int>]
    }

    private let queryTokens: [[Character]]
    private var results = [String: [Range<Int>]]()

    init(_ query: String) {
        queryTokens = Self.tokens(query).map(\.normalized)
    }

    var isEmpty: Bool { queryTokens.isEmpty }

    func matches(_ text: String) -> Bool {
        !ranges(in: text).isEmpty
    }

    func ranges(in text: String) -> [Range<Int>] {
        guard !isEmpty else { return [] }
        if let cached = results[text] { return cached }
        let ranges = findRanges(in: text)
        results[text] = ranges
        return ranges
    }

    private func findRanges(in text: String) -> [Range<Int>] {
        let textTokens = Self.tokens(text)
        var matchedRanges = [Range<Int>]()
        for queryToken in queryTokens {
            guard let bestMatch = Self.bestMatch(for: queryToken, in: textTokens) else { return [] }
            matchedRanges.append(contentsOf: bestMatch.ranges)
        }
        if queryTokens.count > 1 && matchedRanges.count > 1 {
            return Self.mergeRangesAcrossSeparators(matchedRanges, in: Array(text))
        }
        return Self.mergeRanges(matchedRanges)
    }

    private static func bestMatch(for queryToken: [Character], in textTokens: [SettingsSearchToken]) -> TokenMatch? {
        var best: TokenMatch?
        for token in textTokens {
            guard let candidate = scoreTokenMatch(queryToken, token) else { continue }
            if candidate.score == 1 { return candidate }
            if candidate.score > (best?.score ?? 0) { best = candidate }
        }
        return best
    }

    private static func scoreTokenMatch(_ query: [Character], _ token: SettingsSearchToken) -> TokenMatch? {
        let tokenChars = token.normalized
        let queryLength = query.count
        let tokenLength = tokenChars.count
        guard queryLength > 0, tokenLength > 0 else { return nil }
        if queryLength <= 2 {
            guard let exactRange = firstExactRange(of: query, in: tokenChars) else { return nil }
            return TokenMatch(score: 1, ranges: [originalRange(from: exactRange, using: token)])
        }
        let requiredLength = minimumLcsLength(queryLength)
        guard tokenLength >= requiredLength else { return nil }
        // An exact substring covers the entire query and needs only the extra characters inserted.
        let exactRange = firstExactRange(of: query, in: tokenChars)
        let lcsIndexes = exactRange == nil ? lcsTokenIndexes(query, tokenChars) : []
        let coverage = exactRange?.count ?? lcsIndexes.count
        guard coverage >= requiredLength else { return nil }
        let distance = exactRange == nil ? WordDistance.distance(query, tokenChars) : tokenLength - queryLength
        let distanceScore = 1 - Double(distance) / Double(max(queryLength, tokenLength))
        let prefixLength = commonPrefixLength(query, tokenChars)
        let prefixScore = Double(prefixLength) / Double(min(queryLength, tokenLength))
        let coverageScore = Double(coverage) / Double(queryLength)
        var score = distanceScore * 0.64 + prefixScore * 0.23 + coverageScore * 0.13
        if let exactRange {
            let extra = Double(tokenLength - queryLength)
            score = max(score, 0.86 - extra * 0.01)
            if prefixLength == queryLength { score = max(score, 0.92 - extra * 0.015) }
            // Above any word that only resembles the query, however long this one is.
            return TokenMatch(score: 1 + score, ranges: [originalRange(from: exactRange, using: token)])
        }
        guard score >= minimumScore(queryLength) else { return nil }
        return TokenMatch(score: score, ranges: originalRanges(from: lcsIndexes, using: token))
    }

    private static func minimumScore(_ queryLength: Int) -> Double {
        switch queryLength {
        case 0...2: return 1
        case 3: return 0.74
        case 4: return 0.68
        case 5: return 0.64
        case 6...7: return 0.60
        default: return 0.56
        }
    }

    private static func minimumLcsLength(_ queryLength: Int) -> Int {
        if queryLength <= 2 { return queryLength }
        if queryLength == 3 { return 2 }
        if queryLength <= 5 { return Int(ceil(Double(queryLength) * 0.6)) }
        return Int(ceil(Double(queryLength) * 0.55))
    }

    private static func mergeRanges(_ ranges: [Range<Int>]) -> [Range<Int>] {
        mergeRanges(ranges) { _, _ in false }
    }

    private static func mergeRangesAcrossSeparators(_ ranges: [Range<Int>], in textCharacters: [Character]) -> [Range<Int>] {
        mergeRanges(ranges) {
            onlySeparatorsBetween($0, $1, in: textCharacters)
        }
    }

    private static func mergeRanges(_ ranges: [Range<Int>], _ shouldMergeGap: (Int, Int) -> Bool) -> [Range<Int>] {
        if ranges.isEmpty { return [] }
        let sorted = ranges.sorted {
            if $0.lowerBound == $1.lowerBound {
                return $0.upperBound < $1.upperBound
            }
            return $0.lowerBound < $1.lowerBound
        }
        var merged = [sorted[0]]
        sorted.dropFirst().forEach { range in
            let lastIndex = merged.count - 1
            let lastRange = merged[lastIndex]
            if range.lowerBound <= lastRange.upperBound || shouldMergeGap(lastRange.upperBound, range.lowerBound) {
                merged[lastIndex] = lastRange.lowerBound..<max(lastRange.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    private static func onlySeparatorsBetween(_ start: Int, _ end: Int, in textCharacters: [Character]) -> Bool {
        guard start < end else { return true }
        guard start >= 0, end <= textCharacters.count else { return false }
        for index in start..<end {
            if !normalizedCharacters(textCharacters[index]).isEmpty { return false }
        }
        return true
    }

    private static func firstExactRange(of query: [Character], in token: [Character]) -> Range<Int>? {
        if query.isEmpty || query.count > token.count { return nil }
        for start in 0...(token.count - query.count) {
            if token[start..<(start + query.count)].elementsEqual(query) {
                return start..<(start + query.count)
            }
        }
        return nil
    }

    private static func commonPrefixLength(_ lhs: [Character], _ rhs: [Character]) -> Int {
        let commonLength = min(lhs.count, rhs.count)
        if commonLength == 0 { return 0 }
        for i in 0..<commonLength where lhs[i] != rhs[i] {
            return i
        }
        return commonLength
    }

    /// Recover the characters to highlight from the longest common subsequence.
    /// On a tie, skip the query character first so the earlier label character wins.
    private static func lcsTokenIndexes(_ query: [Character], _ token: [Character]) -> [Int] {
        let width = token.count + 1
        var lengths = Array(repeating: 0, count: (query.count + 1) * width)
        for i in query.indices.reversed() {
            for j in token.indices.reversed() {
                let cell = i * width + j
                lengths[cell] = query[i] == token[j]
                    ? 1 + lengths[cell + width + 1]
                    : max(lengths[cell + width], lengths[cell + 1])
            }
        }
        var i = 0
        var j = 0
        var matchedIndexes = [Int]()
        while i < query.count && j < token.count {
            let cell = i * width + j
            if query[i] == token[j] {
                matchedIndexes.append(j)
                i += 1
                j += 1
            } else if lengths[cell + width] >= lengths[cell + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return matchedIndexes
    }

    private static func originalRange(from normalizedRange: Range<Int>, using token: SettingsSearchToken) -> Range<Int> {
        let start = token.normalizedToOriginal[normalizedRange.lowerBound]
        let end = token.normalizedToOriginal[normalizedRange.upperBound - 1] + 1
        return start..<end
    }

    private static func originalRanges(from normalizedIndexes: [Int], using token: SettingsSearchToken) -> [Range<Int>] {
        if normalizedIndexes.isEmpty { return [] }
        var ranges = [Range<Int>]()
        var runStart = normalizedIndexes[0]
        var runEnd = normalizedIndexes[0]
        normalizedIndexes.dropFirst().forEach { index in
            if index == runEnd + 1 {
                runEnd = index
            } else {
                ranges.append(originalRange(from: runStart..<(runEnd + 1), using: token))
                runStart = index
                runEnd = index
            }
        }
        ranges.append(originalRange(from: runStart..<(runEnd + 1), using: token))
        return mergeRanges(ranges)
    }

    private static func tokens(_ text: String) -> [SettingsSearchToken] {
        var tokens = [SettingsSearchToken]()
        var normalized = [Character]()
        var normalizedToOriginal = [Int]()
        func flushCurrentToken() {
            guard !normalized.isEmpty else { return }
            tokens.append(SettingsSearchToken(normalized: normalized, normalizedToOriginal: normalizedToOriginal))
            normalized.removeAll(keepingCapacity: true)
            normalizedToOriginal.removeAll(keepingCapacity: true)
        }
        for (originalIndex, character) in text.enumerated() {
            let normalizedChars = normalizedCharacters(character)
            if normalizedChars.isEmpty {
                flushCurrentToken()
                continue
            }
            normalizedChars.forEach {
                normalized.append($0)
                normalizedToOriginal.append(originalIndex)
            }
        }
        flushCurrentToken()
        return tokens
    }

    private static func normalizedCharacters(_ character: Character) -> [Character] {
        if let byte = character.asciiValue {
            switch byte {
            case 65...90: return [Character(UnicodeScalar(byte + 32))]
            case 48...57, 97...122: return [character]
            case 32...126: return []
            default: break
            }
        }
        let folded = String(character).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        var chars = [Character]()
        folded.unicodeScalars.forEach {
            if isSearchScalar($0) {
                chars.append(Character(String($0)))
            }
        }
        return chars
    }

    private static func isSearchScalar(_ scalar: UnicodeScalar) -> Bool {
        if CharacterSet.whitespacesAndNewlines.contains(scalar) { return false }
        if CharacterSet.punctuationCharacters.contains(scalar) { return false }
        if CharacterSet.symbols.contains(scalar) { return false }
        return true
    }
}
