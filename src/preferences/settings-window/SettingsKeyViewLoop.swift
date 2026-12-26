import Cocoa

/// The Settings window's Tab order: the search field, the sidebar, then the controls of one section in view-tree
/// order, and back to the search field; Shift-Tab walks it backwards. AppKit's own loop for the window would
/// visit every section and the inner parts of the search field, scroll views and split view, so `SettingsWindow`
/// asks this one instead, from the live view tree on every Tab: the section picked in the sidebar, rows a
/// disclosure shows or hides, and rows rebuilt since are always current.
enum SettingsKeyViewLoop {
    /// Command-F by the letter the key types with Command held, as menus go: many layouts have no "f" without it, and
    /// "Dvorak – QWERTY ⌘" has it on another key. A few layouts, such as "Russian – PC", ignore Command while Caps Lock is
    /// on, hence the second reading.
    static func focusSearch(for event: NSEvent, in field: NSSearchField, recordingShortcut: Bool) -> Bool {
        guard event.type == .keyDown, event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
              [event.characters, event.characters(byApplyingModifiers: .command)].contains(where: { $0?.lowercased() == "f" }), !recordingShortcut,
              let window = field.window, window.attachedSheet == nil, window.makeFirstResponder(field) else { return false }
        field.selectText(nil)
        return true
    }

    static func loop(searchField: NSView, sidebar: NSView, section: NSView?, canBecomeKey: (NSView) -> Bool) -> [NSView] {
        [searchField, sidebar] + (section.map { stops(in: $0, canBecomeKey: canBecomeKey) } ?? [])
    }

    /// `canBecomeKey` is AppKit's `canBecomeKeyView`, which already refuses a hidden view and, while keyboard
    /// navigation is off in System Settings, buttons, switches and menus. The walk skips hidden subtrees and
    /// does not enter a control that is a stop itself: it draws and handles its own parts, like the field editor
    /// of a text field. `TableGroupSetView` accepts first responder but shows no focus, so it is never a stop.
    static func stops(in root: NSView, canBecomeKey: (NSView) -> Bool) -> [NSView] {
        var result = [NSView]()
        collect(root, canBecomeKey, &result)
        return result
    }

    /// The stop after (`forward`) or before `current`, wrapping around. `current` may be inside a stop, as the field
    /// editor is inside the text field it edits; the innermost stop holding it counts. A view in `section` but in
    /// none of its stops (a click on a section's background focuses `TableGroupSetView`) sits just before the
    /// section's first stop. From a view outside the loop, or no view, Tab starts at the first stop and Shift-Tab at
    /// the last. Returns nil when there is no other stop.
    static func neighbour(of current: NSView?, in loop: [NSView], section: NSView? = nil, forward: Bool) -> NSView? {
        guard !loop.isEmpty else { return nil }
        guard let current else { return forward ? loop.first : loop.last }
        if let index = loop.lastIndex(where: { current.isDescendant(of: $0) }) {
            let next = (index + (forward ? 1 : loop.count - 1)) % loop.count
            return next == index ? nil : loop[next]
        }
        guard let section, current.isDescendant(of: section) else { return forward ? loop.first : loop.last }
        let firstInSection = loop.firstIndex { $0.isDescendant(of: section) } ?? loop.count
        return loop[(firstInSection - (forward ? 0 : 1) + loop.count) % loop.count]
    }

    private static func collect(_ view: NSView, _ canBecomeKey: (NSView) -> Bool, _ result: inout [NSView]) {
        guard !view.isHidden else { return }
        let isStop = !(view is TableGroupSetView) && canBecomeKey(view)
        if isStop { result.append(view) }
        guard !(isStop && view is NSControl) else { return }
        view.subviews.forEach { collect($0, canBecomeKey, &result) }
    }
}

/// A window whose Tab order is `SettingsKeyViewLoop` (`SettingsWindow`).
protocol SettingsKeyViewLoopWindow: AnyObject {
    func keyViewNeighbour(of view: NSView?, forward: Bool) -> NSView?
}

/// The editable text field for Settings. While a field is being edited, Tab and Shift-Tab go to its field editor, which
/// ends the edit and asks the field for `nextValidKeyView` / `previousValidKeyView` before it asks the window to move on.
/// A plain `NSTextField` answers nil, because the window sets no `nextKeyView`, and keeps the focus; this one answers
/// with the window's loop (`testTabAndShiftTabLeaveATextFieldBeingEdited`).
final class SettingsTextField: NSTextField {
    /// The field editor now draws the text, without the search highlight's colour, and moves it as it is typed: the
    /// yellow boxes go too. The tab's refresh after the edit brings the highlight back (`SettingsSearchHighlight`).
    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        SettingsSearchHighlight.clearRoundedHighlights(from: self)
        return true
    }

    override var nextValidKeyView: NSView? {
        (window as? SettingsKeyViewLoopWindow)?.keyViewNeighbour(of: self, forward: true) ?? super.nextValidKeyView
    }

    override var previousValidKeyView: NSView? {
        (window as? SettingsKeyViewLoopWindow)?.keyViewNeighbour(of: self, forward: false) ?? super.previousValidKeyView
    }
}
