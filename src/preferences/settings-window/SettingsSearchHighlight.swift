import Cocoa

/// A closure-bag that knows how to test a search query against one specific control's text and
/// apply / clear the yellow search highlight on it. Produced by the `SettingsSearchHighlight`
/// factories below (and those on `SettingsWindow` for the other controls), kept per section by
/// `SettingsSectionSearchContent`, and driven by `SettingsWindow`.
final class SettingsSearchHighlightTarget {
    private let matchRanges: (SettingsSearch) -> [Range<Int>]
    private let applyHighlight: ([Range<Int>]) -> Void
    private let clearHighlight: () -> Void
    /// What the highlight is drawn on, or for a place (`SettingsSearchHighlight.targetOrPlace`) the control it stands
    /// for, which places the match in the section; nil for a target that stands for no view (the one that opens
    /// Controls' "More actions").
    let view: NSView?

    init(_ matchRanges: @escaping (SettingsSearch) -> [Range<Int>], _ applyHighlight: @escaping ([Range<Int>]) -> Void, _ clearHighlight: @escaping () -> Void,
         view: NSView? = nil) {
        self.matchRanges = matchRanges
        self.applyHighlight = applyHighlight
        self.clearHighlight = clearHighlight
        self.view = view
    }

    convenience init(_ hasMatch: @escaping (SettingsSearch) -> Bool, _ applyHighlight: @escaping () -> Void, _ clearHighlight: @escaping () -> Void,
                     view: NSView? = nil) {
        self.init({ query in
            hasMatch(query) ? [0..<1] : []
        }, { _ in
            applyHighlight()
        }, clearHighlight, view: view)
    }

    func hasMatch(_ query: SettingsSearch) -> Bool {
        !matchRanges(query).isEmpty
    }

    func updateHighlight(_ query: SettingsSearch) {
        let ranges = matchRanges(query)
        if ranges.isEmpty {
            clearHighlight()
        } else {
            applyHighlight(ranges)
        }
    }

    func clear() {
        clearHighlight()
    }
}

/// Search-highlight factories + rendering for the *text label* controls (`NSTextField` and
/// `LightLabel`). Apart from `SettingsWindow` so that the views that use them (`TableGroupView.makeText`,
/// `SettingsTextField`) don't depend on the whole settings window, and can be unit-tested without it.
///
/// The other `highlightTarget` overloads (popups, buttons, segmented controls, info popovers)
/// stay on `SettingsWindow`: a button also stands for the text of the sheet it opens, and a segment for
/// the text of its pane, which this file doesn't know.
enum SettingsSearchHighlight {
    private static let highlightLayout = TextKitLayout()
    private static let roundedHighlightLayerName = "settingsSearchRoundedHighlight"
    private static let roundedHighlightCornerRadius = CGFloat(4)
    private static let roundedHighlightHorizontalInset = CGFloat(1.5)
    private static let roundedHighlightVerticalInset = CGFloat(0.8)
    private static let roundedHighlightLeadingTrim = CGFloat(1.4)

    /// `own`, or for a shown control the index records without a highlight of its own (a plain button, a text view) a place:
    /// a target that matches the same text and draws nothing, so `SettingsSectionSearchContent.firstMatch` can still
    /// bring the control into view. Nil when there is no text either.
    static func targetOrPlace(_ own: SettingsSearchHighlightTarget?, for control: NSView, texts: [String]) -> SettingsSearchHighlightTarget? {
        if let own { return own }
        let texts = texts.filter { !$0.isEmpty }
        guard !texts.isEmpty else { return nil }
        return SettingsSearchHighlightTarget({ query in
            texts.contains(where: query.matches)
        }, {}, {}, view: control)
    }

