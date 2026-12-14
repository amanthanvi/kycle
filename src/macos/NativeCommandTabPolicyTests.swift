import XCTest

final class NativeCommandTabPolicyTests: XCTestCase {
    private let kycle = NativeCommandTabPolicy.releaseBundleIdentifier
    private let development = NativeCommandTabPolicy.developmentBundleIdentifier

    private let altTab = AltTabSettingsImport.bundleIdentifier

    private func causes(_ quit: [String?], own: String? = nil, turnsAKeyOff: Bool, anotherKycleRuns: Bool) -> [String] {
        NativeCommandTabPolicy.reapplyCauses(amongQuit: quit, ownBundleIdentifier: own ?? kycle, ownStateTurnsAKeyOff: turnsAKeyOff,
                                             anotherKycleRuns: anotherKycleRuns)
    }

    /// AltTab's quit gives ⌘⇥ back to macOS, so a Kycle whose state turns a key off writes it again, even beside another
    /// Kycle, naming AltTab alone as the cause; other apps quitting change nothing.
    func testAfterAnAltTabQuitAStateThatTurnsAKeyOffIsWrittenAgain() {
        XCTAssertEqual(causes(["com.apple.Safari", altTab, nil], turnsAKeyOff: true, anotherKycleRuns: true), [altTab])
        XCTAssertEqual(causes(["com.apple.Safari", nil], turnsAKeyOff: true, anotherKycleRuns: false), [])
        XCTAssertEqual(causes([], turnsAKeyOff: true, anotherKycleRuns: false), [])
        XCTAssertEqual(causes([altTab], own: altTab, turnsAKeyOff: true, anotherKycleRuns: false), [],
                       "a build still carrying AltTab's identifier saw itself quit")
    }

    /// The only Kycle writes its state after an AltTab quit even when that state leaves both keys on, as while it waits
    /// for its permissions: an AltTab that was killed did not turn ⌘⇥ back on.
    func testAfterAnAltTabQuitTheOnlyKycleWritesItsStateAgain() {
        XCTAssertEqual(causes([altTab], turnsAKeyOff: false, anotherKycleRuns: false), [altTab])
    }

    /// Beside another Kycle, one whose state leaves both keys on stays out after an AltTab quit: AltTab has turned them
    /// on, and its write would race the other's. Another Kycle quitting is still a cause.
    func testBesideAnotherKycleAStateWithBothKeysOnStaysOutAfterAnAltTabQuit() {
        XCTAssertEqual(causes([altTab], turnsAKeyOff: false, anotherKycleRuns: true), [])
        XCTAssertEqual(causes([altTab, development, nil], turnsAKeyOff: false, anotherKycleRuns: true), [development])
    }

    /// Another Kycle quitting, in either order, makes the one left write its own state again, whatever that state:
    /// the one that quit wrote the setting for shortcuts this one cannot see.
    func testAnotherKycleQuittingMakesTheOneLeftReapplyItsState() {
        XCTAssertEqual(causes([development], turnsAKeyOff: false, anotherKycleRuns: true), [development], "a development build quit")
        XCTAssertEqual(causes([kycle], own: development, turnsAKeyOff: false, anotherKycleRuns: true), [kycle], "the installed app quit")
        XCTAssertEqual(causes([development], own: development, turnsAKeyOff: false, anotherKycleRuns: true), [development],
                       "another development build quit")
        XCTAssertEqual(causes(["\(development).perf"], turnsAKeyOff: true, anotherKycleRuns: false), [],
                       "a benchmark build never writes the setting")
    }

    /// Another Kycle runs when some process with a Kycle identifier is alive and is not this one.
    func testAnotherKycleRunsLeavesOutThisProcessAndTerminatedOnes() {
        XCTAssertTrue(NativeCommandTabPolicy.anotherKycleRuns([(100, true)], ownProcessIdentifier: 200))
        XCTAssertFalse(NativeCommandTabPolicy.anotherKycleRuns([(200, true)], ownProcessIdentifier: 200), "this process")
        XCTAssertFalse(NativeCommandTabPolicy.anotherKycleRuns([(100, false)], ownProcessIdentifier: 200), "terminated")
        XCTAssertFalse(NativeCommandTabPolicy.anotherKycleRuns([], ownProcessIdentifier: 200))
    }

