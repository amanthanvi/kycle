# Window selection

A switcher session tracks the selected window by ID. Its index is a hint that can
go stale between a change to the window list and the next repaint. The initial pick
is provisional. Once the user moves or acts on the selection, a refresh follows that
window through reordering (#5665).

## Cycling and pointer input

`cycle` finds the selected window's current position before moving. It checks at most
one lap in the requested direction and skips filtered windows. A missing target
falls back to the nearest remaining slot. An empty list or a list with no visible
windows produces no selection. Key repeat stops at the end. A non-wrapping horizontal
move stays in its row.

Up and Down use positions on screen. They skip closed tiles and empty rows, then
resolve the chosen tile's destination in the current list. The highlight, scroll
position and accessibility focus follow the tile bound to that window.

A hover follows its window through a refresh and ends when a filter hides that window.
Closing the window removes the highlight and controls immediately. A keyboard move
clears hover. The pointer must move to establish a new one.

With "Select windows on mouse hover" off, the default, a hover marks a tile without
choosing it. The default pick keeps settling underneath, and the hover stays where it is.
A click on a tile's close, minimize, full screen or quit button, or a middle click, does hold
the selection: closing or minimizing another window must not move it.

## Actions before a deferred repaint

`Windows.selectedWindow()` resolves the target before focus, close, minimize, hide,
quit or Preview. A missing or filtered target cannot pass the action to the window
at its old index. Without an ID the index must still be valid. The next repaint
repairs the selection. `CoalescedWorkTests` holds the repaint while testing release.
Live QA case F-10 closes a background window and checks which window macOS focuses.

## Choosing a window after a refresh

1. Clearing search restores the initial pick. With no visible windows, clear the
   target and hover.
2. While search is active, use the best visible result until the user picks another.
   Editing the folded query resets that choice, and so does a search that stops matching
   anything. Results arriving after an empty search use the same rule.
3. Otherwise recompute an untouched default as discovery settles. Keep an explicit
   choice if the window is still visible.
4. An action on the selected window (a shortcut, a tile's button, a middle click) can
   remove it. Resolve the fallback recorded when the action started, so the order of
   focus and close notifications cannot change the outcome. After closing a native tab, prefer a previously hidden sibling now
   representing the same window. Then try the visible successors, followed by
   predecessors in reverse order. A later selection supersedes the fallback.
5. If the target disappeared without an eligible fallback, use the nearest visible
   slot at or before the old index, wrapping to the last visible window if needed.

## Initial pick

For alphabetical, creation or Space order with a known frontmost app, choose
the most recently focused visible window, excluding windowless apps. If that rule
gives no answer and the first two entries are minimized, use the first entry if
visible. Leave the selection empty if that entry is hidden. In other cases, pick
the second visible window in recent focus order, or the only one.
A hidden tab can occupy slot zero, so raw indices cannot answer this question.

When the current window is filtered out, the first visible tile already represents
the previous window (#5941). Use the exact window's visibility while attention
identifies a viable window. For a missing, minimized, phantom, windowless or
background-tab identity, check the frontmost app's windows. Without an exact
identity, a visible sibling on another screen or Space can make that answer
ambiguous. If there are no viable windows, keep the ordinary default. macOS can
leave an app frontmost after its last real window closes (#5960).

Compare IDs with the set at the shortcut press. A newly focused window can move
to the front before the user makes a choice. Skip new arrivals only up to the
increase in the number of visible windows. A Finder tab replacing another tab
leaves that count unchanged. When every visible window is new, use the ordinary
rule on the remaining list.

## Test scenarios

### Cycling

- `testCyclingStopsAtFirstVisibleWindow` wraps in either direction and stops at the first match.
- `testCyclingFollowsTheDisplayedWindowWhileItsIndexIsStale` moves one place after an earlier window closes.
- `testCyclingChecksWrapAfterTheTargetMoves` compares the new positions of both ends of the move.
- `testCyclingAfterClosingWindowsStartsAtLastRemainingSlot` clamps an index beyond the list.
- `testCyclingWithNoMatchesStopsAfterOneLap` checks each slot at most once.

### Actions while a repaint is pending

- `testActionFollowsTargetAfterRemovalBeforeItsIndex` resolves the shifted window.
- `testActionFollowsTargetAfterItsIndexFallsOutOfBounds` finds it even after the list shrinks.
- `testActionFollowsTargetAfterInsertionAndReordering` follows its ID across both changes.
- `testActionDoesNotInheritARemovedTargetsIndex` rejects a replacement in the same slot.
- `testActionWithoutATargetUsesOnlyAValidIndex` checks both index bounds.

### Hover

- `testHoverFollowsItsWindowWhenTheListGrowsBeforeIt` advances the index after an insertion.
- `testHoverFollowsItsWindowWhenTheListShrinksBeforeIt` reduces the index after a removal.
- `testHoverIsClearedWhenItsWindowLeaves` drops a missing window.
- `testNoHoverStaysNoHover` leaves an unhovered list alone.
- `testHoverIsUnchangedWhenNothingMoved` returns the same index.

### Initial pick

- `testInitialPickEmptyList` clears the target and hover when the list is empty.
- `testInitialPickSingleVisible` selects the only window.
- `testInitialPickTwoVisibleDefaultRules` selects the second visible window.
- `testInitialPickTopTwoMinimized` selects the first of two minimized windows.
- `testInitialPickUseLastFocusedRule` chooses the lowest `lastFocusOrder` in a custom sort.
- `testInitialPickAllInvisible` clears the target and hover when filters exclude every window.
- `testInitialPickSkipsWindowlessInLastFocusedRule` skips windowless apps in a custom sort.

### Reordering after a user choice (#5665)

- `testPreserveTargetSameIndex` keeps the same position when the list is unchanged.
- `testPreserveTargetMovedToHigherIndexAfterPhotoshopLaunch` follows the selected window when another app takes an earlier slot.
- `testPreserveTargetMovedToLowerIndex` moves the highlight up after a preceding window closes.
- `testPreserveTargetIndexUnchangedByCoincidence` preserves the choice when other windows trade places.
- `testPreserveTargetNewWindowAppended` keeps the choice when a window joins the end of the list.
- `testPreserveTargetAcrossMultipleReorders` follows the same window across successive focus changes.

### A window closes or disappears

- `testTargetRemovedAdaptToClosestBelow` selects the new occupant of the same slot.
- `testTargetRemovedSelectedIndexOutOfBounds` selects the last visible window when the list shrinks past the selected index.
- `testTargetBecameInvisible` moves back to a visible window after filtering.
- `testTargetRemovedAndListEmptied` clears the target and hover when the last window closes.
- `testTargetRemovedOnlyOneLeft` selects the remaining window.
- `testActionHeirIsTheSameWhicheverOrderFocusAndRemovalArrive` selects the same successor for either notification order.
- `testActionHeirPrefersTheTabSiblingThatTookTheTile` follows a previously hidden tab that now represents the same window.
- `testActionHeirIgnoresTabSiblingsThatWereAlreadyDrawn` uses the next window when each tab has its own tile.
- `testActionHeirSkipsNeighborsThatLeftToo` skips other windows of an app that quit.
- `testActionHeirFallsBackToTheNearestPrecedingWindow` moves to the closest preceding window when no successor remains.
- `testActionHeirIgnoredForAnotherTarget` ignores a fallback for a different window.

### Search

- `testSearchBestMatchOnSearchChange` selects the top result for a new query.
- `testSearchRestoreDefaultOnClear` restores the initial choice when search clears.
- `testCyclingBeforeTheFirstFrameSupersedesAClearedSearch` preserves a move made after changing shortcuts and before the delayed panel opens.
- `testTargetPreservedInSearchMode` preserves an explicit choice while the query stays the same.
- `testBackgroundRetitleKeepsTheBestSearchResult` keeps the first result selected on a repaint.
- `testFirstMatchAfterAnEmptySearchIsSelected` picks the new top result.
- `testVanishedSearchChoiceDoesNotPinTheNextMatch` moves on to a better match after the chosen result vanished.

### Missing or shifted targets

- `testEdgeSingleWindowBecomesInvisible` clears the selection when the only window disappears.
- `testEdgeNewWindowPushesTargetDown` follows a target when a window appears before it.
- `testEdgeStaleSelectedTarget` picks a visible neighbor for an unknown ID.

### Filtering the current window (#5941)

- `testInitialPickCurrentWindowFilteredOutLandsOnTheFrontTile` picks the first Chrome window when the filter excludes the active editor.
- `testInitialPickCurrentWindowFilteredOutTogglesBackToWhereItCameFrom` returns to the original window on the second switch.
- `testInitialPickCurrentWindowDrawnStillStepsOverTheFrontTile` picks the second tile when the first is current.
- `testInitialPickCurrentWindowFilteredOutWithASingleTile` selects the sole visible tile.
- `testInitialPickStepsOverANewcomerEvenWhenTheCurrentWindowIsFilteredOut` skips a new arrival before choosing the first eligible window.
- `testInitialPickDoesNotStepOverAReplacementWhenTheCurrentWindowIsFilteredOut` keeps a replacement window at the front when the count stays constant.
- `testInitialPickFallsBackToTheFrontTileWhenSteppingOverLeavesNothing` picks the first visible window if all windows are new.
- `testInitialPickCurrentWindowFilteredOutCountsDrawnTilesNotIndexes` skips a hidden tab in slot zero.
- `testInitialPickLastFocusedRuleIsUnaffectedByTheFlag` keeps the most recently focused visible window in a custom sort.
- `testSearchRestoreDefaultOnClearHonorsTheFilteredOutCurrentWindow` chooses the first tile after search clears.
- `testUserPickedTargetIsFollowedWhenTheCurrentWindowIsFilteredOut` preserves the user's choice by ID.
- `testInitialPickTopTwoMinimizedIsUnaffectedByTheFlag` still chooses the first of two minimized windows.

### Evidence about the current window (#5960)

- `testCurrentWindowIsDrawnIsFalseWhenARealWindowIsFilteredOut` uses the first visible tile if filters exclude the app's only real window.
- `testCurrentWindowIsDrawnIsTrueWhenTheRealWindowIsDrawn` steps past a visible current window.
- `testCurrentWindowIsDrawnIsTrueWhenOnlySomeWindowsAreFilteredOut` accepts one visible sibling when only the app is known.
- `testCurrentWindowIsDrawnIsTrueForAWindowlessFrontmostApp` keeps the ordinary default after the last window closes, even with placeholders hidden.
- `testCurrentWindowIsDrawnIsTrueForADrawnWindowlessPlaceholder` keeps that default with the placeholder visible.
- `testCurrentWindowIsDrawnIsTrueWhenOnlyMinimizedWindowsAreHidden` ignores hidden minimized windows.
- `testCurrentWindowIsDrawnIsTrueWhenTheOnlyWindowIsADrawnMinimizedOne` keeps the ordinary default with a visible minimized window.
- `testCurrentWindowIsDrawnIsTrueWhenTheOnlyWindowIsPhantom` ignores a phantom window.
- `testCurrentWindowIsDrawnIsFalseWhenAPlaceholderAccompaniesAFilteredOutWindow` still detects a filtered real window.
- `testCurrentWindowIsDrawnIsTrueWhenTheAppHasNoWindows` keeps the ordinary default when the app has no tracked windows.
- `testExactAttentionAnswersForTheWindowRatherThanItsApplication` uses the known window's visibility even if the app has a visible sibling.
- `testUnknownAttentionPreservesTheOrdinaryRule` keeps the ordinary default when focus is unknown.
- `testInitialPickStepsOverTheFrontTileAfterTheFrontmostAppLostItsLastWindow` reproduces the last-window close and selects the second tile.

### Discovery and selection changes

- `testGetLastFocusedOrderWindowIndexIgnoresWindowlessAndInvisible` considers only visible real windows.
- `testInitialPickStepsOverWindowThatAppearedAfterSummon` ignores a new window focused while the switcher opens.
- `testInitialPickFollowsALateCorrection` updates the pick when focus information about an existing window changes.
- `testInitialPickDoesNotStepOverANewcomerThatReplacedADrawnWindow` keeps the second tile when a new tab replaces a visible one.
- `testInitialPickDoesNotStepOverANewcomerThatTookFocusFromAWindowThatLeft` also counts a replacement when focus changes during the session.
- `testInitialPickStepsOverOnlyAsManyNewcomersAsTheListGained` skips only one of two newcomers when the count increases by one.
- `testInitialPickDoesNotStepOverAWindowAppendedBehindTheCurrentOne` leaves the front of the list alone when a new window joins at the end.
- `testInitialPickFallsBackWhenSteppingOverLeavesNothing` uses the ordinary rule when every visible window is new.
- `testCycleFromZeroBehavior` checks empty, single and multiple results plus a hidden tab in slot zero.
- `testFindTargetSkipsInvisibleMatches` accepts only visible matches for a known ID.
- `testDefaultSelectionRetracksModelUntilUserPicks` recomputes an untouched default as discovery settles.
- `testUserPickedTargetIsFollowedNotRederived` follows an explicit choice through a refresh.
- `testVerticalNavigationCommitsTheUserPickBeforeMovingSelection` records a choice before moving so an immediate refresh preserves it.
- `testDefaultDoesNotTrailAWindowThatSlidDownTheList` keeps the default at the expected position when a window moves down.
