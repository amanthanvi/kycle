import Foundation

/// Tiles advance in the writing direction. The document is flipped, so y grows down.
struct TileGridLayout {
    let tileHeight: CGFloat
    let widthMax: CGFloat
    let padding: CGFloat
    let isLeftToRight: Bool

    init(tileHeight: CGFloat, widthMax: CGFloat, padding: CGFloat, isLeftToRight: Bool = true) {
        self.tileHeight = tileHeight
        self.widthMax = widthMax
        self.padding = padding
        self.isLeftToRight = isLeftToRight
    }

    /// App Icons can borrow half a tile on either side for the title. At the physical
    /// edges of a row the title grows inward. The first column is on the right in RTL.
    struct RowEdges: Equatable {
        let left: Bool
        let right: Bool

        init(column: Int, columns: Int, isLeftToRight: Bool) {
            let first = column == 0
            let last = column == columns - 1
            left = isLeftToRight ? first : last
            right = isLeftToRight ? last : first
        }

        func labelBounds(tileWidth: CGFloat, titleWidth: CGFloat, viewportWidth: CGFloat,
                         padding: CGFloat, inset: CGFloat) -> (x: CGFloat, width: CGFloat) {
            let limit = min(tileWidth * 2, viewportWidth) - padding * 2
            let width = max(tileWidth, min(titleWidth, limit))
            if left && right {
                let available = max(0, viewportWidth - 2 * inset)
                let fitted = min(available, max(tileWidth - 2 * inset, titleWidth))
                return ((tileWidth - fitted) / 2, fitted)
            }
            guard left || right else { return ((tileWidth - width) / 2, width) }
            let extraInset = titleWidth <= width - inset * 2 ? inset : 0
            let fitted = max(0, width - inset - extraInset)
            return (left ? inset : tileWidth - inset - fitted, fitted)
        }
    }

    struct Result: Equatable {
        let origins: [CGPoint]
        /// Contiguous positions in the displayed list, including one empty row for no results.
        let rows: [Range<Int>]
        let width: CGFloat
        let height: CGFloat
    }

    private struct Cursor {
        let grid: TileGridLayout
        let start: CGFloat
        var x: CGFloat
        var y: CGFloat
        var height: CGFloat { y + grid.tileHeight + grid.padding }
        var rowWidth: CGFloat { grid.isLeftToRight ? x : grid.widthMax - x }

        init(_ grid: TileGridLayout) {
            self.grid = grid
            start = grid.isLeftToRight ? grid.padding : grid.widthMax - grid.padding
            x = start
            y = grid.padding
        }

        mutating func place(_ width: CGFloat) -> (origin: CGPoint, wrapped: Bool) {
            let step = (width + grid.padding) * (grid.isLeftToRight ? 1 : -1)
            let next = (x + step).rounded(.down)
            // Even an oversized first tile belongs on this row. A leading empty row
            // would leave nothing to select when moving up from that tile.
            let wrap = x != start && (grid.isLeftToRight ? next > grid.widthMax : next < 0)
            if wrap {
                x = start
                y = height.rounded(.down)
            }
            let origin = CGPoint(x: grid.isLeftToRight ? x : x - width, y: y)
            x = wrap ? (x + step).rounded(.down) : next
            return (origin, wrap)
        }
    }

    /// A dry run can stop without measuring the rest of the windows once a row overflows.
    func height<Widths: Sequence>(of widths: Widths, stoppingAbove limit: CGFloat) -> CGFloat where Widths.Element == CGFloat {
        var cursor = Cursor(self)
        var iterator = widths.makeIterator()
        while cursor.height <= limit, let width = iterator.next() {
            _ = cursor.place(width)
        }
        return cursor.height
    }

    func arrange(_ widths: [CGFloat], minimumWidth: CGFloat = 0) -> Result {
        var cursor = Cursor(self)
        var origins = [CGPoint]()
        origins.reserveCapacity(widths.count)
        var rows = [Range<Int>]()
        var first = 0
        var widest = minimumWidth
        for (index, width) in widths.enumerated() {
            let tile = cursor.place(width)
            if tile.wrapped {
                rows.append(first..<index)
                first = index
            }
            widest = max(widest, cursor.rowWidth)
            origins.append(tile.origin)
        }
        rows.append(first..<widths.count)
        let viewport = min(widthMax, widest)
        // In RTL the leading edge moves left as the panel shrinks to its content.
        let crop = isLeftToRight ? 0 : widthMax - viewport
        for row in rows {
            let width = row.reduce(padding) { $0 + widths[$1] + padding }
            let offset = max(0, ((viewport - width) / 2).rounded())
            let shift = isLeftToRight ? offset : -crop - offset
            if shift != 0 {
                for index in row { origins[index].x += shift }
            }
        }
        return Result(origins: origins, rows: rows, width: viewport, height: cursor.height)
    }

    /// The auto size: the first candidate whose grid fits in `heightMax`, and the last candidate when none
    /// do. `measure` is called once for every candidate up to and including the chosen one, in order — the
    /// production caller applies the size to `Appearance` inside it before laying the grid out, so the
    /// appearance is left on the size this returns.
    static func firstSizeThatFits<Size>(_ candidates: [Size], heightMax: CGFloat, measure: (Size) -> CGFloat) -> Size? {
        for (position, candidate) in candidates.enumerated() {
            if measure(candidate) <= heightMax || position == candidates.count - 1 { return candidate }
        }
        return nil
    }
}
