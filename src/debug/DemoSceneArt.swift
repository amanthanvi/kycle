#if DEBUG
import Cocoa

/// The pictures of `DemoScene`: fictional app icons and window contents, drawn in code as plain geometry.
/// Text is drawn as bars, so no font, language or real wording can appear in a capture.
///
/// Thumbnails are drawn on `BackgroundWork.screenshotsQueue` (`BenchmarkFixture.capture`), so this file uses
/// Core Graphics only; the icons go through `NSImage` once, on main, at install.
enum DemoSceneArt {
    static func appIcons() -> [CGImage] {
        DemoScene.apps.compactMap { app in
            let image = NSImage(size: NSSize(width: 1024, height: 1024), flipped: true) { _ in
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                Icons.draw(app.icon, Pen(context))
                return true
            }
            return Application.appIconWithoutPadding(image)?.image
        }
    }

    /// The window's picture at `pixels`, in the window's own point space with the origin at the top left.
    static func thumbnail(_ index: Int, _ pixels: CGSize, _ colorSpace: CGColorSpace) -> CGImage? {
        guard DemoScene.windows.indices.contains(index),
              let context = CGContext(data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8,
                  bytesPerRow: 0, space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let window = DemoScene.windows[index]
        let size = CGSize(width: window.width, height: window.height)
        context.translateBy(x: 0, y: pixels.height)
        context.scaleBy(x: pixels.width / size.width, y: -pixels.height / size.height)
        let pen = Pen(context)
        pen.clip(CGRect(origin: .zero, size: size), 16)
        Pictures.draw(window.art, pen, size)
        return context.makeImage()
    }
}

// MARK: - drawing primitives

private struct Pen {
    let c: CGContext

    init(_ context: CGContext) {
        c = context
    }

    static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static func roundedPath(_ r: CGRect, _ radius: CGFloat) -> CGPath {
        let radius = max(0, min(radius, r.width / 2, r.height / 2))
        return CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    func clip(_ r: CGRect, _ radius: CGFloat) {
        c.addPath(Pen.roundedPath(r, radius))
        c.clip()
    }

    func fill(_ r: CGRect, _ hex: UInt32, _ alpha: CGFloat = 1) {
        c.setFillColor(Pen.color(hex, alpha))
        c.fill(r)
    }

    func round(_ r: CGRect, _ radius: CGFloat, _ hex: UInt32, _ alpha: CGFloat = 1) {
        c.setFillColor(Pen.color(hex, alpha))
        c.addPath(Pen.roundedPath(r, radius))
        c.fillPath()
    }

    func outline(_ r: CGRect, _ radius: CGFloat, _ hex: UInt32, _ width: CGFloat, _ alpha: CGFloat = 1) {
        c.setStrokeColor(Pen.color(hex, alpha))
        c.setLineWidth(width)
        c.addPath(Pen.roundedPath(r, radius))
        c.strokePath()
    }

    func oval(_ center: CGPoint, _ radius: CGFloat, _ hex: UInt32, _ alpha: CGFloat = 1) {
        c.setFillColor(Pen.color(hex, alpha))
        c.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    func ring(_ center: CGPoint, _ radius: CGFloat, _ hex: UInt32, _ width: CGFloat, _ alpha: CGFloat = 1) {
        c.setStrokeColor(Pen.color(hex, alpha))
        c.setLineWidth(width)
        c.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    func polyline(_ points: [CGPoint], _ hex: UInt32, _ width: CGFloat, _ alpha: CGFloat = 1) {
        c.setStrokeColor(Pen.color(hex, alpha))
        c.setLineWidth(width)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.addLines(between: points)
        c.strokePath()
    }

    func polygon(_ points: [CGPoint], _ hex: UInt32, _ alpha: CGFloat = 1) {
        c.setFillColor(Pen.color(hex, alpha))
        c.addLines(between: points)
        c.closePath()
        c.fillPath()
    }

    /// A vertical gradient through `stops`, evenly spaced, over `r`.
    func gradient(_ r: CGRect, _ stops: [UInt32], _ alpha: CGFloat = 1) {
        let colors = stops.map { Pen.color($0, alpha) } as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: nil) else { return }
        c.saveGState()
        c.clip(to: r)
        c.drawLinearGradient(gradient, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [])
        c.restoreGState()
    }

    /// A line of text, drawn as word-shaped bars filling about `width`.
    func words(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ hex: UInt32, _ alpha: CGFloat, _ seed: Int) {
        var random = Lcg(seed: UInt32(truncatingIfNeeded: seed &* 2654435761 &+ 17))
        var cursor = x
        while cursor < x + width - height * 2 {
            let word = min(CGFloat(2 + random.next(6)) * height * 0.9, x + width - cursor)
            round(CGRect(x: cursor, y: y, width: word, height: height), height / 2, hex, alpha)
            cursor += word + height * 0.7
        }
    }

    func trafficLights(_ y: CGFloat, _ x: CGFloat = 22) {
        [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated().forEach { i, hex in
            oval(CGPoint(x: x + CGFloat(i) * 20, y: y), 6.5, UInt32(hex))
        }
    }

    func check(_ center: CGPoint, _ size: CGFloat, _ hex: UInt32, _ width: CGFloat) {
        polyline([CGPoint(x: center.x - size * 0.45, y: center.y + size * 0.02), CGPoint(x: center.x - size * 0.12, y: center.y + size * 0.32),
                  CGPoint(x: center.x + size * 0.48, y: center.y - size * 0.34)], hex, width)
    }
}

/// Fixed palettes, so a scene looks the same in every capture.
private enum Ink {
    static let violet: UInt32 = 0x7C3AED
    static let teal: UInt32 = 0x1D9BB8
    static let coral: UInt32 = 0xF0644F
    static let green: UInt32 = 0x2EB872
    static let amber: UInt32 = 0xF2A33A
    static let blue: UInt32 = 0x3D7BEA
    static let pink: UInt32 = 0xE0559B
    static let darkText: UInt32 = 0x2A2B33
    static let greyText: UInt32 = 0x8A8D98
    static let lightText: UInt32 = 0xE6E7EC
}

// MARK: - icons

private enum Icons {
    static let body = CGRect(x: 100, y: 100, width: 824, height: 824)

    static func draw(_ icon: DemoScene.Icon, _ p: Pen) {
        p.c.saveGState()
        p.clip(body, 185)
        p.gradient(body, background(icon))
        glyph(icon, p)
        gloss(p)
        p.c.restoreGState()
        p.outline(body.insetBy(dx: 2, dy: 2), 183, 0x000000, 4, 0.14)
    }

    private static func background(_ icon: DemoScene.Icon) -> [UInt32] {
        switch icon {
            case .browser: return [0x4FD8C4, 0x1D8BB8]
            case .editor: return [0x6272F2, 0x2A2F8F]
            case .chat: return [0x72E290, 0x1F9E55]
            case .ledger: return [0xFFD462, 0xEE8E1A]
            case .gallery: return [0xFF9E8C, 0xC2407E]
            case .shell: return [0x434958, 0x14161C]
            case .planner: return [0x86CBFF, 0x2F6FE0]
            case .lists: return [0xFF9D7C, 0xE9474A]
        }
    }

    private static func gloss(_ p: Pen) {
        let colors = [Pen.color(0xFFFFFF, 0.22), Pen.color(0xFFFFFF, 0)] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: nil) else { return }
        p.c.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 520), options: [])
    }

