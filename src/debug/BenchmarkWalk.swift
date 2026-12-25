#if DEBUG
import Cocoa

/// `--benchmark suite --bench-walk`: one switcher session driven through every tile, scrolled through in steps,
/// searched and cleared, hovered, autoscrolled and changed under (a window retitled, captured, closed, opened), then
/// summoned again, left by each way out and reset with titles still held back, summoned with a second shortcut's own
/// settings, and summoned after settings changes. After each step it fingerprints what the viewport shows and the
/// panel's accessibility tree, so two builds can be shown to behave the same (`ai/bench.sh walk`, docs/benchmark.md).
///
/// Per step, three texts, each hashed into `steps.tsv` and written once per distinct hash into the digest directory:
/// - `fc`: the viewport at the first commit after the step, so a tile that is completed a turn late differs, and
///   where each displayed tile's title sits vertically, in view or not;
/// - `vp`: the viewport once no title in it has a draw pending (the benchmark's endpoint);
/// - `ax`: the accessibility tree as AppKit answers it to VoiceOver, every tile included, after a short settle.
final class BenchmarkWalk {
    private struct Step {
        let name: String
        var delay = 0.0
        var until: (() -> Bool)?
        let action: () -> Void
    }

    private let options: BenchmarkSuiteOptions
    private let directory: String
    private let finished: ([String: Any]) -> Void
    private var phases = [() -> [Step]]()
    private var pending = [Step]()
    private var lines = [String]()
    private var written = Set<String>()
    private var timeouts = [String]()
    private var footprints = [Double]()
    private var thumbnailsAtSummon = [CGWindowID: ObjectIdentifier]()
    /// The most tiles displayed out of the viewport at a step with a query typed: titles a build may hold back.
    private var outOfViewWhileSearching = 0
    private var unusedImages = 0
    private var upscaledIcons = 0
    private var hitsThroughSearchField = 0
    private var missedVisibleTiles = 0
    private var invalidTileBindings = 0
    /// Displayed tiles holding their title back (`heldTitles`) just before the steps that leave, reset or change
    /// settings with a query typed, and whether the retitled tile held its title, by step name.
    private var heldAt = [String: Int]()
    /// Steps during which the panel was up, a session open, and the panel not the key window (`watchPanelKey`), by
    /// line in `steps.tsv`.
    private var panelNotKey = Set<Int>()
    private var panelLostKey = false
    /// What took the key while the panel was up, by line in `steps.tsv`: a window of this app (its class), or another
    /// app while this one was active; the panel does not activate it, so another app taking the key mostly goes unseen.
    private var keyTakenBy = [Int: String]()
    private static let settle = 0.03
    private static let repaintWait = 0.6
    /// How long `retitleBeforeRepaint` keeps the switcher's repaint back, in milliseconds.
    private static let repaintHold = 1500
    private static let stepTimeout = 8.0
    private static let summonCycles = 15

    init(_ options: BenchmarkSuiteOptions, _ finished: @escaping ([String: Any]) -> Void) {
        self.options = options
        directory = options.digestDirectory ?? NSTemporaryDirectory()
        self.finished = finished
    }

    func run() {
        phases = [summonPhase("summon"), navigationPhase, scrollPhase, wheelPhase, pointerPhase, searchPhase,
                  windowChangePhase, scrollPhase, resummonPhase, exitPhase, preferencesPhase, memoryPhase]
        watchPanelKey()
        advance()
    }

    // MARK: phases

    private func summonPhase(_ name: String, _ shortcut: Int = 0) -> () -> [Step] {
        { [Step(name: name, until: { self.summonSettled() }) { self.summon(shortcut) }] }
    }

    private func summon(_ shortcut: Int) {
        thumbnailsAtSummon = Self.currentThumbnails()
        App.showUi(shortcut)
    }

    private func navigationPhase() -> [Step] {
        let count = displayedIndexes().count
        var steps = (0...count).map { i in Step(name: "leading\(i)") { App.cycleSelection(.leading) } }
        steps += (0..<3).map { i in Step(name: "trailing\(i)") { App.cycleSelection(.trailing) } }
        return steps + rowsPhase()
    }

    /// Down through every row and past the last, then up two.
    private func rowsPhase() -> [Step] {
        (0...TilesView.rows.count).map { i in Step(name: "down\(i)") { App.cycleSelection(.down) } }
            + (0..<2).map { i in Step(name: "up\(i)") { App.cycleSelection(.up) } }
    }

    /// Down in steps that never line up with a row, back up in larger ones, then the two jumps.
    private func scrollPhase() -> [Step] {
        guard let scrollView = TilesView.scrollView, let document = scrollView.documentView else { return [] }
        let height = scrollView.contentView.bounds.height
        let maxY = max(0, document.frame.height - height)
        var targets = Array(stride(from: 0, through: maxY, by: max(1, (height * 0.37).rounded()))) + [maxY]
        targets += Array(stride(from: maxY, through: 0, by: -max(1, (height * 0.61).rounded()))) + [0, maxY, 0]
        return targets.enumerated().map { i, y in Step(name: "scroll\(i)@\(Int(y))") { Self.scroll(to: y) } }
    }

