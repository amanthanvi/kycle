import Cocoa

private struct SettingsSectionDefinition {
    let id: String
    let title: String
    let symbol: Symbols
    /// Deferred view builder so `addSection` can wrap construction in
    /// `SettingsSearchIndex.indexed { ... }` and harvest inline-registered search strings +
    /// highlight targets as the section's factories build their widgets. The closure is invoked
    /// exactly once, in `addSection`.
    let builder: () -> NSView
    /// The views whose text changes *after* the initial build: sidebar rows, and the editor beside them. `addSection`
    /// leaves them out of the section's fixed base, where their strings and targets would go stale, and
    /// `refreshSectionSearchContent` publishes them as they are then, as the section's *dynamic* search content (at
    /// build time, and again after each change). nil for sections with no such views.
    let dynamicSearchViews: (() -> [NSView])?
}

private final class SettingsSection {
    let id: String
    let title: String
    let icon: NSImage
    let container: NSView
    let anchor: NSView
    let search: SettingsSectionSearchContent
    /// See `SettingsSectionDefinition.dynamicSearchViews`.
    let dynamicSearchViews: (() -> [NSView])?
    let interSectionSpacingConstraint: NSLayoutConstraint
    let bottomSpacingConstraint: NSLayoutConstraint
    let titleTopConstraint: NSLayoutConstraint

    init(_ id: String,
         _ title: String,
         _ icon: NSImage,
         _ container: NSView,
         _ anchor: NSView,
         _ search: SettingsSectionSearchContent,
         _ dynamicSearchViews: (() -> [NSView])?,
         _ interSectionSpacingConstraint: NSLayoutConstraint,
         _ bottomSpacingConstraint: NSLayoutConstraint,
         _ titleTopConstraint: NSLayoutConstraint) {
        self.id = id
        self.title = title
        self.icon = icon
        self.container = container
        self.anchor = anchor
        self.search = search
        self.dynamicSearchViews = dynamicSearchViews
        self.interSectionSpacingConstraint = interSectionSpacingConstraint
        self.bottomSpacingConstraint = bottomSpacingConstraint
        self.titleTopConstraint = titleTopConstraint
    }
}

private final class SettingsSidebarCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier(rawValue: "SettingsSidebarCell")
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { refreshStyle() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("Class only supports programmatic initialization")
    }

    private func setupView() {
        iconView.imageScaling = .scaleProportionallyDown
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)
        addSubview(titleLabel)
        // Standard `NSTableCellView` layout for an `NSTableView.style = .sourceList` sidebar:
        // a small leading inset, an icon, a fixed gap, then the title label. AppKit handles the
        // selection highlight pill and the sidebar material/background.
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsWindow.sidebarItemContentInset),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: SettingsWindow.sidebarTileSize),
            iconView.heightAnchor.constraint(equalToConstant: SettingsWindow.sidebarTileSize),
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -SettingsWindow.sidebarItemContentInset),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        refreshStyle()
    }

    func configure(_ section: SettingsSection) {
        titleLabel.stringValue = section.title
        iconView.image = section.icon
        refreshStyle()
    }

    /// The body size macOS uses for sidebar rows; the tile keeps its colours when the row is selected.
    private func refreshStyle() {
        titleLabel.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        titleLabel.textColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .labelColor
    }
}

private final class SettingsFlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class SidebarTableView: NSTableView {
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    // Here and in `SidebarSearchField`: AppKit's own walker would find the inner parts of the search field, the
    // scroll view and the split view, so whatever asks these two for a neighbour gets the window's loop instead.
    override var nextValidKeyView: NSView? { (window as? SettingsWindow)?.keyViewNeighbour(of: self, forward: true) }
    override var previousValidKeyView: NSView? { (window as? SettingsWindow)?.keyViewNeighbour(of: self, forward: false) }
}

private final class SidebarSearchField: NSSearchField {
    override var nextValidKeyView: NSView? { (window as? SettingsWindow)?.keyViewNeighbour(of: self, forward: true) }
    override var previousValidKeyView: NSView? { (window as? SettingsWindow)?.keyViewNeighbour(of: self, forward: false) }
}

class SettingsWindow: NSWindow, SettingsKeyViewLoopWindow {
    static let contentWidth = CGFloat(710)
    /// Horizontal margin inside each section between the section's container and the
    /// TableGroupView's rounded background, so the gray-bg blocks "float" inside the section
    /// rather than extend edge-to-edge. The window width includes 2× this on top of the regular
    /// `contentWidth`, so TGVs keep their natural width and gain a visible gutter on each side.
    static let sectionContentHorizontalMargin = CGFloat(15)
    static let sidebarWidth = max(175, makeQuitButton().intrinsicContentSize.width.rounded(.up) + 2 * sidebarHorizontalPadding)
    /// Outer left pad between the splitview divider and the TableGroupView background. Kept
    /// symmetric with `contentTrailingPadding` so the visible TGV "shoulders" match on both sides.
    private static let contentHorizontalPadding = CGFloat(5)
    /// Trailing pad between the TableGroupView and the window edge. The visible gap from the
    /// right-most control to the window edge is `contentTrailingPadding + TableGroupView.padding`
    /// (= 5 + 10 = 15pt), since `TableGroupView` adds ~10pt of internal padding on the right of
    /// each row's content.
    private static let contentTrailingPadding = CGFloat(5)
    private static let contentTopPadding = CGFloat(0)
    private static let topSectionTitlePadding = CGFloat(20)
    private static let contentBottomPadding = CGFloat(20)
    static let sectionTitleSpacing = CGFloat(12)
    private static let sectionInterSectionSpacing = CGFloat(14)
    private static let sectionBottomSpacing = CGFloat(28) - sectionInterSectionSpacing
    private static let sectionScrollTopPadding = CGFloat(20)
    private static let sectionSelectionTriggerRatioWhenScrollingDown = CGFloat(0.4)
    private static let sectionSelectionTriggerRatioWhenScrollingUp = CGFloat(0.6)
    private static let sectionSelectionDirectionDeltaThreshold = CGFloat(0.25)
    private static let minWindowHeight = CGFloat(400)
    private static let defaultWindowHeight = CGFloat(600)
    private static let sidebarTopInset = CGFloat(40)
    private static let logoIconSize = NSSize(width: 36, height: 36)
    static let sidebarTileSize = CGFloat(20)
    private static let sectionTileSize = CGFloat(26)
    private static let sectionTileTitleGap = CGFloat(10)
    static let sidebarHorizontalPadding = CGFloat(10)
    /// Padding inside the row's cell view between the cell's leading edge and the icon.
    /// `NSTableView.style = .sourceList` already inserts the cell content into its rounded
    /// highlight pill, so we only add a small visual breathing-room here.
    static let sidebarItemContentInset = CGFloat(4)
    private static let sectionTitleFont = NSFont.systemFont(ofSize: 17, weight: .semibold)
    private static let sectionTitleFirstLineHeight = ceil(sectionTitleFont.ascender - sectionTitleFont.descender + sectionTitleFont.leading)
    private static let controlHighlightLayerName = "settingsSearchControlHighlight"
    private static let segmentedControlHighlightLayerName = "settingsSearchSegmentHighlight"
    private static let controlHighlightInset = CGFloat(1)
    private static let controlHighlightMinCornerRadius = CGFloat(4)
    private static let controlHighlightMaxCornerRadius = CGFloat(9)
    static var shared: SettingsWindow!

