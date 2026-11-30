import Cocoa

/// The head of Kycle's secondary windows (Feedback, Permissions): the app icon, a title that says what
/// the window is for, and an optional line under it. One shape, so the windows read as one app.
final class WindowHeader: NSStackView {
    static let iconSide = CGFloat(50)
    static let titleFont = NSFont.systemFont(ofSize: 19.5, weight: .semibold)
    let titleLabel = NSTextField(wrappingLabelWithString: "")

    init(title: String, message: String? = nil) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let icon = LightImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.updateContents(.cgImage(App.appIcon), NSSize(width: Self.iconSide, height: Self.iconSide))
        icon.fit(Self.iconSide, Self.iconSide)
        icon.setAccessibilityElement(false)
        titleLabel.stringValue = title
        titleLabel.font = Self.titleFont
        titleLabel.isSelectable = false
        let text = NSStackView(views: [titleLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        if let message {
            let detail = NSTextField(wrappingLabelWithString: message)
            detail.font = .systemFont(ofSize: NSFont.systemFontSize)
            detail.textColor = .secondaryLabelColor
            detail.isSelectable = false
            text.addArrangedSubview(detail)
        }
        addArrangedSubview(icon)
        addArrangedSubview(text)
        spacing = 14
        alignment = .centerY
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Class only supports programmatic initialization")
    }
}
