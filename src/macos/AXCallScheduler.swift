import Foundation

/// Pure executor for outgoing AX calls. Two jobs, on purpose nothing else:
///   1. don't explode threads — calls run on bounded pools (a blocked AX call ties a worker for the 1s
///      messaging timeout, and the process has a ~64-thread hard limit).
///   2. don't hang on unresponsive apps — a call that times out is retried with backoff on a quarantine
///      pool, so one beach-balling app can't starve calls to the responsive ones.
///
/// It does not delay calls against a guessed interval. Its per-key in-flight backpressure lets one call run
/// while retaining only the latest pending request, so a slow target naturally admits fewer calls without
/// making a responsive target wait — never two concurrent calls for the same key.
///
/// **Per-key dedup is not enough to keep one app off a whole lane**, because keys are per-window: an app
/// with 12 windows has 12 keys, and one wedged app could hold every worker of a 6-wide lane for the full 1s
/// messaging timeout each, so every OTHER app's reads waited behind it. `maxInFlightPerPid` bounds that
/// directly; the overflow waits in `slots` instead of on a worker.
class AXCallScheduler {
    static let shared = AXCallScheduler()

    // first-try: event-driven reads · scan: the bursty periodic inventory · retry: quarantine for timed-out
    // apps. Isolated from each other by width AND by QoS; see `init`.
    let axQueryFirstTryQueue: LabeledOperationQueue
    let axQueryScanQueue: LabeledOperationQueue
    let axQueryRetryQueue: LabeledOperationQueue

    /// How many calls to ONE process may be in flight at once, across all lanes. Half the narrowest lane
    /// (6), so a single app can never take more than half of any pool and at least three workers stay
    /// available to everyone else. Not lower: event-driven reads still arrive per window, and serializing a
    /// healthy app's legitimate focus/title/action burst too hard makes discovery visibly slow. Periodic
    /// inventory acquisition and new-window acquisition are each grouped into one call per process.
    private static let maxInFlightPerPid = 3

    private let lock = NSLock()
    private var keyStates = [String: KeyState]()
    private var nextGeneration: UInt64 = 0
    // An older successful block must not clear a timeout that another worker observed in the meantime.
    private var lastTimeout = [pid_t: UInt64]()
    private var timeoutSequence: UInt64 = 0
    private var slots = CallSlots<() -> Void>(limit: AXCallScheduler.maxInFlightPerPid)

    private enum Phase {
        case executing
        case retrying
    }

    private struct KeyState {
        let pid: pid_t?
        let generation: UInt64
        var phase: Phase = .executing
        var retryCount = 0
        var pendingBlock: (() throws -> Void)?
        var pendingContext: String?
        var pendingScan = false
        var cancelRetries = false
    }

    /// **The three lanes are separated by QoS, not only by width.** An AX call is a synchronous Mach send,
    /// and macOS donates the caller's QoS to the receiving process for the duration — so the QoS here does
    /// not just order our own workers, it decides how fast the app on the other end answers us. Equal QoS
    /// across the lanes therefore did NOT give the first-try lane the isolation its width implies: a bulk
    /// scan asked every app to answer at the same priority as the read a summon was waiting on.
    private init() {
        // WindowServer now owns geometry/visibility/space reads (moved off these pools), so the event-read
        // first-try lane carries far less now (focus reads + element acquires); 8 is ample (was 10).
        // The only lane a user is ever waiting on, and the donation is working FOR us here.
        axQueryFirstTryQueue = LabeledOperationQueue("axQueryFirstTry", .userInteractive, 8)
        // The bursty periodic inventory: below the event-read lane on purpose, which is what actually keeps
        // it from starving a summon's reads.
        axQueryScanQueue = LabeledOperationQueue("axQueryScan", .userInitiated, 6)
        // ...and the unresponsive-app retry lane sees fewer queries too; 6 is ample. Freed budget funds the
        // wider cgsCall lane (B6). `.utility` because every call on it is a retry against an app that has
        // already blown the 1s messaging timeout, on a 200ms-5s backoff: nobody is waiting on any one of
        // them, and donating user-interactive to a wedged app only asks it to beach-ball at high priority.
        axQueryRetryQueue = LabeledOperationQueue("axQueryRetry", .utility, 6)
    }

