import Foundation

/// All rectangles and points are in the flipped document's coordinates.
struct TileViewport {
    private let bounds: CGRect

    init(_ rect: CGRect, includingMargin: Bool = false) {
        bounds = includingMargin ? rect.insetBy(dx: 0, dy: -rect.height * 0.25) : rect
    }

    /// Neither rectangle may be empty: `CGRect` counts an empty one inside the other as intersecting.
    func intersects(_ tile: CGRect) -> Bool {
        !tile.isEmpty && !bounds.isEmpty && bounds.intersects(tile)
    }

    /// Rows share the grid's rounded stride. Visit only the rows a scroll can expose,
    /// then test individual frames to exclude gaps and horizontally clipped tiles.
    func candidateRows(firstTile: CGRect, spacing: CGFloat, count: Int) -> Range<Int> {
        let stride = (firstTile.height + spacing).rounded(.down)
        guard !bounds.isEmpty, !firstTile.isEmpty, stride >= 1 else { return 0 ..< 0 }
        func position(_ y: CGFloat) -> CGFloat {
            min(CGFloat(count), max(0, (y - firstTile.minY) / stride))
        }
        return Int(position(bounds.minY))..<Int(position(bounds.maxY).rounded(.up))
    }

    /// The document extends behind the search field and beyond the panel. A pointer
    /// there can still be inside a tile's frame, but must never act on that window.
    func hitRow(at point: CGPoint, firstTile: CGRect, spacing: CGFloat) -> Int? {
        guard bounds.contains(point), !firstTile.isEmpty, point.y >= firstTile.minY else { return nil }
        let stride = (firstTile.height + spacing).rounded(.down)
        guard stride >= 1 else { return nil }
        return Int((point.y - firstTile.minY) / stride)
    }
}
