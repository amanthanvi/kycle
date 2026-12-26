import Cocoa
import Foundation
import Sparkle

enum FeedbackKind: Hashable {
    case bug
    case enhancement
}

private struct Draft {
    var title: String = ""
    var body: String = ""
}

class FeedbackWindow: NSWindow {
    // Counted in UTF-16 code units (`TextArea.maxLength`). The title cap keeps even a fully percent-encoded
    // title within `FeedbackIssueUrl.maxLength`; a body that doesn't fit is cut there, not here.
    static let titleMaxLength = 256
    static let bodyMaxLength = 64 * 1024
    static var shared: FeedbackWindow?
    var kind: FeedbackKind = .bug
    var issueTitle: TextArea!
    var body: TextArea!
    var sendButton: NSButton!
    /// Per-kind in-memory drafts. Survive close/reopen so a half-written report isn't lost when
    /// the user steps away. Kept after the report is handed to GitHub too: a closed browser tab would
    /// otherwise lose the text.
    private var drafts: [FeedbackKind: Draft] = [:]
    /// Tracks whether the visible content is the form (true) or the kind picker (false). Used to
    /// know whether issueTitle / body reflect the current user-visible input.
    private var formIsVisible = false
    /// True from the confirmation until the browser opens. The window stays usable meanwhile, so it must not send twice.
    private var isOpeningIssue = false
    /// Bumped before each Sparkle update check, and again on any window-state change that
    /// invalidates that check (close, reset, user navigating away). The completion closures
    /// captured by the check compare against this generation and no-op on mismatch — that
    /// stops a late-arriving network response from popping a dialog on a closed window or
    /// a reset picker.
    private var updateCheckGeneration: UInt = 0
    private var bugCard: FeedbackKindCard?
    private var enhancementCard: FeedbackKindCard?
    override var canBecomeKey: Bool { SecondaryWindows.canBecomeKey }

