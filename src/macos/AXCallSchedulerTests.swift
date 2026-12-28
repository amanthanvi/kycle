import XCTest

final class AXCallSchedulerTests: XCTestCase {
    private final class Gate {
        private let condition = NSCondition()
        private var open = false

        func awaitRelease() -> Bool {
            let deadline = Date(timeIntervalSinceNow: 5)
            condition.lock()
            defer { condition.unlock() }
            while !open {
                guard condition.wait(until: deadline) else { return false }
            }
            return true
        }

        func release() {
            condition.lock()
            open = true
            condition.broadcast()
            condition.unlock()
        }
    }

    private let scheduler = AXCallScheduler.shared
    private let pid: pid_t = 146

    override func tearDown() {
        scheduler.removeCalls(for: pid)
        super.tearDown()
    }

    private func drain() {
        scheduler.axQueryFirstTryQueue.waitUntilAllOperationsAreFinished()
        scheduler.axQueryScanQueue.waitUntilAllOperationsAreFinished()
        scheduler.axQueryRetryQueue.waitUntilAllOperationsAreFinished()
    }

    private func assertNextLane(_ expected: OperationQueue, file: StaticString = #filePath, line: UInt = #line) {
        let ran = expectation(description: "probe ran")
        scheduler.schedule(key: "probe", pid: pid) {
            XCTAssertTrue(OperationQueue.current === expected, file: file, line: line)
            ran.fulfill()
            throw AxError.noAnswer
        }
        wait(for: [ran], timeout: 5)
        drain()
    }

    func testOnlyAnActualReplyEndsQuarantine() {
        for key in ["axobs-146-created", "pid-146-surface-acquire", "wid-7-ax-end", "axobs-title-146"] {
            scheduler.schedule(key: key, pid: pid) {
                AxCallReplies.record(.cannotComplete)
                AxCallReplies.record(.invalidUIElement)
            }
            drain()
            assertNextLane(scheduler.axQueryRetryQueue)
        }
        scheduler.schedule(key: "no-work", pid: pid) {}
        drain()
        assertNextLane(scheduler.axQueryRetryQueue)
        scheduler.schedule(key: "recovered", pid: pid) { AxCallReplies.record(.success) }
        drain()
        assertNextLane(scheduler.axQueryFirstTryQueue)
    }

    func testPartialAnswerQueuesFollowUpOnRetryBeforeTheParentReturns() {
        let ran = expectation(description: "follow-up ran")
        scheduler.schedule(key: "acquire", pid: pid, scan: true) { [self] in
            AxCallReplies.record(.success)
            AxCallReplies.record(.cannotComplete)
            scheduler.schedule(key: "wid-7-generic", pid: pid, scan: true) { [self] in
                XCTAssertTrue(OperationQueue.current === scheduler.axQueryRetryQueue)
                ran.fulfill()
                throw AxError.noAnswer
            }
            throw AxError.timedOutCallerRetries
        }
        wait(for: [ran], timeout: 5)
        drain()
    }

    func testAQueuedReadMovesToRetryWhenAnotherWorkerTimesOut() {
        scheduler.axQueryScanQueue.isSuspended = true
        let ran = expectation(description: "queued read ran")
        scheduler.schedule(key: "scan", pid: pid, scan: true) { [self] in
            XCTAssertTrue(OperationQueue.current === scheduler.axQueryRetryQueue)
            ran.fulfill()
        }
        scheduler.schedule(key: "observer", pid: pid) { AxCallReplies.record(.cannotComplete) }
        scheduler.axQueryFirstTryQueue.waitUntilAllOperationsAreFinished()
        scheduler.axQueryScanQueue.isSuspended = false
        wait(for: [ran], timeout: 5)
        drain()
    }

    func testRemovingOneKeyDoesNotDiscardAnotherKeyForThatApp() {
        scheduler.axQueryScanQueue.isSuspended = true
        scheduler.schedule(key: "removed", pid: pid, scan: true) { XCTFail("removed call ran") }
        let ran = expectation(description: "sibling ran")
        scheduler.schedule(key: "sibling", pid: pid, scan: true) { ran.fulfill() }
        scheduler.removeEntry(key: "removed")
        scheduler.axQueryScanQueue.isSuspended = false
        wait(for: [ran], timeout: 5)
        drain()
    }

    func testStaleSuccessCannotClearANewerTimeout() {
        let started = expectation(description: "worker started")
        let resume = Gate()
        scheduler.schedule(key: "slow", pid: pid) {
            AxCallReplies.record(.success)
            started.fulfill()
            XCTAssertTrue(resume.awaitRelease())
        }
        wait(for: [started], timeout: 5)
        scheduler.schedule(key: "second", pid: pid, scan: true) { throw AxError.timedOutCallerRetries }
        scheduler.axQueryScanQueue.waitUntilAllOperationsAreFinished()
        resume.release()
        drain()
        assertNextLane(scheduler.axQueryRetryQueue)
    }

    func testQuitDropsParkedKeysAndLateResultsBeforePidReuse() {
        let started = expectation(description: "worker started")
        let resume = Gate()
        started.expectedFulfillmentCount = 3
        for i in 1...3 {
            scheduler.schedule(key: "axobs-wid-146-\(i)", pid: pid) { [self] in
                started.fulfill()
                XCTAssertTrue(resume.awaitRelease())
                scheduler.schedule(key: "stale-child", pid: pid) { XCTFail("late child ran") }
                throw AxError.timedOutCallerRetries
            }
        }
        wait(for: [started], timeout: 5)
        let keys = ["axobs-tab-146", "wid-99-generic", "axobs-146-windowCreated"]
        for key in keys {
            scheduler.schedule(key: key, pid: pid, scan: true) { XCTFail("abandoned call ran") }
        }
        scheduler.axQueryScanQueue.waitUntilAllOperationsAreFinished()
        scheduler.removeCalls(for: pid)
        let ran = expectation(description: "replacement calls ran")
        ran.expectedFulfillmentCount = keys.count
        for key in keys { scheduler.schedule(key: key, pid: pid) { ran.fulfill() } }
        resume.release()
        wait(for: [ran], timeout: 5)
        drain()
        XCTAssertEqual(scheduler.pendingCallCount, 0)
        assertNextLane(scheduler.axQueryFirstTryQueue)
    }
}