    private func wheelPhase() -> [Step] {
        let deltas = Array(repeating: Int32(-53), count: 12) + Array(repeating: Int32(97), count: 12)
        return deltas.enumerated().map { i, dy in Step(name: "wheel\(i)\(dy)") { Self.wheel(dy) } }
    }

    /// Hovers and drags over tiles that have just scrolled in, and a drag that autoscrolls.
    private func pointerPhase() -> [Step] {
        guard let document = TilesView.scrollView?.documentView else { return [] }
        let middle = max(0, (document.frame.height - TilesView.scrollView.contentView.bounds.height) / 2).rounded()
        var steps = [Step(name: "scrollMiddle@\(Int(middle))") { Self.scroll(to: middle) }]
        steps += ["first", "middle", "last"].map { which in Step(name: "hover-\(which)") { self.hover(which) } }
        steps.append(Step(name: "drag-over-first") { self.dragOver() })
        steps += (0..<4).map { i in Step(name: "autoscroll\(i)") { Self.autoscroll(down: i < 3) } }
        steps.append(Step(name: "hover-reset") { TilesView.thumbnailOverView.resetHoveredWindow() })
        return steps
    }

    private func searchPhase() -> [Step] {
        guard !options.query.isEmpty else { return [] }
        let steps = [Step(name: "search-on", delay: 0.1) { TilesView.enableSearchEditing() }] + Self.typing("type-", options.query)
        phases.insert(contentsOf: [navigationPhase, scrollPhase, wheelPhase, pointerPhase, windowChangePhase, scrollPhase,
                                   searchChangePhase, clearSearchPhase], at: 0)
        return steps
    }

    /// A window retitled out of view, then the switcher reset as a screen or system appearance change resets it: it
    /// shows no tile until the next refresh, so this comes last.
    private func searchChangePhase() -> [Step] {
        guard let last = displayedIndexes().last else { return [] }
        let window = Windows.list[last]
        return [Step(name: "search-retitle-offscreen", delay: Self.repaintWait) { Self.retitle(window, "Replies reported during the search") },
                Step(name: "search-reset", delay: Self.repaintWait) { App.resetPreferencesDependentComponents() }]
    }

    private func clearSearchPhase() -> [Step] {
        var steps = (0..<options.query.count).map { i in Step(name: "delete\(i)") { Self.editor()?.deleteBackward(nil) } }
        steps += Self.typing("nomatch-", "xqzj")
        steps.append(Step(name: "clear-all") { Self.editor()?.selectAll(nil); Self.editor()?.deleteBackward(nil) })
        steps.append(Step(name: "search-off", delay: 0.1) { TilesView.disableSearchMode() })
        return steps
    }

    /// A window retitled, captured and closed, one in the viewport and one out of it, and a window opened.
    private func windowChangePhase() -> [Step] {
        let displayed = displayedIndexes()
        let visible = viewportIndexes()
        guard displayed.count > 3, let firstVisible = visible.first else { return [] }
        let offscreen = displayed.last { !visible.contains($0) } ?? displayed[displayed.count - 1]
        let near = Windows.list[firstVisible], far = Windows.list[offscreen]
        let nearClosed = Windows.list[visible.count > 1 ? visible[1] : firstVisible]
        let farClosed = Windows.list[displayed[displayed.count - 2]]
        let wait = Self.repaintWait
        return [
            Step(name: "retitle-visible", delay: wait) { Self.retitle(near, "Renamed while open: a title long enough to be truncated in every style of the switcher") },
            Step(name: "retitle-offscreen", delay: wait) { Self.retitle(far, "Renamed out of view: another long title to be truncated wherever it lands later") },
            Step(name: "capture-visible", delay: wait) { _ = BenchmarkFixture.capture([near], .refreshUiAfterExternalEvent, nil) },
            Step(name: "capture-offscreen", delay: wait) { _ = BenchmarkFixture.capture([far], .refreshUiAfterExternalEvent, nil) },
            Step(name: "close-visible", delay: wait) { Windows.removeWindows([nearClosed], true) },
            Step(name: "close-offscreen", delay: wait) { Windows.removeWindows([farClosed], true) },
            Step(name: "open", delay: wait) { BenchmarkFixture.openWindow("Opened while the switcher was up") },
        ]
    }

    private func resummonPhase() -> [Step] {
        [Step(name: "hide", delay: 0.4) { App.hideUi() }, summonPhase("summon-again")()[0],
         Step(name: "scroll-bottom") { Self.scroll(to: .greatestFiniteMagnitude) },
         Step(name: "hide-again", delay: 0.4) { App.hideUi() }, summonPhase("summon-third")()[0]]
    }

