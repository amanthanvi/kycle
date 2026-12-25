import XCTest

/// Pins the split between the two Space-switch reactions: the leading edge reads the topology and nothing
/// else, the trailing edge keeps the work that has to wait for the transition's storm to be over. Drives
/// `WindowEventReducer.reduce` directly — the replay harness buckets both branches' requests together and
/// swallows `.refreshUi`, so it cannot tell them apart. See WindowEventReducerSpaceSpecs.md.
final class WindowEventReducerSpaceTests: XCTestCase {

    private static let pid: pid_t = 4711
    private static let widA: CGWindowID = 5001
    private static let widB: CGWindowID = 5002

    private func window(_ wid: CGWindowID, spaceId: UInt64, order: Int) -> TrackedWindow {
        TrackedWindow(id: "wid-\(wid)", wid: wid, pid: Self.pid, title: "w\(wid)",
            size: CGSize(width: 1200, height: 800), position: CGPoint(x: 0, y: 40),
            spaceIds: [spaceId], spaceIndexes: [Int(spaceId)], isOnAllSpaces: false, spaceIsBorrowed: false,
            isFullscreen: false, isFullscreenMirrored: false, isMinimized: false, isMainWindow: false,
            isWindowlessApp: false, cgsPhantomLatch: false, lastFocusOrder: order,
            creationOrder: order, hasThumbnail: true)
    }

    /// One window on each of two Spaces, sitting on Space 1 — the shape a Space switch acts on.
    private func state() -> TrackedWindowState {
        var s = TrackedWindowState()
        s.windows = [window(Self.widA, spaceId: 1, order: 0), window(Self.widB, spaceId: 2, order: 1)]
        s.apps[Self.pid] = TrackedApp(
            state: ApplicationState(pid: Self.pid, bundleIdentifier: "com.apple.TextEdit",
                                    localizedName: "TextEdit", isHidden: false),
            isActive: true)
        s.visibleSpaces = [1]
        s.currentSpaceId = 1
        s.spaceIndexById = [1: 1, 2: 2]
        s.frontmostPid = Self.pid
        return s
    }

    // MARK: - A. The leading edge is the topology read, and nothing else

    /// The leading edge exists to make ONE cheap fact current before the summon that follows it. A repaint
    /// here is the trap: the per-window membership and the WindowServer re-query have not run yet, so it
    /// draws the transition's window storm mid-churn and the list re-orders under the user. Exact equality,
    /// so re-adding any of it fails here rather than in a live run weeks later.
    func testSpaceTransitionStartedEmitsTheTopologyReadAlone() {
        var s = state()
        let effects = WindowEventReducer.reduce(&s, .spaceTransitionStarted)
        XCTAssertEqual(effects, [.refreshSpacesTopology])
    }

    /// It asks the shell to re-read `Spaces`; it is not a place to write the model. The per-window
    /// correction that follows a Space switch belongs to `.spacesSynced`, on real CGS answers.
    func testSpaceTransitionStartedTouchesNoWindowState() {
        var s = state()
        let before = s.windows
        _ = WindowEventReducer.reduce(&s, .spaceTransitionStarted)
        XCTAssertEqual(s.windows, before)
        XCTAssertEqual(s.currentSpaceId, 1)
        XCTAssertEqual(s.visibleSpaces, [1])
    }

    // MARK: - B. The trailing edge keeps the expensive half

    /// The half that has to wait for the transition's create/destroy storm to be over: an early answer here
    /// describes a state that stops being true a frame later, and would be written onto `spaceIds` as
    /// authoritative. Collapsing the two branches would either run this early or drop it.
    func testSpaceChangeSettledKeepsMembershipAndTheStateRequery() {
        var s = state()
        let effects = WindowEventReducer.reduce(&s, .spaceChangeSettled)
        XCTAssertTrue(effects.contains(.refreshSpacesTopologyAndSync))
        XCTAssertTrue(effects.contains(.queryWindowServerState(wids: [Self.widA, Self.widB])))
        XCTAssertTrue(effects.contains(.checkShortcutsForFocusedWindow))
        XCTAssertTrue(effects.contains { if case .refreshUi = $0 { return true } else { return false } })
        XCTAssertFalse(effects.contains(.refreshSpacesTopology),
                       "the settled pass owns the full refresh; emitting the leading edge's cheap read too "
                       + "would re-read the topology twice for nothing")
    }

