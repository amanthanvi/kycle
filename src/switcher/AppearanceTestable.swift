import CoreGraphics
import Foundation

class AppearanceTestable {
    /// How wide should the TilesPanel be, for comfortable viewing?
    /// * a comfortable field-of-view is 50-60 degrees
    /// * people sit at various distances from the screen. We can't know how far they sit
    /// * most people will seat far enough so that they can view the whole width of the screen
    /// * some people use wide-screen or TV monitors. Those people tend to be too close to the screen, since they need to use keyboard and mouse on their desk
    /// Let's use this heuristic: let's assume that people can view 60cm comfortably. Bigger screens can only show parts of AltTab
    /// Let's clamp at 90% like Windows 11
    /// Let's clamp at 45% (value for the biggest, 60" screens)
    static func comfortableWidth(_ physicalWidth: Double?) -> Double {
        if let physicalWidth {
            return min(0.9, max(0.45, 600.0 / physicalWidth))
        }
        return 0.9
    }

    // calculate windowMinWidthInRow and windowMaxWidthInRow such that:
    // * fullscreen windows fill their tile vertically
    // * narrow windows have enough width that a few words can be read from their title
    static func goodValuesForThumbnailsWidthMinMax(_ aspectRatio: CGFloat, _ rowsCount: CGFloat) -> (CGFloat, CGFloat) {
        let minRatio: CGFloat
        let maxRatio: CGFloat
        if aspectRatio >= 1 {
            minRatio = 0.7 / (aspectRatio * rowsCount)
            maxRatio = 1.5 / (aspectRatio * rowsCount)
        } else {
            minRatio = 1.3 / rowsCount
            maxRatio = 2.1 / rowsCount
        }
        // Make sure the values are clamped between some reasonable bounds
        return (max(0.09, minRatio), min(0.30, maxRatio))
    }
}

struct ThumbnailLayout {
    let bounds: CGSize

    /// Keep a small window at actual size. An icon standing in for a window
    /// with no known size can expand to fill the available space.
    func fit(_ image: CGSize?, allowUpscaling: Bool = false) -> CGSize {
        guard let image, image.width > 0, image.height > 0,
              bounds.width > 0, bounds.height > 0 else { return .zero }
        if !allowUpscaling && image.width <= bounds.width && image.height <= bounds.height { return image }
        if image.width * bounds.height > image.height * bounds.width {
            let height = image.height * bounds.width / image.width
            return CGSize(width: bounds.width.rounded(), height: height.rounded())
        }
        let width = image.width * bounds.height / image.height
        return CGSize(width: width.rounded(), height: bounds.height.rounded())
    }

    static func reservesWindowGeometry(_ windowSize: CGSize?, screenRecordingGranted: Bool) -> Bool {
        guard screenRecordingGranted, let windowSize else { return false }
        return windowSize.width > 0 && windowSize.height > 0
    }
}

/// How the switcher marks a tile: the selected one with an accent ring and no fill, so the thumbnail the
/// user is looking at is never tinted; the hovered one with a thinner, weaker ring. Titles keeps a light fill
/// on the selected row, which has no picture to tint. Increase Contrast thickens both rings and adds an
/// inner stroke to the selected one, which separates the ring from a thumbnail of the accent's own hue.
/// Every ring is drawn inside the tile's `highlightFrame`, so none of this moves a tile or resizes the panel.
/// The ring plus its inner stroke must stay within 5pt, the smallest `Appearance.edgeInsetsSize` (App Icons before
/// macOS 26), or it covers the picture.
struct TileHighlightStyle: Equatable {
    let ringWidth: CGFloat
    let ringAlpha: CGFloat
    let fillAlpha: CGFloat
    let innerStrokeWidth: CGFloat

    static let innerStrokeAlpha = CGFloat(0.35)
    static let greyAccentRingAlpha = CGFloat(0.6)

    /// Whether the accent has no hue to tell it from the panel, as Graphite: a mid grey that measured 1.5:1
    /// against the light panel. The ring then takes the text colour at `greyAccentRingAlpha`, which is dark on
    /// the light panel and light on the dark one.
    static func isGrey(red: CGFloat, green: CGFloat, blue: CGFloat) -> Bool {
        max(red, green, blue) - min(red, green, blue) < 0.08
    }

    static func of(isTitles: Bool, isSelected: Bool, increaseContrast: Bool) -> TileHighlightStyle {
        let contrast: CGFloat = increaseContrast ? 1 : 0
        if isSelected {
            return TileHighlightStyle(ringWidth: (isTitles ? 2 : 3) + contrast, ringAlpha: 1,
                fillAlpha: isTitles ? 0.08 : 0, innerStrokeWidth: increaseContrast ? 1 : 0)
        }
        return TileHighlightStyle(ringWidth: (isTitles ? 1 : 1.5) + contrast, ringAlpha: 0.7, fillAlpha: 0, innerStrokeWidth: 0)
    }
}
