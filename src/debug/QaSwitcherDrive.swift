#if DEBUG
import Cocoa

/// Drives the app from the command-line port, for the press-kit recordings of `DemoScene`
/// (`scripts/press/`):
///   --qa-step=<leading|trailing|up|down>   move the switcher's selection, as an arrow key does
///   --qa-search                            start searching, as the search shortcut does
///   --qa-type=<text>                       type into the switcher's search field
///   --qa-press=<label>                     click the visible style card with that label (Settings)
///   --qa-scroll-by=<points>                scroll Settings' Controls section by that much, animated
///
/// Held synthetic runs also accept --qa-title=<text>, --qa-badge=<text> (use "-" to
/// clear), --qa-windowless=<name>, --qa-remove=<index>, --qa-hover=<index> and
/// --qa-ax-press=<index> without touching real apps.
///
/// In-process rather than as posted key events: a posted key goes to every event tap on the Mac, including
/// another switcher the owner is running, and to whichever app is frontmost if this one's panel is not key.
/// The steps end in the same calls the key handlers make (`App.cycleSelection`, the field editor's
/// `insertText`), as `BenchmarkSuite` does.
enum QaSwitcherDrive {
    static let scrollDuration = 1.6

    static func command(_ raw: String) -> Codable? {
        if raw == "--qa-search" {
            TilesView.enableSearchEditing()
            return CliServer.noOutput
        }
        let parts = raw.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
            case "--qa-step": return step(parts[1]) ? CliServer.noOutput : CliServer.error
            case "--qa-type": return type(parts[1]) ? CliServer.noOutput : CliServer.error
            case "--qa-press": return press(parts[1]) ? CliServer.noOutput : CliServer.error
            case "--qa-scroll-by": return scroll(by: CGFloat(Double(parts[1]) ?? 0)) ? CliServer.noOutput : CliServer.error
            case "--qa-title", "--qa-badge", "--qa-windowless", "--qa-remove", "--qa-hover", "--qa-ax-press":
                return driveFixture(parts[0], parts[1]) ? CliServer.noOutput : CliServer.error
            default: return nil
        }
    }

    private static func driveFixture(_ action: String, _ value: String) -> Bool {
        guard BenchmarkFixture.isHeld, SwitcherSession.isActive else { return false }
        switch action {
        case "--qa-badge":
            guard let window = Windows.selectedWindow() else { return false }
            window.application.dockLabel = value == "-" ? nil : value
            TilesView.refreshBadges()
        case "--qa-windowless":
            BenchmarkFixture.addWindowlessApp(value)
        case "--qa-remove":
            guard let index = Int(value), Windows.list.indices.contains(index) else { return false }
            Windows.removeWindows([Windows.list[index]], false)
        case "--qa-hover":
            guard let index = Int(value), Windows.list.indices.contains(index), let tile = Windows.list[index].tile else { return false }
            TilesView.thumbnailOverView.moveHover(to: tile)
        case "--qa-title":
            guard let wid = Windows.selectedWindow()?.cgWindowId else { return false }
            Applications.applyObservedTitle(wid: wid, title: value)
        case "--qa-ax-press":
            guard let index = Int(value), TilesView.recycledViews.indices.contains(index) else { return false }
            let tile = TilesView.recycledViews[index]
            guard tile.accessibilityRole() == .button, let window = tile.destination,
                  !window.isWindowlessApp, window.cgWindowId != nil else { return false }
            return tile.accessibilityPerformPress()
        default: return false
        }
        return true
    }

    private static func step(_ name: String) -> Bool {
        let directions: [String: Direction] = ["leading": .leading, "trailing": .trailing, "up": .up, "down": .down]
        guard SwitcherSession.isActive, let direction = directions[name] else { return false }
        App.cycleSelection(direction)
        return true
    }

    private static func type(_ text: String) -> Bool {
        guard SwitcherSession.isActive, let editor = TilesView.searchField.currentEditor() as? NSTextView else { return false }
        editor.insertText(text, replacementRange: editor.selectedRange())
        return true
    }

    private static func press(_ label: String) -> Bool {
        let matches = NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(cards).filter { $0.label.stringValue == label }
        guard matches.count == 1 else { return false }
        matches[0].button.performClick(nil)
        return true
    }

    private static func cards(_ view: NSView) -> [ImageTextButtonView] {
        guard !view.isHidden else { return [] }
        if let card = view as? ImageTextButtonView { return [card] }
        return view.subviews.flatMap(cards)
    }

    /// Stays within the Controls section, so a recording of it never runs on into the next one.
    private static func scroll(by delta: CGFloat) -> Bool {
        guard let pager = SettingsWindow.shared?.qaPager("controls") else { return false }
        let scrollView = pager.scrollView
        let clip = scrollView.contentView
        let maxY = max(pager.top, pager.bottom - clip.bounds.height)
        let target = NSPoint(x: clip.bounds.minX, y: max(pager.top, min(clip.bounds.minY + delta, maxY)))
        NSAnimationContext.runAnimationGroup { context in
            context.duration = scrollDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            clip.animator().setBoundsOrigin(target)
        } completionHandler: {
            scrollView.reflectScrolledClipView(clip)
        }
        return true
    }
}
#endif
