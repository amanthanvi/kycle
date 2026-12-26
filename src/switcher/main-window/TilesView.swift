import Cocoa
import Carbon.HIToolbox.Events
import ShortcutRecorder
import UniformTypeIdentifiers

enum SearchKeyResult {
    case handled
    case passToField
    case passToShortcuts
}

class TilesView {
    static var scrollView: ScrollView!
    static var contentView: EffectView!
    static var currentEffectViewKind: EffectViewKind?
    private static var cachedEffectViews: [EffectViewKind: EffectView] = [:]
    static var searchField = NSSearchField(frame: NSRect(x: 0, y: 0, width: 320, height: 30))
    static let noWindowLabel = NSTextField(labelWithString: "")
    private(set) static var searchMode: SearchMode = .off
    static var rows = [[TileView]]()
    private static weak var visibleIconTitle: TileView?
    static var recycledViews = [TileView]()
    static var thumbnailsWidth = CGFloat(0.0)
    static var thumbnailsHeight = CGFloat(0.0)
    static var layoutCache = LayoutCache()
    private static var measuredSizes = [LayoutCacheKey: LayoutCache]()
    static var thumbnailUnderLayer = TileUnderLayer()
    static var thumbnailOverView = TileOverView()
    private static var initialized = false

    static func initialize() {
        guard !initialized else { return }
        configureSearchField()
        configureNoWindowLabel()
        updateBackgroundView()
        initialized = true
        growPoolToCoverWindows()
        Self.updateCachedSizes()
        warmStatusIcons()
    }

    static func growPoolToCoverWindows() {
        let count = TilePool.tilesToAdd(poolSize: recycledViews.count, windowCount: Windows.list.count, uiIsBuilt: initialized)
        (0..<count).forEach { _ in recycledViews.append(TileView(index: recycledViews.count)) }
    }

    static var isSearchModeOn: Bool { searchMode != .off }
    static var isSearchEditing: Bool { searchMode == .editing }

    static func startSearchSession(_ startInSearchMode: Bool) {
        if !searchField.stringValue.isEmpty { searchField.stringValue = "" }
        // `updatesBeforeShowing` sorts once the new shortcut's filters are in place.
        SwitcherSession.current?.search.update("")
        TilesPanel.shared.resetFrozenPosition()
        searchMode = SearchModeResolver.startMode(startInSearch: startInSearchMode)
        updateSearchFieldEditability()
    }

    static func endSearchSession() {
        MainThreadStall.step()
        Windows.sort()
        TilesPanel.shared.resetFrozenPosition()
        searchMode = .off
        takeTheCaretFromTheField()
    }

    /// The counterpart to `giveTheFieldTheCaret`, and a turn late for the mirror reason: clearing the field
    /// and dropping its editability resigns it as first responder, and AppKit answers that by DEACTIVATING
    /// the system text-input context, a synchronous XPC to the input-method services (`CursorUIViewService`,
    /// `CharacterPalette`). Measured 4-7ms on macOS 26.6.2, but it is unbounded: on one user's machine it
    /// returned only by timing out after 3.0s, and the whole dismissal sat behind it (#5981). Callers run it
    /// last, behind whatever the user is actually waiting for: the panel hiding, or the re-layout that puts
    /// the unfiltered list back.
    /// `focusingSelectedTile` moves the tile focus into the same deferred turn: handing first responder to the
    /// tile resigns the field just the same.
    private static func takeTheCaretFromTheField(focusingSelectedTile: Bool = false) {
        DispatchQueue.main.async {
            guard searchMode == .off else { return } // search restarted meanwhile and owns the field now
            if focusingSelectedTile, let session = SwitcherSession.current { focusHighlightedTile(in: session) }
            if !searchField.stringValue.isEmpty { searchField.stringValue = "" }
            updateSearchFieldEditability()
        }
    }

    static func toggleSearchModeFromShortcut() {
        switch SearchModeResolver.toggle(mode: searchMode) {
            case .enterEditing: enableSearchEditing()
            case .disable: disableSearchMode()
        }
    }

    static func disableSearchMode() {
        MainThreadStall.step()
        guard SearchModeResolver.disable(mode: searchMode) == .exitToOff else { return }
        TilesPanel.shared.resetFrozenPosition()
        searchMode = .off
        clearHover()
        Windows.updateSearchQuery("")
        App.refreshUi()
        takeTheCaretFromTheField(focusingSelectedTile: true)
    }

    static func enableSearchEditing() {
        MainThreadStall.step()
        switch SearchModeResolver.enableEditing(mode: searchMode) {
            case .placeCaretOnly:
                giveTheFieldTheCaret()
            case .enterEditing:
                SearchDiscoveryHint.shared.cancel()
                searchMode = .editing
                updateSearchFieldEditability()
                SwitcherSession.current?.forceDoNothingOnRelease = true
                clearHover()
                stopKeyRepeatTimers()
                App.refreshUi()
                giveTheFieldTheCaret()
            default:
                return
        }
    }

