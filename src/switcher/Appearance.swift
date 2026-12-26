import Cocoa

class Appearance {
    // size
    static var resolvedSize = AppearanceSizePreference.medium
    static var hideThumbnails = Bool(false)
    static var windowPadding = CGFloat(1000)
    static var windowCornerRadius = CGFloat(1000)
    static var cellCornerRadius = CGFloat(1000)
    static var edgeInsetsSize = CGFloat(1000)
    static var maxWidthOnScreen = CGFloat(1000)
    static var rowsCount = CGFloat(1000)
    static var iconSize = CGFloat(1000)
    static var fontHeight = CGFloat(3)
    static var font = NSFont.systemFont(ofSize: fontHeight)
    static var windowMinWidthInRow = CGFloat(1000)
    static var windowMaxWidthInRow = CGFloat(1000)

    // size: constants
    static let maxHeightOnScreen = CGFloat(0.8)
    static let interCellPadding = CGFloat(1)
    static let intraCellPadding = CGFloat(5)
    static let appIconLabelSpacing = CGFloat(2)

    // theme
    static var fontColor = NSColor.red
    static var imagesShadowColor = NSColor.red // for icon, thumbnail and windowless images
    static var material = LegacyMaterial.ultraDark
    static var selectedHighlight = TileHighlightStyle.of(isTitles: false, isSelected: true, increaseContrast: false)
    static var hoveredHighlight = TileHighlightStyle.of(isTitles: false, isSelected: false, increaseContrast: false)
    /// Resolved once per summon against the panel's appearance, so a selection move only assigns them.
    static var accentColor = NSColor.controlAccentColor.cgColor
    static var hoveredRingColor = NSColor.controlAccentColor.cgColor
    static var selectedFillColor = NSColor.clear.cgColor
    static var innerStrokeColor = NSColor.labelColor.cgColor
    /// Clear glass borrows the desktop's brightness, even when it conflicts with the
    /// panel theme. Give the selected title a local background in the panel's theme.
    private(set) static var glassTitleBackground: NSColor?

    // theme: constants
    static var enablePanelShadow = true
    static let searchMatchHighlightColor = NSColor.systemYellow.withAlphaComponent(0.76)
    static let searchMatchForegroundColor = NSColor(calibratedWhite: 0.08, alpha: 1)
    private(set) static var tileMatchColor = searchMatchHighlightColor