    private static func glyph(_ icon: DemoScene.Icon, _ p: Pen) {
        switch icon {
            case .browser: planet(p)
            case .editor: brackets(p)
            case .chat: bubbles(p)
            case .ledger: grid(p)
            case .gallery: landscape(p)
            case .shell: prompt(p)
            case .planner: page(p)
            case .lists: ticks(p)
        }
    }

    private static func planet(_ p: Pen) {
        let center = CGPoint(x: 512, y: 530)
        ringHalf(p, center, back: true)
        p.oval(center, 168, 0xFFFFFF)
        ringHalf(p, center, back: false)
    }

    private static func ringHalf(_ p: Pen, _ center: CGPoint, back: Bool) {
        p.c.saveGState()
        p.c.translateBy(x: center.x, y: center.y)
        p.c.rotate(by: -0.42)
        p.c.clip(to: CGRect(x: -400, y: back ? -200 : 0, width: 800, height: 200))
        p.c.setStrokeColor(Pen.color(0xFFD84D, back ? 0.75 : 1))
        p.c.setLineWidth(46)
        p.c.strokeEllipse(in: CGRect(x: -305, y: -98, width: 610, height: 196))
        p.c.restoreGState()
    }

    private static func brackets(_ p: Pen) {
        p.polyline([CGPoint(x: 410, y: 360), CGPoint(x: 270, y: 512), CGPoint(x: 410, y: 664)], 0xFFFFFF, 66)
        p.polyline([CGPoint(x: 614, y: 360), CGPoint(x: 754, y: 512), CGPoint(x: 614, y: 664)], 0xFFFFFF, 66)
        p.polyline([CGPoint(x: 566, y: 330), CGPoint(x: 458, y: 694)], 0x7FE3FF, 54)
    }

    private static func bubbles(_ p: Pen) {
        p.round(CGRect(x: 380, y: 250, width: 420, height: 300), 120, 0xFFFFFF, 0.5)
        p.round(CGRect(x: 214, y: 380, width: 500, height: 340), 140, 0xFFFFFF)
        p.polygon([CGPoint(x: 290, y: 660), CGPoint(x: 250, y: 800), CGPoint(x: 410, y: 700)], 0xFFFFFF)
        [344, 464, 584].forEach { p.oval(CGPoint(x: CGFloat($0), y: 550), 36, 0x23A35A) }
    }

    private static func grid(_ p: Pen) {
        let card = CGRect(x: 244, y: 250, width: 536, height: 524)
        p.round(card, 64, 0xFFFFFF)
        p.c.saveGState()
        p.clip(card, 64)
        p.fill(CGRect(x: card.minX, y: card.minY, width: card.width, height: 128), 0x2C8A5E)
        p.c.restoreGState()
        [card.minX + 178, card.minX + 358].forEach { p.fill(CGRect(x: $0 - 7, y: card.minY + 128, width: 14, height: card.height - 128), 0xF2C46A) }
        [card.minY + 260, card.minY + 392].forEach { p.fill(CGRect(x: card.minX, y: $0 - 7, width: card.width, height: 14), 0xF2C46A) }
        p.round(CGRect(x: card.minX + 220, y: card.minY + 300, width: 110, height: 50), 25, 0x2C8A5E, 0.85)
        p.round(CGRect(x: card.minX + 400, y: card.minY + 430, width: 96, height: 50), 25, 0x2C8A5E, 0.85)
    }

    private static func landscape(_ p: Pen) {
        p.oval(CGPoint(x: 640, y: 370), 92, 0xFFF1C9)
        p.polygon([CGPoint(x: 60, y: 800), CGPoint(x: 390, y: 470), CGPoint(x: 690, y: 800)], 0xFFFFFF, 0.6)
        p.polygon([CGPoint(x: 300, y: 830), CGPoint(x: 630, y: 560), CGPoint(x: 980, y: 830), CGPoint(x: 980, y: 980),
                   CGPoint(x: 60, y: 980), CGPoint(x: 60, y: 830)], 0xFFFFFF, 0.92)
    }

    private static func prompt(_ p: Pen) {
        p.polyline([CGPoint(x: 290, y: 372), CGPoint(x: 440, y: 512), CGPoint(x: 290, y: 652)], 0x5AF78E, 66)
        p.round(CGRect(x: 500, y: 616, width: 240, height: 60), 30, 0xFFFFFF)
    }

    private static func page(_ p: Pen) {
        let card = CGRect(x: 236, y: 290, width: 552, height: 474)
        p.round(card, 72, 0xFFFFFF)
        p.c.saveGState()
        p.clip(card, 72)
        p.fill(CGRect(x: card.minX, y: card.minY, width: card.width, height: 132), 0xFF6B5B)
        p.c.restoreGState()
        [380, 644].forEach { p.round(CGRect(x: CGFloat($0) - 22, y: 236, width: 44, height: 116), 22, 0x1E3F8F) }
        for (row, y) in [512, 606, 700].enumerated() {
            for (column, x) in [380, 512, 644].enumerated() {
                p.oval(CGPoint(x: x, y: y - 8), 30, row == 1 && column == 2 ? 0xFF6B5B : 0xC9D6EA)
            }
        }
    }

