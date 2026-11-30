import Cocoa

/// A Settings section's symbol on Kycle's violet tile, in the sidebar and at the head of the section.
/// The violet is the app icon's, and it stays the same in light and dark: the tile is artwork, like the
/// coloured tiles in System Settings, so selection and focus keep the user's accent colour around it.
enum SectionTile {
    /// The app icon's gradient, from its lit top (#A35CF6) to its base (#6E25D6). White on the base is
    /// 7.6:1; on the top 3.6:1, above the 3:1 a graphical symbol needs.
    static let top = NSColor(srgbRed: 0xA3 / 255, green: 0x5C / 255, blue: 0xF6 / 255, alpha: 1)
    static let bottom = NSColor(srgbRed: 0x6E / 255, green: 0x25 / 255, blue: 0xD6 / 255, alpha: 1)
    /// Share of the tile the symbol's longer side may take.
    private static let glyphShare = CGFloat(0.62)

    static func image(_ symbol: Symbols, size: CGFloat) -> NSImage {
        let glyph = whiteGlyph(symbol, size: size)
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let radius = size * 0.24
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: radius, yRadius: radius)
            NSGradient(starting: top, ending: bottom)?.draw(in: shape, angle: -90)
            NSColor.black.withAlphaComponent(0.12).setStroke()
            shape.lineWidth = 0.5
            shape.stroke()
            let glyphRect = NSRect(x: ((size - glyph.size.width) / 2).rounded(), y: ((size - glyph.size.height) / 2).rounded(),
                width: glyph.size.width, height: glyph.size.height)
            glyph.draw(in: glyphRect)
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func whiteGlyph(_ symbol: Symbols, size: CGFloat) -> NSImage {
        let probe = NSImage.fromSymbol(symbol, pointSize: size)
        let scale = (size * glyphShare) / max(probe.size.width, probe.size.height, 1)
        let glyph = NSImage.fromSymbol(symbol, pointSize: (size * scale).rounded(.down))
        return NSImage(size: glyph.size, flipped: false) { rect in
            glyph.draw(in: rect)
            NSColor.white.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }
}
