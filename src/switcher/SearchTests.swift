import XCTest

final class SearchTests: XCTestCase {

    // MARK: - Helpers

    private func match(_ query: String, _ text: String) -> MatchResult? {
        SearchMatcher(query).match(SearchText(text))
    }

    private func tier(_ query: String, _ text: String) -> MatchResult.Tier? {
        match(query, text)?.tier
    }

    private func score(_ query: String, _ text: String) -> Int {
        match(query, text)?.score ?? 0
    }

    // MARK: - Tier 1: exact match

    func testT1Exact() throws {
        XCTAssertEqual(tier("kyoto", "Kyoto"), .exact)
        XCTAssertEqual(tier("Kyoto", "Kyoto"), .exact)
        XCTAssertEqual(tier("kyoto", "kyoto"), .exact)
    }

    func testT1ExactIgnoresSpaces() throws {
        XCTAssertEqual(tier(" kyoto ", "Kyoto"), .exact)
        XCTAssertEqual(tier("kyoto", "Ky oto"), .exact)
    }

    func testT1NotMatchedWhenDifferent() throws {
        XCTAssertNotEqual(tier("kyoto", "Kyoto Trip"), .exact)
    }

    // MARK: - Tier 2: text prefix

    func testT2TextPrefix() throws {
        XCTAssertEqual(tier("chr", "Chrome"), .prefix)
        XCTAssertEqual(tier("chr", "Chrome - About"), .prefix)
    }

    func testT2NotPrefix() throws {
        XCTAssertNotEqual(tier("chr", "My Chrome"), .prefix)
    }

    // MARK: - Tier 3: word prefix

    func testT3WordPrefix() throws {
        XCTAssertEqual(tier("chr", "Google Chrome"), .wordPrefix)
        XCTAssertEqual(tier("dev", "Chrome DevTools"), .wordPrefix) // camelCase split
        XCTAssertEqual(tier("kyo", "Airbnb | Kyoto - Locations"), .wordPrefix)
    }

    func testT3PunctuationAsBoundary() throws {
        XCTAssertEqual(tier("kyo", "Trip-Kyoto"), .wordPrefix)
    }

    // MARK: - Tier 4: contiguous substring

    func testT4Substring() throws {
        XCTAssertEqual(tier("rome", "Google Chrome"), .substring)
        XCTAssertEqual(tier("oogl", "Google"), .substring)
    }

    func testT4SubstringSpansAcrossCamelCase() throws {
        XCTAssertEqual(tier("github", "🎉 Project · GitHub"), .substring)
    }

    // MARK: - Tier 5: acronym

    func testT5Acronym() throws {
        XCTAssertEqual(tier("cd", "Chrome DevTools"), .acronym)
        XCTAssertEqual(tier("vsc", "Visual Studio Code"), .acronym)
        XCTAssertEqual(tier("gcd", "Google Chrome DevTools"), .acronym)
    }

    func testT5AcronymWithEmoji() throws {
        XCTAssertEqual(tier("pg", "🎉 Project · GitHub"), .acronym)
    }

    // MARK: - Tier 6: fuzzy

    func testT6FuzzySubstitution() throws {
        XCTAssertEqual(tier("tokio", "Tokyo"), .fuzzy)
        XCTAssertEqual(tier("shrome", "Chrome"), .fuzzy) // sub 'c'→'s' = 1 edit
        XCTAssertEqual(tier("chrime", "Chrome"), .fuzzy) // sub 'o'→'i' = 1 edit
    }

    func testT6FuzzyTransposition() throws {
        XCTAssertEqual(tier("tkyo", "Tokyo"), .fuzzy)
        XCTAssertEqual(tier("develpoment", "Development"), .fuzzy)
    }

    func testT6FuzzyInsertionAndDeletion() throws {
        XCTAssertEqual(tier("chrme", "Chrome"), .fuzzy)   // 1 deletion (missing 'o')
        XCTAssertEqual(tier("chrrome", "Chrome"), .fuzzy) // 1 insertion (extra 'r')
    }

    // MARK: - Tier 6: partial-prefix-with-typo (incremental typing rescue)

