import Cocoa

class SheetWindow: NSWindow {
    override var canBecomeKey: Bool { true }

    class WindowContentView: NSStackView {
        var separator: NSView!

        init(_ separator: NSView) {
            super.init(frame: .zero)
            self.separator = separator
        }

        required init?(coder: NSCoder) {
            fatalError("Class only supports programmatic initialization")
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            separator.layer?.backgroundColor = NSColor.tableSeparatorColor.cgColor
        }
    }

    static let width = CGFloat(500)
    static let doneButtonTitle = NSLocalizedString("Done", comment: "")
    let separator = NSView()
    var doneButton: NSButton!

    convenience init() {
        self.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        // By default AppKit ignores a quit while a sheet is open, and a restart would leave two Kycles running.
        preventsApplicationTerminationWhenModal = false
        makeDoneButton()
        setupView()
    }

    func setupView() {
        let contentView = makeContentView()
        let view = WindowContentView(separator)
        view.orientation = .vertical
        view.alignment = .centerX
        view.spacing = TableGroupSetView.spacing
        view.addArrangedSubview(contentView)
        contentView.topAnchor.constraint(equalTo: view.topAnchor, constant: TableGroupSetView.padding).isActive = true
        contentView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -TableGroupSetView.padding).isActive = true
        contentView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: TableGroupSetView.padding).isActive = true
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.tableSeparatorColor.cgColor
        view.addArrangedSubview(separator)
        separator.widthAnchor.constraint(equalToConstant: SheetWindow.width + TableGroupSetView.leftRightPadding).isActive = true
        separator.heightAnchor.constraint(equalToConstant: 1).isActive = true
        separator.topAnchor.constraint(equalTo: contentView.bottomAnchor, constant: TableGroupSetView.padding).isActive = true
        view.addArrangedSubview(doneButton)
        doneButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -TableGroupSetView.padding).isActive = true
        doneButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -TableGroupSetView.padding).isActive = true
        self.contentView = view
    }

    func makeContentView() -> NSView {
        return NSView()
    }

    private func makeDoneButton() {
        doneButton = NSButton(title: SheetWindow.doneButtonTitle, target: self, action: #selector(cancel))
        doneButton.keyEquivalent = "\r"
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        doneButton.widthAnchor.constraint(equalToConstant: 70).isActive = true
        doneButton.bezelColor = NSColor.controlAccentColor
    }

    // allow to close with the escape key
    // periphery:ignore:parameters sender - responder-chain signature (Esc closes the sheet)
    @objc func cancel(_ sender: Any?) {
        sheetParent!.endSheet(self)
    }
}

extension NSAlert {
    /// Attaches the alert to `window`, or to the sheet already on it, when it is on screen; otherwise
    /// the alert is app-modal, and the call returns before it opens.
    func present(attachedTo window: NSWindow?, _ completion: @escaping (NSApplication.ModalResponse) -> Void) {
        guard let parent = Self.sheetParent(window) else { return RunLoop.performOutsideMainQueue { completion(self.runModal()) } }
        beginSheetModal(for: parent, completionHandler: completion)
    }

    /// The same, for callers that need the answer before returning: the sheet runs its own modal loop, so never call it
    /// from a main-queue block (`RunLoop.performOutsideMainQueue`).
    /// An aborted loop (`NSApp.abortModal`) answers `.abort`, which no caller treats as a button.
    func runAttached(to window: NSWindow?) -> NSApplication.ModalResponse {
        guard let parent = Self.sheetParent(window) else { return runModal() }
        beginSheetModal(for: parent) { [weak self] response in
            guard NSApp.modalWindow === self?.window else { return }
            NSApp.stopModal(withCode: response)
        }
        return NSApp.runModal(for: self.window)
    }

    private static func sheetParent(_ window: NSWindow?) -> NSWindow? {
        guard var parent = window, parent.isVisible else { return nil }
        while let sheet = parent.attachedSheet { parent = sheet }
        return parent
    }
}
