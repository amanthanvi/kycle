# Appearance (window sizing) — Specs

> **Line coverage:** `AppearanceTestable.swift` 79% · _refreshed 2026-05-27 by `/coverage-explore`_

## Summary

Two pure sizing functions in `AppearanceTestable` decide how big the switcher's thumbnails are on a
given display, so the UI feels right from an 11" laptop to a 60" TV. The suite pins their output against
a table of **21 real device models** (laptops, monitors, ultrawides, TVs) with known pixel + physical
dimensions, so a tweak to the formula can't silently regress any class of screen.

- `comfortableWidth(physicalDimension)` → the fraction of the screen the switcher should occupy (smaller
  fraction on bigger/wider screens, separate expectations for horizontal vs vertical use).
- `goodValuesForThumbnailsWidthMinMax(ratio, rowCount)` → the (min, max) thumbnail width for a given
  screen aspect ratio and row count (3, 4, or 5 rows).

## Behavior & edge cases

- Driven entirely by a fixture table: each row is `(model, pixels, physical-mm, expected comfortable
  fractions, [(rowCount, expectedMin, expectedMax)])`. Both tests loop the table and assert with `0.01`
  tolerance, naming the failing model.
- Bigger physical screens get a smaller comfortable fraction (a 60" TV shouldn't show a half-screen
  switcher); ultrawides get distinct horizontal vs vertical fractions.

## Test scenarios

Mirrors `AppearanceTests.swift` 1:1.

- **testGoodValuesForThumbnailsWidthMinMax** — for every model × {3,4,5} rows, the computed (min, max) thumbnail width matches the fixture.
- **testComfortableWidth** — for every model, the comfortable width fraction matches for both horizontal and vertical screen use.
- **testComfortableWidthFallsBackToDefaultWhenPhysicalWidthIsNil** — when the screen's physical dimensions aren't reported, fall back to the 0.9 default rather than the 0.45 floor.
- **testGoodValuesForThumbnailsWidthMinMaxPortrait** — for aspectRatio < 1 (portrait usage), the (min, max) uses the portrait formula and stays within the [0.09, 0.30] clamps.

## Thumbnail placeholders

- **testThumbnailPlaceholderReservesKnownWindowGeometryWhileCaptureIsAvailable** — a newly discovered window reserves its final aspect ratio while its first capture is in flight, so replacing the app-icon placeholder does not resize the switcher.
- **testThumbnailPlaceholderUsesIconGeometryWithoutScreenRecording** — an icon-only tile stays square when no window capture can arrive.
- **testThumbnailPlaceholderUsesIconGeometryWithoutValidWindowSize** — unknown or invalid window geometry falls back to the app icon.

## Selection and hover rings

`TileHighlightStyle` decides how `TileUnderLayer` marks the selected and the hovered tile. Both rings are a
border drawn inside the tile's `highlightFrame`, so they never move a tile or resize the panel. Colours are
resolved once per summon against the panel's appearance (`Appearance.updateHighlight`): the ring is
`controlAccentColor`, the inner stroke `labelColor` at 35%. An accent with no hue (Graphite) is a mid grey
that nearly matches the light panel, so the ring and the Titles fill then take `labelColor` instead, the ring
at 60%.

On the clear glass App Icons uses on macOS 26 and later, `Appearance.titleHaloColor` is the colour opposite
to the theme's text (white for the light theme, black for the dark one), and `TileView` draws the title with
a halo in it: that glass is as bright as whatever is behind the panel, whatever the theme. Elsewhere it is
`nil` and the title has no halo. Not unit-tested: it needs the live glass.

| | Thumbnails, App Icons | Titles |
|---|---|---|
| Selected ring | 3pt accent | 2pt accent |
| Selected fill | none | 8% accent |
| Hovered ring | 1.5pt, 70% accent | 1pt, 70% accent |
| Hovered fill | none | none |
| Increase Contrast | every ring +1pt; the selection adds a 1pt inner stroke | same |

- **testSelectedTileHasRingWithoutFillExceptInTitles** — the selected tile gets a 3pt ring and no fill (2pt and an 8% fill in Titles).
- **testHoveredTileHasThinnerWeakerRingWithoutFill** — hover is a 1.5pt ring (1pt in Titles) at 70% of the accent, with no fill.
- **testIncreaseContrastWidensRingsAndAddsInnerStrokeToSelection** — Increase Contrast widens every ring by 1pt and adds a 1pt inner stroke to the selection only.
- **testOnlyAnAccentWithoutHueCountsAsGrey** — an accent whose red, green and blue are within 0.08 of each other counts as grey; a coloured accent does not, however pale or dark.
- **testSelectionNeverReachesPastTheCellPadding** — the selection ring plus its inner stroke is never wider than 5pt, the smallest inset any style leaves between a tile's edge and its content (`edgeInsetsSize`: 12 in Thumbnails, 7 in Titles, 5 or 6 in App Icons).
