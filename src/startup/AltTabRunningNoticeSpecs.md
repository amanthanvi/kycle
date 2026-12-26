# AltTabRunningNotice — Specs

## Summary

Most people installing Kycle come from AltTab, which is usually still installed, still running and still set to start at login. Kycle imports AltTab's shortcuts (`AltTabSettingsImportSpecs.md`), so both switchers answer the same keys, which looks like Kycle is broken. `AltTabRunningNotice` tells the user once Kycle is usable and offers to quit AltTab. `AltTabRunningNoticePolicy` holds the decisions; the AppKit side gathers the facts and presents the alert.

## Behavior & edge cases

- **When.** `App.continueAppLaunchAfterPermissionsAreGranted` calls `launchDidFinish()` after the first-launch onboarding popover or Settings window is up, so the permissions window is long gone and the notice follows those surfaces instead of racing them. Nothing shows before that (`launchFinished`).
- **Where.** A sheet on Settings when Settings is on screen (the first launch after an import opens it); otherwise a standalone alert, which activates Kycle, like the other launch-time alerts. The switcher keeps working under it (`ModalLoopSpecs.md`). One at a time: a second trigger while it is up does nothing.
- **Not over onboarding or the switcher.** While the onboarding popover is in progress or a switcher session is open, the verdict is `later`: the notice waits for the switcher session to end (`App.endHideUi`) or the onboarding popover to close (`OnboardingFlowSpecs.md`). It checks again a second later, after the focused window settles.
- **The check.** `NSRunningApplication.runningApplications(withBundleIdentifier:)` for `com.lwouis.alt-tab-macos`, off the main thread (a LaunchServices read, thread safe per `NSWorkspace.h`, see `src/main-thread-ipc.md`). A build that carries AltTab's identifier itself never counts.
- **AltTab starting later.** `RunningApplicationsEvents` already observes `runningApplications`; the apps that outlive its debounce are passed on, and an AltTab among them gets the same decision. No polling.
- **Quit AltTab.** Calls `terminate()` on every running AltTab: the polite request its Quit menu item makes, never a forced kill. Nothing else of AltTab's is touched: not its preferences, not its login item, not its bundle. Accepting is not stored, so AltTab coming back (at the next login while its own login item is on, or by hand) gets the offer again: the user said Kycle should be the switcher.
- **After AltTab quits.** AltTab turns the native ⌘⇥ back on for the whole session as it quits, unless it is killed. Whenever the running-applications observer sees an AltTab quit, by this offer or any other way, Kycle writes its own ⌘⇥ state again when that state turns a key off, or when no other Kycle runs; one whose state leaves both keys on stays out while another Kycle runs, so as not to race it (`src/macos/NativeCommandTabPolicySpecs.md`).
- **Keep Both** (also Escape) stores `altTabRunningNoticeDeclined = true`, and the notice never shows again. An aborted alert stores nothing.
- **The stored answer** is not an owned preference: Settings export leaves it out, and a settings file cannot set it. "Reset settings" wipes the whole domain but carries it over through `PreferencesMigrations.afterReplacingTheDomain`, and a settings file import replaces only settings: it is an answer about AltTab, not a Kycle setting. The QA menu's "mock fresh install" wipes it.
- **Wording.** The message says both apps respond to the same shortcuts, offers to quit AltTab, and says in one sentence how to keep AltTab from opening at login: turn off "Start at login" (Kycle's own translation of the label, which AltTab shares) in its settings, or remove it.
- **QA.** DEBUG QA runs (`--qa-pristine-prefs`, QA lifecycle) never show it.

---

## Test scenarios

Mirrors `AltTabRunningNoticePolicyTests.swift` 1:1.

- **testTheNoticeShowsOnceKycleIsUsableAndAltTabIsRunning** — launch finished, AltTab running, no answer → show.
- **testWithoutAltTabRunningThereIsNothingToSay** — no AltTab → stay quiet.
- **testNothingShowsBeforeLaunchHasFinished** — before the launch continuation → stay quiet.
- **testAUserWhoDeclinedIsNeverAskedAgain** — a stored decline → stay quiet, even when onboarding would otherwise make it wait.
- **testANoticeOnScreenIsNotStackedWithASecondOne** — the notice is up → stay quiet.
- **testOnboardingAndTheSwitcherAreNotInterrupted** — onboarding in progress or switcher open → later.
- **testOnlyAnotherAppCarryingAltTabsIdentifierCounts** — AltTab's identifier counts; another identifier, none, or Kycle itself carrying AltTab's does not.
- **testTheDeclinedAnswerSurvivesReplacingTheDomain** — `afterReplacingTheDomain` carries a stored decline and nothing otherwise; the key is not an owned preference.
