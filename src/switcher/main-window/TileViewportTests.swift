import XCTest

/// Pins which tiles count as near the scroll view's viewport.
final class TileViewportTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 400, width: 1000, height: 800)

    func testTileInViewIsNear() {
        XCTAssertTrue(TileViewport.isNear(CGRect(x: 10, y: 500, width: 200, height: 150), visible: visible))
    }

    func testTilePartlyInViewIsNear() {
        XCTAssertTrue(TileViewport.isNear(CGRect(x: 10, y: 1150, width: 200, height: 150), visible: visible))
        XCTAssertTrue(TileViewport.isNear(CGRect(x: 10, y: 300, width: 200, height: 150), visible: visible))
    }

    func testTileWithinTheMarginIsNear() {
        XCTAssertTrue(TileViewport.isNear(CGRect(x: 10, y: 1390, width: 200, height: 150), visible: visible))
        XCTAssertTrue(TileViewport.isNear(CGRect(x: 10, y: 60, width: 200, height: 150), visible: visible))
    }

    func testTilePastTheMarginIsNotNear() {
        XCTAssertFalse(TileViewport.isNear(CGRect(x: 10, y: 1400, width: 200, height: 150), visible: visible))
        XCTAssertFalse(TileViewport.isNear(CGRect(x: 10, y: 50, width: 200, height: 150), visible: visible))
    }

    func testWidthIsNotGrown() {
        XCTAssertFalse(TileViewport.isNear(CGRect(x: 1001, y: 500, width: 200, height: 150), visible: visible))
    }

    func testZeroFrameIsNeverNear() {
        XCTAssertFalse(TileViewport.isNear(.zero, visible: CGRect(x: 0, y: 0, width: 1000, height: 800)))
        XCTAssertFalse(TileViewport.isNear(.zero, visible: visible))
    }

    func testNothingIsNearAnEmptyViewport() {
        XCTAssertFalse(TileViewport.isNear(CGRect(x: 0, y: 0, width: 200, height: 150), visible: .zero))
    }
}
