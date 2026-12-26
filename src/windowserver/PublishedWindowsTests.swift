import XCTest

/// Pins `PublishedWindows` — the fold behind `AXUIElement.windowsIncludingKeyAndMain`, the one batched AX
/// read `WindowElementAcquisition` makes before falling back to `windowsByBruteForce`. Pure data in, list
/// out: no AX, no IPC, no globals, so `AXUIElement` is stood in for by `String`.
///
/// What these guard: `kAXFocusedWindow` / `kAXMainWindow` are the only two window attributes AppKit does not
/// put behind its Space filter, so they are the only way an other-Space root is ever handed to us without a
/// brute-force sweep. Both ways of losing that are silent — dropping a key from `attributes`, or returning
/// early when `kAXWindows` is empty — and neither would turn any other test red.
final class PublishedWindowsTests: XCTestCase {

    private static let currentSpaceWindow = "wid115300"
    private static let otherSpaceWindow = "wid115299" // the measured off-Space root kAXWindows omits

    // MARK: - A. The attribute list is the contract

    func testAsksForTheTwoAttributesTheSpaceFilterDoesNotApplyTo() {
        XCTAssertEqual(PublishedWindows.attributes,
                       [kAXWindowsAttribute, kAXFocusedWindowAttribute, kAXMainWindowAttribute])
    }

    // MARK: - B. The ordinary current-Space app

    func testKeepsWindowsOrderAndDropsFocusedAndMainAlreadyInIt() {
        XCTAssertEqual(PublishedWindows.merge(windows: ["a", "b", "c"], focused: "b", main: "b"),
                       ["a", "b", "c"])
    }

    func testDropsDuplicatesWithinWindows() {
        // bug in macOS: Mail.app starting at login returns the same window element several times.
        XCTAssertEqual(PublishedWindows.merge(windows: ["a", "a", "b"], focused: nil, main: nil), ["a", "b"])
    }

    // MARK: - C. The app with a window on another Space

    func testAppendsFocusedWindowMissingFromWindows() {
        // Measured: kAXWindows = [115300] while AXFocusedWindow = 115299, role AXWindow, on Space 3.
        XCTAssertEqual(
            PublishedWindows.merge(windows: [Self.currentSpaceWindow], focused: Self.otherSpaceWindow, main: nil),
            [Self.currentSpaceWindow, Self.otherSpaceWindow])
    }

    func testAppendsMainWindowMissingFromWindows() {
        XCTAssertEqual(
            PublishedWindows.merge(windows: [Self.currentSpaceWindow], focused: nil, main: Self.otherSpaceWindow),
            [Self.currentSpaceWindow, Self.otherSpaceWindow])
    }

    func testAppendsFocusedAndMainOnlyOnceWhenTheyAreTheSameElement() {
        XCTAssertEqual(
            PublishedWindows.merge(windows: [Self.currentSpaceWindow],
                                   focused: Self.otherSpaceWindow, main: Self.otherSpaceWindow),
            [Self.currentSpaceWindow, Self.otherSpaceWindow])
    }

    func testAppendsBothWhenFocusedAndMainDiffer() {
        XCTAssertEqual(PublishedWindows.merge(windows: ["doc"], focused: "panel", main: "otherDoc"),
                       ["doc", "panel", "otherDoc"])
    }

    // MARK: - D. The app whose windows are ALL on another Space (the regression guard)

    func testReturnsFocusedWindowWhenWindowsIsEmpty() {
        XCTAssertEqual(PublishedWindows.merge(windows: [], focused: Self.otherSpaceWindow, main: nil),
                       [Self.otherSpaceWindow])
    }

    func testReturnsFocusedWindowWhenWindowsIsNil() {
        XCTAssertEqual(PublishedWindows.merge(windows: nil, focused: Self.otherSpaceWindow, main: nil),
                       [Self.otherSpaceWindow])
    }

    // MARK: - E. Nothing to report

    func testReturnsEmptyWhenTheAppNamesNothing() {
        XCTAssertEqual(PublishedWindows.merge(windows: nil, focused: nil, main: nil), [String]())
    }

    // MARK: - F. One list for every window waiting on it

