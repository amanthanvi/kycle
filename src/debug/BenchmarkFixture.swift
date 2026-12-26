#if DEBUG
import Cocoa

/// The synthetic window set of `--benchmark suite --bench-windows=N`, built straight into the model so the
/// switcher's show, layout, selection and search paths run on input that is identical from run to run.
///
/// What is synthetic and what stays real:
/// - apps and windows: `Application` / `Window` objects as discovery would create them, on pids above
///   `PID_MAX` (99999) and wids far above anything the WindowServer has handed out, so neither can name a
///   real process or surface. No real process is admitted to the model while the fixture is active.
/// - thumbnails: drawn once per window at the exact pixel size a capture would be configured with, then
///   every capture hands out a NEW `CGImage` over those pixels from `BackgroundWork.screenshotsQueue`,
///   delivered through `Window.refreshThumbnail` on main, as a capture is. Drawing them again each time would
///   bill this process for work the OS does in a real capture. ScreenCaptureKit itself is not exercised:
///   the real-window scenario covers it.
/// - the post-show reconcile (`Applications.manuallyRefreshAllWindows`) and Space sync do not run: they
///   would ask the WindowServer about wids it never issued and correctly discard them.
/// - app icons are those of the apps in /System/Applications, rendered per app as a real app's are, before measuring.
///
/// With `demo`, the apps, icons and pictures are `DemoScene`'s fictional ones (`DemoSceneArt`) instead.
enum BenchmarkFixture {
    private(set) static var isActive = false
    static var isHeld: Bool {
        guard isActive, case .suite(let options) = BenchmarkRunner.config?.mode else { return false }
        return options.hold
    }

    /// Set at launch, before discovery starts, rather than when the fixture is installed: launch admits the
    /// frontmost app (`App.continueAppLaunchAfterPermissionsAreGranted`) before `install` runs, and a real app
    /// admitted then could go on adding its windows, an extra tile on some launches.
    private static var refusesRealProcesses = false
    private static var isDemo = false
    private static let firstPid: pid_t = 200_000
    private static let firstWid: CGWindowID = 2_000_000_000
    private static let renderedLock = NSLock()
    private static var rendered = [CGWindowID: CGImage]()
    /// ScreenCaptureKit hands back images in the display's own color space (measured on macOS 27: the same ICC
    /// profile as `NSScreen.main`). An image in any other space is color-matched by CoreAnimation at commit,
    /// on the main thread, which a real capture never costs.
    private static var colorSpace = CGColorSpaceCreateDeviceRGB()
    private static var openedWindows = 0

    static func refuseRealProcesses() {
        refusesRealProcesses = true
    }

    static func install(_ plan: BenchmarkFixturePlan, demo: Bool) {
        isActive = true
        refusesRealProcesses = true
        isDemo = demo
        colorSpace = NSScreen.main?.colorSpace?.cgColorSpace ?? colorSpace
        let icons = demo ? DemoScene.apps.map { app in { DemoSceneArt.appIcon(app) } } : systemAppIcons(plan.appNames.count)
        let apps = plan.appNames.enumerated().map { i, name in makeApp(i, name, icons.isEmpty ? nil : icons[i % icons.count]) }
        for (i, spec) in plan.windows.enumerated() {
            makeWindow(i, spec, apps[spec.appIndex])
        }
        // The synthetic world's inventory has landed and holds no real surface. Left pending, the first summon
        // would wait out the launch-inventory grace (`App.launchInventoryGraceInMs`) as if launch were unfinished.
        WindowSurfaceInventory.replace([])
        Logger.info { "benchmark fixture: \(apps.count) apps, \(plan.windows.count) windows" }
    }

    /// The model admits no real process while the fixture is active (`Applications.findOrCreate`).
    static func refusesRealProcess(_ pid: pid_t) -> Bool {
        refusesRealProcesses && pid < firstPid
    }

    /// Icons are rendered off the main thread. A summon that raced them would time the rendering too.
    static var hasRenderedIcons: Bool {
        Windows.list.allSatisfy { $0.icon != nil && ($0.application.placeholderIcon != nil || TilesPanel.appIconPixels.placeholder == 0) }
    }

    private static func makeApp(_ index: Int, _ name: String, _ icon: (() -> NSImage?)?) -> Application {
        let app = Application(NSRunningApplication.current, pid: firstPid + pid_t(index))
        app.localizedName = name
        app.bundleIdentifier = "bench.synthetic.app\(index)"
        // set before any window exists: the first one asks for the icon
        app.syntheticIcon = icon
        Applications.list.append(app)
        return app
    }

