import XCTest

/// Drives `UsageHistory` against dictionaries that log every write, so a kill can be replayed after each one.
/// See UsageHistorySpecs.md.
final class UsageHistoryTests: XCTestCase {
    private let day = 24 * 3600
    private let now = 1_800_000_000

    // MARK: - saving

    func testSaveCostsTheSameForAnyHistory() {
        for size in [0, 1_000, 10_000, 36_500, 73_000] {
            let disk = Disk(archive: size == 0 ? [:] : ["triggers": year(size)])
            var history = open(disk)
            history.record("triggers", at: now)
            history.save()
            XCTAssertEqual(disk.writes.map(\.suite), [.recent], "\(size) entries")
            XCTAssertEqual(disk.entries(.recent, "triggers"), [now])
        }
    }

    func testSaveWithNothingNewWritesNothing() {
        let disk = Disk(archive: ["triggers": [now]])
        var history = open(disk)
        history.save()
        history.fold()
        XCTAssertEqual(disk.writes.count, 0)
    }

    func testBurstOfSummonsIsOneSave() {
        let disk = Disk()
        var history = open(disk)
        (0..<100).forEach { _ in history.record("triggers", at: now) }
        history.save()
        XCTAssertEqual(disk.writes.count, 1)
        XCTAssertEqual(open(disk).count("triggers", since: 0), 100)
    }

    func testLongSessionFoldsEveryFoldSizeEntries() {
        let disk = Disk(archive: ["triggers": year(73_000)])
        var history = UsageHistory(archive: disk.archive, recent: disk.recent)
        for i in 0..<1_500 {
            history.record("triggers", at: now + i)
            history.save()
        }
        XCTAssertEqual(disk.writes.filter { $0.suite == .archive }.count, 3)
        XCTAssertLessThan(disk.writes.filter { $0.suite == .recent }.map { ($0.values["triggers"] as! [Int]).count }.max()!, 1_000)
        XCTAssertEqual(open(disk).count("triggers", since: 0), 74_500)
    }

    // MARK: - reading

    func testCountSeesArchivedAndPendingEntries() {
        var history = open(Disk(archive: ["triggers": [now - 2, now, now]]))
        history.record("triggers", at: now)
        history.record("triggers", at: now + 1)
        XCTAssertEqual(history.count("triggers", since: 0), 5)
        XCTAssertEqual(history.count("triggers", since: now), 4)
        XCTAssertEqual(history.count("triggers", since: now + 1), 1)
        XCTAssertEqual(history.count("searches", since: 0), 0)
    }

    func testClockMovingBackwards() {
        let disk = Disk(archive: ["triggers": [now]])
        var history = open(disk)
        for t in [now + 5, now - day, now - day, now + 6] { history.record("triggers", at: t) }
        history.save()
        history.fold(droppingBefore: now - day)
        XCTAssertEqual(disk.entries(.archive, "triggers"), [now, now + 5, now - day, now - day, now + 6])
        XCTAssertEqual(open(disk).count("triggers", since: now), 3)
    }

    // MARK: - folding and pruning

    func testFoldAppendsEveryEntryInOrder() {
        let disk = Disk(archive: ["triggers": [1, 2, 2]])
        var history = open(disk)
        [2, 3, 3].forEach { history.record("triggers", at: $0) }
        history.record("searches", at: 3)
        history.save()
        history.fold()
        XCTAssertEqual(disk.entries(.archive, "triggers"), [1, 2, 2, 2, 3, 3])
        XCTAssertEqual(disk.entries(.archive, "searches"), [3])
        XCTAssertNil(disk.archive.value("triggersExtraShortcuts"))
        XCTAssertEqual(open(disk).count("triggers", since: 0), 6)
    }

    func testQuitDuringAPendingSave() {
        let disk = Disk(archive: ["triggers": [1]])
        var history = open(disk)
        history.record("triggers", at: 2)
        history.save()
        history.record("triggers", at: 3)
        history.fold()
        history.save()
        XCTAssertEqual(disk.entries(.archive, "triggers"), [1, 2, 3])
        XCTAssertEqual(disk.writes.map(\.suite), [.recent, .archive])
    }

