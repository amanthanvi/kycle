import Cocoa

/// Pure pool-selection for outgoing AX queries: which bounded queue (`AXCallScheduler`) a call runs on,
/// given whether the target app is unresponsive and whether the call is bulk-scan inventory work. Holds no
/// state and touches no queues, threads, or timing, so the lane decision stays unit-testable (same pattern
/// as `SelectionResolver`). The event-classification helpers that used to live here (coalescing, the MRU
/// fast path, de-dup keys) were removed with the AX event pipeline — WindowServer now owns window-state
/// routing (see `src/windowserver/`).
enum AxQueryRouting {
    /// the bounded pool an outgoing AX query runs on (see `AXCallScheduler`).
    enum Pool: Equatable { case firstTry, scan, retry }

    /// A timed-out (unresponsive) app is quarantined to `retry` regardless of caller; otherwise the bursty
    /// periodic inventory is isolated on `scan`, and everything else is an event-driven `firstTry`.
    static func pool(unresponsive: Bool, scan: Bool) -> Pool {
        if unresponsive { return .retry }
        return scan ? .scan : .firstTry
    }

    /// What `AXCallScheduler` does with a call that threw. `quarantine` moves the app's calls to `retry` until
    /// one of them succeeds; `retry` runs this same call again after a backoff.
    static func afterFailure(_ error: Error) -> (quarantine: Bool, retry: Bool) {
        switch error {
        case AxError.noAnswer: return (false, false)
        case AxError.timedOutCallerRetries: return (true, false)
        default: return (true, true)
        }
    }
}

/// A scheduler block can consume AX errors itself (inventory, title reads and observer registration).
/// Observe the underlying replies before the caller handles them. A normal return or a dead element
/// alone says nothing about recovery. Only an actual reply after the last timeout can lift quarantine.
///
/// The binding lasts for the synchronous attempt, including on OperationQueue workers outside a Swift
/// task. It is restored on throw and never carried into the worker's next operation.
final class AxCallReplies: @unchecked Sendable {
    @TaskLocal static var current: AxCallReplies?
    let pid: pid_t?
    let key: String
    let generation: UInt64
    private let lock = NSLock()
    private var last: AXError?

    init(pid: pid_t?, key: String, generation: UInt64) {
        self.pid = pid
        self.key = key
        self.generation = generation
    }

    /// A partial window list can start attribute reads before the enclosing call has returned.
    func timedOut(for target: pid_t?) -> Bool {
        target != nil && target == pid && lastReply == .cannotComplete
    }

    @discardableResult
    static func record(_ result: AXError) -> AXError {
        guard result == .success || result == .cannotComplete, let replies = current else { return result }
        replies.lock.lock()
        replies.last = result
        replies.lock.unlock()
        return result
    }

    var lastReply: AXError? {
        lock.lock()
        defer { lock.unlock() }
        return last
    }
}

/// Why an AX call produced no answer. `AxQueryRouting.afterFailure` says what `AXCallScheduler` does about
/// each. See `AXUIElement.throwIfNotSuccess`.
enum AxError: Error {
    /// `.cannotComplete` — the messaging timeout expired on a busy app. Retryable.
    case appUnresponsive
    /// any other AX error — a dead element, an unimplemented attribute, an app refusing the API. Permanent
    /// for this call: retrying re-asks a question that cannot be answered, and marking the app unresponsive
    /// for it quarantines a process that is answering fine.
    case noAnswer
    /// the same timeout as `.appUnresponsive`, thrown by a caller that asks again on its own bounded schedule.
    case timedOutCallerRetries
}
