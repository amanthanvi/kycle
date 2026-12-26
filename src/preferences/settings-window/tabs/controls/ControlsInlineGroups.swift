import Cocoa

/// The two groups under the shortcut editor in Controls: the keys that act while the switcher is
/// open, and the other ways to select windows. The less common actions sit behind a disclosure row,
/// which opens by itself when a Settings search matches one of them.
enum ControlsInlineGroups {
    static let whileOpenTitle = NSLocalizedString("While the switcher is open", comment: "Settings > Controls: title of the group of shortcuts that only work while the switcher is on screen")
    static let moreActionsLabel = NSLocalizedString("More actions", comment: "Settings > Controls: a disclosure row that reveals the less common shortcuts")
    private static let labelSearchHint = NSLocalizedString("Show the search hint", comment: "")
    private static let additionalTitle = NSLocalizedString("Additional controls", comment: "")
    private static let labelArrows = NSLocalizedString("Select windows using arrow keys", comment: "")
    private static let labelVim = NSLocalizedString("Select windows using vim keys", comment: "")
    private static let labelMouse = NSLocalizedString("Select windows on mouse hover", comment: "")
    private static let labelCursorFollow = NSLocalizedString("Cursor follows focus", comment: "")
    private static let labelTrackpad = NSLocalizedString("Trackpad haptic feedback", comment: "")
    /// The search hint switch goes right after the Search key it describes.
    static let commonActions = ["focusWindowShortcut", "previousWindowShortcut", "cancelShortcut", "searchShortcut", "closeWindowShortcut"]
    static let moreActions = ["minDeminWindowShortcut", "toggleFullscreenWindowShortcut", "quitAppShortcut", "hideShowAppShortcut"]

    private static var moreActionsRows = [TableGroupView.RowInfo]()
    private static weak var moreActionsTable: TableGroupView?
    private static weak var disclosure: NSButton?
    /// Closing a discovery tip turns this off too (`SearchDiscoveryHint`), while a minimized Settings window can exist.
    private(set) static weak var searchHintSwitch: Switch?

    static func makeGroups(width: CGFloat) -> [NSView] {
        [makeWhileOpenGroup(width), makeAdditionalControlsGroup(width)]
    }

    static func cleanup() {
        moreActionsRows.removeAll()
    }

    static func setMoreActionsShown(_ shown: Bool) {
        disclosure?.state = shown ? .on : .off
        disclosure?.setAccessibilityExpanded(shown)
        moreActionsTable?.setRows(moreActionsRows, hidden: !shown)
    }

    private static func makeWhileOpenGroup(_ width: CGFloat) -> TableGroupView {
        let table = TableGroupView(title: whileOpenTitle, width: width)
        commonActions.forEach {
            addRecorderRow(table, $0)
            if $0 == "searchShortcut" {
                let hint = LabelAndControl.makeSwitch("showSearchHint")
                searchHintSwitch = hint
                table.addRow(leftText: labelSearchHint, rightViews: [hint])
            }
        }
        addDisclosureRow(table)
        moreActionsRows = moreActions.map { addRecorderRow(table, $0) }
        moreActionsTable = table
        registerSearchExpansion()
        setMoreActionsShown(false)
        return table
    }

    @discardableResult
    private static func addRecorderRow(_ table: TableGroupView, _ id: String) -> TableGroupView.RowInfo {
        let label = ControlsTab.staticShortcutLabels[id]!
        let recorder = LabelAndControl.makeLabelWithRecorder(label, id, Preferences.shortcut(id), labelPosition: .right)[0]
        return table.addRow(TableGroupView.Row(leftTitle: label, rightViews: [recorder]))
    }

    private static func addDisclosureRow(_ table: TableGroupView) {
        let button = NSButton(title: "", target: nil, action: nil)
        button.bezelStyle = .disclosure
        button.setButtonType(.pushOnPushOff)
        button.setAccessibilityLabel(moreActionsLabel)
        button.onAction = { setMoreActionsShown(($0 as? NSButton)?.state == .on) }
        disclosure = button
        let label = TableGroupView.makeText(moreActionsLabel)
        label.setAccessibilityElement(false) // the disclosure button already says it
        table.addRow(leftViews: [button, label], onClick: { _, _ in
            setMoreActionsShown(disclosure?.state != .on)
        }, onMouseEntered: { _, _ in })
    }

    /// A query that matches a collapsed action opens the disclosure, so its row (highlighted like any
    /// other) is shown, and counts like any other match when Settings scrolls to the section's first one.
    /// Clearing the query leaves it open.
    private static func registerSearchExpansion() {
        let labels = moreActions.compactMap { ControlsTab.staticShortcutLabels[$0] }
        SettingsSearchIndex.registerTarget(SettingsSearchHighlightTarget({ query in
            labels.contains(where: query.matches)
        }, {
            setMoreActionsShown(true)
        }, {}))
    }

    private static func makeAdditionalControlsGroup(_ width: CGFloat) -> TableGroupView {
        let arrows = LabelAndControl.makeSwitch("arrowKeysEnabled", extraAction: ControlsTab.arrowKeysEnabledCallback)
        let vim = LabelAndControl.makeSwitch("vimKeysEnabled", extraAction: ControlsTab.vimKeysEnabledCallback)
        ControlsTab.arrowKeysCheckbox = arrows
        ControlsTab.vimKeysCheckbox = vim
        let table = TableGroupView(title: additionalTitle, width: width)
        table.addRow(leftText: labelArrows, rightViews: [arrows])
        table.addRow(leftText: labelVim, rightViews: [vim])
        table.addRow(leftText: labelMouse, rightViews: [LabelAndControl.makeSwitch("mouseHoverEnabled")])
        table.addRow(leftText: labelCursorFollow, rightViews: [LabelAndControl.makeDropdown("cursorFollowFocus", CursorFollowFocus.allCases)])
        table.addRow(leftText: labelTrackpad, rightViews: [LabelAndControl.makeSwitch("trackpadHapticFeedbackEnabled")])
        return table
    }
}
