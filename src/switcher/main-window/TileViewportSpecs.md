# TileViewport — Specs

## Summary

`TileViewport.isNear` says whether a tile is near the scroll view's viewport. While a search is typed, a fill holds
back the title of a tile that is not near, and the tile gets it once it comes near (`TileView.holdTitle`).

The unit tests below check only that geometry. That a held-back title is set in time, so that every step shows and
announces to VoiceOver what a build that holds nothing back does, is checked by the walk (`ai/bench.sh walk`,
docs/benchmark.md): summoned, navigated, scrolled, searched, changed under, reset, left with titles held back, and
summoned again with another shortcut's settings. That titles are held back at all shows on no step; the timings measure
it.

## Behavior & edge cases

- **Near** means intersecting the visible rect grown by `margin` (a quarter) of its height above and below; the
  width is never grown, rows span the viewport.
- **A tile partly in view is near.**
- **A tile with no frame is never near**: a filtered-out window's tile is zero-sized and not displayed.
- **An empty visible rect has nothing near it**: the scroll view is not laid out yet.

## Test scenarios

`TileViewportTests.swift`

| Scenario | Spec |
|---|---|
| In view | A tile inside the visible rect is near |
| Partly in view | A tile overlapping an edge of the visible rect is near |
| Within the margin | A tile below the viewport by less than a quarter of its height is near; above, likewise |
| Past the margin | A tile further than a quarter of the viewport's height above or below is not near |
| Width not grown | A tile beside the visible rect, at the same height, is not near |
| Zero frame | A tile with a zero frame is not near, wherever the viewport is |
| Empty viewport | Nothing is near an empty visible rect |