    /// Every capture costs the OS's permission service three signature validations, and recapturing every
    /// window on every Space switch was enough to exhaust it on a busy desktop (#6067). Only the arriving
    /// Space's windows are recaptured; a window on a Space that is not on screen keeps its thumbnail.
    func testSpaceChangeSettledRecapturesOnlyWindowsOnVisibleSpaces() {
        var s = state()
        let effects = WindowEventReducer.reduce(&s, .spaceChangeSettled)
        XCTAssertTrue(effects.contains(.refreshUi(wids: [Self.widA], onlyWhileSwitcherOpen: false)),
                      "widA is on the visible Space 1, so the switch should recapture it")
        XCTAssertFalse(effects.contains(.refreshUi(wids: [Self.widA, Self.widB], onlyWhileSwitcherOpen: false)),
                       "widB is on Space 2, which is not on screen: recapturing it costs the OS for nothing")
    }

    // MARK: - C. The Spaces answer applies only to the windows it was asked about

    /// The pass captures its wid list on main, queries off-main, and lands later. A window discovered in that
    /// gap is in the model but was never asked about, so the map cannot place it — and applying the map to it
    /// anyway asserted "CGS places this window nowhere", the strong phantom signal, on a window whose own
    /// discovery had just read its Space. It went hidden until the next pass happened to cover it.
    func testAnAnswerDoesNotWipeAWindowItNeverAskedAbout() {
        var s = state()
        _ = WindowEventReducer.reduce(&s, .spacesSynced(windowToSpaces: [Self.widA: [1]],
            queried: [Self.widA], answered: [Self.widA], placedByWindowServer: [], topologyChanged: false))
        XCTAssertEqual(s.window(Self.widB)?.spaceIds, [2], "widB was never queried, so nothing was learnt")
        XCTAssertFalse(s.isPhantom(s.windows[1]))
    }

    /// Skipping is for SILENCE only. `Spaces.query` enumerates every Space and keeps whatever CGS lists, so
    /// the map is not limited to the wids the pass asked about — a window appended mid-flight is usually in
    /// it, and that answer beats the current-Space GUESS its discovery fell back on when its own per-window
    /// query came back empty. Dropping it would leave the window drawn under the wrong Space.
    func testAnAnswerIsAppliedEvenToAWindowItNeverAskedAbout() {
        var s = state()
        _ = WindowEventReducer.reduce(&s, .spacesSynced(windowToSpaces: [Self.widB: [1]],
            queried: [Self.widA], answered: [Self.widA, Self.widB],
            placedByWindowServer: [], topologyChanged: false))
        XCTAssertEqual(s.window(Self.widB)?.spaceIds, [1])
    }

    /// The other half, which must keep working: a wid the pass DID ask about, the map does not place, and the
    /// WindowServer does not place either. THAT is CGS answering "no Space", and it is what retires a group's
    /// dead members and hands a closed window to the sweep, so neither skip above may swallow it.
    func testAQueriedWindowWhoseDirectQueryFailedKeepsItsLastMembership() {
        var s = state()
        _ = WindowEventReducer.reduce(&s, .spacesSynced(windowToSpaces: [Self.widA: [1]],
            queried: [Self.widA, Self.widB], answered: [Self.widA],
            placedByWindowServer: [], topologyChanged: false))
        XCTAssertEqual(s.window(Self.widB)?.spaceIds, [2])
        XCTAssertFalse(s.isPhantom(s.windows[1]))
    }

    func testAnExplicitEmptyAnswerWipesAQueriedWindow() {
        var s = state()
        _ = WindowEventReducer.reduce(&s, .spacesSynced(
            windowToSpaces: [Self.widA: [1], Self.widB: []], queried: [Self.widA, Self.widB],
            answered: [Self.widA, Self.widB], placedByWindowServer: [], topologyChanged: false))
        XCTAssertEqual(s.window(Self.widB)?.spaceIds, [])
        XCTAssertTrue(s.isPhantom(s.windows[1]))
    }

    // MARK: - D. An empty Space answer is not evidence on its own (#5954)

    /// CGS answers a non-NULL EMPTY array for a wid it has no record of at all — measured on macOS 26 for
    /// wid 0, 1, 999999 and UINT32_MAX — so "this window is on no Space" and "there is no such window" reach
    /// the reducer as the same value, and the strong phantom signal used to hide the window on both. When the
    /// WindowServer contradicts the emptiness (it knows the wid and places it on a Space), the window keeps
    /// the last membership CGS itself reported instead of being wiped and hidden with no way back.
    func testAContradictedEmptyKeepsTheLastKnownMembership() {
        var s = state()
        _ = WindowEventReducer.reduce(&s, .spacesSynced(
            windowToSpaces: [Self.widA: [1], Self.widB: []], queried: [Self.widA, Self.widB],
            answered: [Self.widA, Self.widB], placedByWindowServer: [Self.widB], topologyChanged: false))
        XCTAssertEqual(s.window(Self.widB)?.spaceIds, [2], "the last CGS-reported membership, not a guess")
        XCTAssertFalse(s.isPhantom(s.windows[1]))
    }

