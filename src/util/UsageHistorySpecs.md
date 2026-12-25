# UsageHistory — Specs

## Summary

`UsageHistory` decides which usage timestamps are stored where. `UsageStats` puts it on a background queue,
debounces its saves and gives it two `UserDefaults` suites:

- **The archive** (`<bundle id>.usage`) holds one array of unix seconds per key, up to a year of them. Every
  version of Kycle reads and writes these arrays. `foldedBatch` beside them is the number of the last batch
  that was moved in, and older versions leave it alone.
- **The recent store** (`<bundle id>.usage.recent`) holds the entries made since, under the same keys, with
  the number of the `batch` they belong to. In front of them it still holds the batch before, already folded;
  `foldedCounts` says how many entries of each key those are.

## Why two suites

macOS rewrites a suite's whole file when any of its keys changes, so a save that touched the archive would
cost more the longer the history gets. A save writes the recent store only, which never holds more than two
batches of `foldSize` entries. Moving them into the archive (a fold) rewrites all of it, so that happens at
launch if entries are pending or have expired, on quit if entries are pending, and once every `foldSize`
entries in a session that runs for weeks.

## Behavior & edge cases

- **A fold is one write.** The merged arrays and `foldedBatch` are stored together or not at all. The recent
  store is not cleared: a batch whose number is not above `foldedBatch` is in the archive already and does not
  count again. So there is no moment at which a kill loses entries or counts them
  twice.
- **A kill loses only what was not saved yet**, which `UsageStats` limits to about 2 seconds of counters.
- **A power cut can leave one file behind the other.** macOS holds a write in its settings service, which
  outlives Kycle, and puts it on disk about 10 seconds later, `synchronize` or not. The recent store was
  measured landing 2 to 21 ms before the archive. If the Mac stops in between, the archive on disk lacks the
  last fold, `batch` is more than one above `foldedBatch`, and the folded batch is read from the recent store
  again. That covers one missing fold, not two made within the same 10 seconds.
- **Entries are exact.** They are never rounded, sorted or de-duplicated, and the clock may move backwards.
- **Only `fold(droppingBefore:)` prunes**, and only `UsageStats.prune` passes a cutoff, at launch.
- **Unreadable data stays unknown.** A key whose stored value is not an array of integers counts as 0 and
  reports nil from `hasEntries`, so Search is not advertised as unused. It is left as it is until something
  is recorded under that key.
- **Older versions of Kycle** see only the archive. After a quit that is everything. After a kill, the entries
  still in the recent store are missing there until a newer Kycle folds them. Entries that an older version
  adds or prunes in between stay that way.

## Test scenarios

Mirrors `UsageHistoryTests.swift` 1:1.

### Saving
- **testSaveCostsTheSameForAnyHistory** — with 0 to 73,000 archived entries, a save writes one entry to the recent store and nothing to the archive.
- **testSaveWithNothingNewWritesNothing** — a save or fold with nothing pending writes nothing.
- **testBurstOfSummonsIsOneSave** — 100 summons between saves are one write, and all 100 are kept.
- **testLongSessionFoldsEveryFoldSizeEntries** — 1,500 saves without a quit rewrite the archive 3 times, and the recent store stays under 1,000 entries.

### Reading
- **testCountSeesArchivedAndPendingEntries** — counts add up both stores, include the threshold second, and keep same-second duplicates.
- **testClockMovingBackwards** — entries stamped earlier than the ones before them are kept in recording order and counted by their own time.

### Folding and pruning
- **testFoldAppendsEveryEntryInOrder** — a fold appends each key's entries, duplicates included, and does not create keys without entries.
- **testQuitDuringAPendingSave** — quitting before the save ran folds the unsaved entry too, and the late save writes nothing.
- **testPruneDropsOnlyEntriesOlderThanTheCutoff** — archived and pending entries before the cutoff go, the one at the cutoff stays, unchanged keys are not rewritten, and a second prune writes nothing.

### Being killed
- **testKillAfterEveryWrite** — after every write of a long session with saves, folds and folds in a row, the next launch finds each entry recorded before that write exactly once, and still does after its own fold and save.
- **testPowerCutBetweenTheTwoFiles** — at every write of the same session, with the last write to the other file missing from the disk, each entry is still found exactly once.
- **testPowerCutAfterAQuitAndARelaunch** — the fold of a quit, and the prune of the launch after it, are both missing from the disk, and nothing is lost.
- **testKillBeforeASaveLosesOnlyWhatWasNotSaved** — an entry recorded after the last save is the only one missing.

### Malformed data
- **testMalformedArchiveStaysUnknown** — strings, fractions, numbers and dictionaries read as nil and 0, survive saves and folds of other keys, and are replaced once that key is recorded.
- **testMalformedRecentEntriesStayUnknown** — the same for the recent store, unless the archive has entries; without a readable batch number its entries are ignored, and unreadable `foldedCounts` count as none.
- **testAbsentOrEmptyEntriesMeanUnused** — nothing stored, or an empty array, is false and not nil.

### Older versions of Kycle
- **testHistoryFromAnOlderKycleNeedsNoMigration** — arrays without `foldedBatch` are read as they are and not rewritten.
- **testOlderKycleReadsEverythingAfterAQuit** — after a quit the archive's arrays hold everything, as plain integers.
- **testEntriesAnOlderKycleAddedOrPrunedStayThatWay** — a folded batch still on disk is not added again after an older version changed the archive; an unfolded one is added to what that version left.

### Against the format it replaces
- **testMatchesWholeArraysOnRandomRuns** — 3,000 random runs of summons, saves, quits, kills, prunes, clock changes and older-version sessions give the same counts and arrays as one array per key saved whole.