    override var canBecomeKey: Bool { SecondaryWindows.canBecomeKey }

    private let splitViewController = NSSplitViewController()
    private let sidebarContainer = NSView()
    private let contentContainer = NSView()
    private let searchField = SidebarSearchField(frame: .zero)
    private let sidebarScrollView = NSScrollView()
    private let sidebarTableView = SidebarTableView()
    private let rightScrollView = NSScrollView()
    private var noResultsView: NSStackView?
    private let sectionsDocumentView = SettingsFlippedView(frame: .zero)
    private let sectionsStack = NSStackView()
    private let quitButton = SettingsWindow.makeQuitButton()
    private var sections = [SettingsSection]()
    private var visibleSections = [SettingsSection]()
    private var selectedSectionId: String?
    private var sectionsStackBottomConstraint: NSLayoutConstraint!
    private var sheetHighlightTargets = [ObjectIdentifier: [SettingsSearchHighlightTarget]]()
    private var liveResizeOriginX: CGFloat?
    private var sectionSelectionTriggerRatio = SettingsWindow.sectionSelectionTriggerRatioWhenScrollingDown
    private var lastContentScrollY: CGFloat?
    private var isProgrammaticScrollInProgress = false
    private var searchQuery = SettingsSearch("")
    private static var scheduledSearchContentRefreshes = Set<String>()

    convenience init() {
        // Leading pad is the title-to-divider gap; trailing pad is the card-outer-edge-to-window
        // gap. They're intentionally asymmetric because `TableGroupView`'s ~10pt internal padding
        // already adds a visual gap on the right — so the visible content sits roughly the same
        // distance from the window edge as the title sits from the divider.
        // Window width = sidebar + content + outer paddings + section's horizontal margins on
        // both sides. The section margins give TableGroupViews (gray-bg blocks) a visible gutter
        // on each side; without that extra width, narrower content (e.g. a TGV using
        // `contentWidth`) would leave dead space relative to wider content (e.g. the Controls
        // tab's sidebar+editor layout, which already consumes the full `contentWidth`).
        let windowWidth = Self.sidebarWidth + Self.contentWidth + Self.contentHorizontalPadding + Self.contentTrailingPadding + 2 * Self.sectionContentHorizontalMargin
        self.init(contentRect: NSRect(x: 0, y: 0, width: windowWidth, height: Self.defaultWindowHeight),
                  styleMask: [.titled, .miniaturizable, .closable, .resizable, .fullSizeContentView],
                  backing: .buffered, defer: false)
        minSize = NSSize(width: windowWidth, height: Self.minWindowHeight)
        maxSize = NSSize(width: windowWidth, height: CGFloat.greatestFiniteMagnitude)
        setupWindow()
        setupView()
        // setFrameAutosaveNameSafely applies the persisted frame (dropping a corrupt one that would
        // otherwise abort the app) and returns whether a VALID saved frame existed — false on first
        // launch OR when the saved frame was corrupt, both of which should fall through to the default.
        let hasSavedFrame = setFrameAutosaveNameSafely("SettingsWindow")
        if !hasSavedFrame {
            // No saved frame → enforce the default size and center on the active screen. AppKit's
            // `init(contentRect:)` isn't load-bearing here because the unified toolbar can shift
            // the effective frame; setting `contentSize` explicitly is the safe path.
            setContentSize(NSSize(width: windowWidth, height: Self.defaultWindowHeight))
            center()
        }
        Self.shared = self
    }

    private func setupWindow() {
        delegate = self
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        let toolbar = NSToolbar(identifier: "SettingsToolbar")
        toolbar.showsBaselineSeparator = false
        self.toolbar = toolbar
        toolbarStyle = .unified
        titlebarSeparatorStyle = .none
    }

    private func setupView() {
        setupSplitView()
        setupSidebar()
        setupContentPane()
        sectionDefinitions().forEach { addSection($0) }
        refreshControlsFromSettings()
        // Publish each section's dynamic search content (its sidebar rows and editor) now
        // that the section objects exist. Uses `self` directly — `SettingsWindow.shared` isn't
        // assigned until `init` finishes, so the refreshes the tabs ask for while building do nothing.
        sections.forEach { refreshSectionSearchContent($0.id) }
        applySearch(searchQuery)
    }