    /// The switcher left by each way out with `broadQuery` typed and nothing scrolled, so the titles out of view are
    /// still held back where a build holds them back, then summoned on each shortcut without a query and with
    /// `broadQuery`, each scrolled through. The second shortcut has its own style, size, theme and search on release
    /// (`secondShortcutSettings`): it is left by a click on a tile and by Escape, the first by Return. Right after
    /// Escape, a reset, as a screen or appearance change makes, with the second shortcut's titles held back under its
    /// appearance. After Return, the searches on each shortcut are also walked down the rows, wheeled, hovered and
    /// dragged through and changed under. Last, a reset while the switcher is up (`openReset`).
    private func exitPhase() -> [Step] {
        guard !options.query.isEmpty else { return [] }
        let afterwards: (String, [Int], Bool) -> [() -> [Step]] = { exit, shortcuts, walked in
            shortcuts.flatMap { s in
                self.session("\(exit)-s\(s)-plain", s, "") + [self.hide("\(exit)-s\(s)-plain")]
                    + self.session("\(exit)-s\(s)-query", s, Self.broadQuery, walked) + [self.hide("\(exit)-s\(s)-query")]
            }
        }
        let reset = { [Step(name: "escape-reset", delay: 0.4) { self.noteHeld("escape-reset"); App.resetPreferencesDependentComponents() }] }
        phases.insert(contentsOf: leaving(.return, 0) + afterwards("return", [1, 0], true)
            + leaving(.click, 1) + afterwards("click", [0, 1], false)
            + leaving(.escape, 1) + [reset] + afterwards("escape", [0, 1], false)
            + openReset(1) + openReset(0), at: 0)
        return [Step(name: "second-shortcut-settings", delay: 0.4) { App.hideUi(); Self.setPreferences(Self.secondShortcutSettings()) }]
    }

    private enum Exit: String {
        case `return`, click, escape
    }

    /// Matches more windows than fit in the viewport in every style, `appIcons-large` included.
    private static let broadQuery = "e"

    /// `searched`, then a scroll through; `walked`, also down the rows, wheeled, hovered, dragged and changed under
    /// first.
    private func session(_ name: String, _ shortcut: Int, _ query: String, _ walked: Bool = false) -> [() -> [Step]] {
        [searched(name, shortcut, query)] + (walked ? [rowsPhase, wheelPhase, pointerPhase, windowChangePhase] : []) + [scrollPhase]
    }

    /// A summon with the shortcut, then `query` typed.
    private func searched(_ name: String, _ shortcut: Int, _ query: String) -> () -> [Step] {
        let summon = summonPhase("\(name)-summon", shortcut)
        let search = query.isEmpty ? [] : [Step(name: "\(name)-search-on", delay: 0.1) { TilesView.enableSearchEditing() }]
            + Self.typing("\(name)-type-", query)
        return { summon() + search }
    }

    private func hide(_ name: String) -> () -> [Step] {
        { [Step(name: "\(name)-hide", delay: 0.4) { App.hideUi() }] }
    }

    /// A summon with the shortcut and `broadQuery` typed, left by `exit` straight away. Return and a click on a tile
    /// focus a window, here one the OS refuses (`FocusIntents.refuseNextForQa`), so no window is focused; Escape
    /// closes a session that started in search.
    private func leaving(_ exit: Exit, _ shortcut: Int) -> [() -> [Step]] {
        let name = exit.rawValue
        let leave = Step(name: "\(name)-leave", delay: 0.4, until: { !TilesPanel.shared.isVisible }) {
            self.noteHeld("\(name)-leave")
            switch exit {
                case .return:
                    FocusIntents.shared.refuseNextForQa()
                    App.focusTarget()
                case .click:
                    let visible = self.viewportIndexes()
                    guard !visible.isEmpty else { return }
                    FocusIntents.shared.refuseNextForQa()
                    TilesView.recycledViews[visible[visible.count / 2]].activate()
                case .escape:
                    ShortcutActions.execute("cancelShortcut")
            }
        }
        return [searched(name, shortcut, Self.broadQuery), { [leave] }]
    }

    /// With `broadQuery` typed and titles held back, the shortcut's size changed, which resets the switcher while it
    /// is up under another font than its tiles were filled at, as a display change can with the automatic size
    /// (`ScreensEvents`; `Appearance.update` applies the large size until the next layout resolves it); the selection
    /// then moved down the rows before anything repaints (in App Icons, each move sets the selected tile's title
    /// frame), a keystroke, a scroll through and the rows again. The size goes back once the switcher is hidden.
    private func openReset(_ shortcut: Int) -> [() -> [Step]] {
        let name = "open-reset-s\(shortcut)"
        let key = Preferences.indexToName("appearanceSizeOverride", shortcut)
        var size = AppearanceSizePreference.large
        let reset = { [Step(name: name, delay: 0.4) {
            self.noteHeld(name)
            size = Preferences.effectiveAppearanceSize(shortcut)
            Self.setPreferences([key: (size == .large ? AppearanceSizePreference.small : .large).indexAsString])
        }] }
        let restore = { [Step(name: "\(name)-restore", delay: 0.4) { App.hideUi(); Self.setPreferences([key: size.indexAsString]) }] }
        return [searched(name, shortcut, Self.broadQuery), reset, rowsPhase, { Self.typing("\(name)-type-", "r") }, scrollPhase,
                rowsPhase, restore]
    }

