# PreferencesMigrations — Specs

> **Line coverage:** `PreferencesMigrations.swift` 97% (471/488), whole unit-test suite in Debug. Exercised: each migration in the test scenarios below, by its own test; the `updateToNewPreferences` list from the versions the `testUpgradeFrom…` tests name (E, K, O, R, S, U, V, W), and the whole list, from a stored 1.0.0, by `AltTabSettingsImportTests.testExistingKyclePreferencesAreNeverReplaced`; and `migratePreferences()`, by `AltTabSettingsImportTests`, both the first launch with its import (`migrateImported`, which runs the list from AltTab's version stamp: `testOldAltTabSettingsTakeTheMigrationsAnUpgradeWouldHaveRun` from 10.3.0) and a launch with a stored version (`testAKycleInstallFromBeforeTheIconsWereDroppedHasItsIconMapped`, `testExistingKyclePreferencesAreNeverReplaced`, `testTheImportHappensOnce`); and the settings file import (T). Not exercised: `removeCorruptedPreferences` (called from `Preferences.initialize`, outside the unit-test target); a stored or imported version that skips the list, newer than the app's or `#VERSION#`; and a blank line in a legacy exceptions list (`oldExceptionEntriesToNewOnes`). _measured 2026-12-25_

## Summary

`PreferencesMigrations` upgrades a user's stored `UserDefaults` from an older AltTab version to the current schema. It runs once per launch (`migratePreferences()`), comparing the stored `preferencesVersion` to the app version and applying each registered migration whose version threshold the stored version is at or below (none when the stored version is newer than the app's or is the unexpanded `#VERSION#`). After those it maps the legacy menubar icons whatever the version (R below), and stamps the app's version. The thresholds are AltTab's version numbers. The version Kycle stamps is its build number (`CFBundleVersion`), 12.0.0 or above (`config/base.xcconfig`), so a stamp of Kycle's own is above every threshold and takes no versioned migration. Most migrations are small, self-contained `UserDefaults` transforms (rename a key, remap an index, split one key into two, convert a Bool string to an enum index).

**Why this is the highest-value safety net:** these run on every upgrade against real users' data. A mistake silently corrupts settings for the entire installed base — and there's no UI signal when it goes wrong. The tests pin the exact input→output of the transforms they cover; the coverage note above names those they do not.

## Behavior & edge cases

- **Fresh install** is recorded the first time `migratePreferences()` runs, the only moment that can still see a nil `preferencesVersion`, under its own `isFreshInstall` key. It is written once and never reclassified, so a new user whose first launch is interrupted resumes onboarding on the next launch, while an upgrading user goes straight to Settings. An existing defaults domain without the key (an upgrade) records `false`, and so does a first launch that imported AltTab's settings (`AltTabSettingsImportSpecs.md`); those imported values run the chain from AltTab's version stamp through `migrateImported`.

