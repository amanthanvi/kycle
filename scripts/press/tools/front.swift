import AppKit

// usage: front get | front activate <pid>   the frontmost app's pid, or bring that app back to the front.
let a = CommandLine.arguments
switch a[1] {
    case "get": print(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0)
    case "activate":
        guard let app = NSRunningApplication(processIdentifier: pid_t(a[2])!) else { exit(1) }
        app.activate()
    default: exit(1)
}
