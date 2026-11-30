import Cocoa

/// Draws the selection and hover rings under the tiles (`TileHighlightStyle`). Each ring is a plain border
/// on a leaf layer, moved by assigning its frame, so a selection move costs no offscreen pass and no animation.
class TileUnderLayer: CALayer {
    let focusedLayer = noAnimation { CALayer() }
    let hoveredLayer = noAnimation { CALayer() }
    /// Increase Contrast only: a thin stroke just inside the selection ring.
    let innerStrokeLayer = noAnimation { CALayer() }

    override init() {
        super.init()
        delegate = NoAnimationDelegate.shared
        for highlightLayer in [focusedLayer, hoveredLayer] {
            highlightLayer.isHidden = true
            addSublayer(highlightLayer)
        }
        focusedLayer.addSublayer(innerStrokeLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateHighlight(focusedView: TileView?, hoveredView: TileView?) {
        updateLayer(focusedLayer, for: focusedView, Appearance.selectedHighlight, Appearance.accentColor, Appearance.selectedFillColor)
        updateLayer(hoveredLayer, for: hoveredView, Appearance.hoveredHighlight, Appearance.hoveredRingColor, nil)
        updateInnerStroke()
    }

    private func updateLayer(_ highlightLayer: CALayer, for view: TileView?, _ style: TileHighlightStyle, _ ringColor: CGColor, _ fillColor: CGColor?) {
        guard let view, view.frame != .zero else {
            highlightLayer.isHidden = true
            return
        }
        let hf = view.highlightFrame
        highlightLayer.frame = CGRect(x: view.frame.origin.x + hf.origin.x, y: view.frame.origin.y + hf.origin.y,
            width: hf.width, height: hf.height)
        highlightLayer.cornerRadius = Appearance.cellCornerRadius
        highlightLayer.backgroundColor = style.fillAlpha > 0 ? fillColor : nil
        highlightLayer.borderColor = ringColor
        highlightLayer.borderWidth = style.ringWidth
        highlightLayer.isHidden = false
    }

    private func updateInnerStroke() {
        let style = Appearance.selectedHighlight
        innerStrokeLayer.isHidden = style.innerStrokeWidth == 0
        guard !innerStrokeLayer.isHidden else { return }
        innerStrokeLayer.frame = focusedLayer.bounds.insetBy(dx: style.ringWidth, dy: style.ringWidth)
        innerStrokeLayer.cornerRadius = max(0, Appearance.cellCornerRadius - style.ringWidth)
        innerStrokeLayer.borderColor = Appearance.innerStrokeColor
        innerStrokeLayer.borderWidth = style.innerStrokeWidth
    }
}