    /// The contradiction must not resurrect a window CGS places somewhere new: a real answer always wins over
    /// the keep, or a window that genuinely moved Space would be frozen at its old one.
    func testAPlacedWindowStillTakesItsNewSpace() {
        var s = state()
        _ = WindowEventReducer.reduce(&s, .spacesSynced(windowToSpaces: [Self.widA: [1], Self.widB: [1]],
            queried: [Self.widA, Self.widB], answered: [Self.widA, Self.widB],
            placedByWindowServer: [Self.widB], topologyChanged: false))
        XCTAssertEqual(s.window(Self.widB)?.spaceIds, [1])
    }

    // MARK: - E. A transition that never commits, and transitions that overlap

    /// **A swipe the user abandons.** Three fingers travel a little and lift below the Dock's commit
    /// threshold: the WindowServer really does begin moving windows, so the transition's leading edge fires,
    /// and then the Space it settles on is the one it started on. Nothing changed, and the reducer must
    /// agree that nothing changed — a model that took the START of a transition as its answer would be left
    /// filtering and sorting for a Space the user never reached, with no second event coming to correct it.
    ///
    /// Only reachable live once a dock swipe could be synthesized; a
    /// commanded `SLSManagedDisplaySetCurrentSpace` always commits, so this shape could not be produced.
    func testATransitionThatNeverCommitsLeavesTheModelWhereItWas() {
        var s = state()
        let before = s.windows
        _ = WindowEventReducer.reduce(&s, .spaceTransitionStarted)
        _ = WindowEventReducer.reduce(&s, .spaceChangeSettled)
        XCTAssertEqual(s.currentSpaceId, 1)
        XCTAssertEqual(s.visibleSpaces, [1])
        XCTAssertEqual(s.windows, before, "an abandoned transition is not evidence about any window")
    }

    /// The settled pass still asks, even when nothing moved. The reducer cannot know the swipe was abandoned
    /// — only the answer can say so — so the requery is what makes the two cases converge rather than the
    /// reducer guessing between them.
    func testAnAbandonedTransitionStillRequeries() {
        var s = state()
        _ = WindowEventReducer.reduce(&s, .spaceTransitionStarted)
        let effects = WindowEventReducer.reduce(&s, .spaceChangeSettled)
        XCTAssertTrue(effects.contains(.refreshSpacesTopologyAndSync))
        XCTAssertTrue(effects.contains(.queryWindowServerState(wids: [Self.widA, Self.widB])))
    }

    /// **Swipes faster than the animation.** Each one starts a transition while the last is still running, so
    /// the leading edges arrive back to back with no settle between them. The edge carries no per-transition
    /// state, so a second one must be exactly the first — anything accumulated here would be a leak that
    /// grows with how fast the user swipes.
    func testOverlappingTransitionsAreIdempotent() {
        var s = state()
        let first = WindowEventReducer.reduce(&s, .spaceTransitionStarted)
        let snapshot = s.windows
        let second = WindowEventReducer.reduce(&s, .spaceTransitionStarted)
        XCTAssertEqual(first, second)
        XCTAssertEqual(s.windows, snapshot)
        XCTAssertEqual(s.currentSpaceId, 1)
    }

    // MARK: - G. A window admitted on attention learns its Space when its discovery lands

    private func discoveryLanded(_ wid: CGWindowID, spaceIds: [UInt64]) -> ReducerInput {
        .discoveryLanded(wid: wid, accepted: true, newlyTracked: false, adoptedAsInactiveTab: false,
                         spaceMembership: .known(spaceIds), isOrderedIn: true, tabGroup: .standalone)
    }

    /// Without the membership, the app confirming the close is read as out of scope and the window is kept.
    func testAWindowAdmittedOnAttentionLearnsItsSpaceWhenDiscoveryLands() {
        var s = state()
        _ = WindowEventReducer.reduce(&s, discoveryLanded(Self.widA, spaceIds: [1]))
        XCTAssertEqual(s.window(Self.widA)?.spaceMembershipObservation, .known([1]))
    }

