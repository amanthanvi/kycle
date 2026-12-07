#if DEBUG
import Foundation

/// What one `--benchmark suite` run measures. Parsed from the launch arguments `ai/bench.sh` passes;
/// see `BenchmarkPlanSpecs.md` for the flags and what each scenario holds constant.
struct BenchmarkSuiteOptions: Equatable {
    enum Style: String, CaseIterable {
        case thumbnails, appIcons, titles
    }

    /// 0 means the windows actually open on this Mac, discovered the normal way; above 0, that many
    /// synthetic windows from `BenchmarkFixturePlan`, and no real window enters the model.
    var windowCount = 0
    var style = Style.thumbnails
    var iterations = 20
    var navigationSteps = 5
    var query = "rep"
    var outputPath: String?
    /// Also writes each layout digest's full text there, to see what differs between two builds.
    var digestDirectory: String?
    /// The "Show after" delay; nil keeps the app's default.
    var displayDelayMs: Int?
    /// Launch-only: record the launch timings, write them, and quit without summoning.
    var exitWhenReady = false
    /// QA only: set up the windows, then summon nothing and stay up until the run deadline, so the switcher
    /// can be opened on the synthetic set (`--qa-open=switcher`) and photographed.
    var hold = false
    /// The fictional scene of `DemoScene` instead of the generated set; `windowCount` is then ignored.
    var demoScene = false
    /// One session walked through every tile with a digest per step (`BenchmarkWalk`) instead of the timed summons.
    var walk = false

    var isSynthetic: Bool { windowCount > 0 || demoScene }

    var fixturePlan: BenchmarkFixturePlan {
        demoScene ? DemoScene.plan : BenchmarkFixturePlan.make(windowCount: windowCount)
    }

    static func parse(_ args: [String]) -> BenchmarkSuiteOptions? {
        var options = BenchmarkSuiteOptions()
        for arg in args where arg.hasPrefix("--bench-") {
            guard options.apply(arg) else { return nil }
        }
        guard options.windowCount >= 0, options.iterations > 0, options.navigationSteps >= 0,
              (options.displayDelayMs ?? 0) >= 0 else { return nil }
        return options
    }

    private mutating func apply(_ arg: String) -> Bool {
        let parts = arg.dropFirst("--bench-".count).split(separator: "=", maxSplits: 1).map(String.init)
        let value = parts.count == 2 ? parts[1] : ""
        switch parts[0] {
            case "windows": return assignInt(value) { windowCount = $0 }
            case "iterations": return assignInt(value) { iterations = $0 }
            case "navigation-steps": return assignInt(value) { navigationSteps = $0 }
            case "display-delay": return assignInt(value) { displayDelayMs = $0 }
            case "style":
                guard let parsed = Style(rawValue: value) else { return false }
                style = parsed
            case "query": query = value
            case "scene":
                guard value == "demo" else { return false }
                demoScene = true
            case "output": outputPath = value.isEmpty ? nil : value
            case "digest-dir": digestDirectory = value.isEmpty ? nil : value
            case "exit-when-ready": exitWhenReady = true
            case "hold": hold = true
            case "walk": walk = true
            default: return false
        }
        return true
    }

    private func assignInt(_ value: String, _ assign: (Int) -> Void) -> Bool {
        guard let parsed = Int(value) else { return false }
        assign(parsed)
        return true
    }
}

/// A navigation step is timed only when it moved the selection to another window. One that did not (a single window,
/// or the switcher gone) moves no highlight, so the next commit is unrelated to it; the suite counts it as
/// `navigationDidNotMove` instead. The window is the one the switcher resolves from the index and
/// its target (`SelectionResolver.selectedWindow`), not the index: after an earlier row has gone and before the
/// deferred repaint has reconciled the selection, a step rewrites the index while the same window stays selected. A
/// step from no window (the selected one closed before that repaint) to one that remains is timed: a highlight lands
/// on a tile, which is the repaint the sample measures.
enum BenchmarkNavigation {
    typealias Selection = (index: Int, target: String?)

    /// The id of the window `selection` selects in `windows`. The suite reads the one before a step before its clock
    /// starts, so only the read after the step is inside the sample.
    static func selectedWindow<Window>(_ windows: [Window], _ selection: Selection, id: (Window) -> String) -> String? {
        SelectionResolver.selectedWindow(in: windows, at: selection.index, target: selection.target, id: id).map(id)
    }

