#if DEBUG
import Cocoa

/// `--benchmark suite`: summons the switcher `iterations + 1` times and times what the user waits for, from
/// inside the process. `ai/bench.sh` launches it, collects the JSON it writes, and compares builds.
///
/// Every summon goes through `App.showUi`, the function the global shortcut calls, so the time the OS takes
/// to deliver the shortcut itself is not in these numbers. Each step is timed to the commit that puts its
/// result on screen (`BenchmarkProbe.afterCommit`), once no title in the viewport has a draw pending either.
final class BenchmarkSuite {
    private static var current: BenchmarkSuite?
    private let options: BenchmarkSuiteOptions
    private var samples = [String: [Double]]()
    private var cold = [String: Double]()
    private var values = [String: Any]()
    private var timeouts = [String: Int]()
    /// Addresses, not the images: holding the images would keep every replaced capture alive and double the
    /// footprint this run reports. The price: a new capture given a freed one's address reads as stale, and that
    /// summon's `thumbnailsFresh` times out.
    private var thumbnailsAtSummon = [CGWindowID: ObjectIdentifier]()
    private var iteration = 0
    private var finished = false
    private var walk: BenchmarkWalk?
    private static let stepTimeout = 5.0
    private static let gapBetweenSummons = 0.3
    private static let openIdleWindow = 0.3
    private static let closedIdleWindow = 5.0
    /// A run that has not finished by then writes what it has and quits, so a stalled instance never lingers
    /// on the machine answering nothing.
    private static let runDeadline = 180.0
    private static let walkDeadline = 900.0
    private static var stage = "launching"

    private init(_ options: BenchmarkSuiteOptions) {
        self.options = options
    }

    /// Launch-time half: runs right after `Preferences.initialize`, before anything reads a shortcut or
    /// draws a menubar item. Expects `--qa-pristine-prefs`, which puts every default in the argument domain;
    /// these overrides go on top of it there, so nothing is written to the saved settings.
    static func prepare(_ options: BenchmarkSuiteOptions) {
        var overrides: [String: Any] = [
            "appearanceStyle": "\(BenchmarkSuiteOptions.Style.allCases.firstIndex(of: options.style)!)",
            "menubarIconShown": "false",
            "settingsWindowShownOnFirstLaunch": "true",
        ]
        if let delay = options.displayDelayMs { overrides["windowDisplayDelay"] = "\(delay)" }
        // The hint appears on a timer, a second into an idle summon, so a walk's digests would depend on its pace.
        if options.walk { overrides["showSearchHint"] = "false" }
        // A benchmark instance must not answer the owner's own shortcuts, and keys typed while its panel is
        // key must not close, quit, hide or focus a real window.
        let disabled = (0..<Preferences.maxShortcutCount).map { Preferences.indexToName("nextWindowShortcut", $0) }
            + ["focusWindowShortcut", "closeWindowShortcut", "minDeminWindowShortcut", "toggleFullscreenWindowShortcut",
               "quitAppShortcut", "hideShowAppShortcut"]
        disabled.forEach { overrides[$0] = Preferences.shortcutStorage(nil, "") }
        // A held synthetic fixture can also exercise first launch. Display the real shortcut
        // in the lesson without registering its global hotkey on the owner's Mac.
        if options.hold && options.isSynthetic && QaLifecycle.enabled {
            for key in ["menubarIconShown", "settingsWindowShownOnFirstLaunch", "nextWindowShortcut"] {
                overrides.removeValue(forKey: key)
            }
        }
        let domain = UserDefaults.argumentDomain
        let pinned = UserDefaults.standard.volatileDomain(forName: domain)
        UserDefaults.standard.removeVolatileDomain(forName: domain)
        UserDefaults.standard.setVolatileDomain(pinned.merging(overrides) { _, override in override }, forName: domain)
        overrides.keys.forEach { CachedUserDefaults.removeFromCache($0) }
        Preferences.invalidateAllCache()
        if options.isSynthetic { BenchmarkFixture.refuseRealProcesses() }
        DispatchQueue.main.asyncAfter(deadline: .now() + (options.walk ? walkDeadline : runDeadline)) { stalled(options) }
    }

    private static func stalled(_ options: BenchmarkSuiteOptions) {
        let suite = current ?? BenchmarkSuite(options)
        suite.timeouts["stalledAt." + stage, default: 0] += 1
        suite.finish()
    }

    static func start(_ options: BenchmarkSuiteOptions) {
        let suite = BenchmarkSuite(options)
        current = suite
        suite.recordLaunch()
    }

