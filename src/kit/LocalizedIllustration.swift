import Cocoa

/// SVG sources compile to shared drawing instructions; runtime images use public native drawing only.
enum LocalizedIllustration {
    private static let images = NSCache<NSString, NSImage>()
    private static let drawers = NSCache<NSString, IllustrationDrawer>()

    static func image(_ name: String, rightToLeft: Bool = false, bundle: Bundle = .main) -> NSImage? {
        let locale = bundle.preferredLocalizations.first ?? "en"
        let key = "\(bundle.bundleURL.path)|\(name)|\(locale)|\(rightToLeft)" as NSString
        if let cached = images.object(forKey: key) { return cached }
        guard let drawer = drawer(bundle),
            let image = drawer.image(name, rightToLeft: rightToLeft, localize: { english in
                bundle.localizedString(forKey: english, value: english, table: nil)
            }) else { return nil }
        images.countLimit = 48
        images.setObject(image, forKey: key)
        return image
    }

    private static func drawer(_ bundle: Bundle) -> IllustrationDrawer? {
        let key = bundle.bundleURL.path as NSString
        if let cached = drawers.object(forKey: key) { return cached }
        guard let url = bundle.url(forResource: "scenes", withExtension: "plist", subdirectory: "native-illustrations") else { return nil }
        // Bundle replacement during an update can briefly interrupt resource reads.
        for _ in 0..<2 {
            if let drawer = try? IllustrationDrawer(directory: url.deletingLastPathComponent()) {
                drawers.countLimit = 4
                drawers.setObject(drawer, forKey: key)
                return drawer
            }
        }
        return nil
    }
}

final class LocalizedIllustrationView: NSImageView {
    var artwork: String { didSet { refreshImage() } }

    init(_ artwork: String) {
        self.artwork = artwork
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        imageScaling = .scaleProportionallyUpOrDown
        setAccessibilityElement(false)
        refreshImage()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Class only supports programmatic initialization") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshImage()
    }

    private func refreshImage() {
        image = LocalizedIllustration.image(artwork, rightToLeft: userInterfaceLayoutDirection == .rightToLeft)
    }
}
