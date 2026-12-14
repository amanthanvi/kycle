import XCTest

final class AppearanceTests: XCTestCase {
    // TODO add 6, 7, 8 rowsCount and reuse vertical screens data from bellow
    func testGoodValuesForThumbnailsWidthMinMax() throws {
        var actual: (CGFloat, CGFloat)
        for (model, (pixelWidth, pixelHeight), _, (expectedHorizontal, _), expectedArray) in screens {
            for (rowCount, expectedMin, expectedMax) in expectedArray {
                actual = AppearanceTestable.goodValuesForThumbnailsWidthMinMax((pixelWidth * expectedHorizontal) / (pixelHeight * 0.8), CGFloat(rowCount))
                XCTAssertEqual(actual.0, expectedMin, accuracy: 0.01, model)
                XCTAssertEqual(actual.1, expectedMax, accuracy: 0.01, model)
            }
        }
    }


    func testComfortableWidth() throws {
        var actual: Double
        for (model, _, (physicalWidth, physicalHeight), (expectedHorizontal, expectedVertical), _) in screens {
            // screen used horizontally
            actual = AppearanceTestable.comfortableWidth(physicalWidth)
            XCTAssertEqual(actual, expectedHorizontal, accuracy: 0.01, model)
            // screen used vertically
            actual = AppearanceTestable.comfortableWidth(physicalHeight)
            XCTAssertEqual(actual, expectedVertical, accuracy: 0.01, model)
        }

    }

    /// Screens that don't report their physical dimensions (`physicalWidth == nil`) get the 0.9
    /// default — the same clamp Windows 11 uses. Without this, ultrawides would fall to 0.45 just
    /// because we lack the data, which is worse than picking a sane default.
    func testComfortableWidthFallsBackToDefaultWhenPhysicalWidthIsNil() throws {
        XCTAssertEqual(AppearanceTestable.comfortableWidth(nil), 0.9)
    }

    /// Portrait-oriented usage (aspectRatio < 1) takes the second formula branch with different
    /// constants. The fixture above is horizontal-only; this pins the portrait path.
    func testGoodValuesForThumbnailsWidthMinMaxPortrait() throws {
        // aspectRatio = 0.5, rowsCount = 4 → minRatio = 1.3/4 = 0.325, maxRatio = 2.1/4 = 0.525
        // Then clamp: lo = max(0.09, 0.325) = 0.325, hi = min(0.30, 0.525) = 0.30
        let (lo, hi) = AppearanceTestable.goodValuesForThumbnailsWidthMinMax(0.5, 4)
        XCTAssertEqual(lo, 0.325, accuracy: 0.001)
        XCTAssertEqual(hi, 0.30, accuracy: 0.001)
        // smaller portrait ratio with more rows → both fall into the clamp zone
        let (lo2, hi2) = AppearanceTestable.goodValuesForThumbnailsWidthMinMax(0.5, 16)
        XCTAssertEqual(lo2, max(0.09, 1.3 / 16), accuracy: 0.001)
        XCTAssertEqual(hi2, min(0.30, 2.1 / 16), accuracy: 0.001)
    }

    /// The selected tile gets a ring and no fill, so its thumbnail is not tinted; Titles keeps an 8% fill.
    func testSelectedTileHasRingWithoutFillExceptInTitles() {
        XCTAssertEqual(TileHighlightStyle.of(isTitles: false, isSelected: true, increaseContrast: false),
            TileHighlightStyle(ringWidth: 3, ringAlpha: 1, fillAlpha: 0, innerStrokeWidth: 0))
        XCTAssertEqual(TileHighlightStyle.of(isTitles: true, isSelected: true, increaseContrast: false),
            TileHighlightStyle(ringWidth: 2, ringAlpha: 1, fillAlpha: 0.08, innerStrokeWidth: 0))
    }

    /// Hover is a thinner ring at 70% of the accent, with no fill in any style.
    func testHoveredTileHasThinnerWeakerRingWithoutFill() {
        XCTAssertEqual(TileHighlightStyle.of(isTitles: false, isSelected: false, increaseContrast: false),
            TileHighlightStyle(ringWidth: 1.5, ringAlpha: 0.7, fillAlpha: 0, innerStrokeWidth: 0))
        XCTAssertEqual(TileHighlightStyle.of(isTitles: true, isSelected: false, increaseContrast: false),
            TileHighlightStyle(ringWidth: 1, ringAlpha: 0.7, fillAlpha: 0, innerStrokeWidth: 0))
    }

