import XCTest

final class AwaitedWindowsTests: XCTestCase {
    private func row(_ wid: CGWindowID, pid: pid_t = 7, title: String = "") -> WsRawWindow {
        WsRawWindow(wid: wid, pid: pid, attributes: 0, level: 0, spaceTypeMask: 0, title: title)
    }

    private func process(_ pid: pid_t, _ generation: UInt64 = 1) -> ProcessGeneration {
        ProcessGeneration(pid: pid, generation: generation)
    }

    private func wids(_ rows: [WsRawWindow]) -> [CGWindowID] { rows.map { $0.wid } }

    // MARK: - One read for every window of the app

    func testOneReadTakesEveryWindowWaitingOnTheApp() {
        let awaited = AwaitedWindows()
        [row(3), row(1), row(9, pid: 8), row(2)].forEach { awaited.add($0, generation: 1) }
        XCTAssertEqual(wids(awaited.take(process(7))), [1, 2, 3])
        XCTAssertEqual(wids(awaited.take(process(8))), [9])
    }

    func testTheLatestRowOfAWindowWins() {
        let awaited = AwaitedWindows()
        awaited.add(row(1, title: "created"), generation: 1)
        awaited.add(row(1, title: "ordered in"), generation: 1)
        XCTAssertEqual(awaited.take(process(7)).map { $0.title }, ["ordered in"])
    }

    func testAWindowArrivingDuringAReadWaitsForTheNextOne() {
        let awaited = AwaitedWindows()
        awaited.add(row(1), generation: 1)
        XCTAssertEqual(wids(awaited.take(process(7))), [1])
        awaited.add(row(2), generation: 1)
        XCTAssertEqual(wids(awaited.take(process(7))), [2])
        XCTAssertTrue(awaited.take(process(7)).isEmpty)
    }

    /// `AXCallScheduler` runs one call per key and keeps one more waiting, whatever arrives meanwhile.
    /// Random orders of arrival, read start and read end must never leave a window unread.
    func testOneWaitingReadIsEnoughForEveryArrival() {
        for _ in 0..<2_000 {
            let awaited = AwaitedWindows()
            var queued = false, reading = false, waiting = false
            var arrived = [CGWindowID](), read = [CGWindowID]()
            func start() { queued = false; reading = true; read += wids(awaited.take(process(7))) }
            func end() { reading = false; queued = waiting; waiting = false }
            while arrived.count < 12 || queued || reading {
                switch Int.random(in: 0..<3) {
                case 0 where arrived.count < 12:
                    arrived.append(CGWindowID(arrived.count + 1))
                    awaited.add(row(arrived.last!), generation: 1)
                    if queued || reading { waiting = true } else { queued = true }
                case 1 where queued: start()
                case 2 where reading: end()
                default: break
                }
            }
            XCTAssertEqual(read, arrived)
        }
    }

    func testArrivalsOnOneThreadAndReadsOnAnotherLoseNothing() {
        let awaited = AwaitedWindows()
        let all = CGWindowID(1)...5_000
        let added = expectation(description: "added")
        DispatchQueue.global().async {
            all.forEach { awaited.add(self.row($0), generation: 1) }
            added.fulfill()
        }
        var read = [CGWindowID]()
        while read.count < 2_500 { read += wids(awaited.take(process(7))) }
        wait(for: [added], timeout: 10)
        read += wids(awaited.take(process(7)))
        XCTAssertEqual(read, Array(all))
    }

    // MARK: - Windows that stop waiting

    func testAClosedWindowIsForgotten() {
        let awaited = AwaitedWindows()
        [row(1), row(2)].forEach { awaited.add($0, generation: 1) }
        awaited.forget(7, 1)
        XCTAssertEqual(wids(awaited.take(process(7))), [2])
    }

    func testAQuitAppIsForgotten() {
        let awaited = AwaitedWindows()
        [row(1), row(2), row(3, pid: 8)].forEach { awaited.add($0, generation: 1) }
        awaited.forget(7)
        XCTAssertTrue(awaited.take(process(7)).isEmpty)
        XCTAssertEqual(wids(awaited.take(process(8))), [3])
    }

    func testAnOldReadCannotTakeTheNewProcessWindows() {
        let awaited = AwaitedWindows()
        awaited.add(row(1), generation: 1)
        awaited.forget(7)
        awaited.add(row(2), generation: 2)
        XCTAssertTrue(awaited.take(process(7)).isEmpty)
        XCTAssertEqual(wids(awaited.take(process(7, 2))), [2])
    }

    func testDuplicatesCannotSpendTheThreePendingRetries() throws {
        var budget = AcquisitionRetries()
        for attempt in 1...3 {
            let retry = try XCTUnwrap(budget.schedule(1, pid: 7))
            XCTAssertEqual(retry.attempt, attempt)
            XCTAssertNil(budget.schedule(1, pid: 7))
            XCTAssertTrue(budget.begin(retry, for: 1))
            XCTAssertFalse(budget.begin(retry, for: 1))
        }
        XCTAssertNil(budget.schedule(1, pid: 7))
    }

    func testRemovalAndReuseInvalidateDelayedRetries() throws {
        var budget = AcquisitionRetries()
        let first = try XCTUnwrap(budget.schedule(1, pid: 7))
        budget.forget(1)
        let replacement = try XCTUnwrap(budget.schedule(1, pid: 7))
        XCTAssertFalse(budget.begin(first, for: 1))
        let other = try XCTUnwrap(budget.schedule(2, pid: 8))
        budget.forget(pid: 7)
        XCTAssertFalse(budget.begin(replacement, for: 1))
        XCTAssertTrue(budget.begin(other, for: 2))
        let next = try XCTUnwrap(budget.schedule(2, pid: 8))
        budget.retain([])
        XCTAssertFalse(budget.begin(next, for: 2))
    }
}
