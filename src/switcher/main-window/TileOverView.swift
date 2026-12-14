import Cocoa

class TileOverView: FlippedView {
    var quitButton = TrafficLightButton(.quit, NSLocalizedString("Quit app", comment: ""))
    var closeButton = TrafficLightButton(.close, NSLocalizedString("Close window", comment: ""))
    var minimizeButton = TrafficLightButton(.miniaturize, NSLocalizedString("Minimize or restore window", comment: ""))
    var maximizeButton = TrafficLightButton(.fullscreen, NSLocalizedString("Enter or exit full screen", comment: ""))
    var isShowingWindowControls = false
    weak var scrollView: ScrollView?
    var previousTarget: TileView?
    private var previousHoveredButton: TrafficLightButton?

    var windowControlButtons: [TrafficLightButton] { [quitButton, closeButton, minimizeButton, maximizeButton] }

    // periphery:ignore - AppKit private overrides, found by the ObjC runtime rather than called
    @objc func _windowChangedKeyState() {}
    // periphery:ignore - AppKit private overrides, found by the ObjC runtime rather than called
    @objc func _layoutSubtreeWithOldSize(_ oldSize: NSSize) {}

    convenience init() {
        self.init(frame: .zero)
        wantsLayer = true
        layer!.masksToBounds = false
        for button in windowControlButtons {
            addSubview(button)
            button.isHidden = true
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        findButton(convert(point, from: superview))
    }

    // MARK: - Mouse hover management

    func updateHover(at screenPoint: NSPoint) {
        guard let scrollView, !scrollView.isCurrentlyScrolling, !TilesView.hasMarkedText(), !ContextMenuEvents.isMenuOpen else { return }
        let location = convert(TilesPanel.shared.convertPoint(fromScreen: screenPoint), from: nil)
        updateButtonHover(location)
        let newTarget = SearchDiscoveryHint.shared.contains(screenPoint) ? nil : findTarget(location)
        if let target = newTarget ?? previousTarget {
            let statusFrame = target.convert(target.statusIcons.frame, to: superview)
            if statusFrame.contains(location) {
                target.statusIcons.ensureTooltipsInstalled()
            }
        }
        guard newTarget !== previousTarget else { return }
        moveHover(to: newTarget)
    }

    func moveHover(to newTarget: TileView?) {
        caTransaction {
            if let newTarget {
                hideWindowControls()
                newTarget.mouseMoved()
                showWindowControls(for: newTarget)
            } else {
                resetHoveredWindow()
            }
            previousTarget = newTarget
        }
    }

    /// Find the TrafficLightButton at the given point (in TileOverView's coordinate space)
    func findButton(_ location: NSPoint) -> TrafficLightButton? {
        guard isShowingWindowControls, scrollView?.documentVisibleRect.contains(location) == true else { return nil }
        return windowControlButtons.first { !$0.isHidden && $0.frame.contains(location) }
    }

    private func updateButtonHover(_ location: NSPoint) {
        let newHoveredButton = findButton(location)
        guard newHoveredButton !== previousHoveredButton else { return }
        if let old = previousHoveredButton {
            old.isMouseOver = false
            old.needsDisplay = true
        }
        if let new = newHoveredButton {
            new.isMouseOver = true
            new.needsDisplay = true
        }
        previousHoveredButton = newHoveredButton
    }

    func findTarget(_ location: NSPoint) -> TileView? {
        let rows = TilesView.rows
        let gap = Appearance.interCellPadding
        guard let scrollView, let first = rows.first?.first else { return nil }
        let viewport = TileViewport(scrollView.documentVisibleRect)
        guard let row = viewport.hitRow(at: location, firstTile: first.frame, spacing: gap),
              rows.indices.contains(row) else { return nil }
        let extendsLeft = App.shared.userInterfaceLayoutDirection == .rightToLeft
        return rows[row].first { tile in
            guard tile.destination != nil else { return false }
            let frame = tile.frame
            let x = extendsLeft ? frame.minX - gap : frame.minX
            return location.x >= x && location.x < x + frame.width + gap
        }
    }

    func resetHoveredWindow(redraw: Bool = true) {
        previousTarget = nil
        SwitcherSession.current?.hoveredTarget = nil
        if SwitcherSession.current?.hoveredIndex != nil {
            SwitcherSession.current?.hoveredIndex = nil
            if redraw { TilesView.updateHighlights() }
        }
        hideWindowControls()
    }

    // MARK: - Window controls

    func showWindowControls(for view: TileView) {
        guard Preferences.effectiveAppearanceStyle(SwitcherSession.activeShortcutIndex) == .thumbnails else { hideWindowControls(); return }
        let shouldShow = !Preferences.hideColoredCircles && !Appearance.hideThumbnails
        guard shouldShow, let window = view.destination else { hideWindowControls(); return }
        isShowingWindowControls = true
        for button in windowControlButtons { button.destination = window }
        let thumbnailOrigin = NSPoint(
            x: view.frame.origin.x + view.thumbnail.frame.origin.x,
            y: view.frame.origin.y + view.thumbnail.frame.origin.y
        )
        let thumbnailWidth = view.thumbnail.frame.width
        var xOffset = CGFloat(3)
        var yOffset = CGFloat(2)
        for button in windowControlButtons {
            let shouldHide =
                (button.type == .quit && !window.application.canBeQuit()) ||
                (button.type == .close && !window.canBeClosed()) ||
                ((button.type == .miniaturize || button.type == .fullscreen) && !window.canBeMinDeminOrFullscreened())
            if button.isHidden != shouldHide {
                button.isHidden = shouldHide
                button.needsDisplay = true
            }
            assignIfDifferent(&button.frame.origin, NSPoint(x: thumbnailOrigin.x + xOffset, y: thumbnailOrigin.y + yOffset))
            xOffset += TrafficLightButton.size + TrafficLightButton.spacing
            if xOffset + TrafficLightButton.size > thumbnailWidth {
                xOffset = 3
                yOffset += TrafficLightButton.size + TrafficLightButton.spacing
            }
        }
    }

    func hideWindowControls() {
        guard isShowingWindowControls else { return }
        isShowingWindowControls = false
        if let old = previousHoveredButton {
            old.isMouseOver = false
            previousHoveredButton = nil
        }
        for button in windowControlButtons {
            button.isHidden = true
            button.destination = nil
        }
    }
}
