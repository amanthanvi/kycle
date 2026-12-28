#if DEBUG
import Cocoa
import Darwin

/// Clocks and meters for `BenchmarkSuite`, read from inside the process.
enum BenchmarkProbe {
    /// Ordered after CoreAnimation's own run-loop observer (beforeWaiting | exit, order 2000000). On macOS 27.2
    /// that is not always where a turn's changes leave the process: AppKit's update cycle flushes the transaction,
    /// displaying every layer that needs it, from a beforeWaiting observer at order 0 (`stepTransactionFlush`), often
    /// a turn later (measured: when this observer fired for the turn of a 200-window search keystroke, up to 18
    /// viewport layers still differed from their presentation layer, and every title draw came after it). So the
    /// suite's steps also wait for `isDrawn`. The WindowServer composites a flush at the next refresh, which nothing
    /// in this process can make sooner.
    private static let afterCommitOrder = 2_000_100
    private static var observer: CFRunLoopObserver?
    private static var waiters = [Waiter]()
    private static var mayRedraw = Set<ObjectIdentifier>()

    private struct Waiter {
        let condition: () -> Bool
        let then: (Double) -> Void
    }

    static var now: Double { CACurrentMediaTime() }

    static func install() {
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, afterCommitOrder) { _, _ in fireWaiters() }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        watchTitleRedraws()
    }

    /// `then` gets the time of this observer's first pass, from the end of the current turn on, at which `condition`
    /// holds. A wait that `then` starts is checked in the same pass and gets the same time, so an action to be timed has
    /// to start in a later turn than `then`.
    static func afterCommit(when condition: @escaping () -> Bool = { true }, _ then: @escaping (Double) -> Void) {
        waiters.append(Waiter(condition: condition, then: then))
    }

    static func cancelWaiters() {
        waiters.removeAll()
    }

    /// Adds `setNeedsDisplayInRect:` and `setHidden:` to `TileTitleView`, each calling its superclass's, to note the
    /// titles that `isDrawn` must wait for. Added from here, not written in the class: a line added to
    /// TileTitleView.swift, even under `#if DEBUG`, shifts the source line numbers Release compiles into that file's
    /// code, so the shipping binary would change.
    private static func watchTitleRedraws() {
        let invalidate = NSSelectorFromString("setNeedsDisplayInRect:")
        typealias Invalidate = @convention(c) (NSView, Selector, NSRect) -> Void
        let inheritedInvalidate = unsafeBitCast(class_getMethodImplementation(TileTitleView.superclass(), invalidate), to: Invalidate.self)
        let onInvalidate: @convention(block) (NSView, NSRect) -> Void = { title, rect in
            inheritedInvalidate(title, invalidate, rect)
            if !rect.intersection(title.bounds).isEmpty { mayRedraw.insert(ObjectIdentifier(title)) }
        }
        let setHidden = #selector(setter: NSView.isHidden)
        typealias SetHidden = @convention(c) (NSView, Selector, Bool) -> Void
        let inheritedSetHidden = unsafeBitCast(class_getMethodImplementation(TileTitleView.superclass(), setHidden), to: SetHidden.self)
        let onSetHidden: @convention(block) (NSView, Bool) -> Void = { title, hidden in
            if title.isHidden && !hidden { mayRedraw.insert(ObjectIdentifier(title)) }
            inheritedSetHidden(title, setHidden, hidden)
        }
        addToTileTitleView(invalidate, imp_implementationWithBlock(onInvalidate))
        addToTileTitleView(setHidden, imp_implementationWithBlock(onSetHidden))
    }

    private static func addToTileTitleView(_ selector: Selector, _ implementation: IMP) {
        guard let inherited = class_getInstanceMethod(TileTitleView.superclass(), selector),
              class_addMethod(TileTitleView.self, selector, implementation, method_getTypeEncoding(inherited)) else {
            fatalError("cannot add \(selector) to TileTitleView: it has its own, or its superclass has none")
        }
    }

    /// Whether `title` has no draw pending. On macOS 27.2 a title is drawn only when the update cycle displays
    /// its layer, so a draw can be pending only while `layer.needsDisplay()` is true. That alone waits too long:
    /// the layer is also marked when it becomes visible again (`NSViewBackingLayer layerDidBecomeVisible:`, each
    /// time the panel is ordered in), and in `thumbnails-large@0/nosearch` none of the 576 measured displays that
    /// followed no redraw request drew. A title asked to redraw, or shown again after being hidden, can be drawn,
    /// even with the text it last drew (measured: 5 of 30 such labels shown again in `appIcons-large@0/nosearch`),
    /// so only those are waited for, until their layer has been displayed.
    /// A draw without a redraw request is not waited for. Standalone AppKit experiments on macOS 27.2 drew a label
    /// after only its `frame.origin` changed, or after `layer.setNeedsDisplay()`; none of the 1,638 steps in the
    /// eight measured scenarios had a title draw after the endpoint.
    /// A hidden title is not drawn (measured: none of the title draws in eight synthetic scenarios, 10 to 1000 windows
    /// in all three styles, was of a hidden label), so it is not waited for.
    static func isDrawn(_ title: NSView) -> Bool {
        if title.isHiddenOrHasHiddenAncestor { return true }
        let id = ObjectIdentifier(title)
        guard title.layer?.needsDisplay() == true else {
            mayRedraw.remove(id)
            return true
        }
        return !mayRedraw.contains(id)
    }

    private static func fireWaiters() {
        guard !waiters.isEmpty else { return }
        let t = now
        var unmet = [Waiter]()
        while !waiters.isEmpty {
            let waiter = waiters.removeFirst()
            if waiter.condition() { waiter.then(t) } else { unmet.append(waiter) }
        }
        waiters = unmet
    }

    /// Icons drawn wider than their image, so blurry: beside a title, or in place of a thumbnail.
    static func upscaledIcons(_ tiles: [TileView]) -> Int {
        tiles.reduce(0) { count, tile in
            let layers = tile.destination?.thumbnail == nil && !tile.thumbnail.isHidden ? [tile.appIcon, tile.thumbnail] : [tile.appIcon]
            return count + layers.filter { isUpscaled($0, tile.window?.backingScaleFactor ?? 1) }.count
        }
    }

    private static func isUpscaled(_ layer: CALayer, _ scale: CGFloat) -> Bool {
        guard let contents = layer.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else { return false }
        return CGFloat((contents as! CGImage).width) < min(layer.bounds.width, layer.bounds.height) * scale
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
