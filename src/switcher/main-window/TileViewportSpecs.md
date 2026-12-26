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
and below. The width stays fixed. An empty viewport, as before layout, has no rows to
visit. AppKit can also ask for an area ahead of a responsive scroll through
`prepareContent(in:)`.

Title preparation, search drawing and thumbnail capture priority visit only the rows in the
requested area. Only titles that are on screen need to draw in the same turn as an edit.

## Test scenarios

- **testTileInViewIsNear** includes a fully visible tile.
- **testTileWithinTheMarginIsNear** prepares titles up to a quarter of a viewport above and below.
- **testTilePastTheMarginIsNotNear** excludes tiles just touching the outer margin.
- **testWidthIsNotGrown** keeps the margin vertical.
- `testDeepScrollVisitsOnlyRowsThatCanBeVisible` selects three rows near the end of 1,000, covers a shrinking document and finds none in an empty viewport.
- `testVisibleRowsAgreeWithCheckingEveryFrame` compares full and bounded scans with and without a margin.
- **testScrolledOffTilesUnderSearchOrOutsidePanelCannotBeHit** rejects points outside the visible document.
- **testHitRowIncludesOnlyVisiblePartAndAssignsGapToPrecedingTile** checks row boundaries and top padding.

The benchmark walk checks visible tiles, selection, hover, accessibility and scrolling
through search, model changes, style changes and dismissal.
