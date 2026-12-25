import XCTest
import Cocoa

/// Coverage for `SettingsSectionSearchContent` — the per-section search store that splits a fixed
/// build-time "base" from a replaceable "dynamic" part.
///
/// Why this suite exists: typing "sho" stopped highlighting ControlsTab's "Shortcut 1"/"Shortcut 2"
/// sidebar rows after they were rebuilt (the +/- buttons, a recorder edit, an input-source change).
/// The rows are recreated *outside* the section's build-time `indexed { }`
/// scope, so their inline registration no-ops and the section's cached targets keep pointing at the
/// removed labels. The fix routes such rows through the dynamic part and re-publishes them wholesale
/// on every rebuild. These tests pin that the dynamic part is searchable, that re-publishing
/// *replaces* (never accumulates, never leaves a stale target), and that highlighting drives it.
///
/// We exercise the section store with plain `NSTextField` targets — exactly what the rows feed it,
/// and the cleanest unit. (`ControlsTab` itself can't compile into the test target — its trigger
/// row + sheets drag in the whole settings window — so the live re-publish path is verified by
/// running the app, not here.)
final class SettingsSectionSearchContentTests: XCTestCase {

    private func target(_ title: String) -> SettingsSearchHighlightTarget {
        SettingsSearchHighlight.highlightTarget(NSTextField(labelWithString: title))!
    }