- **Version gating (`shouldRun`)** uses `String.compare(_, options: .numeric)`. A migration with threshold `T` runs iff the stored version is **≤ T** (i.e. compare is *not* `.orderedDescending`). The `.numeric` option is load-bearing: lexically `"9" > "10"`, but numerically `9 < 10`, so a user on `9.x` still gets a `10.x` migration.
- **Order matters**: `updateToNewPreferences` runs the migrations in the order of its list, newest threshold first, with five placed on purpose. "Hide apps with no open window" (7.25.0) comes before 7.26.0, which converts what it writes, the hidden icon of 4.14.0 before 7.9.0, which reads what it writes, and "Active Space" (6.22.1) after the text step (6.18.1), which writes its index. Two are last: the shortcut strings' conversion (10.4.0, O below), since older shortcut migrations read those keys as strings, and the legacy menubar icons (11.10.2, R below), since the 7.9.0 migration reads a `"3"` as hidden. Some depend on keys earlier ones leave behind. The per-migration tests isolate each; `testUpgradeFromBefore9KeepsThirdShortcutAndConvertsIt`, `testUpgradeFromAnyVersionKeepsAHiddenIconHidden`, `testUpgradeFromAnyVersionKeepsAppsWithNoWindowWhereTheyWere` and `testUpgradeFromTheTextActiveSpaceShowsOnlyItsScreen` run the list and pin those places in it. `testUpgradeFromTheHideCheckboxKeepsTheIconHidden` pins one more: the 6.18.1 menubar step runs after the 7.9.0 one, so it writes `menubarIconShown` itself instead of the `"3"` that one read as hidden. The registration list in `updateToNewPreferences` is the integration contract.
- **Idempotency**: `migrateExceptionsTitleArray` must be safe to re-run — already-migrated (array-form) data fails to decode into the legacy (`String?`) shape, triggering an early return that leaves data untouched.
- **Index 0's key is the old global key** (pinned by a test): the global→per-shortcut grouping migration copies the global value into each indexed key that is unset, and leaves a key already set with its own value (only a Bool string there is converted to the enum index, for `showTabsAsWindows`). Index 0's key *is* the old global key, so it is never unset while there is a global value: it keeps that value (converted to the enum index for `showTabsAsWindows`). So slot 0 and every slot that was unset end up with the global value; a slot already set keeps its own.
- **Thresholds.** A step's version is the last AltTab release that stored the old form, since a domain stamped with it still needs the step and one stamped with the next release must not get it. AltTab's own numbers were off for four steps, corrected here: the title truncation, shipped in 7.0.0, ran again on 7.0.0's domains and flipped them back (now 6.73.0); the hidden icon, shipped in 7.10.0, missed 7.9.0's (7.8.0, now 7.9.0); "Active Space", removed in 6.23.0, ran again on 6.23.0's (now 6.22.1); the structured exceptions, shipped in 6.43.0, ran again on 6.43.0's, where an old key AltTab left behind would now replace the edited list (6.43.0, now 6.42.0). Where a threshold is later than that release (10.4.0, 6.18.1) or names one that never came out (10.13.0, 6.28.1), the step finds nothing of the old form left, or writes a key Kycle no longer has. Keep these numbers when merging upstream.
- **Slot 4.** From AltTab 7.11.0 to 9.0.0 the gesture's per-shortcut settings were under suffix 4. The 9.0.0 step moves them to 10 and runs first, so the older steps for apps with no window write to 10.
- **Language.** The index is a position in AltTab's list, and until 10.4.0 AltTab added languages in the middle of it without moving stored indexes: Korean was 50 in 7.1.0 and 58 in 10.4.0, and 54 in 10.1.0, which the 10.12.0 table reads as Japanese. AltTab's dropdown also stored the language's code, alone, in `AppleLanguages`, and the codes never changed, so the code decides when there is one. A language Kycle lacks becomes "System Default", which has no code, so its `AppleLanguages` goes too: macOS would otherwise pick a relative, such as Brazilian Portuguese for `pt`. A domain whose index is already "System Default" is left alone, even with a leftover code: it can also be an app language chosen in System Settings. AltTab's dropdown never wrote several entries, nor any for "System Default", so an `AppleLanguages` like that is not its doing and is left alone.
- **Spaces indexes.** Since AltTab stopped storing it as text, "Show windows from Spaces" is a position in its dropdown, even while the enum's raw values said otherwise. "Visible Spaces" was 2 until AltTab 6.23.0 removed "Active Space", and has been 1 since; AltTab 10.0.0 added "Non-visible Spaces" as the new 2. So the 6.22.1 step is the only index conversion it needs. AltTab's 7.0.0 step also rewrote 1 to 2, which today would hide every window of the current Space; Kycle leaves that part out.
- **Settings file import** (`domain(importing:)`, T below). The file's owned keys replace every stored one, so a setting the file lacks goes back to its default. Everything else in the domain stays: Kycle's version stamp, Sparkle's and AppKit's state, the silenced "Move to Applications folder?" alert. Nothing else in the file is taken. Its values are migrated first, on a copy: the running app reads the domain before it restarts, or for as long as the user puts that off, and deletes values it can't read. A file with a version stamp (AltTab before 11.0.0, or a hand-made export) takes the chain from that version; files without one come from AltTab 11.0.0 or later or from Kycle, where only the legacy menubar icons are left to map. A file that then holds no setting (an empty or unrelated property list) is refused with the "Failed to import settings" alert, and nothing changes: it would only reset everything, which "Reset settings" does with a confirmation. An export is never empty, even with every setting at its default, because each launch stores the update policy; importing such a file does put every other setting back to its default.
- **Settings also stored elsewhere.** After a file import, `GeneralTab` applies the language and the update policy the way their dropdowns do, since the next launch reads them back from `AppleLanguages` and from Sparkle's keys. A file without a language, or with one Kycle doesn't have, means the system's; without an update policy, or with an unknown one, periodic checks, the default.
- **Testability**: production reads/writes `UserDefaults.standard`, except that a settings file import, and the first launch's look at AltTab's language, point `PreferencesMigrations.defaults` at a copy for the length of one call on the main thread; the tests inject an isolated suite via `PreferencesMigrations.defaults`, and its name via `domainName` where a test runs `migratePreferences()` (reset in `tearDown`), so they never touch the dev machine's real prefs.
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
- **testExceptionsFromDisableShortcutsOnlyFullscreenBecomesIgnoreWhenFullscreen** — `disableShortcutsBlacklist` with `…OnlyFullscreen` on, or not stored (it was on by default) → `ignore: .whenFullscreen`; off → `.always`.
- **testAnExceptionListNeverEditedKeepsItsDefault** — AltTab stored each of the three keys only once it was changed: with only one list, or only the fullscreen choice, stored, the missing ones stand for AltTab's defaults (6.42.0's, which hold every earlier one).
- **testEmptiedExceptionListsStayEmpty** — both lists stored empty → no exceptions; none of the three stored → nothing written, so Kycle's defaults apply.
- **testUpgradeFrom6_43KeepsTheEditedExceptions** — AltTab 6.43.0 already stored one list, but kept the old fullscreen key when that was the only one stored: the edited list stays.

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

