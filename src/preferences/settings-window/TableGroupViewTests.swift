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
}