    private func hasMatchColor(_ textField: NSTextField) -> Bool {
        let attr = textField.attributedStringValue
        var found = false
        attr.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: attr.length)) { value, _, _ in
            if value as? NSColor == Appearance.searchMatchForegroundColor { found = true }
        }
        return found
    }

    func testEmptyQueryAlwaysMatches() {
        let content = SettingsSectionSearchContent()
        XCTAssertTrue(content.matches(SettingsSearch("")), "an empty query keeps every section visible")
        XCTAssertTrue(content.matches(SettingsSearch("   ")), "a whitespace-only query is treated as empty")
        XCTAssertTrue(content.matches(SettingsSearch("⌘ + /")), "symbols and punctuation produce no search terms")
    }

    func testRepeatedQueriesUseTheCurrentLabelText() {
        let label = LightLabel("Window title")
        let content = SettingsSectionSearchContent(targets: [SettingsSearchHighlight.highlightTarget(label)!])
        let query = SettingsSearch("title")
        XCTAssertTrue(content.matches(query))
        content.highlightMatches(query)
        XCTAssertEqual(label.highlightRanges, [NSRange(location: 7, length: 5)])
        label.stringValue = "Application name"
        XCTAssertFalse(content.matches(query))
        content.highlightMatches(query)
        XCTAssertTrue(label.highlightRanges.isEmpty)
        label.stringValue = "Title"
        content.highlightMatches(query)
        XCTAssertEqual(label.highlightRanges, [NSRange(location: 0, length: 5)])
    }

    func testEachViewHighlightsOnceAndDisclosureActionsStillRun() {
        let view = NSView()
        var updates = [Int]()
        func target(_ id: Int, view: NSView? = nil) -> SettingsSearchHighlightTarget {
            SettingsSearchHighlightTarget({ _ in true }, { updates.append(id) }, {}, view: view)
        }
        let content = SettingsSectionSearchContent(targets: [target(1, view: view), target(2), target(3, view: view), target(4)])
        content.highlightMatches(SettingsSearch("Quit"))
        XCTAssertEqual(updates, [1, 2, 4])
    }

    func testSearchKeepsTheOriginalCharacterRanges() {
        XCTAssertEqual(SettingsSearch("strasse").ranges(in: "Straße"), [0..<6])
        XCTAssertEqual(SettingsSearch("cafe mode").ranges(in: "👁 Café / Ｍｏｄｅ"), [2..<13])
        XCTAssertEqual(SettingsSearch("title").ranges(in: "Titles and title"), [11..<16])
        XCTAssertEqual(SettingsSearch("カラー").ranges(in: "マウスホバー時にカラーサークルを表示"), [8..<11], "a label without spaces is one long word")
        XCTAssertEqual(SettingsSearch("ens").ranges(in: "Miniaturen en venstervoorvertoningen"), [15..<18], "inside a long word, not the short word that resembles it")
        XCTAssertTrue(SettingsSearch("shorcut").matches("Shortcut"))
        XCTAssertFalse(SettingsSearch("short title").matches("Shortcut"))
        XCTAssertFalse(SettingsSearch(String(repeating: "a", count: 10_000)).matches("Appearance"))
    }

    func testBaseStringIsSearchable() {
        let content = SettingsSectionSearchContent(strings: ["Appearance"], targets: [])
        XCTAssertTrue(content.matches(SettingsSearch("appea")), "a base string must drive a match")
        XCTAssertFalse(content.matches(SettingsSearch("zzzzz")), "a non-matching query must not match")
    }

    func testDynamicStringIsSearchable() {
        let content = SettingsSectionSearchContent()
        content.setDynamic(strings: ["Shortcut 1"], targets: [])
        XCTAssertTrue(content.matches(SettingsSearch("sho")),
            "a string published via setDynamic must be searchable — this is the sidebar-row path")
    }

    func testDynamicTargetReportsAndHighlightsMatch() {
        let tf = NSTextField(labelWithString: "Shortcut 1")
        let content = SettingsSectionSearchContent()
        content.setDynamic(strings: [], targets: [SettingsSearchHighlight.highlightTarget(tf)!])
        XCTAssertTrue(content.matches(SettingsSearch("Sho")), "a dynamic highlight target alone must drive section visibility")
        content.highlightMatches(SettingsSearch("Sho"))
        XCTAssertTrue(hasMatchColor(tf), "highlightMatches must light up the dynamic target's label")
    }

    /// The exact regression: rebuilt "Shortcut N" rows must light up again. Publishing the recreated
    /// rows replaces the dynamic part — the previous rows' targets are dropped (no stale highlight),
    /// the previous rows stop being searchable, and the new rows match + highlight.
    func testSetDynamicReplacesAndDropsStaleTargets() {
        let content = SettingsSectionSearchContent()
        let firstTf = NSTextField(labelWithString: "Shortcut 1")
        let firstTarget = SettingsSearchHighlight.highlightTarget(firstTf)!
        content.setDynamic(strings: ["Shortcut 1"], targets: [firstTarget])
        XCTAssertTrue(content.matches(SettingsSearch("Shortcut 1")))

        // Rebuild: refreshShortcutRows recreates the rows as fresh instances.
        let rebuiltTf = NSTextField(labelWithString: "Shortcut 2")
        let rebuiltTarget = SettingsSearchHighlight.highlightTarget(rebuiltTf)!
        content.setDynamic(strings: ["Shortcut 2"], targets: [rebuiltTarget])

        XCTAssertFalse(content.highlightTargets.contains { $0 === firstTarget },
            "the removed row's highlight target must be dropped, not left dangling")
        XCTAssertTrue(content.highlightTargets.contains { $0 === rebuiltTarget },
            "the rebuilt row's highlight target must be registered")
        XCTAssertFalse(content.matches(SettingsSearch("Shortcut 1")),
            "the removed row must no longer be searchable")
        XCTAssertTrue(content.matches(SettingsSearch("Shortcut 2")),
            "the rebuilt row must be searchable")
        content.highlightMatches(SettingsSearch("Sho"))
        XCTAssertTrue(hasMatchColor(rebuiltTf),
            "regression: a rebuilt 'Shortcut N' row must light up when the user types 'sho'")
    }

    func testSetDynamicReplaceDoesNotAccumulate() {
        let content = SettingsSectionSearchContent(strings: ["Base"], targets: [])
        content.setDynamic(strings: ["Alpha"], targets: [target("Alpha")])
        let second = target("Bravo")
        content.setDynamic(strings: ["Bravo"], targets: [second])
        XCTAssertEqual(content.highlightTargets.count, 1,
            "replacing dynamic content must not accumulate targets across rebuilds")
        XCTAssertTrue(content.highlightTargets.contains { $0 === second })
        XCTAssertEqual(content.searchableStrings, ["Base", "Bravo"],
            "searchableStrings is base + the latest dynamic strings only")
    }

    /// The replaced targets' views can stay on screen with other text: an exception's row whose summary changed. Once
    /// they are replaced, nothing else would take their highlight away.
    func testSetDynamicClearsTheHighlightOfTheTargetsItReplaces() {
        let summary = NSTextField(labelWithString: "Hide")
        summary.frame = NSRect(x: 0, y: 0, width: 100, height: 16)
        let content = SettingsSectionSearchContent()
        content.setDynamic(strings: ["Hide"], targets: [target(for: summary)])
        content.highlightMatches(SettingsSearch("hide"))
        XCTAssertEqual(summary.layer?.sublayers?.count, 1)
        summary.stringValue = "Ignore shortcuts"
        content.setDynamic(strings: ["Ignore shortcuts"], targets: [target(for: summary)])
        XCTAssertEqual(summary.layer?.sublayers?.count ?? 0, 0)
    }

    /// After a refresh only the replaced part is highlighted: running the base's targets again would reopen a
    /// disclosure closed by hand since the search.
    func testHighlightingTheDynamicPartLeavesTheBaseAlone() {
        var opened = 0
        let disclosure = SettingsSearchHighlightTarget({ _ in true }, { opened += 1 }, {})
        let row = NSTextField(labelWithString: "Shortcut 1")
        let content = SettingsSectionSearchContent(targets: [disclosure])
        content.setDynamic(strings: [], targets: [target(for: row)])
        content.highlightDynamicMatches(SettingsSearch("sho"))
        XCTAssertTrue(hasMatchColor(row))
        XCTAssertEqual(opened, 0)
    }

    func testClearHighlightsClearsDynamicTargets() {
        let tf = NSTextField(labelWithString: "Shortcut 1")
        let content = SettingsSectionSearchContent()
        content.setDynamic(strings: [], targets: [SettingsSearchHighlight.highlightTarget(tf)!])
        content.highlightMatches(SettingsSearch("Sho"))
        XCTAssertTrue(hasMatchColor(tf))
        content.clearHighlights()
        XCTAssertFalse(hasMatchColor(tf), "clearHighlights must revert dynamic targets too")
    }

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    /// A section as Settings builds one: a plain, bottom-up view, in a window that is never shown.
    private func makeSection() -> NSView {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 600), styleMask: [], backing: .buffered, defer: true)
        let section = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
        window.contentView = section
        return section
    }

    /// Adds `view` to `parent` with its top edge `top` points below the parent's, whichever way the parent is flipped.
    @discardableResult
    private func place<View: NSView>(_ view: View, top: CGFloat, x: CGFloat = 0, height: CGFloat = 20, in parent: NSView) -> View {
        view.frame = NSRect(x: x, y: parent.isFlipped ? top : parent.bounds.height - top - height, width: 100, height: height)
        parent.addSubview(view)
        return view
    }

    /// The place a search scrolls to is the highlighted view a reader reaches first: neither the first one registered,
    /// nor one in a hidden row, nor a target that highlights nothing itself; a row shown by the search counts once
    /// shown. Frames are compared in the section's space: the nested label sits higher than the plain one in its own.
    func testFirstMatchIsTheTopmostShownHighlightedView() {
        let section = makeSection()
        let group = place(NSView(), top: 200, height: 300, in: section)
        let nested = place(NSTextField(labelWithString: "Window title"), top: 10, in: group)
        let higher = place(NSTextField(labelWithString: "Show windows"), top: 100, in: section)
        let row = place(NSView(), top: 10, height: 40, in: section)
        let behindDisclosure = place(NSTextField(labelWithString: "Minimize window"), top: 10, in: row)
        let unrelated = place(NSTextField(labelWithString: "Appearance"), top: 0, in: section)
        row.isHidden = true
        let disclosure = SettingsSearchHighlightTarget({ _ in true }, {}, {})
        let content = SettingsSectionSearchContent(strings: [], targets: [disclosure] + [nested, higher, behindDisclosure, unrelated].map { target(for: $0) })
        XCTAssertIdentical(content.firstMatch(SettingsSearch("window"), in: section, rightToLeft: false), higher, "100 points down, above the nested label at 210")
        row.isHidden = false
        XCTAssertIdentical(content.firstMatch(SettingsSearch("window"), in: section, rightToLeft: false), behindDisclosure)
        XCTAssertNil(content.firstMatch(SettingsSearch("zzzzz"), in: section, rightToLeft: false))
    }

    /// When rows are rebuilt, the old ones' targets stay until the refresh that follows: a view out of the section, or out
    /// of any window, does not count.
    func testAMatchNoLongerInTheSectionDoesNotCount() {
        let section = makeSection()
        let rebuilt = place(NSTextField(labelWithString: "Debug window"), top: 0, in: section)
        rebuilt.removeFromSuperview()
        let sibling = NSView(frame: section.bounds)
        section.window?.contentView?.superview?.addSubview(sibling)
        let elsewhere = place(NSTextField(labelWithString: "Other window"), top: 0, in: sibling)
        let live = place(NSTextField(labelWithString: "Window title"), top: 300, in: section)
        XCTAssertNotNil(elsewhere.window)
        let content = SettingsSectionSearchContent(strings: [], targets: [rebuilt, elsewhere, live].map { target(for: $0) })
        XCTAssertIdentical(content.firstMatch(SettingsSearch("window"), in: section, rightToLeft: false), live)
    }

    /// A row in a list with its own scroll view (the Exceptions list, the shortcut list) ranks where the list sits and
    /// then where the row sits in it: scrolled up, it stays below the heading; far down the list, it stays above what
    /// follows the list.
    func testAListRowRanksByTheListNotByItsScrollOffset() {
        let section = makeSection()
        let heading = place(NSTextField(labelWithString: "Window rules"), top: 0, in: section)
        let list = place(NSScrollView(), top: 40, height: 200, in: section)
        let rows = FlippedView(frame: NSRect(x: 0, y: 0, width: 100, height: 800))
        list.documentView = rows
        let scrolledAbove = place(NSTextField(labelWithString: "Safari window"), top: 150, in: rows)
        let farDown = place(NSTextField(labelWithString: "Mail window"), top: 700, in: rows)
        let afterList = place(NSTextField(labelWithString: "Window title"), top: 300, in: section)
        list.contentView.scroll(to: NSPoint(x: 0, y: 250))
        list.reflectScrolledClipView(list.contentView)
        XCTAssertLessThan(scrolledAbove.convert(scrolledAbove.bounds, to: heading).maxY, 0, "scrolled above the heading on screen")
        let headingAndRow = SettingsSectionSearchContent(strings: [], targets: [scrolledAbove, heading].map { target(for: $0) })
        XCTAssertIdentical(headingAndRow.firstMatch(SettingsSearch("window"), in: section, rightToLeft: false), heading)
        let rowAndAfter = SettingsSectionSearchContent(strings: [], targets: [afterList, farDown].map { target(for: $0) })
        XCTAssertIdentical(rowAndAfter.firstMatch(SettingsSearch("window"), in: section, rightToLeft: false), farDown)
    }

    /// Top to bottom first; frames whose tops or centres are within a few points sit on one row, where the leading edge
    /// comes first, which is the right one in a right-to-left language. Positions compare level by level.
    func testReadingOrderGoesDownThenFromTheLeadingEdge() {
        let control = CGRect(x: 200, y: 48, width: 80, height: 24)
        let label = CGRect(x: 10, y: 50, width: 60, height: 18)
        XCTAssertEqual(SettingsSectionSearchContent.firstInReadingOrder([[control], [label]], rightToLeft: false), 1,
                       "the label leads its row though the control's top is two points higher and its centre one point lower")
        XCTAssertEqual(SettingsSectionSearchContent.firstInReadingOrder([[control], [label]], rightToLeft: true), 0)
        let tall = CGRect(x: 200, y: 40, width: 80, height: 40)
        XCTAssertEqual(SettingsSectionSearchContent.firstInReadingOrder([[tall], [CGRect(x: 10, y: 52, width: 60, height: 16)]], rightToLeft: false), 1,
                       "centres within the tolerance: one row, though the tops are twelve points apart")
        XCTAssertEqual(SettingsSectionSearchContent.firstInReadingOrder([[tall], [CGRect(x: 10, y: 42, width: 60, height: 16)]], rightToLeft: false), 1,
                       "tops within the tolerance: one row, though the centres are ten points apart")
        XCTAssertEqual(SettingsSectionSearchContent.firstInReadingOrder([[CGRect(x: 0, y: 80, width: 50, height: 20)], [control]], rightToLeft: false), 1)
        let list = CGRect(x: 0, y: 40, width: 100, height: 200)
        XCTAssertEqual(SettingsSectionSearchContent.firstInReadingOrder([[CGRect(x: 0, y: 300, width: 50, height: 20)],
                                                                         [list, CGRect(x: 0, y: 700, width: 50, height: 20)]], rightToLeft: false), 1)
        XCTAssertEqual(SettingsSectionSearchContent.firstInReadingOrder([[list, CGRect(x: 0, y: 700, width: 50, height: 20)],
                                                                         [list, CGRect(x: 0, y: 150, width: 50, height: 20)]], rightToLeft: false), 1)
        XCTAssertNil(SettingsSectionSearchContent.firstInReadingOrder([], rightToLeft: false))
    }

    /// Frames 4 points apart in turn: the first and the second are within the tolerance of each other, and the second and
    /// the third, but not the first and the third. The first match does not depend on the order the matches come in:
    /// the topmost frame's row is the frames within the tolerance of it, and the leading one of those comes first; ties
    /// go to the shorter frame, then, in the row, to the narrower.
    func testTheFirstMatchDoesNotDependOnTheOrderMatchesComeIn() {
        let a = CGRect(x: 30, y: 0, width: 20, height: 20)
        let b = CGRect(x: 20, y: 4, width: 20, height: 20)
        let c = CGRect(x: 10, y: 8, width: 20, height: 20)
        // Two frames with the same top and leading edges, the taller one's row reaching a third frame the shorter one's
        // does not: the shorter one is the topmost.
        let tall = CGRect(x: 0, y: 0, width: 80, height: 40)
        let short = CGRect(x: 0, y: 0, width: 80, height: 8)
        let lower = CGRect(x: -10, y: 14, width: 30, height: 12)
        // Two frames with the same top, leading edge and height, one narrower than the other, above a third: the narrower.
        let wide = CGRect(x: 0, y: 0, width: 100, height: 20)
        let narrow = CGRect(x: 0, y: 0, width: 40, height: 20)
        let narrowRightToLeft = CGRect(x: 60, y: 0, width: 40, height: 20)
        let below = CGRect(x: -20, y: 40, width: 10, height: 10)
        for (frames, rightToLeft, expected) in [
            ([a, b, c], false, b), ([a, b, c], true, a), ([tall, short, lower], false, short), ([tall, short, lower], true, short),
            ([wide, narrow, below], false, narrow), ([wide, narrowRightToLeft, below], true, narrowRightToLeft),
        ] {
            let (x, y, z) = (frames[0], frames[1], frames[2])
            for order in [[x, y, z], [x, z, y], [y, x, z], [y, z, x], [z, x, y], [z, y, x]] {
                let first = SettingsSectionSearchContent.firstInReadingOrder(order.map { [$0] }, rightToLeft: rightToLeft).map { order[$0] }
                XCTAssertEqual(first, expected, "\(order) right to left: \(rightToLeft)")
            }
        }
    }

    /// A shown control the index records without a highlight of its own, like the plain "Export settings…" button, has a
    /// place: matched, it is the first match though it sits at the bottom of the section, and it draws nothing. A control
    /// with a highlight of its own keeps it; one with no text gets no place.
    func testAControlWithoutAHighlightOfItsOwnHasAPlace() throws {
        let section = makeSection()
        let heading = place(NSTextField(labelWithString: "Settings file"), top: 10, in: section)
        let button = place(NSButton(title: "Export settings…", target: nil, action: nil), top: 560, in: section)
        let buttonPlace = try XCTUnwrap(SettingsSearchHighlight.targetOrPlace(nil, for: button, texts: [button.title]))
        let content = SettingsSectionSearchContent(strings: [heading.stringValue, button.title], targets: [target(for: heading), buttonPlace])
        XCTAssertIdentical(content.firstMatch(SettingsSearch("export"), in: section, rightToLeft: false), button)
        content.highlightMatches(SettingsSearch("export"))
        XCTAssertEqual(button.title, "Export settings…")
        XCTAssertIdentical(content.firstMatch(SettingsSearch("settings"), in: section, rightToLeft: false), heading)
        let own = target(for: heading)
        XCTAssertIdentical(SettingsSearchHighlight.targetOrPlace(own, for: heading, texts: [heading.stringValue]), own)
        XCTAssertNil(SettingsSearchHighlight.targetOrPlace(nil, for: NSButton(), texts: [""]))
    }

    /// A click released on the sidebar row selected once it is over brings its first match back while a query is
    /// active. Not with no query, not for a click released on a row that is not the selected one, below the rows or
    /// off the selected row's one column, and not in a sidebar the query left with no rows.
    func testAClickOnTheSelectedSidebarRowBringsTheFirstMatchBack() {
        func scrolls(_ row: Int, _ column: Int, _ selected: Int, _ query: String) -> Bool {
            SettingsSectionSearchContent.clickScrollsToFirstMatch(clickedRow: row, clickedColumn: column,
                                                                  selectedRow: selected, query: SettingsSearch(query))
        }
        XCTAssertTrue(scrolls(2, 0, 2, "anim"))
        XCTAssertFalse(scrolls(2, 0, 2, ""), "no query: nothing, as on main")
        XCTAssertFalse(scrolls(2, 0, 2, "  "), "a blank query is no query")
        XCTAssertFalse(scrolls(3, 0, 2, "anim"), "released on a row that is not the selected one")
        XCTAssertFalse(scrolls(-1, -1, 2, "anim"), "released below the rows")
        XCTAssertFalse(scrolls(2, -1, 2, "anim"), "released on the selected row off its column: beside, or in a margin")
        XCTAssertFalse(scrolls(-1, -1, -1, "anim"), "no rows: a click arrives on row -1 with none selected")
        XCTAssertFalse(scrolls(-1, 0, -1, "anim"), "no row, whatever the column")
    }

    private func target(for label: NSTextField) -> SettingsSearchHighlightTarget {
        SettingsSearchHighlight.highlightTarget(label)!
    }
}
