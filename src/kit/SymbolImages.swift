import Cocoa

/// The SF Symbols the app draws. Raw values are system symbol names, drawn by macOS at runtime through
/// `NSImage(systemSymbolName:)`: Apple's licence lets apps show SF Symbols that way but forbids shipping
/// the SF fonts or the glyphs, so the bundle contains neither. Every name must exist on macOS 12, the
/// deployment target (`testEverySymbolExistsOnMacOS12`). The moon phases are drawn by `MoonPhase`.
enum Symbols: String, CaseIterable {
    // Switcher status icons
    case circledPlusSign = "plus.circle"
    case circledMinusSign = "minus.circle"
    case circledSlashSign = "slash.circle"
    case circledAsterisk = "asterisk.circle"
    case filledCircledAsterisk = "asterisk.circle.fill"
    case circledInfo = "info.circle"
    // Preferences sidebar tab icons
    case paintpalette = "paintpalette"
    case command = "command"
    case gearshape = "gearshape"
    case handRaised = "hand.raised"
    // Inline button icons
    case link = "link"
    case arrowTriangleBranch = "arrow.triangle.branch"
    // Permissions window
    case warningTriangle = "exclamationmark.triangle.fill"
    // Feedback window icons
    case ladybug = "ladybug"
    case lightbulb = "lightbulb"
    // Segmented-control / button icons
    case plus = "plus"
    case minus = "minus"
    case minusCircleFill = "minus.circle.fill"
    // ShortcutStylePreference
    case cursorarrowRays = "cursorarrow.rays"
    case pauseRectangle = "pause.rectangle"
    case magnifyingglass = "magnifyingglass"
    // AppearanceSizePreference; drawn by `MoonPhase`, so their raw values name no system symbol
    case moonWaningGibbous
    case moonLastQuarter
    case moonWaningCrescent
    case sparkles = "sparkles"
    // AppearanceThemePreference
    case sunMax = "sun.max"
    case moonFill = "moon.fill"
    case laptopcomputer = "laptopcomputer"

    /// The symbol at `pointSize`, as a template image.
    func image(pointSize: CGFloat) -> NSImage {
        guard let phase = MoonPhase(self) else { return SystemSymbol.image(rawValue, pointSize: pointSize) }
        return phase.image(pointSize: pointSize)
    }
}

enum SystemSymbol {
    /// The template image of the system symbol `name`. At regular weight and `pointSize` it is the glyph a
    /// font of that size would draw, so it matches text set at that size.
    static func image(_ name: String, pointSize: CGFloat) -> NSImage {
        var configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        // From macOS 13 a symbol draws in its preferred rendering mode, and for some (`laptopcomputer`) that
        // paints a secondary layer at partial opacity. Monochrome is one solid shape, as on macOS 12.
        if #available(macOS 13.0, *) {
            configuration = configuration.applying(.preferringMonochrome())
        }
        // nil for a name the running macOS lacks: draw nothing rather than crash
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
            ?? NSImage(size: NSSize(width: pointSize, height: pointSize))
    }
}

/// The Appearance › Size icons: a ring whose left part is filled, from a crescent to a gibbous moon. The
/// system's `moonphase.*` symbols don't fit: they need macOS 13, and even in monochrome they swap which
/// part is filled between the light and dark appearances (measured on macOS 27: `moonphase.waning.gibbous`
/// fills a crescent in light and a gibbous in dark), so a setting would change icon with the theme.
enum MoonPhase {
    case waningGibbous
    case lastQuarter
    case waningCrescent

    /// Outer diameter and ring width, in points per point of font size: the proportions of a circled
    /// symbol at regular weight, so the moons match the symbols beside them.
    private static let diameter = CGFloat(0.996)
    private static let ringWidth = CGFloat(0.085)
    /// How far the boundary of the filled part reaches right of the vertical diameter, as a fraction of the
    /// ring's inner radius; negative reaches left.
    private var terminatorReach: CGFloat {
        switch self {
            case .waningGibbous: return 0.41
            case .lastQuarter: return 0
            case .waningCrescent: return -0.41
        }
    }

    init?(_ symbol: Symbols) {
        switch symbol {
            case .moonWaningGibbous: self = .waningGibbous
            case .moonLastQuarter: self = .lastQuarter
            case .moonWaningCrescent: self = .waningCrescent
            default: return nil
        }
    }

