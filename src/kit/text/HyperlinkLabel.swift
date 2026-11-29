import Cocoa

class HyperlinkLabel: NSTextField {
    private var url: URL?
    private var onClick: (() -> Void)?

    convenience init(_ string: String, _ urlString: String) {
        self.init(labelWithString: string)
        url = URL(string: urlString)!
        applyLinkStyle(string)
    }

    /// A link that opens something inside the app rather than a URL.
    convenience init(_ string: String, action: @escaping () -> Void) {
        self.init(labelWithString: string)
        onClick = action
        applyLinkStyle(string)
    }

    private func applyLinkStyle(_ string: String) {
        isSelectable = false
        attributedStringValue = NSAttributedString(string: string, attributes: [
            .foregroundColor: NSColor.linkColor,
            .font: NSFont.labelFont(ofSize: NSFont.systemFontSize),
        ])
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) {
        if let url {
            NSWorkspace.shared.open(url)
        } else {
            onClick?()
        }
    }
}