    private static func ticks(_ p: Pen) {
        for (i, y) in [330, 512, 694].enumerated() {
            let center = CGPoint(x: 316, y: CGFloat(y))
            if i < 2 {
                p.oval(center, 62, 0xFFFFFF)
                p.check(center, 64, 0xEB5A4E, 20)
            } else {
                p.ring(center, 52, 0xFFFFFF, 18)
            }
            p.round(CGRect(x: 420, y: CGFloat(y) - 30, width: 340 - CGFloat(i) * 50, height: 60), 30, 0xFFFFFF, i < 2 ? 0.95 : 0.7)
        }
    }
}

// MARK: - window pictures

private enum Pictures {
    static func draw(_ art: DemoScene.Art, _ p: Pen, _ s: CGSize) {
        switch art {
            case .code: Code.draw(p, s, dark: true)
            case .readme: Code.draw(p, s, dark: false)
            case .wiki: Web.wiki(p, s)
            case .recipe: Web.recipe(p, s)
            case .chat: Chat.draw(p, s, dark: false)
            case .chatDark: Chat.draw(p, s, dark: true)
            case .spreadsheet: Sheet.draw(p, s)
            case .photo: Photo.portrait(p, s)
            case .album: Photo.album(p, s)
            case .terminal: Terminal.draw(p, s)
            case .calendar: Month.draw(p, s)
            case .notes: Notes.draw(p, s)
        }
    }

    static func toolbar(_ p: Pen, _ s: CGSize, _ hex: UInt32, _ height: CGFloat = 52) {
        p.fill(CGRect(x: 0, y: 0, width: s.width, height: height), hex)
        p.fill(CGRect(x: 0, y: height - 1, width: s.width, height: 1), 0x000000, 0.08)
        p.trafficLights(height / 2)
    }
}

private enum Code {
    static func draw(_ p: Pen, _ s: CGSize, dark: Bool) {
        let side: CGFloat = 230
        p.fill(CGRect(origin: .zero, size: s), dark ? 0x1E1F27 : 0xFFFFFF)
        Pictures.toolbar(p, s, dark ? 0x2A2C36 : 0xF3F3F6)
        p.fill(CGRect(x: 0, y: 52, width: side, height: s.height - 78), dark ? 0x23242D : 0xF6F6F9)
        tree(p, side, dark)
        p.fill(CGRect(x: side, y: 52, width: s.width - side, height: 36), dark ? 0x25262F : 0xF0F0F4)
        p.fill(CGRect(x: side, y: 52, width: 170, height: 36), dark ? 0x1E1F27 : 0xFFFFFF)
        p.words(side + 18, 66, 110, 8, dark ? Ink.lightText : Ink.darkText, 0.8, 3)
        if dark { lines(p, s, side) } else { markdown(p, s, side) }
        p.fill(CGRect(x: 0, y: s.height - 26, width: s.width, height: 26), dark ? 0x4C2AA8 : 0xEDEDF2)
        p.words(14, s.height - 17, 160, 7, dark ? 0xFFFFFF : Ink.greyText, 0.75, 9)
    }

    private static func tree(_ p: Pen, _ side: CGFloat, _ dark: Bool) {
        let depths = [0, 1, 1, 2, 2, 2, 1, 1, 2, 2, 0, 1, 1, 0, 1]
        for (i, depth) in depths.enumerated() {
            let y = 72 + CGFloat(i) * 26
            let x = 18 + CGFloat(depth) * 16
            if i == 4 { p.round(CGRect(x: 8, y: y - 6, width: side - 16, height: 22), 6, Ink.violet, dark ? 0.45 : 0.18) }
            p.round(CGRect(x: x, y: y, width: 10, height: 10), 2, depth == 2 ? Ink.blue : Ink.amber, 0.85)
            p.words(x + 18, y + 1, CGFloat(60 + (i * 37) % 80), 8, dark ? Ink.lightText : Ink.darkText, 0.55, i)
        }
    }

    private static func lines(_ p: Pen, _ s: CGSize, _ side: CGFloat) {
        let indents = [0, 0, 1, 1, 2, 2, 3, 2, 1, -1, 1, 2, 2, 2, 1, 0, -1, 0, 1, 1, 2, 3, 3, 2, 1, 0, -1, 0, 1, 2, 1, 0]
        let palette: [UInt32] = [0xFF7AB2, 0x6BDFFF, 0xFFA14F, 0xD9C97C, 0xE0E0E8, 0xE0E0E8, 0xA78BFA]
        var random = Lcg(seed: 42)
        var y: CGFloat = 108
        for (i, indent) in indents.enumerated() where y < s.height - 50 {
            p.round(CGRect(x: side + 16, y: y, width: i + 1 >= 10 ? 16 : 9, height: 8), 3, 0x6C7086, 0.6)
            if indent >= 0 { tokens(p, side + 64 + CGFloat(indent) * 28, y, &random, palette, comment: i % 11 == 6) }
            y += 22
        }
        p.fill(CGRect(x: side + 56, y: 108 + 22 * 6 - 6, width: s.width - side - 140, height: 22), 0xFFFFFF, 0.05)
        minimap(p, s)
    }

    private static func tokens(_ p: Pen, _ x: CGFloat, _ y: CGFloat, _ random: inout Lcg, _ palette: [UInt32], comment: Bool) {
        guard !comment else {
            p.round(CGRect(x: x, y: y, width: CGFloat(160 + random.next(200)), height: 8), 4, 0x7F8C98, 0.8)
            return
        }
        var cursor = x
        for _ in 0..<(2 + random.next(4)) {
            let width = CGFloat(18 + random.next(90))
            p.round(CGRect(x: cursor, y: y, width: width, height: 8), 4, palette[random.next(palette.count)], 0.9)
            cursor += width + 8
        }
    }

    private static func minimap(_ p: Pen, _ s: CGSize) {
        var random = Lcg(seed: 7)
        for i in 0..<60 {
            let y = 100 + CGFloat(i) * 6
            guard y < s.height - 40 else { return }
            p.fill(CGRect(x: s.width - 70 + CGFloat(random.next(12)), y: y, width: CGFloat(12 + random.next(40)), height: 3), 0xFFFFFF, 0.18)
        }
    }