    // MARK: launch

    private func recordLaunch() {
        Self.stage = "settling"
        values["launchToReadyMs"] = BenchmarkProbe.secondsSinceProcessStart().map { $0 * 1000 }
        values["footprintAtReadyMB"] = BenchmarkProbe.footprintMB().current
        BenchmarkProbe.install()
        if options.isSynthetic {
            let t = BenchmarkProbe.now
            BenchmarkFixture.install(options.fixturePlan, demo: options.demoScene)
            values["fixtureBuildMs"] = (BenchmarkProbe.now - t) * 1000
            after(2.0) { self.waitForIcons(deadline: BenchmarkProbe.now + 30) }
        } else {
            waitForInventory(deadline: BenchmarkProbe.now + 15)
        }
    }

    private func waitForIcons(deadline: Double) {
        guard BenchmarkFixture.hasRenderedIcons || BenchmarkProbe.now > deadline else {
            after(0.05) { self.waitForIcons(deadline: deadline) }
            return
        }
        settled()
    }

    /// The launch inventory is asked for 1s after launch and lands a few hundred ms later.
    private func waitForInventory(deadline: Double) {
        let landed = !Windows.list.isEmpty && !WindowSurfaceInventory.isDiscoveryPending
        guard landed || BenchmarkProbe.now > deadline else {
            after(0.05) { self.waitForInventory(deadline: deadline) }
            return
        }
        values["launchToInventoryMs"] = landed ? BenchmarkProbe.secondsSinceProcessStart().map { $0 * 1000 } : nil
        after(2.0) { self.settled() }
    }

    private func settled() {
        values["footprintAfterSetupMB"] = BenchmarkProbe.footprintMB().current
        values["windowsInModel"] = Windows.list.count
        guard !options.exitWhenReady else { finish(); return }
        guard !options.hold else { return }
        guard !options.walk else { return startWalk() }
        let cpu = BenchmarkProbe.cpuSeconds()
        after(Self.closedIdleWindow) {
            self.values["closedIdleCpuPercent"] = (BenchmarkProbe.cpuSeconds() - cpu) / Self.closedIdleWindow * 100
            self.summon()
        }
    }

    private func startWalk() {
        Self.stage = "walk"
        walk = BenchmarkWalk(options) { walkValues in
            self.values.merge(walkValues) { $1 }
            self.finish()
        }
        walk?.run()
    }

    // MARK: one summon

    private func summon() {
        guard iteration <= options.iterations else { finish(); return }
        Self.stage = "summon\(iteration)"
        // A locked screen or a sleeping display stops captures, so such a summon never completes. Counted to
        // flag the run, not to excuse it.
        if ScreenLockEvents.isScreenLocked || CGDisplayIsAsleep(CGMainDisplayID()) != 0 { timeouts["screenUnavailable", default: 0] += 1 }
        thumbnailsAtSummon = currentThumbnails()
        let cpu = BenchmarkProbe.cpuSeconds()
        let t0 = BenchmarkProbe.now
        App.showUi(0)
        waitFor("firstFrame", since: t0, until: { SwitcherSession.current?.panelShownAt != nil }) {
            if self.iteration == 0 { self.values["coldUpscaledIcons"] = BenchmarkProbe.upscaledIcons(self.viewportTiles()) }
            self.waitForComplete(t0) {
                self.measureOpenIdle {
                    self.recordDigest("digestSummon")
                    self.navigate(self.options.navigationSteps) {
                        self.recordDigest("digestNavigation")
                        self.search(Array(self.options.query)) {
                            self.recordDigest("digestSearch")
                            self.dismiss(cpu)
                        }
                    }
                }
            }
        }
    }

    private func waitForComplete(_ t0: Double, _ then: @escaping () -> Void) {
        values["visibleTiles"] = viewportTiles().count
        waitFor("complete", since: t0, until: { self.isComplete(fresh: false) }) {
            guard self.options.style == .thumbnails else { then(); return }
            self.waitFor("thumbnailsFresh", since: t0, until: { self.isComplete(fresh: true) }) {
                self.values["staleTiles"] = self.staleTileCount()
                then()
            }
        }
    }

    private func measureOpenIdle(_ then: @escaping () -> Void) {
        let cpu = BenchmarkProbe.cpuSeconds()
        after(Self.openIdleWindow) {
            self.record("openIdleCpuPercent", (BenchmarkProbe.cpuSeconds() - cpu) / Self.openIdleWindow * 100)
            then()
        }
    }

