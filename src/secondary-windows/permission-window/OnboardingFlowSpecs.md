# First switch

A fresh install shows one optional shortcut lesson after permissions. The popover uses
the first configured shortcut and spells out common key symbols. The keycaps respond
to the keyboard while the popover is open. VoiceOver gets the instruction with the
spoken names of the keys. "Release to switch windows" appears only if that shortcut
focuses on release.

Done, Return, Escape and clicking outside finish the lesson. "Choose a style" finishes
it and opens Appearance in Settings. Summoning the switcher also finishes it. Kycle
doesn't open Settings or another popover after the switch, even if the user cycles
several times or dismisses the switcher immediately.

## First launch

- An interrupted first launch resumes the lesson. If a previous version already
  recorded `onboardingShortcutUsed`, the lesson is complete and no window opens.
- An upgrade or an import from AltTab opens Settings once. A fresh install that lacks
  the menu bar integration or either part of the first shortcut also opens Settings.
  A hidden menu bar icon still uses the fallback in `AnchoredPopoverSpecs.md`.
- The existing `settingsWindowShownOnFirstLaunch` key records completion, including
  dismissal without opening Settings. If AppKit rejects even the fallback, Kycle
  releases the popover and leaves the first launch unfinished.

## Timing

A summon invalidates pending presentation and cancels the search tip for that switcher
session. Closing the popover, removing its key monitor and writing defaults wait for
the main queue after the switcher appears or dismisses, whichever happens first.
This covers a quick switch during the display delay. A later close notification or a
stale button action cannot reopen Settings. The separate AltTab conflict notice can
check again once onboarding and the switcher have both finished.

## Test scenarios

- **testInterruptedFirstLaunchResumesOnlyBeforeTheFirstSwitch** checks both values of the previous shortcut marker.
- **testImportedAndUpgradedSettingsStillOpenOnce** opens Settings for an unfinished import, regardless of the marker.
- **testDoneAndAppearanceDoNotRequireTheShortcut** finishes exactly once for either button.
- **testSummonBlocksLatePresentationAndDiscoveryOnlyForThatSwitch** leaves the next session eligible for the search hint.
- **testQuickDismissalCompletesAfterFocusWithoutWaitingForDisplay** defers completion until the next main-queue turn.
- **testReplacementCancelsAQueuedCompletion** ignores a completion after cancellation.

`AnchoredPopoverTests` covers the anchor and native close callbacks.

## App checks

In a Debug lifecycle session, seed `fresh: true` and `completed: false` before each
case, then send `startup`. Check `state` after the app processes the action.

- Use `click` with "Done" and repeat with `escape-onboarding`. Both set `completed`
  without opening Settings. Another `startup` must stay quiet.
- Use `click` with "Choose a style". Check that Settings shows Appearance.
- Send `--show=0`, then `--hide`. Repeat with the `quick-switch` lifecycle action,
  which requests both in one turn. After more than a second, check that neither
  Settings nor the popover has appeared.
- Seed `shortcutUsed: true` to exercise the prior completion marker. Seed
  `fresh: false` to check the import path.
- Capture `popover.onboarding` in light and dark appearances. The QA preview leaves
  the saved first-launch state alone.