    private static func markdown(_ p: Pen, _ s: CGSize, _ side: CGFloat) {
        let x = side + 48
        let width = min(640, s.width - side - 96)
        p.round(CGRect(x: x, y: 120, width: 240, height: 20), 6, Ink.darkText)
        p.fill(CGRect(x: x, y: 154, width: width, height: 1), 0x000000, 0.1)
        for i in 0..<3 { p.words(x, 172 + CGFloat(i) * 20, width - CGFloat(i == 2 ? 180 : 0), 8, Ink.greyText, 0.8, 20 + i) }
        p.round(CGRect(x: x, y: 250, width: 150, height: 14), 5, Ink.darkText, 0.9)
        for i in 0..<4 {
            let y = 280 + CGFloat(i) * 22
            p.oval(CGPoint(x: x + 6, y: y + 4), 3, Ink.darkText, 0.7)
            p.words(x + 18, y, CGFloat(220 + (i * 71) % 200), 8, Ink.greyText, 0.8, 40 + i)
        }
        p.round(CGRect(x: x, y: 380, width: width, height: 120), 10, 0xF3F2F8)
        for i in 0..<4 { p.words(x + 20, 400 + CGFloat(i) * 22, CGFloat(160 + (i * 53) % 220), 8, [Ink.violet, Ink.teal, Ink.pink, Ink.violet][i], 0.75, 60 + i) }
        for i in 0..<4 where 530 + CGFloat(i) * 20 < s.height - 50 { p.words(x, 530 + CGFloat(i) * 20, width - CGFloat(i == 3 ? 240 : 0), 8, Ink.greyText, 0.8, 80 + i) }
    }
}

private enum Web {
    static func chrome(_ p: Pen, _ s: CGSize) {
        p.fill(CGRect(origin: .zero, size: s), 0xFFFFFF)
        Pictures.toolbar(p, s, 0xF2F2F5)
        let pill = CGRect(x: s.width * 0.3, y: 12, width: s.width * 0.4, height: 28)
        p.round(pill, 14, 0xE3E3E9)
        p.oval(CGPoint(x: pill.minX + 18, y: pill.midY), 5, Ink.greyText, 0.7)
        p.words(pill.minX + 32, pill.midY - 4, pill.width * 0.45, 8, Ink.greyText, 0.7, 5)
        [s.width - 90, s.width - 60, s.width - 30].forEach { p.round(CGRect(x: $0 - 8, y: 18, width: 16, height: 16), 4, Ink.greyText, 0.35) }
    }

    static func wiki(_ p: Pen, _ s: CGSize) {
        chrome(p, s)
        p.fill(CGRect(x: 0, y: 52, width: s.width, height: 54), 0x1F5F8B)
        p.oval(CGPoint(x: 34, y: 79), 12, 0x7FE3D3)
        [70, 150, 220, 290].forEach { p.round(CGRect(x: CGFloat($0), y: 75, width: 52, height: 8), 4, 0xFFFFFF, 0.8) }
        p.fill(CGRect(x: 0, y: 106, width: 230, height: s.height - 106), 0xF6F7F9)
        for i in 0..<14 { p.words(26, 130 + CGFloat(i) * 28, CGFloat(90 + (i * 47) % 90), 8, i == 3 ? Ink.teal : Ink.greyText, 0.75, 100 + i) }
        let x: CGFloat = 280
        let width = s.width - x - 260
        p.words(x, 130, 160, 7, Ink.greyText, 0.6, 3)
        p.round(CGRect(x: x, y: 154, width: 360, height: 24), 7, Ink.darkText)
        p.words(x, 194, 280, 8, Ink.greyText, 0.7, 8)
        checklist(p, x, 232, width)
        p.round(CGRect(x: x, y: 232 + 9 * 36, width: width, height: 96), 10, 0xFFF5D6)
        p.round(CGRect(x: x, y: 232 + 9 * 36, width: 5, height: 96), 2, Ink.amber)
        for i in 0..<3 { p.words(x + 24, 232 + 9 * 36 + 22 + CGFloat(i) * 20, width - 80, 8, 0x7A5A1E, 0.7, 120 + i) }
        p.round(CGRect(x: s.width - 220, y: 130, width: 100, height: 10), 5, Ink.darkText, 0.7)
        for i in 0..<7 { p.words(s.width - 220, 156 + CGFloat(i) * 24, CGFloat(110 + (i * 29) % 70), 7, Ink.greyText, 0.6, 140 + i) }
    }

    private static func checklist(_ p: Pen, _ x: CGFloat, _ top: CGFloat, _ width: CGFloat) {
        let ticked = [true, true, true, false, true, false, false, false, false]
        for (i, done) in ticked.enumerated() {
            let y = top + CGFloat(i) * 36
            let box = CGRect(x: x, y: y, width: 18, height: 18)
            if done {
                p.round(box, 5, Ink.green)
                p.check(CGPoint(x: box.midX, y: box.midY), 12, 0xFFFFFF, 2.6)
            } else {
                p.outline(box.insetBy(dx: 0.75, dy: 0.75), 5, Ink.greyText, 1.5, 0.8)
            }
            p.words(x + 32, y + 5, CGFloat(240 + (i * 83) % 300), 8, done ? Ink.greyText : Ink.darkText, done ? 0.55 : 0.8, 160 + i)
        }
    }

    static func recipe(_ p: Pen, _ s: CGSize) {
        chrome(p, s)
        let hero = CGRect(x: 0, y: 52, width: s.width, height: s.height * 0.4)
        p.gradient(hero, [0xF8DDB0, 0xE7A46A])
        p.round(CGRect(x: hero.midX - 330, y: hero.maxY - 90, width: 660, height: 60), 20, 0x8A5A35)
        p.c.setFillColor(Pen.color(0xC77A3A))
        p.c.fillEllipse(in: CGRect(x: hero.midX - 230, y: hero.maxY - 250, width: 460, height: 210))
        p.c.setFillColor(Pen.color(0xE0A061))
        p.c.fillEllipse(in: CGRect(x: hero.midX - 200, y: hero.maxY - 240, width: 400, height: 120))
        [-110, -10, 90].forEach { p.polyline([CGPoint(x: hero.midX + CGFloat($0), y: hero.maxY - 220), CGPoint(x: hero.midX + CGFloat($0) + 50, y: hero.maxY - 160)], 0xF6D8A8, 10, 0.9) }
        var random = Lcg(seed: 11)
        for _ in 0..<40 { p.oval(CGPoint(x: CGFloat(random.next(Int(s.width))), y: hero.minY + CGFloat(random.next(Int(hero.height)))), 2.5, 0xFFFFFF, 0.6) }
        let x: CGFloat = 80
        let top = hero.maxY + 36
        p.round(CGRect(x: x, y: top, width: 380, height: 26), 8, Ink.darkText)
        [0, 1, 2].forEach { p.round(CGRect(x: x + CGFloat($0) * 104, y: top + 44, width: 92, height: 24), 12, [Ink.amber, Ink.green, Ink.coral][$0], 0.2) }
        for i in 0..<8 {
            let y = top + 100 + CGFloat(i) * 26
            guard y < s.height - 30 else { break }
            p.oval(CGPoint(x: x + 5, y: y + 4), 4, Ink.amber)
            p.words(x + 20, y, CGFloat(150 + (i * 41) % 120), 8, Ink.darkText, 0.75, 200 + i)
            p.oval(CGPoint(x: s.width * 0.45 + 12, y: y + 4), 11, Ink.coral, 0.9)
            p.words(s.width * 0.45 + 34, y, s.width * 0.45, 8, Ink.greyText, 0.75, 220 + i)
        }
    }
}

private enum Chat {
    static func draw(_ p: Pen, _ s: CGSize, dark: Bool) {
        let side: CGFloat = s.width < 800 ? 200 : 250
        let text = dark ? Ink.lightText : Ink.darkText
        p.fill(CGRect(origin: .zero, size: s), dark ? 0x1C1C20 : 0xFFFFFF)
        Pictures.toolbar(p, s, dark ? 0x26262B : 0xF6F6F8)
        p.fill(CGRect(x: 0, y: 52, width: side, height: s.height - 52), dark ? 0x222227 : 0xF3F3F6)
        channels(p, side, dark)
        p.words(side + 24, 72, 150, 10, text, 0.9, 1)
        p.fill(CGRect(x: side, y: 100, width: s.width - side, height: 1), 0x000000, dark ? 0.4 : 0.08)
        messages(p, s, side, dark)
        let composer = CGRect(x: side + 20, y: s.height - 66, width: s.width - side - 40, height: 44)
        p.round(composer, 12, dark ? 0x2A2A30 : 0xFFFFFF)
        p.outline(composer, 12, dark ? 0xFFFFFF : 0x000000, 1, dark ? 0.12 : 0.15)
        p.words(composer.minX + 16, composer.midY - 4, 140, 8, Ink.greyText, 0.6, 2)
    }

