import XCTest

final class TileGridLayoutTests: XCTestCase {
    private let padding = CGFloat(5)
    private let tileHeight = CGFloat(100)

    private func layout(_ widths: [CGFloat], widthMax: CGFloat, tileHeight: CGFloat? = nil,
                        isLeftToRight: Bool = true, minimumWidth: CGFloat = 0) -> TileGridLayout.Result {
        TileGridLayout(tileHeight: tileHeight ?? self.tileHeight,
            widthMax: widthMax, padding: padding, isLeftToRight: isLeftToRight).arrange(widths, minimumWidth: minimumWidth)
    }

    // MARK: - A. One row

    func testTilesAdvanceByTheirOwnWidthPlusPadding() {
        let result = layout([40, 40], widthMax: 100)
        XCTAssertEqual(result.origins, [CGPoint(x: 5, y: 5), CGPoint(x: 50, y: 5)])
        XCTAssertEqual(result.rows, [0..<2])
        XCTAssertEqual(result.width, 95)
        XCTAssertEqual(result.height, 110)
    }

    func testEmptyGridStillReservesOneRow() {
        let result = layout([], widthMax: 100)
        XCTAssertEqual(result.origins, [])
        XCTAssertEqual(result.rows, [0..<0])
        XCTAssertEqual(result.width, 0)
        XCTAssertEqual(result.height, 110)
    }

    func testSingleTileFillsTheGridExactly() {
        let result = layout([90], widthMax: 100)
        XCTAssertEqual(result.rows, [0..<1])
        XCTAssertEqual(result.width, 100)
    }

    // MARK: - B. Wrapping

    func testATileThatWouldCrossTheEdgeStartsANewRow() {
        let result = layout([40, 40, 40], widthMax: 100)
        XCTAssertEqual(result.origins, [CGPoint(x: 5, y: 5), CGPoint(x: 50, y: 5), CGPoint(x: 28, y: 110)])
        XCTAssertEqual(result.rows, [0..<2, 2..<3])
        XCTAssertEqual(result.width, 95)
        XCTAssertEqual(result.height, 215)
    }

    func testEachRowIsOneTileHeightPlusPaddingBelowTheLast() {
        let result = layout([90, 90, 90, 90], widthMax: 100)
        XCTAssertEqual(result.origins.map { $0.y }, [5, 110, 215, 320])
        XCTAssertEqual(result.rows, [0..<1, 1..<2, 2..<3, 3..<4])
        XCTAssertEqual(result.height, 425)
    }

    func testSingleTileWiderThanTheGridDoesNotCreateABlankRow() {
        let result = layout([200], widthMax: 100)
        XCTAssertEqual(result.rows, [0..<1])
        XCTAssertEqual(result.origins, [CGPoint(x: 5, y: 5)])
        XCTAssertEqual(result.width, 100)
    }

    func testAWrappedTileCanSetTheWidestRow() {
        for ltr in [true, false] {
            let result = layout([20, 85], widthMax: 100, isLeftToRight: ltr)
            XCTAssertEqual(result.rows, [0..<1, 1..<2])
            XCTAssertEqual(result.width, 95)
            XCTAssertEqual(result.origins.last, CGPoint(x: 5, y: 110))
        }
    }

    // MARK: - C. Right to left

    func testRtlPlacesTilesFromTheRightEdge() {
        let result = layout([40, 40, 40], widthMax: 100, isLeftToRight: false)
        XCTAssertEqual(result.origins, [CGPoint(x: 50, y: 5), CGPoint(x: 5, y: 5), CGPoint(x: 27, y: 110)])
        XCTAssertEqual(result.rows, [0..<2, 2..<3])
        XCTAssertEqual(result.width, 95)
        XCTAssertEqual(result.height, 215)
    }

    func testRtlWrapsWhenTheLeadingEdgeWouldPassZero() {
        let result = layout([90], widthMax: 100, isLeftToRight: false)
        XCTAssertEqual(result.rows, [0..<1])
        XCTAssertEqual(result.origins, [CGPoint(x: 5, y: 5)])
    }

    func testShortRtlRowRemainsInsideTheShrunkenViewport() {
        let widths: [CGFloat] = [200, 200, 200]
        let result = layout(widths, widthMax: 1280, isLeftToRight: false)
        let frames = zip(result.origins, widths).map { CGRect(origin: $0, size: CGSize(width: $1, height: tileHeight)) }
        XCTAssertEqual(frames.map(\.minX), [415, 210, 5])
        XCTAssertTrue(frames.allSatisfy { $0.minX >= 0 && $0.maxX <= result.width })
    }

    func testRtlSearchMinimumWidthKeepsTheShortRowCenteredAndVisible() {
        let viewportWidth = CGFloat(320)
        let result = layout([40, 40], widthMax: 1280, isLeftToRight: false, minimumWidth: viewportWidth)
        let frames = result.origins.map { CGRect(origin: $0, size: CGSize(width: 40, height: tileHeight)) }
        XCTAssertEqual(frames.map(\.minX), [162, 117])
        XCTAssertTrue(frames.allSatisfy { $0.minX >= 0 && $0.maxX <= viewportWidth })
        XCTAssertEqual(frames[0].maxX, viewportWidth - frames[1].minX, accuracy: 1)
    }

    // MARK: - D. Tile size (the shape of #6010)

    /// A three-line title added two line heights (38pt at the medium appearance) to `labelHeight`, and
    /// `TileView.height` adds `labelHeight` straight into the tile. Every row below the first moved down by
    /// that much, for every window — which is what the report describes as the grid breaking.
    func testATallerTileMovesEveryRowDownByTheDifference() {
        let normal = layout([40, 40, 40], widthMax: 100)
        let inflated = layout([40, 40, 40], widthMax: 100, tileHeight: tileHeight + 38)
        XCTAssertEqual(inflated.origins[2].y - normal.origins[2].y, 38)
        XCTAssertEqual(inflated.height - normal.height, 76)
        XCTAssertEqual(inflated.rows, normal.rows)
    }

