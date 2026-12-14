# Pointer input and file drops

## Press and release

Within a session, the switcher pairs each press with its release by button and Core Graphics
event number. Two presses on the same button can overlap. A release belongs to the switcher
only when it consumed that specific press. A file drag or pan can start before the switcher opens.
A menu can close or the pointer can leave the search field between events. The original recipient
still needs the release, wherever it lands.

Use the position recorded with each event. A delayed callback may run after the pointer has moved.
Convert the AppKit screen point into panel and scrolled document coordinates. Only the visible
part of a tile and its trailing gap count. The search field and discovery tip block tiles behind them.

A tile or traffic light can change windows while a button is held. Left and middle clicks require
the same control, window and switcher session at both ends. Only a matched middle click can close
a window or quit a windowless app. A left press on the background followed by a release outside
the panel dismisses the switcher. Dragging off a tile leaves it open.

- `testPassesThroughMouseUpForUnseenDown`, `testMenuKeepsReleaseAfterItCloses`
- `testMenuReleaseCannotFinishAnotherMiddleClick`, `testOverlappingPressesKeepTheirOwnTargets`
- `testSimultaneousButtonsHaveSeparateOwners`, `testDelayedMouseEventsUseTheirRecordedScreenPoints`
- `testPressOnlyMatchesTheSameControlAndWindow`

## Drag targeting

A file dragged over a tile can be dropped immediately. To avoid selecting a window on the first
stray movement, wait until the pointer clears the hover dead zone before selecting it and starting
the two-second timer. The timer runs during a drag even when hover selection is disabled.

- `testNoTargetReportsNoDrop`, `testTargetInDeadzoneLinksWithoutSelecting`, `testUseCaseDragPresentWhenSwitcherAppears`

Moving five points or more from the last timer position restarts it. So does changing the target
window, even if the tile is reused. When the timer fires, recheck the window under the pointer.

- `testTargetChangeArmsTimer`, `testSameTargetWithinRadiusKeepsTimerRunning`, `testSameTargetBeyondRadiusRearmsTimer`
- `testNoAnchorAlwaysRearms`, `testWithinResetRadiusDoesNotRearm`, `testAtResetRadiusRearms`, `testBeyondResetRadiusRearms`
- `testUseCaseAutoSelectTimerSurvivesJitterButRearmsOnMove`

## File drops

AppKit concludes the drag. Open the dropped URLs with the app of the window at the release point.
Reject the drop if there are no URLs or the tile, window or application bundle URL is missing.
Releasing on padding ends the drag without opening anything.

- `testDropNeedsTargetWindowBundleAndUrls`, `testNoTargetRejectsDrop`, `testNoWindowRejectsDrop`
- `testNoBundleUrlRejectsDrop`, `testNoUrlsRejectsDrop`
- `testUseCaseDropOnTileConcludes`, `testUseCaseReleaseOnPaddingEndsDragWithoutOpening`
