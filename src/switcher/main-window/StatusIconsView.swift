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
    private var lastDrawing: StatusIconsDrawing?
    private var tooltipStrings: [NSView.ToolTipTag: String] = [:]
    // periphery:ignore - AppKit private overrides, found by the ObjC runtime rather than called
    @objc func _windowChangedKeyState() {}
    // periphery:ignore - AppKit private overrides, found by the ObjC runtime rather than called
    @objc func _layoutSubtreeWithOldSize(_ oldSize: NSSize) {}

    convenience init() {
        self.init(frame: .zero)
    }

    override init(frame: NSRect) {
        icons = Self.defaultSymbols.map { Icon(symbol: $0.0, tooltip: $0.1) }
        super.init(frame: frame)
    }

    /// The tooltip rectangles and the pixels both depend on the current appearance.
    func reapplyAppearance() {
        tooltipsDirty = true
        lastDrawing = nil
    }

    required init?(coder: NSCoder) { fatalError() }

    var totalWidth: CGFloat { CGFloat(visibleCount) * TilesView.layoutCache.iconWidth }

    func update(isHidden: Bool, isFullscreen: Bool, isMinimized: Bool, showSpace: Bool,
                isOnAllSpaces: Bool, spaceIndex: Int?) {
        icons[Self.hiddenIdx].visible = isHidden
        icons[Self.fullscreenIdx].visible = isFullscreen
        icons[Self.minimizedIdx].visible = isMinimized
        let hasSpace = showSpace && (isOnAllSpaces || spaceIndex != nil)
        icons[Self.spaceIdx].visible = hasSpace
        visibleCount = icons.count(where: { $0.visible })
        guard hasSpace else { return }
        if let spaceIndex, !isOnAllSpaces {
            setSpaceNumber(spaceIndex)
        } else {
            setSpaceStar()
        }
    }

    private func setSpaceStar() {
        icons[Self.spaceIdx].symbol = Symbols.circledAsterisk.rawValue
        icons[Self.spaceIdx].tooltip = NSLocalizedString("Window is on every Space", comment: "")
    }

    private func setSpaceNumber(_ number: Int) {
        icons[Self.spaceIdx].symbol = number <= 30 ? Self.symbolForSpace(number) : Symbols.circledAsterisk.rawValue
        icons[Self.spaceIdx].tooltip = String(format: NSLocalizedString("Window is on Space %d", comment: ""), number)
    }

    /// SF Symbols has circled numbers from 0 to 50. Spaces past 30 use the all-Spaces star.
    static func symbolForSpace(_ number: Int) -> String {
        "\(number).circle"
    }

    func layoutIcons(hWidth: CGFloat, hHeight: CGFloat, edgeInsets: CGFloat) {
        let indicatorSpace = totalWidth
        let isLTR = App.shared.userInterfaceLayoutDirection == .leftToRight
        let x = isLTR ? edgeInsets + hWidth - indicatorSpace : edgeInsets
        let rect = NSRect(x: x, y: edgeInsets, width: indicatorSpace, height: hHeight)
        if frame != rect { frame = rect }
        tooltipsDirty = true
        let drawing = StatusIconsDrawing(symbols: icons.filter { $0.visible }.map { $0.symbol }, size: rect.size,
            cellSize: NSSize(width: TilesView.layoutCache.iconWidth, height: TilesView.layoutCache.iconHeight),
            fontHeight: Appearance.fontHeight, color: Appearance.fontColor, isLeftToRight: isLTR)
        guard drawing != lastDrawing else { return }
        lastDrawing = drawing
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
