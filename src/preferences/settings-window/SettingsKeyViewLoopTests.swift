import XCTest

final class SettingsKeyViewLoopTests: XCTestCase {
    /// Stands in for AppKit's `canBecomeKeyView`, which reads the keyboard navigation setting. It accepts every
    /// control and `TableGroupSetView`, so the tests show that the loop itself keeps the latter out.
    private let canBecomeKey: (NSView) -> Bool = { $0 is NSControl || $0 is TableGroupSetView || $0 is KeyContainer }
    private let searchField = NSSearchField()
    private let sidebar = NSTableView()

    /// A view that is a stop without being a control, like the Exceptions list that takes the arrow keys.
    private final class KeyContainer: NSView {}

    /// A group of rows like the Controls section's: the last two sit behind a disclosure.
    private func makeSection() -> (section: NSView, table: TableGroupView, controls: [NSView], hideable: [TableGroupView.RowInfo]) {
        let table = TableGroupView(width: 300)
        let controls: [NSView] = [NSPopUpButton(), NSSwitch(), NSButton(), NSSwitch()]
        let rows = controls.enumerated().map { table.addRow(leftText: "Row \($0.offset)", rightViews: [$0.element]) }
        return (TableGroupSetView(originalViews: [table]), table, controls, Array(rows.suffix(2)))
    }

    private func loop(_ section: NSView?) -> [NSView] {
        SettingsKeyViewLoop.loop(searchField: searchField, sidebar: sidebar, section: section, canBecomeKey: canBecomeKey)
    }

    /// Tab goes from the sidebar into the selected section's controls, and from its last control back to the search
    /// field; Shift-Tab from the search field lands on that last control.
    func testTabLeavesTheSidebarForTheSectionAndComesBackToTheSearchField() {
        let (section, _, controls, _) = makeSection()
        let loop = loop(section)
        XCTAssertEqual(loop, [searchField, sidebar] + controls)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: searchField, in: loop, forward: true), sidebar)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: sidebar, in: loop, forward: true), controls[0])
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: controls[3], in: loop, forward: true), searchField)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: searchField, in: loop, forward: false), controls[3])
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: controls[0], in: loop, forward: false), sidebar)
    }

    /// Rows behind a closed disclosure are not stops; opening it makes them stops on the next Tab.
    func testHiddenRowsAreSkippedUntilShown() {
        let (section, table, controls, hideable) = makeSection()
        table.setRows(hideable, hidden: true)
        XCTAssertEqual(SettingsKeyViewLoop.stops(in: section, canBecomeKey: canBecomeKey), Array(controls.prefix(2)))
        table.setRows(hideable, hidden: false)
        XCTAssertEqual(SettingsKeyViewLoop.stops(in: section, canBecomeKey: canBecomeKey), controls)
    }

    /// With no section to show (a search that matched nothing), Tab stays between the search field and the sidebar.
    func testWithoutASectionTabStaysInTheSidebar() {
        let loop = loop(nil)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: sidebar, in: loop, forward: true), searchField)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: searchField, in: loop, forward: false), sidebar)
    }

    /// A control is one stop: a view inside it, such as the field editor of a text field, is not another one, and
    /// counts as the control when Tab is pressed there.
    func testAControlIsOneStopAndWhatIsInsideItCountsAsIt() {
        let field = NSTextField()
        let editor = NSTextView()
        field.addSubview(editor)
        let after = NSButton()
        let root = NSView()
        [field, after].forEach { root.addSubview($0) }
        let stops = SettingsKeyViewLoop.stops(in: root, canBecomeKey: { $0 is NSControl || $0 is NSTextView })
        XCTAssertEqual(stops, [field, after] as [NSView])
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: editor, in: stops, forward: true), after)
    }

    /// A stop that is not a control still has its controls visited after it, and the innermost stop holding the
    /// focused view counts.
    func testAContainerStopIsEnteredAndTheInnermostStopCounts() {
        let container = KeyContainer()
        let inner = NSButton()
        container.addSubview(inner)
        let root = NSView()
        root.addSubview(container)
        let stops = SettingsKeyViewLoop.stops(in: root, canBecomeKey: canBecomeKey)
        XCTAssertEqual(stops, [container, inner])
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: inner, in: stops, forward: false), container)
    }

    /// A click on a section's background focuses its `TableGroupSetView`, which is in the section but in no stop:
    /// Tab goes to the section's first control and Shift-Tab to the sidebar, not to either end of the loop.
    func testFocusOnASectionsBackgroundSitsBeforeItsFirstStop() {
        let (background, _, controls, _) = makeSection()
        let section = NSView()
        section.addSubview(background)
        let loop = loop(section)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: background, in: loop, section: section, forward: true), controls[0])
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: background, in: loop, section: section, forward: false), sidebar)
        let emptyBackground = TableGroupSetView(originalViews: [TableGroupView(width: 300)])
        let emptySection = NSView()
        emptySection.addSubview(emptyBackground)
        let emptyLoop = self.loop(emptySection)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: emptyBackground, in: emptyLoop, section: emptySection, forward: true), searchField,
                           "a section with no stops: on to the search field")
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: emptyBackground, in: emptyLoop, section: emptySection, forward: false), sidebar)
    }

    /// From a view outside the loop, or with no first responder, Tab starts at the first stop and Shift-Tab at the
    /// last. A lone stop has nowhere to go.
    func testFromOutsideTheLoopTabStartsAtAnEnd() {
        let (section, _, controls, _) = makeSection()
        let loop = loop(section)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: NSButton(), in: loop, forward: true), searchField)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: nil, in: loop, forward: false), controls[3])
        XCTAssertNil(SettingsKeyViewLoop.neighbour(of: searchField, in: [searchField], forward: true))
        XCTAssertNil(SettingsKeyViewLoop.neighbour(of: searchField, in: [], forward: true))
    }
}