    /// Increase Contrast widens every ring by 1pt and adds a 1pt inner stroke to the selection only.
    func testIncreaseContrastWidensRingsAndAddsInnerStrokeToSelection() {
        XCTAssertEqual(TileHighlightStyle.of(isTitles: false, isSelected: true, increaseContrast: true),
            TileHighlightStyle(ringWidth: 4, ringAlpha: 1, fillAlpha: 0, innerStrokeWidth: 1))
        XCTAssertEqual(TileHighlightStyle.of(isTitles: true, isSelected: true, increaseContrast: true),
            TileHighlightStyle(ringWidth: 3, ringAlpha: 1, fillAlpha: 0.08, innerStrokeWidth: 1))
        XCTAssertEqual(TileHighlightStyle.of(isTitles: false, isSelected: false, increaseContrast: true),
            TileHighlightStyle(ringWidth: 2.5, ringAlpha: 0.7, fillAlpha: 0, innerStrokeWidth: 0))
    }

    /// An accent with no hue (Graphite) counts as grey, so the ring takes the text colour; a coloured accent
    /// does not, however pale or dark.
    func testOnlyAnAccentWithoutHueCountsAsGrey() {
        XCTAssertTrue(TileHighlightStyle.isGrey(red: 0.55, green: 0.55, blue: 0.55))
        XCTAssertTrue(TileHighlightStyle.isGrey(red: 0.60, green: 0.60, blue: 0.62))
        XCTAssertFalse(TileHighlightStyle.isGrey(red: 0.0, green: 0.48, blue: 1.0))
        XCTAssertFalse(TileHighlightStyle.isGrey(red: 1.0, green: 0.8, blue: 0.0))
        XCTAssertFalse(TileHighlightStyle.isGrey(red: 0.65, green: 0.5, blue: 0.35))
    }

    /// The selection ring plus its inner stroke is never wider than 5pt, the smallest inset any style leaves
    /// between a tile's edge and its content (`Appearance.edgeInsetsSize`: App Icons before macOS 26), so the
    /// ring never covers a picture.
    func testSelectionNeverReachesPastTheCellPadding() {
        for isTitles in [false, true] {
            for increaseContrast in [false, true] {
                let style = TileHighlightStyle.of(isTitles: isTitles, isSelected: true, increaseContrast: increaseContrast)
                XCTAssertLessThanOrEqual(style.ringWidth + style.innerStrokeWidth, 5)
            }
        }
    }

    func testThumbnailFitsInsideBothDimensions() {
        let layout = ThumbnailLayout(bounds: CGSize(width: 200, height: 120))
        XCTAssertEqual(layout.fit(CGSize(width: 1200, height: 600)), CGSize(width: 200, height: 100))
        XCTAssertEqual(layout.fit(CGSize(width: 600, height: 1200)), CGSize(width: 60, height: 120))
        XCTAssertEqual(layout.fit(CGSize(width: 200, height: 50)), CGSize(width: 200, height: 50))
        XCTAssertEqual(layout.fit(CGSize(width: 24, height: 18)), CGSize(width: 24, height: 18))
        XCTAssertEqual(layout.fit(nil), .zero)
        XCTAssertEqual(layout.fit(.zero), .zero)
    }

    func testIconPlaceholderCanEnlargeWithoutOverflowingANarrowTile() {
        let layout = ThumbnailLayout(bounds: CGSize(width: 90, height: 120))
        let icon = CGSize(width: 32, height: 32)
        XCTAssertEqual(layout.fit(icon, allowUpscaling: true), CGSize(width: 90, height: 90))
    }

    func testThumbnailPlaceholderReservesKnownWindowGeometryWhileCaptureIsAvailable() {
        XCTAssertTrue(ThumbnailLayout.reservesWindowGeometry(
            CGSize(width: 1200, height: 800), screenRecordingGranted: true))
    }

    func testThumbnailPlaceholderUsesIconGeometryWithoutScreenRecording() {
        XCTAssertFalse(ThumbnailLayout.reservesWindowGeometry(
            CGSize(width: 1200, height: 800), screenRecordingGranted: false))
    }

    func testThumbnailPlaceholderUsesIconGeometryWithoutValidWindowSize() {
        XCTAssertFalse(ThumbnailLayout.reservesWindowGeometry(nil, screenRecordingGranted: true))
        XCTAssertFalse(ThumbnailLayout.reservesWindowGeometry(.zero, screenRecordingGranted: true))
    }