    static func highlightTarget(_ textField: NSTextField) -> SettingsSearchHighlightTarget? {
        guard !textField.stringValue.isEmpty else { return nil }
        // `attributedStringValue` takes precedence over the textField's `textColor` / `font` for
        // rendering. If we bake either into the attributed string at apply time, subsequent
        // changes to the textField's properties (e.g. a row selection toggle swapping textColor
        // white↔dark or font regular↔semibold) don't propagate to the displayed text.
        //
        // Strategy: only attach an attribute to the matched (highlighted) ranges. The rest of
        // the string has no foreground color and no font attribute, so AppKit's NSCell renders
        // those characters using the textField's own `textColor` and `font` — exactly the
        // properties `DynamicColorTextField` and `SidebarListRow.updateStyle` keep current.
        // The layout pass inside `applyRoundedHighlights` does need an explicit font to position
        // the yellow boxes accurately (NSLayoutManager defaults to plain system font otherwise),
        // so we hand it a separate "layout" attributed string with the current font filled in.
        // It only computes positions and never touches the textField, so no display freezing.
        //
        // A field being edited is drawn by its field editor, which has the text as typed so far: it gets no highlight
        // until the edit ends.
        var isHighlighted = false
        return SettingsSearchHighlightTarget({ query in
            query.ranges(in: textField.stringValue)
        }, { ranges in
            guard textField.currentEditor() == nil else { return clearRoundedHighlights(from: textField) }
            let text = textField.stringValue
            let nsRanges = ranges.compactMap { characterRangeToNSRange($0, in: text) }
            let displayString = NSMutableAttributedString(string: text)
            nsRanges.forEach {
                displayString.addAttribute(.foregroundColor, value: Appearance.searchMatchForegroundColor, range: $0)
            }
            textField.attributedStringValue = displayString
            let baseFont = textField.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
            let layoutString = NSMutableAttributedString(string: text, attributes: [.font: baseFont])
            nsRanges.forEach {
                layoutString.addAttribute(.foregroundColor, value: Appearance.searchMatchForegroundColor, range: $0)
            }
            applyRoundedHighlights(to: textField, attributedString: layoutString, ranges: nsRanges)
            isHighlighted = true
        }, {
            guard isHighlighted else { return }
            clearRoundedHighlights(from: textField)
            isHighlighted = false
            guard textField.currentEditor() == nil else { return }
            // Self-assigning stringValue clears the cell's attributedStringValue and switches the
            // textField back to plain rendering driven by `textColor` + `font`.
            textField.stringValue = textField.stringValue
        }, view: textField)
    }

    /// `LightLabel` does its own draw via `NSAttributedString.draw(in:)`, so the search highlight
    /// is just a flag the label reads on its next draw pass — no `attributedStringValue` mutation,
    /// no `CAShapeLayer` overlay machinery (the label renders the yellow backgrounds inline).
    /// Selection-state changes that update `textColor` / `font` propagate naturally since the
    /// label re-evaluates its rendered attributed string on every redraw.
    static func highlightTarget(_ label: LightLabel) -> SettingsSearchHighlightTarget? {
        guard !label.stringValue.isEmpty else { return nil }
        var isHighlighted = false
        return SettingsSearchHighlightTarget({ query in
            query.ranges(in: label.stringValue)
        }, { ranges in
            let text = label.stringValue
            let nsRanges = ranges.compactMap { characterRangeToNSRange($0, in: text) }
            label.applyHighlight(ranges: nsRanges, foregroundColor: Appearance.searchMatchForegroundColor)
            isHighlighted = true
        }, {
            guard isHighlighted else { return }
            label.clearHighlight()
            isHighlighted = false
        }, view: label)
    }

    static func characterRangeToNSRange(_ range: Range<Int>, in text: String) -> NSRange? {
        if range.lowerBound < 0 || range.upperBound > text.count || range.isEmpty { return nil }
        let start = text.index(text.startIndex, offsetBy: range.lowerBound)
        let end = text.index(text.startIndex, offsetBy: range.upperBound)
        return NSRange(start..<end, in: text)
    }

    /// The inline form of the highlight: the yellow box and dark text baked straight into
    /// `attributed`, for text the caller renders itself as an attributed string instead of through
    /// the layer-backed pills above.
    static func applyInlineHighlight(to attributed: NSMutableAttributedString, ranges: [Range<Int>], in text: String) {
        ranges.compactMap { characterRangeToNSRange($0, in: text) }.forEach {
            attributed.addAttribute(.backgroundColor, value: Appearance.searchMatchHighlightColor, range: $0)
            attributed.addAttribute(.foregroundColor, value: Appearance.searchMatchForegroundColor, range: $0)
        }
    }

