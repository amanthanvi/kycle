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

/// How many pixels wide the switcher draws an app's icon at most, over every shortcut and every screen. An app keeps
/// one image for each: a single one large enough for both cost about 6MB per app, CoreAnimation's copy included.
struct AppIconPixels: Equatable {
    /// Beside a title, or alone in the App Icons style.
    private(set) var icon = 0
    /// In the place of a thumbnail. Zero when no shortcut shows thumbnails.
    private(set) var placeholder = 0
    /// What the images are converted to (`AppIconColors`). Nil leaves them in device RGB.
    var colorSpace: CGColorSpace?

    /// `thumbnail` is the space of a thumbnail, where a square icon is as wide as the shorter side.
    mutating func cover(icon points: CGFloat, thumbnail: CGSize?, scale: CGFloat) {
        icon = max(icon, Int((points * scale).rounded(.up)))
        guard let thumbnail else { return }
        placeholder = max(placeholder, Int((min(thumbnail.width, thumbnail.height).rounded(.up) * scale).rounded(.up)))
    }

    /// The width of an image an app holds. Nil for one in another color space, which is to be rendered again.
    func width(_ image: CGImage?) -> Int? {
        image?.colorSpace == (colorSpace ?? CGColorSpaceCreateDeviceRGB()) ? image?.width : nil
    }

    /// What is left to render for an app that holds images of these widths. Zero for one that is not needed.
    func missing(icon held: Int?, placeholder heldPlaceholder: Int?, drawsPlaceholder: Bool) -> AppIconPixels {
        let missing = AppIconPixels(icon: held == icon ? 0 : icon,
            placeholder: !drawsPlaceholder || heldPlaceholder == placeholder ? 0 : placeholder, colorSpace: colorSpace)
        return missing.icon == 0 && missing.placeholder == 0 ? AppIconPixels() : missing
    }
}

/// CoreAnimation redraws an image that is not in the display's color space, on the main thread, in the first commit that
/// shows it: about 1ms per app, for its small icon and the one as wide as a thumbnail (macOS 27.2, M5 Max). Converting
/// them ahead, off the main thread, leaves it nothing to redraw, and the display shows the same pixels.
enum AppIconColors {
    /// Nil when screens differ. An icon converted for one display is slightly off on another: up to 9 of 255 from P3 to
    /// sRGB, and more from a display that cannot show every sRGB color.
    static func shared(by screens: [CGColorSpace?]) -> CGColorSpace? {
        guard let first = screens.first, let space = first, screens.allSatisfy({ $0 == space }),
              context(1, space) != nil else { return nil }
        return space
    }

    static func context(_ pixels: Int, _ space: CGColorSpace) -> CGContext? {
        CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little).rawValue)
    }

    /// The finished icon is converted. Drawing its source straight in this space changed how icons look: 1% of channel
    /// values moved by more than 8 of 255, mostly in saturated colors.
    static func converted(_ icon: CGImage, to space: CGColorSpace) -> CGImage? {
        guard let context = context(icon.width, space) else { return nil }
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(icon, in: CGRect(x: 0, y: 0, width: icon.width, height: icon.width))
        return context.makeImage()
    }
}

/// The images of one app being rendered off the main thread. The size can change meanwhile, and change back.
struct AppIconRequest {
    private var pending = AppIconPixels()

    /// Whether to render `missing`. When nothing is missing, what is being rendered is for a size that no longer applies.
    mutating func start(_ missing: AppIconPixels) -> Bool {
        guard missing != pending else { return false }
        pending = missing
        return missing != AppIconPixels()
    }

    /// Whether the images rendered are still the ones to show.
    mutating func finish(_ rendered: AppIconPixels) -> Bool {
        guard rendered == pending else { return false }
        pending = AppIconPixels()
        return true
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