    func testPruneDropsOnlyEntriesOlderThanTheCutoff() {
        let disk = Disk(archive: ["triggers": [now - 1, now], "searches": [now]], recent: ["batch": 1, "triggers": [now - 1, now, now + 1]])
        var history = open(disk)
        history.fold(droppingBefore: now)
        XCTAssertEqual(disk.entries(.archive, "triggers"), [now, now, now + 1])
        XCTAssertNil(disk.writes[0].values["searches"], "unchanged keys are not rewritten")
        var next = open(disk)
        next.fold(droppingBefore: now)
        XCTAssertEqual(disk.writes.count, 1)
    }

    // MARK: - being killed

    /// Every prefix of the writes is a moment the app can be killed at. Each write carries everything recorded
    /// before it, so that is what the next launch must find: once each.
    func testKillAfterEveryWrite() {
        let disk = Disk(archive: ["triggers": [1, 1]])
        let durable = session(disk)
        XCTAssertTrue(zip(disk.writes, disk.writes.dropFirst()).contains { $0.suite == .archive && $1.suite == .archive })
        XCTAssertTrue(zip(disk.writes, disk.writes.dropFirst()).contains { $0.suite == .archive && $1.suite == .recent })
        for killedAfter in 0...disk.writes.count {
            let left = disk.after(killedAfter)
            XCTAssertEqual(all(left, "triggers"), durable[killedAfter].sorted(), "killed after write \(killedAfter)")
            var next = UsageHistory(archive: left.archive, recent: left.recent, foldSize: 4)
            next.fold(droppingBefore: 0)
            next.record("triggers", at: 99)
            next.save()
            XCTAssertEqual(all(left, "triggers"), (durable[killedAfter] + [99]).sorted(), "relaunched after write \(killedAfter)")
        }
    }

    /// The two files reach the disk in either order, so a power cut can leave one of them a write behind.
    func testPowerCutBetweenTheTwoFiles() {
        let disk = Disk(archive: ["triggers": [1, 1]])
        let durable = session(disk)
        var behind = [Disk.SuiteName: Int]()
        for count in 1...disk.writes.count {
            let late: Disk.SuiteName = disk.writes[count - 1].suite == .recent ? .archive : .recent
            let left = disk.after(count, missingLast: 1, of: late)
            XCTAssertEqual(all(left, "triggers"), durable[count].sorted(), "\(late) is behind at write \(count)")
            behind[late, default: 0] += 1
        }
        XCTAssertGreaterThan(behind[.archive]!, 5)
        XCTAssertGreaterThan(behind[.recent]!, 5)
    }

    /// The fold of a quit, and the prune of the launch after it, both missing from the disk.
    func testPowerCutAfterAQuitAndARelaunch() {
        let disk = Disk(archive: ["triggers": [now - 1, now]])
        var first = open(disk)
        first.record("triggers", at: now + 1)
        first.save()
        first.fold()
        var second = open(disk)
        second.fold(droppingBefore: now)
        second.record("triggers", at: now + 2)
        second.save()
        XCTAssertEqual(disk.writes.map(\.suite), [.recent, .archive, .archive, .recent])
        XCTAssertEqual(all(disk, "triggers"), [now, now + 1, now + 2])
        XCTAssertEqual(all(disk.after(4, missingLast: 1, of: .archive), "triggers"), [now - 1, now, now + 1, now + 2])
        XCTAssertEqual(all(disk.after(4, missingLast: 2, of: .archive), "triggers"), [now - 1, now, now + 1, now + 2])
    }

    func testKillBeforeASaveLosesOnlyWhatWasNotSaved() {
        let disk = Disk()
        var history = open(disk)
        history.record("triggers", at: 1)
        history.save()
        history.record("triggers", at: 2)
        XCTAssertEqual(all(disk, "triggers"), [1])
    }

    // MARK: - malformed data

    func testMalformedArchiveStaysUnknown() {
        for malformed in ["no" as Any, ["no"], [1.5], 3, ["a": 1]] {
            let disk = Disk(archive: ["searches": malformed])
            var history = open(disk)
            XCTAssertNil(history.hasEntries("searches"))
            XCTAssertEqual(history.count("searches", since: 0), 0)
            XCTAssertEqual(history.hasEntries("triggers"), false)
            history.record("triggers", at: 1)
            history.save()
            history.fold(droppingBefore: 0)
            XCTAssertNil(open(disk).hasEntries("searches"), "saves and folds of other keys leave it alone")
            history.record("searches", at: 1)
            history.fold()
            XCTAssertEqual(open(disk).hasEntries("searches"), true)
            XCTAssertEqual(disk.entries(.archive, "searches"), [1])
        }
    }

