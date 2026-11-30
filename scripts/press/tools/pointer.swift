import CoreGraphics
import Foundation

// usage: pointer pos | screen | bounds <wid> | move <x> <y> | glide <x0> <y0> <x1> <y1> <seconds>
// Moves only; never clicks. `glide` eases between two points at 120 moves per second.
let a = CommandLine.arguments
func move(_ p: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
}
switch a[1] {
    case "pos":
        let p = CGEvent(source: nil)!.location
        print(Int(p.x), Int(p.y))
    case "screen":
        let b = CGDisplayBounds(CGMainDisplayID())
        print(Int(b.width), Int(b.height))
    case "bounds":
        let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(a[2])!) as? [[String: Any]] ?? []
        guard let b = info.first?[kCGWindowBounds as String] as? [String: CGFloat] else { exit(1) }
        print(Int(b["X"]!), Int(b["Y"]!), Int(b["Width"]!), Int(b["Height"]!))
    case "move":
        move(CGPoint(x: Double(a[2])!, y: Double(a[3])!))
    case "glide":
        let (x0, y0, x1, y1, seconds) = (Double(a[2])!, Double(a[3])!, Double(a[4])!, Double(a[5])!, Double(a[6])!)
        let steps = max(1, Int(seconds * 120))
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let e = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
            move(CGPoint(x: x0 + (x1 - x0) * e, y: y0 + (y1 - y0) * e))
            usleep(UInt32(1_000_000 / 120))
        }
    default: exit(1)
}