    /// As the second shortcut's settings override the general ones. Its apps setting shows the active app's windows
    /// by default, none of which are synthetic, so it shows every app's.
    private static func secondShortcutSettings() -> [String: String] {
        let styles = AppearanceStylePreference.allCases
        let style = styles[(styles.firstIndex(of: Preferences.appearanceStyle)! + 1) % styles.count]
        let size: AppearanceSizePreference = Preferences.appearanceSize == .large ? .small : .large
        let theme: AppearanceThemePreference = Preferences.appearanceTheme == .dark ? .light : .dark
        return [Preferences.indexToName("appsToShow", 1): AppsToShowPreference.all.indexAsString,
                Preferences.indexToName("shortcutStyleOverride", 1): ShortcutStylePreference.searchOnRelease.indexAsString,
                Preferences.indexToName("appearanceStyleOverride", 1): style.indexAsString,
                Preferences.indexToName("appearanceSizeOverride", 1): size.indexAsString,
                Preferences.indexToName("appearanceThemeOverride", 1): theme.indexAsString]
    }

    /// Settings changed between summons, as the Settings window changes them (`setPreferences`): another style, then
    /// the other title truncations and title contents, each summoned, scrolled, searched for `broadQuery`, a window
    /// retitled under the search (`retitleBeforeRepaint`), scrolled, cleared, and searched again, so the next change
    /// comes with titles held back.
    private func preferencesPhase() -> [Step] {
        let styles = AppearanceStylePreference.allCases
        let style = Preferences.appearanceStyle
        let otherStyle = styles[(styles.firstIndex(of: style)! + 1) % styles.count]
        let variants: [[String: String]] = [
            ["appearanceStyle": otherStyle.indexAsString],
            ["appearanceStyle": style.indexAsString, "titleTruncation": TitleTruncationPreference.middle.indexAsString,
             "showTitles": ShowTitlesPreference.appNameAndWindowTitle.indexAsString],
            ["titleTruncation": TitleTruncationPreference.start.indexAsString, "showTitles": ShowTitlesPreference.appName.indexAsString],
        ]
        phases.insert(contentsOf: variants.enumerated().flatMap { i, values in variantPhases("prefs\(i)", values) }, at: 0)
        return []
    }

    private func variantPhases(_ name: String, _ values: [String: String]) -> [() -> [Step]] {
        let summon = { [Step(name: "\(name)-hide", delay: 0.4) { self.noteHeld("\(name)-hide"); App.hideUi(); Self.setPreferences(values) },
                        self.summonPhase("\(name)-summon")()[0]] }
        let search: (String) -> () -> [Step] = { prefix in
            { [Step(name: "\(prefix)-search-on", delay: 0.1) { TilesView.enableSearchEditing() }] + Self.typing("\(prefix)-type-", Self.broadQuery) }
        }
        let clear = { [Step(name: "\(name)-clear-all") { Self.editor()?.selectAll(nil); Self.editor()?.deleteBackward(nil) },
                       Step(name: "\(name)-search-off", delay: 0.1) { TilesView.disableSearchMode() }] }
        guard !options.query.isEmpty else { return [summon, scrollPhase, scrollPhase] }
        return [summon, scrollPhase, search(name), { self.retitleBeforeRepaint(name) }, scrollPhase, clear, search("\(name)-again")]
    }

    /// The last displayed window out of view with a match in its title, its title held back where a build holds it,
    /// retitled to its app's name and scrolled into view before the switcher repaints for it: the repaint is kept back
    /// (`App.deferRepaintsForQa`) as a repaint's quiet period keeps it back after a costly one. With app names and
    /// window titles shown, the name moves where the match falls in the title. Then the repaint.
    private func retitleBeforeRepaint(_ name: String) -> [Step] {
        let visible = viewportIndexes()
        guard let index = displayedIndexes().last(where: { i in
            guard let window = TilesView.recycledViews[i].destination else { return false }
            return !visible.contains(i) && window.searchResult?.title != nil && window.title != window.application.localizedName
        }), let window = TilesView.recycledViews[index].destination, let appName = window.application.localizedName else { return [] }
        let tile = TilesView.recycledViews[index]
        return [Step(name: "\(name)-retitle-scroll-in") {
                    self.heldAt["\(name)-retitle-scroll-in"] = Self.holdsTitle(tile) ? 1 : 0
                    App.deferRepaintsForQa(Self.repaintHold)
                    Self.retitle(window, appName)
                    self.heldAt["\(name)-retitled"] = window.title == appName ? 1 : 0
                    Self.scroll(to: max(0, tile.frame.midY - TilesView.scrollView.contentView.bounds.height / 2))
                },
                Step(name: "\(name)-retitle-repainted", delay: Double(Self.repaintHold) / 1000 + Self.repaintWait) {}]
    }

