# TableGroupView — Specs

## Summary

`TableGroupView` draws a titled group of rows on the native grouped card, like System Settings.
These specs cover hiding rows, which the Controls section uses for the actions behind "More actions".

## Behavior & edge cases

- `setRows(_:hidden:)` hides or shows rows together with the separator above each, so no stray line
  is left where a row was.
- The rows at either end of the visible ones get the card's rounded corners, so a row's hover
  highlight never pokes out of the card when the rows below it are hidden.

## Test scenarios

Mirrors `TableGroupViewTests.swift` 1:1.

- **testHiddenRowsTakeTheirSeparatorWithThem** — a hidden row's separator hides; its neighbours' stay.
- **testLastVisibleRowGetsTheRoundedCorners** — with the last row hidden, the one above it is rounded at the bottom.
- **testShowingRowsAgainRestoresTheCorners** — shown again, the last row is rounded and the middle one square.