    func testMalformedRecentEntriesStayUnknown() {
        let recent: [String: Any] = ["batch": 1, "searches": "no", "triggers": [5]]
        XCTAssertNil(open(Disk(recent: recent)).hasEntries("searches"))
        XCTAssertEqual(open(Disk(archive: ["searches": [1]], recent: recent)).hasEntries("searches"), true)
        XCTAssertEqual(open(Disk(recent: recent)).count("triggers", since: 0), 1)
        let noBatch = Disk(archive: ["triggers": [1], "foldedBatch": "no"], recent: ["batch": "no", "triggers": [5]])
        XCTAssertEqual(all(noBatch, "triggers"), [1])
        for (counts, kept) in [(["triggers": -3] as Any, 2), ("no", 2), (["triggers": "no"], 2), (["triggers": 99], 0)] {
            let disk = Disk(recent: ["batch": 1, "triggers": [5, 6], "foldedCounts": counts])
            XCTAssertEqual(open(disk).count("triggers", since: 0), kept)
        }
    }

    func testAbsentOrEmptyEntriesMeanUnused() {
        XCTAssertEqual(open(Disk()).hasEntries("searches"), false)
        XCTAssertEqual(open(Disk(archive: ["searches": [Int]()])).hasEntries("searches"), false)
        XCTAssertEqual(open(Disk(recent: ["batch": 1, "searches": [3]])).hasEntries("searches"), true)
    }

    // MARK: - older versions of Kycle, which read and write only the archive

    func testHistoryFromAnOlderKycleNeedsNoMigration() {
        let disk = Disk(archive: ["triggers": [now, now], "searches": [now]])
        var history = open(disk)
        history.fold(droppingBefore: now)
        XCTAssertEqual(history.count("triggers", since: 0), 2)
        XCTAssertEqual(disk.writes.count, 0)
    }

    func testOlderKycleReadsEverythingAfterAQuit() {
        let disk = Disk(archive: ["triggers": [1]])
        var history = open(disk)
        history.record("triggers", at: 2)
        history.record("searches", at: 2)
        history.save()
        history.fold()
        XCTAssertEqual(disk.archive.value("triggers") as? [Int], [1, 2])
        XCTAssertEqual(disk.archive.value("searches") as? [Int], [2])
    }

    func testEntriesAnOlderKycleAddedOrPrunedStayThatWay() {
        let folded = Disk(archive: ["triggers": [1, 2, 3], "foldedBatch": 4], recent: ["batch": 4, "triggers": [2, 3]])
        folded.archive.write(["triggers": [3, 9]])
        XCTAssertEqual(all(folded, "triggers"), [3, 9], "a folded batch still on disk is not added again")
        let killed = Disk(archive: ["triggers": [1], "foldedBatch": 4], recent: ["batch": 5, "triggers": [2, 3]])
        killed.archive.write(["triggers": [1, 9]])
        XCTAssertEqual(all(killed, "triggers"), [1, 2, 3, 9], "an unfolded batch waits for the next newer Kycle")
    }

    // MARK: - against the format it replaces