    private func setupSplitView() {
        let sidebarVC = NSViewController()
        sidebarVC.view = sidebarContainer
        let contentVC = NSViewController()
        contentVC.view = contentContainer
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarVC)
        sidebarItem.canCollapse = false
        sidebarItem.minimumThickness = Self.sidebarWidth
        sidebarItem.maximumThickness = Self.sidebarWidth
        let contentItem = NSSplitViewItem(viewController: contentVC)
        splitViewController.splitViewItems = [sidebarItem, contentItem]
        splitViewController.splitView.dividerStyle = .thin
        contentViewController = splitViewController
    }

    private func setupSidebar() {
        let logo = setupLogo(sidebarContainer)
        setupSearchField(sidebarContainer, below: logo)
        setupQuitButton(sidebarContainer)
        setupSidebarTable(sidebarContainer)
    }

    private func setupContentPane() {
        rightScrollView.drawsBackground = false
        rightScrollView.hasVerticalScroller = true
        rightScrollView.hasHorizontalScroller = false
        rightScrollView.scrollerStyle = .overlay
        rightScrollView.automaticallyAdjustsContentInsets = false
        rightScrollView.contentInsets = NSEdgeInsetsZero
        rightScrollView.scrollerInsets = NSEdgeInsetsZero
        rightScrollView.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(rightScrollView)
        sectionsDocumentView.translatesAutoresizingMaskIntoConstraints = false
        rightScrollView.documentView = sectionsDocumentView
        sectionsStack.orientation = .vertical
        sectionsStack.spacing = 0
        sectionsStack.alignment = .leading
        sectionsStack.translatesAutoresizingMaskIntoConstraints = false
        sectionsDocumentView.addSubview(sectionsStack)
        installContentScrollObserver()
        // macOS positions the window controls (traffic lights) by the *system* language via
        // `windowTitlebarLayoutDirection`; our content mirrors by the *app* language. When they
        // disagree (e.g. an RTL app on an LTR system), the content pane lands on the traffic-light
        // side. Apple's docs say to consult `windowTitlebarLayoutDirection` when using
        // `titlebarAppearsTransparent` with controls under the title bar — so in that case inset the
        // content's top enough to clear the traffic lights. We reuse the sidebar's top inset so the
        // two panes line up; the lights then float over empty space, like over the sidebar (#5792).
        let contentPaneIsOnTrafficLightSide = App.shared.userInterfaceLayoutDirection != windowTitlebarLayoutDirection
        let rightScrollViewTopInset = contentPaneIsOnTrafficLightSide ? Self.sidebarTopInset : 0
        let rightScrollViewTop = rightScrollView.topAnchor.constraint(equalTo: contentContainer.topAnchor, constant: rightScrollViewTopInset)
        NSLayoutConstraint.activate([
            rightScrollView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            rightScrollView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            rightScrollViewTop,
            rightScrollView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
            sectionsStack.topAnchor.constraint(equalTo: sectionsDocumentView.topAnchor, constant: Self.contentTopPadding),
            sectionsStack.leadingAnchor.constraint(equalTo: sectionsDocumentView.leadingAnchor, constant: Self.contentHorizontalPadding),
            sectionsStack.trailingAnchor.constraint(equalTo: sectionsDocumentView.trailingAnchor, constant: -Self.contentTrailingPadding),
            sectionsDocumentView.widthAnchor.constraint(equalTo: rightScrollView.contentView.widthAnchor),
        ])
        sectionsStackBottomConstraint = sectionsStack.bottomAnchor.constraint(equalTo: sectionsDocumentView.bottomAnchor, constant: -Self.contentBottomPadding)
        sectionsStackBottomConstraint.isActive = true
    }

    private func installContentScrollObserver() {
        rightScrollView.contentView.postsBoundsChangedNotifications = true
        lastContentScrollY = rightScrollView.contentView.bounds.minY
        NotificationCenter.default.addObserver(self, selector: #selector(contentViewBoundsDidChange), name: NSView.boundsDidChangeNotification, object: rightScrollView.contentView)
    }

    private func showNoResults() {
        guard noResultsView == nil else { return }
        let symbol = NSImageView(image: Symbols.magnifyingglass.image(pointSize: 32))
        symbol.contentTintColor = .secondaryLabelColor
        symbol.setAccessibilityElement(false)
        let title = NSTextField(wrappingLabelWithString: NSLocalizedString("No matching settings", comment: ""))
        title.font = Self.sectionTitleFont
        title.alignment = .center
        let hint = NSTextField(wrappingLabelWithString: NSLocalizedString("Try a different search or clear the search field.", comment: ""))
        hint.textColor = .secondaryLabelColor
        hint.alignment = .center
        let message = NSStackView(views: [symbol, title, hint])
        message.orientation = .vertical
        message.alignment = .centerX
        message.spacing = 4
        message.setCustomSpacing(12, after: symbol)
        message.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(message)
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: rightScrollView.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: rightScrollView.centerYAnchor),
            message.widthAnchor.constraint(lessThanOrEqualTo: rightScrollView.widthAnchor, constant: -40),
        ])
        noResultsView = message
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: title.stringValue, .priority: NSAccessibilityPriorityLevel.low.rawValue,
        ])
    }

    /// The app icon, name and version atop the sidebar, so the window reads as Kycle's at a glance and
    /// says which release it is without a trip to About.
    private func setupLogo(_ parent: NSView) -> NSView {
        let icon = NSImageView(image: NSImage(cgImage: App.appIcon, size: Self.logoIconSize))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.fit(Self.logoIconSize.width, Self.logoIconSize.height)
        icon.setAccessibilityElement(false)
        let name = NSTextField(labelWithString: App.name)
        name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        let version = NSTextField(labelWithString: NSLocalizedString("Version", comment: "") + " " + App.displayVersion)
        version.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        version.textColor = .secondaryLabelColor
        let text = NSStackView(views: [name, version])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        let logo = NSStackView(views: [icon, text])
        logo.translatesAutoresizingMaskIntoConstraints = false
        logo.spacing = 8
        logo.alignment = .centerY
        parent.addSubview(logo)
        NSLayoutConstraint.activate([
            logo.topAnchor.constraint(equalTo: parent.topAnchor, constant: Self.sidebarTopInset),
            logo.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: Self.sidebarHorizontalPadding + Self.sidebarItemContentInset),
        ])
        return logo
    }

    private func setupSearchField(_ parent: NSView, below logo: NSView) {
        searchField.delegate = self
        searchField.applySearchStyle()
        searchField.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(searchField)
        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 12),
            searchField.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: Self.sidebarHorizontalPadding),
            searchField.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -Self.sidebarHorizontalPadding),
        ])
    }

    private func setupSidebarTable(_ parent: NSView) {
        sidebarScrollView.drawsBackground = false
        sidebarScrollView.hasVerticalScroller = true
        sidebarScrollView.hasHorizontalScroller = false
        sidebarScrollView.scrollerStyle = .overlay
        sidebarTableView.headerView = nil
        sidebarTableView.intercellSpacing = NSSize(width: 0, height: 2)
        sidebarTableView.rowHeight = 30
        sidebarTableView.backgroundColor = .clear
        sidebarTableView.focusRingType = .none
        sidebarTableView.usesAlternatingRowBackgroundColors = false
        sidebarTableView.style = .sourceList
        sidebarTableView.delegate = self
        sidebarTableView.dataSource = self
        sidebarTableView.target = self
        sidebarTableView.action = #selector(sidebarClicked(_:))
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(rawValue: "SettingsSidebarColumn"))
        column.resizingMask = .autoresizingMask
        sidebarTableView.addTableColumn(column)
        sidebarScrollView.documentView = sidebarTableView
        sidebarScrollView.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(sidebarScrollView)
        NSLayoutConstraint.activate([
            sidebarScrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 12),
            // The scroll view sits flush to the sidebar edges. The `.sourceList` selection style
            // adds its own ~10pt internal inset for the row highlight pill, so the pill ends up
            // aligned with the search field (which itself is inset by `sidebarHorizontalPadding`
            // = 10pt). Insetting the scroll view here would compound that and push the highlight
            // too far in.
            sidebarScrollView.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            sidebarScrollView.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            sidebarScrollView.bottomAnchor.constraint(equalTo: quitButton.topAnchor, constant: -20),
        ])
    }

    private func setupQuitButton(_ parent: NSView) {
        quitButton.toolTip = quitButton.title
        quitButton.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(quitButton)
        NSLayoutConstraint.activate([
            quitButton.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
            quitButton.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -10),
            quitButton.widthAnchor.constraint(lessThanOrEqualTo: parent.widthAnchor, constant: -Self.sidebarHorizontalPadding * 2),
        ])
    }

    private static func makeQuitButton() -> NSButton {
        let button = NSButton(title: String(format: NSLocalizedString("Quit %@", comment: "%@ is Kycle"), App.name), target: nil, action: #selector(NSApplication.terminate(_:)))
        button.bezelStyle = .rounded
        return button
    }

    private func sectionDefinitions() -> [SettingsSectionDefinition] {
        [
            SettingsSectionDefinition(id: "appearance", title: NSLocalizedString("Appearance", comment: ""), symbol: .paintpalette, builder: AppearanceTab.initTab, dynamicSearchViews: nil),
            SettingsSectionDefinition(id: "controls", title: NSLocalizedString("Controls", comment: ""), symbol: .command, builder: ControlsTab.initTab, dynamicSearchViews: ControlsTab.dynamicSearchViews),
            SettingsSectionDefinition(id: "general", title: NSLocalizedString("General", comment: ""), symbol: .gearshape, builder: GeneralTab.initTab, dynamicSearchViews: nil),
            SettingsSectionDefinition(id: "exceptions", title: NSLocalizedString("Exceptions", comment: ""), symbol: .handRaised, builder: ExceptionsTab.initTab, dynamicSearchViews: ExceptionsTab.dynamicSearchViews),
        ]
    }

    private func sidebarImage(_ definition: SettingsSectionDefinition) -> NSImage {
        return SectionTile.image(definition.symbol, size: Self.sidebarTileSize)
    }

    private func addSection(_ definition: SettingsSectionDefinition) {
        let (built, builder) = SettingsSearchIndex.indexed { () -> (title: LightLabel, view: NSView) in
            let sectionTitle = TableGroupView.makeText(definition.title, bold: true)
            sectionTitle.font = Self.sectionTitleFont
            sectionTitle.lineBreakMode = .byWordWrapping
            sectionTitle.maximumNumberOfLines = 0
            // `makeText` hardcodes `.left`, which parks this full-width title under the LTR traffic
            // lights when the app is RTL but the system stays LTR (#5792). Follow the app direction.
            sectionTitle.alignment = App.shared.userInterfaceLayoutDirection == .rightToLeft ? .right : .left
            let view = definition.builder()
            return (sectionTitle, view)
        }
        let sectionTitle = built.title
        let sectionView = built.view
        let container = NSView()
        let spacer = NSView()
        let tile = NSImageView(image: SectionTile.image(definition.symbol, size: Self.sectionTileSize))
        tile.translatesAutoresizingMaskIntoConstraints = false
        tile.setAccessibilityElement(false)
        container.addSubview(tile)
        container.addSubview(sectionTitle)
        container.addSubview(sectionView)
        container.addSubview(spacer)
        sectionTitle.translatesAutoresizingMaskIntoConstraints = false
        sectionView.translatesAutoresizingMaskIntoConstraints = false
        spacer.translatesAutoresizingMaskIntoConstraints = false
        container.translatesAutoresizingMaskIntoConstraints = false
        let titleTopConstraint = sectionTitle.topAnchor.constraint(equalTo: container.topAnchor)
        let interSectionSpacingConstraint = spacer.topAnchor.constraint(equalTo: sectionView.bottomAnchor, constant: Self.sectionInterSectionSpacing)
        let spacerHeightConstraint = spacer.heightAnchor.constraint(equalToConstant: Self.sectionBottomSpacing)
        NSLayoutConstraint.activate([
            titleTopConstraint,
            // The tile starts where row text starts inside the group below it: the section's margin
            // plus `TableGroupView.padding`. The title follows the tile.
            tile.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Self.sectionContentHorizontalMargin + TableGroupView.padding),
            tile.widthAnchor.constraint(equalToConstant: Self.sectionTileSize),
            tile.heightAnchor.constraint(equalToConstant: Self.sectionTileSize),
            tile.centerYAnchor.constraint(equalTo: sectionTitle.topAnchor, constant: Self.sectionTitleFirstLineHeight / 2),
            sectionTitle.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: Self.sectionTileTitleGap),
            sectionTitle.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            sectionView.topAnchor.constraint(equalTo: sectionTitle.bottomAnchor, constant: Self.sectionTitleSpacing),
            // 15pt horizontal margin between the section's left/right and the TGV's rounded
            // background, so the gray-bg block floats inside the section instead of touching
            // the splitview divider / window edge.
            sectionView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Self.sectionContentHorizontalMargin),
            sectionView.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -Self.sectionContentHorizontalMargin),
            interSectionSpacingConstraint,
            spacer.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            spacer.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            spacer.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            spacerHeightConstraint,
        ])
        sectionsStack.addArrangedSubview(container)
        container.widthAnchor.constraint(equalTo: sectionsStack.widthAnchor).isActive = true
        // Walk first for controls built outside the factories. The section keeps the first target per
        // view. The dynamic views are left out: `refreshSectionSearchContent` replaces them as a group.
        let dynamicViews = definition.dynamicSearchViews?() ?? []
        var (searchableStrings, highlightTargets) = collectSearchContent(sectionTitle, sectionView, skipping: dynamicViews)
        searchableStrings.append(contentsOf: builder.strings)
        highlightTargets.append(contentsOf: builder.targets.filter { target in !dynamicViews.contains { target.view?.isDescendant(of: $0) == true } })
        let search = SettingsSectionSearchContent(strings: Array(Set(searchableStrings)), targets: highlightTargets)
        let section = SettingsSection(definition.id,
                                      definition.title,
                                      sidebarImage(definition),
                                      container,
                                      sectionTitle,
                                      search,
                                      definition.dynamicSearchViews,
                                      interSectionSpacingConstraint,
                                      spacerHeightConstraint,
                                      titleTopConstraint)
        sections.append(section)
    }

    /// For a tab that changed the text or the views of its `dynamicSearchViews`. A change often comes in several steps
    /// (rows, selection, editor), and app names resolve one by one, off-main: the requests of one main-loop turn share
    /// a single refresh.
    static func scheduleSearchContentRefresh(_ id: String) {
        guard shared != nil, scheduledSearchContentRefreshes.insert(id).inserted else { return }
        DispatchQueue.main.async {
            scheduledSearchContentRefreshes.remove(id)
            shared?.refreshSectionSearchContent(id)
        }
    }

    /// Re-publish a section's dynamic search content from its views as they are now, and highlight them for the active
    /// query. The user is working in Settings when this runs, not searching: the section at the top of the pane, the focus
    /// and the sidebar's selection stay, and a section that no longer matches is hidden by the next query only. A hidden
    /// section that now matches is shown.
    func refreshSectionSearchContent(_ id: String) {
        guard let section = sections.first(where: { $0.id == id }), let views = section.dynamicSearchViews?() else { return }
        var strings = [String]()
        var targets = [SettingsSearchHighlightTarget]()
        views.forEach { collectSearchContent($0, &strings, &targets, skipping: []) }
        section.search.setDynamic(strings: strings, targets: targets)
        guard !searchQuery.isEmpty else { return }
        if !visibleSections.contains(where: { $0 === section }) {
            guard section.search.matches(searchQuery) else { return }
            reveal(section)
        }
        sectionsDocumentView.layoutSubtreeIfNeeded()
        section.search.highlightDynamicMatches(searchQuery)
    }

    /// Shows a section the query had hidden, without judging the others again. The section at the top of the pane stays
    /// where it is on screen, also when the new one goes above it; what is below the new one moves down. With no section
    /// shown before, the new one is selected.
    private func reveal(_ section: SettingsSection) {
        func titleY(_ section: SettingsSection) -> CGFloat { section.anchor.convert(section.anchor.bounds, to: sectionsDocumentView).minY }
        sectionsDocumentView.layoutSubtreeIfNeeded()
        let current = sectionAtCurrentScrollPosition(0)
        let oldTitleY = current.map(titleY)
        visibleSections = sections.filter { candidate in candidate === section || visibleSections.contains { $0 === candidate } }
        section.container.isHidden = false
        updateVisibleSectionsSpacing()
        isProgrammaticScrollInProgress = true
        defer { isProgrammaticScrollInProgress = false }
        sidebarTableView.insertRows(at: IndexSet(visibleSections.indices.filter { visibleSections[$0] === section }))
        noResultsView?.removeFromSuperview()
        noResultsView = nil
        guard let current, let oldTitleY else { return selectSection(section, scroll: false) }
        sectionsDocumentView.layoutSubtreeIfNeeded()
        let y = rightScrollView.contentView.bounds.minY + titleY(current) - oldTitleY
        rightScrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
        rightScrollView.reflectScrolledClipView(rightScrollView.contentView)
    }

    private func updateVisibleSectionsSpacing() {
        visibleSections.enumerated().forEach { index, section in
            let isFirst = index == 0
            let isLast = index == visibleSections.count - 1
            section.titleTopConstraint.constant = isFirst ? Self.topSectionTitlePadding : 0
            section.interSectionSpacingConstraint.constant = isLast ? 0 : Self.sectionInterSectionSpacing
            section.bottomSpacingConstraint.constant = isLast ? 0 : Self.sectionBottomSpacing
        }
    }

    private func collectSearchContent(_ sectionTitle: LightLabel, _ root: NSView, skipping dynamicViews: [NSView]) -> ([String], [SettingsSearchHighlightTarget]) {
        var textValues = [String]()
        var highlightTargets = [SettingsSearchHighlightTarget]()
        textValues.append(sectionTitle.stringValue)
        if let target = SettingsSearchHighlight.highlightTarget(sectionTitle) {
            highlightTargets.append(target)
        }
        collectSearchContent(root, &textValues, &highlightTargets, skipping: dynamicViews)
        return (textValues, highlightTargets)
    }

    private func collectSearchContent(_ root: NSView,
                                      _ textValues: inout [String],
                                      _ highlightTargets: inout [SettingsSearchHighlightTarget],
                                      skipping dynamicViews: [NSView]) {
        if dynamicViews.contains(where: { $0 === root }) { return }
        if let textField = root as? NSTextField {
            let value = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                textValues.append(value)
                if let target = SettingsSearchHighlight.highlightTarget(textField) {
                    highlightTargets.append(target)
                }
            }
            return // While it is edited, the window's field editor is inside it.
        } else if let label = root as? LightLabel {
            // The factories register theirs only while the section is built, not for a pane opened later.
            textValues.append(label.stringValue)
            if let target = SettingsSearchHighlight.highlightTarget(label) {
                highlightTargets.append(target)
            }
        } else if let popUpButton = root as? NSPopUpButton {
            let value = popUpButton.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                textValues.append(value)
            }
            popUpButton.itemTitles.forEach {
                let value = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty {
                    textValues.append(value)
                }
            }
            if let target = SettingsWindow.highlightTarget(popUpButton) {
                highlightTargets.append(target)
            }
        } else if let button = root as? NSButton {
            let value = button.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                textValues.append(value)
            }
            // A plain button has no highlight of its own; the pop-up, segmented control and info button above and below
            // have one whenever they have text, so only this site and the text view's can use a place.
            if let target = SettingsSearchHighlight.targetOrPlace(SettingsWindow.highlightTarget(button), for: button, texts: [value]) {
                highlightTargets.append(target)
            }
        } else if let segmentedControl = root as? NSSegmentedControl {
            (0..<segmentedControl.segmentCount).forEach {
                let value = (segmentedControl.label(forSegment: $0) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty {
                    textValues.append(value)
                }
            }
            if let target = SettingsWindow.highlightTarget(segmentedControl) {
                highlightTargets.append(target)
            }
        } else if let infoButton = root as? ClickHoverImageView {
            SettingsWindow.searchStrings(infoButton).forEach {
                textValues.append($0)
            }
            if let target = SettingsWindow.highlightTarget(infoButton) {
                highlightTargets.append(target)
            }
        } else if let textView = root as? NSTextView {
            let value = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                textValues.append(value)
            }
            if let place = SettingsSearchHighlight.targetOrPlace(nil, for: textView, texts: [value]) {
                highlightTargets.append(place)
            }
        }
        root.subviews.forEach { collectSearchContent($0, &textValues, &highlightTargets, skipping: dynamicViews) }
    }

    static func highlightTarget(_ popUpButton: NSPopUpButton) -> SettingsSearchHighlightTarget? {
        controlHighlightTarget(popUpButton) {
            SettingsWindow.searchStrings(popUpButton)
        }
    }

    static func highlightTarget(_ button: NSButton) -> SettingsSearchHighlightTarget? {
        // Buttons that open one of the known sheets are search targets. Pre-build path: consult
        // the sheet class's static `searchableStrings`. Post-build path: also walk the live view
        // tree so any string the static list doesn't cover (or is added later inside the sheet)
        // still matches. Either path makes the button itself the visual highlight target — we
        // don't try to dive into the sheet's controls for in-sheet highlighting from out here.
        let staticStrings: [String]?
        if let action = button.action {
            staticStrings = SettingsSearchIndex.sheetSearchableStrings(forButtonAction: action)
        } else {
            staticStrings = nil
        }
        let hasSheet = SettingsWindow.sheet(forSearchButton: button) != nil
        guard staticStrings != nil || hasSheet else { return nil }
        return controlHighlightTarget(button) {
            var values = [String]()
            SettingsWindow.appendTrimmed(button.title, &values)
            if let staticStrings { values.append(contentsOf: staticStrings) }
            if let sheet = SettingsWindow.sheet(forSearchButton: button) {
                values.append(contentsOf: SettingsWindow.sheetSearchStrings(sheet))
            }
            return Array(Set(values))
        }
    }

    static func highlightTarget(_ segmentedControl: NSSegmentedControl) -> SettingsSearchHighlightTarget? {
        let segmentLabels = (0..<segmentedControl.segmentCount).map {
            SettingsWindow.trimmedText(segmentedControl.label(forSegment: $0) ?? "")
        }
        if segmentLabels.allSatisfy(\.isEmpty) { return nil }
        // For tab controls that surface different content per segment (the Filtering / Appearance
        // / Ordering toggle in ShortcutEditor — and the gesture editor's clone of the same), the
        // per-segment searchable strings are registered in `ControlsTab.tabSegmentSearchableStrings`.
        // A query that matches anything in a segment's content lights that segment up yellow —
        // including content for *unbuilt* panes (the Filtering/Appearance/Ordering panes are
        // constructed lazily, see `ShortcutEditor.ensurePaneBuilt`).
        let perSegmentStrings = ControlsTab.tabSegmentSearchableStrings[ObjectIdentifier(segmentedControl)]
        var matchingSegmentIndexes = [Int]()
        return SettingsSearchHighlightTarget({ query in
            matchingSegmentIndexes = []
            segmentLabels.enumerated().forEach { index, label in
                if !label.isEmpty, query.matches(label) {
                    matchingSegmentIndexes.append(index)
                    return
                }
                if let perSegmentStrings, index < perSegmentStrings.count,
                   perSegmentStrings[index].contains(where: query.matches) {
                    matchingSegmentIndexes.append(index)
                }
            }
            if matchingSegmentIndexes.isEmpty { return [] }
            return [0..<1]
        }, { _ in
            SettingsWindow.applySegmentedControlHighlight(to: segmentedControl, segmentIndexes: matchingSegmentIndexes)
        }, {
            SettingsWindow.clearSegmentedControlHighlight(from: segmentedControl)
        }, view: segmentedControl)
    }

    static func highlightTarget(_ infoButton: ClickHoverImageView) -> SettingsSearchHighlightTarget? {
        controlHighlightTarget(infoButton) {
            SettingsWindow.searchStrings(infoButton)
        }
    }

    static func controlHighlightTarget(_ control: NSView, _ searchableStrings: @escaping () -> [String]) -> SettingsSearchHighlightTarget? {
        if searchableStrings().isEmpty { return nil }
        return SettingsSearchHighlightTarget({ query in
            searchableStrings().contains(where: query.matches)
        }, {
            SettingsWindow.applyControlHighlight(to: control)
        }, {
            SettingsWindow.clearControlHighlight(from: control)
        }, view: control)
    }

    private static func clearControlHighlight(from view: NSView) {
        view.layer?.sublayers?.filter { $0.name == controlHighlightLayerName }.forEach { $0.removeFromSuperlayer() }
    }

    private static func clearSegmentedControlHighlight(from view: NSView) {
        view.layer?.sublayers?.filter { $0.name == segmentedControlHighlightLayerName }.forEach { $0.removeFromSuperlayer() }
    }

    private static func applySegmentedControlHighlight(to control: NSSegmentedControl, segmentIndexes: [Int]) {
        clearSegmentedControlHighlight(from: control)
        control.layoutSubtreeIfNeeded()
        guard !segmentIndexes.isEmpty else { return }
        control.wantsLayer = true
        let segmentRects = SettingsSearchHighlight.segmentRects(control)
        segmentIndexes.forEach {
            guard segmentRects.indices.contains($0) else { return }
            // Inset only vertically. A horizontal inset visibly shrinks the highlight rect — for
            // adjacent segments it stops the yellow from reaching the segment boundary, leaving a
            // gray sliver between the highlight and the neighbour. Touching at the boundary looks
            // correct because the rounded corners curve inward at top/bottom anyway.
            let rect = segmentRects[$0].insetBy(dx: 0, dy: 1)
            guard rect.width > 0, rect.height > 0 else { return }
            let layer = noAnimation { CAShapeLayer() }
            layer.name = segmentedControlHighlightLayerName
            layer.fillColor = Appearance.searchMatchHighlightColor.cgColor
            let cornerRadius = min(max(rect.height * 0.3, 4), 7)
            layer.path = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
            control.layer?.insertSublayer(layer, at: 0)
        }
    }

    private static func applyControlHighlight(to view: NSView) {
        clearControlHighlight(from: view)
        view.layoutSubtreeIfNeeded()
        guard view.bounds.width > 0, view.bounds.height > 0 else { return }
        view.wantsLayer = true
        let layer = noAnimation { CALayer() }
        layer.name = controlHighlightLayerName
        layer.backgroundColor = Appearance.searchMatchHighlightColor.cgColor
        layer.frame = view.bounds.insetBy(dx: -controlHighlightInset, dy: -controlHighlightInset)
        layer.cornerRadius = min(max(layer.frame.height * 0.35, controlHighlightMinCornerRadius), controlHighlightMaxCornerRadius)
        // A menu is as wide as its choice (`PopupButtonLikeSystemSettings`), which can change under the highlight.
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.insertSublayer(layer, at: 0)
    }

    private static func appendTrimmed(_ text: String, _ values: inout [String]) {
        let value = trimmedText(text)
        if !value.isEmpty {
            values.append(value)
        }
    }

    private static func trimmedText(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func searchStrings(_ popUpButton: NSPopUpButton) -> [String] {
        var values = [String]()
        appendTrimmed(popUpButton.title, &values)
        popUpButton.itemTitles.forEach {
            appendTrimmed($0, &values)
        }
        return Array(Set(values))
    }

    private static func searchStrings(_ infoButton: ClickHoverImageView) -> [String] {
        var values = [String]()
        infoButton.searchableStrings.forEach {
            appendTrimmed($0, &values)
        }
        return Array(Set(values))
    }

    private static func sheet(forSearchButton button: NSButton) -> SheetWindow? {
        guard let action = button.action else { return nil }
        if action == #selector(AppearanceTab.showCustomizeStyleSheet) { return AppearanceTab.customizeStyleSheet }
        if action == #selector(AppearanceTab.showAnimationsSheet) { return AppearanceTab.animationsSheet }
        return nil
    }

    private static func sheetSearchStrings(_ sheet: SheetWindow) -> [String] {
        guard let contentView = sheet.contentView else { return [] }
        var values = [String]()
        collectSearchStrings(contentView, &values)
        return Array(Set(values))
    }

    private static func collectSearchStrings(_ root: NSView, _ values: inout [String]) {
        if let textField = root as? NSTextField {
            appendTrimmed(textField.stringValue, &values)
        } else if let popUpButton = root as? NSPopUpButton {
            appendTrimmed(popUpButton.title, &values)
            popUpButton.itemTitles.forEach {
                appendTrimmed($0, &values)
            }
        } else if let button = root as? NSButton {
            appendTrimmed(button.title, &values)
        } else if let segmentedControl = root as? NSSegmentedControl {
            (0..<segmentedControl.segmentCount).forEach {
                appendTrimmed(segmentedControl.label(forSegment: $0) ?? "", &values)
            }
        } else if let infoButton = root as? ClickHoverImageView {
            searchStrings(infoButton).forEach {
                appendTrimmed($0, &values)
            }
        } else if let textView = root as? NSTextView {
            appendTrimmed(textView.string, &values)
        }
        root.subviews.forEach {
            collectSearchStrings($0, &values)
        }
    }

    private func refreshControlsFromSettings() {
        GeneralTab.refreshControlsFromPreferences()
    }

    func beginSheetWithSearchHighlight(_ sheet: SheetWindow) {
        #if DEBUG
        if Preferences.qaPristine { sheet.animationBehavior = .none }
        QaSheetAnimation.disable(on: sheet)
        #endif
        sheet.contentView?.layoutSubtreeIfNeeded()
        beginSheet(sheet) { [weak self] _ in
            self?.clearSheetHighlights(sheet)
        }
        applySearchToSheet(sheet, searchQuery)
    }

    private func applySearchToVisibleSheets(_ query: SettingsSearch) {
        sheets.compactMap { $0 as? SheetWindow }.forEach {
            applySearchToSheet($0, query)
        }
    }

    private func applySearchToSheet(_ sheet: SheetWindow, _ query: SettingsSearch) {
        let targets = highlightTargets(for: sheet)
        if query.isEmpty {
            targets.forEach { $0.clear() }
            return
        }
        targets.forEach { $0.updateHighlight(query) }
    }

    private func highlightTargets(for sheet: SheetWindow) -> [SettingsSearchHighlightTarget] {
        let key = ObjectIdentifier(sheet)
        if let targets = sheetHighlightTargets[key] {
            return targets
        }
        guard let contentView = sheet.contentView else { return [] }
        var targets = [SettingsSearchHighlightTarget]()
        collectSheetHighlightTargets(contentView, &targets)
        sheetHighlightTargets[key] = targets
        return targets
    }

    private func collectSheetHighlightTargets(_ root: NSView, _ targets: inout [SettingsSearchHighlightTarget]) {
        if let textField = root as? NSTextField {
            if let target = SettingsSearchHighlight.highlightTarget(textField) {
                targets.append(target)
            }
        } else if let label = root as? LightLabel {
            if let target = SettingsSearchHighlight.highlightTarget(label) {
                targets.append(target)
            }
        } else if let popUpButton = root as? NSPopUpButton {
            if let target = SettingsWindow.highlightTarget(popUpButton) {
                targets.append(target)
            }
        } else if let segmentedControl = root as? NSSegmentedControl {
            if let target = SettingsWindow.highlightTarget(segmentedControl) {
                targets.append(target)
            }
        } else if let infoButton = root as? ClickHoverImageView {
            if let target = SettingsWindow.highlightTarget(infoButton) {
                targets.append(target)
            }
        }
        root.subviews.forEach {
            collectSheetHighlightTargets($0, &targets)
        }
    }

    /// The targets go with the highlights: they hold the sheet's controls, and the sheet may be replaced before it is
    /// opened again (`AppearanceTab.toggleCustomizeStyleButton`).
    private func clearSheetHighlights(_ sheet: SheetWindow) {
        sheetHighlightTargets.removeValue(forKey: ObjectIdentifier(sheet))?.forEach { $0.clear() }
    }

    // periphery:ignore:parameters notification - NotificationCenter selector signature
    @objc private func contentViewBoundsDidChange(_ notification: Notification) {
        let currentY = rightScrollView.contentView.bounds.minY
        if isProgrammaticScrollInProgress {
            lastContentScrollY = currentY
            return
        }
        updateSectionSelectionTriggerRatio(currentY)
        guard let section = sectionAtCurrentScrollPosition(sectionSelectionTriggerRatio) else { return }
        guard selectedSectionId != section.id else { return }
        selectSection(section, scroll: false)
    }

    private func updateSectionSelectionTriggerRatio(_ currentY: CGFloat) {
        defer { lastContentScrollY = currentY }
        guard let lastContentScrollY else { return }
        let deltaY = currentY - lastContentScrollY
        if deltaY > Self.sectionSelectionDirectionDeltaThreshold {
            sectionSelectionTriggerRatio = Self.sectionSelectionTriggerRatioWhenScrollingDown
            return
        }
        if deltaY < -Self.sectionSelectionDirectionDeltaThreshold {
            sectionSelectionTriggerRatio = Self.sectionSelectionTriggerRatioWhenScrollingUp
        }
    }

    private func sectionAtCurrentScrollPosition(_ triggerRatio: CGFloat) -> SettingsSection? {
        guard !visibleSections.isEmpty else { return nil }
        let visibleBounds = rightScrollView.contentView.bounds
        let sectionTopY = visibleBounds.minY + visibleBounds.height * triggerRatio
        return visibleSections.last {
            $0.anchor.convert($0.anchor.bounds, to: sectionsDocumentView).minY <= sectionTopY
        } ?? visibleSections[0]
    }

    /// A link to a section the search has filtered out clears the search first: otherwise it would select a section
    /// that is hidden, with no row in the sidebar to show it.
    func navigateToSection(_ sectionId: String) {
        guard let section = sections.first(where: { $0.id == sectionId }) else { return }
        if !visibleSections.contains(where: { $0.id == sectionId }) {
            searchField.stringValue = ""
            applySearch(SettingsSearch(""), scroll: false)
        }
        selectSection(section, scroll: true)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let recording = (firstResponder as? CustomRecorderControl)?.isRecording == true
        if isKeyWindow, SettingsKeyViewLoop.focusSearch(for: event, in: searchField, recordingShortcut: recording) { return true }
        return super.performKeyEquivalent(with: event)
    }

    // Tab and Shift-Tab follow `SettingsKeyViewLoop` rather than AppKit's loop for the window.
    override func selectNextKeyView(_ sender: Any?) {
        moveFocus(from: firstResponder as? NSView, forward: true)
    }

    override func selectPreviousKeyView(_ sender: Any?) {
        moveFocus(from: firstResponder as? NSView, forward: false)
    }

    override func selectKeyView(following view: NSView) {
        moveFocus(from: view, forward: true)
    }

    override func selectKeyView(preceding view: NSView) {
        moveFocus(from: view, forward: false)
    }

    /// The loop runs through the section holding `view`, else the one selected in the sidebar.
    func keyViewNeighbour(of view: NSView?, forward: Bool) -> NSView? {
        let section = view.flatMap { view in sections.first { view.isDescendant(of: $0.container) } }
            ?? visibleSections.first { $0.id == selectedSectionId }
        let loop = SettingsKeyViewLoop.loop(searchField: searchField, sidebar: sidebarTableView, section: section?.container) { $0.canBecomeKeyView }
        return SettingsKeyViewLoop.neighbour(of: view, in: loop, section: section?.container, forward: forward)
    }

    /// The scroll that brings a control into view is marked programmatic, so it does not move the sidebar's selection
    /// away from the section the focus is in. The sidebar is set to that section instead: the user may have scrolled
    /// its selection to another one since the focus got there.
    private func moveFocus(from view: NSView?, forward: Bool) {
        guard let next = keyViewNeighbour(of: view, forward: forward) else { return }
        isProgrammaticScrollInProgress = true
        defer { isProgrammaticScrollInProgress = false }
        guard makeFirstResponder(next), next.isDescendant(of: sectionsDocumentView) else { return }
        scrollFullyIntoView(next)
        guard let section = sections.first(where: { next.isDescendant(of: $0.container) }), section.id != selectedSectionId else { return }
        selectSection(section, scroll: false)
    }

    /// After the scroll to the heading, the section's first match is scrolled fully into view. Marked programmatic, so the
    /// sidebar keeps the section.
    private func scrollToFirstMatch(in section: SettingsSection) {
        let rightToLeft = App.shared.userInterfaceLayoutDirection == .rightToLeft
        guard isVisible, !searchQuery.isEmpty,
              let match = section.search.firstMatch(searchQuery, in: section.container, rightToLeft: rightToLeft) else { return }
        isProgrammaticScrollInProgress = true
        defer { isProgrammaticScrollInProgress = false }
        scrollFullyIntoView(match, verticalMargin: Self.sectionScrollTopPadding)
    }

    /// Scrolls `view` fully into view by the least distance, which is none when it already is. Twice: a view in a list with
    /// its own scroll view (the Exceptions list) is first scrolled into view in that list, which `scrollToVisible` alone
    /// stops at, then the list within the sections.
    private func scrollFullyIntoView(_ view: NSView, verticalMargin: CGFloat = 0) {
        view.scrollToVisible(view.bounds)
        let frame = view.convert(view.bounds, to: sectionsDocumentView)
        let available = max(0, (rightScrollView.contentView.bounds.height - frame.height) / 2)
        let target = frame.insetBy(dx: 0, dy: -min(verticalMargin, available))
        sectionsDocumentView.scrollToVisible(target.intersection(sectionsDocumentView.bounds))
    }

    /// Run `changes` while preserving the user's scroll position. If the change in document height
    /// pushes the scroll origin, we compensate so the visible region stays put. Used by
    /// `AppearanceTab.refreshAllOverrideInfoLabels` when toggling override-info rows so the user's
    /// view doesn't jump.
    func preserveScrollPosition(during changes: () -> Void) {
        sectionsDocumentView.layoutSubtreeIfNeeded()
        let oldHeight = sectionsDocumentView.frame.height
        let oldY = rightScrollView.contentView.bounds.origin.y
        changes()
        sectionsDocumentView.layoutSubtreeIfNeeded()
        let delta = sectionsDocumentView.frame.height - oldHeight
        if oldY > 0 && delta != 0 {
            rightScrollView.contentView.scroll(to: NSPoint(x: 0, y: max(oldY + delta, 0)))
            rightScrollView.reflectScrolledClipView(rightScrollView.contentView)
        }
    }

    /// `scroll`: bring the section into view, at its heading, or while a query is active at its first match.
    private func selectSection(_ section: SettingsSection, scroll: Bool, selectInSidebar: Bool = true) {
        selectedSectionId = section.id
        if selectInSidebar, let row = visibleSections.firstIndex(where: { $0.id == section.id }), sidebarTableView.selectedRow != row {
            sidebarTableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        guard scroll else { return }
        scrollToSection(section)
        scrollToFirstMatch(in: section)
    }

    private func scrollToSection(_ section: SettingsSection) {
        guard isVisible else { return }
        sectionsDocumentView.layoutSubtreeIfNeeded()
        let anchorFrame = section.anchor.convert(section.anchor.bounds, to: sectionsDocumentView)
        let targetY = max(anchorFrame.minY - Self.sectionScrollTopPadding, 0)
        isProgrammaticScrollInProgress = true
        defer { isProgrammaticScrollInProgress = false }
        rightScrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
        rightScrollView.reflectScrolledClipView(rightScrollView.contentView)
        lastContentScrollY = targetY
    }

    /// `scroll: false` when the caller selects and scrolls to a section of its own right after (`navigateToSection`).
    private func applySearch(_ query: SettingsSearch, scroll: Bool = true) {
        searchQuery = query
        Popover.shared.updateSearchContext(query)
        let matches = sections.filter { $0.search.matches(query) }
        let sectionsChanged = !visibleSections.elementsEqual(matches, by: { $0 === $1 })
        visibleSections = matches
        for section in sections {
            let visible = matches.contains { $0 === section }
            if sectionsChanged { section.container.isHidden = !visible }
            if visible && !query.isEmpty {
                section.search.highlightMatches(query)
            } else {
                section.search.clearHighlights()
            }
        }
        applySearchToVisibleSheets(query)
        if sectionsChanged {
            updateVisibleSectionsSpacing()
            sidebarTableView.reloadData()
        }
        guard !visibleSections.isEmpty else {
            // Keep the last section so correcting a typo returns to it when it still matches.
            sidebarTableView.deselectAll(nil)
            showNoResults()
            return
        }
        noResultsView?.removeFromSuperview()
        noResultsView = nil
        selectSection(visibleSections.first { $0.id == selectedSectionId } ?? visibleSections[0], scroll: scroll)
    }

    override func close() {
        hideAppIfLastWindowIsClosed()
        super.close()
    }

#if DEBUG
    func qaCloseWithoutHidingApp() {
        super.close()
    }
#endif
}

extension SettingsWindow: NSWindowDelegate {
    func windowWillStartLiveResize(_ notification: Notification) {
        liveResizeOriginX = frame.origin.x
    }

    func windowDidResize(_ notification: Notification) {
        guard inLiveResize, let liveResizeOriginX else { return }
        guard abs(frame.origin.x - liveResizeOriginX) > 0 else { return }
        setFrameOrigin(NSPoint(x: liveResizeOriginX, y: frame.origin.y))
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        liveResizeOriginX = nil
    }

    func windowWillClose(_ notification: Notification) {
        makeFirstResponder(nil) // Ends an edit under way, which saves it; AppKit does not when a window closes.
        // Defer to the next runloop tick: tearing down view trees, removing observers,
        // and dropping the last strong ref to `self` while AppKit is still inside its own
        // close machinery causes objc_release crashes on re-entry.
        DispatchQueue.main.async { [weak self] in
            guard let self, SettingsWindow.shared === self else { return }
            AppearanceTab.cleanup()
            ControlsTab.cleanup()
            GeneralTab.cleanup()
            ExceptionsTab.cleanup()
            SettingsWindow.shared = nil
        }
    }
}

extension SettingsWindow: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        applySearch(SettingsSearch(searchField.stringValue))
    }
}

