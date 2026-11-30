import Cocoa

class AboutTab {
    static func makeContentView(_ fitToContent: Bool = true, _ centerHero: Bool = false) -> NSView {
        let appIcon = LightImageView()
        appIcon.translatesAutoresizingMaskIntoConstraints = false
        let appIconSize = NSSize(width: 128, height: 128)
        appIcon.updateContents(.cgImage(App.appIcon), appIconSize)
        appIcon.fit(128, 128)
        let name = NSTextField(labelWithString: App.name)
        name.font = WindowHeader.titleFont
        let version = NSTextField(labelWithString: NSLocalizedString("Version", comment: "") + " " + App.displayVersion)
        version.textColor = .secondaryLabelColor
        let appText = StackView([
            name,
            version,
            HyperlinkLabel(NSLocalizedString("Source code", comment: ""), Endpoints.repository),
            HyperlinkLabel(NSLocalizedString("View the license", comment: "About window; opens the GNU GPL text bundled with the app"), action: App.showLicenceWindow),
            makeForkAttribution(),
        ], .vertical)
        appText.spacing = GridView.interPadding / 2
        let rowToSeparate = 2
        appText.views[rowToSeparate].topAnchor.constraint(equalTo: appText.views[rowToSeparate - 1].bottomAnchor, constant: GridView.interPadding).isActive = true
        let appInfo = NSStackView(views: [appIcon, appText])
        appIcon.translatesAutoresizingMaskIntoConstraints = false
        appInfo.spacing = GridView.interPadding
        appInfo.alignment = .centerY
        let grid = GridView([[appInfo]], 0)
        if centerHero {
            grid.cell(atColumnIndex: 0, rowIndex: 0).xPlacement = .center
        }
        if fitToContent {
            grid.fit()
        }
        return grid
    }

    private static func makeForkAttribution() -> HyperlinkLabel {
        let label = HyperlinkLabel(NSLocalizedString("Kycle is a fork of AltTab by Louis Pontoise and contributors", comment: "About window; links to the upstream project"), Endpoints.upstreamRepository)
        label.maximumNumberOfLines = 0
        label.cell?.wraps = true
        label.preferredMaxLayoutWidth = 190
        return label
    }

    /// The legal notices GPL-3.0 asks an interactive program to show: copyright, no warranty, and
    /// the licence the user may redistribute under. The link to the licence text is in the hero above.
    static func makeLegalNotice(_ width: CGFloat) -> NSTextField {
        let notice = NSLocalizedString("Kycle comes with absolutely no warranty. It is free software: you may redistribute it and modify it under the terms of the GNU General Public License, version 3.", comment: "About window, under the copyright line")
        let label = NSTextField(wrappingLabelWithString: App.copyright + "\n" + notice)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.preferredMaxLayoutWidth = width
        return label
    }
}

/// Shows the GPL text that ships in the bundle (LICENCE.md), read-only and in a monospaced font,
/// because the file's layout depends on its fixed-width line breaks.
class LicenceWindow: NSPanel {
    static var shared: LicenceWindow?

    override var canBecomeKey: Bool { SecondaryWindows.canBecomeKey }

    convenience init() {
        self.init(contentRect: NSRect(x: 0, y: 0, width: 580, height: 600), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        applySecondaryWindowChrome("GNU General Public License", hiddenTitlebar: false)
        contentView = Self.makeTextView()
        setFrameAutosaveNameSafely("LicenceWindow")
        Self.shared = self
    }

    private static func makeTextView() -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        let textView = scrollView.documentView as! NSTextView
        textView.isEditable = false
        textView.enabledTextCheckingTypes = 0
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.string = try! String(contentsOf: Bundle.main.url(forResource: "LICENCE", withExtension: "md")!, encoding: .utf8)
        return scrollView
    }

    override func close() {
        hideAppIfLastWindowIsClosed()
        super.close()
    }
}

class AboutWindow: NSPanel {
    private static let contentPadding = CGFloat(24)
    static var shared: AboutWindow?
    private var usageTextView: NSTextView!

    override var canBecomeKey: Bool { SecondaryWindows.canBecomeKey }

    convenience init() {
        self.init(contentRect: NSRect(x: 0, y: 0, width: 380, height: 450), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        setupWindow()
        setupView()
        setFrameAutosaveNameSafely("AboutWindow2")
        Self.shared = self
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        updateUsageStats()
        super.makeKeyAndOrderFront(sender)
    }

    private func setupWindow() {
        applySecondaryWindowChrome(String(format: NSLocalizedString("About %@", comment: ""), App.name))
    }

    private func setupView() {
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.scrollerStyle = .overlay
        let documentView = FlippedView(frame: .zero)
        documentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 30
        stack.translatesAutoresizingMaskIntoConstraints = false
        let aboutView = AboutTab.makeContentView(false, true)
        let columnWidth = frame.width - 2 * Self.contentPadding
        let legalNotice = AboutTab.makeLegalNotice(columnWidth)
        usageTextView = NSTextView.makeReadOnlyMarkdownView(columnWidth)
        let acknowledgmentsView = AcknowledgmentsTab.makeContentView(columnWidth: columnWidth, shouldFit: false, verticallyStacked: true)
        acknowledgmentsView.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(aboutView)
        stack.addArrangedSubview(legalNotice)
        stack.addArrangedSubview(usageTextView)
        stack.setCustomSpacing(GridView.interPadding, after: aboutView)
        stack.addArrangedSubview(acknowledgmentsView)
        stack.setCustomSpacing(15, after: usageTextView)
        documentView.addSubview(stack)
        contentView = scrollView
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: Self.contentPadding),
            stack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: Self.contentPadding),
            stack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor, constant: -Self.contentPadding),
            stack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor, constant: -Self.contentPadding),
            documentView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            aboutView.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            aboutView.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            legalNotice.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            legalNotice.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            usageTextView.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            usageTextView.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            acknowledgmentsView.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            acknowledgmentsView.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])
    }

    private func updateUsageStats() {
        let now = Date()
        let weekCount = UsageStats.count("triggers", since: now.addingTimeInterval(-7 * 24 * 3600))
        let monthCount = UsageStats.count("triggers", since: now.addingTimeInterval(-30 * 24 * 3600))
        let yearCount = UsageStats.count("triggers", since: now.addingTimeInterval(-365 * 24 * 3600))
        let markdown = "## \(NSLocalizedString("Usage", comment: ""))\n\nYou have used Kycle:\n\u{2022} **\(weekCount)** times in the past week\n\u{2022} **\(monthCount)** times in the past month\n\u{2022} **\(yearCount)** times in the past year"
        usageTextView.textStorage!.setAttributedString(Markdown.toAttributedString(markdown))
        usageTextView.layoutManager!.ensureLayout(for: usageTextView.textContainer!)
        let usedRect = usageTextView.layoutManager!.usedRect(for: usageTextView.textContainer!)
        usageTextView.invalidateIntrinsicContentSize()
        usageTextView.fit(usedRect.width, usedRect.height)
    }

    override func close() {
        hideAppIfLastWindowIsClosed()
        super.close()
    }
}
