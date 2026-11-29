import Cocoa
import XCTest

final class SymbolImagesTests: XCTestCase {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    // MARK: - Licensing

    func testTheAppBundlesNoFontFile() throws {
        let resources = repository.appendingPathComponent("resources")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: resources, includingPropertiesForKeys: nil))
        let fonts = enumerator.compactMap { $0 as? URL }.filter { ["otf", "ttf", "ttc", "dfont"].contains($0.pathExtension.lowercased()) }
        XCTAssertEqual(fonts, [])
        let infoPlist = try String(contentsOf: repository.appendingPathComponent("Info.plist"), encoding: .utf8)
        XCTAssertFalse(infoPlist.contains("ATSApplicationFontsPath"))
    }

    // MARK: - Availability

    /// CoreGlyphs records the release that introduced each symbol name; every name the app looks up must
    /// predate macOS 12.0, the deployment target. Space numbers go up to 30 (`TileView`).
    func testEverySymbolExistsOnMacOS12() throws {
        let plist = URL(fileURLWithPath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist")
        guard let data = try? Data(contentsOf: plist) else { throw XCTSkip("CoreGlyphs' availability table isn't readable on this macOS") }
        let table = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let introducedIn = try XCTUnwrap(table["symbols"] as? [String: String])
        let releases = try XCTUnwrap(table["year_to_release"] as? [String: [String: String]])
        let names = Symbols.allCases.filter { MoonPhase($0) == nil }.map { $0.rawValue } + (0...30).map { "\($0).circle" }
        for name in names {
            XCTAssertNotNil(NSImage(systemSymbolName: name, accessibilityDescription: nil), name)
            let release = try XCTUnwrap(introducedIn[name], name)
            let macOS = try XCTUnwrap(releases[release]?["macOS"], name)
            XCTAssertTrue(macOS.compare("12.0", options: .numeric) != .orderedDescending, "\(name) needs macOS \(macOS)")
        }
    }

    // MARK: - Settings icons

    /// The image is the glyph's ink, so it keeps the size the settings layouts were built around (±1pt for
    /// the system's pixel fitting).
    func testFromSymbolCropsToTheGlyph() {
        let expected: [(Symbols, CGFloat, NSSize)] = [
            (.plus, 11, NSSize(width: 9, height: 9)), (.minus, 11, NSSize(width: 9, height: 1)),
            (.gearshape, 18, NSSize(width: 19, height: 19)), (.handRaised, 18, NSSize(width: 15, height: 20)),
            (.lightbulb, 28, NSSize(width: 19, height: 32)), (.laptopcomputer, 13, NSSize(width: 19, height: 11)),
        ]
        for (symbol, pointSize, size) in expected {
            let image = NSImage.fromSymbol(symbol, pointSize: pointSize)
            XCTAssertEqual(image.size.width, size.width, accuracy: 1, "\(symbol)")
            XCTAssertEqual(image.size.height, size.height, accuracy: 1, "\(symbol)")
            XCTAssertTrue(image.isTemplate, "\(symbol)")
        }
    }

    func testFromSymbolCentresTheGlyphInsideItsMargin() {
        for symbol in [Symbols.plus, .magnifyingglass, .sparkles, .moonWaningCrescent] {
            let bare = NSImage.fromSymbol(symbol, pointSize: 13)
            let image = NSImage.fromSymbol(symbol, pointSize: 13, margin: 1)
            XCTAssertEqual(image.size.width, bare.size.width + 2, "\(symbol)")
            let ink = image.inkBounds()
            XCTAssertEqual(ink.midX, image.size.width / 2, accuracy: 0.5, "\(symbol)")
            XCTAssertEqual(ink.midY, image.size.height / 2, accuracy: 0.5, "\(symbol)")
        }
    }

    func testRotatedSymbolPointsTheOtherWay() throws {
        let upright = try alpha(NSImage.fromSymbol(.arrowTriangleBranch, pointSize: 28))
        let rotated = try alpha(NSImage.fromSymbol(.arrowTriangleBranch, pointSize: 28, rotated180: true))
        XCTAssertGreaterThan(upright.top, upright.bottom)
        XCTAssertGreaterThan(rotated.bottom, rotated.top)
    }

    /// Small, medium and large read as a crescent, a half and a gibbous moon, the same in either theme.
    func testMoonPhasesFillMoreOfTheRingAsTheSizeGrows() throws {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            var images = [NSImage]()
            NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
                images = [Symbols.moonWaningCrescent, .moonLastQuarter, .moonWaningGibbous].map { $0.image(pointSize: 26) }
            }
            let phases = try images.map { try alpha($0) }
            XCTAssertLessThan(phases[0].total, phases[1].total)
            XCTAssertLessThan(phases[1].total, phases[2].total)
            phases.forEach { XCTAssertGreaterThan($0.left, $0.right) }
        }
    }

    // MARK: - Inline symbols

    /// Cells and glyph placement of a circled glyph typeset at each switcher size with a 0.85 line height
    /// multiple, which the status icons' layout was built around.
    func testInlineLayoutMatchesTypesetCircledGlyphs() {
        let expected: [(CGFloat, CGFloat, NSSize)] = [
            (13, 11, NSSize(width: 12.880, height: 11.05)), (14, 12, NSSize(width: 14.051, height: 11.9)), (16, 14, NSSize(width: 16.393, height: 13.6)),
        ]
        for (fontHeight, pointSize, cell) in expected {
            let layout = InlineSymbolLayout(fontHeight: fontHeight)
            XCTAssertEqual(layout.pointSize, pointSize)
            XCTAssertEqual(layout.cellSize.width, cell.width, accuracy: 0.002)
            XCTAssertEqual(layout.cellSize.height, cell.height, accuracy: 0.001)
            XCTAssertEqual(layout.glyphMidAboveBaseline, 0.3525 * pointSize, accuracy: 0.02)
        }
    }

    /// A flipped view (the switcher's status icons) and an unflipped one (Settings' info button) draw the
    /// glyph upright and in the same place.
    func testFlippedAndUnflippedContextsDrawTheSameGlyph() throws {
        let layout = InlineSymbolLayout(fontHeight: 16)
        let unflipped = try bitmap(flipped: false) { context in
            InlineSymbolCache.draw(Symbols.circledSlashSign.rawValue, layout: layout, tint: InlineSymbolCache.Tint(.black), cellOrigin: NSPoint(x: 2, y: 2), in: context)
        }
        let flipped = try bitmap(flipped: true) { context in
            InlineSymbolCache.draw(Symbols.circledSlashSign.rawValue, layout: layout, tint: InlineSymbolCache.Tint(.black), cellOrigin: NSPoint(x: 2, y: 20 - 2 - layout.cellSize.height), in: context)
        }
        XCTAssertEqual(unflipped, flipped)
        let ink = try alpha(rep: unflipped)
        XCTAssertGreaterThan(ink.total, 0)
    }

    func testInlineGlyphSitsOnTheCellsBaseline() throws {
        let layout = InlineSymbolLayout(fontHeight: 16)
        let rep = try bitmap(flipped: false) { context in
            InlineSymbolCache.draw(Symbols.circledPlusSign.rawValue, layout: layout, tint: InlineSymbolCache.Tint(.black), cellOrigin: NSPoint(x: 2, y: 2), in: context)
        }
        let ink = try alpha(rep: rep)
        XCTAssertEqual(ink.centroid.x, 2 + layout.cellSize.width / 2, accuracy: 0.5)
        XCTAssertEqual(ink.centroid.y, 2 + layout.baselineFromBottom + layout.glyphMidAboveBaseline, accuracy: 0.5)
    }

    // MARK: - Helpers

    private struct Alpha {
        var total = 0.0
        var left = 0.0
        var right = 0.0
        var top = 0.0
        var bottom = 0.0
        var centroid = NSPoint.zero
    }

    private func bitmap(flipped: Bool, _ draw: (NSGraphicsContext) -> Void) throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 160, bitsPerPixel: 32))
        rep.size = NSSize(width: 20, height: 20)
        let cg = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        if flipped {
            cg.translateBy(x: 0, y: 20)
            cg.scaleBy(x: 1, y: -1)
        }
        let context = NSGraphicsContext(cgContext: cg, flipped: flipped)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        draw(context)
        NSGraphicsContext.restoreGraphicsState()
        return Data(bytes: try XCTUnwrap(rep.bitmapData), count: 160 * 40)
    }

    private func alpha(_ image: NSImage) throws -> Alpha {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(image.size.width * 2), pixelsHigh: Int(image.size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        return try alpha(rep: Data(bytes: try XCTUnwrap(rep.bitmapData), count: rep.bytesPerRow * rep.pixelsHigh), width: rep.pixelsWide, bytesPerRow: rep.bytesPerRow, scale: 2)
    }

    /// Alpha totals per half (top half in bitmap rows, i.e. the top of the image) and the centroid in points
    /// from the bottom-left.
    private func alpha(rep data: Data, width: Int = 40, bytesPerRow: Int = 160, scale: CGFloat = 2) throws -> Alpha {
        let height = data.count / bytesPerRow
        var result = Alpha()
        var sumX = 0.0, sumY = 0.0
        for row in 0..<height {
            for x in 0..<width {
                let a = Double(data[row * bytesPerRow + x * 4 + 3])
                result.total += a
                if x < width / 2 { result.left += a } else if x >= width - width / 2 { result.right += a }
                if row < height / 2 { result.top += a } else if row >= height - height / 2 { result.bottom += a }
                sumX += a * (Double(x) + 0.5)
                sumY += a * (Double(height - row) - 0.5)
            }
        }
        guard result.total > 0 else { return result }
        result.centroid = NSPoint(x: sumX / result.total / Double(scale), y: sumY / result.total / Double(scale))
        return result
    }
}
