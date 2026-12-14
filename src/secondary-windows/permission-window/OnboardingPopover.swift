import Cocoa
import ShortcutRecorder

/// A first switch finishes the lesson. Only an explicit request for a style opens Settings.
final class OnboardingPopover: AnchoredPopover, NSPopoverDelegate {
    private static var current: OnboardingPopover?
    static var isInProgress: Bool { current != nil }
    private lazy var flow = OnboardingFlow { [weak self] in self?.finish($0) }
    private var keyMonitor: Any?
    private var isPreview = false

    #if DEBUG
    static func closeForQa() {
        guard let current else { return }
        current.flow.cancel()
        current.releasePopover()
        current.close()
    }

    static func ownsForQa(_ window: NSWindow) -> Bool {
        current?.contentViewController?.view.window === window
    }

    static func showForQa() {
        closeForQa()
        _ = show(preview: true)
    }
    #endif

    static func show(preview: Bool = false) -> Bool {
        guard Menubar.isInitialized, let hold = Preferences.shortcut("holdShortcut"),
              let press = Preferences.shortcut("nextWindowShortcut") else { return false }
        guard current == nil else { return true }
        let popover = OnboardingPopover()
        current = popover
        popover.isPreview = preview
        popover.behavior = .transient
        popover.delegate = popover
        let keys = ShortcutKeys(hold, press)
        popover.present(popover.content(keys), from: Menubar.statusItem, canPresent: { [weak popover] in
            popover?.flow.canPresent == true
        }, onShown: { [weak popover] in
            popover?.monitor(keys)
        })
        return true
    }

    static func switcherWasSummoned(_ discovery: SearchDiscoveryPolicy.Opportunity) {
        current?.flow.switcherWasSummoned(discovery)
    }

    static func switcherDidShowOrDismiss() {
        current?.flow.switcherDidShowOrDismiss()
    }

    func popoverDidClose(_ notification: Notification) {
        flow.dismiss(.done)
    }

    /// A rejected fallback has no window to send didClose. Leave first launch unfinished.
    override func showUnanchored() -> Bool {
        let shown = super.showUnanchored()
        if !shown { releasePopover() }
        return shown
    }

    private func finish(_ exit: OnboardingFlow.Exit) {
        guard Self.current === self else { return }
        releasePopover()
        if isShown || isWaitingForAnchor { close() }
        if !isPreview { Preferences.markSettingsWindowShownOnFirstLaunch() }
        guard exit == .appearance else { return }
        App.showAndCenterSettingsWindow()
        SettingsWindow.shared?.navigateToSection("appearance")
    }

    private func releasePopover() {
        guard Self.current === self else { return }
        Self.current = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        AltTabRunningNotice.obstacleCleared()
    }

    private func monitor(_ keys: ShortcutKeys) {
        guard flow.canPresent else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .keyUp]) { [weak self] event in
            if self?.flow.canPresent == true { keys.refresh(event) }
            return event
        }
    }

    private func content(_ keys: ShortcutKeys) -> NSView {
        let title = NSTextField(labelWithString: NSLocalizedString("Kycle is ready", comment: "Onboarding popover"))
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        let stack = NSStackView(views: [title, keys])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        if Preferences.effectiveShortcutStyle(0) == .focusOnRelease {
            let release = NSTextField(labelWithString: NSLocalizedString("Release to switch windows", comment: "Onboarding popover, release the held key"))
            release.font = .systemFont(ofSize: 13)
            stack.addArrangedSubview(release)
            stack.setCustomSpacing(8, after: keys)
        }
        stack.addArrangedSubview(buttons())
        // A center-aligned stack's fitting width can be just its widest child, even with edgeInsets.
        for view in stack.arrangedSubviews {
            stack.widthAnchor.constraint(greaterThanOrEqualTo: view.widthAnchor, constant: 40).isActive = true
        }
        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: 236).isActive = true
        return stack
    }

    private func buttons() -> NSView {
        let style = NSButton(title: NSLocalizedString("Choose a style", comment: "Onboarding popover, opens Appearance in Settings"), target: nil, action: nil)
        style.onAction = { [weak self] _ in self?.flow.dismiss(.appearance) }
        let done = NSButton(title: NSLocalizedString("Done", comment: ""), target: nil, action: nil)
        done.keyEquivalent = "\r"
        done.onAction = { [weak self] _ in self?.flow.dismiss(.done) }
        let row = NSStackView()
        row.setViews([style, done], in: .center)
        row.spacing = 8
        return row
    }
}