    private func navigate(_ remaining: Int, _ then: @escaping () -> Void) {
        guard remaining > 0, let session = SwitcherSession.current else { then(); return }
        let windowBefore = BenchmarkNavigation.selectedWindow(
            Windows.list, (index: session.selectedIndex, target: session.selectedTarget), id: { $0.id })
        let t = BenchmarkProbe.now
        App.cycleSelection(.leading)
        let after = SwitcherSession.current.map { (index: $0.selectedIndex, target: $0.selectedTarget) }
        guard BenchmarkNavigation.isTimed(windowBefore: windowBefore, Windows.list, after: after, id: { $0.id }) else {
            timeouts["navigationDidNotMove", default: 0] += 1
            DispatchQueue.main.async { self.navigate(remaining - 1, then) }
            return
        }
        waitFor("navigation", since: t, until: { true }) {
            DispatchQueue.main.async { self.navigate(remaining - 1, then) }
        }
    }

    /// Typed through the field editor's `insertText`, the call a keystroke ends in once AppKit has routed it,
    /// so the text system and the `textDidChange` path run exactly as they do for a key.
    private func search(_ remaining: [Character], _ then: @escaping () -> Void) {
        guard !remaining.isEmpty else { then(); return }
        guard !TilesView.isSearchEditing else { type(remaining, then); return }
        TilesView.enableSearchEditing()
        after(0.05) { self.type(remaining, then) }
    }

    private func type(_ remaining: [Character], _ then: @escaping () -> Void) {
        guard let character = remaining.first, SwitcherSession.isActive else {
            values["searchResults"] = Windows.list.filter { Windows.shouldDisplay($0) }.count
            then()
            return
        }
        guard let editor = TilesView.searchField.currentEditor() as? NSTextView else {
            timeouts["searchFieldNotEditing", default: 0] += 1
            then()
            return
        }
        let t = BenchmarkProbe.now
        editor.insertText(String(character), replacementRange: editor.selectedRange())
        waitFor("searchKeystroke", since: t, until: { true }) {
            DispatchQueue.main.async { self.type(Array(remaining.dropFirst()), then) }
        }
    }

    private func dismiss(_ cpuAtSummon: Double) {
        App.hideUi()
        after(Self.gapBetweenSummons) {
            self.record("cpuMsPerSummon", (BenchmarkProbe.cpuSeconds() - cpuAtSummon) * 1000)
            self.iteration += 1
            self.summon()
        }
    }

    // MARK: completeness

    private func viewportTiles() -> [TileView] {
        guard let scrollView = TilesView.scrollView else { return [] }
        let visible = scrollView.documentVisibleRect
        let count = min(TilesView.recycledViews.count, Windows.list.count)
        return TilesView.recycledViews.prefix(count).filter { $0.frame != .zero && $0.destination != nil && visible.intersects($0.frame) }
    }

    /// Every tile in the viewport has its title, its icon and, in the Thumbnails style, the window's
    /// screenshot (not the app-icon placeholder); with `fresh`, a screenshot delivered during this summon.
    private func isComplete(fresh: Bool) -> Bool {
        let tiles = viewportTiles()
        guard TilesPanel.shared.isVisible, !tiles.isEmpty else { return false }
        return tiles.allSatisfy { tileIsComplete($0, fresh) }
    }

    private func tileIsComplete(_ tile: TileView, _ fresh: Bool) -> Bool {
        guard let window = tile.destination else { return false }
        if !tile.label.isHidden && tile.label.stringValue.isEmpty { return false }
        if !tile.appIcon.isHidden && tile.appIcon.contents == nil && window.icon != nil { return false }
        guard !tile.thumbnail.isHidden, Self.canBeCaptured(window) else { return true }
        guard let image = Self.image(window.thumbnail), (tile.thumbnail.contents as AnyObject?) === image else { return false }
        return !fresh || thumbnailsAtSummon[window.cgWindowId!] != ObjectIdentifier(image)
    }

    private func staleTileCount() -> Int {
        viewportTiles().filter { !tileIsComplete($0, true) }.count
    }

    /// No title in the viewport has a draw pending. A hidden one is not drawn (measured: none of the title draws in
    /// eight synthetic scenarios, 10 to 1000 windows in all three styles, was of a hidden label), so it is not waited
    /// for.
    private func titlesDrawn() -> Bool {
        viewportTiles().allSatisfy { $0.label.isHiddenOrHasHiddenAncestor || BenchmarkProbe.isDrawn($0.label) }
    }

    private static func canBeCaptured(_ window: Window) -> Bool {
        window.cgWindowId != nil && !window.isWindowlessApp && !window.isMinimized && !window.isHidden
    }

