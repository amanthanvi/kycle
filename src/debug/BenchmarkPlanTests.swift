#if DEBUG
import XCTest

final class BenchmarkPlanTests: XCTestCase {
    private func parse(_ args: String...) -> BenchmarkSuiteOptions? {
        BenchmarkSuiteOptions.parse(["Kycle", "--benchmark", "suite"] + args)
    }

    /// No `--bench-` flag → real windows, Thumbnails, 20 iterations, 5 steps, query "rep", stdout.
    func testDefaults() {
        let options = parse()
        XCTAssertEqual(options, BenchmarkSuiteOptions())
        XCTAssertEqual(options?.windowCount, 0)
        XCTAssertEqual(options?.style, .thumbnails)
        XCTAssertEqual(options?.iterations, 20)
        XCTAssertEqual(options?.navigationSteps, 5)
        XCTAssertEqual(options?.query, "rep")
        XCTAssertNil(options?.outputPath)
        XCTAssertNil(options?.displayDelayMs)
        XCTAssertEqual(options?.isSynthetic, false)
    }

    /// Every flag parses into its own field.
    func testAllFlags() {
        let options = parse("--bench-windows=50", "--bench-style=titles", "--bench-iterations=7",
            "--bench-navigation-steps=3", "--bench-query=ab c", "--bench-display-delay=0",
            "--bench-output=/tmp/x.json", "--bench-exit-when-ready", "--bench-digest-dir=/tmp/d", "--bench-hold", "--bench-walk")
        XCTAssertEqual(options?.windowCount, 50)
        XCTAssertEqual(options?.style, .titles)
        XCTAssertEqual(options?.iterations, 7)
        XCTAssertEqual(options?.navigationSteps, 3)
        XCTAssertEqual(options?.query, "ab c")
        XCTAssertEqual(options?.displayDelayMs, 0)
        XCTAssertEqual(options?.outputPath, "/tmp/x.json")
        XCTAssertEqual(options?.exitWhenReady, true)
        XCTAssertEqual(options?.digestDirectory, "/tmp/d")
        XCTAssertEqual(options?.hold, true)
        XCTAssertEqual(options?.walk, true)
        XCTAssertEqual(options?.isSynthetic, true)
    }

    /// A typo must not silently measure the default scenario.
    func testRejectsUnknownFlag() {
        XCTAssertNil(parse("--bench-colour=red"))
        XCTAssertNil(parse("--bench-"))
        XCTAssertNil(parse("--bench-=hold"))
    }

    func testRejectsMalformedNumber() {
        XCTAssertNil(parse("--bench-windows=ten"))
    }

    func testRejectsUnknownStyle() {
        XCTAssertNil(parse("--bench-style=grid"))
    }

    func testRejectsZeroIterations() {
        XCTAssertNil(parse("--bench-iterations=0"))
    }

    func testRejectsNegativeDelay() {
        XCTAssertNil(parse("--bench-display-delay=-1"))
    }

    /// `--bench-scene=demo` sets up `DemoScene`'s windows whatever `--bench-windows` says.
    func testDemoScene() {
        let options = parse("--bench-scene=demo", "--bench-windows=50", "--bench-hold")
        XCTAssertEqual(options?.demoScene, true)
        XCTAssertEqual(options?.isSynthetic, true)
        XCTAssertEqual(options?.fixturePlan, DemoScene.plan)
    }

    func testRejectsUnknownScene() {
        XCTAssertNil(parse("--bench-scene=office"))
    }

    /// Launch arguments meant for the app itself are not `--bench-` flags.
    func testIgnoresOtherArguments() {
        XCTAssertEqual(parse("--qa-pristine-prefs", "--qa-no-menu", "--bench-windows=10")?.windowCount, 10)
    }

    func testPlanIsDeterministic() {
        XCTAssertEqual(BenchmarkFixturePlan.make(windowCount: 50), BenchmarkFixturePlan.make(windowCount: 50))
    }

    /// About 3.5 windows per app, rounded up.
    func testAppCount() {
        XCTAssertEqual([0, 1, 10, 50, 200].map { BenchmarkFixturePlan.appCount($0) }, [0, 1, 3, 15, 58])
    }

    func testWindowCountAndAppRange() {
        let plan = BenchmarkFixturePlan.make(windowCount: 200)
        XCTAssertEqual(plan.windows.count, 200)
        XCTAssertEqual(plan.appNames.count, 58)
        XCTAssertTrue(plan.windows.allSatisfy { (0..<plan.appNames.count).contains($0.appIndex) })
    }

    /// Each title carries its position, so a query can always narrow by title.
    func testTitlesDistinct() {
        let titles = BenchmarkFixturePlan.make(windowCount: 200).windows.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count)
    }

    /// The very wide and very tall windows take their own tile-sizing paths.
    func testSizesIncludeExtremes() {
        let sizes = BenchmarkFixturePlan.make(windowCount: 200).windows.map { "\(Int($0.width))x\(Int($0.height))" }
        XCTAssertTrue(sizes.contains("2560x1080"))
        XCTAssertTrue(sizes.contains("1100x1300"))
    }

    /// A step that left the same window selected is not a latency sample, even when it rewrote the index. One from no
    /// window to one that remains is.
    func testNavigationIsTimedOnlyWhenTheSelectionMoved() {
        func timed(_ windows: [String], _ before: BenchmarkNavigation.Selection,
                   _ after: BenchmarkNavigation.Selection?) -> Bool {
            let windowBefore = BenchmarkNavigation.selectedWindow(windows, before, id: { $0 })
            return BenchmarkNavigation.isTimed(windowBefore: windowBefore, windows, after: after, id: { $0 })
        }
        let windows = ["a", "b", "c", "d", "e"]
        XCTAssertTrue(timed(windows, (0, "a"), (1, "b")))
        XCTAssertTrue(timed(windows, (4, "e"), (0, "a")), "wrapping around moves it")
        XCTAssertFalse(timed(["a"], (0, "a"), (0, "a")), "one window: nothing to move to")
        XCTAssertFalse(timed(windows, (0, "a"), nil), "the switcher is gone")
        XCTAssertFalse(timed(["survivor"], (1, "survivor"), (0, "survivor")),
                       "the window before it has gone, the selection not reconciled: the index moves, the window not")
        XCTAssertTrue(timed(["survivor"], (1, "gone"), (0, "survivor")),
                      "the selected window closed before the repaint: the highlight lands on the one that remains")
    }

    /// Numerical Recipes: state' = state * 1664525 + 1013904223 (mod 2^32), output state' >> 8.
    func testLcgReferenceValues() {
        var lcg = Lcg(seed: 0)
        XCTAssertEqual(lcg.next(1 << 24), Int(UInt32(1013904223) >> 8))
        let second = UInt32(1013904223) &* 1664525 &+ 1013904223
        XCTAssertEqual(lcg.next(1 << 24), Int(second >> 8))
    }
}
#endif
