import AppKit

/// Each drawing or highlighting path reuses one TextKit stack on the main thread.
/// The glyphs and their highlights belong to the most recent call to prepare.
final class TextKitLayout {
    private let storage = NSTextStorage()
    private let manager = NSLayoutManager()
    private let container = NSTextContainer(size: .zero)
    private var glyphs = NSRange()

    init() {
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    var usedRect: CGRect { manager.usedRect(for: container) }

    func prepare(_ text: NSAttributedString, width: CGFloat, lines: Int, lineBreakMode: NSLineBreakMode) {
        container.size = NSSize(width: width, height: .greatestFiniteMagnitude)
        container.maximumNumberOfLines = lines
        container.lineBreakMode = lineBreakMode
        storage.setAttributedString(text)
        glyphs = manager.glyphRange(for: container)
    }

    /// One logical match can appear on separate lines or on opposite sides of a
    /// bidirectional run. A single bounding box would also color the text between.
    func forEachRect(in range: NSRange, _ draw: @escaping (CGRect) -> Void) {
        guard range.location >= 0, range.location < storage.length,
              range.length > 0, range.length <= storage.length - range.location else { return }
        let match = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let visible = NSIntersectionRange(glyphs, match)
        guard visible.length > 0 else { return }
        manager.enumerateEnclosingRects(forGlyphRange: visible,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
            if !rect.isEmpty { draw(rect) }
        }
    }

    func draw(at origin: CGPoint) {
        manager.drawGlyphs(forGlyphRange: glyphs, at: origin)
    }
}