    /// The show-path twin of `endSearchSession`: making the field first responder ACTIVATES the system
    /// text-input context, the same synchronous XPC whose deactivation timed out for 3.0s in #5981. It runs
    /// a runloop turn late so the CoreAnimation transaction that reveals the panel commits first —
    /// `TilesPanel.show()` has only SET alpha at this point, so a stall here would keep the old frame on
    /// screen. Measured under 1ms on macOS 26.6.2; the deferral is for the tail, not the median.
    private static func giveTheFieldTheCaret() {
        DispatchQueue.main.async {
            guard searchMode == .editing, SwitcherSession.isActive else { return }
            giveTheFieldTheCaretNow()
        }
    }

    /// Until the deferred pass above runs, the field is not first responder and a typed key would go to the
    /// panel instead. It normally wins that race by a wide margin (measured 5-9ms, and 77ms on the first
    /// summon of a launch where the main thread is still busy discovering windows), but the user is waiting
    /// for this keystroke, so close the window rather than bet on it. A no-op once the field already has it:
    /// past that point the selection belongs to the user, and moving it is what broke ⌘A (#6019). See
    /// `SearchFieldEditing`.
    static func giveTheFieldTheCaretNow() {
        let intent = SearchFieldEditing.caretIntent(mode: searchMode, fieldOwnsCaret: fieldOwnsTheCaret())
        guard intent == .takeCaretAndCollapseToEnd else { return }
        TilesPanel.shared.makeFirstResponder(searchField)
        placeSearchCaretAtEnd()
    }

    private static func fieldOwnsTheCaret() -> Bool {
        guard let editor = searchField.currentEditor() else { return false }
        return TilesPanel.shared.firstResponder === editor
    }

    static func handleSearchEditingKeyDown(_ event: NSEvent) -> SearchKeyResult {
        let isPrintable = eventProducesText(event)
        let decision = SearchModeResolver.routeKey(
            hasMarkedText: hasMarkedText(),
            isMenuOpen: ContextMenuEvents.isMenuOpen,
            arrow: arrowCycleDirection(event.keyCode),
            isTab: Int(event.keyCode) == kVK_Tab,
            matchesShortcut: matchesAnyWhenActiveShortcut(event, isPrintable))
        switch decision {
            case .cycleSelection(let direction):
                App.cycleSelection(cycleToDirection(direction))
                return .handled
            case .handled: return .handled
            case .passToShortcuts: return .passToShortcuts
            case .passToField: return .passToField
        }
    }

    private static func arrowCycleDirection(_ keyCode: UInt16) -> CycleDirection? {
        switch Int(keyCode) {
            case kVK_LeftArrow: return .left
            case kVK_RightArrow: return .right
            case kVK_UpArrow: return .up
            case kVK_DownArrow: return .down
            default: return nil
        }
    }

    private static func cycleToDirection(_ direction: CycleDirection) -> Direction {
        switch direction {
            case .left: return .left
            case .right: return .right
            case .up: return .up
            case .down: return .down
        }
    }

    private static func configureNoWindowLabel() {
        noWindowLabel.wantsLayer = true
        noWindowLabel.layer?.cornerRadius = 5
        noWindowLabel.font = .systemFont(ofSize: 13)
        noWindowLabel.alignment = .center
        noWindowLabel.isHidden = true
    }

    private static func configureSearchField() {
        let prompt = NSLocalizedString("Search windows or apps", comment: "Switcher search field")
        searchField.applySearchStyle(prompt: prompt)
        searchField.usesSingleLineMode = true
        searchField.target = Self.self
        searchField.action = #selector(Self.searchFieldChanged(_:))
        NotificationCenter.default.addObserver(forName: NSControl.textDidChangeNotification, object: searchField, queue: .main) { _ in
            updateSearchQuery(searchField.stringValue)
        }
        updateSearchFieldEditability()
    }

    @objc private static func searchFieldChanged(_ sender: NSSearchField) {
        updateSearchQuery(sender.stringValue)
    }

    private static func updateSearchQuery(_ query: String) {
        guard let search = SwitcherSession.current?.search, ExactText(search.query) != ExactText(query) else { return }
        if !query.isEmpty { UsageStats.recordSearchIfFirst() }
        clearHover()
        Windows.updateSearchQuery(query)
        stopKeyRepeatTimers()
        App.refreshUi()
        if isSearchEditing { displayVisibleTitles() }
    }

    private static func clearHover() {
        guard SwitcherSession.current?.hoveredIndex != nil else { return }
        thumbnailOverView.resetHoveredWindow(redraw: false)
    }

    private static func stopKeyRepeatTimers() {
        let shortcutIndex = SwitcherSession.current?.shortcutIndex ?? 0
        KeyRepeatTimer.stopTimerForRepeatingKey(Preferences.indexToName("nextWindowShortcut", shortcutIndex))
        KeyRepeatTimer.stopTimerForRepeatingKey("previousWindowShortcut")
    }

    /// AppKit selects the whole content when a text field becomes first responder, so the keystroke that
    /// made us take the caret would REPLACE what is already in the field. Collapse to the end instead.
    /// Only ever runs on the turn we take the caret; see `giveTheFieldTheCaretNow`.
    private static func placeSearchCaretAtEnd() {
        guard let editor = searchField.currentEditor() else { return }
        editor.selectedRange = SearchFieldEditing.endOfText(length: searchField.stringValue.utf16.count)
    }

    static func hasMarkedText() -> Bool {
        (searchField.currentEditor() as? NSTextView)?.hasMarkedText() == true
    }

