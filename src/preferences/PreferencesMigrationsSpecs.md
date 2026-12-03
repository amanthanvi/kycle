# PreferencesMigrations — Specs

> **Line coverage:** `PreferencesMigrations.swift` 49% — the per-migration transforms are covered; the `migratePreferences`/`updateToNewPreferences` orchestrator and `migrateLoginItem` are intentionally excluded (see "Not covered" below). _refreshed 2026-05-27 by `/coverage-explore`_

## Summary

`PreferencesMigrations` upgrades a user's stored `UserDefaults` from an older AltTab version to the current schema. It runs once per launch (`migratePreferences()`), comparing the stored `preferencesVersion` to the app version and applying each registered migration whose version threshold the stored version is at or below. Most migrations are small, self-contained `UserDefaults` transforms (rename a key, remap an index, split one key into two, convert a Bool string to an enum index).

**Why this is the highest-value safety net:** these run on every upgrade against real users' data. A mistake silently corrupts settings for the entire installed base — and there's no UI signal when it goes wrong. The tests pin each transform's exact input→output.

## Behavior & edge cases

- **Fresh install** is recorded the first time `migratePreferences()` runs, the only moment that can still see a nil `preferencesVersion`, under its own `isFreshInstall` key. It is written once and never reclassified, so a new user whose first launch is interrupted resumes onboarding on the next launch, while an upgrading user goes straight to Settings. An existing defaults domain without the key (an upgrade) records `false`, and so does a first launch that imported AltTab's settings (`AltTabSettingsImportSpecs.md`); those imported values run the chain from AltTab's version stamp through `migrateImported`.

- **Version gating (`shouldRun`)** uses `String.compare(_, options: .numeric)`. A migration with threshold `T` runs iff the stored version is **≤ T** (i.e. compare is *not* `.orderedDescending`). The `.numeric` option is load-bearing: lexically `"9" > "10"`, but numerically `9 < 10`, so a user on `9.x` still gets a `10.x` migration.
- **Order matters**: `updateToNewPreferences` runs migrations newest-threshold-first; some depend on keys earlier ones leave behind. The per-migration tests isolate each, but the registration list in `updateToNewPreferences` is the integration contract.
- **Idempotency**: `migrateExceptionsTitleArray` must be safe to re-run — already-migrated (array-form) data fails to decode into the legacy (`String?`) shape, triggering an early return that leaves data untouched.
- **Index 0's key is the old global key** (pinned by a test): the global→per-shortcut grouping migration copies the global value into the indexed keys that are unset, and since index 0's key *is* the old global key, that key keeps its value (converted to the enum index for `showTabsAsWindows`) — every slot, 0 included, ends up with it.
- **Testability**: production reads/writes `UserDefaults.standard`; the tests inject an isolated suite via `PreferencesMigrations.defaults`, and its name via `domainName` where a test runs `migratePreferences()` (reset in `tearDown`), so they never touch the dev machine's real prefs.
- **No login item step.** AltTab's 6.27.1 migration also removed its own legacy login item. Kycle leaves it out: only imported AltTab settings are that old, and run from Kycle the step could only find Kycle's own item, which `LoginItem` takes over at launch and, unlike the step, turns "Start at login" on for (`src/macos/LoginItemPolicySpecs.md`). AltTab's own login item is AltTab's and is left alone.

---

## Test scenarios

Mirrors `PreferencesMigrationsTests.swift` 1:1.

### A. Version gating (`shouldRun`) and fresh install
- **testFreshInstallIsRecordedOnceAndNeverReclassified** — the first recorded `true` survives a later `false`.
- **testAnUpgradingUserIsNotAFreshInstall** — the first recorded `false` survives a later `true`.
- **testVersionGatingRunsForOlderStoredVersion** — stored `6.0.0` ≤ threshold `10.13.0` → runs.
- **testVersionGatingRunsForEqualVersion** — stored == threshold → runs.
- **testVersionGatingSkipsForNewerStoredVersion** — stored `11.0.0` > `10.13.0` → skipped.
- **testVersionGatingUsesNumericCompareNotLexical** — stored `9.0.0` < `10.0.0` numerically → runs (guards the `.numeric` option).

