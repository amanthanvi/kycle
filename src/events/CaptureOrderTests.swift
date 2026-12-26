import XCTest

/// SplitMix64: the same sequence on every run, so a failing case can be reproduced.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

final class CaptureOrderTests: XCTestCase {
    private func arrange(_ windows: [Int], selected: Int?, inView: Set<Int>) -> [Int] {
        CaptureOrder.arrange(windows, isSelected: { $0 == selected }, isInView: { inView.contains($0) })
    }

    private func waitList(_ places: [(wid: UInt32, place: Int)]) -> CaptureWaitList<Int> {
        var list = CaptureWaitList<Int>()
        for entry in places { list.insert(entry.place, wid: entry.wid, place: entry.place) }
        return list
    }

    private func drain(_ list: inout CaptureWaitList<Int>) -> [Int] {
        var served = [Int]()
        while let work = list.next() { served.append(work) }
        return served
    }

    // MARK: A. Order of one summon

    func testSelectedFirstThenNearestInViewThenTheRestInListOrder() {
        XCTAssertEqual(arrange(Array(0..<10), selected: 3, inView: Set(1...6)), [3, 4, 2, 5, 1, 6, 0, 7, 8, 9])
    }

    func testDefaultPickIsFollowedByTheListOrder() {
        XCTAssertEqual(arrange(Array(0..<6), selected: 1, inView: Set(0..<6)), [1, 2, 0, 3, 4, 5])
    }

    func testDistanceCountsOnlyWindowsInView() {
        XCTAssertEqual(arrange(Array(0..<10), selected: 5, inView: [0, 4, 5, 8]), [5, 8, 4, 0, 1, 2, 3, 6, 7, 9])
    }

    func testNoSelectionKeepsListOrder() {
        XCTAssertEqual(arrange(Array(0..<6), selected: nil, inView: [2, 4]), [2, 4, 0, 1, 3, 5])
        XCTAssertEqual(arrange(Array(0..<6), selected: 42, inView: [2, 4]), [2, 4, 0, 1, 3, 5])
    }

    func testSelectionWithoutAWindowIdStillCentersTheOrder() {
        XCTAssertEqual(arrange(Array(0..<6), selected: 3, inView: [1, 2, 4, 5]), [3, 4, 2, 5, 1, 0])
    }

    func testEmptyListAndNothingInView() {
        XCTAssertEqual(arrange([], selected: 1, inView: [1]), [])
        XCTAssertEqual(arrange([0, 1, 2], selected: nil, inView: []), [0, 1, 2])
    }

    func testRandomOrdersKeepEveryWindowOnceAndTheRules() {
        var random = SeededGenerator(seed: 1)
        for _ in 0..<5_000 {
            let windows = Array(0..<Int.random(in: 0...60, using: &random)).shuffled(using: &random)
            let inView = Set(windows.filter { _ in Bool.random(using: &random) })
            let selected = Int.random(in: 0...3, using: &random) == 0 ? nil : windows.randomElement(using: &random)
            let order = arrange(windows, selected: selected, inView: inView)
            XCTAssertEqual(order.sorted(), windows.sorted())
            if let selected { XCTAssertEqual(order.first, selected) }
            let shown = windows.filter { inView.contains($0) || $0 == selected }
            XCTAssertEqual(Set(order.prefix(shown.count)), Set(shown))
            XCTAssertEqual(Array(order.dropFirst(shown.count)), windows.filter { !shown.contains($0) })
            let center = selected.flatMap { shown.firstIndex(of: $0) } ?? 0
            let distances = order.prefix(shown.count).map { abs(shown.firstIndex(of: $0)! - center) }
            XCTAssertEqual(distances, distances.sorted())
        }
    }

    // MARK: B. Captures waiting for a slot

    func testWaitingCapturesAreServedByPlaceWhateverTheirArrival() {
        var list = waitList([(3, 3), (1, 1), (4, 4), (2, 2)])
        XCTAssertEqual(list.count, 4)
        XCTAssertEqual(drain(&list), [1, 2, 3, 4])
        XCTAssertNil(list.next())
    }

    func testLateArrivalTakesTheEarlierPlaceItWasGiven() {
        var list = waitList([(2, 2), (3, 3), (4, 4)])
        XCTAssertEqual(list.next(), 2)
        list.insert(1, wid: 1, place: 1)
        XCTAssertEqual(drain(&list), [1, 3, 4])
    }

    func testEqualPlacesKeepArrivalOrder() {
        var list = CaptureWaitList<String>()
        for work in ["a", "b", "c"] { list.insert(work, wid: 1, place: 5) }
        XCTAssertEqual([list.next(), list.next(), list.next()], ["a", "b", "c"])
    }

    func testMovedWindowGoesNextAndKeepsTheOthersInOrder() {
        var list = waitList([(1, 1), (2, 2), (3, 3), (2, 4)])
        list.moveToFront(2)
        XCTAssertEqual(drain(&list), [2, 4, 1, 3])
    }

    func testLatestMoveWinsAndALateArrivalDoesNotOvertakeIt() {
        var list = waitList([(2, 2), (3, 3), (4, 4)])
        list.moveToFront(4)
        list.moveToFront(3)
        list.insert(1, wid: 1, place: 1)
        XCTAssertEqual(drain(&list), [3, 4, 1, 2])
    }

    func testMovingAWindowThatIsNotWaitingChangesNothing() {
        var list = waitList([(1, 1), (2, 2)])
        list.moveToFront(9)
        XCTAssertEqual(drain(&list), [1, 2])
        list.moveToFront(1)
        XCTAssertEqual(list.count, 0)
    }

    func testRemoveAllLeavesNothingToServe() {
        var list = waitList([(1, 1), (2, 2)])
        list.removeAll()
        XCTAssertNil(list.next())
    }

    func testRandomArrivalsAreServedLikeASortedList() {
        var random = SeededGenerator(seed: 2)
        for _ in 0..<2_000 {
            var list = CaptureWaitList<Int>(), expected = [(wid: UInt32, place: Int, work: Int)]()
            for step in 0..<Int.random(in: 1...80, using: &random) {
                switch Int.random(in: 0...9, using: &random) {
                    case 0...5:
                        let wid = UInt32.random(in: 0...20, using: &random), place = Int.random(in: 0...50, using: &random)
                        list.insert(step, wid: wid, place: place)
                        expected.insert((wid, place, step), at: expected.firstIndex { $0.place > place } ?? expected.count)
                    case 6...8:
                        XCTAssertEqual(list.next(), expected.isEmpty ? nil : expected.removeFirst().work)
                    default:
                        let wid = UInt32.random(in: 0...20, using: &random)
                        list.moveToFront(wid)
                        let moved = expected.filter { $0.wid == wid }.map { (wid: $0.wid, place: Int.min, work: $0.work) }
                        expected = moved + expected.filter { $0.wid != wid }
                }
                XCTAssertEqual(list.count, expected.count)
            }
            XCTAssertEqual(drain(&list), expected.map { $0.work })
        }
    }
}
