import XCTest

final class NativeCommandTabPolicyTests: XCTestCase {
    private let kycle = NativeCommandTabPolicy.releaseBundleIdentifier
    private let development = NativeCommandTabPolicy.developmentBundleIdentifier

    /// AltTab's quit gives ⌘⇥ back to macOS, so Kycle writes its own state again, naming AltTab alone as the cause;
    /// other apps quitting change nothing.
    func testAltTabQuittingMakesKycleReapplyItsState() {
        let altTab = AltTabSettingsImport.bundleIdentifier
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: ["com.apple.Safari", altTab, nil], ownBundleIdentifier: kycle, hasShortcuts: true), [altTab])
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: ["com.apple.Safari", nil], ownBundleIdentifier: kycle, hasShortcuts: true), [])
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: [], ownBundleIdentifier: kycle, hasShortcuts: true), [])
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: [altTab], ownBundleIdentifier: altTab, hasShortcuts: true), [],
                       "a build still carrying AltTab's identifier saw itself quit")
    }

    /// Another Kycle quitting, in either order, makes the one left write its own state again: the one that quit
    /// wrote the setting for shortcuts this one cannot see.
    func testAnotherKycleQuittingMakesTheOneLeftReapplyItsState() {
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: [development], ownBundleIdentifier: kycle, hasShortcuts: true), [development], "a development build quit")
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: [kycle], ownBundleIdentifier: development, hasShortcuts: true), [kycle], "the installed app quit")
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: [development], ownBundleIdentifier: development, hasShortcuts: true), [development],
                       "another development build quit")
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: ["\(development).perf"], ownBundleIdentifier: kycle, hasShortcuts: true), [],
                       "a benchmark build never writes the setting")
    }

    /// A Kycle with no shortcut registered yet, still waiting for its permissions, has both keys on as its state: an
    /// AltTab quit, which turns them on itself, is no cause for it, while another Kycle quitting still is.
    func testAKycleWithNoShortcutReappliesOnlyAfterAnotherKycleQuits() {
        let altTab = AltTabSettingsImport.bundleIdentifier
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: [altTab], ownBundleIdentifier: kycle, hasShortcuts: false), [],
                       "its write would race a Kycle that claims ⌘⇥")
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: [development], ownBundleIdentifier: kycle, hasShortcuts: false), [development])
        XCTAssertEqual(NativeCommandTabPolicy.reapplyCauses(amongQuit: [altTab, development, nil], ownBundleIdentifier: kycle, hasShortcuts: false),
                       [development])
    }

    /// A development build leaves ⌘⇥ to the installed Kycle while that one runs.
    func testADevelopmentBuildLeavesCommandTabToTheInstalledKycle() {
        XCTAssertFalse(NativeCommandTabPolicy.developmentBuildRestoresOnExit(isCrashing: false, ownProcessIdentifier: 200, releaseProcessIdentifiers: { [100] }))
        XCTAssertTrue(NativeCommandTabPolicy.developmentBuildRestoresOnExit(isCrashing: false, ownProcessIdentifier: 200, releaseProcessIdentifiers: { [] }))
        XCTAssertTrue(NativeCommandTabPolicy.developmentBuildRestoresOnExit(isCrashing: false, ownProcessIdentifier: 200, releaseProcessIdentifiers: { [200] }),
                      "a development build carrying the release identifier finds only itself")
    }

    /// A crash turns ⌘⇥ back on without asking LaunchServices who else runs.
    func testACrashRestoresWithoutLookingForTheInstalledKycle() {
        var asked = false
        XCTAssertTrue(NativeCommandTabPolicy.developmentBuildRestoresOnExit(isCrashing: true, ownProcessIdentifier: 200, releaseProcessIdentifiers: {
            asked = true
            return [100]
        }))
        XCTAssertFalse(asked)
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

    /// Once an exit path began, a write from the running app is dropped: the exit's write is the last one.
    func testTheExitWriteIsTheLastOne() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        gate.whileRunning { writes.record("running") }
        XCTAssertFalse(gate.hasExitBegun)
        gate.atExit { writes.record("exit") }
        gate.whileRunning { writes.record("re-apply after the exit began") }
        XCTAssertTrue(gate.hasExitBegun)
        XCTAssertEqual(writes.all, ["running", "exit"])
    }

    /// A development build that leaves the setting alone at exit makes no write after it either.
    func testAnExitThatWritesNothingStillEndsTheWrites() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        gate.atExit {}
        gate.whileRunning { writes.record("re-apply after the exit began") }
        XCTAssertEqual(writes.all, [])
    }

    /// The signal queue's exit path meets a re-apply under way on the main thread: that write lands first.
    func testAWriteUnderWayLandsBeforeTheExitWrite() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let done = [expectation(description: "running write"), expectation(description: "exit write")]
        DispatchQueue.global().async {
            gate.whileRunning {
                entered.signal()
                release.wait()
                writes.record("running")
            }
            done[0].fulfill()
        }
        entered.wait()
        DispatchQueue.global().async {
            gate.atExit { writes.record("exit") }
            done[1].fulfill()
        }
        // Gives the exit path time to reach the gate while the write is under way; were it slower, this would pass
        // without testing anything, never fail.
        Thread.sleep(forTimeInterval: 0.05)
        release.signal()
        wait(for: done, timeout: 2)
        XCTAssertEqual(writes.all, ["running", "exit"])
    }

    /// A crash on the thread inside a write (the SIGTRAP handler runs on the crashing thread) still writes at exit.
    func testACrashInsideAWriteStillWritesAtExit() {
        let gate = NativeCommandTabWrites()
        let writes = Writes()
        let done = expectation(description: "exit write")
        DispatchQueue.global().async {
            gate.whileRunning { gate.atExit { writes.record("exit") } }
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
        XCTAssertEqual(writes.all, ["exit"])
    }

    /// The identifiers are copies of the build settings; this fails if the two drift apart, or if the Release
    /// configuration stops taking its identifier from `base.xcconfig`.
    func testTheIdentifiersMatchTheBuildConfigurations() throws {
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("config")
        XCTAssertEqual(try bundleIdentifier(config.appendingPathComponent("base.xcconfig")), NativeCommandTabPolicy.releaseBundleIdentifier)
        XCTAssertEqual(try bundleIdentifier(config.appendingPathComponent("debug.xcconfig")), NativeCommandTabPolicy.developmentBundleIdentifier)
        XCTAssertNil(try bundleIdentifier(config.appendingPathComponent("release.xcconfig")), "Release overrides base.xcconfig's identifier")
    }

    private func bundleIdentifier(_ xcconfig: URL) throws -> String? {
        try String(contentsOf: xcconfig, encoding: .utf8).components(separatedBy: .newlines)
            .map { $0.components(separatedBy: "//")[0].trimmingCharacters(in: .whitespaces) }
            .first { ["PRODUCT_BUNDLE_IDENTIFIER ", "PRODUCT_BUNDLE_IDENTIFIER=", "PRODUCT_BUNDLE_IDENTIFIER["].contains(where: $0.hasPrefix) }?
            .components(separatedBy: "=").last?.trimmingCharacters(in: .whitespaces)
    }
}
