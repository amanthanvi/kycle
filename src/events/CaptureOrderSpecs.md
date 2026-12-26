# CaptureOrder — Specs

## Summary

Which window's fresh thumbnail is captured first when the switcher opens. macOS serves screenshots one at a time, about
30ms each with 46 windows open, so the last one lands about 1.4s after the first. Tiles show their previous thumbnail
meanwhile: the order changes how soon a tile is up to date, not how soon the switcher opens, nor how long all the captures
take.

- **`CaptureOrder.arrange`** decides the order: the selected window, the windows in view by distance from it, then the rest.
- **`CaptureWaitList`** keeps it while captures wait for a slot (`ActiveWindowCaptures`). Several threads prepare captures
  at once and some windows have to be discovered first, so captures reach the gate out of order.

## Test scenarios

Mirrors `CaptureOrderTests.swift` 1:1.

### A. Order of one summon

- **testSelectedFirstThenNearestInViewThenTheRestInListOrder** — selection first, then outwards from it, then what is out of view.
- **testDefaultPickIsFollowedByTheListOrder** — with the usual second tile selected: second, third, first, fourth and so on.
- **testDistanceCountsOnlyWindowsInView** — windows out of view between two tiles do not add distance.
- **testNoSelectionKeepsListOrder** — no selection, or one that is not in the list: windows in view in list order, then the rest.
- **testSelectionWithoutAWindowIdStillCentersTheOrder** — a selected windowless app cannot be captured, but its neighbours still go first.
- **testEmptyListAndNothingInView** — nothing to order, and nothing in view.
- **testRandomOrdersKeepEveryWindowOnceAndTheRules** — 5,000 random lists: the same windows come out, once each, and the rules hold.

### B. Captures waiting for a slot

- **testWaitingCapturesAreServedByPlaceWhateverTheirArrival** — arrival order does not matter.
- **testLateArrivalTakesTheEarlierPlaceItWasGiven** — a window discovered late goes ahead of later requests.
- **testEqualPlacesKeepArrivalOrder** — first in, first out at the same place.
- **testMovedWindowGoesNextAndKeepsTheOthersInOrder** — all of the window's captures move, in their own order.
- **testLatestMoveWinsAndALateArrivalDoesNotOvertakeIt** — the last window selected goes first.
- **testMovingAWindowThatIsNotWaitingChangesNothing** — it was already captured, or never asked for.
- **testRemoveAllLeavesNothingToServe** — quitting drops everything waiting.
- **testRandomArrivalsAreServedLikeASortedList** — 2,000 random sequences of arrivals, moves and served captures match a plain sorted list.