### B. Grouping moved global → per-shortcut
- **testGroupingCopiesGlobalShowAppsOrWindowsToPerShortcutKeysAndPreservesBase** — global value lands in `showAppsOrWindows2…10`, and the global key, which is slot 0's, keeps it.
- **testGroupingDoesNotOverwriteExistingPerShortcutValue** — a pre-set per-shortcut key is left untouched.
- **testGroupingConvertsShowTabsAsWindowsBoolGlobalToEnumIndex** — `"false"` → `"0"` across indexed keys, the global key (slot 0's) included.
- **testGroupingConvertsPreExistingPerShortcutBoolString** — a leftover `"true"` per-shortcut Bool string → `"1"`.

### C. Language index remap (59 → 21 cases)
- **testLanguageRemapsKnownIndex** — `5` → `2` via the remap table.
- **testLanguageRemapsLastKnownIndex** — `58` → `21` (table boundary).
- **testLanguageRemovedLanguageFallsBackToSystemDefault** — an index no longer valid → `0`.
- **testLanguageNoStoredValueIsNoOp** — no stored language → key stays absent.

### D. Blacklist → exceptions (key rename)
- **testBlacklistCopiedToExceptionsAndRemoved** — `blacklist` value copied to `exceptions`; `blacklist` removed.
- **testBlacklistDoesNotOverwriteExistingExceptions** — existing `exceptions` preserved; `blacklist` still removed.

### E. Legacy blacklists → structured exceptions (faithful JSON)
- **testExceptionsFromDontShowBlacklistBecomesHideAlways** — `dontShowBlacklist` entry → `ExceptionEntry(hide: .always, ignore: .none)`; old key removed.
- **testExceptionsFromDisableShortcutsOnlyFullscreenBecomesIgnoreWhenFullscreen** — `disableShortcutsBlacklist` + `…OnlyFullscreen` → `ignore: .whenFullscreen`.

### F. `windowTitleContains` String → [String]
- **testTitleArrayWrapsLegacyStringIntoArray** — legacy string `"abc"` → `["abc"]`.
- **testTitleArrayEmptyLegacyStringBecomesNil** — legacy empty string → `nil`.
- **testTitleArrayIsIdempotentOnAlreadyMigratedData** — already array-form → unchanged (early return).

### G. `showWindowlessApps` value remap
- **testShowWindowlessAppsOldShowAtEndBecomesTwo** — old `"0"` (showAtTheEnd) → `"2"`.
- **testShowWindowlessAppsOtherValueBecomesOne** — any other value → `"1"`.

### H. Show-windows checkbox → dropdown
- **testShowWindowsCheckboxTrueBecomesShow** — `"true"` → `"0"` (.show).
- **testShowWindowsCheckboxFalseBecomesHide** — `"false"` → `"1"` (.hide).

### I. Gestures split
- **testGesturesFourFingerRemapsToHorizontal** — `"2"` (4-finger) → `"3"` (4-finger-horizontal).
- **testGesturesOtherValueUnchanged** — other values untouched.

### J. cursorFollowFocus toggle → dropdown
- **testCursorFollowFocusTrueBecomesAlways** — `"true"` → `1`.
- **testCursorFollowFocusFalseBecomesNever** — `"false"` → `0`.

### K. Menubar icon hidden-value → shown toggle
- **testMenubarIconHiddenValueSplitsIntoShownToggle** — `menubarIcon == "3"` → `menubarIcon "0"` + `menubarIconShown "false"`.

### L/M. Width / size splits
- **testMinMaxWidthZeroBecomesOne** — `windowMinWidthInRow "0"` → `"1"`.
- **testMaxSizeOnScreenSplitsIntoWidthAndHeight** — `maxScreenUsage` → both `maxWidthOnScreen` + `maxHeightOnScreen`.

### N. Shortcut key cleanup + index move
- **testNextWindowShortcutStripsHoldModifierChars** — hold-modifier chars removed from `nextWindowShortcut` (`"⌥⇥"` → `"⇥"`).
- **testShortcutIndexesMoveSuffix4To10AndSetCount** — suffix `4` → `10`; `shortcutCount` set to `3` when a 3rd shortcut exists.

### O. Shortcuts: key-equivalent strings → archived storage
Before 10.4.0 shortcuts were stored as key-equivalent strings. The reader deletes any value it can't decode, so an unconverted string would reset that shortcut to its default. Registered last, because the older shortcut migrations still read these keys as strings.
- **testShortcutKeyEquivalentsBecomeArchivedStorage** — `holdShortcut "⌘"`, `nextWindowShortcut "⇥"`, `quitAppShortcut "Q"` → storage decoding to the same shortcut; the string is kept in the storage.
- **testShortcutEmptyKeyEquivalentStaysNoShortcut** — `""` → storage of the empty shortcut (no shortcut), not removed back to the default.
- **testShortcutAlreadyArchivedStorageIsLeftUntouched** — a value already in storage form is not rewritten.
- **testUpgradeFromBefore9KeepsThirdShortcutAndConvertsIt** — full `updateToNewPreferences("8.0.0")`: `shortcutCount` still becomes `3` (the 9.0.0 migration saw the string), and `holdShortcut3` is converted.

### P. Dropdowns: English text → indexes
- **testDropdownTextValuesBecomeIndexes** — `appsToShow "Active app"` → `"1"`; `screensToShow "Screen showing AltTab"` → `"1"`.

### Q. Crash-report policy removed
- **testCrashPolicyIsRemoved** — a stored `crashPolicy` is deleted. Nothing reads the key any more (it is not an owned preference, so `Preferences.all` and settings import already ignore it); the migration only stops it lingering in the domain.

### R. Legacy menubar icons removed
Indices 3, 4 and 5 were outlined, filled and coloured variants of a former logo. They were removed, so each stored index maps to the current icon of the same style. Registered after the 7.8.0 migration, which reads a pre-7.8.0 `"3"` as hidden; run first, this one would turn it into a visible icon.
- **testLegacyMenubarIconsMapToTheirCurrentCounterparts** — `menubarIcon` `"3"` → `"0"`, `"4"` → `"1"`, `"5"` → `"2"`.
- **testCurrentMenubarIconsAreLeftUntouched** — `"0"`, `"1"` and `"2"` are unchanged.
- **testUpgradeFromBefore7_8KeepsAHiddenIconHidden** — full `updateToNewPreferences("7.0.0")` with `menubarIcon "3"`: the icon ends `"0"` and `menubarIconShown "false"`.
