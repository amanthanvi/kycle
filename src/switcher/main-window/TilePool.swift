import Cocoa

/// The WindowServer tap can discover windows before launch has applied the user's appearance.
/// Wait for it before building tiles so they never pick up the placeholder image shadows.
enum TilePool {
    static let minimumSize = 20

    static func tilesToAdd(poolSize: Int, windowCount: Int, uiIsBuilt: Bool) -> Int {
        guard uiIsBuilt else { return 0 }
        return max(0, max(minimumSize, windowCount) - poolSize)
    }

    /// The pool only grows at the end. Filtering hides slots in place, so AppKit only
    /// needs to rebuild the view hierarchy on growth or when the document changes.
    static func install(_ tiles: [NSView], in document: NSView, below overlay: NSView) {
        guard overlay.superview !== document || tiles.last?.superview !== document else { return }
        document.subviews = tiles + [overlay]
    }
}
