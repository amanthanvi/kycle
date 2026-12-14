# Word distance

Settings scores a whole word. The switcher accepts a typo near the start of a longer
word and needs a score for each possible prefix. Both use optimal string alignment
distance on the characters that each search has already normalized.

- Inserting, deleting, replacing, or swapping two adjacent characters costs one edit.
- The distance from an empty word is the other word's length.
- A prefix result is indexed by length, even for a slice with a nonzero start index.
  A length outside the edit limit can be absent or have a value above the limit.
- The switcher keeps only three rows and visits cells within the edit limit of the
  diagonal. A long paste must not allocate a square table.

## Test scenarios

- **testWholeWordEditsIncludeEmptyAndUnrelatedWords** checks both directions, including emoji and non-Latin text.
- **testBoundedDistance** rejects words outside the edit limit.
- **testPrefixDistancesKeepWordOffsetsAndScoreEveryEligibleLength** checks a word slice whose first index is nonzero.
