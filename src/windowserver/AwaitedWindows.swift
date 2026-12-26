import Cocoa

/// The windows each app opened that are still waiting for the app to describe them. One read of an app's
/// window list answers for all of them, so they wait together: asking once per window re-read the whole list
/// every time, and 200 windows opening at once cost 40,570 window-id round trips.
///
/// Filled on main, emptied on an AX worker.
final class AwaitedWindows {
    private let lock = NSLock()
    private var rows = [pid_t: [CGWindowID: WsRawWindow]]()

    /// The latest row wins: it is the one the WindowServer described last.
    func add(_ row: WsRawWindow) {
        lock.lock()
        defer { lock.unlock() }
        rows[row.pid, default: [:]][row.wid] = row
    }

    /// Hand over every window waiting on this app, oldest first (the WindowServer numbers them in order).
    /// They are not put back when the app does not answer: whoever asks again starts from a fresh row, so a
    /// window that closed meanwhile cannot return.
    func take(_ pid: pid_t) -> [WsRawWindow] {
        lock.lock()
        defer { lock.unlock() }
        return (rows.removeValue(forKey: pid) ?? [:]).values.sorted { $0.wid < $1.wid }
    }

    func forget(_ pid: pid_t, _ wid: CGWindowID) {
        lock.lock()
        defer { lock.unlock() }
        rows[pid]?[wid] = nil
    }

    func forget(_ pid: pid_t) {
        lock.lock()
        defer { lock.unlock() }
        rows[pid] = nil
    }
}
