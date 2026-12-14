import AppKit
import XCTest

final class TextKitLayoutTests: XCTestCase {
    private let layout = TextKitLayout()

    private func rects(_ text: String, _ match: String, lines: Int = 1, width: CGFloat = 320) -> [CGRect] {
        let font = NSFont.systemFont(ofSize: 16)
        layout.prepare(NSAttributedString(string: text, attributes: [.font: font]),
            width: width, lines: lines, lineBreakMode: .byClipping)
        var rects = [CGRect]()
        layout.forEachRect(in: (text as NSString).range(of: match)) { rects.append($0) }
        return rects
    }

    func testArabicPrefixEndsAtTheRightEdgeOfTheWord() throws {
        let rect = try XCTUnwrap(rects("ميزانية الإطلاق", "ميزان").first)
        XCTAssertEqual(rect.maxX, layout.usedRect.maxX, accuracy: 1)
        XCTAssertGreaterThan(rect.minX, layout.usedRect.midX)
    }

    func testMixedDirectionsLeaveTheUnmatchedMiddleUnpainted() {
        let pieces = rects("Team 42 المكتب", "2 ال").sorted { $0.minX < $1.minX }
        XCTAssertEqual(pieces.count, 2)
        if pieces.count == 2 { XCTAssertLessThan(pieces[0].maxX, pieces[1].minX) }
    }

    func testReusedLayoutHonorsTheNextLineLimitAndText() {
        let text = "First\nSecond"
        XCTAssertEqual(rects(text, text, lines: 0).count, 2)
        XCTAssertTrue(rects(text, "Second").isEmpty)
        XCTAssertEqual(rects("👩🏽‍💻 Café", "Café").count, 1)
        XCTAssertTrue(rects("New title", "First").isEmpty)
        layout.forEachRect(in: NSRange(location: 1, length: 100)) { _ in XCTFail("Stale range") }
    }
}
