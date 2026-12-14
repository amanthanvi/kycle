import XCTest

final class TileTitleLayoutTests: XCTestCase {
    func testCombinedTitleUsesCharacterOffsetsAndShowsBothMatches() {
        let search = Search()
        search.update("it")
        let app = "Ed👩🏽‍💻it"
        let window = "Items"
        let match = search.result(appName: app, title: window)
        let title = TileTitle(appName: app, windowTitle: window, result: match)
        XCTAssertEqual(title.text, "Ed👩🏽‍💻it - Items")
        XCTAssertEqual(title.spans, [3..<5, 8..<10])
        XCTAssertEqual(TileTitle(appName: nil, windowTitle: window, result: match).spans, [0..<2])
        XCTAssertEqual(TileTitle(appName: app, windowTitle: nil, result: match).spans, [3..<5])
    }

    func testDuplicateNamesAppearOnceAndNoQueryNeedsNoHighlightLayout() {
        let search = Search()
        search.update("mail")
        let title = TileTitle(appName: "Mail", windowTitle: "Mail", result: search.result(appName: "Mail", title: "Mail"))
        XCTAssertEqual(title.text, "Mail")
        XCTAssertEqual(title.spans, [0..<4])
        let plain = TileTitle(appName: nil, windowTitle: "Inbox", result: nil)
        XCTAssertEqual(plain.text, "Inbox")
        XCTAssertNil(plain.spans)
    }

    func testCombiningMarkJoiningTheSeparatorDoesNotShiftTheRestOfTheTitle() {
        let search = Search()
        search.update("inbox")
        let name = "\u{301}Inbox"
        let title = TileTitle(appName: "Mail", windowTitle: name, result: search.result(appName: "Mail", title: name))
        XCTAssertEqual(title.spans, [7..<12])
        let ranges = layout(title.text, width: 50).highlights(title.spans ?? [])
        XCTAssertEqual(ranges, [(title.text as NSString).range(of: "Inbox")])
    }

    private func layout(_ text: String, width: Int, _ truncation: TileTitleLayout.Truncation = .tail) -> TileTitleLayout {
        TileTitleLayout(text, width: CGFloat(width), truncation: truncation) { CGFloat($0.count) }
    }

    func testAcronymHighlightsOnlyMatchedInitials() throws {
        let title = "Launch checklist – Team wiki"
        let match = try XCTUnwrap(SearchMatcher("lctw").match(SearchText(title)))
        let result = layout(title, width: 80)
        XCTAssertEqual(result.text, title)
        XCTAssertEqual(result.highlights(match.spans), [0, 7, 19, 24].map { NSRange(location: $0, length: 1) })
    }

    func testOnlyHiddenHighlightsColorTheEllipsis() {
        let leading = layout("abcdef", width: 4, .head)
        XCTAssertEqual(leading.text, "…def")
        XCTAssertEqual(leading.highlights([1..<3, 4..<6]), [NSRange(location: 0, length: 1), NSRange(location: 2, length: 2)])
        let middle = layout("abcdef", width: 5, .middle)
        XCTAssertEqual(middle.text, "ab…ef")
        XCTAssertEqual(middle.highlights([1..<5]), [NSRange(location: 1, length: 3)])
        let trailing = layout("abcdef", width: 4)
        XCTAssertEqual(trailing.text, "abc…")
        XCTAssertEqual(trailing.highlights([1..<3, 5..<6]), [NSRange(location: 1, length: 2), NSRange(location: 3, length: 1)])
    }

    func testUTF16OffsetsSurviveComposedCharactersAndTruncation() {
        let title = "a👩🏽‍💻bcde\u{301}"
        let result = layout(title, width: 5, .middle)
        XCTAssertEqual(result.text, "a👩🏽‍💻…de\u{301}")
        XCTAssertEqual(result.highlights([1..<2, 5..<6]), [
            NSRange(location: 1, length: "👩🏽‍💻".utf16.count),
            NSRange(location: "a👩🏽‍💻…d".utf16.count, length: 2),
        ])
    }

    func testZeroWidthAndOnlyEllipsis() {
        XCTAssertTrue(layout("abc", width: 0).highlights([1..<3]).isEmpty)
        XCTAssertTrue(layout("", width: 1).highlights([0..<1]).isEmpty)
        let result = layout("abc", width: 1)
        XCTAssertEqual(result.text, "…")
        XCTAssertEqual(result.highlights([1..<3]), [NSRange(location: 0, length: 1)])
    }
}