- **testUpgradeFromTheHideCheckboxKeepsTheIconHidden** — full `updateToNewPreferences` with the `hideMenubarIcon` checkbox: from 4.12.0, ticked → `menubarIconShown "false"` and no icon stored, unticked → nothing written; from 6.18.1, a hidden dropdown choice `"3"` stays hidden and an icon chosen after the checkbox stays shown; from 6.24.0, a leftover checkbox changes nothing.

### L/M. Width / size splits
- **testMinMaxWidthZeroBecomesOne** — `windowMinWidthInRow "0"` → `"1"`.
- **testMaxSizeOnScreenSplitsIntoWidthAndHeight** — `maxScreenUsage` → both `maxWidthOnScreen` + `maxHeightOnScreen`.

### N. Shortcut key cleanup + index move
- **testNextWindowShortcutStripsHoldModifierChars** — hold-modifier chars removed from `nextWindowShortcut` (`"⌥⇥"` → `"⇥"`).
- **testShortcutIndexesMoveSuffix4To10AndSetCount** — suffix `4` → `10`; `shortcutCount` set to `3` when a 3rd shortcut exists.

### O. Shortcuts: key-equivalent strings → archived storage
Before 10.4.0 shortcuts were stored as key-equivalent strings. The reader deletes any value it can't decode, so an unconverted string would reset that shortcut to its default. Registered after every migration but R's, because the older shortcut migrations still read these keys as strings.
- **testShortcutKeyEquivalentsBecomeArchivedStorage** — `holdShortcut "⌘"`, `nextWindowShortcut "⇥"`, `quitAppShortcut "Q"` → storage decoding to the same shortcut; the string is kept in the storage.
- **testShortcutEmptyKeyEquivalentStaysNoShortcut** — `""` → storage of the empty shortcut (no shortcut), not removed back to the default.
- **testShortcutAlreadyArchivedStorageIsLeftUntouched** — a value already in storage form is not rewritten.
- **testUpgradeFromBefore9KeepsThirdShortcutAndConvertsIt** — full `updateToNewPreferences("8.0.0")`: `shortcutCount` still becomes `3` (the 9.0.0 migration saw the string), and `holdShortcut3` is converted.

### P. Dropdowns: English text → indexes
- **testDropdownTextValuesBecomeIndexes** — `appsToShow "Active app"` → `"1"`; `screensToShow "Screen showing AltTab"` → `"1"`.

### Q. Crash-report policy removed
- **testCrashPolicyIsRemoved** — a stored `crashPolicy` is deleted. Nothing reads the key any more (it is not an owned preference, so `Preferences.all` and settings import already ignore it); the migration only stops it lingering in the domain.

