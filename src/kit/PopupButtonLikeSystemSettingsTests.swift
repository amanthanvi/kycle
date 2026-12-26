import XCTest

final class PopupButtonLikeSystemSettingsTests: XCTestCase {
    private func makePopUp(_ title: String) -> PopupButtonLikeSystemSettings {
        _ = NSApplication.shared
        let popUp = PopupButtonLikeSystemSettings()
        popUp.addItems(withTitles: [title, "A second item, wider than the selected one so that it cannot decide the size"])
        popUp.selectItem(at: 0)
        return popUp
    }

    /// AppKit's own size for a pop-up holding only `title`.
    private func sizeAlone(_ title: String, image: NSImage? = nil, _ configure: (NSPopUpButton) -> Void = { _ in }) -> NSSize {
        let popUp = NSPopUpButton()
        popUp.addItem(withTitle: title)
        popUp.item(at: 0)!.image = image
        configure(popUp)
        popUp.sizeToFit()
        return popUp.intrinsicContentSize
    }

    private func look(_ title: String) -> PopupButtonLikeSystemSettings.Look? {
        PopupButtonLikeSystemSettings.measuredSizes.keys.first { $0.title == title }
    }

    /// Random titles, each asked for by three buttons in turn: the first measures it, the others share that.
    func testEveryButtonIsAsWideAsItsSelectedItemAlone() {
        let letters = Array("abc WMil…—ßé窗口設定한글עבריתالعربية👁")
        var state = UInt32(2026)
        func random(_ bound: Int) -> Int {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Int(state >> 8) % bound
        }
        for _ in 0..<60 {
            let title = "t" + String((0..<random(40)).map { _ in letters[random(letters.count)] })
            let expected = sizeAlone(title)
            for _ in 0..<3 { XCTAssertEqual(makePopUp(title).intrinsicContentSize, expected, title) }
        }
    }

    func testButtonsThatLookTheSameShareOneMeasurement() {
        let title = "Shared by two buttons"
        XCTAssertNil(look(title))
        _ = makePopUp(title).intrinsicContentSize
        XCTAssertNotNil(look(title))
        let count = PopupButtonLikeSystemSettings.measuredSizes.count
        _ = makePopUp(title).intrinsicContentSize
        XCTAssertEqual(PopupButtonLikeSystemSettings.measuredSizes.count, count)
    }

    func testAButtonFollowsItsSelection() {
        let popUp = makePopUp("Short")
        let short = popUp.intrinsicContentSize
        popUp.selectItem(at: 1)
        XCTAssertEqual(popUp.intrinsicContentSize, sizeAlone(popUp.title))
        XCTAssertGreaterThan(popUp.intrinsicContentSize.width, short.width)
        popUp.selectItem(at: 0)
        XCTAssertEqual(popUp.intrinsicContentSize, short)
    }

    func testAButtonStyledDifferentlyIsMeasuredForItself() {
        let title = "Same title, two styles"
        _ = makePopUp(title).intrinsicContentSize
        let square = makePopUp(title)
        let style = { (popUp: NSPopUpButton) in
            let cell = popUp.cell as! NSPopUpButtonCell
            cell.bezelStyle = .regularSquare
            cell.arrowPosition = .arrowAtBottom
        }
        style(square)
        XCTAssertEqual(square.intrinsicContentSize, sizeAlone(title, style))
        XCTAssertEqual(PopupButtonLikeSystemSettings.measuredSizes.keys.filter { $0.title == title }.count, 2)
    }

    /// The menubar icon's pop-up: same titles whatever the picture, so the title cannot stand for the size.
    func testAnItemWithAnImageIsNotShared() {
        let title = "With an image"
        for side in [CGFloat(10), 40] {
            let popUp = makePopUp(title)
            let image = NSImage(size: NSSize(width: side, height: side))
            popUp.item(at: 0)!.image = image
            XCTAssertEqual(popUp.intrinsicContentSize, sizeAlone(title, image: image))
        }
        XCTAssertNil(look(title))
    }

    /// Sizes outlive the window they were measured for, and the user can switch between these while the app runs.
    func testTheSizeIsTheSameInEveryAppearance() {
        let names: [NSAppearance.Name] = [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]
        let sizes = names.map { name in sizeAlone("All apps") { $0.appearance = NSAppearance(named: name) } }
        XCTAssertEqual(Set(sizes.map { "\($0)" }).count, 1, "\(sizes)")
    }
}
