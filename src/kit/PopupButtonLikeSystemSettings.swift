import Cocoa

/// `NSPopUpButton` configured to look like System Settings popups and — critically — to size
/// itself to the *currently-selected* item rather than the widest one (the AppKit default).
///
/// There is no public API to opt into "size to current item" — `NSPopUpButton` is hardcoded to
/// reserve room for its widest item so the chrome doesn't visually resize when the user picks a
/// different selection. To get pixel-perfect bezel + arrow + padding metrics, the only viable
/// path is to override `intrinsicContentSize` and have AppKit measure a *probe* button that
/// happens to contain just the current title.
///
/// AppKit asks for `intrinsicContentSize` many times per layout and again on every focus change, so each
/// button keeps its size until its title changes. A probe's size depends only on `Look`, so buttons that
/// look the same also share one measurement across Settings windows. Image size affects the result, so
/// buttons with images keep only their own measurement.
class PopupButtonLikeSystemSettings: NSPopUpButton {
    /// Only the app's own menu items use these buttons, so there are a few dozen titles at most.
    /// See `testTheSizeIsTheSameInEveryAppearance` for why the key omits appearance.
    struct Look: Hashable {
        let title: String
        let bezelStyle: NSButton.BezelStyle
        let arrowPosition: NSPopUpButton.ArrowPosition
        let imagePosition: NSControl.ImagePosition
        let showsBorderOnlyWhileMouseInside: Bool
    }

    private(set) static var measuredSizes = [Look: NSSize]()

    private var cachedIntrinsicSize: NSSize?
    private var cachedIntrinsicSizeTitle: String?

    convenience init() {
        self.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }

    override var intrinsicContentSize: NSSize {
        let currentTitle = title
        if let cached = cachedIntrinsicSize, cachedIntrinsicSizeTitle == currentTitle {
            return cached
        }
        let size: NSSize
        if let selectedItem {
            size = selectedItem.image == nil ? sharedSize(currentTitle) : measureSize(for: currentTitle, image: selectedItem.image)
        } else {
            size = super.intrinsicContentSize
        }
        cachedIntrinsicSize = size
        cachedIntrinsicSizeTitle = currentTitle
        return size
    }

    private func sharedSize(_ title: String) -> NSSize {
        let cell = self.cell! as! NSPopUpButtonCell
        let look = Look(title: title, bezelStyle: cell.bezelStyle, arrowPosition: cell.arrowPosition,
            imagePosition: cell.imagePosition, showsBorderOnlyWhileMouseInside: showsBorderOnlyWhileMouseInside)
        if let size = Self.measuredSizes[look] { return size }
        let size = measureSize(for: title, image: nil)
        Self.measuredSizes[look] = size
        return size
    }

    /// Probe measurement — pixel-identical to what AppKit would compute for a popup whose menu
    /// has a single item with this title. Heavy (full TextKit layout via `sizeToFit`), hence
    /// the caches above.
    private func measureSize(for titleText: String, image: NSImage?) -> NSSize {
        let probe = NSPopUpButton()
        probe.addItem(withTitle: titleText)
        probe.item(at: 0)!.image = image
        let probeCell = probe.cell! as! NSPopUpButtonCell
        let selfCell = cell! as! NSPopUpButtonCell
        probeCell.bezelStyle = selfCell.bezelStyle
        probeCell.arrowPosition = selfCell.arrowPosition
        probeCell.imagePosition = selfCell.imagePosition
        probe.showsBorderOnlyWhileMouseInside = showsBorderOnlyWhileMouseInside
        probe.sizeToFit()
        return probe.intrinsicContentSize
    }
}
