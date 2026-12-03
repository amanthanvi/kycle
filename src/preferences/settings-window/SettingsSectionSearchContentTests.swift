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
        XCTAssertTrue(content.matches(""), "an empty query keeps every section visible")
        XCTAssertTrue(content.matches("   "), "a whitespace-only query is treated as empty")
    }

    func testBaseStringIsSearchable() {
        let content = SettingsSectionSearchContent(strings: ["Appearance"], targets: [])
        XCTAssertTrue(content.matches("appea"), "a base string must drive a match")
        XCTAssertFalse(content.matches("zzzzz"), "a non-matching query must not match")
    }

    func testDynamicStringIsSearchable() {
        let content = SettingsSectionSearchContent()
        content.setDynamic(strings: ["Shortcut 1"], targets: [])
        XCTAssertTrue(content.matches("sho"),
            "a string published via setDynamic must be searchable — this is the sidebar-row path")
    }

    func testDynamicTargetReportsAndHighlightsMatch() {
        let tf = NSTextField(labelWithString: "Shortcut 1")
        let content = SettingsSectionSearchContent()
        content.setDynamic(strings: [], targets: [SettingsSearchHighlight.highlightTarget(tf)!])
        XCTAssertTrue(content.matches("Sho"), "a dynamic highlight target alone must drive section visibility")
        content.highlightMatches("Sho")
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
        XCTAssertTrue(content.matches("Shortcut 1"))

        // Rebuild: refreshShortcutRows recreates the rows as fresh instances.
        let rebuiltTf = NSTextField(labelWithString: "Shortcut 2")
        let rebuiltTarget = SettingsSearchHighlight.highlightTarget(rebuiltTf)!
        content.setDynamic(strings: ["Shortcut 2"], targets: [rebuiltTarget])

        XCTAssertFalse(content.highlightTargets.contains { $0 === firstTarget },
            "the removed row's highlight target must be dropped, not left dangling")
        XCTAssertTrue(content.highlightTargets.contains { $0 === rebuiltTarget },
            "the rebuilt row's highlight target must be registered")
        XCTAssertFalse(content.matches("Shortcut 1"),
            "the removed row must no longer be searchable")
        XCTAssertTrue(content.matches("Shortcut 2"),
            "the rebuilt row must be searchable")
        content.highlightMatches("Sho")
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

    func testClearHighlightsClearsDynamicTargets() {
        let tf = NSTextField(labelWithString: "Shortcut 1")
        let content = SettingsSectionSearchContent()
        content.setDynamic(strings: [], targets: [SettingsSearchHighlight.highlightTarget(tf)!])
        content.highlightMatches("Sho")
        XCTAssertTrue(hasMatchColor(tf))
        content.clearHighlights()
        XCTAssertFalse(hasMatchColor(tf), "clearHighlights must revert dynamic targets too")
    }

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    /// The place a search scrolls to is the highlighted view a reader reaches first: neither the first one registered,
    /// nor a hidden one, nor a target that highlights nothing itself. A row shown by the search counts once shown.
    func testFirstMatchIsTheTopmostShownHighlightedView() {
        let space = FlippedView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
        let group = FlippedView(frame: NSRect(x: 0, y: 60, width: 400, height: 300))
        space.addSubview(group)
        func label(_ title: String, _ frame: NSRect, in parent: NSView) -> NSTextField {
            let label = NSTextField(labelWithString: title)
            label.frame = frame
            parent.addSubview(label)
            return label
        }
        let lower = label("Show windows", NSRect(x: 0, y: 300, width: 100, height: 20), in: space)
        let higher = label("Window title", NSRect(x: 200, y: 40, width: 100, height: 20), in: group)
        let behindDisclosure = label("Minimize window", NSRect(x: 0, y: 10, width: 100, height: 20), in: space)
        let unrelated = label("Appearance", NSRect(x: 0, y: 0, width: 100, height: 20), in: space)
        behindDisclosure.isHidden = true
        let disclosure = SettingsSearchHighlightTarget({ _ in true }, {}, {})
        let content = SettingsSectionSearchContent(strings: [], targets: [disclosure] + [lower, higher, behindDisclosure, unrelated].map { target(for: $0) })
        XCTAssertIdentical(content.firstMatch("window", in: space, rightToLeft: false), higher, "100 points down, inside its group")
        behindDisclosure.isHidden = false
        XCTAssertIdentical(content.firstMatch("window", in: space, rightToLeft: false), behindDisclosure)
        XCTAssertNil(content.firstMatch("zzzzz", in: space, rightToLeft: false))
    }

    /// Top to bottom first; on one line, from the leading edge, which is the right one in a right-to-left language.
    func testReadingOrderGoesDownThenFromTheLeadingEdge() {
        let line = [CGRect(x: 200, y: 50, width: 50, height: 20), CGRect(x: 10, y: 50, width: 50, height: 20)]
        XCTAssertEqual(SettingsSectionSearchContent.firstInReadingOrder(line, rightToLeft: false), 1)
        XCTAssertEqual(SettingsSectionSearchContent.firstInReadingOrder(line, rightToLeft: true), 0)
        XCTAssertEqual(SettingsSectionSearchContent.firstInReadingOrder([CGRect(x: 0, y: 80, width: 50, height: 20)] + line, rightToLeft: false), 2)
        XCTAssertNil(SettingsSectionSearchContent.firstInReadingOrder([], rightToLeft: false))
    }

    private func target(for label: NSTextField) -> SettingsSearchHighlightTarget {
        SettingsSearchHighlight.highlightTarget(label)!
    }
}
