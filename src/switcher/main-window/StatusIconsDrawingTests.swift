import Cocoa
import XCTest

final class StatusIconsDrawingTests: XCTestCase {
    private let drawn = StatusIconsDrawing(symbols: ["2.circle", "minus.circle"], size: NSSize(width: 28, height: 26),
        cellSize: NSSize(width: 14, height: 12), fontHeight: 14, color: .white.withAlphaComponent(0.85), isLeftToRight: true)

    private func changed(_ change: (inout StatusIconsDrawing) -> Void) -> StatusIconsDrawing {
        var next = drawn
        change(&next)
        return next
    }

    func testAnUnchangedLayoutDoesNotRepaint() {
        XCTAssertEqual(drawn, changed { _ in })
        let empty = changed { $0.symbols = []; $0.size.width = 0 }
        XCTAssertEqual(empty, empty)
    }

    /// `Appearance.update` asks for the theme's color again on every summon.
    func testTheSameThemeAppliedAgainDoesNotRepaint() {
        XCTAssertEqual(drawn, changed { $0.color = .white.withAlphaComponent(0.85) })
    }

    func testTheFirstLayoutPaints() {
        let nothingYet: StatusIconsDrawing? = nil
        XCTAssertNotEqual(nothingYet, drawn)
        XCTAssertNotEqual(nothingYet, changed { $0.symbols = []; $0.size.width = 0 })
    }

    func testAnyChangeOfIconsRepaints() {
        XCTAssertNotEqual(drawn, changed { $0.symbols = ["2.circle"] }, "one icon fewer")
        XCTAssertNotEqual(drawn, changed { $0.symbols = [] }, "the last icons gone")
        XCTAssertNotEqual(drawn, changed { $0.symbols.append("slash.circle") }, "one icon more")
        XCTAssertNotEqual(drawn, changed { $0.symbols[0] = "3.circle" }, "another Space")
        XCTAssertNotEqual(drawn, changed { $0.symbols[0] = "asterisk.circle" }, "every Space")
        XCTAssertNotEqual(drawn, changed { $0.symbols[1] = "plus.circle" }, "as many icons, another state")
        XCTAssertNotEqual(drawn, changed { $0.symbols.reverse() }, "the same icons in other slots")
    }

    func testAnyChangeOfAppearanceRepaints() {
        XCTAssertNotEqual(drawn, changed { $0.color = .black.withAlphaComponent(0.8) }, "theme")
        XCTAssertNotEqual(drawn, changed { $0.fontHeight = 16 }, "font")
        XCTAssertNotEqual(drawn, changed { $0.cellSize.width = 16 }, "icon width")
        XCTAssertNotEqual(drawn, changed { $0.cellSize.height = 14 }, "icon height")
        XCTAssertNotEqual(drawn, changed { $0.size.height = 28 }, "row height")
        XCTAssertNotEqual(drawn, changed { $0.isLeftToRight = false }, "layout direction")
    }
}