    /// While editing the search field, any when-active shortcut (close / minimize / quit / fullscreen /
    /// hide / focus / cancel / search) can be triggered by re-pressing the hold modifiers (e.g.
    /// Cmd+Option+W); a bare printable key still types into the field. `Preferences.staticShortcutKeys`
    /// is the single source of truth for the set. See `SearchModeResolver.editingShortcutMatch`.
    private static func matchesAnyWhenActiveShortcut(_ event: NSEvent, _ isPrintable: Bool) -> Bool {
        Preferences.staticShortcutKeys.contains { matchesShortcut(event, $0, isPrintable) }
    }

    private static func matchesShortcut(_ event: NSEvent, _ shortcutId: String, _ isPrintable: Bool) -> Bool {
        guard let shortcut = ControlsTab.shortcuts[shortcutId]?.shortcut else { return false }
        if shortcut.keyCode == .none || shortcut.carbonKeyCode != UInt32(event.keyCode) { return false }
        let shortcutIndex = SwitcherSession.current?.shortcutIndex ?? 0
        let holdModifiers = ControlsTab.shortcuts[Preferences.indexToName("holdShortcut", shortcutIndex)]?.shortcut.carbonModifierFlags.cleaned() ?? 0
        let eventModifiers = cocoaToCarbonFlags(event.modifierFlags).cleaned()
        let shortcutModifiers = shortcut.carbonModifierFlags.cleaned()
        let hasCommandModifier = (shortcutModifiers & (UInt32(cmdKey) | UInt32(controlKey))) != 0
        return SearchModeResolver.editingShortcutMatch(
            eventModifiers: eventModifiers,
            shortcutModifiers: shortcutModifiers,
            holdModifiers: holdModifiers,
            isPrintable: isPrintable,
            shortcutHasCommandModifier: hasCommandModifier)
    }

    /// Whether this key-down inserts text into the field (a letter / digit / punctuation / space) as
    /// opposed to a control key (Escape / Return / Tab / arrows / function keys). Lets a plain typed
    /// key beat a when-active shortcut bound to it. See `SearchModeResolver.editingShortcutMatch`.
    private static func eventProducesText(_ event: NSEvent) -> Bool {
        guard let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first else { return false }
        let v = scalar.value
        if v < 0x20 || v == 0x7F { return false }      // C0 control characters + delete
        if v >= 0xF700 && v <= 0xF8FF { return false } // arrows / function keys (NSEvent reserved range)
        return true
    }

    private static func updateSearchFieldEditability() {
        let editable = SearchModeResolver.isFieldEditable(searchMode)
        if searchField.isEditable != editable { searchField.isEditable = editable }
        if searchField.isSelectable != editable { searchField.isSelectable = editable }
        if SwitcherSession.isActive {
            MainMenu.toggleEditMenu(editable)
        }
    }

    /// A multi-line window title must never change the height of every row (#6010).
    static func labelLineHeight() -> CGFloat {
        TileTitleView.size(of: "Ag").height
    }

    static func updateCachedSizes() {
        let key = LayoutCacheKey(font: Appearance.font, titleInset: TileTitleView.inset)
        if let measured = measuredSizes[key] {
            layoutCache = measured
            return
        }
        layoutCache.labelHeight = labelLineHeight()
        let iconCellSize = InlineSymbolLayout.cached(fontHeight: Appearance.fontHeight).cellSize
        layoutCache.iconWidth = iconCellSize.width
        layoutCache.iconHeight = iconCellSize.height
        layoutCache.comfortableReadabilityWidth = TileView.widthOfComfortableReadability()
        measuredSizes[key] = layoutCache
    }

    /// Off the summon path: launch and appearance changes. A size the auto-size pass picks later renders its
    /// icons on first draw.
    private static func warmStatusIcons() {
        let scale = NSScreen.screens.map { $0.backingScaleFactor }.max() ?? 2
        InlineSymbolCache.warm(StatusIconsView.commonSymbols, layout: .cached(fontHeight: Appearance.fontHeight), tint: InlineSymbolCache.Tint(Appearance.fontColor), scale: scale)
    }

    static func updateBackgroundView() {
        let kind = requiredEffectViewKind()
        contentView = cachedEffectView(for: kind)
        currentEffectViewKind = kind
        let host = contentView.hostView
        scrollView?.removeFromSuperview()
        scrollView = ScrollView()
        if searchMode != .off {
            host.addSubview(searchField)
        } else {
            searchField.removeFromSuperview()
        }
        host.addSubview(scrollView)
        host.addSubview(noWindowLabel)
    }

    static func swapBackgroundViewIfNeeded() {
        guard contentView != nil else { return }
        let desired = requiredEffectViewKind()
        guard desired != currentEffectViewKind else { return }
        let newView = cachedEffectView(for: desired)
        currentEffectViewKind = desired
        let host = newView.hostView
        if searchField.superview === contentView.hostView {
            host.addSubview(searchField)
        }
        host.addSubview(scrollView)
        host.addSubview(noWindowLabel)
        contentView = newView
        TilesPanel.shared.contentView = newView
    }

