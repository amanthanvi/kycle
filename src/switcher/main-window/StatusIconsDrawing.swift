import Cocoa

/// What a tile's status icons were last asked to paint. Every summon, search keystroke and window event lays out
/// every displayed tile, in view or not, and asking AppKit to repaint one costs a layer display even when it has no
/// icon. So a layout asks only when this changes. Everything `StatusIconsView.draw` reads belongs here: an input
/// left out would leave stale icons on screen.
struct StatusIconsDrawing: Equatable {
    /// Of the visible icons, from the trailing edge inwards.
    var symbols: [String]
    var size: NSSize
    var cellSize: NSSize
    var fontHeight: CGFloat
    var color: NSColor
    var isLeftToRight: Bool
}
