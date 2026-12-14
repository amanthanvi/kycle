# Titles near the viewport

Thumbnails and Titles prepare each label when it enters the visible area or its margin.
A tile keeps the full title and search spans from its last layout until then. App Icons
prepares only the title that selection or hover reveals. Every tile supplies the full
accessibility label at layout time regardless of its visibility.

When the panel becomes key, accessibility focus follows the selected window. Hover
temporarily takes focus, and clearing hover returns it to the selection. Resolve the
window again after a burst of changes so a recycled tile cannot take focus for a
different window. While editing, the search field keeps the caret.

Hover, click and drag can reach only the part of a tile inside the scroll view. In
particular, a row scrolled behind the search field cannot receive a click through
the field. The uniform row height locates the target row directly. The gap below a
tile belongs to that tile, as does the gap after it in the writing direction.

The title margin expands the visible rectangle by one quarter of its height above
and below. The width stays fixed. An empty viewport or a tile with no frame cannot
intersect it. AppKit can also ask for an area ahead of a responsive scroll through
`prepareContent(in:)`.

The uniform row height bounds the work for title preparation, drawing search results
and prioritizing thumbnail captures. Start at the row containing the top edge and stop
after the row containing the bottom edge. Check the frames in those rows against the
requested area. Only titles that are on screen need to draw in the same turn as an edit.

## Test scenarios

- **testTileInViewIsNear** includes a fully visible tile.
- **testTilePartlyInViewIsNear** includes either clipped edge.
- **testTileWithinTheMarginIsNear** prepares titles up to a quarter of a viewport above and below.
- **testTilePastTheMarginIsNotNear** excludes tiles just touching the outer margin.
- **testWidthIsNotGrown** keeps the margin vertical.
- **testZeroFrameIsNeverNear** excludes an unassigned tile even at the origin.
- **testNothingIsNearAnEmptyViewport** skips drawing before layout.
- `testDeepScrollVisitsOnlyRowsThatCanBeVisible` selects three rows near the end of 1,000 and covers a shrinking document.
- `testVisibleRowsAgreeWithCheckingEveryFrame` compares full and bounded scans with and without a margin.
- **testScrolledOffTilesUnderSearchOrOutsidePanelCannotBeHit** rejects points outside the visible document.
- **testHitRowIncludesOnlyVisiblePartAndAssignsGapToPrecedingTile** checks row boundaries, top padding and an empty frame.

The benchmark walk checks visible tiles, selection, hover, accessibility and scrolling
through search, model changes, style changes and dismissal.