    private static func cachedEffectView(for kind: EffectViewKind) -> EffectView {
        if let cached = cachedEffectViews[kind] { return cached }
        let view = makeEffectView(for: kind)
        cachedEffectViews[kind] = view
        return view
    }

    static func reset() {
        let scrollOrigin = currentScrollOrigin()
        let oldOverView = thumbnailOverView
        let previousDisplay = NSScreen.preferred.number()
        NSScreen.updatePreferred()
        if NSScreen.preferred.number() != previousDisplay { TilesPanel.shared.resetFrozenPosition() }
        Appearance.update()
        // the largest thumbnail depends on the readable width in Titles
        Self.updateCachedSizes()
        // thumbnails are captured continuously. They will pick up the new size on the next cycle
        TilesPanel.updateMaxPossibleThumbnailSize()
        // app icons are captured once at launch; we need to manually update them if needed
        if TilesPanel.updateAppIconPixels() { Applications.updateAppIcons() }
        updateBackgroundView()
        TilesPanel.shared.contentView = contentView
        // Reuse the pooled tiles instead of reallocating them: recreating freed the tooltip-owning
        // subviews while NSToolTipManager still referenced them, crashing when an in-flight tooltip
        // timer fired. reapplyAppearance() refreshes the construction-time appearance state in place.
        for view in TilesView.recycledViews {
            view.reapplyAppearance()
        }
        thumbnailUnderLayer = TileUnderLayer()
        thumbnailOverView = TileOverView()
        thumbnailOverView.scrollView = scrollView
        visibleIconTitle = nil
        cachedSearchBarHeight = nil
        warmStatusIcons()
        // A switcher on screen has just lost its tiles with the old scroll view. Refill it before this turn's frame.
        // A hidden one is laid out from the top when it shows.
        guard SwitcherSession.isActive, TilesPanel.shared.isVisible, TilesPanel.shared.alphaValue > 0 else { return }
        TilesPanel.shared.updateAppearance()
        thumbnailOverView.isShowingWindowControls = oldOverView.isShowingWindowControls
        thumbnailOverView.previousTarget = oldOverView.previousTarget
        App.refreshUi(preservingScrollAt: scrollOrigin)
    }

    private static func displayedTile(_ index: Int?, target: String?) -> TileView? {
        guard let index, let target else { return nil }
        return SelectionResolver.selectedWindow(in: Windows.list, at: index, target: target, id: { $0.id })?.tile
    }

    /// A removal can precede the next layout by several frames. The controls include
    /// Quit App, which would still work after the window they belonged to closed.
    static func windowWasRemoved(_ window: Window) {
        guard let tile = window.tile else { return }
        tile.releaseWindow()
        let session = SwitcherSession.current
        let hovered = session?.hoveredTarget == window.id
        if hovered || thumbnailOverView.closeButton.destination === window {
            thumbnailOverView.resetHoveredWindow(redraw: false)
        }
        guard let session else { return }
        if hovered || session.selectedTarget == window.id { updateHighlights() }
    }

    static func updateHighlights() {
        guard let session = SwitcherSession.current else { return }
        let focus = displayedTile(session.selectedIndex, target: session.selectedTarget)
        let hover = displayedTile(session.hoveredIndex, target: session.hoveredTarget)
        thumbnailUnderLayer.updateHighlight(focusedView: focus, hoveredView: hover === focus ? nil : hover)
        scheduleAccessibilityFocus()
        guard Preferences.effectiveAppearanceStyle(session.shortcutIndex) == .appIcons else {
            visibleIconTitle = nil
            return
        }
        let title = hover ?? focus
        if visibleIconTitle !== title { visibleIconTitle?.label.isHidden = true }
        visibleIconTitle = title
        title?.showAppIconsLabel()
    }

    static func revealSelection() {
        guard let session = SwitcherSession.current,
              let tile = displayedTile(session.selectedIndex, target: session.selectedTarget) else { return }
        scrollView.contentView.scrollToVisible(tile.frame)
    }