    /// Run an outgoing AX call, retrying with backoff if the app is unresponsive. `scan: true` routes the
    /// first attempt to the isolated scan pool so a bulk re-scan can't starve event-driven reads. No
    /// throttling — coalesce at the call site if the input self-floods.
    func schedule(key: String, file: String = #fileID, function: String = #function, line: Int = #line, context: String = "", pid: pid_t? = nil, scan: Bool = false, block: @escaping () throws -> Void) {
        lock.lock()
        // A discovery can outlive the app. Do not recreate its window keys after quit cleanup.
        if let parent = AxCallReplies.current, parent.pid == pid, keyStates[parent.key]?.generation != parent.generation {
            lock.unlock()
            return
        }
        guard var state = keyStates[key], state.pid == pid else {
            nextGeneration += 1
            let state = KeyState(pid: pid, generation: nextGeneration)
            keyStates[key] = state
            lock.unlock()
            submitToQueue(key: key, generation: state.generation, pid: pid, scan: scan, file: file, function: function, line: line, context: context, block: block)
            return
        }
        state.pendingBlock = block
        state.pendingContext = context
        state.pendingScan = scan
        if state.phase == .retrying { state.cancelRetries = true }
        keyStates[key] = state
        lock.unlock()
    }

    /// Calls queued, parked for a slot, or running. A key backing off on an unresponsive app is left out: it can
    /// keep retrying for `RetryPolicy.giveUpAfterNs`, and a caller waiting for AltTab to go idle would wait that out.
    var pendingCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return keyStates.values.filter { $0.phase == .executing }.count
    }

    func removeEntry(key: String) {
        lock.lock()
        keyStates[key] = nil
        lock.unlock()
    }

    func removeEntries(withPrefix prefix: String) {
        lock.lock()
        for key in keyStates.keys where key.hasPrefix(prefix) {
            keyStates[key] = nil
        }
        lock.unlock()
    }

    /// Observer and untracked-window keys have no common prefix. Invalidate every generation owned by
    /// the process before dropping its parked calls, including calls still running when the pid is reused.
    func removeCalls(for pid: pid_t) {
        lock.lock()
        for (key, state) in keyStates where state.pid == pid { keyStates[key] = nil }
        lastTimeout[pid] = nil
        slots.forget(pid)
        lock.unlock()
    }

    private func queueForPid(_ pid: pid_t?, scan: Bool) -> LabeledOperationQueue {
        lock.lock()
        let unresponsive = pid.flatMap { lastTimeout[$0] } != nil
        lock.unlock()
        switch AxQueryRouting.pool(unresponsive: unresponsive, scan: scan) {
            case .firstTry: return axQueryFirstTryQueue
            case .scan: return axQueryScanQueue
            case .retry: return axQueryRetryQueue
        }
    }

    /// Run `attempt` on a worker once this pid has a slot. Without one the worker moves on at once and the
    /// attempt is queued again when a slot frees: a worker that waited for a slot would be the very thing the
    /// slots protect. A call with no pid is unattributable and is never capped.
    private func enqueue(_ pid: pid_t?, on queue: @escaping () -> LabeledOperationQueue, _ attempt: @escaping () -> Void) {
        queue().addOperation { [self] in
            guard let pid else { return attempt() }
            lock.lock()
            if lastTimeout[pid] != nil, OperationQueue.current !== axQueryRetryQueue {
                lock.unlock()
                enqueue(pid, on: { [self] in axQueryRetryQueue }, attempt)
                return
            }
            let starts = slots.start(pid, orPark: { [self] in enqueue(pid, on: queue, attempt) })
            lock.unlock()
            if starts { attempt() }
        }
    }

    /// Give the slot back and queue the next call waiting on it. Called on EVERY exit from an attempt,
    /// including the one that schedules a retry: a key in backoff must not hold a slot for its whole 60s
    /// budget, or one wedged app's retries would occupy the cap permanently and its other windows would
    /// never be read at all.
    private func releaseSlot(_ pid: pid_t?) {
        guard let pid else { return }
        lock.lock()
        let next = slots.finish(pid)
        lock.unlock()
        next?()
    }

    private func submitToQueue(key: String, generation: UInt64, pid: pid_t?, scan: Bool, file: String, function: String, line: Int, context: String, block: @escaping () throws -> Void) {
        let afterTimeout = AxCallReplies.current?.timedOut(for: pid) == true
        enqueue(pid, on: { [self] in afterTimeout ? axQueryRetryQueue : queueForPid(pid, scan: scan) }) { [self] in
            attemptBlock(key: key, generation: generation, pid: pid, file: file, function: function, line: line, context: context, retryStartTime: DispatchTime.now().uptimeNanoseconds, block: block)
        }
    }

    private func attemptBlock(key: String, generation: UInt64, pid: pid_t?, file: String, function: String, line: Int, context: String, retryStartTime: UInt64, block: @escaping () throws -> Void) {
        lock.lock()
        guard let initialState = keyStates[key], initialState.generation == generation else {
            lock.unlock()
            releaseSlot(pid)
            return
        }
        if initialState.cancelRetries {
            lock.unlock()
            releaseSlot(pid)
            onComplete(key: key, generation: generation, file: file, function: function, line: line, resetRetryCount: false)
            return
        }
        let previousTimeout = pid.flatMap { lastTimeout[$0] }
        lock.unlock()
        let replies = AxCallReplies(pid: pid, key: key, generation: generation)
        var outcome: Error?
        do { try AxCallReplies.$current.withValue(replies, operation: block) } catch { outcome = error }
        let reply = replies.lastReply
        lock.lock()
        guard var state = keyStates[key], state.generation == generation else {
            lock.unlock()
            releaseSlot(pid)
            return
        }
        let next = outcome.map(AxQueryRouting.afterFailure)
        if let pid {
            if next?.quarantine == true || reply == .cannotComplete {
                timeoutSequence += 1
                lastTimeout[pid] = timeoutSequence
            } else if outcome == nil, reply == .success, previousTimeout != nil, lastTimeout[pid] == previousTimeout {
                lastTimeout[pid] = nil
            }
        }
        guard next?.retry == true else {
            lock.unlock()
            releaseSlot(pid)
            onComplete(key: key, generation: generation, file: file, function: function, line: line)
            return
        }
        if RetryPolicy.shouldGiveUp(elapsedSinceStartNs: DispatchTime.now().uptimeNanoseconds - retryStartTime) {
            lock.unlock()
            Logger.warning { "AX call timed out after \(RetryPolicy.giveUpAfterNs / 1_000_000_000)s. \(Self.logContext(file, function, line, context))" }
            // **The quarantine is NOT lifted here.** Giving up on one call says nothing about the app except
            // that it spent 60s not answering; clearing the flag would declare a permanently-wedged app healthy
            // every 60s and send its next burst of reads back onto the shared lane, starving every other app.
            // Only a call that SUCCEEDS releases a pid; until then it stays on the quarantine lane, which
            // refuses nothing and costs a recovered app one slow call.
            releaseSlot(pid)
            onComplete(key: key, generation: generation, file: file, function: function, line: line)
            return
        }
        state.phase = .retrying
        let delayNs = RetryPolicy.backoffDelayNs(retryCount: state.retryCount)
        state.retryCount += 1
        keyStates[key] = state
        lock.unlock()
        Logger.debug { "Retrying AX call in \(delayNs / 1_000_000)ms. \(Self.logContext(file, function, line, context))" }
        // The slot goes back BEFORE the backoff, and the re-attempt takes one again when it fires: a key in
        // backoff holds nothing, so the app's other windows keep being read while this one waits.
        releaseSlot(pid)
        axQueryRetryQueue.addOperationAfter(deadline: .now() + .nanoseconds(Int(delayNs))) { [self] in
            enqueue(pid, on: { [self] in axQueryRetryQueue }) { [self] in
                attemptBlock(key: key, generation: generation, pid: pid, file: file, function: function, line: line, context: context, retryStartTime: retryStartTime, block: block)
            }
        }
    }

    private func onComplete(key: String, generation: UInt64, file: String, function: String, line: Int, resetRetryCount: Bool = true) {
        lock.lock()
        guard var state = keyStates[key], state.generation == generation else {
            lock.unlock()
            return
        }
        guard let block = state.pendingBlock else {
            keyStates[key] = nil
            lock.unlock()
            return
        }
        let pid = state.pid
        let context = state.pendingContext ?? ""
        let scan = state.pendingScan
        state.pendingBlock = nil
        state.pendingContext = nil
        state.pendingScan = false
        state.cancelRetries = false
        if resetRetryCount { state.retryCount = 0 }
        state.phase = .executing
        keyStates[key] = state
        lock.unlock()
        submitToQueue(key: key, generation: generation, pid: pid, scan: scan, file: file, function: function, line: line, context: context, block: block)
    }

    private static func logContext(_ file: String, _ function: String, _ line: Int, _ context: String) -> String {
        "\((file as NSString).lastPathComponent):\(line) \(function) \(context)"
    }
}