    private static func channels(_ p: Pen, _ side: CGFloat, _ dark: Bool) {
        for i in 0..<11 {
            let y = 76 + CGFloat(i) * 30
            if i == 2 { p.round(CGRect(x: 10, y: y - 8, width: side - 20, height: 26), 7, Ink.violet, dark ? 0.55 : 0.16) }
            if i == 0 || i == 6 {
                p.words(18, y, 70, 7, Ink.greyText, 0.7, 300 + i)
                continue
            }
            p.oval(CGPoint(x: 26, y: y + 5), 7, [Ink.teal, Ink.coral, Ink.amber, Ink.violet, Ink.green][i % 5], i > 6 ? 0.9 : 0.35)
            p.words(42, y + 1, CGFloat(70 + (i * 31) % 80), 8, dark ? Ink.lightText : Ink.darkText, i == 4 ? 0.9 : 0.6, 310 + i)
        }
    }

    private static func messages(_ p: Pen, _ s: CGSize, _ side: CGFloat, _ dark: Bool) {
        let lineCounts = [2, 1, 3, 0, 1, 2]
        let avatars = [Ink.coral, Ink.teal, Ink.violet, Ink.amber, Ink.green, Ink.blue]
        let width = s.width - side - 120
        var y: CGFloat = 124
        for (i, count) in lineCounts.enumerated() where y < s.height - 140 {
            p.round(CGRect(x: side + 22, y: y, width: 36, height: 36), 10, avatars[i])
            p.round(CGRect(x: side + 72, y: y + 2, width: CGFloat(70 + i * 9), height: 9), 4, dark ? Ink.lightText : Ink.darkText, 0.9)
            p.round(CGRect(x: side + 72 + CGFloat(80 + i * 9), y: y + 3, width: 34, height: 7), 3, Ink.greyText, 0.5)
            y += 22
            for line in 0..<count { p.words(side + 72, y + CGFloat(line) * 18, width * (line == count - 1 ? 0.6 : 1), 8, dark ? 0xB8BAC4 : 0x5A5D68, 0.8, 400 + i * 5 + line) }
            y += CGFloat(count) * 18
            if count == 0 { y = attachment(p, side + 72, y, min(320, width), dark) }
            if i == 2 { y = reactions(p, side + 72, y + 4, dark) }
            y += 18
        }
    }

    private static func attachment(_ p: Pen, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ dark: Bool) -> CGFloat {
        let card = CGRect(x: x, y: y + 2, width: width, height: width * 0.56)
        p.c.saveGState()
        p.clip(card, 10)
        p.gradient(card, [0x8EC9F5, 0xF7C59F])
        p.fill(CGRect(x: card.minX, y: card.minY + card.height * 0.62, width: card.width, height: card.height * 0.38), 0x2F7FB5)
        p.oval(CGPoint(x: card.minX + card.width * 0.7, y: card.minY + card.height * 0.45), card.height * 0.12, 0xFFF1C9)
        p.c.restoreGState()
        return card.maxY
    }

    private static func reactions(_ p: Pen, _ x: CGFloat, _ y: CGFloat, _ dark: Bool) -> CGFloat {
        [0, 1].forEach {
            let pill = CGRect(x: x + CGFloat($0) * 58, y: y, width: 50, height: 22)
            p.round(pill, 11, Ink.violet, dark ? 0.35 : 0.12)
            p.oval(CGPoint(x: pill.minX + 14, y: pill.midY), 6, $0 == 0 ? Ink.amber : Ink.coral)
            p.round(CGRect(x: pill.minX + 26, y: pill.midY - 3.5, width: 14, height: 7), 3, Ink.violet, 0.7)
        }
        return y + 22
    }
}

private enum Sheet {
    static func draw(_ p: Pen, _ s: CGSize) {
        p.fill(CGRect(origin: .zero, size: s), 0xFFFFFF)
        Pictures.toolbar(p, s, 0xF3F3F6)
        (0..<9).forEach { p.round(CGRect(x: 120 + CGFloat($0) * 34, y: 17, width: 20, height: 18), 4, Ink.greyText, 0.35) }
        p.fill(CGRect(x: 0, y: 52, width: s.width, height: 32), 0xFFFFFF)
        p.round(CGRect(x: 12, y: 60, width: 26, height: 16), 4, Ink.green, 0.25)
        p.words(54, 64, 260, 8, Ink.darkText, 0.6, 9)
        cells(p, s)
        chart(p, CGRect(x: s.width * 0.6, y: 150, width: s.width * 0.34, height: s.height * 0.42))
        p.fill(CGRect(x: 0, y: s.height - 30, width: s.width, height: 30), 0xF3F3F6)
        [0, 1, 2].forEach { p.round(CGRect(x: 16 + CGFloat($0) * 96, y: s.height - 25, width: 86, height: 20), 6, $0 == 0 ? 0xFFFFFF : 0xE6E6EA) }
    }

