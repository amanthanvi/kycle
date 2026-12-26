import XCTest

final class TableGroupViewTests: XCTestCase {
    private let lastRowCorners: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    private func makeTable() -> (TableGroupView, [TableGroupView.RowInfo]) {
        let table = TableGroupView(width: 300)
        let rows = ["One", "Two", "Three"].map { table.addRow(leftText: $0) }
        return (table, rows)
    }

    func testHiddenRowsTakeTheirSeparatorWithThem() {
        let (table, rows) = makeTable()
        table.setRows([rows[2]], hidden: true)
        XCTAssertTrue(rows[2].view.isHidden)
        XCTAssertEqual(rows[2].previousSeparator?.isHidden, true)
        XCTAssertEqual(rows[1].previousSeparator?.isHidden, false)
    }

    func testLastVisibleRowGetsTheRoundedCorners() {
        let (table, rows) = makeTable()
        table.setRows([rows[2]], hidden: true)
        XCTAssertEqual(rows[1].view.layer?.maskedCorners, lastRowCorners)
        XCTAssertGreaterThan(rows[1].view.layer?.cornerRadius ?? 0, 0)
    }

    func testShowingRowsAgainRestoresTheCorners() {
        let (table, rows) = makeTable()
        table.setRows([rows[2]], hidden: true)
        table.setRows([rows[2]], hidden: false)
        XCTAssertFalse(rows[2].view.isHidden)
        XCTAssertEqual(rows[2].view.layer?.maskedCorners, lastRowCorners)
        XCTAssertEqual(rows[1].view.layer?.cornerRadius, 0)
    }

    func testRowControlsWithoutANameTakeTheRowTitle() {
        let table = TableGroupView(width: 300)
        let toggle = NSSwitch()
        let named = NSButton(title: "Record", target: nil, action: nil)
        table.addRow(leftText: "Show status icons", rightViews: [toggle, named])
        XCTAssertEqual(toggle.accessibilityLabel(), "Show status icons")
        XCTAssertEqual(named.accessibilityLabel(), "Record")
    }

    /// The "More actions" row: its disclosure button already says the label's text.
    func testARowTitleIsReadUnlessItIsSilenced() {
        let label = TableGroupView.makeText("More actions")
        XCTAssertTrue(label.isAccessibilityElement())
        label.setAccessibilityElement(false)
        XCTAssertFalse(label.isAccessibilityElement())
    }

    func testRowControlsKeepALabelOfTheirOwn() {
        let table = TableGroupView(width: 300)
        let toggle = NSSwitch()
        toggle.setAccessibilityLabel("Own")
        table.addRow(leftText: "Row title", rightViews: [toggle])
        XCTAssertEqual(toggle.accessibilityLabel(), "Own")
    }
}