    /// Where a segmented control draws each segment, in segment order: from the right in a right-to-left layout.
    static func segmentRects(_ control: NSSegmentedControl) -> [CGRect] {
        let segmentCount = control.segmentCount
        if segmentCount <= 0 { return [] }
        let widths = (0..<segmentCount).map { max(control.width(forSegment: $0), 0) }
        let explicitWidthTotal = widths.reduce(0) {
            $0 + ($1 > 0 ? $1 : 0)
        }
        let autoSegmentCount = widths.filter { $0 == 0 }.count
        let autoSegmentWidth = autoSegmentCount > 0 ? max(control.bounds.width - explicitWidthTotal, 0) / CGFloat(autoSegmentCount) : 0
        let rightToLeft = control.userInterfaceLayoutDirection == .rightToLeft
        var currentX = control.bounds.minX
        return widths.enumerated().map { index, width in
            let resolvedWidth = width > 0 ? width : autoSegmentWidth
            let isLastSegment = index == segmentCount - 1
            let segmentWidth = isLastSegment ? max(control.bounds.maxX - currentX, 0) : resolvedWidth
            defer { currentX += segmentWidth }
            let x = rightToLeft ? control.bounds.minX + control.bounds.maxX - currentX - segmentWidth : currentX
            return CGRect(x: x, y: control.bounds.minY, width: segmentWidth, height: control.bounds.height)
        }
    }

    static func clearRoundedHighlights(from view: NSView) {
        view.layer?.sublayers?.filter { $0.name == roundedHighlightLayerName }.forEach { $0.removeFromSuperlayer() }
    }

    static func applyRoundedHighlights(to textField: NSTextField,
                                       attributedString: NSAttributedString,
                                       ranges: [NSRange]) {
        clearRoundedHighlights(from: textField)
        guard !ranges.isEmpty else { return }
        textField.layoutSubtreeIfNeeded()
        let textRect = textDrawingRect(textField)
        guard textRect.width > 0, textRect.height > 0 else { return }
        textField.wantsLayer = true
        highlightLayout.prepare(attributedString, width: textRect.width, lines: textField.maximumNumberOfLines, lineBreakMode: textField.lineBreakMode)
        let horizontalOffset = textRect.minX
        let verticalOffset = textRect.minY + max(0, (textRect.height - highlightLayout.usedRect.height) / 2)
        for range in ranges {
            highlightLayout.forEachRect(in: range) { rect in
                var highlightRect = rect.offsetBy(dx: horizontalOffset, dy: verticalOffset)
                highlightRect = highlightRect.insetBy(dx: -roundedHighlightHorizontalInset, dy: -roundedHighlightVerticalInset)
                highlightRect = leadingTrimmedHighlightRect(highlightRect, textField)
                let layer = noAnimation { CAShapeLayer() }
                layer.name = roundedHighlightLayerName
                layer.fillColor = Appearance.searchMatchHighlightColor.cgColor
                layer.path = CGPath(roundedRect: highlightRect, cornerWidth: roundedHighlightCornerRadius, cornerHeight: roundedHighlightCornerRadius, transform: nil)
                textField.layer?.insertSublayer(layer, at: 0)
            }
        }
    }

    private static func leadingTrimmedHighlightRect(_ rect: CGRect, _ textField: NSTextField) -> CGRect {
        let trimmedWidth = max(rect.width - roundedHighlightLeadingTrim, 0.5)
        if textField.userInterfaceLayoutDirection == .rightToLeft {
            return CGRect(x: rect.minX, y: rect.minY, width: trimmedWidth, height: rect.height)
        }
        return CGRect(x: rect.minX + roundedHighlightLeadingTrim, y: rect.minY, width: trimmedWidth, height: rect.height)
    }

    private static func textDrawingRect(_ textField: NSTextField) -> CGRect {
        textField.cell?.drawingRect(forBounds: textField.bounds) ?? textField.bounds
    }
}