    /// AppKit picks the first key view when the panel opens, even when the second tile
    /// is selected. Changing the responder during presentation delays the first frame.
    /// Resolve the current target when the delay expires, since repeats can reuse a slot.
    static func scheduleAccessibilityFocus() {
        guard let session = SwitcherSession.current, !session.accessibilityFocusPending,
              !isSearchEditing, TilesPanel.shared.isKeyWindow else { return }
        session.accessibilityFocusPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10)) { [weak session] in
            guard let session, SwitcherSession.current === session else { return }
            session.accessibilityFocusPending = false
            focusHighlightedTile(in: session)
        }
    }

    private static func focusHighlightedTile(in session: SwitcherSession) {
        guard !isSearchEditing, let panel = TilesPanel.shared, panel.isKeyWindow else { return }
        let hover = displayedTile(session.hoveredIndex, target: session.hoveredTarget)
        guard let tile = hover ?? displayedTile(session.selectedIndex, target: session.selectedTarget),
              tile.window === panel, panel.firstResponder !== tile else { return }
        panel.makeFirstResponder(tile)
    }

    private static func nextRow(from current: Int, _ direction: Direction, allowWrap: Bool) -> [TileView]? {
        guard rows.indices.contains(current) else { return nil }
        var next = current
        for _ in rows.indices {
            next += direction == .down ? 1 : -1
            if !rows.indices.contains(next) {
                guard allowWrap, !ATShortcut.lastEventIsARepeat, KeyRepeatTimer.timerIsSuspended else { return nil }
                next = direction == .down ? 0 : rows.count - 1
            }
            if rows[next].contains(where: { $0.destination != nil }) { return rows[next] }
        }
        return nil
    }

    static func navigateUpOrDown(_ direction: Direction, allowWrap: Bool = true) {
        guard let selected = Windows.selectedWindow(), let row = selected.rowIndex, let tile = selected.tile,
              let targetRow = nextRow(from: row, direction, allowWrap: allowWrap) else { return }
        let originCenter = NSMidX(tile.frame)
        let leftSide = originCenter < NSMidX(contentView.frame)
        let leadingSide = App.shared.userInterfaceLayoutDirection == .leftToRight ? leftSide : !leftSide
        let iterable = (leadingSide ? targetRow : targetRow.reversed()).lazy.filter { $0.destination != nil }
        guard let targetView = iterable.first(where: {
            if App.shared.userInterfaceLayoutDirection == .leftToRight {
                return leadingSide ? NSMaxX($0.frame) > originCenter : NSMinX($0.frame) < originCenter
            }
            return leadingSide ? NSMinX($0.frame) < originCenter : NSMaxX($0.frame) > originCenter
        }) ?? iterable.last, let index = targetView.modelIndex else { return }
        SwitcherSession.current?.performUserSelection {
            Windows.select(index, from: .keyboard)
        }
    }

    static func updateItemsAndLayout(_ preservedScrollOrigin: CGPoint?) {
        let tiles = displayedTiles()
        if Preferences.effectiveAppearanceSize(SwitcherSession.activeShortcutIndex) == .auto {
            resolveAutoSize(tiles)
        }
        // Only here are the size, style and theme final. The previous layout may have used another shortcut's.
        updateCachedSizes()
        contentView.updateAppearance()
        let layout = TileView.Layout()
        for tile in tiles {
            guard SwitcherSession.isActive, Windows.list.indices.contains(tile.index) else { return }
            tile.fill(Windows.list[tile.index], layout: layout)
        }
        let minimum: CGFloat = isSearchModeOn || tiles.isEmpty ? 320 : 0
        let grid = gridLayout(layout.height).arrange(tiles.map { $0.frame.width }, minimumWidth: minimum)
        thumbnailsWidth = grid.width
        placeTiles(tiles, grid, layout.isLeftToRight)
        layoutParentViews(grid.height, tiles.isEmpty)
        highlightStartView()
        if let preservedScrollOrigin {
            restoreScrollOrigin(preservedScrollOrigin)
        } else {
            revealSelection()
        }
        completeTilesNearViewport()
    }

    /// The model can reorder before an asynchronous Dock read returns. Read each
    /// badge from the tile's actual window, independent of the model's current order.
    static func refreshBadges() {
        for row in rows {
            for tile in row { tile.refreshBadge() }
        }
    }

    /// Another image of the same icon, in the tiles as they are: a repaint would lay every one of them out again.
    static func replaceIcons(of app: Application) {
        for window in Windows.list where window.application === app { window.tile?.appIcon.contents = app.icon }
        completeTilesNearViewport()
    }

    /// Prepare the next few titles and icons before a wheel or keyboard scroll exposes them.
    static func completeTilesNearViewport() {
        guard let scrollView, Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex) != .appIcons else { return }
        completeTiles(in: TileViewport(scrollView.documentVisibleRect, includingMargin: true))
    }

    static func completeTiles(in viewport: TileViewport) {
        forEachTile(in: viewport) {
            $0.showPendingTitle()
            $0.showPlaceholderIcon()
        }
    }

    /// AppKit can defer a changed label to the next refresh. On macOS 27, displaying
    /// the visible labels individually avoids that wait. Displaying the document does not.
    private static func displayVisibleTitles() {
        guard SwitcherSession.isActive else { return }
        forEachTile(in: TileViewport(scrollView.documentVisibleRect)) { tile in
            if !tile.label.isHidden { tile.label.displayIfNeeded() }
        }
    }

    private static func forEachTile(in viewport: TileViewport, _ body: (TileView) -> Void) {
        guard let first = rows.first?.first else { return }
        let range = viewport.candidateRows(firstTile: first.frame, spacing: Appearance.interCellPadding, count: rows.count)
        for row in rows[range] {
            for tile in row where viewport.intersects(tile.frame) { body(tile) }
        }
    }

    static func currentScrollOrigin() -> CGPoint {
        return scrollView.contentView.bounds.origin
    }

    private static func restoreScrollOrigin(_ scrollOrigin: CGPoint) {
        guard let documentView = scrollView.documentView else { return }
        let visibleSize = scrollView.contentView.bounds.size
        let documentSize = documentView.frame.size
        let maxX = max(0, documentSize.width - visibleSize.width)
        let maxY = max(0, documentSize.height - visibleSize.height)
        let clampedOrigin = CGPoint(x: min(max(0, scrollOrigin.x), maxX), y: min(max(0, scrollOrigin.y), maxY))
        scrollView.contentView.scroll(to: clampedOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private static var searchReservedHeight: CGFloat { isSearchModeOn ? searchBarHeight() + 10 : 0 }

    private static func resolveAutoSize(_ tiles: [TileView]) {
        let heightMax = max(0, TilesPanel.maxThumbnailsHeight() - searchReservedHeight)
        _ = TileGridLayout.firstSizeThatFits([AppearanceSizePreference.large, .medium, .small], heightMax: heightMax) { size in
            Appearance.applySize(size)
            Self.updateCachedSizes()
            guard size != .small else { return 0 }
            let layout = TileView.Layout()
            let grid = gridLayout(layout.height)
            let widths = tiles.lazy.map { tile in
                layout.width(thumbnailWidth: layout.thumbnailSize(for: Windows.list[tile.index]).width)
            }
            return grid.height(of: widths, stoppingAbove: heightMax)
        }
    }

    /// Choose the tiles once. Auto sizing and placement must use the same filtered order.
    private static func displayedTiles() -> [TileView] {
        var tiles = [TileView]()
        tiles.reserveCapacity(Windows.list.count)
        for view in recycledViews {
            guard Windows.list.indices.contains(view.index), Windows.shouldDisplay(Windows.list[view.index]) else {
                view.releaseWindow()
                continue
            }
            tiles.append(view)
        }
        return tiles
    }

    private static func gridLayout(_ height: CGFloat) -> TileGridLayout {
        TileGridLayout(tileHeight: height, widthMax: TilesPanel.maxThumbnailsWidth().rounded(),
            padding: Appearance.interCellPadding, isLeftToRight: App.shared.userInterfaceLayoutDirection == .leftToRight)
    }

    private static func placeTiles(_ tiles: [TileView], _ layout: TileGridLayout.Result, _ isLeftToRight: Bool) {
        rows = layout.rows.enumerated().map { rowIndex, positions in
            positions.enumerated().map { column, position in
                let tile = tiles[position]
                let origin = layout.origins[position]
                if tile.frame.origin != origin { tile.frame.origin = origin }
                tile.rowEdges = TileGridLayout.RowEdges(column: column, columns: positions.count, isLeftToRight: isLeftToRight)
                tile.destination?.rowIndex = rowIndex
                return tile
            }
        }
        let document = scrollView.documentView!
        TilePool.install(recycledViews, in: document, below: thumbnailOverView)
        thumbnailOverView.scrollView = scrollView
        let docLayer = document.layer!
        if thumbnailUnderLayer.superlayer !== docLayer {
            docLayer.insertSublayer(thumbnailUnderLayer, at: 0)
        }
    }

    private static func layoutParentViews(_ gridHeight: CGFloat, _ isEmpty: Bool) {
        let labelHeight = layoutCache.labelHeight
        let heightMax = max(0, TilesPanel.maxThumbnailsHeight() - searchReservedHeight)
        let maxY = isEmpty ? max(40, labelHeight * 2) : gridHeight
        thumbnailsHeight = min(maxY, heightMax)
        let appIconsBottomViewportPadding = isEmpty ? 0 : appIconsBottomViewportPadding(maxY, heightMax, labelHeight)
        let frameWidth = TilesView.thumbnailsWidth + Appearance.windowPadding * 2
        var frameHeight = TilesView.thumbnailsHeight + Appearance.windowPadding * 2 + searchReservedHeight
        let originX = Appearance.windowPadding
        var originY = Appearance.windowPadding
        if !isEmpty && Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex) == .appIcons {
            // If there is title under the icon on the last line, the height of the title needs to be subtracted.
            frameHeight = frameHeight - Appearance.intraCellPadding - labelHeight
            originY = originY - Appearance.intraCellPadding - labelHeight
        }
        let panelSize = NSSize(width: frameWidth, height: frameHeight)
        if contentView.frame.size != panelSize { contentView.frame.size = panelSize }
        let host = contentView.hostView
        if host !== contentView && host.frame.size != panelSize {
            host.frame = CGRect(origin: .zero, size: panelSize)
        }
        let scrollHeight = max(0, min(maxY, heightMax) - appIconsBottomViewportPadding * 2)
        let viewport = CGRect(x: originX, y: originY + appIconsBottomViewportPadding * 2, width: thumbnailsWidth, height: scrollHeight)
        if scrollView.frame != viewport { scrollView.frame = viewport }
        if scrollView.contentView.frame.size != viewport.size { scrollView.contentView.frame.size = viewport.size }
        if searchMode != .off {
            if searchField.superview !== host {
                host.addSubview(searchField)
            }
            let searchWidth = min(thumbnailsWidth, 320)
            let searchBarHeight = searchBarHeight()
            let searchX = originX + (TilesView.thumbnailsWidth - searchWidth) * 0.5
            let rect = CGRect(x: searchX, y: frameHeight - Appearance.windowPadding - searchBarHeight, width: searchWidth, height: searchBarHeight)
            if searchField.frame != rect { searchField.frame = rect }
            if searchField.needsLayout { searchField.layoutSubtreeIfNeeded() }
        } else if searchField.superview != nil {
            searchField.removeFromSuperview()
        }
        let document = CGRect(x: 0, y: 0, width: thumbnailsWidth, height: maxY)
        if scrollView.documentView!.frame.size != document.size { scrollView.documentView!.frame.size = document.size }
        if thumbnailOverView.frame != document { thumbnailOverView.frame = document }
        if thumbnailUnderLayer.frame != document { thumbnailUnderLayer.frame = document }
        updateEmptyLabel(isEmpty, in: viewport)
    }

    private static func updateEmptyLabel(_ isEmpty: Bool, in viewport: CGRect) {
        if noWindowLabel.isHidden == isEmpty { noWindowLabel.isHidden = !isEmpty }
        guard isEmpty else { return }
        let filtered = SwitcherSession.current?.search.isActive == true
        noWindowLabel.stringValue = filtered ? NSLocalizedString("No matching windows", comment: "Switcher search") : NSLocalizedString("No Window", comment: "")
        noWindowLabel.textColor = Appearance.fontColor
        noWindowLabel.layer?.backgroundColor = Appearance.glassTitleBackground?.cgColor
        noWindowLabel.sizeToFit()
        let width = min(viewport.width, noWindowLabel.frame.width + 12)
        let height = noWindowLabel.frame.height
        noWindowLabel.frame = CGRect(x: viewport.midX - width / 2, y: viewport.midY - height / 2, width: width, height: height)
    }

    private static var cachedSearchBarHeight: CGFloat?

    private static func searchBarHeight() -> CGFloat {
        if let cached = cachedSearchBarHeight { return cached }
        let fitting = searchField.fittingSize.height
        let height = fitting > 0 ? ceil(fitting) : ceil(searchField.cell?.cellSize.height ?? 30)
        cachedSearchBarHeight = height
        return height
    }

    private static func appIconsBottomViewportPadding(_ maxY: CGFloat, _ heightMax: CGFloat, _ labelHeight: CGFloat) -> CGFloat {
        guard Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex) == .appIcons, maxY > heightMax else { return 0 }
        return max(0, Appearance.windowPadding - labelHeight)
    }

    private static func highlightStartView() {
        updateHighlights()
        guard let session = SwitcherSession.current,
              let hovered = displayedTile(session.hoveredIndex, target: session.hoveredTarget) else {
            thumbnailOverView.hideWindowControls()
            return
        }
        hovered.updateTitleToolTip()
        guard thumbnailOverView.isShowingWindowControls else { return }
        thumbnailOverView.showWindowControls(for: hovered)
    }

    static func windowIdsInViewport() -> Set<CGWindowID> {
        guard let scrollView else { return [] }
        var ids = Set<CGWindowID>()
        forEachTile(in: TileViewport(scrollView.documentVisibleRect)) { tile in
            if let wid = tile.destination?.cgWindowId { ids.insert(wid) }
        }
        return ids
    }

    static func clearNeedsLayout() {
        var views = [NSView]()
        if let contentView { views.append(contentView as NSView) }
        views.append(noWindowLabel)
        if let scrollView {
            views.append(scrollView)
            views.append(scrollView.contentView)
            if let documentView = scrollView.documentView { views.append(documentView) }
        }
        for view in views {
            view.needsLayout = false
            view.needsDisplay = false
            view.needsUpdateConstraints = false
        }
    }

    struct LayoutCache {
        var labelHeight = CGFloat(0)
        var iconWidth = CGFloat(0)
        var iconHeight = CGFloat(0)
        var comfortableReadabilityWidth: CGFloat?
    }

    /// Everything `LayoutCache` is measured from.
    private struct LayoutCacheKey: Hashable {
        let font: NSFont
        let titleInset: CGFloat
    }

}