    static var currentStyle: AppearanceStylePreference { Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex) }
    private static var currentSize: AppearanceSizePreference { Preferences.effectiveAppearanceSize(SwitcherSession.activeShortcutIndex) }
    static var currentTheme: AppearanceThemePreference {
        let theme = Preferences.effectiveAppearanceTheme(SwitcherSession.activeShortcutIndex)
        return theme == .system ? NSAppearance.currentDrawing().getThemeName() : theme
    }

    static func update() {
        updateSize()
        updateTheme()
    }

    private static func updateSize() {
        applySize(currentSize, currentStyle, NSScreen.preferred)
        updateFont()
    }

    static func applySize(_ size: AppearanceSizePreference) {
        resolvedSize = size
        applyConcreteSize(size, currentStyle, NSScreen.preferred)
        updateFont()
    }

    /// Tries every shortcut's sizes on every screen, then puts back those of the active shortcut.
    static func forEachShortcutAndScreen(_ body: (AppearanceStylePreference, NSScreen) -> Void) {
        for screen in NSScreen.screens {
            for shortcut in 0...Preferences.maxShortcutCount {
                let style = Preferences.effectiveAppearanceStyle(shortcut)
                applySize(Preferences.effectiveAppearanceSize(shortcut), style, screen)
                body(style, screen)
            }
        }
        applySize(currentSize, currentStyle, NSScreen.preferred)
    }

    private static func applySize(_ size: AppearanceSizePreference, _ style: AppearanceStylePreference, _ screen: NSScreen) {
        maxWidthOnScreen = AppearanceTestable.comfortableWidth(screen.physicalSize().map { $0.width })
        resolvedSize = size == .auto ? .large : size
        applyConcreteSize(resolvedSize, style, screen)
    }

    private static func applyConcreteSize(_ size: AppearanceSizePreference, _ style: AppearanceStylePreference, _ screen: NSScreen) {
        if style == .appIcons {
            appIconsSize(size)
        } else if style == .titles {
            titlesSize(size)
        } else {
            thumbnailsSize(screen, size)
        }
    }

    private static func updateTheme() {
        if currentTheme == .dark {
            darkTheme()
        } else {
            lightTheme()
        }
        updateHighlight()
        // for Liquid Glass, we don't want a shadow around the panel
        if #available(macOS 26.0, *), currentStyle == .appIcons && LiquidGlass.canUsePrivateLook {
            enablePanelShadow = false
            let backing: NSColor = currentTheme == .dark ? .black : .white
            glassTitleBackground = backing.withAlphaComponent(shouldIncreaseContrast ? 1 : 0.76)
        } else {
            enablePanelShadow = true
            glassTitleBackground = nil
        }
    }

    private static func thumbnailsSize(_ screen: NSScreen, _ size: AppearanceSizePreference) {
        let isHorizontalScreen = screen.isHorizontal()
        hideThumbnails = false
        windowPadding = 18
        windowCornerRadius = 23
        cellCornerRadius = 10
        edgeInsetsSize = 12
        if #available(macOS 26.0, *) {
            windowPadding = 28
            windowCornerRadius = 43
            cellCornerRadius = 18
        }
        switch size {
            case .small:
                rowsCount = isHorizontalScreen ? 5 : 8
                iconSize = 16
                fontHeight = 13
            case .medium:
                rowsCount = isHorizontalScreen ? 4 : 7
                iconSize = 26
                fontHeight = 14
            case .large, .auto:
                rowsCount = isHorizontalScreen ? 3 : 6
                iconSize = 28
                fontHeight = 16
        }
        let tilesPanelRatio = (screen.frame.width * maxWidthOnScreen) / (screen.frame.height * maxHeightOnScreen)
        (windowMinWidthInRow, windowMaxWidthInRow) = AppearanceTestable.goodValuesForThumbnailsWidthMinMax(tilesPanelRatio, rowsCount)
    }

    private static func appIconsSize(_ size: AppearanceSizePreference) {
        hideThumbnails = true
        windowPadding = 25
        windowCornerRadius = 23
        cellCornerRadius = 10
        edgeInsetsSize = 5
        if #available(macOS 26.0, *) {
            edgeInsetsSize = 6
        }
        windowMinWidthInRow = 0.04
        windowMaxWidthInRow = 0.3
        rowsCount = 1
        switch size {
            case .small:
                iconSize = 70
                fontHeight = 13
                if #available(macOS 26.0, *) {
                    windowCornerRadius = 50
                    cellCornerRadius = 24
                }
            case .medium:
                iconSize = 110
                fontHeight = 14
                if #available(macOS 26.0, *) {
                    windowCornerRadius = 55
                    cellCornerRadius = 35
                }
            case .large, .auto:
                windowPadding = 28
                iconSize = 150
                fontHeight = 16
                if #available(macOS 26.0, *) {
                    windowCornerRadius = 75
                    cellCornerRadius = 45
                }
        }
    }

    private static func titlesSize(_ size: AppearanceSizePreference) {
        hideThumbnails = true
        windowPadding = 18
        windowCornerRadius = 23
        cellCornerRadius = 10
        edgeInsetsSize = 7
        windowMinWidthInRow = 0.6
        windowMaxWidthInRow = 0.9
        rowsCount = 1
        switch size {
            case .small:
                iconSize = 18
                fontHeight = 13
            case .medium:
                iconSize = 24
                fontHeight = 14
            case .large, .auto:
                iconSize = 30
                fontHeight = 16
        }
    }

    private static func updateFont() {
        if #available(macOS 26.0, *) {
            font = NSFont.systemFont(ofSize: fontHeight, weight: currentStyle == .appIcons ? .semibold : .medium)
        } else {
            font = NSFont.systemFont(ofSize: fontHeight)
        }
    }

    private static func updateHighlight() {
        let isTitles = currentStyle == .titles
        let increaseContrast = shouldIncreaseContrast
        selectedHighlight = TileHighlightStyle.of(isTitles: isTitles, isSelected: true, increaseContrast: increaseContrast)
        hoveredHighlight = TileHighlightStyle.of(isTitles: isTitles, isSelected: false, increaseContrast: increaseContrast)
        // `cgColor` resolves a dynamic color against `NSAppearance.current`, not the panel's appearance.
        (currentTheme == .dark ? darkPanelAppearance : lightPanelAppearance).performAsCurrentDrawingAppearance {
            let yellow = NSColor.systemYellow.usingColorSpace(.sRGB) ?? .yellow
            tileMatchColor = yellow.withAlphaComponent(increaseContrast ? 1 : 0.84)
            var accent = NSColor.systemAccentColor
            var ringAlpha = CGFloat(1)
            if let rgb = accent.usingColorSpace(.sRGB),
               TileHighlightStyle.isGrey(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent) {
                accent = .labelColor
                ringAlpha = TileHighlightStyle.greyAccentRingAlpha
            }
            accentColor = accent.withAlphaComponent(ringAlpha).cgColor
            hoveredRingColor = accent.withAlphaComponent(ringAlpha * hoveredHighlight.ringAlpha).cgColor
            selectedFillColor = accent.withAlphaComponent(selectedHighlight.fillAlpha).cgColor
            innerStrokeColor = NSColor.labelColor.withAlphaComponent(TileHighlightStyle.innerStrokeAlpha).cgColor
        }
    }

    private static let darkPanelAppearance = NSAppearance(named: .vibrantDark)!
    private static let lightPanelAppearance = NSAppearance(named: .vibrantLight)!

    private static var shouldIncreaseContrast: Bool {
        #if DEBUG
        if qaIncreaseContrast { return true }
        #endif
        return NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }

    #if DEBUG
    /// `--qa-increase-contrast`: draw the switcher as Increase Contrast does, without changing the system setting.
    private static let qaIncreaseContrast = CommandLine.arguments.contains("--qa-increase-contrast")
    #endif

    private static func lightTheme() {
        fontColor = .black.withAlphaComponent(0.8)
        imagesShadowColor = .gray.withAlphaComponent(0.8)
        material = LegacyMaterial.mediumLight
    }

    private static func darkTheme() {
        fontColor = .white.withAlphaComponent(0.85)
        imagesShadowColor = .gray.withAlphaComponent(0.8)
        material = LegacyMaterial.dark
    }
}

/// The only `NSVisualEffectView.Material` values that pin light or dark explicitly. Deprecated in
/// 10.14 in favour of semantic materials, which we can't use: those follow the view's
/// `NSAppearance`, whereas our theme comes from the user's own preference (see `updateTheme`).
/// Referenced by rawValue because naming the cases trips `SWIFT_TREAT_WARNINGS_AS_ERRORS`.
enum LegacyMaterial {
    static let dark = NSVisualEffectView.Material(rawValue: 2)!
    static let mediumLight = NSVisualEffectView.Material(rawValue: 8)!
    static let ultraDark = NSVisualEffectView.Material(rawValue: 9)!
}