    private static func cells(_ p: Pen, _ s: CGSize) {
        let top: CGFloat = 84, rowHeight: CGFloat = 28, columnWidth: CGFloat = 118, header: CGFloat = 44
        p.fill(CGRect(x: 0, y: top, width: s.width, height: 24), 0xF1F2F4)
        p.fill(CGRect(x: 0, y: top, width: header, height: s.height - top - 30), 0xF1F2F4)
        let rows = Int((s.height - top - 54) / rowHeight)
        let columns = Int((s.width - header) / columnWidth) + 1
        for c in 0..<columns { p.round(CGRect(x: header + CGFloat(c) * columnWidth + columnWidth / 2 - 4, y: top + 8, width: 8, height: 8), 2, Ink.greyText, 0.6) }
        for r in 0..<rows {
            let y = top + 24 + CGFloat(r) * rowHeight
            if r == 0 { p.fill(CGRect(x: header, y: y, width: s.width, height: rowHeight), 0xE6F4EC) }
            if r == 9 { p.fill(CGRect(x: header, y: y, width: s.width, height: rowHeight), 0xFFF4DD) }
            p.fill(CGRect(x: 0, y: y + rowHeight - 1, width: s.width, height: 1), 0xE2E4E8)
            p.round(CGRect(x: 16, y: y + 10, width: r >= 9 ? 14 : 8, height: 8), 2, Ink.greyText, 0.6)
            for c in 0..<min(columns, 5) where r <= 10 && !(r == 8) { cell(p, header + CGFloat(c) * columnWidth, y, columnWidth, r, c) }
        }
        for c in 0...columns { p.fill(CGRect(x: header + CGFloat(c) * columnWidth, y: top, width: 1, height: s.height - top - 30), 0xE2E4E8) }
        p.outline(CGRect(x: header + columnWidth * 2, y: top + 24 + rowHeight * 3, width: columnWidth, height: rowHeight), 0, Ink.green, 2.5)
    }

    private static func cell(_ p: Pen, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ row: Int, _ column: Int) {
        let bold = row == 0 || row == 9
        let length = column == 0 ? CGFloat(50 + (row * 23) % 40) : CGFloat(28 + (row * 7 + column * 13) % 30)
        let x = column == 0 ? x + 10 : x + width - 10 - length
        p.round(CGRect(x: x, y: y + 10, width: length, height: 8), 3, bold ? 0x1E6B47 : Ink.darkText, bold ? 0.9 : 0.6)
    }

    private static func chart(_ p: Pen, _ r: CGRect) {
        p.round(r.offsetBy(dx: 0, dy: 3), 10, 0x000000, 0.06)
        p.round(r, 10, 0xFFFFFF)
        p.outline(r, 10, 0x000000, 1, 0.1)
        p.words(r.minX + 20, r.minY + 20, 140, 9, Ink.darkText, 0.8, 5)
        let heights: [CGFloat] = [0.45, 0.62, 0.38, 0.8, 0.7, 0.92]
        let base = r.maxY - 30
        let barWidth = (r.width - 60) / CGFloat(heights.count) * 0.6
        for (i, h) in heights.enumerated() {
            let x = r.minX + 30 + CGFloat(i) * (r.width - 60) / CGFloat(heights.count)
            let height = (r.height - 90) * h
            p.round(CGRect(x: x, y: base - height, width: barWidth, height: height), 4, i % 2 == 0 ? Ink.violet : Ink.teal, 0.85)
        }
        p.fill(CGRect(x: r.minX + 24, y: base, width: r.width - 48, height: 1.5), Ink.greyText, 0.5)
    }
}

private enum Photo {
    static func portrait(_ p: Pen, _ s: CGSize) {
        p.fill(CGRect(origin: .zero, size: s), 0x161618)
        Pictures.toolbar(p, s, 0x232326)
        let photo = CGRect(x: 0, y: 52, width: s.width, height: s.height - 52 - 92)
        lake(p, photo)
        filmstrip(p, s)
    }

    private static func lake(_ p: Pen, _ r: CGRect) {
        let horizon = r.minY + r.height * 0.56
        p.gradient(CGRect(x: r.minX, y: r.minY, width: r.width, height: horizon - r.minY), [0x2B3576, 0x8C5D9E, 0xF0A88A, 0xFCD2A0])
        p.oval(CGPoint(x: r.minX + r.width * 0.64, y: horizon - 70), 110, 0xFFE3B8, 0.25)
        p.oval(CGPoint(x: r.minX + r.width * 0.64, y: horizon - 70), 46, 0xFFF0D2, 0.95)
        p.polygon([CGPoint(x: r.minX, y: horizon), CGPoint(x: r.minX + r.width * 0.22, y: horizon - 150), CGPoint(x: r.minX + r.width * 0.4, y: horizon - 70),
                   CGPoint(x: r.minX + r.width * 0.58, y: horizon - 190), CGPoint(x: r.maxX, y: horizon - 40), CGPoint(x: r.maxX, y: horizon)], 0x6B5A9E, 0.85)
        p.polygon([CGPoint(x: r.minX, y: horizon), CGPoint(x: r.minX + r.width * 0.15, y: horizon - 60), CGPoint(x: r.minX + r.width * 0.5, y: horizon - 30),
                   CGPoint(x: r.minX + r.width * 0.8, y: horizon - 90), CGPoint(x: r.maxX, y: horizon - 20), CGPoint(x: r.maxX, y: horizon)], 0x433A72)
        p.gradient(CGRect(x: r.minX, y: horizon, width: r.width, height: r.maxY - horizon), [0xE09A88, 0x5A4A86, 0x1F2550])
        var random = Lcg(seed: 5)
        for i in 0..<18 {
            let y = horizon + 10 + CGFloat(i) * (r.maxY - horizon - 20) / 18
            let width = CGFloat(40 + random.next(160))
            p.round(CGRect(x: r.minX + r.width * 0.64 - width / 2 + CGFloat(random.next(40)) - 20, y: y, width: width, height: 3), 1.5, 0xFFE9C8, 0.35 - CGFloat(i) * 0.015)
        }
        [0.06, 0.16, 0.26].forEach { pine(p, CGPoint(x: r.minX + r.width * $0, y: r.maxY - 30), r.height * (0.5 - $0)) }
    }

    private static func pine(_ p: Pen, _ base: CGPoint, _ height: CGFloat) {
        for tier in 0..<4 {
            let top = base.y - height + CGFloat(tier) * height * 0.2
            let half = height * (0.12 + CGFloat(tier) * 0.05)
            p.polygon([CGPoint(x: base.x, y: top), CGPoint(x: base.x - half, y: top + height * 0.32), CGPoint(x: base.x + half, y: top + height * 0.32)], 0x14172E)
        }
        p.fill(CGRect(x: base.x - 4, y: base.y - height * 0.1, width: 8, height: height * 0.1), 0x14172E)
    }