    func testT6PartialPrefixWithTypo() throws {
        // user typed half the word with a typo — should still match
        XCTAssertEqual(tier("kio", "Kyoto"), .fuzzy)        // qLen 3 < wLen 5, sub i→y in prefix "kyo"
        XCTAssertEqual(tier("chrm", "Chrome"), .fuzzy)      // qLen 4 < wLen 6, missing 'o' in prefix
        XCTAssertEqual(tier("gthub", "GitHub"), .fuzzy)     // qLen 5 < wLen 6, missing 'i' in whole word
    }

    func testT6PartialPrefixOutgrows() throws {
        // user typed slightly more than the prefix, with a typo
        XCTAssertEqual(tier("kiot", "Kyoto"), .fuzzy)
    }

    func testT6FullWordRanksAbovePartial() throws {
        // full-word match (5/5) ranks above partial-prefix match (3/5) at the same edit count
        let full = score("tokio", "Tokyo")     // 5 of 5 chars, 1 sub
        let partial = score("kio", "Kyoto")    // 3 of 5 chars, 1 sub
        XCTAssertGreaterThan(full, partial)
    }

    func testT6PartialPenalizesLongWord() throws {
        // matching a short query against a long word should score lower than matching a short word
        let shortTarget = score("kio", "Kyoto")              // 3 of 5
        let longTarget = score("kio", "kyototokyolongname")  // 3 of 18
        XCTAssertGreaterThan(shortTarget, longTarget)
    }

    func testT6PartialOutranksWhenMoreCoverage() throws {
        // same edit count, but more characters of the word matched → higher score
        let shortPrefix = score("kio", "Kyoto")  // m=3 of 5
        let longerPrefix = score("kioto", "Kyoto") // m=5 of 5 (full word)
        XCTAssertGreaterThan(longerPrefix, shortPrefix)
    }

    func testT6FirstCharTypoRequiresMoreChars() throws {
        // 3-char query with the first char as typo can't match (would need 2 edits at qLen=3)
        XCTAssertNil(match("xio", "Kyoto")) // sub k→x + sub i→y = 2 edits
        // but a longer query with first-char typo can match at qLen=10+
        XCTAssertEqual(tier("xevelopment", "Development"), .fuzzy) // sub d→x = 1 edit
    }

    // MARK: - Rejection tests (regressions for the user's screenshots)

    func testRejectKyAgainstSlackChannel() throws {
        XCTAssertNil(match("ky", "général (Channel) - Engineering Managers Community - Slack"))
    }

    func testRejectKyAgainstResidency() throws {
        XCTAssertNil(match("ky", "japan permanent residency - Google Search"))
    }

    func testKyoRanksKyotoFarAboveUnderrated() throws {
        // "kyo" matches Kyoto exactly at T3; it may match the title with "known" via T6 partial-prefix-with-typo
        // (kno ≈ kyo with 1 sub). The CRITICAL property is that Kyoto ranks far above the noisy match.
        let kyoto = score("kyo", "Airbnb | Kyoto - Locations de vacances et logements - Kyoto")
        let underrated = score("kyo", "Underrated Osaka: 10 lesser known attractions & hidden gems - Home in the World")
        XCTAssertEqual(tier("kyo", "Airbnb | Kyoto - Locations de vacances et logements - Kyoto"), .wordPrefix)
        XCTAssertGreaterThan(kyoto, underrated * 2) // Kyoto at least 2x the noisy match
    }

    func testAcceptKyoAgainstKyoto() throws {
        XCTAssertEqual(tier("kyo", "Airbnb | Kyoto - Locations de vacances et logements - Kyoto"), .wordPrefix)
    }

    // MARK: - Single-char queries (no fuzzy)

    func testSingleCharNoFuzzy() throws {
        XCTAssertNil(match("k", "abcdef"))           // no T1-T4 hit
        XCTAssertEqual(tier("a", "Apple"), .prefix)        // T2 prefix on single char
        XCTAssertEqual(tier("p", "Apple"), .substring)        // T4 substring (mid-word)
    }

    func testTwoCharQueryNoFuzzy() throws {
        XCTAssertNil(match("ky", "kno"))             // T6 disabled at len 2
    }