class ScrollView: NSScrollView {
    // overriding scrollWheel() turns this false; we force it to be true to enable responsive scrolling
    override class var isCompatibleWithResponsiveScrolling: Bool { true }

    var isCurrentlyScrolling = false

    convenience init() {
        self.init(frame: .zero)
        documentView = TilesDocumentView(frame: .zero)
        documentView!.wantsLayer = true
        drawsBackground = false
        hasVerticalScroller = true
        verticalScrollElasticity = .none
        scrollerStyle = .overlay
        scrollerKnobStyle = .light
        horizontalScrollElasticity = .none
        usesPredominantAxisScrolling = true
        observeScrollingEvents()
    }

    private func observeScrollingEvents() {
        NotificationCenter.default.addObserver(self, selector: #selector(scrollingStarted), name: NSScrollView.willStartLiveScrollNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(scrollingEnded), name: NSScrollView.didEndLiveScrollNotification, object: nil)
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: contentView)
    }

    /// Posted synchronously on the main thread, before the new position is committed: measured on macOS 27.2 for wheel
    /// events, `scroll(to:)`, `scrollToVisible` and a keyboard selection move; a drag's autoscroll takes the same path.
    @objc private func scrolled() {
        guard self === TilesView.scrollView else { return }
        TilesView.completeTilesNearViewport()
    }

