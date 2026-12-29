# Search and extra-shortcut discovery

## When to offer a tip

One nonactivating child panel belongs to one switcher session. Search needs at least eight eligible windows.
The active app shortcut needs two windows of the active app and at least one window from another app.
The tip names the active app and uses the actual key and hold modifiers. It needs an enabled extra slot
with the same hold modifiers and window filters, a displayable key and no conflict with the current interaction.

- `testThresholdUsesEligibleTargets`, `testActiveAppTipRequiresBothAUsefulGroupAndOtherAppsToExclude`
- `testShortcutLabelReflectsBindingWithoutInventingHoldModifiers`, `testExtraShortcutInstructionShowsHoldAndKeyAsKeycaps`

Both tips share the existing Search history and showSearchHint setting. At most three exposures are allowed,
at least 72 hours apart. Unknown history suppresses the tip. Dismissing it disables discovery.
Using a feature suppresses its own tip. The search counter records a started search.

- `testUnknownOrUsedSearchNeverOffersHint`, `testHistoricalSearchSuppressesHint`, `testLateHistoryCannotUndoNewSearch`
- `testSearchAndExtraShortcutShareExposureBudgetAndCooldown`, `testCooldownBoundaryAndClockRollback`
- `testMissingExposureDateDoesNotResetLimits`, `testThirdExposureRemainsVisibleButNeverRepeats`

## Timing and input

Each session consumes its one opportunity before deciding whether to queue the delayed check.
Skip that check only after three or more exposures or confirmed use of both features. Unknown usage
can resolve and cooldown can expire during the delay. Previews always keep the check.
The third tip can still refresh while visible.

- `testUnknownOrSingleFeatureUseKeepsHintCheck`, `testExhaustedTipsSkipHintCheckButConsumeOpportunity`

Wait one second after opening and 500 ms after navigation. Onboarding, menus, modal or permission UI,
Settings, feedback, active Search and a locked screen block the tip. Dismissal, preference changes,
screen or Space changes and feature use cancel it. Rendering follows the visible switcher work.
Preview mode leaves history untouched. There is no polling, network traffic or telemetry.

- `testRefusalSearchAndCompetingUIHavePriority`, `testOneOpportunityPerSessionEvenAfterDismissal`
- `testDelayedHintCannotCrossIntoAnotherSession`, `testQuietPeriodIncludesNavigationThatDidNotChangeIndex`
- `testQAPreviewBypassesDiscoveryEligibilityOnlyForItsSession`, `testQAPreviewStillYieldsToSearchAndCompetingUI`

The tip keeps keyboard focus in the switcher. A left press on the tip and its release both go to AppKit,
even if the pointer leaves the tip. Releasing a switcher click over the tip cancels the action.
The tile beneath the bubble cannot receive hover, selection or a middle click through it.

- `testPanelDoesNotTakeFocusAndCloseButtonIsAccessible`

## Layout

Center the tip above the switcher on its actual display. If space is tight, overlap the bottom edge
of the switcher. Keep the bubble inside the visible display or hide it if it cannot fit. The switcher
keeps its size and the window preview stays behind it.

- `testPlacementAboveSwitcherWhenItFits`, `testPlacementOverBottomOfSwitcherWhenAboveDoesNotFit`
- `testPlacementOverBottomStaysOnScreenWhenSwitcherExtendsBelowIt`, `testPlacementUsesActualScreenOriginAndClampsHorizontally`
- `testNoHintWhenWiderOrTallerThanScreen`

The complete app icon occupies a 76-point slot with its own margin and shadow. A 12-point gap separates
it from the bubble. The tail and body share one outline, mirrored in right-to-left layouts. Reuse the
switcher's material and transparency behavior. Fit the headline and keyboard instruction on separate
single lines up to 560 points or the screen limit. Keep the full spoken instruction when text truncates.
VoiceOver names the keys in the app's language, as the onboarding popover does.

- `testAppIconFillsTheMascotSlot`, `testBubbleTailHasOneClosedOutlineInBothDirections`
- `testPanelTakesSwitcherBackgroundAndCloseButtonHovers`, `testNativeHintRendering`
- `testTipInsetsKeepCloseControlInsideBodyAndClearOfText`
- `testPanelFitsCustomShortcutAndNarrowScreenInBothThemes`, `testBubbleHugsShortContentAndCapsLongContent`
- `testLongTipKeepsTwoSingleLinesAndFullAccessibleInstructions`