    /// Stands in for `NSRunningApplication`, matched by identity.
    private final class RunningApp {}

    private func quitIdentifiers() -> NativeCommandTabQuitIdentifiers<RunningApp> {
        NativeCommandTabQuitIdentifiers { $0 === $1 }
    }

    /// A quit app no longer reports its identifier: it is known by the one recorded while it ran, and the re-apply
    /// counts it. An app never recorded, or recorded with an identifier that causes nothing, is unknown.
    func testAQuitAppIsKnownByTheIdentifierRecordedWhileItRan() {
        var identifiers = quitIdentifiers()
        let developmentBuild = RunningApp(), altTabApp = RunningApp(), otherApp = RunningApp(), unrecorded = RunningApp()
        identifiers.record([(developmentBuild, development), (altTabApp, altTab), (otherApp, "com.apple.Safari"), (RunningApp(), nil)],
                           ownBundleIdentifier: kycle)
        let quit = identifiers.identifiers(ofQuit: [developmentBuild, unrecorded, otherApp, altTabApp])
        XCTAssertEqual(quit, [development, nil, nil, altTab])
        XCTAssertEqual(causes(quit, turnsAKeyOff: false, anotherKycleRuns: true), [development])
    }

    /// An app is recorded once, however often it is seen running, and forgotten at its quit: looked up again, it is
    /// unknown.
    func testAnAppIsForgottenOnceItHasQuit() {
        var identifiers = quitIdentifiers()
        let developmentBuild = RunningApp()
        identifiers.record([(developmentBuild, development)], ownBundleIdentifier: kycle)
        identifiers.record([(developmentBuild, development)], ownBundleIdentifier: kycle)
        XCTAssertEqual(identifiers.identifiers(ofQuit: [developmentBuild]), [development])
        XCTAssertEqual(identifiers.identifiers(ofQuit: [developmentBuild]), [nil])
    }

    /// Whether another Kycle runs is asked only for an AltTab among the candidates: another Kycle quitting is a cause
    /// whatever the answer.
    func testOnlyAnAltTabQuitAsksWhetherAnotherKycleRuns() {
        XCTAssertFalse(NativeCommandTabPolicy.needsToKnowWhetherAnotherKycleRuns(amongCandidates: [development]))
        XCTAssertFalse(NativeCommandTabPolicy.needsToKnowWhetherAnotherKycleRuns(amongCandidates: [kycle, development]))
        XCTAssertTrue(NativeCommandTabPolicy.needsToKnowWhetherAnotherKycleRuns(amongCandidates: [altTab]))
        XCTAssertTrue(NativeCommandTabPolicy.needsToKnowWhetherAnotherKycleRuns(amongCandidates: [development, altTab]))
    }

    private final class Writes {
        private let lock = NSLock()
        private var recorded = [String]()

        var all: [String] {
            lock.lock()
            defer { lock.unlock() }
            return recorded
        }

        func record(_ write: String) {
            lock.lock()
            defer { lock.unlock() }
            recorded.append(write)
        }
    }

