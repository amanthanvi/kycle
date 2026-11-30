import AppKit

// usage: backdrop show <dusk|dark> <top|normal> <seconds>   a plain window over the whole screen, menu bar and
//                                                            Dock included, that closes itself after <seconds>
//        backdrop png <dusk|dark> <width> <height> <out.png> the same picture, rendered to a file
// `top` sits just under the switcher panel (.popUpMenu); `normal` sits with ordinary windows, so Settings can
// come in front of it while everything else on the Mac stays behind it.
// Dusk: the violet of the app icon (#A35CF6 to #6E25D6) at night, with a soft glow; dark: a neutral graphite.
func paint(_ style: String, _ c: CGContext, _ size: CGSize) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }
    func linear(_ stops: [UInt32]) {
        let g = CGGradient(colorsSpace: space, colors: stops.map { color($0) } as CFArray, locations: nil)!
        c.drawLinearGradient(g, start: CGPoint(x: size.width / 2, y: size.height), end: CGPoint(x: size.width / 2, y: 0), options: [])
    }
    func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ hex: UInt32, _ a: CGFloat) {
        let g = CGGradient(colorsSpace: space, colors: [color(hex, a), color(hex, 0)] as CFArray, locations: nil)!
        let center = CGPoint(x: size.width * x, y: size.height * (1 - y))
        c.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: max(size.width, size.height) * r, options: [])
    }
    if style == "dusk" {
        linear([0x140A33, 0x24124F, 0x3A1A78, 0x5A2AA6])
        glow(0.62, 0.38, 0.55, 0xB892F2, 0.42)
        glow(0.2, 0.85, 0.5, 0x6E25D6, 0.45)
        glow(0.85, 0.05, 0.35, 0x2B1A5E, 0.6)
    } else {
        linear([0x0F0F12, 0x17171B, 0x1E1E23])
        glow(0.5, 0.42, 0.6, 0x34343C, 0.55)
    }
}

final class Backdrop: NSView {
    let style: String
    init(_ frame: NSRect, _ style: String) {
        self.style = style
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        paint(style, c, bounds.size)
    }
}

let a = CommandLine.arguments
if a[1] == "png" {
    let (w, h) = (Int(a[3])!, Int(a[4])!)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    paint(a[2], c, CGSize(width: w, height: h))
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[5]))
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screen = NSScreen.screens[0]
let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
window.contentView = Backdrop(NSRect(origin: .zero, size: screen.frame.size), a[2])
window.isOpaque = true
window.hasShadow = false
window.level = a[3] == "top" ? NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1) : .normal
window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
window.ignoresMouseEvents = true
window.animationBehavior = .none
window.setFrame(screen.frame, display: true)
window.orderFrontRegardless()
signal(SIGTERM) { _ in exit(0) }
DispatchQueue.main.asyncAfter(deadline: .now() + Double(a[4])!) { exit(0) }
app.run()
