import Cocoa
import XCTest

final class TilePoolTests: XCTestCase {
    // MARK: - A. Before the UI

    func testNoTileIsBuiltBeforeTheSwitcherUi() {
        for windowCount in [1, 2, 20, 35] {
            XCTAssertEqual(TilePool.tilesToAdd(poolSize: 0, windowCount: windowCount, uiIsBuilt: false), 0)
        }
    }

    // MARK: - B. The first pool

    func testFirstPoolHoldsTheMinimumWhenFewWindowsAreKnown() {
        XCTAssertEqual(TilePool.tilesToAdd(poolSize: 0, windowCount: 0, uiIsBuilt: true), TilePool.minimumSize)
        XCTAssertEqual(TilePool.tilesToAdd(poolSize: 0, windowCount: 2, uiIsBuilt: true), TilePool.minimumSize)
    }

    func testFirstPoolCoversWindowsDiscoveredBeforeIt() {
        XCTAssertEqual(TilePool.tilesToAdd(poolSize: 0, windowCount: 35, uiIsBuilt: true), 35)
    }

    // MARK: - C. Growth

    func testPoolGrowsOneTileForEachWindowPastIt() {
        XCTAssertEqual(TilePool.tilesToAdd(poolSize: 20, windowCount: 21, uiIsBuilt: true), 1)
    }

    func testPoolThatCoversTheListAddsNothing() {
        XCTAssertEqual(TilePool.tilesToAdd(poolSize: 20, windowCount: 20, uiIsBuilt: true), 0)
    }

    func testPoolNeverShrinks() {
        XCTAssertEqual(TilePool.tilesToAdd(poolSize: 40, windowCount: 3, uiIsBuilt: true), 0)
    }

    // MARK: - D. A replayed launch

    /// The screenshot's case: windows arrive while the permission check runs, then the UI is built, then
    /// more windows arrive. Each tile records whether the UI existed when it was built.
    func testReplayedLaunchBuildsEveryTileAfterTheUi() {
        var tilesBuiltWithUi = [Bool]()
        var windowCount = 0
        var uiIsBuilt = false
        func grow() {
            let count = TilePool.tilesToAdd(poolSize: tilesBuiltWithUi.count, windowCount: windowCount, uiIsBuilt: uiIsBuilt)
            tilesBuiltWithUi += Array(repeating: uiIsBuilt, count: count)
        }
        (1...2).forEach { _ in windowCount += 1; grow() }
        uiIsBuilt = true
        grow()
        (1...25).forEach { _ in windowCount += 1; grow() }
        XCTAssertFalse(tilesBuiltWithUi.contains(false))
        XCTAssertEqual(tilesBuiltWithUi.count, 27)
    }

    private final class Document: NSView {
        var installations = 0
        override var subviews: [NSView] {
            didSet { installations += 1 }
        }
    }

    func testFilteringDoesNotRebuildTheDocument() {
        let document = Document()
        let tiles = [NSView(), NSView()]
        let overlay = NSView()
        TilePool.install(tiles, in: document, below: overlay)
        for hidden in [true, false] {
            tiles[0].isHidden = hidden
            TilePool.install(tiles, in: document, below: overlay)
            XCTAssertEqual(document.subviews, tiles + [overlay])
            XCTAssertEqual(document.installations, 1)
        }
    }

    func testGrowthAndAppearanceResetKeepControlsAboveTiles() {
        let document = Document()
        let tiles = [NSView(), NSView()]
        let overlay = NSView()
        TilePool.install([tiles[0]], in: document, below: overlay)
        TilePool.install(tiles, in: document, below: overlay)
        XCTAssertEqual(document.subviews, tiles + [overlay])
        XCTAssertEqual(document.installations, 2)
        let replacement = Document()
        let newOverlay = NSView()
        TilePool.install(tiles, in: replacement, below: newOverlay)
        XCTAssertEqual(replacement.subviews, tiles + [newOverlay])
        XCTAssertEqual(document.subviews, [overlay])
    }
}