    func testANarrowerGridWrapsSooner() {
        let widths = [40, 40, 40] as [CGFloat]
        XCTAssertEqual(layout(widths, widthMax: 140).rows.count, 1)
        XCTAssertEqual(layout(widths, widthMax: 100).rows.count, 2)
        XCTAssertEqual(layout(widths, widthMax: 50).rows.count, 3)
    }

    func testWiderTilesFitFewerPerRow() {
        XCTAssertEqual(layout([20, 20, 20, 20], widthMax: 120).rows, [0..<4])
        XCTAssertEqual(layout([45, 45, 45, 45], widthMax: 120).rows, [0..<2, 2..<4])
    }

    // MARK: - E. Centering

    func testCenteringMovesOnlyShortRowsInTheWritingDirection() {
        for ltr in [true, false] {
            let grid = layout([40, 40, 40], widthMax: 95, isLeftToRight: ltr)
            XCTAssertEqual(grid.origins.map(\.x), ltr ? [5, 50, 28] : [50, 5, 27])
        }
    }

    func testEmptySearchWidthIsLimitedByTheScreen() {
        XCTAssertEqual(layout([], widthMax: 800, minimumWidth: 320).width, 320)
        XCTAssertEqual(layout([], widthMax: 220, minimumWidth: 320).width, 220)
    }

    func testAppIconTitlesGrowInwardAtPhysicalEdgesInEitherDirection() {
        for ltr in [true, false] {
            let left = TileGridLayout.RowEdges(column: ltr ? 0 : 2, columns: 3, isLeftToRight: ltr)
            let right = TileGridLayout.RowEdges(column: ltr ? 2 : 0, columns: 3, isLeftToRight: ltr)
            let center = TileGridLayout.RowEdges(column: 1, columns: 3, isLeftToRight: ltr)
            for (edges, expectedX) in [(left, 10), (right, -90), (center, -45)] {
                let frame = edges.labelBounds(tileWidth: 100, titleWidth: 240, viewportWidth: 320, padding: 5, inset: 10)
                XCTAssertEqual(frame.x, CGFloat(expectedX))
                XCTAssertEqual(frame.width, edges == center ? 190 : 180)
                let short = edges.labelBounds(tileWidth: 100, titleWidth: 34, viewportWidth: 320, padding: 5, inset: 10)
                XCTAssertEqual(short.x + short.width / 2, 50)
            }
        }
    }

    func testSingleIconTitleCanUseTheSearchFieldsWidthAfterReflow() {
        let only = TileGridLayout.RowEdges(column: 0, columns: 1, isLeftToRight: false)
        let frame = only.labelBounds(tileWidth: 100, titleWidth: 300, viewportWidth: 320, padding: 5, inset: 10)
        XCTAssertEqual(frame.x, -100)
        XCTAssertEqual(frame.width, 300)
        let narrow = only.labelBounds(tileWidth: 100, titleWidth: 300, viewportWidth: 100, padding: 5, inset: 10)
        XCTAssertEqual(narrow.x, 10)
        XCTAssertEqual(narrow.width, 80)
    }

    func testDryRunAgreesWithPlacementAndStopsMeasuringAfterOverflow() {
        for ltr in [true, false] {
            let widths: [CGFloat] = [40, 40, 50, 30, 60, 70, 25, 20, 90]
            let grid = TileGridLayout(tileHeight: tileHeight, widthMax: 100, padding: padding, isLeftToRight: ltr)
            XCTAssertEqual(grid.height(of: widths, stoppingAbove: .infinity), grid.arrange(widths).height)
            var measured = 0
            let lazyWidths = widths.lazy.map { width -> CGFloat in
                measured += 1
                return width
            }
            XCTAssertEqual(grid.height(of: lazyWidths, stoppingAbove: 110), 215)
            XCTAssertEqual(measured, 3)
        }
    }

    // MARK: - F. The auto size

    func testAutoTakesTheFirstSizeThatFits() {
        let heights: [String: CGFloat] = ["large": 200, "medium": 100, "small": 50]
        let picked = TileGridLayout.firstSizeThatFits(["large", "medium", "small"], heightMax: 300) { heights[$0]! }
        XCTAssertEqual(picked, "large")
    }

    func testAutoFallsThroughToTheNextSize() {
        let heights: [String: CGFloat] = ["large": 200, "medium": 100, "small": 50]
        var measured = [String]()
        let picked = TileGridLayout.firstSizeThatFits(["large", "medium", "small"], heightMax: 150) {
            measured.append($0)
            return heights[$0]!
        }
        XCTAssertEqual(picked, "medium")
        XCTAssertEqual(measured, ["large", "medium"])
    }

    func testAutoKeepsTheSmallestWhenNothingFits() {
        let heights: [String: CGFloat] = ["large": 200, "medium": 100, "small": 50]
        let picked = TileGridLayout.firstSizeThatFits(["large", "medium", "small"], heightMax: 10) { heights[$0]! }
        XCTAssertEqual(picked, "small")
    }

    /// In production the measurement applies the size to `Appearance` before laying the grid out, so the
    /// appearance is left on whatever was measured last. It must be the size that is returned.
    func testAutoMeasuresEachCandidateExactlyOnce() {
        var measured = [String]()
        let picked = TileGridLayout.firstSizeThatFits(["large", "medium", "small"], heightMax: 10) {
            measured.append($0)
            return 999
        }
        XCTAssertEqual(measured, ["large", "medium", "small"])
        XCTAssertEqual(picked, measured.last)
    }
}