    // MARK: - Diacritics

    func testDiacriticsFoldingAtTextStart() throws {
        // text starts with diacritic-folded query → T2
        XCTAssertEqual(tier("general", "général (Channel) - Engineering Managers"), .prefix)
        XCTAssertEqual(tier("cafe", "Café Wifi"), .prefix)
    }

    func testDiacriticsFoldingMidText() throws {
        // diacritic-folded query matches a non-leading word → T3
        XCTAssertEqual(tier("general", "App: général"), .wordPrefix)
        XCTAssertEqual(tier("cafe", "Trip - Café Wifi"), .wordPrefix)
    }

    func testDiacriticsBidirectional() throws {
        // query has diacritics, text doesn't — still match
        XCTAssertEqual(tier("général", "general settings"), .prefix)
    }

    func testDiacriticHighlightSpansMapToOriginal() throws {
        let r = match("cafe", "Café Wifi")
        XCTAssertNotNil(r)
        XCTAssertEqual(r?.spans.first, 0..<4)               // covers C, a, f, é (4 graphemes)
    }

    // MARK: - Emojis

    func testEmojiAsBoundary() throws {
        XCTAssertEqual(tier("project", "🎉 Project · GitHub"), .wordPrefix)
        XCTAssertEqual(tier("github", "🎉 Project · GitHub"), .substring)
    }

    func testTitleAllEmojiNoMatch() throws {
        XCTAssertNil(match("anything", "🎉🚀⭐"))
    }

    // MARK: - Case-sensitivity

    func testLowercaseQueryHasNoCaseBonus() throws {
        XCTAssertEqual(score("chrome", "Chrome"), score("chrome", "chrome"))
    }

    func testUppercaseQueryBoostsCaseExact() throws {
        XCTAssertGreaterThan(score("Chrome", "ChromeOS"), score("Chrome", "chromeos"))
        XCTAssertGreaterThan(score("Ch", "Chrome"), score("Ch", "chrome"))
    }

    func testCaseBonusNeverCrossesTierGap() throws {
        // T2 (Chronicle starts with Chro) > T3 (Mozilla Chronicle word-prefix) regardless of case.
        let t2 = score("Chro", "Chronicle")           // T2 base 800
        let t3 = score("Chro", "Mozilla Chronicle")   // T3 base 600
        XCTAssertGreaterThan(t2, t3)
        XCTAssertEqual(tier("Chro", "Chronicle"), .prefix)
        XCTAssertEqual(tier("Chro", "Mozilla Chronicle"), .wordPrefix)
    }

    func testCaseBonusForT3WordPrefix() throws {
        XCTAssertGreaterThan(score("Chrome", "Google Chrome"), score("Chrome", "google chrome"))
    }

    // MARK: - Tier ordering

    func testTierOrdering_ChrAcrossCandidates() throws {
        let exact = score("chr", "chr")
        let prefix = score("chr", "Chrome")
        let wordPrefix = score("chr", "Google Chrome")
        let strictSubstring = score("chr", "abchrxx")  // "chr" inside "abchrxx" — no word-prefix match
        XCTAssertGreaterThan(exact, prefix)
        XCTAssertGreaterThan(prefix, wordPrefix)
        XCTAssertGreaterThan(wordPrefix, strictSubstring)
        // sanity: tiers are correct
        XCTAssertEqual(tier("chr", "chr"), .exact)
        XCTAssertEqual(tier("chr", "Chrome"), .prefix)
        XCTAssertEqual(tier("chr", "Google Chrome"), .wordPrefix)
        XCTAssertEqual(tier("chr", "abchrxx"), .substring)
    }

    func testEarlyMatchBeatsLateMatch() throws {
        // both T3 word prefix
        let early = score("chr", "Chrome xxxxxx")
        let late = score("chr", "Aaaaa Bbbbb Chrome")
        XCTAssertGreaterThan(early, late)
    }

    // MARK: - Word boundary

    func testT6OperatesPerWord() throws {
        // Fuzzy matching compares whole words and their prefixes, not arbitrary offsets. "Skzo" has no "kyo"
        // substring, and none of its prefixes is within the single edit a three-letter query allows.
        XCTAssertNil(match("kyo", "Skzo"))
    }

