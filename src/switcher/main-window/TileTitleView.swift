import Cocoa

/// A tile owns its accessibility label and input. Its title only draws one line.
final class TileTitleView: FlippedView {
    static let searchHighlightBackgroundKey = NSAttributedString.Key("tileSearchHighlightBackground")
    private static let renderer = TextKitLayout()
    /// Two points on each side keep the text aligned with an unbordered NSTextFieldCell.
    private static var inset: CGFloat { Appearance.glassTitleBackground == nil ? 2 : 6 }

    private struct LayoutKey: Hashable {
        let title: ExactText
        let font: NSFont
        let width: CGFloat
        let truncation: TileTitleLayout.Truncation
    }
    private static var layouts = [LayoutKey: TileTitleLayout]()
    var alignment: NSTextAlignment = .natural
    private(set) var lineBreakMode: NSLineBreakMode = .byTruncatingTail
    private(set) var attributedStringValue = NSAttributedString()
    var stringValue: String { attributedStringValue.string }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }

    // AppKit can move a label between the layout transaction and the panel resize that follows it.
    // periphery:ignore - CALayerDelegate, called by CoreAnimation through the ObjC runtime
    @objc func action(for layer: CALayer, forKey event: String) -> CAAction? {
        switch event {
        case "position", "bounds", "frame", "hidden", "opacity", "transform": return NSNull()
        default: return nil
        }
    }

    static func size(of title: String) -> NSSize {
        var size = (title as NSString).size(withAttributes: [.font: Appearance.font])
        size.width += 2 * inset
        return size
    }

    private static var truncation: (cut: TileTitleLayout.Truncation, mode: NSLineBreakMode) {
        switch Preferences.titleTruncation {
        case .start: return (.head, .byTruncatingHead)
        case .middle: return (.middle, .byTruncatingMiddle)
        case .end: return (.tail, .byTruncatingTail)
        }
    }

    func setTitle(_ title: TileTitle) {
        let truncation = Self.truncation
        lineBreakMode = title.spans == nil ? truncation.mode : .byClipping
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = lineBreakMode
        let attributes: [NSAttributedString.Key: Any] = [.foregroundColor: Appearance.fontColor,
            .font: Appearance.font, .paragraphStyle: paragraph]
        let attributed: NSAttributedString
        if let spans = title.spans {
            let layout = titleLayout(title.text, truncation.cut)
            let highlighted = NSMutableAttributedString(string: layout.text, attributes: attributes)
            for range in layout.highlights(spans) {
                highlighted.addAttribute(Self.searchHighlightBackgroundKey, value: Appearance.tileMatchColor, range: range)
                highlighted.addAttribute(.foregroundColor, value: Appearance.searchMatchForegroundColor, range: range)
            }
            attributed = highlighted
        } else {
            attributed = NSAttributedString(string: title.text, attributes: attributes)
        }
        guard !attributedStringValue.isEqual(to: attributed) else { return }
        attributedStringValue = attributed
        setNeedsDisplay(bounds)
    }

    private func titleLayout(_ title: String, _ truncation: TileTitleLayout.Truncation) -> TileTitleLayout {
        let width = frame.width - 2 * Self.inset
        let key = LayoutKey(title: ExactText(title), font: Appearance.font, width: width, truncation: truncation)
        if let cached = Self.layouts[key] { return cached }
        let result = TileTitleLayout(title, width: width, truncation: truncation) {
            ($0 as NSString).size(withAttributes: [.font: key.font]).width
        }
        // If the cache is smaller than one result set, each edit can evict every hit.
        let capacity = max(256, 2 * TilesView.recycledViews.count)
        if Self.layouts.count >= capacity { Self.layouts.removeAll(keepingCapacity: true) }
        Self.layouts[key] = result
        return result
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: Self.inset, dy: 0)
        guard rect.width > 0, attributedStringValue.length > 0 else { return }
        let layout = Self.renderer
        let text = attributedStringValue
        let scale = window?.backingScaleFactor ?? 2
        layout.prepare(text, width: rect.width, lines: 1, lineBreakMode: lineBreakMode)
        let used = layout.usedRect
        // A fallback font (e.g. Devanagari) can be taller than the system font.
        // Center its line in the same fixed row as the surrounding titles.
        let origin = CGPoint(x: rect.minX, y: rect.minY + ((rect.height - used.height) / 2).rounded())
        if let background = Appearance.glassTitleBackground {
            let plate = NSRect(x: rect.minX + used.minX - 6, y: rect.minY, width: used.width + 12, height: rect.height)
            background.setFill()
            NSBezierPath(roundedRect: plate, xRadius: 5, yRadius: 5).fill()
        }
        let range = NSRange(location: 0, length: text.length)
        text.enumerateAttribute(TileTitleView.searchHighlightBackgroundKey, in: range) { value, match, _ in
            guard let color = value as? NSColor else { return }
            color.setFill()
            layout.forEachRect(in: match) { bounds in
                let highlight = Self.highlightRect(bounds, at: origin, scale: scale)
                let radius = min(4, highlight.height * 0.35)
                NSBezierPath(roundedRect: highlight, xRadius: radius, yRadius: radius).fill()
            }
        }
        layout.draw(at: origin)
    }

    private static func highlightRect(_ glyphs: CGRect, at origin: CGPoint, scale: CGFloat) -> CGRect {
        let left = floor((origin.x + glyphs.minX - 0.65) * scale) / scale
        let right = ceil((origin.x + glyphs.maxX + 0.65) * scale) / scale
        return CGRect(x: left, y: origin.y + glyphs.minY, width: right - left, height: glyphs.height)
    }
}