private final class ShortcutKeys: NSGridView {
    private let hold: KeycapView
    private let press: KeycapView

    init(_ holdShortcut: Shortcut, _ pressShortcut: Shortcut) {
        hold = KeycapView(holdShortcut)
        press = KeycapView(pressShortcut)
        super.init(frame: .zero)
        let plus = NSTextField(labelWithString: "+")
        plus.font = .systemFont(ofSize: 15)
        plus.textColor = .secondaryLabelColor
        xPlacement = .center
        yPlacement = .center
        rowSpacing = 4
        columnSpacing = 12
        let holdLabel = caption(NSLocalizedString("hold", comment: "Onboarding popover, above the key to keep down"))
        let pressLabel = caption(NSLocalizedString("press", comment: "Onboarding popover, above the key to press"))
        addRow(with: [holdLabel, NSGridCell.emptyContentView, pressLabel])
        addRow(with: [hold, plus, press])
        let instruction = NSLocalizedString("Keep holding %@ then press %@", comment: "Window switcher shortcut, hold key followed by press key")
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(String(format: instruction, hold.spokenName, press.spokenName))
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) {
        fatalError("Class only supports programmatic initialization")
    }

    private func caption(_ caption: String) -> NSView {
        let label = NSTextField(labelWithString: caption)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        return label
    }

    func refresh(_ event: NSEvent) {
        hold.refresh(event)
        press.refresh(event)
    }
}

private final class KeycapView: NSView {
    private let shortcut: Shortcut
    private var center: NSLayoutConstraint!
    private var isPressed = false

    /// ShortcutRecorder's readable string still renders Tab as ⇥.
    var spokenName: String {
        let modifiers = LiteralModifierFlagsTransformer.shared.transformedValue(NSNumber(value: shortcut.modifierFlags.rawValue)) ?? ""
        guard shortcut.keyCode != .none else { return modifiers }
        let key = shortcut.keyCode == .tab ? "Tab" : LiteralKeyCodeTransformer.shared.transformedValue(NSNumber(value: shortcut.carbonKeyCode)) ?? shortcut.description
        return modifiers.isEmpty ? key : modifiers + " " + key
    }

    init(_ shortcut: Shortcut) {
        self.shortcut = shortcut
        let symbol = shortcut.description
        super.init(frame: .zero)
        let glyph = NSTextField(labelWithString: symbol)
        let names = ["⌘": "command", "⌥": "option", "⌃": "control", "⇧": "shift", "⇥": "tab"]
        let labels = NSStackView(views: [glyph])
        labels.translatesAutoresizingMaskIntoConstraints = false
        labels.orientation = .vertical
        labels.alignment = .centerX
        labels.spacing = 2
        glyph.font = .systemFont(ofSize: symbol == "⇥" ? 19 : 17)
        if let name = names[symbol] {
            let label = NSTextField(labelWithString: name)
            label.font = .systemFont(ofSize: 11)
            labels.addArrangedSubview(label)
        }
        addSubview(labels)
        center = labels.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -1)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(greaterThanOrEqualToConstant: 68),
            heightAnchor.constraint(equalToConstant: 56),
            labels.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 8),
            labels.centerXAnchor.constraint(equalTo: centerXAnchor),
            center,
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Class only supports programmatic initialization")
    }

    func refresh(_ event: NSEvent) {
        let matches = event.modifierFlags.isSuperset(of: shortcut.modifierFlags)
        let down: Bool
        if shortcut.keyCode == .none {
            down = matches
        } else {
            guard event.type != .flagsChanged, shortcut.carbonKeyCode == UInt32(event.keyCode) else { return }
            down = matches && event.type == .keyDown
        }
        guard down != isPressed else { return }
        isPressed = down
        center.constant = down ? 1 : -1
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let edge = NSRect(x: 1, y: 1, width: bounds.width - 2, height: bounds.height - 4)
        NSColor.separatorColor.setFill()
        NSBezierPath(roundedRect: edge, xRadius: 8, yRadius: 8).fill()
        let face = NSBezierPath(roundedRect: edge.offsetBy(dx: 0, dy: isPressed ? 0 : 2), xRadius: 8, yRadius: 8)
        NSColor.controlBackgroundColor.setFill()
        face.fill()
        if isPressed {
            NSColor.controlAccentColor.withAlphaComponent(0.18).setFill()
            face.fill()
        }
        (isPressed ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        face.lineWidth = isPressed ? 2 : 1
        face.stroke()
    }
}
