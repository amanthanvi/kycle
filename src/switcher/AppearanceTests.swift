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

    /// This is what every app keeps in memory, so a single size for both uses is what the two images replace.
    func testAppIconPixelsKeepTheTitleIconSmallAndThePlaceholderAsWideAsAThumbnail() {
        var pixels = AppIconPixels()
        pixels.cover(icon: 28, thumbnail: CGSize(width: 402, height: 221), scale: 2)
        XCTAssertEqual(pixels, AppIconPixels(icon: 56, placeholder: 442))
    }

    /// Another shortcut can use another style, and another screen another scale. Whichever comes first, neither may be upscaled.
    func testAppIconPixelsCoverEveryShortcutAndScreen() {
        let uses: [(CGFloat, CGSize?, CGFloat)] = [
            (28, CGSize(width: 402, height: 221), 2), (28, CGSize(width: 500, height: 300), 1), (150, nil, 2), (24, nil, 1)]
        for order in [uses, uses.reversed()] {
            var pixels = AppIconPixels()
            order.forEach { pixels.cover(icon: $0.0, thumbnail: $0.1, scale: $0.2) }
            XCTAssertEqual(pixels, AppIconPixels(icon: 300, placeholder: 442))
        }
    }

    func testAppIconPixelsNeedNoPlaceholderWithoutTheThumbnailsStyle() {
        var pixels = AppIconPixels()
        pixels.cover(icon: 30, thumbnail: nil, scale: 2)
        XCTAssertEqual(pixels, AppIconPixels(icon: 60, placeholder: 0))
    }

    /// The icon in place of a thumbnail takes the shape of its window, or grows to fill the space when that is unknown.
    func testPlaceholderIconIsNeverDrawnWiderThanItsImage() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<20_000 {
            let bounds = CGSize(width: CGFloat.random(in: 40...900, using: &random), height: CGFloat.random(in: 40...900, using: &random))
            let window = CGSize(width: CGFloat.random(in: 1...4000, using: &random), height: CGFloat.random(in: 1...4000, using: &random))
            let scale = CGFloat(Int.random(in: 1...2, using: &random))
            var pixels = AppIconPixels()
            pixels.cover(icon: 28, thumbnail: bounds, scale: scale)
            let layout = ThumbnailLayout(bounds: bounds)
            let image = CGSize(width: pixels.placeholder, height: pixels.placeholder)
            for drawn in [layout.fit(window), layout.fit(image, allowUpscaling: true)] {
                XCTAssertLessThanOrEqual(min(drawn.width, drawn.height) * scale, image.width, "\(bounds) \(window) @\(scale)")
            }
        }
    }

    /// A tile without a screenshot is laid out from its app's icon, so a smaller image must give the same tile.
    func testIconSizeDoesNotChangeTheLayoutOfAPlaceholder() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<20_000 {
            let layout = ThumbnailLayout(bounds: CGSize(width: CGFloat.random(in: 40...900, using: &random), height: CGFloat.random(in: 40...900, using: &random)))
            let old = CGSize(width: 857, height: 857), side = CGFloat(Int.random(in: 16...600, using: &random))
            XCTAssertEqual(layout.fit(CGSize(width: side, height: side), allowUpscaling: true), layout.fit(old, allowUpscaling: true))
        }
    }

    func testMissingAppIconsAreThoseWithoutAnImageOfTheRightWidth() {
        let pixels = AppIconPixels(icon: 56, placeholder: 442)
        XCTAssertEqual(pixels.missing(icon: nil, placeholder: nil, drawsPlaceholder: true), pixels)
        XCTAssertEqual(pixels.missing(icon: 56, placeholder: 442, drawsPlaceholder: true), AppIconPixels())
        XCTAssertEqual(pixels.missing(icon: 56, placeholder: nil, drawsPlaceholder: true), AppIconPixels(icon: 0, placeholder: 442))
        XCTAssertEqual(pixels.missing(icon: 56, placeholder: nil, drawsPlaceholder: false), AppIconPixels())
        // a display or a setting changed: both images are the wrong size
        XCTAssertEqual(pixels.missing(icon: 28, placeholder: 221, drawsPlaceholder: true), pixels)
        XCTAssertEqual(AppIconPixels().missing(icon: nil, placeholder: nil, drawsPlaceholder: true), AppIconPixels())
    }

    private let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
    private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// An icon converted for one display is slightly off on another, so differing screens leave icons as they are drawn.
    func testAppIconsAreConvertedOnlyToAColorSpaceAllScreensShare() throws {
        XCTAssertEqual(AppIconColors.shared(by: [p3]), p3)
        XCTAssertEqual(AppIconColors.shared(by: [sRGB, sRGB]), sRGB)
        XCTAssertNil(AppIconColors.shared(by: [p3, sRGB]))
        XCTAssertNil(AppIconColors.shared(by: [p3, nil]))
        XCTAssertNil(AppIconColors.shared(by: [nil]))
        XCTAssertNil(AppIconColors.shared(by: []))
        XCTAssertNil(AppIconColors.shared(by: [CGColorSpaceCreateDeviceGray()]), "icons cannot be drawn in it")
        // a display's space is read again at each change: the same profile must not count as a new one
        let profile = try XCTUnwrap(p3.copyICCData())
        XCTAssertEqual(CGColorSpace(iccData: profile), CGColorSpace(iccData: profile))
    }

    /// The reference is what CoreAnimation does with an icon in device RGB: it draws it in the display's color space.
    func testConvertedAppIconHasThePixelsTheDisplayShowed() throws {
        var random = SystemRandomNumberGenerator()
        for space in [p3, sRGB, CGColorSpace(name: CGColorSpace.adobeRGB1998)!] {
            for _ in 0..<20 {
                let icon = try randomIcon(64, &random), reference = try XCTUnwrap(AppIconColors.context(64, space))
                reference.draw(icon, in: CGRect(x: 0, y: 0, width: 64, height: 64))
                let converted = try XCTUnwrap(AppIconColors.converted(icon, to: space))
                XCTAssertEqual(converted.colorSpace, space)
                XCTAssertEqual(pixels(converted), pixels(try XCTUnwrap(reference.makeImage())))
            }
        }
    }

    func testMissingAppIconsIncludeThoseInAnotherColorSpace() throws {
        var random = SystemRandomNumberGenerator()
        let device = try randomIcon(56, &random), converted = try XCTUnwrap(AppIconColors.converted(device, to: p3))
        let plain = AppIconPixels(icon: 56), wide = AppIconPixels(icon: 56, colorSpace: p3)
        XCTAssertEqual(plain.width(device), 56)
        XCTAssertNil(plain.width(converted))
        XCTAssertEqual(wide.width(converted), 56)
        XCTAssertNil(wide.width(device))
        XCTAssertNil(AppIconPixels(icon: 56, colorSpace: sRGB).width(converted))
        XCTAssertNil(plain.width(nil))
        XCTAssertEqual(wide.missing(icon: wide.width(device), placeholder: nil, drawsPlaceholder: false), wide)
        XCTAssertEqual(wide.missing(icon: wide.width(converted), placeholder: nil, drawsPlaceholder: false), AppIconPixels())
    }

    private func randomIcon(_ width: Int, _ random: inout SystemRandomNumberGenerator) throws -> CGImage {
        let context = try XCTUnwrap(AppIconColors.context(width, CGColorSpaceCreateDeviceRGB()))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        for pixel in stride(from: 0, to: context.bytesPerRow * width, by: 4) {
            let alpha = [0, 255, UInt8.random(in: 0...255, using: &random)].randomElement(using: &random)!
            for channel in 0..<3 { bytes[pixel + channel] = UInt8.random(in: 0...alpha, using: &random) }
            bytes[pixel + 3] = alpha
        }
        return try XCTUnwrap(context.makeImage())
    }

    private func pixels(_ image: CGImage) -> [UInt8] {
        let data = image.dataProvider!.data! as Data
        return (0..<image.height).flatMap { data[$0 * image.bytesPerRow..<$0 * image.bytesPerRow + image.width * 4] }
    }

    func testAppIconRequestStartsOnceWhileItIsRendering() {
        let small = AppIconPixels(icon: 56, placeholder: 0), both = AppIconPixels(icon: 56, placeholder: 442)
        var request = AppIconRequest()
        XCTAssertFalse(request.start(AppIconPixels()))
        XCTAssertTrue(request.start(small))
        XCTAssertFalse(request.start(small))
        XCTAssertTrue(request.start(both))
        XCTAssertFalse(request.finish(small))
        XCTAssertTrue(request.finish(both))
        XCTAssertFalse(request.finish(both))
    }

    /// Docking can change the display scale and change it back before the icons are rendered.
    func testAppIconRenderedForASizeThatNoLongerAppliesIsDropped() {
        var request = AppIconRequest()
        XCTAssertTrue(request.start(AppIconPixels(icon: 28, placeholder: 0)))
        XCTAssertFalse(request.start(AppIconPixels()))
        XCTAssertFalse(request.finish(AppIconPixels(icon: 28, placeholder: 0)))
        XCTAssertTrue(request.start(AppIconPixels(icon: 28, colorSpace: p3)))
        XCTAssertTrue(request.start(AppIconPixels(icon: 28, colorSpace: sRGB)))
        XCTAssertFalse(request.finish(AppIconPixels(icon: 28, colorSpace: p3)))
        XCTAssertTrue(request.finish(AppIconPixels(icon: 28, colorSpace: sRGB)))
    }

    /// Sizes and color spaces change, windows gain and lose their screenshot, and renderings finish in any order. An app
    /// must end up with the images of the last size and color space.
    func testAppIconsSettleOnTheLastSizeWhateverFinishesFirst() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<5_000 {
            var request = AppIconRequest(), wanted = AppIconPixels(icon: 56, placeholder: 442), draws = true
            typealias Image = (width: Int, colorSpace: CGColorSpace?)
            var held: (icon: Image?, placeholder: Image?) = (nil, nil), rendering = [AppIconPixels]()
            func width(_ image: Image?) -> Int? { image.flatMap { $0.colorSpace == wanted.colorSpace ? $0.width : nil } }
            func fetch() {
                let missing = wanted.missing(icon: width(held.icon), placeholder: width(held.placeholder), drawsPlaceholder: draws)
                if request.start(missing) { rendering.append(missing) }
            }
            func finishOne() {
                let rendered = rendering.remove(at: Int.random(in: 0..<rendering.count, using: &random))
                guard request.finish(rendered) else { return }
                if rendered.icon > 0 { held.icon = (rendered.icon, rendered.colorSpace) }
                if rendered.placeholder > 0, draws { held.placeholder = (rendered.placeholder, rendered.colorSpace) }
            }
            fetch()
            for _ in 0..<Int.random(in: 1...12, using: &random) {
                switch Int.random(in: 0..<4, using: &random) {
                    case 0: wanted = [AppIconPixels(icon: 28, placeholder: 221), AppIconPixels(icon: 56, placeholder: 442), AppIconPixels(icon: 300, placeholder: 0)].randomElement(using: &random)!
                        wanted.colorSpace = [nil, p3, sRGB].randomElement(using: &random)!
                        fetch()
                    case 1: draws = true; fetch()
                    case 2: draws = false; held.placeholder = nil
                    default: if !rendering.isEmpty { finishOne() }
                }
            }
            fetch()
            while !rendering.isEmpty { finishOne() }
            XCTAssertEqual(width(held.icon), wanted.icon)
            if draws, wanted.placeholder > 0 { XCTAssertEqual(width(held.placeholder), wanted.placeholder) }
            if !draws { XCTAssertNil(held.placeholder) }
        }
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
