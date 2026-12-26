import XCTest

final class TileViewportTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 400, width: 1000, height: 800)

    private var nearby: TileViewport { TileViewport(visible, includingMargin: true) }

    func testTileInViewIsNear() {
        XCTAssertTrue(nearby.intersects(CGRect(x: 10, y: 500, width: 200, height: 150)))
    }

    func testTileWithinTheMarginIsNear() {
        XCTAssertTrue(nearby.intersects(CGRect(x: 10, y: 1390, width: 200, height: 150)))
        XCTAssertTrue(nearby.intersects(CGRect(x: 10, y: 60, width: 200, height: 150)))
    }

    func testTilePastTheMarginIsNotNear() {
        XCTAssertFalse(nearby.intersects(CGRect(x: 10, y: 1400, width: 200, height: 150)))
        XCTAssertFalse(nearby.intersects(CGRect(x: 10, y: 50, width: 200, height: 150)))
    }

    func testWidthIsNotGrown() {
        XCTAssertFalse(nearby.intersects(CGRect(x: 1001, y: 500, width: 200, height: 150)))
    }

    func testDeepScrollVisitsOnlyRowsThatCanBeVisible() {
        let viewport = TileViewport(CGRect(x: 0, y: 98001, width: 800, height: 300))
        let first = CGRect(x: 1, y: 1, width: 100, height: 99)
        XCTAssertEqual(viewport.candidateRows(firstTile: first, spacing: 1, count: 1000), 980..<983)
        XCTAssertEqual(viewport.candidateRows(firstTile: first, spacing: 1, count: 981), 980..<981)
        XCTAssertTrue(viewport.candidateRows(firstTile: first, spacing: 1, count: 20).isEmpty)
        let empty = TileViewport(CGRect(x: 0, y: 98001, width: 0, height: 300))
        XCTAssertTrue(empty.candidateRows(firstTile: first, spacing: 1, count: 1000).isEmpty)
    }

    func testAnEmptyTileOrSubPointStrideCannotBeVisitedOrHit() {
        let viewport = TileViewport(CGRect(x: 0, y: 0, width: 500, height: 500))
        let point = CGPoint(x: 10, y: 10)
        XCTAssertFalse(viewport.intersects(CGRect(origin: point, size: .zero)))
        for first in [CGRect.zero, CGRect(x: 0, y: 0, width: 100, height: 0.5)] {
            XCTAssertTrue(viewport.candidateRows(firstTile: first, spacing: 0, count: 5).isEmpty)
            XCTAssertNil(viewport.hitRow(at: point, firstTile: first, spacing: 0))
        }
    }

    func testVisibleRowsAgreeWithCheckingEveryFrame() {
        let tiles = (0..<45).map { CGRect(x: 4, y: 1 + 33 * $0, width: 280, height: 32) }
        for offset in stride(from: -400, through: 1600, by: 7) {
            let rect = CGRect(x: 0, y: offset, width: 500, height: 300)
            for viewport in [TileViewport(rect), TileViewport(rect, includingMargin: true)] {
                let rows = viewport.candidateRows(firstTile: tiles[0], spacing: 1, count: tiles.count)
                XCTAssertEqual(tiles[rows].filter(viewport.intersects), tiles.filter(viewport.intersects))
            }
        }
    }

    func testScrolledOffTilesUnderSearchOrOutsidePanelCannotBeHit() {
        let first = CGRect(x: 1, y: 1, width: 200, height: 99)
        for point in [CGPoint(x: 100, y: 375), CGPoint(x: 100, y: 1200), CGPoint(x: -1, y: 415)] {
            XCTAssertNil(TileViewport(visible).hitRow(at: point, firstTile: first, spacing: 1))
        }
    }

    func testHitRowIncludesOnlyVisiblePartAndAssignsGapToPrecedingTile() {
        let first = CGRect(x: 1, y: 1, width: 200, height: 99)
        for (y, row) in [(400, 3), (401, 4), (1199, 11)] {
            let point = CGPoint(x: 10, y: y)
            XCTAssertEqual(TileViewport(visible).hitRow(at: point, firstTile: first, spacing: 1), row)
        }
        let top = CGRect(x: 0, y: 0, width: 400, height: 200)
        XCTAssertNil(TileViewport(top).hitRow(at: .zero, firstTile: first, spacing: 1))
    }
}