    /// The oracle is one array per key, saved whole. 3,000 random runs of summons, saves, quits, kills, prunes,
    /// clock changes and sessions of an older Kycle must end with the same entries in both.
    func testMatchesWholeArraysOnRandomRuns() {
        var random = SeededRandom(state: 42)
        for run in 0..<3_000 {
            let disk = Disk()
            let foldSize = Int.random(in: 1...12, using: &random)
            var history = UsageHistory(archive: disk.archive, recent: disk.recent, foldSize: foldSize)
            var oracle = [String: [Int]](), oracleSaved = oracle, clock = now
            for _ in 0..<40 {
                switch Int.random(in: 0..<12, using: &random) {
                case 0...4:
                    clock += [0, 0, 1, 60, 40 * day].randomElement(using: &random)!
                    let key = UsageHistory.keys.randomElement(using: &random)!
                    history.record(key, at: clock)
                    oracle[key, default: []].append(clock)
                case 5...7:
                    history.save()
                    oracleSaved = oracle
                case 8:
                    clock -= [1, 3_600, 30 * day].randomElement(using: &random)!
                case 9:
                    history.fold()
                    oracleSaved = oracle
                    if Bool.random(using: &random) {
                        let older = (disk.archive.value("triggers") as? [Int] ?? []) + [clock]
                        disk.archive.write(["triggers": older])
                        oracleSaved["triggers", default: []].append(clock)
                    }
                    fallthrough
                default:
                    oracle = oracleSaved.mapValues { $0.filter { $0 >= clock - 365 * day } }
                    oracleSaved = oracle
                    history = UsageHistory(archive: disk.archive, recent: disk.recent, foldSize: foldSize)
                    history.fold(droppingBefore: clock - 365 * day)
                }
                let key = UsageHistory.keys.randomElement(using: &random)!
                for age in [30, 10_000] {
                    let threshold = clock - age * day
                    guard history.count(key, since: threshold) != (oracle[key] ?? []).filter({ $0 >= threshold }).count else { continue }
                    return XCTFail("run \(run): \(key) differs within \(age) days")
                }
            }
            history.fold()
            for key in UsageHistory.keys { XCTAssertEqual(disk.entries(.archive, key), oracle[key] ?? [], "run \(run)") }
        }
    }

    // MARK: - support

    private func open(_ disk: Disk) -> UsageHistory { UsageHistory(archive: disk.archive, recent: disk.recent) }

    /// A long session on `disk`, which folds at 4 entries. Returns what had been recorded at each write.
    private func session(_ disk: Disk) -> [[Int]] {
        var history = UsageHistory(archive: disk.archive, recent: disk.recent, foldSize: 4)
        var recorded = disk.entries(.archive, "triggers"), durable = [recorded]
        for i in 0..<40 {
            for _ in 0...(i % 3) {
                history.record("triggers", at: i / 2)
                recorded.append(i / 2)
            }
            if i % 7 == 6 { history.fold() } else { history.save() }
            durable.append(recorded)
        }
        XCTAssertEqual(disk.writes.count, durable.count - 1)
        return durable
    }

    private func year(_ size: Int) -> [Int] { (0..<size).map { now - 365 * day + $0 * 400 } }

    /// Every entry the next launch finds, sorted.
    private func all(_ disk: Disk, _ key: String) -> [Int] {
        let copy = disk.after(disk.writes.count)
        var history = open(copy)
        history.record(key, at: .max)
        history.fold()
        return copy.entries(.archive, key).dropLast().sorted()
    }
}

/// The two suites, and every write made to them in order.
private final class Disk {
    enum SuiteName { case archive, recent }
    struct Suite: UsageHistoryStore {
        let disk: Disk
        let name: SuiteName
        func value(_ key: String) -> Any? { disk.contents[name]![key] }
        func write(_ values: [String: Any]) {
            disk.writes.append((name, values))
            disk.contents[name]!.merge(values) { $1 }
        }
    }

    private let initial: [SuiteName: [String: Any]]
    private var contents: [SuiteName: [String: Any]]
    private(set) var writes = [(suite: SuiteName, values: [String: Any])]()

    init(archive: [String: Any] = [:], recent: [String: Any] = [:]) {
        initial = [.archive: archive, .recent: recent]
        contents = initial
    }

    var archive: Suite { Suite(disk: self, name: .archive) }
    var recent: Suite { Suite(disk: self, name: .recent) }

    func entries(_ suite: SuiteName, _ key: String) -> [Int] { contents[suite]![key] as? [Int] ?? [] }

    /// What is stored when the app is killed right after its first `count` writes, or, with `missing`, when the
    /// Mac stops before the last of them to the suite `late` are on disk.
    func after(_ count: Int, missingLast missing: Int = 0, of late: SuiteName? = nil) -> Disk {
        var left = initial
        let lost = writes.prefix(count).indices.filter { writes[$0].suite == late }.suffix(missing)
        for i in 0..<count where !lost.contains(i) { left[writes[i].suite]!.merge(writes[i].values) { $1 } }
        return Disk(archive: left[.archive]!, recent: left[.recent]!)
    }
}

private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}
