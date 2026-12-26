import Cocoa
import ShortcutRecorder

enum SearchDiscoveryShortcut {
    static func label(_ shortcut: Shortcut) -> String? {
        let modifiers: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let prefix = modifiers.filter { shortcut.modifierFlags.contains($0.0) }.map { $0.1 }.joined()
        guard shortcut.keyCode != .none else { return prefix.isEmpty ? nil : prefix }
        guard let key = LiteralKeyCodeTransformer.shared.transformedValue(NSNumber(value: shortcut.carbonKeyCode)),
              !key.isEmpty else { return nil }
        return prefix + key.uppercased()
    }

    /// For VoiceOver. `readableStringRepresentation` names the modifiers in English in every language, leaves a
    /// trailing hyphen on modifiers alone, and renders Tab as ⇥.
    static func spoken(_ shortcut: Shortcut) -> String {
        let modifiers = LiteralModifierFlagsTransformer.shared.transformedValue(NSNumber(value: shortcut.modifierFlags.rawValue)) ?? ""
        guard shortcut.keyCode != .none else { return modifiers }
        let key = shortcut.keyCode == .tab ? "Tab" : LiteralKeyCodeTransformer.shared.transformedValue(NSNumber(value: shortcut.carbonKeyCode)) ?? shortcut.description
        return modifiers.isEmpty ? key : modifiers + " " + key
    }
}