### R. Legacy menubar icons removed
Indices 3, 4 and 5 were outlined, filled and coloured variants of a former logo. They were removed, so each stored index maps to the current icon of the same style. Registered last, after the 7.9.0 migration, which reads a `"3"` from before 7.10.0 as hidden; run first, this one would turn it into a visible icon. `migratePreferences()` also runs it on every launch after the versioned ones, and `migrateImported` after an import, for a stamp no threshold reaches (`AltTabSettingsImportTests`: `testAKycleInstallFromBeforeTheIconsWereDroppedHasItsIconMapped`, `testANewerAltTabStillHasItsDroppedMenubarIconMapped`).
- **testLegacyMenubarIconsMapToTheirCurrentCounterparts** — `menubarIcon` `"3"` → `"0"`, `"4"` → `"1"`, `"5"` → `"2"`.
- **testCurrentMenubarIconsAreLeftUntouched** — `"0"`, `"1"` and `"2"` are unchanged.
- **testUpgradeFromAnyVersionKeepsAHiddenIconHidden** — full `updateToNewPreferences`: `menubarIcon "3"` from 7.0.0, 7.8.0 and 7.9.0, and `"2"` from 4.14.0, end as `"0"` with `menubarIconShown "false"`; `"2"` from 4.15.0, the coloured icon, stays and is shown; `"3"` from 11.9.0, where it was a legacy icon, ends as `"0"` and shown.

### S. Visible Spaces
- **testUpgradeFromAnyVersionKeepsVisibleSpacesVisible** — full `updateToNewPreferences` with `spacesToShow` and `spacesToShow2`: from 6.22.1, "Active" `"1"` stays `"1"` with `screensToShow "1"`, and "Visible" `"2"` → `"1"` without it; from 6.23.0 to 10.0.0, `"1"` is unchanged and `screensToShow` is not written; "All" `"0"` and 10.0.0's "Non-visible" `"2"` are unchanged.
- **testUpgradeFromTheTextActiveSpaceShowsOnlyItsScreen** — full `updateToNewPreferences("6.4.0")` with `spacesToShow "Active space"`: `"1"`, with `screensToShow "1"` like its index.

### T. Settings file import
- **testImportingAFileReplacesTheSettingsAndKeepsEverythingElse** — the file's setting replaces the stored one, a stored setting the file lacks is gone, the version stamp, the silenced alert and Sparkle's skipped version stay, the file's non-settings are not taken, and onboarding is not replayed.
- **testAFileWithoutASettingIsRefused** — an empty file, an unrelated one, and an AltTab domain with no setting Kycle has give no domain; a file whose only setting appears once migrated is imported.
- **testAnImportedFilesLegacyMenubarIconIsMappedAtOnce** — `menubarIcon "4"` in a file without a stamp → `"1"` in the domain the running app reads.
- **testAnOldFileTakesTheMigrationsAnUpgradeWouldHaveRun** — a file stamped 10.3.0: the language index and a shortcut string are converted, and Korean from 10.1.0 stays Korean; defaults the running app registered are not migrated along; the stamp is not taken, and computing the import leaves the live domain alone.
- **testAnOldFilesExceptionsKeepOnlyWhenFullscreen** — a file stamped 6.42.0 with `disableShortcutsBlacklistOnlyFullscreen "true"` gives `ignore: .whenFullscreen`: the copy reads a Bool string as `UserDefaults` does.

### U. Title truncation
- **testUpgradeFromAnyVersionKeepsTheTitleTruncation** — full `updateToNewPreferences`: up to 6.73.0, "End" `"0"` ↔ "Start" `"2"` swap and "Middle" `"1"` stays; from 7.0.0, nothing changes.

### V. Apps with no window
- **testUpgradeFromAnyVersionKeepsAppsWithNoWindowWhereTheyWere** — full `updateToNewPreferences`: 7.25.0's checkbox gives "Show at the end" `"2"` or "Hide" `"1"` to every shortcut and the gesture, without adding a third shortcut; 7.26.0's `"0"` (at the end) → `"2"`, the gesture's included; 7.27.0's `"0"` (show) is unchanged.

### W. Language
- **testUpgradeFromAnyVersionKeepsTheLanguage** — full `updateToNewPreferences`: French from 7.1.0, Korean from 10.1.0 and Arabic from 10.3.0 follow their code; Portuguese and Czech, which Kycle lacks, become "System Default" and lose their `AppleLanguages`; an index without a code takes the table; an `AppleLanguages` the dropdown did not write and an 11.0.0 domain are unchanged.