    func testCamelCaseSplitProvidesWordBoundary() throws {
        XCTAssertEqual(tier("dev", "MyDevTools"), .wordPrefix)
    }

    // MARK: - Edit-distance edge cases

    func testTwoEditsRejectedForShortQuery() throws {
        // 2 substitutions in a 6-char query → REJECT (only 1 edit at len 6)
        XCTAssertNil(match("chrome", "ahromf"))
    }

    func testTwoEditsAcceptedForLongQuery() throws {
        // 10 characters with one deletion and one transposition, so both edits are needed
        XCTAssertEqual(tier("devlopmnet", "development"), .fuzzy)
    }

    func testTranspositionIsOneEdit() throws {
        XCTAssertEqual(tier("tkyo", "Tokyo"), .fuzzy)
    }

    // MARK: - Rejection variants

    func testRejectsScatteredChars() throws {
        // 'k' is in known and 'b' is in attractions; should not match across words.
        XCTAssertNil(match("kb", "known attractions"))
    }

    func testRejectsRandomNoise() throws {
        XCTAssertNil(match("xyzqw", "Hello World"))
    }

    // MARK: - Scoring relative ranking (acceptance)

    func testFuzzyRanksBelowExactInSameField() throws {
        // exact "tokyo" match must rank above fuzzy "tokio" match for the same target
        let exactScore = score("tokyo", "Tokyo")
        let fuzzyScore = score("tokio", "Tokyo")
        XCTAssertGreaterThan(exactScore, fuzzyScore)
    }

    func testWordPrefixBeatsSubstring() throws {
        let wp = score("chrome", "Google Chrome - About")            // T3
        let sub = score("chrome", "abcdchromexyz")                    // T4
        XCTAssertGreaterThan(wp, sub)
    }

    // MARK: - Boundary characters (inspired by fzf algo tests)

    func testUnderscoreAsWordBoundary() throws {
        XCTAssertEqual(tier("func", "my_func_name"), .wordPrefix) // T3 word prefix on "func"
        XCTAssertEqual(tier("name", "my_func_name"), .wordPrefix)
    }

    func testDotAsWordBoundary() throws {
        XCTAssertEqual(tier("readme", "project.readme.md"), .wordPrefix)
    }

    func testSlashAsWordBoundary() throws {
        XCTAssertEqual(tier("settings", "app/main/settings"), .wordPrefix)
    }

    func testColonAsWordBoundary() throws {
        XCTAssertEqual(tier("title", "App: Title"), .wordPrefix)
    }

    // MARK: - Numbers

    func testSingleDigitMatchesNumberWord() throws {
        XCTAssertEqual(tier("3", "Mac mini 3"), .wordPrefix) // word "3" prefix
    }

    func testMultiDigitWordPrefix() throws {
        XCTAssertEqual(tier("2024", "Report 2024 Q1"), .wordPrefix)
    }

    func testAlphanumericMix() throws {
        XCTAssertEqual(tier("v2", "App v2.0"), .wordPrefix)
    }

    // MARK: - Empty / whitespace inputs

    func testEmptyQueryProducesNoMatch() throws {
        XCTAssertNil(match("", "Anything"))
        XCTAssertNil(match("", ""))
    }

    func testWhitespaceQueryNormalizesToEmpty() throws {
        XCTAssertNil(match("   ", "Anything"))
        XCTAssertNil(match("\t\n", "Anything"))
    }

    func testEmptyTextNoMatch() throws {
        XCTAssertNil(match("anything", ""))
    }

    // MARK: - Highlight spans (inspired by VS Code matchesFuzzy tests)

    func testHighlightSpansForT3WordPrefix() throws {
        // span covers exactly the matched prefix within the matched word
        let r = match("chr", "Google Chrome")
        XCTAssertEqual(r?.tier, .wordPrefix)
        XCTAssertEqual(r?.spans, [7..<10])
    }

    func testHighlightSpansForT4Substring() throws {
        let r = match("rome", "Google Chrome")
        XCTAssertEqual(r?.tier, .substring)
        XCTAssertEqual(r?.spans.first, 9..<13)
    }

