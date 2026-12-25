# Window search

Each switcher session owns a `Search`. It prepares the query once per edit and reuses
`SearchText` for repeated app names and titles. A cache entry stores both the prepared text
and the result, including a miss, for the last edit that used it. The key is the exact UTF-8
spelling. A rename takes effect on the next lookup. The session discards the cache when it
ends, and caps it at 4,096 spellings while it is open.

Classifying and folding a character takes several bridged Foundation calls. ASCII needs none of
them. For other characters the `Search` keeps the answers in a `CharacterTraits.Cache`, since
titles repeat a small set of characters. It has the same lifetime as the title cache and keeps the
first 4,096 characters it meets. Its key is the exact spelling too: a precomposed É is an uppercase
letter and starts a word in `fooÉbar`, but E followed by a combining accent is not and does not.

## Ranking

`SearchMatcher` tries these matches in order, separately for the app name and the window title.

1. The entire text matches.
2. The text starts with the query.
3. A word starts with the query. A lowercase letter followed by an uppercase letter also starts a new word.
4. The query appears elsewhere in the text.
5. Word initials spell the query in order. They can skip intervening words.
6. A whole word or its prefix differs by a few edits. Insertion, deletion, substitution and an adjacent
   transposition each cost one edit. Queries of 3 to 9 characters allow one edit, longer ones allow two.
   Shorter queries never use this rule. Typo correction treats a camelCase name as a single word.

Spaces and case do not affect eligibility. The matcher folds diacritics and keeps character
offsets in the original spelling, even when one character folds to several. Earlier positions,
word boundaries and greater coverage score higher. An uppercase query enables a case bonus
outside typo correction. The window's rank uses the higher of the title score and 1.02 times
the app score. Recent focus breaks ties.

An empty or whitespace-only query leaves the switcher unfiltered. A change to the folded
query selects the best result. Clearing it restores the default selection. An unrelated
title change keeps the best result selected until the user picks another window. A
case-only edit can rescore the same candidates without losing that explicit choice.

Apply the reset at the edit. Changing shortcuts within an open session also clears the
query. The new shortcut picks its own initial window, and any further Tab press before
the panel opens must survive the first repaint.

See [title layout](main-window/TileTitleLayoutSpecs.md) for how the label shows a match.

## Test scenarios

Mirrors `SearchTests.swift` 1:1.

### Tier 1 — exact
- **testT1Exact** · **testT1ExactIgnoresSpaces** · **testT1NotMatchedWhenDifferent**

### Tier 2 — text prefix
- **testT2TextPrefix** · **testT2NotPrefix**

### Tier 3 — word prefix
- **testT3WordPrefix** · **testT3PunctuationAsBoundary**

### Tier 4 — contiguous substring
- **testT4Substring** · **testT4SubstringSpansAcrossCamelCase**

### Tier 5 — acronym
- **testT5Acronym** · **testT5AcronymWithEmoji**

### Tier 6 — fuzzy
- **testT6FuzzySubstitution** · **testT6FuzzyTransposition** · **testT6FuzzyInsertionAndDeletion**

### Tier 6 — partial-prefix-with-typo (incremental typing rescue)
- **testT6PartialPrefixWithTypo** · **testT6PartialPrefixOutgrows** · **testT6FullWordRanksAbovePartial** · **testT6PartialPenalizesLongWord** · **testT6PartialOutranksWhenMoreCoverage** · **testT6FirstCharTypoRequiresMoreChars**

### Rejection regressions (user screenshots)
- **testRejectKyAgainstSlackChannel** · **testRejectKyAgainstResidency** · **testKyoRanksKyotoFarAboveUnderrated** · **testAcceptKyoAgainstKyoto**

### Single-char queries (no fuzzy)
- **testSingleCharNoFuzzy** · **testTwoCharQueryNoFuzzy**

### Diacritics
- **testDiacriticsFoldingAtTextStart** · **testDiacriticsFoldingMidText** · **testDiacriticsBidirectional** · **testDiacriticHighlightSpansMapToOriginal**

### Emojis
- **testEmojiAsBoundary** · **testTitleAllEmojiNoMatch**

### Case-sensitivity
- **testLowercaseQueryHasNoCaseBonus** · **testUppercaseQueryBoostsCaseExact** · **testCaseBonusNeverCrossesTierGap** · **testCaseBonusForT3WordPrefix**

### Tier ordering
- **testTierOrdering_ChrAcrossCandidates** · **testEarlyMatchBeatsLateMatch**

### Word boundary
- **testT6OperatesPerWord** · **testCamelCaseSplitProvidesWordBoundary**

### Edit-distance edge cases
- **testTwoEditsRejectedForShortQuery** · **testTwoEditsAcceptedForLongQuery** · **testTranspositionIsOneEdit**

### Rejection variants
- **testRejectsScatteredChars** · **testRejectsRandomNoise**

### Scoring relative ranking
- **testFuzzyRanksBelowExactInSameField** · **testWordPrefixBeatsSubstring**

### Boundary characters
- **testUnderscoreAsWordBoundary** · **testDotAsWordBoundary** · **testSlashAsWordBoundary** · **testColonAsWordBoundary**

### Numbers
- **testSingleDigitMatchesNumberWord** · **testMultiDigitWordPrefix** · **testAlphanumericMix**

### Empty / whitespace inputs
- **testEmptyQueryProducesNoMatch** · **testWhitespaceQueryNormalizesToEmpty** · **testEmptyTextNoMatch**

### Highlight spans
- **testHighlightSpansForT3WordPrefix** · **testHighlightSpansForT4Substring** · **testHighlightSubspansForT5Acronym** · **testHighlightSpansForT6PartialPrefix**

### Case bonus across tiers
- **testCaseBonusAppliesToT5Acronym** · **testCaseBonusAppliesToT4Substring**

### Combined scenarios
- **testTitleCombinedWithEmoji** · **testCJKDoesNotCrash** · **testLongTitleDoesNotMatchScatteredChars**

### Long-query fuzzy (regression: shinkansen)
- **testShinkansenWithSubstitution** · **testShinkansenWithDeletion** · **testShinkansenInLongerTitle**

### Exact text
`ExactText` keys a cache by a string's exact code units, so two titles that read alike but are encoded
differently (precomposed vs combining accents) never share an entry. A title bridged from UTF-16 is the
same key as the Swift string it reads as.
- **testExactTextKeepsEncodingsApart** · **testExactTextOfABridgedTitle**

### Character traits
- **testTraitsAcrossScripts** · **testCharacterSetsNest** · **testTraitsDependOnTheSpelling**
- **testSpellingsInOneSessionDoNotShareTraits** · **testOneCharacterFoldingToSeveralKeepsItsPlace**
- **testTraitsCacheNeverChangesAMatch**

### Bounded edit distance

`WordDistanceTests` covers whole words and prefixes. The switcher's
`testLongPastedQueryWithTransposition` exercises a long search with a two-edit limit.

### Session lifetime
- `testReusingPreparedTextMatchesFreshScoring`, `testSessionChangesCaseWithoutLosingTheSelection`
  and `testRetitledWindowAndRenamedAppUseCurrentNames` cover reuse, invalidation and selection.
