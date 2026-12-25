# AltTabSettingsImport — Specs

## Summary

Most people installing Kycle are switching from AltTab and have tuned its shortcuts, appearance and exceptions for years. On Kycle's first launch, `AltTabSettingsImport.importIfFirstLaunch` adopts the settings stored in AltTab's preferences domain (`com.lwouis.alt-tab-macos`), so the switch costs no setup. It runs from `PreferencesMigrations.migratePreferences()`, before `registerDefaults()`, so nothing has read a preference yet. AltTab's domains are only read; nothing is ever written to them.

## Behavior & edge cases

- **Trigger.** Kycle's own domain has no `preferencesVersion`, no owned preference and no `altTabImportDone` marker, and AltTab's domain exists and is not empty. Owned keys without a version stamp (settings loaded from a file in Settings, which keeps only owned keys) count as Kycle preferences and block the import.
- **Once.** The import writes `altTabImportDone = true`, and every later launch has a `preferencesVersion`. "Reset settings" removes Kycle's domain and then writes the marker again, so a reset lands on Kycle's defaults instead of re-importing AltTab's. The QA menu's "mock fresh install" removes the marker too, so it does replay the import.
- **Interrupted import.** AltTab's raw values are staged with `altTabImportDone = false`; a launch that dies before the final write imports again on the next launch instead of keeping raw, unmigrated values. If AltTab's domain is gone or empty by then, the staged values are discarded and the launch is a fresh install: they are never stamped with Kycle's version. Only a domain marked as staged is discarded; a first launch's own machine state stays.
- **Already stamped by 1.0.0.** Kycle 1.0.0 stamped such staged values with its version instead. They are not recovered: a domain with a version stamp never reaches the import, and clearing it now could discard what the user has changed since.
- **Migration.** AltTab's values are staged into Kycle's domain as stored, then `PreferencesMigrations.migrateImported` runs the migration chain from AltTab's `preferencesVersion`: exactly the migrations an in-place AltTab upgrade from that version would run. The chain's thresholds are AltTab versions, so Kycle's own version stamp is not compared here. A version newer than every threshold runs none. A domain without a version stamp runs none.
- **Key filter.** After migration, only Kycle's owned keys (`Preferences.ownedKeys`, the same filter as `Preferences.all` and the settings file import, `PreferencesMigrationsSpecs.md` T) and `AppleLanguages` (where the language preference writes the app language) are kept. Everything else is dropped: Sparkle state (`SU*`), AppKit window frames and status-item state (`NS*`), the removed crash reporter's `MSAppCenter*` and `crashPolicy`, the search tips' `searchDiscovery.*` counters, legacy keys a migration read but left behind, and AltTab's own bookkeeping (`preferencesVersion`, `isFreshInstall`). Licence data lives in AltTab's separate `.license` suite and is never imported.
- **Per-app permission answers.** `screenRecordingPermissionSkipped` is not imported: macOS grants Screen Recording per app, so AltTab's "continue without thumbnails" says nothing about Kycle, which asks for itself.
- **Newer AltTab.** A domain stamped above 11.10.2 passes every migration threshold, so the chain runs nothing; the menu bar icons Kycle dropped (3, 4, 5) are still mapped to 0, 1, 2.
- **Language on the first launch.** macOS fixes a process's language at its first localized string, bundled resource, `object(forInfoDictionaryKey:)` or `NSApplication.shared` (measured on macOS 27.2), which all come before the import. So main.swift calls `adoptLanguageBeforeItIsFixed` ahead of them: it copies AltTab's `AppleLanguages`, or removes the one an interrupted import staged when AltTab has none, and the first launch already runs in the imported language, with no relaunch. It acts only when Kycle's domain is empty or holds an interrupted import, which the import always takes. A domain that holds anything else, such as an app language chosen in System Settings, takes AltTab's language from the second launch on.
- **First run.** `settingsWindowShownOnFirstLaunch` is not imported, so Kycle opens its Settings once on its first launch, showing the imported values. An import records `isFreshInstall = false`: like an upgrading user, a switching user skips the onboarding popover that teaches the shortcut. Permissions are independent of this: macOS grants them per app, so Kycle's permission window asks for them regardless.
- **Downgraded choices.** When a trial or licence ended, AltTab's Pro gate replaced Pro values with a free equivalent and kept the user's choice as an Int index under `proTransition.remembered<Name>` in the `.license` suite. The import puts the remembered choice back for `appearanceStyle` (free: thumbnails `0`), `appearanceSize` (free: medium `1`, Pro: auto), `shortcutStyle` (free: do nothing `1`, Pro: search on release), and shortcut 1's `appearanceStyleOverride`, `appearanceSizeOverride` and `shortcutStyleOverride`. It does so only while the live value is still the free value the gate wrote; any other value is one the user picked afterwards and stays. An index outside the enum is ignored.
- **Update policy.** At launch `UserDefaultsEvents` derives `updatePolicy` from Sparkle's `SUEnableAutomaticChecks` and `SUAutomaticallyUpdate`, which would replace the imported policy with Sparkle's defaults. The import therefore writes those two keys from the imported `updatePolicy` (`0` manual, `1` check, `2` check and install).
- **Launch at login** carries over through the imported `startAtLogin`: `LoginItem.applyCurrentPreference(atLaunch: true)` writes Kycle's own launch agent at startup. AltTab's launch agent is AltTab's and is left alone.
- **Observability.** One log line lists the AltTab version, the imported key names, the restored keys and the skipped key names. Values are never logged; exceptions hold app identifiers and window titles.
- **Silent.** The import is not announced beyond the Settings window opening on the imported values. An AltTab still running, which would answer the same shortcuts, gets its own notice (`src/startup/AltTabRunningNoticeSpecs.md`).
- **Safety.** The production reader reads nothing when the running app still carries AltTab's bundle identifier (it would be reading itself), and the import refuses a destination named like AltTab's domain. DEBUG QA runs (`--qa-pristine-prefs`, QA lifecycle) disable the reader so a developer's AltTab settings never leak into fixtures.
- **Testability.** `AltTabSettingsImport.readDomain` is injectable, and `PreferencesMigrations.defaults` / `domainName` point the whole first-launch path at an isolated suite.

