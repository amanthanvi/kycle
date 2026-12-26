import Cocoa

final class TileView: FlippedView {
    static let noOpenWindowToolTip = NSLocalizedString("App is running but has no open window", comment: "")
    private(set) var destination: Window? {
        didSet {
            guard destination !== oldValue else { return }
            // A window moving to an earlier slot has already claimed its new tile.
            if oldValue?.tile === self { oldValue?.tile = nil }
            destination?.tile = self
            if oldValue == nil || destination == nil { isHidden = destination == nil }
        }
    }
    let thumbnail = LightImageLayer()
    let appIcon = LightImageLayer()
    let appIconHighlight = noAnimation { CALayer() }
    let label = TileTitleView(frame: .zero)
    let statusIcons = StatusIconsView()
    private var dockBadge: TileFontIconView?
    private var windowlessIndicator: WindowlessAppIndicator?
    var visibleBadge: TileFontIconView? { dockBadge?.isHidden == false ? dockBadge : nil }
    var visibleWindowlessIndicator: WindowlessAppIndicator? { windowlessIndicator?.isHidden == false ? windowlessIndicator : nil }
    private var fullTitle = ""
    private var measuredTitleWidth: CGFloat?
    private var toolTipArea: CGSize?
    private var lastAccessibilityHelp: String?

    private var pendingTitle: TileTitle?

    let index: Int
    var modelIndex: Int? {
        guard let destination else { return nil }
        return SelectionResolver.resolvedIndex(in: Windows.list, at: index, target: destination.id, id: { $0.id })
    }
    var rowEdges = TileGridLayout.RowEdges(column: 0, columns: 1, isLeftToRight: true)

    // Filtered tiles stay in the document. During an appearance reset even a bound
    // tile can be between documents when AppKit walks the key-view loop.
    override var canBecomeKeyView: Bool { acceptsFirstResponder }
    override var acceptsFirstResponder: Bool { destination != nil && window != nil }

    // AppKit recursively walks every view in our subtree during makeKeyAndOrderFront and resize:
    // _windowChangedKeyState marks NSControl subviews needsDisplay; _layoutSubtreeWithOldSize: drives
    // the autoresize layout pass. The switcher positions its tile views explicitly in
    // TilesView.updateItemsAndLayout, so both walks are pure overhead on this subtree. Override as
    // no-ops to stop the recursion at the tile boundary. AppKit-native subviews (NSSearchField,
    // NSTextField labels) that live outside the tile subtree still get their normal passes.
    // periphery:ignore - AppKit private overrides, found by the ObjC runtime rather than called
    @objc func _windowChangedKeyState() {}
    // periphery:ignore - AppKit private overrides, found by the ObjC runtime rather than called
    @objc func _layoutSubtreeWithOldSize(_ oldSize: NSSize) {}

    override func isAccessibilityElement() -> Bool { destination != nil }

    override func accessibilityPerformPress() -> Bool {
        guard SwitcherSession.isActive, window === TilesPanel.shared, window?.isVisible == true,
              let destination, Windows.list.contains(where: { $0 === destination }), Windows.shouldDisplay(destination) else { return false }
        activate()
        return true
    }

    func mouseMoved() {
        if !label.isHidden {
            showPendingTitle()
            updateTitleToolTip()
        }
        selectFromMouse()
    }

    func selectFromMouse() {
        guard let modelIndex else { return }
        Windows.select(modelIndex, from: .mouse)
    }

    func activate() {
        guard let destination else { return }
        App.focusSelectedWindow(destination)
    }

    init(index: Int) {
        self.index = index
        super.init(frame: .zero)
        setupView()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The frame used by TileUnderLayer to position the highlight rectangle.
    /// In appIcons style, it covers appIcon + edge insets. Otherwise, it covers the full cell.
    var highlightFrame: CGRect {
        if Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex) == .appIcons {
            return CGRect(x: 0, y: 0,
                          width: frame.width, height: appIcon.frame.height + Appearance.edgeInsetsSize * 2)
        }
        return CGRect(origin: .zero, size: frame.size)
    }

