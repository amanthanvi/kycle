#if DEBUG
import Cocoa
import Darwin

/// Clocks and meters for `BenchmarkSuite`, read from inside the process.
enum BenchmarkProbe {
    /// CoreAnimation commits the main thread's implicit transaction from its own run-loop observer
    /// (beforeWaiting | exit, order 2000000). An observer ordered after it runs once the turn's layer tree has
    /// been sent to the render server, which is the earliest the frame can reach the screen; the WindowServer
    /// composites it at the next refresh, which nothing in this process can make sooner.
    private static let afterCommitOrder = 2_000_100
    private static var observer: CFRunLoopObserver?
    private static var waiters = [Waiter]()

    private struct Waiter {
        let condition: () -> Bool
        let then: (Double) -> Void
    }

    static var now: Double { CACurrentMediaTime() }

    static func install() {
        guard observer == nil else { return }
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, afterCommitOrder) { _, _ in fireWaiters() }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// `then` gets the time of the first commit, from the end of the current turn on, at which `condition` holds.
    static func afterCommit(when condition: @escaping () -> Bool = { true }, _ then: @escaping (Double) -> Void) {
        waiters.append(Waiter(condition: condition, then: then))
    }

    static func cancelWaiters() {
        waiters.removeAll()
    }

    private static func fireWaiters() {
        guard !waiters.isEmpty else { return }
        let t = now
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            if waiter.condition() { waiter.then(t) } else { waiters.append(waiter) }
        }
    }

    /// User + system CPU time of every thread of this process, in seconds.
    static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    private static func seconds(_ t: timeval) -> Double {
        Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000
    }

    /// What Activity Monitor calls "Memory": the physical footprint, current and lifetime peak, in MB.
    static func footprintMB() -> (current: Double, peak: Double) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return (0, 0) }
        return (Double(info.phys_footprint) / 1_048_576, Double(info.ledger_phys_footprint_peak) / 1_048_576)
    }

    /// Wall-clock seconds since this process was exec'd, from the kernel's own start time.
    static func secondsSinceProcessStart() -> Double? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return nil }
        var nowTv = timeval()
        gettimeofday(&nowTv, nil)
        return seconds(nowTv) - seconds(info.kp_proc.p_un.__p_starttime)
    }
}
#endif
