#if DEBUG
import Cocoa

/// Drives the app from the command-line port, for the press-kit recordings of `DemoScene`
/// (`scripts/press/`):
///   --qa-step=<leading|trailing|up|down>   move the switcher's selection, as an arrow key does
///   --qa-search                            start searching, as the search shortcut does
///   --qa-type=<text>                       type into the switcher's search field
///   --qa-press=<label>                     click the visible style card with that label (Settings)
///   --qa-scroll-by=<points>                scroll Settings' content by that much, animated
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
            default: return nil
        }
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

    private static func scroll(by delta: CGFloat) -> Bool {
        guard let scrollView = SettingsWindow.shared?.qaPager("controls").scrollView,
              let document = scrollView.documentView else { return false }
        let clip = scrollView.contentView
        let maxY = max(0, document.frame.height - clip.bounds.height)
        let target = NSPoint(x: clip.bounds.minX, y: max(0, min(clip.bounds.minY + delta, maxY)))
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