    func image(pointSize: CGFloat) -> NSImage {
        let side = Self.diameter * pointSize
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: rect, ringWidth: Self.ringWidth * pointSize, context)
            return true
        }
        image.isTemplate = true
        return image
    }

    private func draw(in rect: NSRect, ringWidth: CGFloat, _ context: CGContext) {
        context.setStrokeColor(.black)
        context.setFillColor(.black)
        context.setLineWidth(ringWidth)
        context.strokeEllipse(in: rect.insetBy(dx: ringWidth / 2, dy: ringWidth / 2))
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let innerRadius = rect.width / 2 - ringWidth
        // reaching into the ring leaves no anti-aliased seam between the ring and the filled part
        let fillRadius = rect.width / 2 - ringWidth / 2
        let filled = CGMutablePath()
        filled.addArc(center: center, radius: fillRadius, startAngle: .pi / 2, endAngle: 3 * .pi / 2, clockwise: false)
        if terminatorReach != 0 {
            let terminator = CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: terminatorReach * innerRadius, y: fillRadius)
            filled.addArc(center: .zero, radius: 1, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false, transform: terminator)
        }
        filled.closeSubpath()
        context.addPath(filled)
        context.fillPath()
    }
}

extension NSImage {
    /// `symbol` at `pointSize`, as a template image cropped to the glyph's ink. A symbol image's own bounds
    /// pad the glyph unevenly (measured on `plus` at 12pt: 1.5pt left, 2pt right), so containers that centre
    /// their image (`NSSegmentedControl`, `NSButton`) would draw the glyph off-centre. Tint at the call site
    /// via `NSImageView.contentTintColor` or by drawing into a tinted container.
    ///
    /// `rotated180` turns the glyph upside down around the image centre — used e.g. for the override
    /// indicator, where `arrow.triangle.branch` reads better pointing downward ("this value branches to
    /// other shortcuts").
    ///
    /// `margin` adds transparent room on every side, keeping the glyph centred.
    static func fromSymbol(_ symbol: Symbols, pointSize: CGFloat, rotated180: Bool = false, margin: CGFloat = 0) -> NSImage {
        let glyph = symbol.image(pointSize: pointSize)
        let ink = glyph.inkBounds()
        let size = NSSize(width: ceil(ink.width + 2 * margin), height: ceil(ink.height + 2 * margin))
        let origin = NSPoint(x: Self.retinaAligned((size.width - ink.width) / 2 - ink.minX),
            y: Self.retinaAligned((size.height - ink.height) / 2 - ink.minY))
        let image = NSImage(size: size, flipped: false) { _ in
            if rotated180, let context = NSGraphicsContext.current?.cgContext {
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.rotate(by: .pi)
                context.translateBy(x: -size.width / 2, y: -size.height / 2)
            }
            glyph.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The bounds, in points, of the pixels this image paints at `scale`. The system fits a symbol's glyph to
    /// the pixel grid of each scale, so these differ slightly between 1x and 2x: measured at 2x, the 1x
    /// rendering can spill up to a pixel past them, which `fromSymbol`'s `margin` leaves room for.
    func inkBounds(scale: CGFloat = 2) -> NSRect {
        let bounds = NSRect(origin: .zero, size: size)
        guard let context = CGContext.rgba(size, scale: scale) else { return bounds }
        context.drawAppKit { draw(in: bounds) }
        return context.inkBounds(scale: scale) ?? bounds
    }

    /// Snaps an offset to the 2x pixel grid, where the system fitted the glyph when `inkBounds` measured it.
    private static func retinaAligned(_ offset: CGFloat) -> CGFloat {
        (offset * 2).rounded() / 2
    }
}

/// A symbol standing in for a character of text `fontHeight` tall: the switcher's status icons and the
/// Settings info buttons. Its cell is as wide as a circled symbol and as tall as a line with a 0.85 line
/// height multiple.
struct InlineSymbolLayout: Equatable {
    /// Width of a circled symbol's cell, in points per point of `pointSize`: the glyph plus equal space on
    /// either side.
    static let advance = CGFloat(1.1709)
    private static var cache = [CGFloat: InlineSymbolLayout]()

    let pointSize: CGFloat
    let cellSize: NSSize
    /// The glyph's baseline sits this far above the cell's bottom edge.
    let baselineFromBottom = CGFloat(3)
    /// From the baseline up to the glyph's centre. Symbols centre on the cap height of the text they sit in,
    /// as SF Symbols do beside text.
    let glyphMidAboveBaseline: CGFloat

    init(fontHeight: CGFloat) {
        pointSize = (fontHeight * 0.85).rounded()
        cellSize = NSSize(width: pointSize * Self.advance, height: fontHeight * 0.85)
        glyphMidAboveBaseline = NSFont.systemFont(ofSize: pointSize).capHeight / 2
    }

    static func cached(fontHeight: CGFloat) -> InlineSymbolLayout {
        if let layout = cache[fontHeight] { return layout }
        let layout = InlineSymbolLayout(fontHeight: fontHeight)
        cache[fontHeight] = layout
        return layout
    }
}

/// Pre-rendered, tinted bitmaps of inline symbols. The switcher redraws every visible tile's status icons on
/// each summon: drawing one from the cache took 2.4µs, drawing the symbol image itself 7µs, and rendering a
/// new bitmap 200µs (macOS 27, 2x). The first symbol lookup in a process loads the system's symbol catalog, 35ms,
/// which `warm` lets launch pay instead of a summon. Entries are never evicted: they are keyed by what can
/// vary (a few dozen names, three sizes, a light and a dark colour, 1x and 2x), a few hundred small bitmaps
/// at most.
enum InlineSymbolCache {
    private struct Key: Hashable {
        // periphery:ignore - read by the synthesized Hashable
        let name: String
        // periphery:ignore - read by the synthesized Hashable
        let pointSize: CGFloat
        // periphery:ignore - read by the synthesized Hashable
        let tint: Tint
        // periphery:ignore - read by the synthesized Hashable
        let scale: CGFloat
    }

    private struct Entry {
        let image: CGImage
        let size: NSSize
        /// Centre of the painted pixels, from the image's bottom-left corner.
        let inkMid: NSPoint
    }

    /// A colour resolved once for a run of draws, in device RGB. Dynamic colours resolve against the drawing
    /// appearance, so a tint made while drawing tells light from dark. Resolving costs 2µs, where the colour's
    /// `description` took 24µs (macOS 27).
    struct Tint: Hashable {
        // periphery:ignore - read by the synthesized Hashable
        let red: CGFloat
        // periphery:ignore - read by the synthesized Hashable
        let green: CGFloat
        // periphery:ignore - read by the synthesized Hashable
        let blue: CGFloat
        // periphery:ignore - read by the synthesized Hashable
        let alpha: CGFloat

        init(_ color: NSColor) {
            let resolved = color.usingColorSpace(.deviceRGB) ?? .black
            (red, green, blue, alpha) = (resolved.redComponent, resolved.greenComponent, resolved.blueComponent, resolved.alphaComponent)
        }

        var color: NSColor { NSColor(deviceRed: red, green: green, blue: blue, alpha: alpha) }
    }

    private static var entries = [Key: Entry]()

    static func warm(_ names: [String], layout: InlineSymbolLayout, tint: Tint, scale: CGFloat) {
        names.forEach { _ = entry($0, layout.pointSize, tint, scale) }
    }

    /// Draws the symbol `name` centred in the cell whose corner is `cellOrigin`: its top-left in a flipped
    /// context, its bottom-left otherwise.
    static func draw(_ name: String, layout: InlineSymbolLayout, tint: Tint, cellOrigin: NSPoint, in context: NSGraphicsContext) {
        let cg = context.cgContext
        let scale = deviceScale(cg)
        guard let entry = entry(name, layout.pointSize, tint, scale) else { return }
        let flipped = context.isFlipped
        let baseline = flipped ? cellOrigin.y + layout.cellSize.height - layout.baselineFromBottom : cellOrigin.y + layout.baselineFromBottom
        let midX = cellOrigin.x + layout.cellSize.width / 2
        let midY = baselineOnPixel(baseline, flipped: flipped, cg) + (flipped ? -layout.glyphMidAboveBaseline : layout.glyphMidAboveBaseline)
        let imageY = flipped ? midY - (entry.size.height - entry.inkMid.y) : midY - entry.inkMid.y
        let rect = NSRect(origin: pixelAligned(NSPoint(x: midX - entry.inkMid.x, y: imageY), cg), size: entry.size)
        guard flipped else { cg.draw(entry.image, in: rect); return }
        cg.saveGState()
        cg.translateBy(x: 0, y: rect.minY + rect.maxY)
        cg.scaleBy(x: 1, y: -1)
        cg.draw(entry.image, in: rect)
        cg.restoreGState()
    }

    private static func entry(_ name: String, _ pointSize: CGFloat, _ tint: Tint, _ scale: CGFloat) -> Entry? {
        let key = Key(name: name, pointSize: pointSize, tint: tint, scale: scale)
        if let entry = entries[key] { return entry }
        guard let entry = render(name, pointSize, tint.color, scale) else { return nil }
        entries[key] = entry
        return entry
    }

    private static func render(_ name: String, _ pointSize: CGFloat, _ color: NSColor, _ scale: CGFloat) -> Entry? {
        let symbol = SystemSymbol.image(name, pointSize: pointSize)
        guard let context = CGContext.rgba(symbol.size, scale: scale) else { return nil }
        let bounds = NSRect(origin: .zero, size: symbol.size)
        context.drawAppKit {
            symbol.draw(in: bounds)
            color.set()
            bounds.fill(using: .sourceIn)
        }
        guard let image = context.makeImage() else { return nil }
        let size = NSSize(width: CGFloat(context.width) / scale, height: CGFloat(context.height) / scale)
        let ink = context.inkBounds(scale: scale) ?? NSRect(origin: .zero, size: size)
        return Entry(image: image, size: size, inkMid: NSPoint(x: ink.midX, y: ink.midY))
    }

    private static func deviceScale(_ context: CGContext) -> CGFloat {
        let transform = context.userSpaceToDeviceSpaceTransform
        return max(1, hypot(transform.a, transform.b).rounded())
    }

    /// Text drawing puts a line's baseline on a device pixel, moving it down to the next one (measured on
    /// macOS 27); a symbol standing in for a character sits on the same baseline. Device space points down
    /// in bitmap contexts and up in others, so the direction comes from the context.
    private static func baselineOnPixel(_ y: CGFloat, flipped: Bool, _ context: CGContext) -> CGFloat {
        let device = context.convertToDeviceSpace(CGPoint(x: 0, y: y))
        let below = context.convertToDeviceSpace(CGPoint(x: 0, y: flipped ? y + 1 : y - 1))
        let snapped = below.y > device.y ? device.y.rounded(.up) : device.y.rounded(.down)
        return context.convertToUserSpace(CGPoint(x: device.x, y: snapped)).y
    }

    /// The system fitted the glyph to the pixel grid of the cached bitmap; landing that bitmap between device
    /// pixels would blur it.
    private static func pixelAligned(_ point: NSPoint, _ context: CGContext) -> NSPoint {
        let device = context.convertToDeviceSpace(point)
        return context.convertToUserSpace(CGPoint(x: device.x.rounded(), y: device.y.rounded()))
    }
}

private extension CGContext {
    /// A transparent RGBA bitmap holding `size` points at `scale`, with its user space in points.
    static func rgba(_ size: NSSize, scale: CGFloat) -> CGContext? {
        let width = Int((size.width * scale).rounded(.up))
        let height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        return context
    }

    func drawAppKit(_ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: self, flipped: false)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Bounds of the non-transparent pixels of an `rgba` bitmap, in points from its bottom-left corner.
    func inkBounds(scale: CGFloat) -> NSRect? {
        guard let data = data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var minX = width, maxX = -1, minRow = height, maxRow = -1
        for row in 0..<height {
            for x in 0..<width where data[row * bytesPerRow + x * 4 + 3] > 0 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minRow = min(minRow, row)
                maxRow = max(maxRow, row)
            }
        }
        guard maxX >= 0 else { return nil }
        // the bitmap's first row is the top of user space
        return NSRect(x: CGFloat(minX) / scale, y: CGFloat(height - 1 - maxRow) / scale,
            width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxRow - minRow + 1) / scale)
    }
}