    convenience init() {
        self.init(contentRect: .zero, styleMask: [.titled, .miniaturizable, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        setupWindow()
        setFrameAutosaveNameSafely("FeedbackWindow")
        Self.shared = self
        reset()
    }

    /// Returns the window to the kind picker. Drafts are NOT cleared. Any in-flight Sparkle check is invalidated so its late completion can't
    /// surprise the user. Called from init and from `App.showFeedbackPanel` on each reopen.
    func reset() {
        invalidatePendingUpdateCheck()
        captureCurrentDraft()
        kind = .bug
        showKindPicker()
    }

    private func setupWindow() {
        applySecondaryWindowChrome(NSLocalizedString("Send feedback", comment: ""))
    }

    // MARK: - Draft management

    /// Snapshot the currently-edited textareas into `drafts[kind]`. No-op when the kind picker
    /// is visible (issueTitle/body may still be live but they belong to a now-detached form view
    /// — saving them again would be redundant but harmless; we skip for clarity).
    private func captureCurrentDraft() {
        guard formIsVisible, let issueTitle = issueTitle, let body = body else { return }
        drafts[kind] = Draft(title: issueTitle.stringValue, body: body.stringValue)
    }

    // MARK: - Kind picker (state A)

    private func showKindPicker() {
        formIsVisible = false
        let header = WindowHeader(title: NSLocalizedString("Send feedback", comment: ""),
            message: NSLocalizedString("Help improve Kycle", comment: ""))

        let bug = FeedbackKindCard(
            symbol: .ladybug,
            title: NSLocalizedString("Report a bug", comment: ""),
            target: self,
            action: #selector(selectBug))
        let enhancement = FeedbackKindCard(
            symbol: .lightbulb,
            title: NSLocalizedString("Suggest a change", comment: ""),
            target: self,
            action: #selector(selectEnhancement))
        bugCard = bug
        enhancementCard = enhancement

        let cards = NSStackView(views: [bug, enhancement])
        cards.translatesAutoresizingMaskIntoConstraints = false
        cards.spacing = GridView.interPadding
        cards.orientation = .horizontal
        cards.distribution = .fillEqually

        let discussionsLink = HyperlinkLabel(
            NSLocalizedString("View existing discussions", comment: "") + " →",
            Endpoints.repository + "/issues")

        let view = GridView([
            [header],
            [cards],
            [discussionsLink],
        ])
        view.cell(atColumnIndex: 0, rowIndex: 2).xPlacement = .center
        contentView = view.wrappedWithTitlebarPadding()
        setContentSize(contentView!.fittingSize)
    }

    @objc private func selectBug() {
        kind = .bug
        checkForUpdatesAndProceed()
    }

    @objc private func selectEnhancement() {
        kind = .enhancement
        showForm()
    }

    // MARK: - Update check on bug click

    /// Decide whether to show the update alert or the bug form, possibly after a one-time
    /// Sparkle round-trip. The check itself only runs once per app session:
    ///   * cache hit → resolve instantly, no spinner
    ///   * cache miss → morph the bug card into a spinner + "Check for updates…" and wait on
    ///     whichever fires first: Sparkle's delegate callback, or a 5-second timeout
    /// Either branch caches its outcome on `SparkleDelegate.cachedResult`, so subsequent
    /// clicks (this session) skip the spinner entirely. Sparkle's `startUpdater()` is
    /// idempotent — calling it here makes the path work even when the 30-second post-launch
    /// timer hasn't fired yet.
    private func checkForUpdatesAndProceed() {
        guard let controller = App.updaterController, let sparkleDelegate = App.sparkleDelegate else {
            showForm()
            return
        }

        // Cache hit — decide instantly. No card morph, no network call.
        if let cached = sparkleDelegate.cachedResult {
            apply(updateCheckResult: cached)
            return
        }

        controller.startUpdater()
        if controller.updater.sessionInProgress {
            // Another Sparkle check is already running (auto-check, manual check). Don't
            // start a competing one; just fall through. The in-flight check's natural
            // completion will populate the cache for next time.
            showForm()
            return
        }

        updateCheckGeneration &+= 1
        let mine = updateCheckGeneration
        bugCard?.setLoading(NSLocalizedString("Check for updates…", comment: ""))
        enhancementCard?.isEnabled = false

        let proceed: (SparkleDelegate.UpdateCheckResult) -> Void = { [weak self] result in
            guard let self = self, self.updateCheckGeneration == mine else { return }
            self.updateCheckGeneration &+= 1
            sparkleDelegate.onNextCheckCompletion = nil
            self.bugCard?.setNormal()
            self.enhancementCard?.isEnabled = true
            self.apply(updateCheckResult: result)
        }

        sparkleDelegate.onNextCheckCompletion = { result in
            DispatchQueue.main.async { proceed(result) }
        }
        controller.updater.checkForUpdateInformation()

        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            // Timeout fallback. Pre-populate the cache as .upToDate so subsequent clicks
            // this session don't re-spin; if Sparkle's check eventually completes naturally,
            // the delegate callback overwrites this with the real answer.
            if sparkleDelegate.cachedResult == nil {
                sparkleDelegate.cachedResult = .upToDate
            }
            proceed(.upToDate)
        }
    }

    private func apply(updateCheckResult result: SparkleDelegate.UpdateCheckResult) {
        switch result {
        case .updateAvailable(let item): showUpdateAvailableAlert(item: item)
        case .upToDate: showForm()
        }
    }

    private func invalidatePendingUpdateCheck() {
        updateCheckGeneration &+= 1
        App.sparkleDelegate?.onNextCheckCompletion = nil
        bugCard?.setNormal()
        enhancementCard?.isEnabled = true
    }

    // MARK: - Update-available interception

    private func showUpdateAvailableAlert(item: SUAppcastItem) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = NSLocalizedString("A new version of Kycle is available", comment: "")
        let format = NSLocalizedString(
            "You're running v%1$@. v%2$@ is available. The bug you're seeing may already be fixed — please update first and check before reporting.",
            comment: "")
        alert.informativeText = String(format: format, App.displayVersion, item.displayVersionString)
        alert.addButton(withTitle: NSLocalizedString("Update now", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Report on current version", comment: ""))
        alert.present(attachedTo: self) { [weak self] response in
            guard response == .alertFirstButtonReturn else {
                self?.showForm()
                return
            }
            self?.close()
            DispatchQueue.main.async {
                App.updaterController?.checkForUpdates(nil)
            }
        }
    }

    // MARK: - Form (state B)

    private func showForm() {
        formIsVisible = true
        let headerLeft = WindowHeader(title: formTitle(), message: kind == .bug
            ? NSLocalizedString("What happened, and what did you expect?", comment: "")
            : NSLocalizedString("What would make Kycle more useful for you?", comment: ""))

        let goBack = NSButton(title: "← " + NSLocalizedString("Go back", comment: ""), target: self, action: #selector(goBackToPicker))
        goBack.bezelStyle = .recessed
        goBack.setButtonType(.momentaryPushIn)

        let header = NSStackView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.orientation = .horizontal
        header.alignment = .centerY
        header.addView(headerLeft, in: .leading)
        header.addView(goBack, in: .trailing)

        // Form has no Cancel button on purpose: the only ways out are Create (gated by the
        // confirmation alert, whose own Cancel returns here with content intact), the Go back
        // button (returns to the picker, draft preserved), or closing the window (red traffic-
        // light or Escape — also preserves the draft for the next open).
        sendButton = NSButton(title: NSLocalizedString("Create GitHub issue", comment: ""), target: nil, action: #selector(sendCallback))
        sendButton.keyEquivalent = "\r"
        let buttons = StackView([sendButton])
        buttons.spacing = GridView.interPadding

        issueTitle = TextArea(80, 1, titlePlaceholder(), checkEmptyFields, Self.titleMaxLength)
        body = TextArea(80, 12, bodyPlaceholder(), checkEmptyFields, Self.bodyMaxLength)
        // Restore any unsent draft for this kind so the user picks up exactly where they left off.
        if let draft = drafts[kind] {
            issueTitle.stringValue = draft.title
            body.stringValue = draft.body
        }

        let view = GridView([
            [header],
            [NSView()],
            [issueTitle],
            [body],
            [buttons],
        ])
        view.cell(atColumnIndex: 0, rowIndex: 0).xPlacement = .fill
        view.cell(atColumnIndex: 0, rowIndex: 4).xPlacement = .trailing
        contentView = view.wrappedWithTitlebarPadding()
        setContentSize(contentView!.fittingSize)
        checkEmptyFields()
        // Explicit Tab chain: title → body → Create → Go back → title.
        // NSGridView + NSStackView nesting doesn't compute a useful auto-chain across
        // container boundaries; without this, Tab just re-focuses the current field.
        // Disabled views (e.g. sendButton while title/body are empty) are skipped by
        // AppKit automatically, so the cycle gracefully shortens to title → body → Go back.
        issueTitle.nextKeyView = body
        body.nextKeyView = sendButton
        sendButton.nextKeyView = goBack
        goBack.nextKeyView = issueTitle
        makeFirstResponder(issueTitle)
    }

    @objc private func goBackToPicker() {
        captureCurrentDraft()
        showKindPicker()
    }

    private func formTitle() -> String {
        switch kind {
        case .bug: return NSLocalizedString("Report a bug", comment: "")
        case .enhancement: return NSLocalizedString("Suggest a change", comment: "")
        }
    }

    private func titlePlaceholder() -> String {
        switch kind {
        case .bug: return NSLocalizedString("Brief description of the bug", comment: "")
        case .enhancement: return NSLocalizedString("Brief description of the change", comment: "")
        }
    }

    private func bodyPlaceholder() -> String {
        switch kind {
        case .bug: return NSLocalizedString("What did you expect? What happened? Steps to reproduce…", comment: "")
        case .enhancement: return NSLocalizedString("I think the app could be improved with…", comment: "")
        }
    }

    private func checkEmptyFields() {
        let isFilled = !body.stringValue.isEmpty && !issueTitle.stringValue.isEmpty
        sendButton.isEnabled = isFilled && !isOpeningIssue
        sendButton.toolTip = isFilled ? "" : NSLocalizedString("Please fill in the form", comment: "")
    }

    // allow to close with the escape key
    // periphery:ignore - responder-chain target, reached by Esc rather than by a call
    @objc func cancel(_ sender: Any?) {
        close()
    }

    /// Cmd+Return submits even when focus is in the multi-line body field (where plain
    /// Return inserts a newline). Convention: Mail compose, Notes, Linear, Slack — anywhere
    /// you compose multi-paragraph text and need a one-handed keyboard submit.
    /// Running before the field editor sees the key means we don't fight TextArea's
    /// Return → newline behavior; we just add a second submit gesture alongside it.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if formIsVisible,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "\r",
           let sendButton, sendButton.isEnabled {
            sendButton.performClick(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    @objc private func sendCallback() {
        let issue = FeedbackIssueUrl.make(title: issueTitle.stringValue, body: body.stringValue)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = NSLocalizedString("Your browser will open a prefilled GitHub issue.", comment: "")
        alert.informativeText = issue.bodyWasCut
            ? NSLocalizedString("Your report is too long for a link, so it will be cut off there. Your draft goes to GitHub when the page opens, and is published only when you submit it there. Your full report and a debug profile (versions, settings, hardware) will be copied to your clipboard. Paste what you need into the issue if you’re comfortable sharing it.", comment: "")
            : NSLocalizedString("Your draft goes to GitHub when the page opens, and is published only when you submit it there. A debug profile (versions, settings, hardware) will be copied to your clipboard. Paste it into the issue if you’re comfortable sharing it.", comment: "")
        alert.addButton(withTitle: NSLocalizedString("Create GitHub issue", comment: ""))
        let cancelButton = alert.addButton(withTitle: NSLocalizedString("Cancel", comment: ""))
        cancelButton.keyEquivalent = "\u{1b}" // Escape
        // Started here, the slow part of the profile is often ready by the time the user confirms.
        var utilization = ""
        let measurement = DispatchWorkItem { utilization = DebugProfile.resourcesUtilization() }
        DispatchQueue.global(qos: .userInitiated).async(execute: measurement)
        alert.present(attachedTo: self) { [weak self] in
            guard let self, $0 == .alertFirstButtonReturn else { return }
            isOpeningIssue = true
            checkEmptyFields()
            let form = contentView, fullBody = issue.bodyWasCut ? body.stringValue + "\n\n" : ""
            measurement.notify(queue: .main) {
                self.isOpeningIssue = false
                self.copyToClipboard(fullBody + DebugProfile.make(resourcesUtilization: utilization))
                NSWorkspace.shared.open(issue.url)
                // Meanwhile the user may have closed the window, or started another report in it. A minimized window, or
                // one of a hidden app, is not visible but still open.
                let isOpen = self.isVisible || self.isMiniaturized || App.shared.isHidden
                if isOpen && self.contentView === form { self.close() } else if self.formIsVisible { self.checkEmptyFields() }
            }
        }
    }

    private func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    override func close() {
        invalidatePendingUpdateCheck()
        captureCurrentDraft()
        hideAppIfLastWindowIsClosed()
        super.close()
    }
}

// Clickable kind card: icon + bold title inside an NSButton. hitTest is overridden so clicks
// on the inner labels register as a button press rather than being swallowed by the label views.
// Supports a loading state where the icon is replaced by a spinning NSProgressIndicator and the
// title is swapped for a "Check for updates…" style hint — used while the bug-card's pre-form
// Sparkle check is running.
class FeedbackKindCard: NSButton {
    private let iconView: NSView
    private let spinner: NSProgressIndicator
    private let titleLabel: NSTextField
    private let normalTitle: String

    init(symbol: Symbols, title: String, target: AnyObject?, action: Selector) {
        iconView = Self.makeIcon(symbol: symbol)
        let sp = NSProgressIndicator()
        sp.style = .spinning
        sp.controlSize = .regular
        sp.translatesAutoresizingMaskIntoConstraints = false
        sp.isDisplayedWhenStopped = false
        sp.isHidden = true
        spinner = sp

        let label = NSTextField(labelWithString: title)
        label.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        label.alignment = .center
        titleLabel = label
        normalTitle = title

        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        self.target = target
        self.action = action
        bezelStyle = .regularSquare
        isBordered = true
        imagePosition = .noImage
        self.title = ""

        // Fixed-size slot lets the icon and spinner overlap without making the card geometry
        // jump when state changes. 36×36 matches the icon's intrinsic size from makeIcon.
        let iconSlot = NSView()
        iconSlot.translatesAutoresizingMaskIntoConstraints = false
        iconSlot.addSubview(iconView)
        iconSlot.addSubview(spinner)
        NSLayoutConstraint.activate([
            iconSlot.widthAnchor.constraint(equalToConstant: 36),
            iconSlot.heightAnchor.constraint(equalToConstant: 36),
            iconView.centerXAnchor.constraint(equalTo: iconSlot.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconSlot.centerYAnchor),
            spinner.centerXAnchor.constraint(equalTo: iconSlot.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: iconSlot.centerYAnchor),
        ])

        let stack = NSStackView(views: [iconSlot, titleLabel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
            widthAnchor.constraint(equalToConstant: 220),
            heightAnchor.constraint(equalToConstant: 130),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func setLoading(_ text: String) {
        iconView.isHidden = true
        spinner.isHidden = false
        spinner.startAnimation(nil)
        titleLabel.stringValue = text
        isEnabled = false
    }

    func setNormal() {
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        iconView.isHidden = false
        titleLabel.stringValue = normalTitle
        isEnabled = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let hit = super.hitTest(point), hit === self || hit.isDescendant(of: self) {
            return self
        }
        return nil
    }

    /// The kind's symbol on Kycle's violet tile, like the Settings sections. Red is kept for what
    /// destroys data, so a bug report doesn't get it.
    private static func makeIcon(symbol: Symbols) -> NSView {
        let iv = NSImageView(image: SectionTile.image(symbol, size: 36))
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.setAccessibilityElement(false)
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.fit(36, 36)
        return iv
    }
}