    func testHighlightSubspansForT5Acronym() throws {
        // each subspan covers exactly one matched word-start char
        let r = match("cd", "Chrome DevTools")
        XCTAssertEqual(r?.tier, .acronym)
        XCTAssertEqual(r?.spans.count, 2)
        XCTAssertEqual(r?.spans[0], 0..<1) // 'C' in Chrome
        XCTAssertEqual(r?.spans[1], 7..<8) // The space before DevTools counts in the source.
    }

    func testHighlightSpansForT6PartialPrefix() throws {
        // span only covers the matched prefix, not the whole word
        let r = match("kio", "Kyoto")
        XCTAssertEqual(r?.tier, .fuzzy)
        XCTAssertEqual(r?.spans.first, 0..<3) // K, y, o
    }

    // MARK: - Case bonus across tiers

    func testCaseBonusAppliesToT5Acronym() throws {
        // upper-case query → bigger acronym score when target word starts also match case
        let upper = score("CD", "Chrome DevTools")
        let lower = score("cd", "Chrome DevTools")
        XCTAssertGreaterThan(upper, lower)
    }

    func testCaseBonusAppliesToT4Substring() throws {
        let upper = score("Rome", "Google Chrome")
        let lower = score("rome", "google chrome")
        XCTAssertGreaterThan(upper, lower)
    }

    // MARK: - Combined scenarios (inspired by fuzzysort tests)

    func testTitleCombinedWithEmoji() throws {
        // emoji + camelCase + punctuation in one title — query still finds the right word
        XCTAssertEqual(tier("dev", "🎉 MyDevTools - v2"), .wordPrefix)
    }

    func testCJKDoesNotCrash() throws {
        // Japanese and Chinese chars — whitespace-less; we just verify it doesn't crash and behaves sensibly.
        XCTAssertNil(match("xyz", "東京タワー"))
        // exact-ish match: query in CJK matches when present as substring
        XCTAssertNotNil(match("東京", "東京タワー")) // T2 prefix: text starts with "東京"
    }

    func testLongTitleDoesNotMatchScatteredChars() throws {
        // 'a' in many places; query "abc" should NOT match a long unrelated title
        XCTAssertNil(match("abc", "Quick brown fox jumps over the lazy dog"))
    }

    // MARK: - Long-query fuzzy matches (regression: shinkansen)

    func testShinkansenWithSubstitution() throws {
        // 10-char query, 1 sub at position 0
        XCTAssertEqual(tier("chinkansen", "shinkansen"), .fuzzy)
    }

    func testShinkansenWithDeletion() throws {
        // 9-char query, 1 deletion at position 3 (missing 'n')
        XCTAssertEqual(tier("shikansen", "shinkansen"), .fuzzy)
    }

    func testShinkansenInLongerTitle() throws {
        // realistic window title
        XCTAssertEqual(tier("shikansen", "Tokyo Shinkansen Schedule"), .fuzzy)
        XCTAssertEqual(tier("chinkansen", "Shinkansen - Wikipedia"), .fuzzy)
    }

    // MARK: - Exact text

    /// Texts `String` calls equal but encoded differently (a precomposed accent against a base letter and a
    /// combining one; the same two marks in either order) are two keys, so a cache never hands one the other's
    /// UTF-16 offsets. The same code units are one key.
    func testExactTextKeepsEncodingsApart() throws {
        let pairs = [("Caf\u{00E9} X", "Cafe\u{0301} X"), ("a\u{0301}\u{0323}", "a\u{0323}\u{0301}")]
        for (one, other) in pairs {
            XCTAssertEqual(one, other)
            XCTAssertNotEqual(ExactText(one), ExactText(other))
            var cache = [ExactText(one): one.utf16.count]
            XCTAssertNil(cache[ExactText(other)])
            cache[ExactText(other)] = other.utf16.count
            XCTAssertEqual(cache.count, 2)
            XCTAssertEqual(cache[ExactText(String(other.unicodeScalars))], other.utf16.count)
        }
    }

