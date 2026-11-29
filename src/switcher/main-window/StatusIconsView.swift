import Cocoa

class StatusIconsView: FlippedView {
    struct Icon {
        /// A system symbol name
        var symbol: String
        var tooltip: String?
        var visible = false
    }

    static let spaceIdx = 0
    static let hiddenIdx = 1
    static let fullscreenIdx = 2
    static let minimizedIdx = 3

    private static let defaultSymbols: [(String, String?)] = [
        (symbolForSpace(0), nil),
        (Symbols.circledSlashSign.rawValue, NSLocalizedString("App is hidden", comment: "")),
        (Symbols.circledPlusSign.rawValue, NSLocalizedString("Window is fullscreen", comment: "")),
        (Symbols.circledMinusSign.rawValue, NSLocalizedString("Window is minimized", comment: "")),
    ]
    /// The symbols `TilesView` renders ahead of the first summon: every status icon, with Spaces up to 19.
    static let commonSymbols = defaultSymbols.map { $0.0 } + [Symbols.circledAsterisk.rawValue] + (1...19).map { symbolForSpace($0) }

    var icons: [Icon]
    private var visibleCount = 0
    private var tooltipsDirty = true
    private var tooltipStrings: [NSView.ToolTipTag: String] = [:]
    /// Single-character cell size, recomputed on appearance changes for the layout cache
    var iconCellSize: NSSize

    // periphery:ignore - AppKit private overrides, found by the ObjC runtime rather than called
    @objc func _windowChangedKeyState() {}
    // periphery:ignore - AppKit private overrides, found by the ObjC runtime rather than called
    @objc func _layoutSubtreeWithOldSize(_ oldSize: NSSize) {}

    convenience init() {
        self.init(frame: .zero)
    }

    override init(frame: NSRect) {
        icons = Self.defaultSymbols.map { Icon(symbol: $0.0, tooltip: $0.1) }
        iconCellSize = InlineSymbolLayout.cached(fontHeight: Appearance.fontHeight).cellSize
        super.init(frame: frame)
    }

    /// Re-apply appearance-baked metrics so a recycled instance survives an appearance change
    /// without being reallocated (which would free this tooltip owner; see TileView.reapplyAppearance).
    func reapplyAppearance() {
        iconCellSize = InlineSymbolLayout.cached(fontHeight: Appearance.fontHeight).cellSize
        tooltipsDirty = true
    }

    required init?(coder: NSCoder) { fatalError() }

    var totalWidth: CGFloat { CGFloat(visibleCount) * TilesView.layoutCache.iconWidth }

    func update(isHidden: Bool, isFullscreen: Bool, isMinimized: Bool, showSpace: Bool) {
        icons[Self.hiddenIdx].visible = isHidden
        icons[Self.fullscreenIdx].visible = isFullscreen
        icons[Self.minimizedIdx].visible = isMinimized
        icons[Self.spaceIdx].visible = showSpace
        visibleCount = icons.count(where: { $0.visible })
    }

    func setSpaceStar() {
        icons[Self.spaceIdx].symbol = Symbols.circledAsterisk.rawValue
        icons[Self.spaceIdx].tooltip = NSLocalizedString("Window is on every Space", comment: "")
    }

    func setSpaceNumber(_ number: Int) {
        icons[Self.spaceIdx].symbol = Self.symbolForSpace(number)
        icons[Self.spaceIdx].tooltip = String(format: NSLocalizedString("Window is on Space %d", comment: ""), number)
    }

    /// SF Symbols has circled numbers from 0 to 50; `TileView` shows Spaces past 30 as on every Space.
    static func symbolForSpace(_ number: Int) -> String {
        "\(number).circle"
    }

    var spaceVisible: Bool { icons[Self.spaceIdx].visible }

    func layoutIcons(hWidth: CGFloat, hHeight: CGFloat, edgeInsets: CGFloat) {
        let indicatorSpace = totalWidth
        assignIfDifferent(&frame.size.width, indicatorSpace)
        assignIfDifferent(&frame.size.height, hHeight)
        let isLTR = App.shared.userInterfaceLayoutDirection == .leftToRight
        assignIfDifferent(&frame.origin.x, isLTR ? edgeInsets + hWidth - indicatorSpace : edgeInsets)
        assignIfDifferent(&frame.origin.y, edgeInsets)
        tooltipsDirty = true
        needsDisplay = true
    }

    func ensureTooltipsInstalled() {
        guard tooltipsDirty else { return }
        tooltipsDirty = false
        removeAllToolTips()
        tooltipStrings.removeAll()
        forEachVisibleIcon { icon, rect in
            guard let tooltip = icon.tooltip else { return }
            tooltipStrings[addToolTip(rect, owner: self, userData: nil)] = tooltip
        }
    }

    /// The tooltip rects and the glyphs must land in the same slots, so both get their geometry
    /// here: icons fill from the trailing edge inwards, one `iconWidth` cell each.
    private func forEachVisibleIcon(_ body: (Icon, NSRect) -> Void) {
        let iconWidth = TilesView.layoutCache.iconWidth
        let iconHeight = TilesView.layoutCache.iconHeight
        let isLTR = App.shared.userInterfaceLayoutDirection == .leftToRight
        let yOffset = ((frame.height - iconHeight) / 2).rounded()
        var offset = CGFloat(0)
        for icon in icons {
            guard icon.visible else { continue }
            offset += iconWidth
            let x = isLTR ? frame.width - offset : offset - iconWidth
            body(icon, NSRect(x: x, y: yOffset, width: iconWidth, height: iconHeight))
        }
    }

    // periphery:ignore - NSViewToolTipOwner, called by AppKit through the ObjC runtime
    @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        return tooltipStrings[tag] ?? ""
    }

    override func draw(_ dirtyRect: NSRect) {
        guard visibleCount > 0, let context = NSGraphicsContext.current else { return }
        let layout = InlineSymbolLayout.cached(fontHeight: Appearance.fontHeight)
        let tint = InlineSymbolCache.Tint(Appearance.fontColor)
        forEachVisibleIcon { icon, rect in
            InlineSymbolCache.draw(icon.symbol, layout: layout, tint: tint, cellOrigin: rect.origin, in: context)
        }
    }
}
