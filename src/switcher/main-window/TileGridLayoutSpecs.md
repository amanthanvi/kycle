# Switcher grid

Every displayed tile has the same height. Thumbnails can have different widths.
`TileGridLayout` places the filtered list once, after the switcher has chosen a size.
The result gives AppKit the final origins and the contiguous range of tiles in each row.

## Placement

- Coordinates start at the top. Place tiles from the left in a left-to-right interface
  and from the right in a right-to-left interface. Leave one gap at each edge, between
  tiles and between rows.
- Start a new row when the next tile and its trailing gap would cross the available width.
  Round down projected positions. Always place at least one tile on a nonempty row,
  even when the first tile is wider than the screen allows.
- The widest row sets the content width. A single wide tile on a later row counts too.
  Center each row in the final viewport, rounding half points away from zero. In RTL,
  translate the right edge to the reduced panel width before centering.
- A search or an empty list reserves at least 320 points, up to the available width.
  The grid always returns at least one row. For an empty list, the panel reserves two
  lines of text or 40 points in height, whichever is taller.
- App Icons shows the title of the hovered or selected tile. Interior titles can grow
  into the space on both sides. Edge titles grow inward. The lone tile in a row can use
  the width of the viewport, including space reserved for the search field.

## Automatic sizing

Try large, medium and small in that order. Trial placements use the same cursor and
row height as final placement. Stop measuring as soon as a row exceeds the available
height. If neither large nor medium fits, use small without another trial. Apply the
chosen font and icon metrics before filling the tiles.

## Test scenarios

### One row

- **testTilesAdvanceByTheirOwnWidthPlusPadding** places two 40-point tiles at x = 5 and 50.
- **testEmptyGridStillReservesOneRow** returns an empty range with a positive height.
- **testSingleTileFillsTheGridExactly** fits a 90-point tile in 100 points including padding.

### Wrapping

- **testATileThatWouldCrossTheEdgeStartsANewRow** wraps the third tile and centers it.
- **testEachRowIsOneTileHeightPlusPaddingBelowTheLast** checks four single-tile rows.
- **testSingleTileWiderThanTheGridDoesNotCreateABlankRow** keeps the first origin at the top padding.
- **testAWrappedTileCanSetTheWidestRow** lets a later row determine the width in both directions.

### Right to left

- **testRtlPlacesTilesFromTheRightEdge** reverses the first row and centers the last tile.
- **testRtlWrapsWhenTheLeadingEdgeWouldPassZero** keeps a tile that fits exactly at the left boundary.
- **testShortRtlRowRemainsInsideTheShrunkenViewport** fits three tiles into a panel narrower than the screen.
- **testRtlSearchMinimumWidthKeepsTheShortRowCenteredAndVisible** reserves 320 points for the field.

### Tile size (#6010)

- **testATallerTileMovesEveryRowDownByTheDifference** checks how a 38-point height change affects two rows.
- **testANarrowerGridWrapsSooner** fits the same tiles into one, two or three rows.
- **testWiderTilesFitFewerPerRow** holds the viewport fixed and changes tile widths.

### Centering and titles

- **testCenteringMovesOnlyShortRowsInTheWritingDirection** checks rounding at half a point.
- **testEmptySearchWidthIsLimitedByTheScreen** caps the search minimum on a small screen.
- **testAppIconTitlesGrowInwardAtPhysicalEdgesInEitherDirection** fits a long label and centers a short one.
- **testSingleIconTitleCanUseTheSearchFieldsWidthAfterReflow** fits a long title below a lone icon.

### Automatic sizing

- **testDryRunAgreesWithPlacementAndStopsMeasuringAfterOverflow** stops after the first tile on the overflowing row.
- **testAutoTakesTheFirstSizeThatFits** keeps large when every size fits.
- **testAutoFallsThroughToTheNextSize** stops at medium when large overflows.
- **testAutoKeepsTheSmallestWhenNothingFits** returns small when scrolling is unavoidable.
- **testAutoMeasuresEachCandidateExactlyOnce** leaves the appearance set to the last size measured.
