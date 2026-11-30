import Cocoa

class AnimationsSheet: SheetWindow {
    private static let title = NSLocalizedString("Animations", comment: "")
    private static let labelDelay = NSLocalizedString("Delay before the switcher appears", comment: "Settings > Appearance > Animations: a slider in milliseconds")
    private static let labelFadeOut = NSLocalizedString("Fade out the switcher when it closes", comment: "Settings > Appearance > Animations: a switch")
    private static let labelFadeIn = NSLocalizedString("Fade in the window preview", comment: "Settings > Appearance > Animations: a switch. The preview is the full-size image of the selected window")

    /// Pre-build search index for the open-button. See `SettingsSearchIndex.sheetSearchableStrings`.
    static let searchableStrings: [String] = [title, labelDelay, labelFadeOut, labelFadeIn]

    override func makeContentView() -> NSView {
        let table = TableGroupView(title: Self.title, width: SheetWindow.width)
        let slider = LabelAndControl.makeLabelWithSlider("", "windowDisplayDelay", 0, 900, 19, true, "ms", width: 180)
        let rule = slider[1]
        let indicator = slider[2] as! NSTextField
        indicator.alignment = .right
        indicator.fit(56, indicator.fittingSize.height)
        table.addRow(leftText: Self.labelDelay, rightViews: [rule, indicator])
        table.addRow(leftText: Self.labelFadeOut, rightViews: LabelAndControl.makeSwitch("fadeOutAnimation"))
        table.addRow(leftText: Self.labelFadeIn, rightViews: LabelAndControl.makeSwitch("previewFadeInAnimation"))
        return table
    }
}