    /// A bridged UTF-16 string is the same key as the Swift string it reads as, even when it holds half of a
    /// surrogate pair, which no Swift string can.
    func testExactTextOfABridgedTitle() {
        let units: [[UInt16]] = [Array("окно 窗口切换器 e\u{301}".utf16), Array("👩‍👩‍👧‍👦 🇫🇷".utf16), [0x41, 0xD83D, 0x42], [0xDC69, 0x301]]
        for units in units {
            let bridged = bridge(units)
            let native = String(decoding: units, as: UTF16.self)
            XCTAssertEqual(ExactText(bridged), ExactText(native))
            XCTAssertEqual(ExactText(bridged).hashValue, ExactText(native).hashValue)
            XCTAssertEqual(ExactText(bridged).text, native)
        }
        XCTAssertNotEqual(ExactText(bridge(Array("\u{E9}".utf16))), ExactText(bridge(Array("e\u{301}".utf16))))
    }

    // MARK: - Character traits

    private func bridge(_ units: [UInt16]) -> String {
        NSString(characters: units, length: units.count) as String
    }

    private func traits(_ c: Character) -> String {
        let traits = CharacterTraits(c)
        return [traits.isAlphaNum ? "alphanumeric" : nil, traits.isUpper ? "upper" : nil, traits.isLower ? "lower" : nil,
                traits.isWhitespace ? "space" : nil].compactMap { $0 }.joined(separator: " ")
            + " > " + traits.folded.map { String($0.letter) + ($0.isAlphaNum ? "" : "|") }.joined()
    }

    func testTraitsAcrossScripts() {
        XCTAssertEqual(traits("\u{C9}"), "alphanumeric upper > e")
        XCTAssertEqual(traits("\u{E9}"), "alphanumeric lower > e")
        XCTAssertEqual(traits("Ж"), "alphanumeric upper > ж")
        XCTAssertEqual(traits("ß"), "alphanumeric lower > ss")
        XCTAssertEqual(traits("ﬁ"), "alphanumeric lower > fi")
        XCTAssertEqual(traits("窗"), "alphanumeric > 窗")
        XCTAssertEqual(traits("각"), "alphanumeric > 각")
        XCTAssertEqual(traits("\u{3000}"), "space > \u{3000}|")
        XCTAssertEqual(traits("—"), " > —|")
        XCTAssertEqual(traits("🎉"), " > 🎉|")
    }

    func testCharacterSetsNest() {
        let alphanumerics = CharacterSet.alphanumerics
        XCTAssertTrue(CharacterSet.uppercaseLetters.isSubset(of: alphanumerics))
        XCTAssertTrue(CharacterSet.lowercaseLetters.isSubset(of: alphanumerics))
        XCTAssertTrue(CharacterSet.uppercaseLetters.isDisjoint(with: .lowercaseLetters))
        XCTAssertTrue(CharacterSet.whitespacesAndNewlines.isDisjoint(with: alphanumerics))
    }

    /// A mark is alphanumeric but has no case, so only the precomposed É is an uppercase letter.
    func testTraitsDependOnTheSpelling() {
        XCTAssertTrue(CharacterTraits("\u{C9}").isUpper)
        XCTAssertFalse(CharacterTraits("E\u{301}").isUpper)
        XCTAssertTrue(CharacterTraits("E\u{301}").isAlphaNum)
        XCTAssertEqual(tier("eb", "foo\u{C9}bar"), .wordPrefix)
        XCTAssertEqual(tier("eb", "fooE\u{301}bar"), .substring)
    }

    /// Whichever spelling a session meets first, the other keeps its own word boundaries.
    func testSpellingsInOneSessionDoNotShareTraits() {
        let titles = ["foo\u{C9}bar", "fooE\u{301}bar", "\u{E9}Bar", "e\u{301}Bar"]
        for order in [titles, titles.reversed()] {
            let search = Search()
            for query in ["eb", "bar", "fe", "É"] {
                search.update(query)
                for title in order { XCTAssertEqual(search.match(title), match(query, title), "\(query) in \(title)") }
            }
        }
    }

    func testOneCharacterFoldingToSeveralKeepsItsPlace() {
        XCTAssertEqual(match("strasse", "Die Straße")?.spans, [4..<10])
        XCTAssertEqual(match("file", "ﬁle")?.spans, [0..<3])
        XCTAssertEqual(match("s", "ß")?.spans, [0..<1])
    }