    @objc private func scrollingStarted() { isCurrentlyScrolling = true }
    @objc private func scrollingEnded() { isCurrentlyScrolling = false }

    /// holding shift and using the scrolling wheel will generate a horizontal movement
    /// shift can be part of shortcuts so we force shift scrolls to be vertical
    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) && event.scrollingDeltaY == 0 {
            let cgEvent = event.cgEvent!
            cgEvent.setDoubleValueField(.scrollWheelEventDeltaAxis1, value: cgEvent.getDoubleValueField(.scrollWheelEventDeltaAxis2))
            cgEvent.setDoubleValueField(.scrollWheelEventDeltaAxis2, value: 0)
            super.scrollWheel(with: NSEvent(cgEvent: cgEvent)!)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

class TilesDocumentView: FlippedView {
    private static let dragAndDropTimerDelay = TimeInterval(2)
    private static let dragAndDropTimerResetDistance = CGFloat(5)

    private weak var dragTarget: Window?
    private var lastDragLocation: NSPoint?
    private var timerResetLocation: NSPoint?
    private var dragAndDropTimer: Timer?

    // periphery:ignore - AppKit private overrides, found by the ObjC runtime rather than called
    @objc func _windowChangedKeyState() {}
    // periphery:ignore - AppKit private overrides, found by the ObjC runtime rather than called
    @objc func _layoutSubtreeWithOldSize(_ oldSize: NSSize) {}

    override func wantsPeriodicDraggingUpdates() -> Bool { false }

    /// AppKit's overdraw for responsive scrolling: what it may scroll into view before the main thread catches up.
    override func prepareContent(in rect: NSRect) {
        if self === TilesView.scrollView?.documentView { TilesView.completeTiles(in: TileViewport(rect)) }
        super.prepareContent(in: rect)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // we only handle URLs (i.e. not text, image, or other draggable things)
        registerForDraggedTypes([NSPasteboard.PasteboardType(UTType.url.identifier)])
    }

    required init?(coder: NSCoder) {
        fatalError("Class only supports programmatic initialization")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let location = sender.draggingLocation
        lastDragLocation = location
        return dragOperation(location)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let location = sender.draggingLocation
        if location != lastDragLocation { lastDragLocation = location }
        return dragOperation(location)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        resetDraggingState(true)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { resetDraggingState(false) }
        let target = targetView(sender.draggingLocation)
        let appUrl = target?.destination?.application.bundleURL
        let urls = (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL]) ?? []
        guard DragAndDropResolver.canDrop(hasTarget: target != nil, hasWindow: target?.destination != nil, hasAppBundleURL: appUrl != nil, urlCount: urls.count),
              let appUrl else { return false }
        // `openApplication` reports the launch outcome on a background queue, long after AppKit
        // needs this return value. So the drop is accepted on the guard above, and a failed launch
        // is only logged.
        NSWorkspace.shared.open(urls, withApplicationAt: appUrl, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { Logger.error { "drag-and-drop failed to open urls: \(error)" } }
        }
        App.hideUi()
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        resetDraggingState(false)
    }

    private func dragOperation(_ location: NSPoint) -> NSDragOperation {
        let target = targetView(location)
        let pastDeadzone = target != nil && (window.map { CursorEvents.isAllowedToReactToPointerMovement($0.convertPoint(toScreen: location)) } ?? false)
        let decision = DragAndDropResolver.dragOver(
            hasTarget: target?.destination != nil,
            pastDeadzone: pastDeadzone,
            targetChanged: dragTarget !== target?.destination,
            movedBeyondResetRadius: DragAndDropResolver.movedBeyondResetRadius(from: timerResetLocation, to: location, resetRadius: Self.dragAndDropTimerResetDistance))
        switch decision {
        case .noTarget:
            resetDraggingState(true)
            return []
        case .inDeadzone:
            return .link
        case .track(let restartTimer):
            if let target {
                dragTarget = target.destination
                if restartTimer { restartDraggingTimer(location) }
                target.selectFromMouse()
            }
            return .link
        }
    }

    private func restartDraggingTimer(_ location: NSPoint) {
        timerResetLocation = location
        dragAndDropTimer?.invalidate()
        dragAndDropTimer = Timer(timeInterval: Self.dragAndDropTimerDelay, repeats: false, block: { [weak self] _ in
            guard let self, let dragTarget, let lastDragLocation,
                  let tile = targetView(lastDragLocation), tile.destination === dragTarget else { return }
            tile.activate()
        })
        dragAndDropTimer?.tolerance = 0.2
        if let dragAndDropTimer { RunLoop.main.add(dragAndDropTimer, forMode: .common) }
    }

    func cancelDraggingTimer() {
        dragAndDropTimer?.invalidate()
        dragAndDropTimer = nil
    }

    private func resetDraggingState(_ resetHoveredWindow: Bool) {
        lastDragLocation = nil
        dragTarget = nil
        timerResetLocation = nil
        dragAndDropTimer?.invalidate()
        dragAndDropTimer = nil
        if resetHoveredWindow { TilesView.thumbnailOverView.resetHoveredWindow() }
    }

    private func targetView(_ location: NSPoint) -> TileView? {
        let overlay = TilesView.thumbnailOverView
        return overlay.findTarget(overlay.convert(location, from: nil))
    }
}

class FlippedView: NSView {
    override var isFlipped: Bool { true }
}


enum Direction {
    case right
    case left
    case leading
    case trailing
    case up
    case down

    func step() -> Int {
        if self == .left {
            return App.shared.userInterfaceLayoutDirection == .leftToRight ? -1 : 1
        } else if self == .right {
            return App.shared.userInterfaceLayoutDirection == .leftToRight ? 1 : -1
        }
        return self == .leading ? 1 : -1
    }
}
