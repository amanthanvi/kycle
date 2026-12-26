import Cocoa

/// The windows each app opened that are still waiting for the app to describe them. One read of an app's
/// window list answers for all of them, so they wait together: asking once per window re-read the whole list
/// every time, and 200 windows opening at once cost 40,531 window-id round trips.
///
/// Filled on main, emptied on an AX worker.
final class AwaitedWindows {
    private let lock = NSLock()
    private var rows = [ProcessGeneration: [CGWindowID: WsRawWindow]]()

    /// The latest row wins: it is the one the WindowServer described last.
    func add(_ row: WsRawWindow, generation: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        rows[ProcessGeneration(pid: row.pid, generation: generation), default: [:]][row.wid] = row
    }

    /// Hand over every window waiting on this app, oldest first (the WindowServer numbers them in order).
    /// They are not put back when the app does not answer: whoever asks again starts from a fresh row, so a
    /// window that closed meanwhile cannot return.
    func take(_ process: ProcessGeneration) -> [WsRawWindow] {
        lock.lock()
        defer { lock.unlock() }
        return (rows.removeValue(forKey: process) ?? [:]).values.sorted { $0.wid < $1.wid }
    }

    func forget(_ pid: pid_t, _ wid: CGWindowID) {
        lock.lock()
        defer { lock.unlock() }
        for process in rows.keys where process.pid == pid { rows[process]?[wid] = nil }
    }

    func forget(_ pid: pid_t) {
        lock.lock()
        defer { lock.unlock() }
        for process in rows.keys where process.pid == pid { rows[process] = nil }
    }
}

/// Main-thread retry budget. Several events for one window can miss the same publication while a retry
/// is already scheduled. Only the scheduled attempt consumes budget. A removed window invalidates its
/// outstanding callback even if a new retry has since been scheduled for the same wid.
struct AcquisitionRetries {
    final class Retry {
        let pid: pid_t
        let attempt: Int
        fileprivate var pending = true

        fileprivate init(_ pid: pid_t, _ attempt: Int) {
            self.pid = pid
            self.attempt = attempt
        }
    }

    private var retries = [CGWindowID: Retry]()

    mutating func schedule(_ wid: CGWindowID, pid: pid_t) -> Retry? {
        let previous = retries[wid].flatMap { $0.pid == pid ? $0 : nil }
        guard previous?.pending != true else { return nil }
        let attempt = (previous?.attempt ?? 0) + 1
        guard attempt <= 3 else {
            forget(wid)
            return nil
        }
        let retry = Retry(pid, attempt)
        retries[wid] = retry
        return retry
    }

    func begin(_ retry: Retry, for wid: CGWindowID) -> Bool {
        guard retries[wid] === retry, retry.pending else { return false }
        retry.pending = false
        return true
    }

    mutating func forget(_ wid: CGWindowID) { retries[wid] = nil }
    mutating func forget(pid: pid_t) { retries = retries.filter { $0.value.pid != pid } }
    mutating func retain(_ wids: Set<CGWindowID>) { retries = retries.filter { wids.contains($0.key) } }
}
