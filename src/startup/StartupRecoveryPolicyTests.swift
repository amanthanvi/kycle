import XCTest

final class StartupRecoveryPolicyTests: XCTestCase {
    private let boot = "11111111-2222-3333-4444-555555555555"
    private let nextBoot = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
    private var directory: URL!
    private var recordURL: URL { directory.appendingPathComponent("startup-recovery-2.json") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: directory) }

    private func makeStore(_ boot: String? = nil) -> StartupRecoveryStore {
        StartupRecoveryStore(directory: directory, boot: boot ?? self.boot)
    }

    private func failUntilWindow(_ store: StartupRecoveryStore) throws -> StartupRecoveryRecord {
        var record = try store.recordFailure("keyboard", at: 0)
        while record.retryDelay != nil { record = try store.recordFailure("keyboard", at: 0) }
        return record
    }

    private func lines(_ store: StartupRecoveryStore) -> [String] {
        store.history()?.split(separator: "\n").map(String.init) ?? []
    }

    // MARK: - A. Persisted budget

    func testSixTimedRestartsWithGrowingDelaysThenTheWindow() throws {
        let delays = try (1...7).map { _ in try makeStore().recordFailure("keyboard", at: 0).retryDelay }
        XCTAssertEqual(delays, [1, 3, 5, 10, 20, 30, nil])
        for _ in 0..<4 {
            let record = try makeStore().recordFailure("keyboard", at: 0)
            XCTAssertEqual(record.failures, 7)
            XCTAssertNil(record.retryDelay)
        }
    }

    func testTryAgainStartsAnEpisodeOfTwoTimedRestarts() throws {
        let store = makeStore()
        let window = try failUntilWindow(store)
        XCTAssertTrue(try store.recordResume(of: window.generation, at: 0))
        try store.retryManually(at: 0)
        XCTAssertEqual(try store.read()?.failures, 0)
        let records = try (1...4).map { _ in try makeStore().recordFailure("keyboard", at: 0) }
        XCTAssertEqual(records.map { $0.retryDelay }, [1, 3, nil, nil])
        XCTAssertEqual(records.map { $0.resumes }, [0, 0, 0, 0])
        XCTAssertEqual(records.last?.failures, 3)
    }

    func testAnEpisodeAfterTryAgainRestartsByItselfAtMostFiveTimes() throws {
        let store = makeStore()
        try store.retryManually(at: 0)
        var restarts = 0
        for _ in 0..<12 {
            let record = try store.recordFailure("keyboard", at: 0)
            if record.retryDelay != nil { restarts += 1; continue }
            if try store.recordResume(of: record.generation, at: 0) { restarts += 1 }
        }
        XCTAssertEqual(restarts, 5)
    }

    func testOnlyUnchangedFailureCanBeClearedByAStableInstance() throws {
        let store = makeStore()
        let first = try store.recordFailure("keyboard", at: 0)
        let newer = try makeStore().recordFailure("keyboard", at: 0)
        try store.clear(.record(first.generation), at: 0)
        XCTAssertEqual(try store.read(), newer)
        try store.clear(.record(newer.generation), at: 0)
        XCTAssertNil(try store.read())
    }

    func testCorruptRecordDoesNotRestoreAutomaticRetries() throws {
        let store = makeStore()
        let window = try failUntilWindow(store)
        try Data("broken".utf8).write(to: recordURL)
        XCTAssertThrowsError(try store.recordFailure("keyboard", at: 0))
        XCTAssertThrowsError(try store.recordResume(of: window.generation, at: 0))
        try store.retryManually(at: 0)
        XCTAssertEqual(try store.recordFailure("keyboard", at: 0).failures, 1)
    }

    func testOutOfRangeRecordFailsClosed() throws {
        let store = makeStore()
        let window = try failUntilWindow(store)
        let outOfRange = [-1, 0, 8, Int.max].map { StartupRecoveryRecord(failures: $0, generation: window.generation, boot: boot) }
            + [-1, 4, Int.max].map { StartupRecoveryRecord(failures: 7, resumes: $0, generation: window.generation, boot: boot) }
            + [-1, 4].map { StartupRecoveryRecord(failures: $0, generation: window.generation, boot: boot, afterTryAgain: true) }
        for record in outOfRange {
            try JSONEncoder().encode(record).write(to: recordURL)
            XCTAssertThrowsError(try store.recordFailure("keyboard", at: 0))
            XCTAssertThrowsError(try store.recordResume(of: window.generation, at: 0))
        }
    }

    func testStorageFailureCannotAuthorizeARestart() throws {
        try Data().write(to: directory)
        XCTAssertThrowsError(try makeStore().recordFailure("keyboard", at: 0))
        XCTAssertThrowsError(try makeStore().recordResume(of: UUID(), at: 0))
        XCTAssertThrowsError(try makeStore().retryManually(at: 0))
    }

    func testALockErrorCarriesItsOwnCode() throws {
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("startup-recovery.lock"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try makeStore().recordFailure("keyboard", at: 0)) { XCTAssertEqual(($0 as? POSIXError)?.code, .EISDIR) }
    }

    func testConcurrentInstancesCannotLoseFailureCounts() throws {
        let lock = NSLock()
        var records = [StartupRecoveryRecord]()
        var errors = [Error]()
        DispatchQueue.concurrentPerform(iterations: 12) { _ in
            do {
                let record = try makeStore().recordFailure("keyboard", at: 0)
                lock.lock(); records.append(record); lock.unlock()
            } catch { lock.lock(); errors.append(error); lock.unlock() }
        }
        XCTAssertTrue(errors.isEmpty)
        XCTAssertEqual(records.filter { $0.retryDelay != nil }.count, 6)
        XCTAssertEqual(try makeStore().read()?.failures, 7)
    }

    // MARK: - B. Boots and versions

    func testARecordFromAnotherBootIsNoRecord() throws {
        let store = makeStore()
        for _ in 0..<StartupRecoveryRecord.maxResumes {
            XCTAssertTrue(try store.recordResume(of: try failUntilWindow(store).generation, at: 0))
        }
        XCTAssertNil(try makeStore(nextBoot).read())
        let record = try makeStore(nextBoot).recordFailure("keyboard", at: 0)
        XCTAssertEqual(record.retryDelay, 1)
        XCTAssertEqual(record.resumes, 0)
    }

    func testANewBootAfterTryAgainStartsAnOrdinaryEpisode() throws {
        try makeStore().retryManually(at: 0)
        XCTAssertEqual(try makeStore().recordFailure("keyboard", at: 0).retryDelay, 1)
        let delays = try (1...7).map { _ in try makeStore(nextBoot).recordFailure("keyboard", at: 0).retryDelay }
        XCTAssertEqual(delays, [1, 3, 5, 10, 20, 30, nil])
    }

    func testVersion100sRecordIsNeitherReadNorLeftBehind() throws {
        let legacy = directory.appendingPathComponent("startup-recovery.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(#"{"failures":3,"generation":"\#(UUID().uuidString)"}"#.utf8).write(to: legacy)
        XCTAssertNil(try makeStore().read())
        let record = try makeStore().recordFailure("keyboard", at: 0)
        XCTAssertEqual(record.retryDelay, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
        try Data("{}".utf8).write(to: legacy)
        try makeStore().clear(.record(record.generation), at: 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordURL.path))
    }

    func testAFolderWhere100KeptItsRecordIsLeftAlone() throws {
        let sentinel = directory.appendingPathComponent("startup-recovery.json/kept")
        try FileManager.default.createDirectory(at: sentinel.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: sentinel)
        XCTAssertEqual(try makeStore().recordFailure("keyboard", at: 0).retryDelay, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentinel.path))
    }

    func testThisBootCanBeRead() {
        XCTAssertNotNil(UUID(uuidString: StartupRecoveryStore.currentBoot))
        XCTAssertEqual(StartupRecoveryStore(directory: directory).boot, StartupRecoveryStore.currentBoot)
    }

    // MARK: - C. Restarts after a passing check

    func testAPassingCheckRestartsAtMostThreeTimesPerEpisode() throws {
        let store = makeStore()
        for _ in 0..<StartupRecoveryRecord.maxResumes {
            XCTAssertTrue(try makeStore().recordResume(of: try failUntilWindow(store).generation, at: 0))
        }
        let window = try store.recordFailure("keyboard", at: 0)
        XCTAssertFalse(window.canResume)
        XCTAssertFalse(try store.recordResume(of: window.generation, at: 0))
        XCTAssertEqual(try store.read()?.resumes, 3)
        XCTAssertEqual(lines(store).last?.hasSuffix("input works again; no restart: none left"), true)
    }

    func testAProcessRestartedByACheckThatFailsAgainGoesStraightToTheWindow() throws {
        let store = makeStore()
        XCTAssertTrue(try store.recordResume(of: try failUntilWindow(store).generation, at: 0))
        let record = try makeStore().recordFailure("keyboard", at: 0)
        XCTAssertNil(record.retryDelay)
        XCTAssertEqual(record.resumes, 1)
        XCTAssertTrue(record.canResume)
    }

    func testACheckCannotRestartWithoutARecordedFailure() throws {
        XCTAssertFalse(try makeStore().recordResume(of: UUID(), at: 0))
        XCTAssertNil(try makeStore().read())
    }

    func testACheckSpendsARestartOnlyForItsOwnWindow() throws {
        let window = try failUntilWindow(makeStore())
        let newer = try makeStore().recordFailure("keyboard", at: 0)
        XCTAssertFalse(try makeStore().recordResume(of: window.generation, at: 0))
        XCTAssertTrue(try makeStore().recordResume(of: newer.generation, at: 0))
        try makeStore().retryManually(at: 0)
        _ = try makeStore().recordFailure("keyboard", at: 0)
        XCTAssertFalse(try makeStore().recordResume(of: window.generation, at: 0))
        let next = try makeStore().recordFailure("keyboard", at: 0)
        XCTAssertEqual(next.retryDelay, 3)
        XCTAssertEqual(next.resumes, 0)
    }

    func testACheckBeforeTheWindowIsRefused() throws {
        let first = try makeStore().recordFailure("keyboard", at: 0)
        XCTAssertFalse(try makeStore().recordResume(of: first.generation, at: 0))
        XCTAssertEqual(try makeStore().read()?.resumes, 0)
    }

    func testConcurrentChecksCannotSpendMoreThanThreeRestarts() throws {
        let window = try failUntilWindow(makeStore())
        let lock = NSLock()
        var granted = 0
        DispatchQueue.concurrentPerform(iterations: 12) { _ in
            for _ in 0..<4 {
                guard let record = try? makeStore().recordFailure("keyboard", at: 0),
                      (try? makeStore().recordResume(of: record.generation, at: 0)) == true else { continue }
                lock.lock(); granted += 1; lock.unlock()
            }
        }
        XCTAssertFalse(try makeStore().recordResume(of: window.generation, at: 0))
        XCTAssertLessThanOrEqual(granted, 3)
        XCTAssertEqual(try makeStore().read()?.resumes, granted)
        while try makeStore().recordResume(of: try makeStore().recordFailure("keyboard", at: 0).generation, at: 0) { granted += 1 }
        XCTAssertEqual(granted, 3)
    }

    func testTwelveChecksForTheSameWindowGrantExactlyOneRestart() throws {
        let window = try failUntilWindow(makeStore())
        let lock = NSLock()
        var granted = 0
        var refused = 0
        DispatchQueue.concurrentPerform(iterations: 12) { _ in
            let result = (try? makeStore().recordResume(of: window.generation, at: 0)) == true
            lock.lock(); if result { granted += 1 } else { refused += 1 }; lock.unlock()
        }
        XCTAssertEqual(granted, 1)
        XCTAssertEqual(refused, 11)
        XCTAssertEqual(try makeStore().read()?.resumes, 1)
    }

    func testARestartAfterACheckReplacesTheGenerationAStableInstanceCaptured() throws {
        let store = makeStore()
        let window = try failUntilWindow(store)
        XCTAssertTrue(try store.recordResume(of: window.generation, at: 0))
        try store.clear(.record(window.generation), at: 0)
        XCTAssertEqual(try store.read()?.resumes, 1)
    }

    func testTheWindowChecksEveryFiveSecondsForTwoMinutesThenEveryMinute() {
        XCTAssertEqual((0..<24).map { StartupRecoveryPolicy.checkDelay(after: $0) }, Array(repeating: 5, count: 24))
        XCTAssertEqual(StartupRecoveryPolicy.checkDelay(after: 24), 60)
        XCTAssertEqual(StartupRecoveryPolicy.checkDelay(after: 10_000), 60)
    }

    func testAWindowBroughtBackByACheckWaitsAMinutePerRestartSpent() {
        XCTAssertEqual((0...3).map { StartupRecoveryPolicy.checkDelay(after: 0, resumes: $0) }, [5, 60, 120, 180])
        XCTAssertEqual(StartupRecoveryPolicy.checkDelay(after: 1, resumes: 2), 5)
        XCTAssertEqual(StartupRecoveryPolicy.checkDelay(after: 24, resumes: 2), 60)
    }

    // MARK: - D. The coordinator's decisions

    func testAfterAFailureOnlyTheWindowOfARecordWithARestartLeftChecks() {
        let timed = StartupRecoveryRecord(failures: 1, generation: UUID(), boot: boot)
        let window = StartupRecoveryRecord(failures: 7, generation: UUID(), boot: boot)
        let spent = StartupRecoveryRecord(failures: 7, resumes: 3, generation: UUID(), boot: boot)
        let tryAgain = StartupRecoveryRecord(failures: 0, generation: UUID(), boot: boot, afterTryAgain: true)
        let decisions = [nil, timed, window, spent, tryAgain].map { StartupRecoveryPolicy.afterFailure($0) }
        XCTAssertEqual(decisions.map { $0.delay }, [nil, 1, nil, nil, nil])
        XCTAssertEqual(decisions.map { $0.checks }, [false, false, true, false, false])
    }

    func testAWindowStopsCheckingOnceItsRecordIsSuperseded() {
        let generation = UUID()
        let own = StartupRecoveryRecord(failures: 7, resumes: 2, generation: generation, boot: boot)
        var replaced = own
        replaced.generation = UUID()
        var spent = own
        spent.resumes = 3
        var tryAgain = own
        tryAgain.failures = 0
        tryAgain.afterTryAgain = true
        XCTAssertTrue(StartupRecoveryPolicy.stillChecks(own, for: generation))
        XCTAssertEqual([nil, replaced, spent, tryAgain].map { StartupRecoveryPolicy.stillChecks($0, for: generation) }, [false, false, false, false])
    }

    func testAFailureThatIsNotATapIsCheckedByAccessibilityAlone() {
        var tapsTried = 0
        let accepted: () -> Bool = { tapsTried += 1; return true }
        let refused: () -> Bool = { tapsTried += 1; return false }
        XCTAssertEqual(StartupRecoveryPolicy.check(accessibility: { true }, tap: nil), .works)
        XCTAssertEqual(StartupRecoveryPolicy.check(accessibility: { false }, tap: nil), .accessibilityNotGranted)
        XCTAssertEqual(StartupRecoveryPolicy.check(accessibility: { false }, tap: accepted), .accessibilityNotGranted)
        XCTAssertEqual(tapsTried, 0)
        XCTAssertEqual(StartupRecoveryPolicy.check(accessibility: { true }, tap: refused), .tapRefused)
        XCTAssertEqual(StartupRecoveryPolicy.check(accessibility: { true }, tap: accepted), .works)
    }

    func testAPassingCheckRestartsOnlyWhenTheStoreGrantsIt() {
        var asked = 0
        XCTAssertEqual(StartupRecoveryPolicy.afterCheck(.tapRefused) { asked += 1; return true }, .checkAgain)
        XCTAssertEqual(StartupRecoveryPolicy.afterCheck(.accessibilityNotGranted) { asked += 1; return true }, .checkAgain)
        XCTAssertEqual(asked, 0)
        XCTAssertEqual(StartupRecoveryPolicy.afterCheck(.works) { true }, .restart)
        XCTAssertEqual(StartupRecoveryPolicy.afterCheck(.works) { false }, .stop)
        XCTAssertEqual(StartupRecoveryPolicy.afterCheck(.works) { throw CocoaError(.fileWriteUnknown) }, .stop)
    }

    func testOnlyTheFirstFailingCheckAndEachChangeOfReasonIsLogged() {
        let results: [StartupRecoveryCheck] = [.tapRefused, .tapRefused, .accessibilityNotGranted, .accessibilityNotGranted, .tapRefused, .works]
        var previous: StartupRecoveryCheck?
        var notes = [String?]()
        for result in results {
            notes.append(StartupRecoveryPolicy.checkNote(result, after: previous))
            previous = result
        }
        XCTAssertEqual(notes, ["check: tap refused", nil, "check: accessibility not granted", nil, "check: tap refused", nil])
    }

    // MARK: - E. Log

    func testTheLogNamesEachFailureAndWhatFollowedWithSecondsOfUptime() throws {
        let store = makeStore()
        _ = try store.recordFailure("keyboard", at: 41.7)
        for uptime in 43...47 { _ = try makeStore().recordFailure("mouse", at: TimeInterval(uptime)) }
        let window = try store.recordFailure("accessibility revoked", at: 120)
        XCTAssertTrue(try store.recordResume(of: window.generation, at: 126))
        _ = try store.recordStart(at: 131)
        try store.retryManually(at: 140)
        _ = try store.recordStart(at: 142)
        XCTAssertEqual(store.history(), """
            boot 11111111 uptime 41s: failure 1: keyboard; restart in 1s
            boot 11111111 uptime 43s: failure 2: mouse; restart in 3s
            boot 11111111 uptime 44s: failure 3: mouse; restart in 5s
            boot 11111111 uptime 45s: failure 4: mouse; restart in 10s
            boot 11111111 uptime 46s: failure 5: mouse; restart in 20s
            boot 11111111 uptime 47s: failure 6: mouse; restart in 30s
            boot 11111111 uptime 120s: failure 7: accessibility revoked; window requested
            boot 11111111 uptime 126s: input works again; restart 1 of 3 granted
            boot 11111111 uptime 131s: started after failure 7
            boot 11111111 uptime 140s: Try again
            boot 11111111 uptime 142s: started after Try again

            """)
    }

    func testEachLineNamesItsBoot() throws {
        _ = try makeStore().recordFailure("keyboard", at: 500)
        _ = try makeStore(nextBoot).recordFailure("escape", at: 900)
        XCTAssertEqual(lines(makeStore()), ["boot 11111111 uptime 500s: failure 1: keyboard; restart in 1s",
                                        "boot aaaaaaaa uptime 900s: failure 1: escape; restart in 1s"])
    }

    func testAFailureWhoseRecordIsUnusableIsStillLogged() throws {
        let store = makeStore()
        let window = try failUntilWindow(store)
        try Data("broken".utf8).write(to: recordURL)
        XCTAssertThrowsError(try store.recordFailure("escape", at: 50))
        XCTAssertThrowsError(try store.recordResume(of: window.generation, at: 51))
        try FileManager.default.removeItem(at: recordURL)
        try FileManager.default.createDirectory(at: recordURL, withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.retryManually(at: 52))
        XCTAssertEqual(Array(lines(store).suffix(3)), ["boot 11111111 uptime 50s: failure ?: escape; record unreadable; window requested",
                                                       "boot 11111111 uptime 51s: input works again; record unreadable; no restart",
                                                       "boot 11111111 uptime 52s: Try again; record unwritable; no restart"])
    }

    func testARecordThatCannotBeWrittenIsStillLoggedForAFailureAndARestart() throws {
        let store = makeStore()
        let window = try failUntilWindow(store)
        XCTAssertEqual(chflags(recordURL.path, UInt32(UF_IMMUTABLE)), 0)
        defer { chflags(recordURL.path, 0) }
        XCTAssertThrowsError(try store.recordFailure("mouse", at: 60))
        XCTAssertThrowsError(try store.recordResume(of: window.generation, at: 61))
        XCTAssertEqual(try store.read(), window)
        XCTAssertEqual(Array(lines(store).suffix(2)), ["boot 11111111 uptime 60s: failure ?: mouse; record unwritable; window requested",
                                                       "boot 11111111 uptime 61s: input works again; record unwritable; no restart"])
    }

    func testTheLogSurvivesTryAgainAndTheStableClear() throws {
        let store = makeStore()
        let record = try store.recordFailure("escape", at: 10)
        try store.clear(.record(record.generation), at: 11)
        _ = try store.recordFailure("scroll", at: 20)
        try store.retryManually(at: 30)
        XCTAssertEqual(lines(store).count, 3)
    }

    func testOnlyAStartupThatFollowsAFailureIsLogged() throws {
        let store = makeStore()
        XCTAssertNil(try store.recordStart(at: 5))
        XCTAssertNil(store.history())
        let failure = try store.recordFailure("trackpad-detect", at: 6)
        XCTAssertEqual(try store.recordStart(at: 9), .record(failure.generation))
        XCTAssertEqual(lines(store).last, "boot 11111111 uptime 9s: started after failure 1")
    }

    func testAnUnreadableRecordIsRemovedOnlyIfUnchangedAfterAStableStartup() throws {
        let store = makeStore()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: recordURL)
        let mark = try store.recordStart(at: 5)
        XCTAssertEqual(mark, .unreadable(Data("broken".utf8)))
        try Data("broken again".utf8).write(to: recordURL)
        try store.clear(mark!, at: 65)
        XCTAssertTrue(FileManager.default.fileExists(atPath: recordURL.path))
        let unchanged = try store.recordStart(at: 70)
        try store.clear(unchanged!, at: 130)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordURL.path))
        XCTAssertEqual(Array(lines(store).suffix(3)), ["boot 11111111 uptime 5s: started; record unreadable",
                                                       "boot 11111111 uptime 70s: started; record unreadable",
                                                       "boot 11111111 uptime 130s: removed a record it could not read"])
    }

    func testTheLogKeepsItsLatest100Lines() throws {
        let store = makeStore()
        for uptime in 0..<150 { try store.retryManually(at: TimeInterval(uptime)) }
        let lines = lines(store)
        XCTAssertEqual(lines.count, StartupRecoveryStore.historyLimit)
        XCTAssertEqual(lines.first, "boot 11111111 uptime 50s: Try again")
        XCTAssertEqual(lines.last, "boot 11111111 uptime 149s: Try again")
    }

    func testALogThatIsNotUTF8IsReplacedByTheNextLine() throws {
        let store = makeStore()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data([0xFF, 0xFE, 0x0A]).write(to: store.historyURL)
        _ = try store.recordFailure("keyboard", at: 3)
        XCTAssertEqual(lines(store), ["boot 11111111 uptime 3s: failure 1: keyboard; restart in 1s"])
    }

    func testAnUnwritableLogNeverChangesTheBudget() throws {
        let store = makeStore()
        try FileManager.default.createDirectory(at: store.historyURL, withIntermediateDirectories: true)
        let window = try failUntilWindow(store)
        XCTAssertEqual(window.failures, 7)
        XCTAssertTrue(try store.recordResume(of: window.generation, at: 1))
        XCTAssertNotNil(try store.recordStart(at: 2))
        try store.retryManually(at: 3)
        XCTAssertEqual(try store.recordFailure("keyboard", at: 4).retryDelay, 1)
        XCTAssertNil(store.history())
    }

    // MARK: - F. One process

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

    // MARK: - G. Permissions before startup

    /// Each check is followed by the read it scheduled, as the permission-check queue runs them.
    private func reads(_ grace: inout StartupRecoveryPermissionGrace, at times: [TimeInterval], granted: Bool = false)
        -> [StartupRecoveryPermissionGrace.Decision] {
        times.map { time in
            let decision = grace.decide(recovering: true, accessibilityGranted: granted, at: time)
            grace.readStarted()
            return decision
        }
    }

    func testDuringAnEpisodeAccessibilityNotGrantedHoldsThePermissionsWindowForTenSeconds() {
        var grace = StartupRecoveryPermissionGrace()
        let decisions = reads(&grace, at: [100, 105, 109.5, 110])
        XCTAssertEqual(decisions.map { $0.holdWindow }, [true, true, true, false])
        XCTAssertEqual(decisions.map { $0.readAgainAfter }, [1, 1, 0.5, 5])
        XCTAssertEqual(decisions.map { $0.note }, ["before startup: accessibility not granted; permissions window held for up to 10s", nil, nil,
                                                   "before startup: accessibility still not granted after 10s; permissions window requested"])
    }

    func testAfterTheWaitAccessibilityIsReadAgainOnTheRecoveryWindowsCadence() {
        var grace = StartupRecoveryPermissionGrace()
        let decisions = reads(&grace, at: [100] + (0...25).map { 110 + TimeInterval($0) })
        XCTAssertEqual(decisions.dropFirst().map { $0.readAgainAfter }, Array(repeating: 5, count: 24) + [60, 60])
        XCTAssertEqual(decisions.dropFirst(2).compactMap { $0.note }, [])
    }

    func testAGrantThatComesWithoutANotificationAfterTheWaitIsRead() {
        var grace = StartupRecoveryPermissionGrace()
        var now: TimeInterval = 100
        while now < 115, let delay = grace.decide(recovering: true, accessibilityGranted: false, at: now).readAgainAfter {
            grace.readStarted()
            now += delay
        }
        XCTAssertGreaterThanOrEqual(now, 115)
        XCTAssertLessThanOrEqual(now, 120)
        XCTAssertEqual(grace.decide(recovering: true, accessibilityGranted: true, at: now), StartupRecoveryPermissionGrace.Decision())
    }

    func testChecksBetweenReadsScheduleNoSecondChain() {
        var grace = StartupRecoveryPermissionGrace()
        let first = grace.decide(recovering: true, accessibilityGranted: false, at: 100)
        let burst = [100.1, 100.2, 100.5].map { grace.decide(recovering: true, accessibilityGranted: false, at: $0) }
        XCTAssertEqual(first.readAgainAfter, 1)
        XCTAssertEqual(burst.map { $0.readAgainAfter }, [nil, nil, nil])
        XCTAssertEqual(burst.map { $0.holdWindow }, [true, true, true])
        grace.readStarted()
        XCTAssertEqual(grace.decide(recovering: true, accessibilityGranted: false, at: 101).readAgainAfter, 1)
        _ = reads(&grace, at: [110])
        XCTAssertNotNil(grace.decide(recovering: true, accessibilityGranted: false, at: 115).readAgainAfter)
        XCTAssertNil(grace.decide(recovering: true, accessibilityGranted: false, at: 115.5).readAgainAfter)
    }

    func testAGrantedReadEndsTheWait() {
        var grace = StartupRecoveryPermissionGrace()
        _ = reads(&grace, at: [100])
        XCTAssertEqual(reads(&grace, at: [102], granted: true), [StartupRecoveryPermissionGrace.Decision()])
        let after = reads(&grace, at: [105, 110])
        XCTAssertEqual(after.map { $0.holdWindow }, [false, false])
        XCTAssertEqual(after.map { $0.note }, [nil, nil])
        XCTAssertEqual(after.map { $0.readAgainAfter }, [5, 5])
    }

    func testAGrantedReadThatQueuedTheStartEndsTheWaitToo() {
        var held = StartupRecoveryPermissionGrace()
        _ = reads(&held, at: [100])
        held.readGranted()
        XCTAssertEqual(reads(&held, at: [105]).map { $0.holdWindow }, [false])
        var fresh = StartupRecoveryPermissionGrace()
        XCTAssertEqual(reads(&fresh, at: [100], granted: true), [StartupRecoveryPermissionGrace.Decision()])
        let after = reads(&fresh, at: [102])
        XCTAssertEqual(after.map { $0.holdWindow }, [false])
        XCTAssertEqual(after.map { $0.note }, [nil])
        XCTAssertEqual(after.map { $0.readAgainAfter }, [5])
    }

    func testWithoutARecordOrWithAccessibilityGrantedNothingIsHeld() {
        var grace = StartupRecoveryPermissionGrace()
        XCTAssertEqual(grace.decide(recovering: false, accessibilityGranted: false, at: 100), StartupRecoveryPermissionGrace.Decision())
        XCTAssertEqual(grace.decide(recovering: false, accessibilityGranted: false, at: 200), StartupRecoveryPermissionGrace.Decision())
        XCTAssertEqual(grace.decide(recovering: true, accessibilityGranted: true, at: 100), StartupRecoveryPermissionGrace.Decision())
    }
}