    /// Writes asked for while running land on the gate's queue, off the thread that asked for them, in the order asked.
    func testWritesWhileRunningLandInOrderOffTheMainThread() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let drained = expectation(description: "every write landed")
        for index in 0..<50 {
            gate.enqueue { writes.record(Thread.isMainThread ? "on the main thread" : "\(index)") }
        }
        gate.enqueue { drained.fulfill() }
        wait(for: [drained], timeout: 2)
        XCTAssertEqual(writes.all, (0..<50).map(String.init))
    }

    /// One queue, one write at a time: a write asked for second starts only once the first has ended. The first waits a
    /// moment for the second to start, which it would on a queue that runs writes side by side.
    func testAWriteStartsOnlyOnceTheOneBeforeItEnded() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let secondStarted = DispatchSemaphore(value: 0)
        let drained = expectation(description: "both writes landed")
        gate.enqueue { writes.record(secondStarted.wait(timeout: .now() + 0.2) == .success ? "first, beside the second" : "first") }
        gate.enqueue {
            secondStarted.signal()
            writes.record("second")
        }
        gate.enqueue { drained.fulfill() }
        wait(for: [drained], timeout: 2)
        XCTAssertEqual(writes.all, ["first", "second"])
    }

    /// The writes queued while the app runs go through the gate too: one queued behind a write under way, and one queued
    /// after the exit began, never land once an exit path closed it. A last, empty write marks the queue drained: the
    /// queue is serial, so it registers only once the one before it has returned.
    func testAQueuedWriteNotStartedWhenTheExitBeginsIsDropped() {
        let registered = DispatchSemaphore(value: 0)
        let gate = NativeCommandTabWrites(afterRegistering: { registered.signal() })
        let writes = Writes()
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        gate.enqueue {
            entered.signal()
            _ = release.wait(timeout: .now() + 5)
            writes.record("under way")
        }
        gate.enqueue { writes.record("queued before the exit") }
        XCTAssertEqual(entered.wait(timeout: .now() + 2), .success)
        gate.close()
        gate.enqueue { writes.record("queued after the exit") }
        gate.enqueue {}
        release.signal()
        gate.writeAtExit(waitingAtMost: 2) { writes.record("exit") }
        for write in ["under way", "queued before the exit", "queued after the exit", "the last, empty one"] {
            XCTAssertEqual(registered.wait(timeout: .now() + 2), .success, "\(write) went through the gate")
        }
        XCTAssertEqual(writes.all, ["under way", "exit"])
    }

    /// Once an exit path began, a write from the running app is dropped: the exit's write is the last one.
    func testTheExitWriteIsTheLastOne() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        gate.whileRunning { writes.record("running") }
        XCTAssertFalse(gate.hasExitBegun)
        gate.close()
        gate.writeAtExit(waitingAtMost: 1) { writes.record("exit") }
        gate.whileRunning { writes.record("re-apply after the exit began") }
        XCTAssertTrue(gate.hasExitBegun)
        XCTAssertEqual(writes.all, ["running", "exit"])
    }

    /// Every order of `a` steps of one process and `b` of another, as the process each step belongs to.
    private func interleavings(_ a: Int, _ b: Int) -> [[Int]] {
        if a == 0 { return [Array(repeating: 1, count: b)] }
        if b == 0 { return [Array(repeating: 0, count: a)] }
        return interleavings(a - 1, b).map { [0] + $0 } + interleavings(a, b - 1).map { [1] + $0 }
    }

    /// A model of two Kycles quitting at once, each with its own gate, whose steps run one after another on this thread
    /// in every order: a write of its own state with ⌘⇥ off while it runs, its exit's write with both keys on, then a
    /// re-apply after its exit began. However the two interleave, each one's last write to land is its exit's, so ⌘⇥
    /// ends on. The order a reviewer described is among them: the installed copy restores and waits for captures, the
    /// development build writes ⌘⇥ off, then quits. The gate's own tests run writes on other threads.
    func testTwoKyclesQuittingAtOnceEndWithCommandTabOnInEveryOrder() {
        let orders = interleavings(3, 3)
        XCTAssertEqual(orders.count, 20)
        for order in orders {
            let gates = [NativeCommandTabWrites(), NativeCommandTabWrites()]
            var setting = "on"
            var steps = [0, 0]
            for kycle in order {
                let gate = gates[kycle]
                switch steps[kycle] {
                case 0:
                    gate.whileRunning { setting = "off" }
                case 1:
                    gate.close()
                    gate.writeAtExit(waitingAtMost: 0.1) { setting = "on" }
                default:
                    gate.whileRunning { setting = "off" }
                }
                steps[kycle] += 1
            }
            XCTAssertEqual(setting, "on", "steps in the order \(order)")
        }
    }

    /// Closing alone drops every later write, before the exit has written: a re-apply that comes while the exit waits
    /// for a write under way never lands.
    func testAnExitThatWritesNothingStillEndsTheWrites() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        gate.close()
        gate.whileRunning { writes.record("re-apply after the exit began") }
        XCTAssertEqual(writes.all, [])
    }

    /// A write that starts and then blocks, released by the test.
    private func startStuckWrite(_ gate: NativeCommandTabWrites, _ writes: Writes) -> (release: DispatchSemaphore, landed: XCTestExpectation) {
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let landed = expectation(description: "the stuck write landed")
        DispatchQueue.global().async {
            gate.whileRunning {
                entered.signal()
                release.wait()
                writes.record("running")
            }
            landed.fulfill()
        }
        entered.wait()
        return (release, landed)
    }

    /// Closing is immediate: it does not wait for a write under way, and writes that start after it are dropped.
    func testClosingDoesNotWaitForAWriteUnderWay() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let stuck = startStuckWrite(gate, writes)
        let closed = expectation(description: "closed")
        DispatchQueue.global().async {
            gate.close()
            gate.whileRunning { writes.record("re-apply after the exit began") }
            closed.fulfill()
        }
        wait(for: [closed], timeout: 2)
        stuck.release.signal()
        wait(for: [stuck.landed], timeout: 2)
        XCTAssertEqual(writes.all, ["running"])
    }

    /// A write paused after it registered and before it read the flag, while an exit path closes the gate and writes:
    /// the write finds the gate closed and drops itself, and the exit's write lands once the write has let go.
    func testAWriteThatRegisteredBeforeTheExitClosedNeverLandsAfterIt() {
        let paused = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        let gate = NativeCommandTabWrites(afterRegistering: {
            paused.signal()
            _ = resume.wait(timeout: .now() + 5)
        })
        let writes = Writes()
        let finished = expectation(description: "the paused write returned")
        DispatchQueue.global().async {
            gate.whileRunning { writes.record("running") }
            finished.fulfill()
        }
        XCTAssertEqual(paused.wait(timeout: .now() + 2), .success)
        gate.close()
        resume.signal()
        gate.writeAtExit(waitingAtMost: 2) { writes.record("exit") }
        wait(for: [finished], timeout: 2)
        XCTAssertEqual(writes.all, ["exit"])
    }

    /// The signal queue's exit path meets a re-apply under way on the main thread: the exit's write waits for it.
    func testAWriteUnderWayLandsBeforeTheExitWrite() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let stuck = startStuckWrite(gate, writes)
        gate.close()
        let exitStarted = DispatchSemaphore(value: 0)
        let exitWrote = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            exitStarted.signal()
            gate.writeAtExit(waitingAtMost: 10) { writes.record("exit") }
            exitWrote.signal()
        }
        exitStarted.wait()
        let wroteEarly = exitWrote.wait(timeout: .now() + 0.2) == .success
        XCTAssertFalse(wroteEarly, "the exit wrote while a write was under way")
        stuck.release.signal()
        if !wroteEarly { XCTAssertEqual(exitWrote.wait(timeout: .now() + 2), .success) }
        wait(for: [stuck.landed], timeout: 2)
        XCTAssertEqual(writes.all, ["running", "exit"])
    }

    /// A write that never ends delays the exit's write by the bound only; the stuck write may then land after it.
    func testAStuckWriteHoldsTheExitWriteOnlyUpToTheBound() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let stuck = startStuckWrite(gate, writes)
        let start = Date()
        gate.close()
        gate.writeAtExit(waitingAtMost: 0.1) { writes.record("exit") }
        let waited = Date().timeIntervalSince(start)
        XCTAssertEqual(writes.all, ["exit"])
        XCTAssertGreaterThanOrEqual(waited, 0.1)
        XCTAssertLessThan(waited, 2)
        stuck.release.signal()
        wait(for: [stuck.landed], timeout: 2)
        XCTAssertEqual(writes.all, ["exit", "running"], "best effort: past the bound, the order is not kept")
    }

    /// A second exit path (a crash during the TERM wait, `applicationWillTerminate` while the signal path runs) finds
    /// the gate closed, writes again at once, and still drops the running app's writes.
    func testASecondExitPathWritesAgain() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        gate.close()
        gate.writeAtExit(waitingAtMost: 1) { writes.record("first exit") }
        let start = Date()
        gate.close()
        gate.writeAtExit(waitingAtMost: 0.25) { writes.record("second exit") }
        gate.whileRunning { writes.record("re-apply after the exit began") }
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.2, "nothing under way to wait for")
        XCTAssertEqual(writes.all, ["first exit", "second exit"])
    }

    /// A crash on the thread inside a write (the SIGTRAP handler runs on the crashing thread) waits for that write no
    /// longer than its bound, then writes.
    func testACrashInsideAWriteStillWritesAtExit() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let done = expectation(description: "exit write")
        DispatchQueue.global().async {
            gate.whileRunning {
                gate.close()
                gate.writeAtExit(waitingAtMost: 0.1) { writes.record("exit") }
            }
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
        XCTAssertEqual(writes.all, ["exit"])
    }

    /// An exit that does not give ⌘⇥ back (`MoveToApplicationsFolder`'s `exit(0)`) meets a re-apply under way: it returns
    /// only once that write has finished, so the process never ends between the write's two keys, and a write that
    /// comes after it is dropped.
    func testAnExitThatLeavesTheSettingAloneWaitsForAWriteUnderWay() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let stuck = startStuckWrite(gate, writes)
        let returned = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            gate.closeWithoutWriting(waitingAtMost: 10)
            writes.record("exit returned")
            returned.signal()
        }
        let returnedEarly = returned.wait(timeout: .now() + 0.2) == .success
        XCTAssertFalse(returnedEarly, "the exit returned while a write was under way")
        stuck.release.signal()
        if !returnedEarly { XCTAssertEqual(returned.wait(timeout: .now() + 2), .success) }
        wait(for: [stuck.landed], timeout: 2)
        gate.whileRunning { writes.record("re-apply after the exit") }
        XCTAssertEqual(writes.all, ["running", "exit returned"])
    }

    /// With nothing under way, that exit returns at once, and writes nothing: the running app's write before it is the
    /// last to land.
    func testAnExitThatLeavesTheSettingAloneReturnsAtOnceAndWritesNothing() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        gate.whileRunning { writes.record("running") }
        let start = Date()
        gate.closeWithoutWriting(waitingAtMost: 1)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.2, "nothing under way to wait for")
        XCTAssertTrue(gate.hasExitBegun)
        gate.whileRunning { writes.record("re-apply after the exit") }
        XCTAssertEqual(writes.all, ["running"])
    }

    /// A write paused after it registered and before it read the flag, while the exit that gives nothing back runs:
    /// that exit closes the gate before it waits, so the write finds it closed and drops itself, and the exit returns
    /// once the write has let go.
    func testAnExitThatLeavesTheSettingAloneDropsAWriteThatRegisteredBeforeItClosed() {
        let paused = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        let gate = NativeCommandTabWrites(afterRegistering: {
            paused.signal()
            _ = resume.wait(timeout: .now() + 5)
        })
        let writes = Writes()
        let finished = expectation(description: "the paused write returned")
        DispatchQueue.global().async {
            gate.whileRunning { writes.record("re-apply") }
            finished.fulfill()
        }
        XCTAssertEqual(paused.wait(timeout: .now() + 2), .success)
        let returned = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            gate.closeWithoutWriting(waitingAtMost: 10)
            returned.signal()
        }
        XCTAssertNotEqual(returned.wait(timeout: .now() + 0.2), .success, "returned while a write was registered")
        resume.signal()
        XCTAssertEqual(returned.wait(timeout: .now() + 2), .success)
        wait(for: [finished], timeout: 2)
        XCTAssertEqual(writes.all, [])
    }

    /// A restore stopped between its two keys on another thread (TERM's, on the signal queue, or a crash handler's)
    /// while another thread reaches an exit that gives nothing back: that exit returns only once the restore has
    /// finished.
    func testAnExitThatLeavesTheSettingAloneWaitsForARestoreUnderWay() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let restore = startRestoreStoppedBetweenItsKeys(gate, writes)
        let returned = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            gate.closeWithoutWriting(waitingAtMost: 10)
            writes.record("exit returned")
            returned.signal()
        }
        let returnedEarly = returned.wait(timeout: .now() + 0.2) == .success
        XCTAssertFalse(returnedEarly, "the exit returned between the restore's two keys")
        restore.release.signal()
        if !returnedEarly { XCTAssertEqual(returned.wait(timeout: .now() + 2), .success) }
        wait(for: [restore.finished], timeout: 2)
        XCTAssertEqual(writes.all, ["⌘⇥ on", "⌘⇧⇥ on", "exit returned"])
    }

    /// A restore that never finishes holds that exit only up to its bound.
    func testAnExitThatLeavesTheSettingAloneWaitsForARestoreOnlyUpToTheBound() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let restore = startRestoreStoppedBetweenItsKeys(gate, writes)
        let start = Date()
        gate.closeWithoutWriting(waitingAtMost: 0.1)
        let waited = Date().timeIntervalSince(start)
        XCTAssertGreaterThanOrEqual(waited, 0.1)
        XCTAssertLessThan(waited, 2)
        XCTAssertEqual(writes.all, ["⌘⇥ on"])
        restore.release.signal()
        wait(for: [restore.finished], timeout: 2)
    }

    /// A restore that begins once an exit that gives nothing back has begun writes nothing, whether that exit is still
    /// waiting (here for another restore) or has returned: it may have found no write under way and let the process
    /// end, which would cut the restore between its two keys.
    func testARestoreThatBeginsOnceAnExitThatLeavesTheSettingAloneBeganWritesNothing() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let restore = startRestoreStoppedBetweenItsKeys(gate, writes)
        let returned = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            gate.closeWithoutWriting(waitingAtMost: 10)
            returned.signal()
        }
        XCTAssertNotEqual(returned.wait(timeout: .now() + 0.2), .success, "the exit is still waiting for the restore")
        gate.close()
        gate.writeAtExit(waitingAtMost: 1) { writes.record("a restore begun while the exit waits") }
        restore.release.signal()
        XCTAssertEqual(returned.wait(timeout: .now() + 2), .success)
        wait(for: [restore.finished], timeout: 2)
        gate.close()
        gate.writeAtExit(waitingAtMost: 1) { writes.record("a restore begun after the exit returned") }
        XCTAssertEqual(writes.all, ["⌘⇥ on", "⌘⇧⇥ on"])
    }

    /// A restore paused after it counted itself under way and before it read whether an exit that gives nothing back
    /// began, while that exit runs: the exit waits for it, and the restore, which then finds the exit begun, writes
    /// nothing.
    func testARestoreThatCountedItselfBeforeAnExitThatLeavesTheSettingAloneBeganWritesNothing() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let paused = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        let restored = expectation(description: "the restore returned")
        DispatchQueue.global().async {
            gate.close()
            gate.writeAtExit(waitingAtMost: 1, afterRegistering: {
                paused.signal()
                _ = resume.wait(timeout: .now() + 5)
            }) { writes.record("restore") }
            restored.fulfill()
        }
        XCTAssertEqual(paused.wait(timeout: .now() + 2), .success)
        let returned = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            gate.closeWithoutWriting(waitingAtMost: 10)
            writes.record("exit returned")
            returned.signal()
        }
        XCTAssertNotEqual(returned.wait(timeout: .now() + 0.2), .success, "the exit returned while a restore was counted")
        resume.signal()
        XCTAssertEqual(returned.wait(timeout: .now() + 2), .success)
        wait(for: [restored], timeout: 2)
        XCTAssertEqual(writes.all, ["exit returned"])
    }

    /// A restoring exit waits for no restore: not for one stopped between its two keys on another thread, and not for its
    /// own, when it starts inside it (a crash on the thread making it). Each writes again at once.
    func testARestoringExitWaitsForNoRestore() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let restore = startRestoreStoppedBetweenItsKeys(gate, writes)
        let start = Date()
        gate.close()
        gate.writeAtExit(waitingAtMost: 1) { writes.record("second exit") }
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5, "the second exit waited for the restore under way")
        restore.release.signal()
        wait(for: [restore.finished], timeout: 2)
        let nested = Date()
        gate.writeAtExit(waitingAtMost: 1) {
            writes.record("restore")
            gate.writeAtExit(waitingAtMost: 1) { writes.record("crash inside the restore") }
        }
        XCTAssertLessThan(Date().timeIntervalSince(nested), 0.5, "the exit waited for its own restore")
        XCTAssertEqual(writes.all, ["⌘⇥ on", "second exit", "⌘⇧⇥ on", "restore", "crash inside the restore"])
    }

    /// An exit path's write that stops between its two keys, released by the test.
    private func startRestoreStoppedBetweenItsKeys(_ gate: NativeCommandTabWrites, _ writes: Writes)
        -> (release: DispatchSemaphore, finished: XCTestExpectation) {
        let betweenKeys = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let finished = expectation(description: "the restore finished")
        DispatchQueue.global().async {
            gate.close()
            gate.writeAtExit(waitingAtMost: 1) {
                writes.record("⌘⇥ on")
                betweenKeys.signal()
                _ = release.wait(timeout: .now() + 5)
                writes.record("⌘⇧⇥ on")
            }
            finished.fulfill()
        }
        XCTAssertEqual(betweenKeys.wait(timeout: .now() + 2), .success)
        return (release, finished)
    }

    /// The identifiers are copies of the build settings; this fails if the two drift apart, or if the Release
    /// configuration stops taking its identifier from `base.xcconfig`.
    func testTheIdentifiersMatchTheBuildConfigurations() throws {
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("config")
        let debug = config.appendingPathComponent("debug.xcconfig")
        XCTAssertEqual(try setting("PRODUCT_BUNDLE_IDENTIFIER", in: config.appendingPathComponent("base.xcconfig")), NativeCommandTabPolicy.releaseBundleIdentifier)
        XCTAssertEqual(try setting("PRODUCT_BUNDLE_IDENTIFIER", in: debug), "$(KYCLE_DEBUG_BUNDLE_IDENTIFIER)")
        XCTAssertEqual(try setting("KYCLE_DEBUG_BUNDLE_IDENTIFIER", in: debug), NativeCommandTabPolicy.developmentBundleIdentifier)
        XCTAssertNil(try setting("PRODUCT_BUNDLE_IDENTIFIER", in: config.appendingPathComponent("release.xcconfig")), "Release overrides base.xcconfig's identifier")
    }

    private func setting(_ name: String, in xcconfig: URL) throws -> String? {
        try String(contentsOf: xcconfig, encoding: .utf8).components(separatedBy: .newlines)
            .map { $0.components(separatedBy: "//")[0].trimmingCharacters(in: .whitespaces) }
            .first { [name + " ", name + "=", name + "["].contains(where: $0.hasPrefix) }?
            .components(separatedBy: "=").last?.trimmingCharacters(in: .whitespaces)
    }
}
