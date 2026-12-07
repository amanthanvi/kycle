import Foundation

/// Whether a tile is near the scroll view's viewport: it intersects the visible rect grown by `margin` of its height
/// above and below.
enum TileViewport {
    static let margin = CGFloat(0.25)

    static func isNear(_ tile: CGRect, visible: CGRect) -> Bool {
        !tile.isEmpty && !visible.isEmpty && visible.insetBy(dx: 0, dy: -visible.height * margin).intersects(tile)
    }
}