    private static func image(_ contents: CALayerContents?) -> AnyObject? {
        switch contents {
            case .cgImage(let image?): return image
            case .pixelBuffer(let buffer?): return CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue()
            default: return nil
        }
    }

    private func currentThumbnails() -> [CGWindowID: ObjectIdentifier] {
        var map = [CGWindowID: ObjectIdentifier]()
        for window in Windows.list {
            if let wid = window.cgWindowId, let image = Self.image(window.thumbnail) { map[wid] = ObjectIdentifier(image) }
        }
        return map
    }

    // MARK: layout digest

    /// A fingerprint of what the switcher shows, so two builds can be shown to show the same thing: per displayed tile
    /// in list order, its window, frame and the frames of its parts, and for a tile in the viewport its title's frame
    /// and text; plus the panel, the visible rect and the selection. A title out of view is left out: what it holds
    /// is not on screen, and a build may set it only once it scrolls in, which the walk checks step by step.
    /// Taken on the first warm summon, once its idle period is over, when every capture has landed.
    private func recordDigest(_ key: String) {
        guard iteration == 1 else { return }
        let visible = TilesView.scrollView.documentVisibleRect
        var text = "panel:\(TilesPanel.shared.frame.size) doc:\(TilesView.scrollView.documentView?.frame.size ?? .zero) "
            + "visible:\(visible) sel:\(SwitcherSession.current?.selectedIndex ?? -1) scroll:\(TilesView.currentScrollOrigin())\n"
        for (i, tile) in TilesView.recycledViews.prefix(Windows.list.count).enumerated() where tile.destination != nil {
            let title = !visible.intersects(tile.frame) ? "out of view"
                : (tile.label.isHidden ? "-" : "\(tile.label.frame)") + tile.label.attributedStringValue.string
            text += "\(i) \(tile.destination?.cgWindowId ?? 0) \(tile.frame) t:\(tile.thumbnail.isHidden ? "-" : "\(tile.thumbnail.frame)") "
                + "i:\(tile.appIcon.frame) l:\(title) "
                + "s:\(tile.statusIcons.frame) d:\(tile.visibleBadge.map { "\($0.frame)" } ?? "-") "
                + "h:\(tile.appIconHighlight.isHidden ? "-" : "\(tile.appIconHighlight.frame)")\n"
        }
        values[key] = Self.fnv1a(text)
        if let directory = options.digestDirectory {
            FileManager.default.createFile(atPath: "\(directory)/\(key).txt", contents: text.data(using: .utf8))
        }
    }

    private static func fnv1a(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }

    // MARK: plumbing

    private func waitFor(_ metric: String, since t0: Double, until condition: @escaping () -> Bool, _ then: @escaping () -> Void) {
        var done = false
        BenchmarkProbe.afterCommit(when: { condition() && self.titlesDrawn() }) { t in
            guard !done else { return }
            done = true
            self.record(metric, (t - t0) * 1000)
            then()
        }
        after(Self.stepTimeout) {
            guard !done else { return }
            done = true
            BenchmarkProbe.cancelWaiters()
            self.timeouts[metric, default: 0] += 1
            then()
        }
    }

    /// The first summon after launch is the cold one: no thumbnail captured yet, every tile built for the
    /// first time. It is reported on its own rather than mixed into the warm samples.
    private func record(_ metric: String, _ value: Double) {
        if iteration == 0 {
            if cold[metric] == nil { cold[metric] = value }
        } else {
            samples[metric, default: []].append(value)
        }
    }

    private func after(_ seconds: Double, _ block: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: block)
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        let footprint = BenchmarkProbe.footprintMB()
        values["footprintAtEndMB"] = footprint.current
        values["footprintPeakMB"] = footprint.peak
        let report: [String: Any] = [
            "schema": 1,
            "scenario": ["windows": options.windowCount, "style": options.style.rawValue, "iterations": options.iterations,
                         "navigationSteps": options.navigationSteps, "query": options.query,
                         "mode": options.isSynthetic ? "synthetic" : "real",
                         "displayDelayMs": Preferences.windowDisplayDelayInMs],
            "values": values,
            "cold": cold,
            "samples": samples,
            "timeouts": timeouts,
        ]
        write(report)
        App.shared.terminate(nil)
    }

    private func write(_ report: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]) else { return }
        if let path = options.outputPath {
            FileManager.default.createFile(atPath: path, contents: data)
        } else {
            FileHandle.standardOutput.write(data)
        }
    }
}
#endif