    func testALaterDiscoveryDoesNotOverwriteAnObservedMembership() {
        var s = state()
        s.windows[1].spaceMembershipObservation = .known([2])
        _ = WindowEventReducer.reduce(&s, discoveryLanded(Self.widB, spaceIds: [1]))
        XCTAssertEqual(s.window(Self.widB)?.spaceMembershipObservation, .known([2]))
        XCTAssertEqual(s.window(Self.widB)?.spaceIds, [2])
    }

    // MARK: - H. A window discovered with no frame asks the WindowServer for one

    /// A window created at 0x0 and sized a millisecond later: the resize arrived while it was untracked,
    /// nothing re-read the frame, and the tile kept a 0x0 window whose capture never matched it.
    func testADiscoveryWithNoFrameAsksTheWindowServerForOne() {
        var s = state()
        s.windows[0].size = CGSize(width: 0, height: 0)
        let effects = WindowEventReducer.reduce(&s, discoveryLanded(Self.widA, spaceIds: [1]))
        XCTAssertTrue(effects.contains(.queryWindowServerState(wids: [Self.widA])))
    }

    func testADiscoveryWithAFrameAsksNothingMore() {
        var s = state()
        let effects = WindowEventReducer.reduce(&s, discoveryLanded(Self.widA, spaceIds: [1]))
        XCTAssertFalse(effects.contains(.queryWindowServerState(wids: [Self.widA])))
    }

    // MARK: - I. A tabbed window with many tabs

    /// `tabs` native tabs of one window, first tab active, mixed into the list with other apps' windows.
    private func manyTabs(_ tabs: Int, others: Int) -> TrackedWindowState {
        var s = state()
        s.windows = []
        let wids = (0..<tabs).map { CGWindowID(100 + $0) }
        for i in 0..<max(tabs, others) {
            if i < others {
                var other = window(CGWindowID(9000 + i), spaceId: 1, order: s.windows.count)
                other.pid = 1
                other.isOrderedIn = true
                s.windows.append(other)
            }
            if i < tabs {
                var tab = window(wids[i], spaceId: 1, order: s.windows.count)
                tab.spaceIsBorrowed = i > 0
                tab.isOrderedIn = i == 0
                s.windows.append(tab)
            }
        }
        for i in s.windows.indices { s.windows[i].focusedAt = 1000 - Double(i) }
        s.now = 2000
        s.formGroup(wids, representative: wids[0], reason: "test")
        return s
    }

    /// The same five events the WindowServer and the app send for one tab switch.
    private func switchTab(_ s: inout TrackedWindowState, from old: CGWindowID, to new: CGWindowID) -> [ReducerEffect] {
        [.spaceMembershipChanged(wid: new, spaceId: 1, added: true, now: s.now, inSpaceTransition: false),
         .windowOrderedIn(wid: new, now: s.now, inSpaceTransition: false),
         .windowOrderedOut(wid: old, inSpaceTransition: false),
         .spaceMembershipChanged(wid: old, spaceId: 1, added: false, now: s.now, inSpaceTransition: false),
         .attentionCommitted(wid: new, observed: new, at: s.now + 1)].flatMap { WindowEventReducer.reduce(&s, $0) }
    }

    /// Small groups are looked up by scanning the list and large ones through an index, so both sizes are pinned.
    func testATabSwitchMovesTheTileAndNothingElseAtAnyGroupSize() {
        for tabs in [2, 5, 12, 13, 80] {
            var s = manyTabs(tabs, others: 40)
            let old: CGWindowID = 100, new = CGWindowID(100 + tabs - 1), wids = (0..<tabs).map { CGWindowID(100 + $0) }
            let order = s.windows.map { $0.id }, others = s.windows.filter { $0.pid == 1 }.map { $0.spaceIds }
            _ = switchTab(&s, from: old, to: new)
            XCTAssertEqual(s.groups.membersByGroup.count, 1, "\(tabs) tabs")
            XCTAssertEqual(s.groups.membersByGroup.values.first.map { Set($0) }, Set(wids), "\(tabs) tabs")
            XCTAssertEqual(s.windows.filter { $0.pid == Self.pid && !s.isTabbed($0) }.map { $0.wid }, [new], "\(tabs) tabs")
            XCTAssertEqual(s.window(new)?.spaceIsBorrowed, false, "\(tabs) tabs")
            for wid in wids where wid != new {
                XCTAssertEqual(s.window(wid)?.spaceIds, [1], "\(tabs) tabs, #\(wid)")
                XCTAssertEqual(s.window(wid)?.spaceIsBorrowed, true, "\(tabs) tabs, #\(wid)")
            }
            XCTAssertEqual(s.windows.map { $0.id }, order, "the reducer never reorders the list")
            XCTAssertEqual(s.windows.filter { $0.pid == 1 }.map { $0.spaceIds }, others)
            let settled = s
            XCTAssertTrue(WindowEventReducer.reconcile(&s).allSatisfy { if case .log = $0 { return true } else { return false } })
            XCTAssertEqual(s.groups, settled.groups, "\(tabs) tabs: a second pass changes nothing")
            XCTAssertEqual(s.windows, settled.windows, "\(tabs) tabs: a second pass changes nothing")
        }
    }

