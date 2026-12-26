import XCTest
import Carbon.HIToolbox.Events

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

    func testFindSelectsTheSearchTextFromAnotherFieldAndWhileSearching() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 120), styleMask: [], backing: .buffered, defer: true)
        let field = SettingsTextField(string: "Pattern")
        window.contentView?.addSubview(field)
        window.contentView?.addSubview(searchField)
        searchField.stringValue = "Windows"
        XCTAssertTrue(window.makeFirstResponder(field))
        func find(_ modifiers: NSEvent.ModifierFlags = .command, recording: Bool = false, characters: String = "f", ignoringModifiers: String = "f", keyCode: Int = kVK_ANSI_F) throws -> Bool {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: ignoringModifiers, isARepeat: false, keyCode: UInt16(keyCode)))
            return SettingsKeyViewLoop.focusSearch(for: event, in: searchField, recordingShortcut: recording)
        }
        XCTAssertFalse(try find([], recording: false))
        XCTAssertFalse(try find([.command, .option]))
        XCTAssertFalse(try find(recording: true))
        // "Dvorak – QWERTY ⌘": the key that types "f" types "y" with Command. (Space stands for it: no layout has "f" there.)
        XCTAssertFalse(try find(characters: "y", ignoringModifiers: "f", keyCode: kVK_Space))
        XCTAssertNotNil(field.currentEditor())
        XCTAssertTrue(try find(characters: "f", ignoringModifiers: "а"), "the Russian layout")
        let editor = try XCTUnwrap(searchField.currentEditor() as? NSTextView)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 7))
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        XCTAssertTrue(try find())
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 7))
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

    /// A window that, like `SettingsWindow`, sets no `nextKeyView` and moves focus along a `SettingsKeyViewLoop`.
    private final class LoopWindow: NSWindow, SettingsKeyViewLoopWindow {
        var loop = [NSView]()

        func keyViewNeighbour(of view: NSView?, forward: Bool) -> NSView? {
            SettingsKeyViewLoop.neighbour(of: view, in: loop, forward: forward)
        }

        override func selectKeyView(following view: NSView) {
            keyViewNeighbour(of: view, forward: true).map { _ = makeFirstResponder($0) }
        }

        override func selectKeyView(preceding view: NSView) {
            keyViewNeighbour(of: view, forward: false).map { _ = makeFirstResponder($0) }
        }
    }

    private final class ActionRecorder: NSObject {
        var values = [String]()

        @objc func changed(_ sender: NSTextField) {
            values.append(sender.stringValue)
        }
    }

    /// The window is never shown: editing needs no screen and no active app.
    func testTabAndShiftTabLeaveATextFieldBeingEdited() throws {
        _ = NSApplication.shared
        let window = LoopWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [], backing: .buffered, defer: true)
        window.autorecalculatesKeyViewLoop = false
        let before = NSTextField(string: "")
        let field = SettingsTextField(string: "")
        let after = NSTextField(string: "")
        let recorder = ActionRecorder()
        field.cell?.sendsActionOnEndEditing = true
        field.target = recorder
        field.action = #selector(ActionRecorder.changed(_:))
        [before, field, after].forEach { window.contentView!.addSubview($0) }
        window.loop = [before, field, after]
        for (command, typed, neighbour) in [(#selector(NSResponder.insertTab(_:)), "tab", after), (#selector(NSResponder.insertBacktab(_:)), "back", before)] {
            XCTAssertTrue(window.makeFirstResponder(field))
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            editor.insertText(typed, replacementRange: editor.selectedRange())
            editor.doCommand(by: command)
            XCTAssertEqual(recorder.values.last, typed, "\(command): editing ended and the action fired")
            XCTAssertNil(field.currentEditor(), "\(command): the field is no longer being edited")
            XCTAssertIdentical((window.firstResponder as? NSText)?.delegate, neighbour, "\(command): the loop's neighbour is being edited")
        }
    }

    func testNoNeighbourWhenTheSectionHasNoStopsOrOnlyTheCurrentStop() {
        let section = NSView()
        let button = NSButton()
        section.addSubview(button)
        for forward in [true, false] {
            let empty = SettingsKeyViewLoop.neighbour(of: button, in: [], section: section, forward: forward)
            let single = SettingsKeyViewLoop.neighbour(of: button, in: [button], forward: forward)
            XCTAssertNil(empty)
            XCTAssertNil(single)
        }
    }

    /// From a view outside the loop, or with no first responder, Tab starts at the first stop and Shift-Tab at the
    /// last.
    func testFromOutsideTheLoopTabStartsAtAnEnd() {
        let (section, _, controls, _) = makeSection()
        let loop = loop(section)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: NSButton(), in: loop, forward: true), searchField)
        XCTAssertIdentical(SettingsKeyViewLoop.neighbour(of: nil, in: loop, forward: false), controls[3])
    }
}