    /// Through `Preferences.set`, as the Settings window sets one (`LabelAndControl.controlWasChanged`), which saves it in
    /// this build's own settings (`ai/bench.sh` clears them around every run) and dispatches the change. First in the
    /// argument domain, where `BenchmarkSuite.prepare` pinned every setting and which reads come from first.
    private static func setPreferences(_ values: [String: String]) {
        let domain = UserDefaults.argumentDomain
        let pinned = UserDefaults.standard.volatileDomain(forName: domain)
        UserDefaults.standard.removeVolatileDomain(forName: domain)
        UserDefaults.standard.setVolatileDomain(pinned.merging(values) { $1 }, forName: domain)
        values.sorted { $0.key < $1.key }.forEach { Preferences.set($0.key, $0.value) }
    }

    /// No growth with the number of summons: the footprint after each of these is reported.
    private func memoryPhase() -> [Step] {
        (0..<Self.summonCycles).flatMap { i in
            [Step(name: "cycle\(i)-hide", delay: 0.3) { App.hideUi(); self.footprints.append(BenchmarkProbe.footprintMB().current) },
             Step(name: "cycle\(i)-show", until: { self.summonSettled() }) { self.summon(0) }]
        }
    }

    // MARK: actions

    private static func scroll(to y: CGFloat) {
        guard let scrollView = TilesView.scrollView, let document = scrollView.documentView else { return }
        let maxY = max(0, document.frame.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(y, maxY)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private static func wheel(_ dy: Int32) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0),
              let wheel = NSEvent(cgEvent: event) else { return }
        TilesView.scrollView?.scrollWheel(with: wheel)
    }

    private func hover(_ which: String) {
        let visible = viewportIndexes()
        guard !visible.isEmpty else { return }
        let index = which == "first" ? visible[0] : which == "last" ? visible[visible.count - 1] : visible[visible.count / 2]
        TilesView.thumbnailOverView.moveHover(to: TilesView.recycledViews[index])
    }

    /// What a drag over a tile does once past the deadzone: the overlay's hit test, then the tile's hover callback.
    private func dragOver() {
        guard let index = viewportIndexes().first else { return }
        let overlay = TilesView.thumbnailOverView
        let visible = TilesView.recycledViews[index].frame.intersection(TilesView.scrollView.documentVisibleRect)
        let center = NSPoint(x: visible.midX, y: visible.midY)
        overlay.findTarget(center)?.selectFromMouse()
    }