    /// These inputs are shared by every tile, including the Space policy that reads the screen list.
    struct Layout {
        let style = Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex)
        let titles = Preferences.showTitles
        let iconSize = TileView.iconSize()
        let height = TileView.height(TilesView.layoutCache.labelHeight)
        let thumbnail = TileView.thumbnailLayout()
        let minimumWidth = TileView.minThumbnailWidth()
        let isLeftToRight = App.shared.userInterfaceLayoutDirection == .leftToRight
        let showStatus = !Preferences.hideStatusIcons
        let showSpace: Bool = {
            guard !Spaces.isSingleSpace(), !Preferences.hideSpaceNumberLabels else { return false }
            let shortcut = SwitcherSession.activeShortcutIndex
            return Preferences.spacesToShow[shortcut] != .visible ||
                (Preferences.screensToShow[shortcut] != .showingAltTab && NSScreen.screens.count >= 2)
        }()

        func width(thumbnailWidth: @autoclosure () -> CGFloat) -> CGFloat {
            let content: CGFloat
            switch style {
            case .thumbnails: content = thumbnailWidth()
            case .titles: content = thumbnail.bounds.width
            case .appIcons: content = Appearance.iconSize
            }
            return max(minimumWidth, content + 2 * Appearance.edgeInsetsSize).rounded()
        }

