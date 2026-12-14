import Cocoa
#if DEBUG
import IOSurface
#endif

class PreviewPanel: NSPanel {
    private static let previewView = LightImageView()
    private static let borderView = BorderView()
    private static var currentId: CGWindowID?
    static var shared: PreviewPanel!
    private(set) static var windowId: CGWindowID?

    #if DEBUG
    static var qaWindowId: CGWindowID? { shared?.isVisible == true ? currentId : nil }

    /// Read the displayed layer itself: a queued request or cached thumbnail does not prove a sharp Preview landed.
    static var qaPixelSize: CGSize? {
        guard qaWindowId != nil, let contents = previewView.imageLayer.contents else { return nil }
        let value = contents as CFTypeRef
        if CFGetTypeID(value) == CGImage.typeID {
            return unsafeBitCast(value, to: CGImage.self).size()
        }
        if CFGetTypeID(value) == IOSurfaceGetTypeID() {
            let surface = unsafeBitCast(value, to: IOSurfaceRef.self)
            return CGSize(width: IOSurfaceGetWidth(surface), height: IOSurfaceGetHeight(surface))
        }
        return nil
    }
    #endif

    /// A titled Preview can outlive the switcher. When TilesPanel orders out, AppKit
    /// must not give Preview the keyboard and steal focus from the chosen window (#6113).
    override var canBecomeKey: Bool { false }

    /// this allows the window to be above the menubar when its origin.y is set to 0
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    convenience init() {
        self.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: false)
        applyFloatingPanelChrome()
        titlebarAppearsTransparent = true
        contentView = Self.previewView
        Self.borderView.autoresizingMask = [.width, .height]
        Self.previewView.addSubview(Self.borderView)
        Self.shared = self
        Self.windowId = CGWindowID(windowNumber)
    }

    /// `area` is top-left global: what the preview's capture covers, which a sheet can make larger than the window
    static func show(_ id: CGWindowID, _ preview: CALayerContents, _ area: CGRect) {
        repositionAndResize(area)
        if id != currentId {
            previewView.updateContents(preview, area.size)
        }
        if id != currentId || !Self.shared.isVisible {
            if Preferences.previewFadeInAnimation {
                Self.shared.alphaValue = 0
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.3
                    Self.shared.animator().alphaValue = 1
                }
            }
            currentId = id
            Self.shared.order(.below, relativeTo: TilesPanel.shared.windowNumber)
            // When Preview returns from another display and overlaps the switcher,
            // order(.below) alone can put it above the switcher for one frame.
            Self.shared.level = NSWindow.Level(rawValue: TilesPanel.shared.level.rawValue - 1)
        }
    }

    static func updateIfShowing(_ id: CGWindowID?, _ preview: CALayerContents, _ area: CGRect) {
        if Self.shared.isVisible && id == currentId {
            repositionAndResize(area)
            previewView.updateContents(preview, area.size)
        }
    }

    /// The shared layer can retain a full-resolution frame after the session cache expires (#5861).
    static func hide() {
        // Ordering out an empty, hidden panel can still contact WindowServer on each
        // keystroke. clearIfShowing can leave a visible panel without a frame.
        guard currentId != nil || shared.isVisible else { return }
        Self.shared.orderOut(nil)
        previewView.releaseImage()
        currentId = nil
    }

    /// The previewed window can close while the switcher stays open.
    static func clearIfShowing(_ wid: CGWindowID) {
        if currentId == wid {
            previewView.releaseImage()
            currentId = nil
        }
    }

    private static func repositionAndResize(_ area: CGRect) {
        var frame = area
        // Quartz measures down from the primary display's top edge. AppKit measures up
        // from its bottom edge, even when the target window is on another display.
        frame.origin.y = NSScreen.screens.first!.frame.maxY - frame.maxY
        Self.shared.setFrame(frame, display: false)
        SearchDiscoveryHint.shared.refreshAfterVisibleWork()
    }
}

private class BorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds)
        path.append(NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 5), xRadius: 5, yRadius: 5).reversed)
        NSColor.systemAccentColor.withAlphaComponent(0.5).setFill()
        path.fill()
    }
}