    private let screens: [(String, (CGFloat, CGFloat), (CGFloat, CGFloat), (CGFloat, CGFloat), [(Int, CGFloat, CGFloat)])] = [
        // screen model, (widthInPixels, heightInPixels), (physicalWidthInMM, physicalHeightInMM), (expectedWidthForHorizontal, expectedWidthForVertical), (rowCount, expectedMinWidth, expectedMaxWidth)
        ("11\" Laptop: MacBook Air 11\": HD", (1366, 768), (255.7, 178.6), (0.90, 0.90), [(3, 0.12, 0.25), (4, 0.09, 0.19), (5, 0.09, 0.15)]),
        ("13\" Laptop: MacBook Air 13\": WXGA+", (1440, 900), (304.1, 197.8), (0.90, 0.90), [(3, 0.13, 0.28), (4, 0.10, 0.21), (5, 0.09, 0.17)]),
        ("14\" Laptop: MacBook Pro 14\": 3K", (3024, 1964), (311.0, 221.1), (0.90, 0.90), [(3, 0.13, 0.29), (4, 0.10, 0.22), (5, 0.09, 0.17)]),
        ("15\" Laptop: MacBook Pro 15\": QXGA", (2880, 1800), (344.4, 233.0), (0.90, 0.90), [(3, 0.13, 0.28), (4, 0.10, 0.21), (5, 0.09, 0.17)]),
        ("16\" Laptop: MacBook Pro 16\": 3.5K", (3456, 2234), (358.4, 245.9), (0.90, 0.90), [(3, 0.13, 0.29), (4, 0.10, 0.22), (5, 0.09, 0.17)]),
        ("19\" Monitor: Apple Studio Display 19\": HD", (1440, 900), (403.0, 236.0), (0.90, 0.90), [(3, 0.13, 0.28), (4, 0.10, 0.21), (5, 0.09, 0.17)]),
        ("20\" Monitor: Apple Cinema Display 20\": WSXGA+", (1680, 1050), (440.0, 268.0), (0.90, 0.90), [(3, 0.13, 0.28), (4, 0.10, 0.21), (5, 0.09, 0.17)]),
        ("21\" Monitor: LG 21:9 UltraWide: UWHD", (2560, 1080), (470.0, 290.0), (0.90, 0.90), [(3, 0.09, 0.19), (4, 0.09, 0.14), (5, 0.09, 0.11)]),
        ("22\" Monitor: ASUS 22\" Full HD: Full HD", (1920, 1080), (485.0, 290.0), (0.90, 0.90), [(3, 0.12, 0.25), (4, 0.09, 0.19), (5, 0.09, 0.15)]),
        ("24\" Monitor: Dell P2419H: Full HD", (1920, 1080), (531.3, 298.6), (0.90, 0.90), [(3, 0.12, 0.25), (4, 0.09, 0.19), (5, 0.09, 0.15)]),
        ("27\" Monitor: LG 27UK850-W: 4K", (3840, 2160), (596.8, 336.4), (0.90, 0.90), [(3, 0.12, 0.25), (4, 0.09, 0.19), (5, 0.09, 0.15)]),
        ("30\" Monitor: BenQ PD3200U: 4K", (3840, 2160), (657.5, 376.3), (0.90, 0.90), [(3, 0.12, 0.25), (4, 0.09, 0.19), (5, 0.09, 0.15)]),
        ("32\" Monitor: BenQ EW3270U: 4K", (3840, 2160), (711.5, 398.9), (0.84, 0.90), [(3, 0.12, 0.27), (4, 0.09, 0.20), (5, 0.09, 0.16)]),
        ("34\" UltraWide Monitor: LG 34UC79G-B: UWHD", (2560, 1080), (798.5, 336.5), (0.75, 0.90), [(3, 0.10, 0.22), (4, 0.09, 0.17), (5, 0.09, 0.14)]),
        ("34\" UltraWide Monitor: LG 34WN80C-B: UWQHD", (3440, 1440), (799.8, 334.8), (0.75, 0.90), [(3, 0.10, 0.22), (4, 0.09, 0.17), (5, 0.09, 0.13)]),
        ("32\" TV: Samsung UE32T5300: Full HD", (1920, 1080), (715.0, 406.0), (0.83, 0.90), [(3, 0.13, 0.27), (4, 0.09, 0.20), (5, 0.09, 0.16)]),
        ("40\" TV: Samsung Q60B: 4K", (3840, 2160), (889.0, 510.0), (0.67, 0.90), [(3, 0.16, 0.30), (4, 0.12, 0.25), (5, 0.09, 0.20)]),
        ("43\" TV: LG 43UN7300: 4K", (3840, 2160), (956.0, 551.0), (0.62, 0.90), [(3, 0.17, 0.30), (4, 0.13, 0.27), (5, 0.10, 0.22)]),
        ("50\" TV: Samsung TU8000: 4K", (3840, 2160), (1110.0, 630.0), (0.54, 0.90), [(3, 0.19, 0.30), (4, 0.15, 0.30), (5, 0.12, 0.25)]),
        ("55\" TV: LG OLED55CXPUA: 4K", (3840, 2160), (1210.0, 715.0), (0.49, 0.83), [(3, 0.21, 0.30), (4, 0.16, 0.30), (5, 0.13, 0.28)]),
        ("60\" TV: Vizio 60-inch 4K: 4K", (3840, 2160), (1320.0, 750.0), (0.45, 0.80), [(3, 0.23, 0.30), (4, 0.17, 0.30), (5, 0.14, 0.30)]),
    ]
}