    private static func filmstrip(_ p: Pen, _ s: CGSize) {
        let palettes: [[UInt32]] = [[0x2B3576, 0xF0A88A], [0x8EC9F5, 0x2F7FB5], [0xF7C59F, 0x3A6EA5], [0xBFE3F0, 0xE9D3A8],
                                    [0x5865A8, 0x1D2A55], [0xFAD6C8, 0x7D6B66], [0xC8E6C1, 0x4C8B5A]]
        let size: CGFloat = 60
        let total = CGFloat(palettes.count) * (size + 10) - 10
        for (i, colors) in palettes.enumerated() {
            let r = CGRect(x: (s.width - total) / 2 + CGFloat(i) * (size + 10), y: s.height - 76, width: size, height: size)
            p.c.saveGState()
            p.clip(r, 6)
            p.gradient(r, colors)
            p.c.restoreGState()
            if i == 0 { p.outline(r.insetBy(dx: -3, dy: -3), 8, 0xFFFFFF, 2.5) }
        }
    }

    static func album(_ p: Pen, _ s: CGSize) {
        let side: CGFloat = 210
        p.fill(CGRect(origin: .zero, size: s), 0xFFFFFF)
        Pictures.toolbar(p, s, 0xF5F5F7)
        p.fill(CGRect(x: 0, y: 52, width: side, height: s.height - 52), 0xEFEFF2)
        for i in 0..<10 {
            let y = 74 + CGFloat(i) * 28
            if i == 5 { p.round(CGRect(x: 10, y: y - 7, width: side - 20, height: 24), 6, Ink.pink, 0.18) }
            p.round(CGRect(x: 20, y: y, width: 12, height: 10), 3, Ink.pink, 0.6)
            p.words(42, y + 1, CGFloat(70 + (i * 29) % 70), 8, Ink.darkText, 0.6, 500 + i)
        }
        p.round(CGRect(x: side + 28, y: 76, width: 230, height: 22), 7, Ink.darkText)
        p.words(side + 28, 108, 120, 8, Ink.greyText, 0.7, 4)
        tiles(p, CGRect(x: side + 28, y: 136, width: s.width - side - 56, height: s.height - 136 - 24))
    }

    private static func tiles(_ p: Pen, _ r: CGRect) {
        let palettes: [[UInt32]] = [[0x8EC9F5, 0x2F7FB5], [0xF7C59F, 0x3A6EA5], [0xBFE3F0, 0xE9D3A8], [0x5865A8, 0x1D2A55],
                                    [0xFAD6C8, 0x7D6B66], [0xC8E6C1, 0x4C8B5A], [0xFFD9A0, 0xD9774B], [0x9AD0EC, 0xF1E3C6],
                                    [0x34407A, 0xE68C6E], [0xE4F1F7, 0x6FA8C9], [0xF6C1B0, 0x5C6FA8], [0xB7E0D2, 0x2E8A7A]]
        let columns = 4, gap: CGFloat = 8
        let width = (r.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let height = width * 0.72
        for (i, colors) in palettes.enumerated() {
            let tile = CGRect(x: r.minX + CGFloat(i % columns) * (width + gap), y: r.minY + CGFloat(i / columns) * (height + gap), width: width, height: height)
            guard tile.minY < r.maxY else { return }
            p.c.saveGState()
            p.clip(tile, 6)
            p.gradient(tile, [colors[0], colors[0], colors[1]])
            p.fill(CGRect(x: tile.minX, y: tile.minY + height * (0.55 + CGFloat(i % 3) * 0.06), width: width, height: height), colors[1])
            if i % 4 != 1 { p.oval(CGPoint(x: tile.minX + width * (0.25 + CGFloat(i % 5) * 0.12), y: tile.minY + height * 0.32), height * 0.09, 0xFFF4D6, 0.9) }
            p.c.restoreGState()
        }
    }
}

private enum Terminal {
    static func draw(_ p: Pen, _ s: CGSize) {
        p.fill(CGRect(origin: .zero, size: s), 0x15161B)
        Pictures.toolbar(p, s, 0x24262C, 40)
        p.round(CGRect(x: s.width / 2 - 90, y: 16, width: 180, height: 8), 4, 0xFFFFFF, 0.35)
        let lines: [Line] = [.prompt(120), .output(260), .output(210), .output(300), .success(180), .blank, .prompt(90), .progress,
                             .output(240), .output(160), .success(220), .blank, .prompt(150), .output(330), .output(280), .output(190),
                             .success(140), .blank, .cursor]
        for (i, line) in lines.enumerated() {
            let y = 58 + CGFloat(i) * 20
            guard y < s.height - 20 else { return }
            draw(line, p, y, i)
        }
    }

    private enum Line {
        case prompt(CGFloat), output(CGFloat), success(CGFloat), progress, blank, cursor
    }

    private static func draw(_ line: Line, _ p: Pen, _ y: CGFloat, _ i: Int) {
        switch line {
            case .prompt(let command):
                promptHead(p, y)
                p.words(214, y, command, 8, 0xF0F0F0, 0.9, 600 + i)
            case .output(let width): p.words(20, y, width, 8, 0xA9ADB8, 0.7, 620 + i)
            case .success(let width):
                p.round(CGRect(x: 20, y: y, width: 10, height: 8), 3, 0x5AF78E)
                p.words(40, y, width, 8, 0x5AF78E, 0.85, 640 + i)
            case .progress:
                p.round(CGRect(x: 20, y: y, width: 300, height: 8), 4, 0xFFFFFF, 0.12)
                p.round(CGRect(x: 20, y: y, width: 210, height: 8), 4, 0x57C7FF, 0.9)
                p.round(CGRect(x: 334, y: y, width: 34, height: 8), 4, 0xA9ADB8, 0.7)
            case .blank: break
            case .cursor:
                promptHead(p, y)
                p.fill(CGRect(x: 214, y: y - 4, width: 9, height: 17), 0xE6E6E6)
        }
    }