    private static func autoscroll(down: Bool) {
        guard let scrollView = TilesView.scrollView, let panel = TilesPanel.shared else { return }
        let frame = scrollView.convert(scrollView.bounds, to: nil)
        let location = NSPoint(x: frame.midX, y: down ? frame.minY - 30 : frame.maxY + 30)
        guard let drag = NSEvent.mouseEvent(with: .leftMouseDragged, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        _ = scrollView.contentView.autoscroll(with: drag)
    }

    private static func retitle(_ window: Window, _ title: String) {
        guard let wid = window.cgWindowId else { return }
        Applications.applyObservedTitle(wid: wid, title: title)
    }

    private static func editor() -> NSTextView? {
        TilesView.searchField.currentEditor() as? NSTextView
    }

    private static func typing(_ prefix: String, _ text: String) -> [Step] {
        text.map { c in Step(name: "\(prefix)\(c)") { editor()?.insertText(String(c), replacementRange: editor()?.selectedRange() ?? NSRange()) } }
    }

    // MARK: stepping

    private func advance() {
        guard !pending.isEmpty else {
            guard !phases.isEmpty else { return finish() }
            pending = phases.removeFirst()()
            return advance()
        }
        let step = pending.removeFirst()
        panelLostKey = !panelIsKey()
        step.action()
        after(step.delay) { self.capture(step) }
    }

    private func capture(_ step: Step) {
        var firstCommit = "-"
        var done = false
        BenchmarkProbe.afterCommit { _ in firstCommit = self.viewportText() }
        BenchmarkProbe.afterCommit(when: { (step.until?() ?? true) && self.titlesDrawn() }) { _ in
            guard !done else { return }
            done = true
            self.record(step, firstCommit)
        }
        after(Self.stepTimeout) {
            guard !done else { return }
            done = true
            BenchmarkProbe.cancelWaiters()
            self.timeouts.append(step.name)
            self.record(step, firstCommit)
        }
    }

    private func record(_ step: Step, _ firstCommit: String) {
        let viewport = viewportText()
        recordTileReuse()
        recordHitTests()
        if !(SwitcherSession.current?.search.query ?? "").isEmpty {
            outOfViewWhileSearching = max(outOfViewWhileSearching, displayedIndexes().count - viewportIndexes().count)
        }
        after(Self.settle) {
            if self.panelLostKey || !self.panelIsKey() { self.panelNotKey.insert(self.lines.count) }
            let line = [step.name, self.store("fc", firstCommit), self.store("vp", viewport), self.store("ax", self.axText())].joined(separator: "\t")
            self.lines.append(line)
            self.advance()
        }
    }

    private func recordTileReuse() {
        let stale = TilesView.recycledViews.count {
            ($0.destination == nil && $0.appIcon.contents != nil) ||
                (($0.destination == nil || $0.thumbnail.isHidden) && $0.thumbnail.contents != nil)
        }
        unusedImages = max(unusedImages, stale)
        upscaledIcons = max(upscaledIcons, BenchmarkProbe.upscaledIcons(viewportIndexes().map { TilesView.recycledViews[$0] }))
        let invalid = TilesView.recycledViews.count { tile in
            guard let window = tile.destination else {
                return !tile.isHidden || tile.canBecomeKeyView || tile.acceptsFirstResponder || tile.isAccessibilityElement()
            }
            return tile.isHidden || window.tile !== tile
        }
        invalidTileBindings = max(invalidTileBindings, invalid)
    }

    private func recordHitTests() {
        guard SwitcherSession.isActive, let scrollView = TilesView.scrollView else { return }
        let overlay = TilesView.thumbnailOverView
        let viewport = scrollView.documentVisibleRect
        for index in viewportIndexes() {
            let tile = TilesView.recycledViews[index]
            let visible = viewport.intersection(tile.frame)
            guard !visible.isEmpty else { continue }
            let point = CGPoint(x: visible.midX, y: visible.midY)
            if overlay.findTarget(point) !== tile { missedVisibleTiles += 1 }
        }
        let field = TilesView.searchField
        guard TilesView.isSearchEditing, field.window != nil else { return }
        let center = overlay.convert(CGPoint(x: field.bounds.midX, y: field.bounds.midY), from: field)
        if overlay.findTarget(center) != nil || overlay.findButton(center) != nil { hitsThroughSearchField += 1 }
    }

    private func store(_ kind: String, _ text: String) -> String {
        let hash = Self.fnv1a(text)
        guard written.insert(kind + hash).inserted else { return hash }
        FileManager.default.createFile(atPath: "\(directory)/\(kind)-\(hash).txt", contents: text.data(using: .utf8))
        return hash
    }

    private func finish() {
        let table = lines.joined(separator: "\n") + "\n"
        FileManager.default.createFile(atPath: "\(directory)/steps.tsv", contents: table.data(using: .utf8))
        let holdsTitlesBack = TilesView.recycledViews.first.map { Mirror(reflecting: $0).children.contains { $0.label == "pendingTitle" } } ?? false
        let takenBy = Dictionary(uniqueKeysWithValues: keyTakenBy.map { ("\($0.key)", $0.value) })
        finished(["walkSteps": lines.count, "walkDigest": Self.fnv1a(table), "walkTimeouts": timeouts, "walkFootprintsMB": footprints,
                  "walkOutOfViewWhileSearching": outOfViewWhileSearching, "walkHeldTitles": heldAt, "walkHoldsTitlesBack": holdsTitlesBack,
                  "walkPanelNotKeySteps": panelNotKey.sorted(), "walkPanelKeyTakenBy": takenBy,
                  "walkTilesWithUnusedImages": unusedImages, "walkInvalidTileBindings": invalidTileBindings,
                  "walkUpscaledIcons": upscaledIcons,
                  "walkHitsThroughSearchField": hitsThroughSearchField, "walkMissedVisibleTiles": missedVisibleTiles])
    }

    private func after(_ seconds: Double, _ block: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: block)
    }

    // MARK: state

    private func noteHeld(_ name: String) {
        heldAt[name] = heldTitles()
    }

    /// Displayed tiles whose title the build holds back: `TileView.pendingTitle`, read by reflection, as a build that
    /// holds nothing back has no such property (0 there).
    private func heldTitles() -> Int {
        displayedIndexes().filter { Self.holdsTitle(TilesView.recycledViews[$0]) }.count
    }

    private static func holdsTitle(_ tile: TileView) -> Bool {
        guard let held = Mirror(reflecting: tile).children.first(where: { $0.label == "pendingTitle" }) else { return false }
        return !Mirror(reflecting: held.value).children.isEmpty
    }