extension SettingsWindow: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        visibleSections.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        30
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let section = visibleSections[row]
        let cell = tableView.makeView(withIdentifier: SettingsSidebarCellView.identifier, owner: self) as? SettingsSidebarCellView ?? {
            let view = SettingsSidebarCellView()
            view.identifier = SettingsSidebarCellView.identifier
            return view
        }()
        cell.configure(section)
        return cell
    }

    /// The sidebar's action, sent when a click is released, with `clickedRow` and `clickedColumn` where it was
    /// released (the row -1 below the rows; the column -1 off the one column, so beside the sidebar and in the
    /// 10-point margin at each end of a row): a click on the row already selected sends no selection change, so it
    /// is handled here (`SettingsSectionSearchContent.clickScrollsToFirstMatch`).
    @objc private func sidebarClicked(_ sender: NSTableView) {
        let row = sender.clickedRow
        let scrolls = SettingsSectionSearchContent.clickScrollsToFirstMatch(
            clickedRow: row, clickedColumn: sender.clickedColumn, selectedRow: sender.selectedRow, query: searchQuery)
        guard scrolls, row < visibleSections.count else { return }
        selectSection(visibleSections[row], scroll: true, selectInSidebar: false)
    }

    /// A Cmd-click on the selected row keeps it selected, so a shown section always has its row selected. Not
    /// `allowsEmptySelection = false`: with it, `reloadData` selects the first row and posts a selection change, which
    /// would make `applySearch` keep that row's section rather than the one selected.
    func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
        proposed.isEmpty ? tableView.selectedRowIndexes : proposed
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = sidebarTableView.selectedRow
        guard row >= 0, row < visibleSections.count else { return }
        let section = visibleSections[row]
        if selectedSectionId == section.id { return }
        selectSection(section, scroll: true, selectInSidebar: false)
    }
}

