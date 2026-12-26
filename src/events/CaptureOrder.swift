import Foundation

/// Fresh thumbnails arrive a couple at a time, so with dozens of windows their order decides whether the window
/// the user is about to pick is fresh within tens of milliseconds or after more than a second.
enum CaptureOrder {
    /// The selected window, then the windows in view from the nearest to the selection outwards, then the rest in
    /// list order. Distance is counted in windows in view, which is how many presses away the user is from them;
    /// at equal distance the following window goes first, the way cycling moves. Without a selection, the windows
    /// in view keep their list order.
    static func arrange<Element>(_ windows: [Element], isSelected: (Element) -> Bool, isInView: (Element) -> Bool) -> [Element] {
        var inView = [Element](), rest = [Element](), selection = 0
        for window in windows {
            let selected = isSelected(window)
            guard selected || isInView(window) else { rest.append(window); continue }
            if selected { selection = inView.count }
            inView.append(window)
        }
        let nearestFirst = inView.indices.sorted { (abs($0 - selection), -$0) < (abs($1 - selection), -$1) }
        return nearestFirst.map { inView[$0] } + rest
    }
}

/// Captures waiting for a slot, served by the place each got when it was requested. They do not arrive in that
/// order: several threads prepare them at once, and some wait for window discovery first.
/// The caller holds the lock.
struct CaptureWaitList<Work> {
    private var waiting = [(wid: UInt32, place: Int, work: Work)]()
    var count: Int { waiting.count }

    mutating func insert(_ work: Work, wid: UInt32, place: Int) {
        let index = waiting.lastIndex { $0.place <= place }.map { $0 + 1 } ?? 0
        waiting.insert((wid, place, work), at: index)
    }

    mutating func next() -> Work? {
        waiting.isEmpty ? nil : waiting.removeFirst().work
    }

    /// Ahead of everything waiting now and of anything requested earlier that has yet to arrive.
    mutating func moveToFront(_ wid: UInt32) {
        let moved = waiting.filter { $0.wid == wid }
        guard !moved.isEmpty else { return }
        waiting = moved.map { (wid: $0.wid, place: Int.min, work: $0.work) } + waiting.filter { $0.wid != wid }
    }

    mutating func removeAll() {
        waiting.removeAll()
    }
}
