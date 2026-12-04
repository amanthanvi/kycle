import XCTest

final class StartupRecoveryPolicyTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: directory) }

    func testSixTimedRestartsWithGrowingDelaysThenTheWindow() throws {
        let delays = try (1...7).map { _ in try StartupRecoveryStore(directory: directory).recordFailure().retryDelay }
        XCTAssertEqual(delays, [1, 3, 5, 10, 20, 30, nil])
        for _ in 0..<4 {
            let record = try StartupRecoveryStore(directory: directory).recordFailure()
            XCTAssertEqual(record.failures, 7)
            XCTAssertNil(record.retryDelay)
        }
    }

    func testManualRetryStartsANewBudget() throws {
        let store = StartupRecoveryStore(directory: directory)
        for _ in 0..<7 { _ = try store.recordFailure() }
        XCTAssertTrue(try store.recordResume())
        try store.retryManually()
        let record = try StartupRecoveryStore(directory: directory).recordFailure()
        XCTAssertEqual(record.retryDelay, 1)
        XCTAssertEqual(record.resumes, 0)
    }

    func testOnlyUnchangedFailureCanBeClearedByAStableInstance() throws {
        let store = StartupRecoveryStore(directory: directory)
        let first = try store.recordFailure()
        let newer = try StartupRecoveryStore(directory: directory).recordFailure()
        try store.clear(ifUnchanged: first.generation)
        XCTAssertEqual(try store.read(), newer)
        try store.clear(ifUnchanged: newer.generation)
        XCTAssertNil(try store.read())
    }

    func testCorruptRecordDoesNotRestoreAutomaticRetries() throws {
        let store = StartupRecoveryStore(directory: directory)
        _ = try store.recordFailure()
        try Data("broken".utf8).write(to: directory.appendingPathComponent("startup-recovery.json"))
        XCTAssertThrowsError(try store.recordFailure())
        try store.retryManually()
        XCTAssertEqual(try store.recordFailure().failures, 1)
    }

    func testOutOfRangeRecordFailsClosed() throws {
        let store = StartupRecoveryStore(directory: directory)
        _ = try store.recordFailure()
        let outOfRange = [-1, 0, 8, Int.max].map { StartupRecoveryRecord(failures: $0, generation: UUID()) }
            + [-1, 4, Int.max].map { StartupRecoveryRecord(failures: 1, resumes: $0, generation: UUID()) }
        for record in outOfRange {
            try JSONEncoder().encode(record).write(to: directory.appendingPathComponent("startup-recovery.json"))
            XCTAssertThrowsError(try store.recordFailure())
            XCTAssertThrowsError(try store.recordResume())
        }
    }

    func testStorageFailureCannotAuthorizeARestart() throws {
        try Data().write(to: directory)
        XCTAssertThrowsError(try StartupRecoveryStore(directory: directory).recordFailure())
        XCTAssertThrowsError(try StartupRecoveryStore(directory: directory).recordResume())
    }

    func testConcurrentInstancesCannotLoseFailureCounts() throws {
        let lock = NSLock()
        var records = [StartupRecoveryRecord]()
        var errors = [Error]()
        DispatchQueue.concurrentPerform(iterations: 12) { _ in
            do {
                let record = try StartupRecoveryStore(directory: directory).recordFailure()
                lock.lock(); records.append(record); lock.unlock()
            } catch { lock.lock(); errors.append(error); lock.unlock() }
        }
        XCTAssertTrue(errors.isEmpty)
        XCTAssertEqual(records.filter { $0.retryDelay != nil }.count, 6)
        XCTAssertEqual(try StartupRecoveryStore(directory: directory).read()?.failures, 7)
    }

    func testAPassingCheckRestartsAtMostThreeTimesPerEpisode() throws {
        let store = StartupRecoveryStore(directory: directory)
        for _ in 0..<7 { _ = try store.recordFailure() }
        let allowed = try (1...5).map { _ in try StartupRecoveryStore(directory: directory).recordResume() }
        XCTAssertEqual(allowed, [true, true, true, false, false])
        XCTAssertEqual(try store.read()?.resumes, 3)
        XCTAssertEqual(try store.read()?.canResume, false)
    }

    func testAProcessRestartedByACheckThatFailsAgainGoesStraightToTheWindow() throws {
        let store = StartupRecoveryStore(directory: directory)
        for _ in 0..<7 { _ = try store.recordFailure() }
        XCTAssertTrue(try store.recordResume())
        let record = try StartupRecoveryStore(directory: directory).recordFailure()
        XCTAssertNil(record.retryDelay)
        XCTAssertEqual(record.resumes, 1)
        XCTAssertTrue(record.canResume)
    }

    func testACheckCannotRestartWithoutARecordedFailure() throws {
        XCTAssertFalse(try StartupRecoveryStore(directory: directory).recordResume())
        XCTAssertNil(try StartupRecoveryStore(directory: directory).read())
    }

    func testARestartAfterACheckReplacesTheGenerationAStableInstanceCaptured() throws {
        let store = StartupRecoveryStore(directory: directory)
        let failure = try store.recordFailure()
        XCTAssertTrue(try store.recordResume())
        try store.clear(ifUnchanged: failure.generation)
        XCTAssertEqual(try store.read()?.resumes, 1)
    }

    func testARecordFromBeforeAutomaticRestartsCountsNoneUsed() throws {
        let store = StartupRecoveryStore(directory: directory)
        _ = try store.recordFailure()
        let generation = UUID()
        try Data(#"{"failures":3,"generation":"\#(generation.uuidString)"}"#.utf8).write(to: directory.appendingPathComponent("startup-recovery.json"))
        XCTAssertEqual(try store.read(), StartupRecoveryRecord(failures: 3, resumes: 0, generation: generation))
        XCTAssertEqual(try store.recordFailure().retryDelay, 10)
    }

    func testTheWindowChecksEveryFiveSecondsForTwoMinutesThenEveryMinute() {
        XCTAssertEqual((0..<24).map { StartupRecoveryPolicy.checkDelay(after: $0) }, Array(repeating: 5, count: 24))
        XCTAssertEqual(StartupRecoveryPolicy.checkDelay(after: 24), 60)
        XCTAssertEqual(StartupRecoveryPolicy.checkDelay(after: 10_000), 60)
    }

    func testRepeatedFailureNotificationsAreHandledOncePerProcess() {
        var policy = StartupRecoveryPolicy()
        XCTAssertTrue(policy.beginFailure())
        XCTAssertFalse(policy.beginFailure())
        policy.becameReady(at: 0)
        XCTAssertFalse(policy.canClear(at: 1000))
    }

    func testClearNeedsOneMinuteAfterReadyNotAfterProcessLaunch() {
        var policy = StartupRecoveryPolicy()
        XCTAssertFalse(policy.canClear(at: 1000))
        policy.becameReady(at: 1000)
        XCTAssertFalse(policy.canClear(at: 1059.99))
        XCTAssertTrue(policy.canClear(at: 1060))
        XCTAssertFalse(policy.canClear(at: 900))
    }

    func testFailureDuringTheStableIntervalCancelsReset() {
        var policy = StartupRecoveryPolicy()
        policy.becameReady(at: 100)
        XCTAssertTrue(policy.beginFailure())
        XCTAssertFalse(policy.canClear(at: 160))
    }
}
