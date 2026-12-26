# TableGroupView — Specs

## Summary

`TableGroupView` draws a titled group of rows on the native grouped card, like System Settings.
These specs cover hiding rows, which the Controls section uses for the actions behind "More actions",
and naming a row's controls for VoiceOver.

## Behavior & edge cases

- `setRows(_:hidden:)` hides or shows rows together with the separator above each, so no stray line
  is left where a row was.
- The rows at either end of the visible ones get the card's rounded corners, so a row's hover
  highlight never pokes out of the card when the rows below it are hidden.

- A row's title is drawn by its own label, so every control in the row that has no title and no
  accessibility label of its own (a switch, a menu, a shortcut recorder) takes the row's title as its
  accessibility label. Buttons with a title, and controls labelled elsewhere, keep theirs.

## Test scenarios

Mirrors `TableGroupViewTests.swift` 1:1.

- **testHiddenRowsTakeTheirSeparatorWithThem** — a hidden row's separator hides; its neighbours' stay.
- **testLastVisibleRowGetsTheRoundedCorners** — with the last row hidden, the one above it is rounded at the bottom.
- **testShowingRowsAgainRestoresTheCorners** — shown again, the last row is rounded and the middle one square.
- **testRowControlsWithoutANameTakeTheRowTitle** — an unnamed switch reads as its row; a titled button keeps its title.
- **testARowTitleIsReadUnlessItIsSilenced** — VoiceOver reads a row's title, except one silenced because a control in the row says the same.
- **testRowControlsKeepALabelOfTheirOwn** — a control that already has a label keeps it.