---

## Test scenarios

Mirrors `AltTabSettingsImportTests.swift` 1:1. Each test runs `PreferencesMigrations.migratePreferences()` end to end.

- **testWithoutAltTabKycleStartsAsAFreshInstall** — no AltTab domain → fresh install, only bookkeeping written.
- **testCurrentAltTabSettingsAreAdoptedWithoutItsMachineState** — an 11.10.2 domain: owned values and `AppleLanguages` are kept; `SU*`, `NS*`, `MSAppCenter*`, `crashPolicy`, legacy keys, `searchDiscovery.*`, `settingsWindowShownOnFirstLaunch` and AltTab's bookkeeping are dropped; Kycle's version is stamped, `isFreshInstall` is false, the marker is set.
- **testAltTabsScreenRecordingAnswerIsNotAdopted** — `screenRecordingPermissionSkipped` records AltTab's answer to a per-app macOS permission, so it is left behind and Kycle asks for itself.
- **testANewerAltTabStillHasItsDroppedMenubarIconMapped** — an 11.12.0 domain is above every migration threshold, and its legacy menu bar icon 4 still becomes 1.
- **testAKycleInstallFromBeforeTheIconsWereDroppedHasItsIconMapped** — settings already stamped with Kycle's own version take no versioned migration, and a stored legacy icon 5 still becomes 2 at launch.
- **testOldAltTabSettingsTakeTheMigrationsAnUpgradeWouldHaveRun** — a 10.3.0 domain: the shortcut string becomes storage (10.4.0), the language index is remapped (10.12.0), grouping becomes per-shortcut (10.13.0), `crashPolicy` is gone.
- **testChoicesDowngradedByAnEndedTrialAreRestored** — remembered style, size, shortcut style and shortcut-1 overrides replace their free values; an out-of-range index is ignored; nothing from the licence suite is copied.
- **testTheLanguageIsAdoptedAheadOfTheImportOnlyWhenTheImportWillRun** — an empty domain and an interrupted import get AltTab's `AppleLanguages` and are then imported into; a domain with settings, the marker or a version stamp gets neither.
- **testALanguageAnInterruptedImportStagedIsNotAdoptedOnceAltTabHasNone** — a staged `AppleLanguages` goes when AltTab no longer has one, so that launch does not run in it.
- **testAChoiceMadeAfterTheDowngradeIsKept** — a live value other than the free one is not overwritten by the remembered choice.
- **testTheUpdatePolicyIsMirroredToSparkle** — imported `updatePolicy` `0` writes both Sparkle keys `false`, overriding AltTab's own Sparkle key.
- **testExistingKyclePreferencesAreNeverReplaced** — a Kycle domain with a version stamp is left as is.
- **testSettingsImportedFromAFileAreNotReplaced** — owned keys without a version stamp block the import.
- **testResetSettingsDoesNotImportAgain** — the marker alone blocks the import.
- **testAfterAResetTheNextLaunchIsNotAFirstLaunch** — the bookkeeping written after "Reset settings" or a settings file import (`PreferencesMigrations.afterReplacingTheDomain`) blocks both the import and the onboarding replay.
- **testTheImportHappensOnce** — a second launch ignores later changes to AltTab's domain.
- **testALaunchThatDiedMidImportImportsAgain** — a staged domain (`altTabImportDone = false`) is replaced by a complete import.
- **testAnInterruptedImportWhoseSourceIsGoneIsDiscarded** — a staged domain with AltTab's domain missing, then empty, is emptied: only Kycle's bookkeeping is written and the launch is a fresh install.
- **testAFirstLaunchWithNothingToImportKeepsWhatItsDomainHolds** — a first launch whose domain holds machine state but no staging marker, with no AltTab domain, keeps that state.
- **testAnAltTabDomainWithNothingToKeepIsAFreshInstall** — a domain of only machine state imports nothing and stays a fresh install.