        func thumbnailSize(for element: Window) -> CGSize {
            if element.thumbnail != nil { return thumbnail.fit(element.thumbnailArea?.size) }
            if TileView.placeholderReservesWindowGeometry(element) { return thumbnail.fit(element.size) }
            return thumbnail.fit(element.icon?.size(), allowUpscaling: true)
        }
    }

    func fill(_ element: Window, layout: Layout) {
        destination = element
        applyCurrentStyle(layout.style)
        updateImages(element, layout)
        updatePositions(layout)
        refreshBadge()
        let result = element.searchResult
        updateAppIconHighlight(result?.app != nil, layout.style)
        let title = TileTitle(appName: layout.titles == .windowTitle ? nil : element.application.localizedName,
            windowTitle: layout.titles == .appName ? nil : element.title, result: result)
        pendingTitle = title
        measuredTitleWidth = nil
        let isNewTitle = ExactText(title.text) != ExactText(fullTitle)
        // The tile under the pointer keeps its tooltip, and `updateTitleToolTip` renews it after the layout.
        if label.toolTip != nil, isNewTitle || SwitcherSession.current?.hoveredTarget != element.id { label.toolTip = nil }
        if isNewTitle {
            fullTitle = title.text
            setAccessibilityLabel(fullTitle)
        }
    }

    /// Layout fills every tile with the small icon. An icon as large as a thumbnail costs CoreAnimation a copy on the
    /// main thread at commit, so only a tile about to be seen gets one.
    func showPlaceholderIcon() {
        guard let destination, destination.thumbnail == nil, !thumbnail.isHidden,
              let icon = destination.application.placeholderIcon else { return }
        thumbnail.contents = icon
    }

    func showPendingTitle() {
        guard let pendingTitle, !label.isHidden else { return }
        self.pendingTitle = nil
        label.setTitle(pendingTitle)
    }

    /// Once the tile forgets its window, a close event can no longer find it to release the IOSurface.
    func releaseWindow() {
        guard destination != nil else { return }
        destination = nil
        pendingTitle = nil
        thumbnail.releaseImage()
        appIcon.releaseImage()
    }

    /// Only a hover or the selected App Icons label needs the full title's width.
    private func fullTitleWidth() -> CGFloat {
        if let measuredTitleWidth { return measuredTitleWidth }
        let width = TileTitleView.size(of: fullTitle).width
        measuredTitleWidth = width
        return width
    }

    /// Runs again on every refresh under the pointer, so it leaves an unchanged tooltip alone. AppKit keeps the area the
    /// label had when the tooltip was set, and only clearing it first renews that area (measured on macOS 27.2).
    func updateTitleToolTip() {
        guard !label.isHidden else { return }
        let text = fullTitleWidth() > label.frame.width ? fullTitle : nil
        guard label.toolTip != text || (text != nil && toolTipArea != label.frame.size) else { return }
        if label.toolTip != nil { label.toolTip = nil }
        guard let text else { return }
        label.toolTip = text
        toolTipArea = label.frame.size
    }

    func refreshBadge() {
        guard let destination else { return }
        let badgeText = destination.dockLabel.map(Self.badgeDescription)
        let help = Self.accessibilityHelp(destination.application.localizedName, badgeText)
        if lastAccessibilityHelp != help {
            lastAccessibilityHelp = help
            setAccessibilityHelp(help)
        }
        guard let dockLabel = destination.dockLabel, let badgeText, appIcon.frame.width > 0 else {
            if let visibleBadge { visibleBadge.isHidden = true }
            return
        }
        let badge = badgeView()
        badge.setText(dockLabel)
        badge.setAccessibilityLabel(badgeText)
        let largeIcon = Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex) == .appIcons && Appearance.resolvedSize == .large
        let offset = (appIcon.frame.width * (largeIcon ? 0.03 : 0.05)).rounded()
        let origin = NSPoint(x: appIcon.frame.maxX + offset - badge.frame.width, y: appIcon.frame.minY - offset)
        if badge.frame.origin != origin { badge.frame.origin = origin }
        if badge.isHidden { badge.isHidden = false }
    }

    /// Badge metrics are fixed at construction. Most apps never need a badge.
    private func badgeView() -> TileFontIconView {
        let size = TileFontIconView.badgeBaseSize(forIconSize: appIcon.frame.width)
        if let dockBadge, dockBadge.symbolSize == size { return dockBadge }
        dockBadge?.removeFromSuperview()
        let badge = TileFontIconView(badgeSize: size)
        addSubview(badge)
        Self.disableImplicitLayerAnimations(on: badge)
        badge.shadow = Self.makeShadow(Appearance.imagesShadowColor)
        dockBadge = badge
        return badge
    }

    private func setupView() {
        isHidden = true
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        wantsLayer = true
        layer!.masksToBounds = false // without this, label will be clipped in app-icons style since its larger than its parentView
        setupSharedSubviews()
        applyCurrentStyle(Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex))
    }

    private func setupSharedSubviews() {
        thumbnail.masksToBounds = false // let thumbnail shadows show
        appIconHighlight.isHidden = true
        layer!.addSublayer(appIconHighlight)
        layer!.addSublayer(appIcon)
        // A shortcut can change style while reusing the same tile.
        layer!.addSublayer(thumbnail)
        addSubviews([label, statusIcons])
        // A panel resize can move subviews again after the layout transaction ends.
        TileView.disableImplicitLayerAnimations(on: label)
        TileView.disableImplicitLayerAnimations(on: statusIcons)
        applyShadows()
    }

    /// NSToolTipManager can still call the label, status icons or indicator after a
    /// screen change. Keep those views alive and refresh their appearance in place.
    func reapplyAppearance() {
        statusIcons.reapplyAppearance()
        windowlessIndicator?.reapplyAppearance()
        applyShadows()
        applyCurrentStyle(Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex))
    }

    private func applyShadows() {
        thumbnail.applyShadow(TileView.makeThumbnailShadow(Appearance.imagesShadowColor))
        appIcon.applyShadow(TileView.makeAppIconShadow(Appearance.imagesShadowColor))
        dockBadge?.shadow = TileView.makeShadow(Appearance.imagesShadowColor)
    }

    private static let nullActions: [String: any CAAction] = [
        "position": NSNull(),
        "bounds": NSNull(),
        "frame": NSNull(),
        "hidden": NSNull(),
        "opacity": NSNull(),
        "transform": NSNull(),
    ]
    private static func disableImplicitLayerAnimations(on view: NSView) {
        view.wantsLayer = true
        view.layer?.actions = nullActions
    }

    private func applyCurrentStyle(_ style: AppearanceStylePreference) {
        let iconsOnly = style == .appIcons
        if thumbnail.isHidden != Appearance.hideThumbnails {
            thumbnail.isHidden = Appearance.hideThumbnails
            if thumbnail.isHidden { thumbnail.releaseImage() }
        }
        if statusIcons.isHidden != iconsOnly { statusIcons.isHidden = iconsOnly }
        if label.isHidden != iconsOnly { label.isHidden = iconsOnly }
        label.alignment = iconsOnly ? .center : (App.shared.userInterfaceLayoutDirection == .rightToLeft ? .right : .natural)
    }

    /// The previous style can leave the label to the right of the icon. Set its final frame
    /// under the icon before unhiding it, or AppKit can show one frame in the stale position.
    func showAppIconsLabel() {
        guard label.isHidden || pendingTitle != nil else { return }
        let titleWidth = fullTitleWidth()
        let padding = Appearance.intraCellPadding
        let inset = (Appearance.resolvedSize == .small ? 0 : (Appearance.resolvedSize == .medium ? 1 : 2)) * padding
        let bounds = rowEdges.labelBounds(tileWidth: frame.width, titleWidth: titleWidth,
            viewportWidth: TilesView.thumbnailsWidth, padding: padding, inset: inset)
        let frame = NSRect(x: bounds.x, y: appIcon.frame.maxY + padding * 2, width: bounds.width,
            height: TilesView.layoutCache.labelHeight)
        if label.frame != frame { label.frame = frame }
        label.isHidden = false
        updateTitleToolTip()
        showPendingTitle()
        // Commit the one visible title with the selection ring, without waiting for
        // AppKit's next view update (one refresh later on macOS 27).
        label.displayIfNeeded()
    }

    private func updateImages(_ element: Window, _ layout: Layout) {
        statusIcons.update(
            isHidden: element.isHidden && layout.showStatus,
            isFullscreen: element.isFullscreen && layout.showStatus,
            isMinimized: element.isMinimized && layout.showStatus,
            showSpace: layout.showSpace && !element.isWindowlessApp,
            isOnAllSpaces: element.isOnAllSpaces, spaceIndex: element.spaceIndexes.first)
        if !thumbnail.isHidden {
            if let screenshot = element.thumbnail {
                thumbnail.contentsGravity = .resize
                thumbnail.updateContents(screenshot, layout.thumbnailSize(for: element))
            } else {
                thumbnail.contentsGravity = TileView.placeholderReservesWindowGeometry(element) ? .resizeAspect : .resize
                if element.icon == nil { thumbnail.releaseImage() }
                thumbnail.updateContents(.cgImage(element.icon), layout.thumbnailSize(for: element))
            }
        }
        if element.icon == nil { appIcon.releaseImage() }
        appIcon.updateContents(.cgImage(element.icon), layout.iconSize)
    }

    private func updateAppIconHighlight(_ hasAppMatch: Bool, _ style: AppearanceStylePreference) {
        if appIconHighlight.isHidden == hasAppMatch { appIconHighlight.isHidden = !hasAppMatch }
        if hasAppMatch {
            if style == .appIcons {
                // match the blue focus outline's visual curvature: same cornerRadius/height ratio,
                // applied to our smaller rect (the blue outline uses highlightFrame, which is taller).
                let rect = appIcon.frame.insetBy(dx: -2, dy: -2)
                appIconHighlight.frame = rect
                let blueRatio = Appearance.cellCornerRadius / max(highlightFrame.height, 1)
                appIconHighlight.cornerRadius = rect.height * blueRatio
            } else {
                // icons can be small (thumbnails/titles styles) — scale to icon size and use the
                // squircle curve so the halo matches the macOS app-icon shape at every size.
                let inset = max(2, appIcon.frame.height * 0.06)
                let rect = appIcon.frame.insetBy(dx: -inset, dy: -inset)
                appIconHighlight.frame = rect
                appIconHighlight.cornerRadius = rect.height * 0.3237
            }
            appIconHighlight.backgroundColor = Appearance.tileMatchColor.cgColor
        }
    }

    private func updatePositions(_ layout: Layout) {
        let edge = Appearance.edgeInsetsSize
        let width = layout.width(thumbnailWidth: thumbnail.frame.width)
        let size = NSSize(width: width, height: layout.height)
        if frame.size != size { frame.size = size }
        let iconOnLeft = layout.isLeftToRight || layout.style == .appIcons
        let iconOrigin = NSPoint(x: iconOnLeft ? edge : width - edge - layout.iconSize.width, y: edge)
        if appIcon.frame.origin != iconOrigin { appIcon.frame.origin = iconOrigin }
        if layout.style != .appIcons {
            let labelHeight = TilesView.layoutCache.labelHeight
            let headerHeight = max(layout.iconSize.height, labelHeight)
            let contentWidth = width - edge * 2
            statusIcons.layoutIcons(hWidth: contentWidth, hHeight: headerHeight, edgeInsets: edge)
            let leadingWidth = layout.iconSize.width + Appearance.appIconLabelSpacing
            let labelFrame = NSRect(x: edge + (layout.isLeftToRight ? leadingWidth : statusIcons.totalWidth),
                y: edge + ((headerHeight - labelHeight) / 2).rounded(),
                width: max(0, contentWidth - leadingWidth - statusIcons.totalWidth), height: labelHeight)
            if label.frame != labelFrame { label.frame = labelFrame }
            if layout.style == .thumbnails {
                let origin = NSPoint(x: ((width - thumbnail.frame.width) / 2).rounded(),
                    y: edge + headerHeight + Appearance.intraCellPadding)
                if thumbnail.frame.origin != origin { thumbnail.frame.origin = origin }
            }
        }
        updateWindowlessIndicator(layout.style)
    }

    private func updateWindowlessIndicator(_ style: AppearanceStylePreference) {
        guard destination?.isWindowlessApp == true else {
            if let visibleWindowlessIndicator { visibleWindowlessIndicator.isHidden = true }
            return
        }
        let indicator: WindowlessAppIndicator
        if let windowlessIndicator {
            indicator = windowlessIndicator
            indicator.reapplyAppearance()
        } else {
            indicator = WindowlessAppIndicator(tooltip: Self.noOpenWindowToolTip)
            setSubviewAbove(indicator)
            Self.disableImplicitLayerAnimations(on: indicator)
            windowlessIndicator = indicator
        }
        let anchor = style == .thumbnails ? thumbnail.frame : appIcon.frame
        let size = indicator.frame.size
        indicator.frame.origin = NSPoint(x: (anchor.midX - size.width / 2).rounded(),
            y: (anchor.maxY - size.height + (style == .titles ? 5 : 10)).rounded())
        indicator.isHidden = false
    }

    private static func placeholderReservesWindowGeometry(_ element: Window) -> Bool {
        ThumbnailLayout.reservesWindowGeometry(element.size,
            screenRecordingGranted: ScreenRecordingPermission.status == .granted)
    }

    private static func accessibilityHelp(_ appName: String?, _ badge: String?) -> String {
        guard let badge else { return appName ?? "" }
        return appName.map { $0 + " - " + badge } ?? badge
    }

    private static func badgeDescription(_ dockLabel: String) -> String {
        if let dockLabelInt = Int(dockLabel) {
            return String(format: NSLocalizedString("Red badge with number %@", comment: "VoiceOver description of an app notification badge"), UsageStats.formatCount(dockLabelInt))
        }
        return NSLocalizedString("Red badge", comment: "VoiceOver description of an app notification badge")
    }

    static func makeShadow(_ color: NSColor?) -> NSShadow? {
        let shadow = NSShadow()
        shadow.shadowColor = color
        shadow.shadowOffset = .zero
        shadow.shadowBlurRadius = 1
        return shadow
    }

    static func makeAppIconShadow(_ color: NSColor?) -> NSShadow? {
        guard let color else { return nil }
        let shadow = NSShadow()
        shadow.shadowColor = color.withAlphaComponent(0.4)
        shadow.shadowOffset = NSSize(width: 0.1, height: 1)
        shadow.shadowBlurRadius = 2
        return shadow
    }

    static func makeThumbnailShadow(_ color: NSColor?) -> NSShadow? {
        guard let color else { return nil }
        let shadow = NSShadow()
        shadow.shadowColor = color.withAlphaComponent(0.4)
        shadow.shadowOffset = NSSize(width: 0.8, height: 2.2)
        shadow.shadowBlurRadius = 3
        return shadow
    }

    static func maxThumbnailWidth(_ screen: NSScreen = NSScreen.preferred, _ style: AppearanceStylePreference = Appearance.currentStyle) -> CGFloat {
        return TilesPanel.maxThumbnailsWidth(screen, style) * Appearance.windowMaxWidthInRow - Appearance.interCellPadding * 2
    }

    /// Leave room for roughly 92 lowercase characters in the Titles style.
    static func widthOfComfortableReadability() -> CGFloat {
        TileTitleView.size(of: "abcdefghijklmnopqrstuvwxyz-abcdefghijklmnopqrstuvwxyz-abcdefghijklmnopqrstuvwxyzlmnopqrstuvw").width
    }

    static func minThumbnailWidth(_ screen: NSScreen = NSScreen.preferred, _ style: AppearanceStylePreference = Appearance.currentStyle) -> CGFloat {
        return TilesPanel.maxThumbnailsWidth(screen, style) * Appearance.windowMinWidthInRow - Appearance.interCellPadding * 2
    }

    /// The maximum height that a thumbnail can be drawn
    /// maxThumbnailsHeight = maxThumbnailHeight * rowCount + interCellPadding * (rowCount - 1)
    /// maxThumbnailHeight = (maxThumbnailsHeight - interCellPadding * (rowCount - 1)) / rowCount
    static func maxThumbnailHeight(_ screen: NSScreen = NSScreen.preferred) -> CGFloat {
        return ((TilesPanel.maxThumbnailsHeight(screen) - Appearance.interCellPadding) / Appearance.rowsCount - Appearance.interCellPadding).rounded()
    }

    static func thumbnailLayout(_ screen: NSScreen = NSScreen.preferred, _ style: AppearanceStylePreference = Appearance.currentStyle) -> ThumbnailLayout {
        let insets = 2 * Appearance.edgeInsetsSize
        return ThumbnailLayout(bounds: NSSize(width: maxThumbnailWidth(screen, style) - insets,
            height: maxThumbnailHeight(screen) - insets - Appearance.intraCellPadding - Appearance.iconSize))
    }

    static func iconSize(_ screen: NSScreen = NSScreen.preferred, _ style: AppearanceStylePreference = Appearance.currentStyle) -> NSSize {
        if style == .appIcons {
            let widthMin = TileView.minThumbnailWidth(screen, style)
            let contentWidth = Appearance.iconSize
            let frameWidth = contentWidth + Appearance.edgeInsetsSize * 2
            let width = max(frameWidth, widthMin).rounded()
            if widthMin > frameWidth {
                let iconSize = width - Appearance.edgeInsetsSize * 2
                return NSSize(width: iconSize, height: iconSize)
            }
        }
        return NSSize(width: Appearance.iconSize, height: Appearance.iconSize)
    }

    static func height(_ labelHeight: CGFloat) -> CGFloat {
        if Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex) == .titles {
            return max(TileView.iconSize().height, labelHeight) + Appearance.edgeInsetsSize * 2
        } else if Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex) == .appIcons {
            return TileView.iconSize().height + Appearance.edgeInsetsSize * 2 + Appearance.intraCellPadding * 2 + labelHeight
        }
        return TileView.maxThumbnailHeight()
    }
}