    /// Stands in for an app: elements by index, each naming a wid or failing. Counts the lookups.
    private final class FakeApp {
        let wids: [Result<CGWindowID, AxError>]
        private(set) var lookups = 0

        init(_ wids: [Result<CGWindowID, AxError>]) { self.wids = wids }

        func find(_ wanted: Set<CGWindowID>) -> PublishedWindows.Answer<Int> {
            PublishedWindows.find(wanted, list: { Array(wids.indices) }, wid: { lookups += 1; return try wids[$0].get() })
        }
    }

    func testFindsEveryWaitingWindowInOneList() {
        let answer = FakeApp([.success(10), .success(11), .success(12)]).find([12, 10, 99])
        XCTAssertEqual(answer.found, [10: 0, 12: 2])
        XCTAssertFalse(answer.timedOut)
    }

    func testStopsAskingOnceEveryWindowIsFound() {
        let app = FakeApp([.success(10), .success(11), .success(12), .success(13)])
        XCTAssertEqual(app.find([11]).found, [11: 1])
        XCTAssertEqual(app.lookups, 2)
    }

    func testKeepsTheFirstElementNamingAWid() {
        XCTAssertEqual(FakeApp([.success(10), .success(10), .success(11)]).find([10, 11]).found, [10: 0, 11: 2])
    }

    func testFindMatchesReadingTheListOncePerWindow() {
        for _ in 0..<5_000 {
            let app = FakeApp((0..<Int.random(in: 0...12)).map { _ in
                Int.random(in: 0..<5) == 0 ? .failure(.noAnswer) : .success(CGWindowID.random(in: 1...10))
            })
            let wanted = Set((0..<Int.random(in: 1...6)).map { _ in CGWindowID.random(in: 1...12) })
            let onePerWindow = wanted.reduce(into: [CGWindowID: Int]()) { found, wid in
                found[wid] = app.wids.indices.first { (try? app.wids[$0].get()) == wid }
            }
            XCTAssertEqual(app.find(wanted).found, onePerWindow, "wids \(app.wids) wanted \(wanted)")
        }
    }

    // MARK: - G. Silence is not absence

    private func find(failingList error: AxError) -> PublishedWindows.Answer<Int> {
        PublishedWindows.find([10], list: { throw error }, wid: { _ in 10 })
    }

    func testAListTheAppNeverSentIsATimeout() {
        let answer = find(failingList: .appUnresponsive)
        XCTAssertTrue(answer.timedOut)
        XCTAssertTrue(answer.found.isEmpty)
    }

    func testAListTheAppRefusedIsNotATimeout() {
        XCTAssertFalse(find(failingList: .noAnswer).timedOut)
    }

    func testOneSilentLookupSkipsOnlyItsElement() {
        let answer = FakeApp([.failure(.appUnresponsive), .success(11), .failure(.appUnresponsive), .success(12)]).find([10, 11, 12])
        XCTAssertEqual(answer.found, [11: 1, 12: 3])
        XCTAssertFalse(answer.timedOut)
    }

    func testOnlyLookupTimesOut() {
        XCTAssertTrue(FakeApp([.failure(.appUnresponsive)]).find([10]).timedOut)
    }

    func testLastLookupTimesOutAfterAPartialAnswer() {
        let answer = FakeApp([.success(10), .failure(.appUnresponsive)]).find([10, 11])
        XCTAssertEqual(answer.found, [10: 0])
        XCTAssertTrue(answer.timedOut)
    }

    func testARefusedLookupDoesNotClearATimeout() {
        let app = FakeApp([.failure(.appUnresponsive), .failure(.noAnswer), .failure(.appUnresponsive), .failure(.noAnswer)])
        XCTAssertTrue(app.find([10]).timedOut)
    }

    func testTwoSilentLookupsInARowStopTheRead() {
        let frozen = FakeApp([.success(10)] + Array(repeating: .failure(.appUnresponsive), count: 50))
        let answer = frozen.find([10, 11])
        XCTAssertEqual(answer.found, [10: 0])
        XCTAssertTrue(answer.timedOut)
        XCTAssertEqual(frozen.lookups, 3)
    }
}