    private static func makeWindow(_ index: Int, _ spec: BenchmarkFixturePlan.Window, _ app: Application) {
        let wid = firstWid + CGWindowID(index)
        let origin = CGPoint(x: Double(index % 12) * 40, y: 25 + Double(index / 12 % 10) * 30)
        let window = Window(AXUIElementCreateApplication(app.pid), app, wid, spec.title, false, false, origin,
            CGSize(width: spec.width, height: spec.height))
        window.isOrderedIn = true
        Windows.appendWindow(window)
    }

    static func addWindowlessApp(_ name: String) {
        let app = makeApp(Applications.list.count, name, Applications.list.first?.syntheticIcon)
        Windows.appendWindow(Window(app))
        App.refreshOpenUiAfterExternalEvent([])
    }

    /// A window that appears while the switcher is up (`BenchmarkWalk`), in the first app, on a wid no plan uses.
    static func openWindow(_ title: String) {
        guard let app = Applications.list.first(where: { $0.pid == firstPid }) else { return }
        let wid = firstWid + 1_000_000 + CGWindowID(openedWindows)
        openedWindows += 1
        let window = Window(AXUIElementCreateApplication(app.pid), app, wid, title, false, false, CGPoint(x: 40, y: 60),
            CGSize(width: 1280, height: 800))
        window.isOrderedIn = true
        Windows.appendWindow(window)
        App.refreshOpenUiAfterExternalEvent([window])
    }

    private static func systemAppIcons(_ count: Int) -> [() -> NSImage?] {
        let folder = URL(fileURLWithPath: "/System/Applications")
        let bundles = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".app") }.sorted().prefix(max(1, count))
        return bundles.map { bundle in { NSWorkspace.shared.icon(forFile: folder.appendingPathComponent(bundle).path) } }
    }

    /// Stands in for `WindowCaptureScreenshots.oneTimeScreenshots` while the fixture is active. Returns false
    /// when it is not, so the caller captures for real.
    static func capture(_ windows: [Window], _ source: RefreshCausedBy, _ prioritizedIds: Set<CGWindowID>?) -> Bool {
        guard isActive else { return false }
        let prioritized = prioritizedIds ?? []
        let requests = windows.compactMap { window -> (Window, CGWindowID, CGSize, CGRect?)? in
            guard let wid = window.cgWindowId, let size = window.size,
                  let pixels = WindowThumbnails.capturePixelSize(size, WindowThumbnails.captureScaleFactor(window), false)
            else { return nil }
            return (window, wid, pixels, window.frame)
        }.sorted { prioritized.contains($0.1) && !prioritized.contains($1.1) }
        for (window, wid, pixels, area) in requests {
            BackgroundWork.screenshotsQueue.addOperation { [weak window] in
                guard window != nil, source != .refreshOnlyThumbnailsAfterShowUi || SwitcherSession.isActive,
                      let image = capture(wid, pixels) else { return }
                DispatchQueue.main.async { [weak window] in
                    guard let window, source != .refreshOnlyThumbnailsAfterShowUi || SwitcherSession.isActive else { return }
                    window.refreshThumbnail(.cgImage(image), area)
                }
            }
        }
        return true
    }

    private static func capture(_ wid: CGWindowID, _ size: CGSize) -> CGImage? {
        renderedLock.lock()
        var image = rendered[wid]
        renderedLock.unlock()
        if image?.width != Int(size.width) || image?.height != Int(size.height) {
            image = isDemo ? DemoSceneArt.thumbnail(Int(wid - firstWid), size, colorSpace) : render(wid, size)
            renderedLock.lock()
            rendered[wid] = image
            renderedLock.unlock()
        }
        guard let image, let provider = image.dataProvider, let space = image.colorSpace else { return nil }
        return CGImage(width: image.width, height: image.height, bitsPerComponent: image.bitsPerComponent,
            bitsPerPixel: image.bitsPerPixel, bytesPerRow: image.bytesPerRow, space: space, bitmapInfo: image.bitmapInfo,
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// A flat window-like picture: a title bar, a sidebar and some text lines, coloured per wid.
    private static func render(_ wid: CGWindowID, _ size: CGSize) -> CGImage? {
        let width = Int(size.width), height = Int(size.height)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let hue = CGFloat(wid % 97) / 97
        context.setFillColor(NSColor(hue: hue, saturation: 0.25, brightness: 0.97, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(NSColor(hue: hue, saturation: 0.5, brightness: 0.8, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: Double(height) * 0.92, width: Double(width), height: Double(height) * 0.08))
        context.fill(CGRect(x: 0, y: 0, width: Double(width) * 0.22, height: Double(height) * 0.92))
        context.setFillColor(NSColor(white: 0.35, alpha: 1).cgColor)
        for line in 0..<12 {
            let y = Double(height) * (0.85 - Double(line) * 0.065)
            context.fill(CGRect(x: Double(width) * 0.27, y: y, width: Double(width) * (0.4 + Double((Int(wid) + line) % 5) * 0.1), height: Double(height) * 0.02))
        }
        return context.makeImage()
    }
}
#endif