    /// `windows` is the list after the step, which a step does not change.
    static func isTimed<Window>(windowBefore: String?, _ windows: [Window], after: Selection?,
                                id: (Window) -> String) -> Bool {
        guard let after, let windowAfter = selectedWindow(windows, after, id: id) else { return false }
        return windowBefore != windowAfter
    }
}

/// The synthetic window set, as plain data: the same count always yields the same apps, titles, sizes
/// and focus order, so two builds are compared on identical input whatever is open on the Mac.
struct BenchmarkFixturePlan: Equatable {
    struct Window: Equatable {
        let appIndex: Int
        let title: String
        let width: Double
        let height: Double
    }

    let appNames: [String]
    /// In most-recently-focused-first order.
    let windows: [Window]

    /// About 3.5 windows per app, which is what a heavy user's switcher holds: a few apps with many windows
    /// (a browser, an editor, Finder) and a long tail with one or two.
    static func appCount(_ windowCount: Int) -> Int {
        guard windowCount > 0 else { return 0 }
        return max(1, Int((Double(windowCount) / 3.5).rounded(.up)))
    }

    static func make(windowCount: Int) -> BenchmarkFixturePlan {
        let apps = appCount(windowCount)
        let names = (0..<apps).map { appName($0) }
        var random = Lcg(seed: 0x5EED)
        let windows = (0..<windowCount).map { i -> Window in
            let appIndex = skewedAppIndex(i, apps, &random)
            let size = sizes[random.next(sizes.count)]
            return Window(appIndex: appIndex, title: title(i, &random), width: size.0, height: size.1)
        }
        return BenchmarkFixturePlan(appNames: names, windows: windows)
    }

    /// Half the windows go to the first quarter of the apps, the rest spread uniformly.
    private static func skewedAppIndex(_ i: Int, _ apps: Int, _ random: inout Lcg) -> Int {
        let heavyApps = max(1, apps / 4)
        return i % 2 == 0 ? random.next(heavyApps) : random.next(apps)
    }

    private static func appName(_ index: Int) -> String {
        let base = appWords[index % appWords.count]
        return index < appWords.count ? base : "\(base) \(index / appWords.count + 1)"
    }

    private static func title(_ i: Int, _ random: inout Lcg) -> String {
        let a = titleWords[random.next(titleWords.count)]
        let b = titleWords[random.next(titleWords.count)]
        let suffix = suffixes[random.next(suffixes.count)]
        return "\(a) \(b) \(i + 1)\(suffix)"
    }

    private static let appWords = ["Atlas", "Beacon", "Cobalt", "Drift", "Ember", "Fable", "Garnet", "Harbor",
        "Iris", "Juniper", "Kestrel", "Lumen", "Meridian", "Nimbus", "Onyx", "Prism", "Quill", "Rivet", "Sable",
        "Tundra", "Umber", "Vertex", "Willow", "Xenon", "Yarrow", "Zephyr"]
    private static let titleWords = ["Quarterly", "report", "Inbox", "Design", "review", "Notes", "Budget",
        "draft", "Release", "plan", "Meeting", "agenda", "Invoice", "Roadmap", "Sprint", "retro", "Photos",
        "export", "Terminal", "build", "Calendar", "week", "Research", "summary", "Contract", "Replies"]
    private static let suffixes = ["", ".md", ".pdf", " — Edited", ".swift", " (2)", " – Preview", ".xlsx"]
    /// Points, as window sizes are. Includes a very wide and a very tall window, which take other tile paths.
    private static let sizes: [(Double, Double)] = [(1440, 900), (1280, 800), (1920, 1080), (900, 700),
        (1100, 1300), (2560, 1080), (640, 480), (1512, 945)]
}

/// Numerical Recipes' 32-bit linear congruential generator: deterministic across runs and platforms,
/// which `SystemRandomNumberGenerator` is not.
struct Lcg {
    private var state: UInt32

    init(seed: UInt32) {
        state = seed
    }

    mutating func next(_ bound: Int) -> Int {
        state = state &* 1664525 &+ 1013904223
        return Int(state >> 8) % bound
    }
}
#endif