#if DEBUG
extension SettingsWindow {
    /// For `QaSurfaces`: the window at its default height rather than the one it was last left at, with nothing
    /// in the search field, showing the section `id`.
    func qaShow(_ id: String) {
        if !searchField.stringValue.isEmpty {
            searchField.stringValue = ""
            applySearch(SettingsSearch(""))
        }
        setContentSize(NSSize(width: contentRect(forFrameRect: frame).width, height: Self.defaultWindowHeight))
        navigateToSection(id)
        qaHideScrollers()
    }

    /// The search field holding `query`, as if typed.
    func qaSearch(_ query: String) {
        searchField.stringValue = query
        applySearch(SettingsSearch(query))
    }

    func qaHideScrollers() {
        sidebarScrollView.verticalScroller?.alphaValue = 0
        rightScrollView.verticalScroller?.alphaValue = 0
    }

    static func qaDiscard() {
        guard let window = shared else { return }
        if let sheet = window.attachedSheet {
            sheet.animationBehavior = .none
            QaSheetAnimation.disable(on: sheet)
            window.endSheet(sheet)
            sheet.orderOut(nil)
        }
        window.delegate = nil
        window.qaCloseWithoutHidingApp()
        AppearanceTab.cleanup()
        ControlsTab.cleanup()
        GeneralTab.cleanup()
        ExceptionsTab.cleanup()
        shared = nil
    }

    /// The stretch of the scrolling pane the section `id` covers: from where the sidebar scrolls it to, down
    /// to where it scrolls the next one to.
    func qaPager(_ id: String) -> QaSurfaces.Pager {
        sectionsDocumentView.layoutSubtreeIfNeeded()
        let height = sectionsDocumentView.frame.height
        guard let i = visibleSections.firstIndex(where: { $0.id == id }) else {
            return QaSurfaces.Pager(scrollView: rightScrollView, top: 0, bottom: height)
        }
        let bottom = i + 1 < visibleSections.count ? qaScrollTarget(visibleSections[i + 1]) : height
        return QaSurfaces.Pager(scrollView: rightScrollView, top: qaScrollTarget(visibleSections[i]), bottom: bottom)
    }

    private func qaScrollTarget(_ section: SettingsSection) -> CGFloat {
        max(section.anchor.convert(section.anchor.bounds, to: sectionsDocumentView).minY - Self.sectionScrollTopPadding, 0)
    }
}
#endif
