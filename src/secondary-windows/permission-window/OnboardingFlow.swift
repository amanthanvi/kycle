import Foundation

final class OnboardingFlow {
    enum Launch {
        case shortcut
        case settings
        case complete
    }

    /// Earlier versions recorded the first switch separately from opening Settings.
    static func launch(fresh: Bool, shortcutUsed: Bool) -> Launch {
        guard fresh else { return .settings }
        return shortcutUsed ? .complete : .shortcut
    }

    enum Exit {
        case done
        case appearance
    }

    private enum Phase {
        case teaching
        case switching
        case closing
        case finished
    }

    private var phase = Phase.teaching
    private let finish: (Exit) -> Void
    var canPresent: Bool { phase == .teaching }

    init(finish: @escaping (Exit) -> Void) {
        self.finish = finish
    }

    func dismiss(_ exit: Exit) {
        guard canPresent else { return }
        phase = .finished
        finish(exit)
    }

    /// Invalidate pending presentation immediately. Even if the popover closes while the
    /// switcher is up, that first session already has a shortcut to learn.
    func switcherWasSummoned(_ discovery: SearchDiscoveryPolicy.Opportunity) {
        guard canPresent else { return }
        phase = .switching
        discovery.cancel()
    }

    /// Quick switches can focus a window before the display delay expires. In either case
    /// let the visible work commit before closing the popover and writing preferences.
    func switcherDidShowOrDismiss() {
        guard phase == .switching else { return }
        phase = .closing
        DispatchQueue.main.async { [weak self] in
            guard let self, phase == .closing else { return }
            phase = .finished
            finish(.done)
        }
    }

    func cancel() {
        phase = .finished
    }
}
