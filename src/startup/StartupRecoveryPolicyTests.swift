import XCTest

final class StartupRecoveryPolicyTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: directory) }

    func testSixTimedRestartsWithGrowingDelaysThenTheWindow() throws {
        let delays = try (1...7).map { _ in try StartupRecoveryStore(directory: directory).recordFailure("keyboard", at: 0).retryDelay }
        XCTAssertEqual(delays, [1, 3, 5, 10, 20, 30, nil])
        for _ in 0..<4 {
            let record = try StartupRecoveryStore(directory: directory).recordFailure("keyboard", at: 0)
            XCTAssertEqual(record.failures, 7)
            XCTAssertNil(record.retryDelay)
        }
    }

    func testManualRetryStartsANewBudget() throws {
        let store = StartupRecoveryStore(directory: directory)
        for _ in 0..<7 { _ = try store.recordFailure("keyboard", at: 0) }
        XCTAssertTrue(try store.recordResume(at: 0))
        try store.retryManually(at: 0)
        let record = try StartupRecoveryStore(directory: directory).recordFailure("keyboard", at: 0)
        XCTAssertEqual(record.retryDelay, 1)
        XCTAssertEqual(record.resumes, 0)
    }

    func testOnlyUnchangedFailureCanBeClearedByAStableInstance() throws {
        let store = StartupRecoveryStore(directory: directory)
        let first = try store.recordFailure("keyboard", at: 0)
        let newer = try StartupRecoveryStore(directory: directory).recordFailure("keyboard", at: 0)
        try store.clear(ifUnchanged: first.generation)
        XCTAssertEqual(try store.read(), newer)
        try store.clear(ifUnchanged: newer.generation)
        XCTAssertNil(try store.read())
    }

    func testCorruptRecordDoesNotRestoreAutomaticRetries() throws {
        let store = StartupRecoveryStore(directory: directory)
        _ = try store.recordFailure("keyboard", at: 0)
        try Data("broken".utf8).write(to: directory.appendingPathComponent("startup-recovery.json"))
        XCTAssertThrowsError(try store.recordFailure("keyboard", at: 0))
        try store.retryManually(at: 0)
        XCTAssertEqual(try store.recordFailure("keyboard", at: 0).failures, 1)
    }

    func testOutOfRangeRecordFailsClosed() throws {
        let store = StartupRecoveryStore(directory: directory)
        _ = try store.recordFailure("keyboard", at: 0)
        let outOfRange = [-1, 0, 8, Int.max].map { StartupRecoveryRecord(failures: $0, generation: UUID()) }
            + [-1, 4, Int.max].map { StartupRecoveryRecord(failures: 1, resumes: $0, generation: UUID()) }
        for record in outOfRange {
            try JSONEncoder().encode(record).write(to: directory.appendingPathComponent("startup-recovery.json"))
            XCTAssertThrowsError(try store.recordFailure("keyboard", at: 0))
            XCTAssertThrowsError(try store.recordResume(at: 0))
        }
    }

    func testStorageFailureCannotAuthorizeARestart() throws {
        try Data().write(to: directory)
        XCTAssertThrowsError(try StartupRecoveryStore(directory: directory).recordFailure("keyboard", at: 0))
        XCTAssertThrowsError(try StartupRecoveryStore(directory: directory).recordResume(at: 0))
    }

    func testConcurrentInstancesCannotLoseFailureCounts() throws {
        let lock = NSLock()
        var records = [StartupRecoveryRecord]()
        var errors = [Error]()
        DispatchQueue.concurrentPerform(iterations: 12) { _ in
            do {
                let record = try StartupRecoveryStore(directory: directory).recordFailure("keyboard", at: 0)
                lock.lock(); records.append(record); lock.unlock()
            } catch { lock.lock(); errors.append(error); lock.unlock() }
        }
        XCTAssertTrue(errors.isEmpty)
        XCTAssertEqual(records.filter { $0.retryDelay != nil }.count, 6)
        XCTAssertEqual(try StartupRecoveryStore(directory: directory).read()?.failures, 7)
    }

    func testAPassingCheckRestartsAtMostThreeTimesPerEpisode() throws {
        let store = StartupRecoveryStore(directory: directory)
        for _ in 0..<7 { _ = try store.recordFailure("keyboard", at: 0) }
        let allowed = try (1...5).map { _ in try StartupRecoveryStore(directory: directory).recordResume(at: 0) }
        XCTAssertEqual(allowed, [true, true, true, false, false])
        XCTAssertEqual(try store.read()?.resumes, 3)
        XCTAssertEqual(try store.read()?.canResume, false)
    }

    func testAProcessRestartedByACheckThatFailsAgainGoesStraightToTheWindow() throws {
        let store = StartupRecoveryStore(directory: directory)
        for _ in 0..<7 { _ = try store.recordFailure("keyboard", at: 0) }
        XCTAssertTrue(try store.recordResume(at: 0))
        let record = try StartupRecoveryStore(directory: directory).recordFailure("keyboard", at: 0)
        XCTAssertNil(record.retryDelay)
        XCTAssertEqual(record.resumes, 1)
        XCTAssertTrue(record.canResume)
    }

    func testACheckCannotRestartWithoutARecordedFailure() throws {
        XCTAssertFalse(try StartupRecoveryStore(directory: directory).recordResume(at: 0))
        XCTAssertNil(try StartupRecoveryStore(directory: directory).read())
    }

    func testARestartAfterACheckReplacesTheGenerationAStableInstanceCaptured() throws {
        let store = StartupRecoveryStore(directory: directory)
        let failure = try store.recordFailure("keyboard", at: 0)
        XCTAssertTrue(try store.recordResume(at: 0))
        try store.clear(ifUnchanged: failure.generation)
        XCTAssertEqual(try store.read()?.resumes, 1)
    }

    func testARecordFromBeforeAutomaticRestartsCountsNoneUsed() throws {
        let store = StartupRecoveryStore(directory: directory)
        _ = try store.recordFailure("keyboard", at: 0)
        let generation = UUID()
        try Data(#"{"failures":3,"generation":"\#(generation.uuidString)"}"#.utf8).write(to: directory.appendingPathComponent("startup-recovery.json"))
        XCTAssertEqual(try store.read(), StartupRecoveryRecord(failures: 3, resumes: 0, generation: generation))
        XCTAssertEqual(try store.recordFailure("keyboard", at: 0).retryDelay, 10)
    }

    func testTheWindowChecksEveryFiveSecondsForTwoMinutesThenEveryMinute() {
        XCTAssertEqual((0..<24).map { StartupRecoveryPolicy.checkDelay(after: $0) }, Array(repeating: 5, count: 24))
        XCTAssertEqual(StartupRecoveryPolicy.checkDelay(after: 24), 60)
        XCTAssertEqual(StartupRecoveryPolicy.checkDelay(after: 10_000), 60)
    }

    func testTheLogNamesEachFailureAndWhatFollowedWithSecondsOfUptime() throws {
        let store = StartupRecoveryStore(directory: directory)
        _ = try store.recordFailure("keyboard", at: 41.7)
        for uptime in 43...47 { _ = try StartupRecoveryStore(directory: directory).recordFailure("mouse", at: TimeInterval(uptime)) }
        _ = try store.recordFailure("accessibility revoked", at: 120)
        XCTAssertTrue(try store.recordResume(at: 126))
        _ = try store.recordStart(at: 131)
        try store.retryManually(at: 140)
        XCTAssertEqual(store.history(), """
            uptime 41s: failure 1: keyboard; restart in 1s
            uptime 43s: failure 2: mouse; restart in 3s
            uptime 44s: failure 3: mouse; restart in 5s
            uptime 45s: failure 4: mouse; restart in 10s
            uptime 46s: failure 5: mouse; restart in 20s
            uptime 47s: failure 6: mouse; restart in 30s
            uptime 120s: failure 7: accessibility revoked; window shown
            uptime 126s: input works again; restart 1 of 3
            uptime 131s: started after failure 7
            uptime 140s: Try again

            """)
    }

    func testTheLogSurvivesTryAgainAndTheStableClear() throws {
        let store = StartupRecoveryStore(directory: directory)
        let record = try store.recordFailure("escape", at: 10)
        try store.clear(ifUnchanged: record.generation)
        _ = try store.recordFailure("scroll", at: 20)
        try store.retryManually(at: 30)
        XCTAssertNil(try store.read())
        XCTAssertEqual(store.history()?.split(separator: "\n").count, 3)
    }

    func testOnlyAStartupThatFollowsAFailureIsLogged() throws {
        let store = StartupRecoveryStore(directory: directory)
        XCTAssertNil(try store.recordStart(at: 5))
        XCTAssertNil(store.history())
        let failure = try store.recordFailure("trackpad", at: 6)
        XCTAssertEqual(try store.recordStart(at: 9), failure)
        XCTAssertEqual(store.history()?.split(separator: "\n").last, "uptime 9s: started after failure 1")
    }

    func testTheLogKeepsItsLatest100Lines() throws {
        let store = StartupRecoveryStore(directory: directory)
        for uptime in 0..<150 { try store.retryManually(at: TimeInterval(uptime)) }
        let lines = store.history()?.split(separator: "\n") ?? []
        XCTAssertEqual(lines.count, StartupRecoveryStore.historyLimit)
        XCTAssertEqual(lines.first, "uptime 50s: Try again")
        XCTAssertEqual(lines.last, "uptime 149s: Try again")
    }

    func testAnUnwritableLogNeverChangesTheBudget() throws {
        let store = StartupRecoveryStore(directory: directory)
        try FileManager.default.createDirectory(at: store.historyURL, withIntermediateDirectories: true)
        XCTAssertEqual(try store.recordFailure("keyboard", at: 1).retryDelay, 1)
        XCTAssertEqual(try store.recordFailure("keyboard", at: 2).retryDelay, 3)
        XCTAssertNil(store.history())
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