    /// The oracle prepares every title on its own, without a cache to share.
    func testTraitsCacheNeverChangesAMatch() {
        var state: UInt32 = 35
        func random(_ bound: Int) -> Int {
            state = state &* 1664525 &+ 1013904223
            return Int(state >> 8) % bound
        }
        let letters: [Character] = ["a", "B", "7", " ", "-", "\u{E9}", "e\u{301}", "\u{C9}", "E\u{301}", "a\u{301}\u{323}", "a\u{323}\u{301}",
            "\u{301}", "й", "И", "Σ", "ς", "窗", "口", "각", "\u{1100}", "ع", "\u{64B}", "ש", "ที่", "İ", "ı", "ß", "ẞ", "ﬃ", "ǅ", "👩‍👩‍👧‍👦", "🇫🇷", "\u{3000}", "—"]
        func text(_ longest: Int) -> String { String((0...random(longest)).map { _ in letters[random(letters.count)] }) }
        for capacity in [1, 5, 4096] {
            var cache = CharacterTraits.Cache(capacity: capacity)
            for _ in 0..<700 {
                let title = text(20)
                let matcher = SearchMatcher(text(4))
                let shared = SearchText(bridge(Array(title.utf16)), &cache)
                XCTAssertEqual(matcher.match(shared), matcher.match(SearchText(title)))
                XCTAssertLessThanOrEqual(cache.count, capacity)
            }
        }
    }

    func testLongPastedQueryWithTransposition() {
        let prefix = String(repeating: "a", count: 12_000)
        let match = match(prefix + "cb", prefix + "bc")
        XCTAssertEqual(match?.tier, .fuzzy)
        XCTAssertEqual(match?.spans, [0..<12_002])
    }

    func testReusingPreparedTextMatchesFreshScoring() {
        let texts = ["Café Crème", "fooBar_baz.swift", "Tokyo Shinkansen Schedule", " ", "GitHub — Edited",
                     "caf\u{00E9}Bar", "cafe\u{0301}Bar", "caf\u{00C9}bar", "cafE\u{0301}bar"]
        let queries = ["c", "Ca", "tss", "shikansen", "gthub", "édi", "café crème", "bar", "cb", "ebar", "fe"]
        for capacity in [4, 64] {
            let search = Search(capacity: capacity)
            for query in queries {
                search.update(query)
                for text in texts {
                    let expected = match(query, text)
                    XCTAssertEqual(search.match(text), expected)
                    XCTAssertEqual(search.match(text), expected)
                    XCTAssertLessThanOrEqual(search.entryCount, capacity)
                }
            }
            if capacity == 64 { XCTAssertEqual(search.entryCount, texts.count) }
        }
    }

    func testSessionChangesCaseWithoutLosingTheSelection() {
        let search = Search()
        XCTAssertEqual(search.update(""), .preserve)
        XCTAssertEqual(search.update("cd"), .reset)
        let lower = search.match("Chrome DevTools")
        XCTAssertEqual(search.update("C D"), .preserve)
        let upper = search.match("Chrome DevTools")
        XCTAssertGreaterThan(upper!.score, lower!.score)
        XCTAssertEqual(upper?.spans, [0..<1, 7..<8])
        XCTAssertEqual(search.update("  "), .reset)
        XCTAssertFalse(search.isActive)
        XCTAssertNil(search.match("Chrome DevTools"))
    }

    func testRetitledWindowAndRenamedAppUseCurrentNames() {
        let search = Search()
        search.update("report")
        let title = search.result(appName: "Browser", title: "Report")
        let app = search.result(appName: "Report", title: "Inbox")
        XCTAssertNil(title.app)
        XCTAssertNil(app.title)
        XCTAssertGreaterThan(app.relevance, title.relevance)
        XCTAssertEqual(search.result(appName: nil, title: "Inbox").relevance, 0)
        search.update("inbox")
        XCTAssertEqual(search.result(appName: nil, title: "Inbox").title?.tier, .exact)
    }
}