    /// Only the key panel can move accessibility focus. Mark steps interrupted by another
    /// window so `ai/bench.sh walk` can distinguish them from focus regressions.
    private func watchPanelKey() {
        let center = NotificationCenter.default
        center.addObserver(forName: NSWindow.didResignKeyNotification, object: TilesPanel.shared, queue: nil) { _ in
            guard SwitcherSession.current != nil else { return }
            self.panelLostKey = true
        }
        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: nil) { note in
            guard SwitcherSession.current != nil, let window = note.object as? NSWindow, window !== TilesPanel.shared else { return }
            self.keyTakenBy[self.lines.count] = "\(type(of: window))"
        }
        center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: nil) { _ in
            guard SwitcherSession.current != nil else { return }
            self.keyTakenBy[self.lines.count] = "another app"
        }
    }

    /// Whether the panel is the key window, or is not up with a session open.
    private func panelIsKey() -> Bool {
        guard SwitcherSession.current != nil, let panel = TilesPanel.shared, panel.isVisible else { return true }
        return panel.isKeyWindow
    }

    /// The tiles the last layout placed (`TilesView.rows`), in view or not, whether or not their window still matches
    /// the search: a window retitled out of it keeps its tile on screen until the repaint.
    private func displayedIndexes() -> [Int] {
        let placed = Set(TilesView.rows.joined().map { ObjectIdentifier($0) })
        return (0..<min(TilesView.recycledViews.count, Windows.list.count)).filter { placed.contains(ObjectIdentifier(TilesView.recycledViews[$0])) }
    }

    private func viewportIndexes() -> [Int] {
        guard let visible = TilesView.scrollView?.documentVisibleRect else { return [] }
        return displayedIndexes().filter { visible.intersects(TilesView.recycledViews[$0].frame) }
    }

    private func titlesDrawn() -> Bool {
        viewportIndexes().allSatisfy { i in
            let label = TilesView.recycledViews[i].label
            return label.isHiddenOrHasHiddenAncestor || BenchmarkProbe.isDrawn(label)
        }
    }

    /// The panel is up and, in the Thumbnails style, every window that can be captured has a capture from this summon.
    private func summonSettled() -> Bool {
        guard TilesPanel.shared.isVisible, SwitcherSession.current?.panelShownAt != nil else { return false }
        guard Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex) == .thumbnails else { return true }
        return Windows.list.allSatisfy { window in
            guard let wid = window.cgWindowId, Self.canBeCaptured(window) else { return true }
            guard let image = Self.image(window.thumbnail) else { return false }
            return thumbnailsAtSummon[wid] != ObjectIdentifier(image)
        }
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

    private static func currentThumbnails() -> [CGWindowID: ObjectIdentifier] {
        var map = [CGWindowID: ObjectIdentifier]()
        for window in Windows.list {
            if let wid = window.cgWindowId, let image = image(window.thumbnail) { map[wid] = ObjectIdentifier(image) }
        }
        return map
    }

    // MARK: viewport text

    private func viewportText() -> String {
        guard let panel = TilesPanel.shared, let scrollView = TilesView.scrollView else { return "no panel" }
        let session = SwitcherSession.current
        var text = "shown:\(panel.isVisible) alpha:\(panel.alphaValue) panel:\(panel.frame.size) content:\(TilesView.contentView.frame) "
            + "scroll:\(scrollView.frame) doc:\(scrollView.documentView?.frame.size ?? .zero) visible:\(scrollView.documentVisibleRect)\n"
        text += "session:\(session != nil) sel:\(session?.selectedIndex ?? -1) \(session?.selectedTarget ?? "-") hover:\(session?.hoveredIndex ?? -1) "
            + "query:\(session?.search.query ?? "") field:\(TilesView.searchField.stringValue)/\(TilesView.searchField.superview != nil)/\(TilesView.searchField.frame) "
            + "noWindow:\(!TilesView.noWindowLabel.isHidden) rows:\(TilesView.rows.map { $0.count })\n"
        // the one part of a title `--qa-state` reports for every displayed tile, in view or not
        text += "labelY:\(displayedIndexes().map { "\(TilesView.recycledViews[$0].label.frame.origin.y)" }.joined(separator: ","))\n"
        text += highlightText() + controlsText()
        for i in viewportIndexes() { text += tileText(i, TilesView.recycledViews[i]) }
        return text
    }

    private func highlightText() -> String {
        let under = TilesView.thumbnailUnderLayer
        return "focus:\(Self.layerText(under.focusedLayer)) \(Self.color(under.focusedLayer.borderColor)) hover:\(Self.layerText(under.hoveredLayer)) "
            + "inner:\(Self.layerText(under.innerStrokeLayer))\n"
    }

    private func controlsText() -> String {
        let overlay = TilesView.thumbnailOverView
        let buttons = overlay.windowControlButtons.map { $0.isHidden ? "-" : "\($0.frame)" }.joined(separator: ",")
        return "controls:\(overlay.isShowingWindowControls) \(overlay.closeButton.destination?.cgWindowId ?? 0) \(buttons)\n"
    }

    private func tileText(_ index: Int, _ tile: TileView) -> String {
        let window = tile.destination
        let thumbnail = tile.thumbnail.isHidden ? "hidden" : "\(tile.thumbnail.frame) real:\(Self.shows(tile.thumbnail, Self.image(window?.thumbnail))) "
            + "icon:\(Self.shows(tile.thumbnail, window?.icon) || Self.shows(tile.thumbnail, window?.application.placeholderIcon)) gravity:\(tile.thumbnail.contentsGravity.rawValue)"
        let status = tile.statusIcons.icons.map { $0.visible ? $0.symbol : "-" }.joined(separator: ",")
        let badge = tile.visibleBadge.map { "\($0.frame) \($0.text)" } ?? "-"
        let indicator = tile.visibleWindowlessIndicator.map { "\($0.frame)" } ?? "-"
        let highlight = tile.appIconHighlight.isHidden ? "-" : "\(tile.appIconHighlight.frame) r:\(tile.appIconHighlight.cornerRadius) \(Self.color(tile.appIconHighlight.backgroundColor))"
        return "#\(index) wid:\(window?.cgWindowId ?? 0) \(tile.frame) ax:\(tile.accessibilityLabel() ?? "nil")|\(tile.accessibilityHelp() ?? "nil")\n"
            + " label \(labelText(tile.label))\n"
            + " thumbnail \(thumbnail)\n icon \(Self.layerText(tile.appIcon)) real:\(Self.shows(tile.appIcon, window?.icon)) match:\(highlight)\n"
            + " status \(tile.statusIcons.isHidden) \(tile.statusIcons.frame) \(status) badge:\(badge) "
            + "windowless:\(indicator)\n"
    }

    private func labelText(_ label: TileTitleView) -> String {
        let attributed = label.attributedStringValue
        var runs = [String]()
        attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, range, _ in
            let described = attributes.keys.map { $0.rawValue }.sorted().map { "\($0)=\(Self.attributeText(attributes[NSAttributedString.Key($0)]))" }
            runs.append("\(range.location)+\(range.length){\(described.joined(separator: ";"))}")
        }
        return "hidden:\(label.isHidden) \(label.frame) align:\(label.alignment.rawValue) break:\(label.lineBreakMode.rawValue) "
            + "tip:\(label.toolTip ?? "-") halo:\(label.shadow.map { Self.color($0.shadowColor) } ?? "-") text:\(attributed.string) \(runs.joined(separator: " "))"
    }

    private static func attributeText(_ value: Any?) -> String {
        switch value {
            case let font as NSFont: return "\(font.fontName)@\(font.pointSize)"
            case let style as NSParagraphStyle: return "\(style.alignment.rawValue)/\(style.lineBreakMode.rawValue)/\(style.baseWritingDirection.rawValue)"
            case let shadow as NSShadow: return "shadow(\(color(shadow.shadowColor)) \(shadow.shadowBlurRadius) \(shadow.shadowOffset))"
            case let value?: return color(value)
            case nil: return "nil"
        }
    }

    private static func color(_ value: Any?) -> String {
        let color: NSColor?
        switch value {
            case let c as NSColor: color = c
            case let c? where CFGetTypeID(c as CFTypeRef) == CGColor.typeID: color = NSColor(cgColor: c as! CGColor)
            case nil: return "nil"
            default: return "\(value!)"
        }
        guard let srgb = color?.usingColorSpace(.sRGB) else { return "\(color.map { "\($0)" } ?? "?")" }
        return String(format: "rgba(%.3f,%.3f,%.3f,%.3f)", srgb.redComponent, srgb.greenComponent, srgb.blueComponent, srgb.alphaComponent)
    }

    private static func layerText(_ layer: CALayer) -> String {
        layer.isHidden ? "hidden" : "\(layer.frame)"
    }

    private static func shows(_ layer: CALayer, _ image: AnyObject?) -> Bool {
        image != nil && (layer.contents as AnyObject?) === image
    }

    // MARK: accessibility text

    /// The tree as AppKit answers `AXChildren`: each element's unignored children, depth first, in order.
    private func axText() -> String {
        var lines = [String]()
        Self.walk(TilesPanel.shared as Any, 0, &lines)
        return lines.joined(separator: "\n")
    }

    private static func walk(_ element: Any, _ depth: Int, _ lines: inout [String]) {
        guard let node = element as? NSAccessibilityProtocol else { return lines.append("\(depth) \(type(of: element))") }
        lines.append(String(repeating: " ", count: depth) + describe(node))
        let getChildren: (() -> [Any]?)? = node.accessibilityChildren
        let children: [Any] = getChildren?() ?? []
        for child in NSAccessibility.unignoredChildren(from: children) { walk(child, depth + 1, &lines) }
    }

    private static func describe(_ node: NSAccessibilityProtocol) -> String {
        let frame: NSRect = node.accessibilityFrame()
        let getRole: (() -> NSAccessibility.Role?)? = node.accessibilityRole
        let getSubrole: (() -> NSAccessibility.Subrole?)? = node.accessibilitySubrole
        let getLabel: (() -> String?)? = node.accessibilityLabel
        let getTitle: (() -> String?)? = node.accessibilityTitle
        let getHelp: (() -> String?)? = node.accessibilityHelp
        let getValue: (() -> Any?)? = node.accessibilityValue
        let getFocused: (() -> Bool)? = node.isAccessibilityFocused
        let role: String = getRole?()?.rawValue ?? "-"
        let subrole: String = getSubrole?()?.rawValue ?? "-"
        let label: String = getLabel?() ?? "-"
        let title: String = getTitle?() ?? "-"
        let help: String = getHelp?() ?? "-"
        let value: String = getValue?().map { "\($0)" } ?? "-"
        let focused: Bool = getFocused?() ?? false
        let place = "\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width)),\(Int(frame.height))"
        return "\(type(of: node)) role:\(role) sub:\(subrole) label:\(label) title:\(title) value:\(value) help:\(help) focused:\(focused) frame:\(place)"
    }

    private static func fnv1a(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }
}
#endif