    func testEveryTabMirrorsItsOwnActiveTab() {
        var s = manyTabs(30, others: 5)
        s.formGroup([9000, 9001, 9002], representative: 9000, reason: "test")
        s.windows[s.windowIndex(100)!].isMinimized = true
        s.windows[s.windowIndex(9000)!].isFullscreen = true
        _ = WindowEventReducer.reconcile(&s)
        XCTAssertEqual(s.windows.filter { s.isTabbed($0) }.count, 29 + 2)
        for w in s.windows where s.isTabbed(w) {
            XCTAssertEqual(w.isMinimized, w.pid == Self.pid, w.id)
            XCTAssertEqual(w.isFullscreen, w.pid == 1, w.id)
            XCTAssertEqual(w.isFullscreenMirrored, w.pid == 1, w.id)
        }
    }

    /// The oracle is the definition: the first window in list order, other than this one, that is a member of
    /// its group and is not tabbed. Registries come from random operations, and some members, the
    /// representative included, are missing from the list or listed twice.
    func testActiveTabSiblingIsTheFirstUntabbedMemberInTheList() {
        var rng = SystemRandomNumberGenerator()
        var found = 0, representativeMissing = 0
        for _ in 0..<500 {
            var s = TrackedWindowState()
            let wids = (1...12).map { CGWindowID($0) }
            for _ in 0..<Int.random(in: 1...8, using: &rng) {
                let picked = Array(wids.shuffled(using: &rng).prefix(Int.random(in: 1...7, using: &rng)))
                switch Int.random(in: 0...3, using: &rng) {
                case 0: s.removeFromGroup(picked[0], reason: "test")
                case 1: s.setGroupRepresentative(picked[0], reason: "test")
                default: s.formGroup(picked, representative: picked.randomElement(using: &rng)!, reason: "test")
                }
            }
            let listed = wids.filter { _ in Int.random(in: 0...3, using: &rng) > 0 }.shuffled(using: &rng)
            s.windows = listed.enumerated().map { window($1, spaceId: 1, order: $0) }
            if let twin = listed.randomElement(using: &rng) {
                var w = window(twin, spaceId: 2, order: listed.count)
                w.id = "twin"
                s.windows.insert(w, at: Int.random(in: 0...s.windows.count, using: &rng))
            }
            s.windows.append(TrackedWindow(id: "pid-1", wid: nil, pid: 1))
            for w in s.windows {
                let members = w.wid.flatMap { s.groups.siblingWids(of: $0) } ?? []
                let expected = s.windows.first { $0.id != w.id && !s.isTabbed($0) && $0.wid.map { members.contains($0) } ?? false }
                XCTAssertEqual(s.activeTabSibling(of: w), expected)
                if expected != nil { found += 1 }
                if let gid = w.wid.flatMap({ s.groups.groupId(of: $0) }), let rep = s.groups.representativeByGroup[gid],
                   s.window(rep) == nil { representativeMissing += 1 }
            }
        }
        XCTAssertGreaterThan(found, 200, "the comparison would pass vacuously")
        XCTAssertGreaterThan(representativeMissing, 200, "the missing representative is never exercised")
    }

    func testWindowIndexesFindWhatAScanFinds() {
        var s = manyTabs(20, others: 20)
        s.windows.insert(TrackedWindow(id: "pid-1", wid: nil, pid: 1), at: 3)
        var twin = window(105, spaceId: 2, order: 99)
        twin.id = "twin"
        s.windows.append(twin)
        for lookups in [0, 12, 13, 1000] {
            let indexes = TrackedWindowState.WindowIndexes(s, lookups: lookups)
            for wid in s.windows.compactMap({ $0.wid }) + [0, 77] {
                XCTAssertEqual(indexes.index(of: wid, in: s), s.windowIndex(wid), "\(lookups) lookups, #\(wid)")
            }
        }
    }
}
