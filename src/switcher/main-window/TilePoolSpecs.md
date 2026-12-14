# TilePool — Specs

## Summary

The switcher draws each window on a recycled tile from `TilesView.recycledViews`. Each tile
sets up thumbnail and icon shadows at construction. `TilesView.reset()` reapplies them when
appearance changes. Titles use the font of the layout that measured them.

`Appearance` starts with placeholder values (a 3pt font, red shadows) so a tile built too early is visible
rather than subtly wrong. Launch applies the real values right before it builds the switcher UI, but
windows start arriving earlier: the WindowServer tap is installed ahead of the permission gate, and the
gate resumes launch asynchronously, from a background timer. `TilePool` decides how many tiles to build so
that none is built in that gap.

## Behavior & edge cases

- **Nothing is built before the switcher UI.** Windows discovered during the permission check are added to
  the model with no tile. Building one then gave it red shadows and a title clipped to the height of a 3pt
  line, on as many tiles as windows arrived in the gap (two in the reported case, always the first tiles).
- **The first pool covers every window already known**, with at least `minimumSize` (20) tiles so the
  first windows opened after launch need no allocation.
- **After that, the pool grows to the window count and never shrinks.** Tiles past the list or
  filtered out by search release their window, thumbnail, icon and pending title. A closed
  window can then release its capture even if the switcher never opens again. Changing
  to a style without thumbnails releases the layer's copy of each capture.
- **Each window points back to its current tile.** A new capture or a close finds the
  right layer without searching the pool. If a window moves to an earlier tile during
  a sort, reusing its later tile must leave the new binding intact.
- **A closed window loses its controls immediately.** While the next layout is pending,
  its slot is empty and ignores pointer input. The tile becomes visible again when
  another window takes that slot.
- **Filtering leaves the view hierarchy alone.** Hidden slots keep their last geometry
  but release their window and images. They cannot receive keyboard focus, appear in
  the accessibility tree or accept clicks. Only the displayed rows are hit tested.
  Appending tiles or rebuilding the document installs the whole pool in index order
  with the window controls above it.

## Test scenarios

`TilePoolTests.swift`

### A. Before the UI
- **testNoTileIsBuiltBeforeTheSwitcherUi** — 1, 2, 20 or 35 windows known before the UI: no tile.

### B. The first pool
- **testFirstPoolHoldsTheMinimumWhenFewWindowsAreKnown** — 0 or 2 windows known: 20 tiles.
- **testFirstPoolCoversWindowsDiscoveredBeforeIt** — 35 windows known: 35 tiles.

### C. Growth
- **testPoolGrowsOneTileForEachWindowPastIt** — the 21st window adds one tile to a pool of 20.
- **testPoolThatCoversTheListAddsNothing** — 20 windows, 20 tiles: nothing added.
- **testPoolNeverShrinks** — 3 windows left in a pool of 40: nothing removed or added.

### D. A replayed launch
- **testReplayedLaunchBuildsEveryTileAfterTheUi** — 2 windows arrive during the permission check, the UI is
  built, 25 more arrive: 27 tiles, every one built after the UI.

### E. Document views
- **testFilteringDoesNotRebuildTheDocument** checks that hiding and restoring a tile leaves the hierarchy untouched.
- **testGrowthAndAppearanceResetKeepControlsAboveTiles** checks the stacking order after growth and after moving the tiles to a new document.

The benchmark walk checks visibility, accessibility and keyboard focus eligibility for unused slots.
