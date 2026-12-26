# SparkleUpdatePolicy — Specs

## Summary

Settings > General offers three update policies: "Don't check for updates periodically", "Check for updates periodically" and "Auto-install updates periodically". `PreferencesEvents.applyUpdatePolicyPreference` writes the chosen one into Sparkle's `automaticallyChecksForUpdates` and `automaticallyDownloadsUpdates`; `SparkleUpdatePolicy` gives the order of those two writes.

## Behavior & edge cases

- **The order.** Sparkle drops a write to `automaticallyDownloadsUpdates` while automatic checks are off (`setAutomaticallyDownloadsUpdates:` and `allowsAutomaticUpdates` in `vendor/Sparkle/Sources/Sparkle/SPUUpdaterSettings.m`; Kycle's Info.plist sets no `SUAllowsAutomaticUpdates`). So the downloads write goes while checks are on: checks first when they turn on, downloads first when checks turn off.
- **From "off" to auto-install** therefore turns automatic downloads on at once. Written the other way round, the downloads write was dropped and Sparkle's `SUAutomaticallyUpdate` stayed off.
- **From auto-install to "off"** writes downloads off while checks are still on, so Sparkle's stored flag is off too, and checks turned back on by anything other than this policy do not bring automatic installs back with them.
- **At launch** `UserDefaultsEvents` reads the policy back from Sparkle (`SUEnableAutomaticChecks`, `SUAutomaticallyUpdate`) and stores it. Every policy reads back as it was chosen, whatever Sparkle held before. With the downloads write dropped, an auto-install choice read back as "Check for updates periodically" and replaced the user's choice.
- **While startup recovers** (`StartupRecovery`), Settings opens from the menu bar but there is no updater. A policy chosen or imported then is written to those two keys directly, or the next launch would read the old one back.

## Test scenarios

Mirrors `SparkleUpdatePolicyTests.swift` 1:1. The tests apply the writes to a model of Sparkle's rule.

- **testEveryPolicyLandsFromEveryStartingState** — from each combination of Sparkle's checks and stored downloads flag, each policy lands as chosen and reads back the same at launch.
- **testTurningAutoInstallOffLeavesNoDownloadsFlagBehind** — from auto-install, "off" clears the stored downloads flag, and checks turned on afterwards read back as "check".