    private static func promptHead(_ p: Pen, _ y: CGFloat) {
        p.round(CGRect(x: 20, y: y, width: 14, height: 8), 4, 0x5AF78E)
        p.round(CGRect(x: 42, y: y, width: 70, height: 8), 4, 0x57C7FF)
        p.round(CGRect(x: 120, y: y, width: 84, height: 8), 4, 0xFF6AC1, 0.9)
    }
}

private enum Month {
    static func draw(_ p: Pen, _ s: CGSize) {
        let side: CGFloat = 220
        p.fill(CGRect(origin: .zero, size: s), 0xFFFFFF)
        Pictures.toolbar(p, s, 0xF6F6F8)
        let segment = CGRect(x: s.width / 2 - 130, y: 13, width: 260, height: 26)
        p.round(segment, 8, 0xE4E4E9)
        p.round(CGRect(x: segment.minX + 130, y: segment.minY + 2, width: 63, height: 22), 6, 0xFFFFFF)
        p.fill(CGRect(x: 0, y: 52, width: side, height: s.height - 52), 0xF5F5F7)
        miniMonth(p, CGPoint(x: 24, y: 76))
        for i in 0..<5 {
            let y = 280 + CGFloat(i) * 28
            p.round(CGRect(x: 24, y: y, width: 14, height: 14), 4, [Ink.violet, Ink.teal, Ink.coral, Ink.amber, Ink.blue][i])
            p.words(48, y + 3, CGFloat(70 + (i * 27) % 60), 8, Ink.darkText, 0.6, 700 + i)
        }
        p.round(CGRect(x: side + 24, y: 70, width: 150, height: 22), 7, Ink.darkText)
        month(p, CGRect(x: side, y: 112, width: s.width - side, height: s.height - 112))
    }

    private static func miniMonth(_ p: Pen, _ origin: CGPoint) {
        p.words(origin.x, origin.y, 90, 8, Ink.darkText, 0.8, 1)
        for row in 0..<6 {
            for column in 0..<7 {
                let center = CGPoint(x: origin.x + 8 + CGFloat(column) * 25, y: origin.y + 34 + CGFloat(row) * 24)
                if row == 2 && column == 3 { p.oval(center, 10, Ink.violet) }
                p.oval(center, 2.5, row == 2 && column == 3 ? 0xFFFFFF : Ink.greyText, 0.8)
            }
        }
    }

    private static func month(_ p: Pen, _ r: CGRect) {
        let columns = 7, rows = 5
        let width = r.width / CGFloat(columns), header: CGFloat = 26
        let height = (r.height - header) / CGFloat(rows)
        for c in 0..<columns { p.round(CGRect(x: r.minX + CGFloat(c) * width + width / 2 - 12, y: r.minY + 8, width: 24, height: 8), 4, Ink.greyText, 0.7) }
        for row in 0...rows { p.fill(CGRect(x: r.minX, y: r.minY + header + CGFloat(row) * height, width: r.width, height: 1), 0xE5E5EA) }
        for c in 0...columns { p.fill(CGRect(x: r.minX + CGFloat(c) * width, y: r.minY + header, width: 1, height: r.height), 0xE5E5EA) }
        for row in 0..<rows {
            for c in 0..<columns {
                let cell = CGRect(x: r.minX + CGFloat(c) * width, y: r.minY + header + CGFloat(row) * height, width: width, height: height)
                if c >= 5 { p.fill(cell.insetBy(dx: 0.5, dy: 0.5), 0xFAFAFC) }
                let today = row == 2 && c == 3
                if today { p.oval(CGPoint(x: cell.maxX - 18, y: cell.minY + 16), 12, Ink.violet) }
                p.round(CGRect(x: cell.maxX - 24, y: cell.minY + 12, width: 12, height: 8), 3, today ? 0xFFFFFF : Ink.darkText, 0.7)
                events(p, cell, row * columns + c)
            }
        }
    }

    private static func events(_ p: Pen, _ cell: CGRect, _ day: Int) {
        let colors = [Ink.violet, Ink.teal, Ink.coral, Ink.amber, Ink.blue, Ink.green]
        let count = [1, 0, 2, 1, 0, 0, 1, 2, 1, 0, 3, 1, 0, 0, 1, 1, 2, 1, 2, 0, 0, 2, 0, 1, 3, 1, 0, 0, 1, 2, 0, 1, 1, 0, 0][day % 35]
        for i in 0..<count {
            let pill = CGRect(x: cell.minX + 6, y: cell.minY + 32 + CGFloat(i) * 22, width: cell.width - 12, height: 18)
            guard pill.maxY < cell.maxY - 4 else { return }
            let color = colors[(day + i * 2) % colors.count]
            p.round(pill, 5, color, 0.18)
            p.round(CGRect(x: pill.minX, y: pill.minY, width: 4, height: pill.height), 2, color)
            p.round(CGRect(x: pill.minX + 10, y: pill.midY - 3.5, width: min(pill.width - 20, CGFloat(30 + (day * 13 + i * 17) % 50)), height: 7), 3, color, 0.85)
        }
    }
}

private enum Notes {
    static func draw(_ p: Pen, _ s: CGSize) {
        let list: CGFloat = 260
        p.fill(CGRect(origin: .zero, size: s), 0xFFFFFF)
        Pictures.toolbar(p, s, 0xF7F7F8)
        p.fill(CGRect(x: 0, y: 52, width: list, height: s.height - 52), 0xF7F7F8)
        p.fill(CGRect(x: list, y: 52, width: 1, height: s.height - 52), 0x000000, 0.08)
        for i in 0..<9 {
            let y = 64 + CGFloat(i) * 74
            guard y < s.height - 60 else { break }
            if i == 1 { p.round(CGRect(x: 10, y: y, width: list - 20, height: 66), 8, Ink.coral, 0.2) }
            p.words(24, y + 14, CGFloat(110 + (i * 37) % 80), 9, Ink.darkText, 0.85, 800 + i)
            p.words(24, y + 32, list - 70, 7, Ink.greyText, 0.6, 820 + i)
            p.round(CGRect(x: 24, y: y + 48, width: 44, height: 6), 3, Ink.greyText, 0.45)
        }
        editor(p, s, list)
    }

    private static func editor(_ p: Pen, _ s: CGSize, _ list: CGFloat) {
        let x = list + 40
        p.round(CGRect(x: (list + s.width) / 2 - 50, y: 70, width: 100, height: 7), 3, Ink.greyText, 0.5)
        p.round(CGRect(x: x, y: 104, width: 170, height: 22), 7, Ink.darkText)
        let ticked = [true, true, true, true, false, false, true, false, false, false]
        for (i, done) in ticked.enumerated() {
            let y = 160 + CGFloat(i) * 40
            guard y < s.height - 40 else { return }
            let center = CGPoint(x: x + 11, y: y + 4)
            if done {
                p.oval(center, 11, Ink.coral)
                p.check(center, 12, 0xFFFFFF, 2.4)
            } else {
                p.ring(center, 10, Ink.greyText, 1.5, 0.8)
            }
            let width = CGFloat(140 + (i * 67) % 180)
            p.words(x + 34, y, width, 8, done ? Ink.greyText : Ink.darkText, done ? 0.5 : 0.85, 840 + i)
        }
    }
}
#endif
