import XCTest

final class AxObserverHealthTests: XCTestCase {
    private let process = ProcessGeneration(pid: 42, generation: 1)
    private let replacement = ProcessGeneration(pid: 42, generation: 2)
    private let other = ProcessGeneration(pid: 84, generation: 1)
    private let policy = AxObserverRetryPolicy(shortRetryLimit: 2, initialRetryDelay: 10,
                                               maximumRetryDelay: 20, initialSparseDelay: 25,
                                               sparseCooldown: 100)

    private func time(_ rawValue: UInt64) -> MonotonicTimestamp { MonotonicTimestamp(rawValue: rawValue) }

    private func state(_ processes: [ProcessGeneration] = []) -> AxObserverHealthState {
        var state = AxObserverHealthState()
        for process in processes { _ = AxObserverHealth.reduce(
            &state,
            .processStarted(process),
            policy: policy
        ) }
        return state
    }

    private func begin(_ state: inout AxObserverHealthState, _ process: ProcessGeneration,
                       _ capability: AxNotificationCapability = .focusedWindowChanged) -> UInt64 {
        guard case let .subscriptionStarted(_, generation) = AxObserverHealth.reduce(
            &state, .beginSubscription(process, capability), policy: policy
        ) else { return 0 }
        return generation
    }

    private func complete(_ state: inout AxObserverHealthState, _ process: ProcessGeneration,
                          _ generation: UInt64, _ capability: AxNotificationCapability,
                          _ result: AxSubscriptionResult, _ at: UInt64 = 0) -> AxObserverHealthDecision {
        AxObserverHealth.reduce(
            &state,
            .subscriptionResult(process, observerGeneration: generation, capability,
                                result, at: time(at)),
            policy: policy
        )
    }

    private let enabled = AxNotificationCapability.allCases.filter { $0.isEnabled }

    /// One retry as the registry runs it: trigger, then start whatever the reducer released.
    private func ask(_ state: inout AxObserverHealthState, _ process: ProcessGeneration, _ at: UInt64,
                     _ trigger: AxRecoveryTrigger = .recoveryTick) -> [AxNotificationCapability] {
        _ = AxObserverHealth.reduce(&state, .recoveryTriggered(process, trigger, at: time(at)), policy: policy)
        return enabled.filter { begin(&state, process, $0) != 0 }
    }

    /// Everything refused three times over, which spends the two short retries. The next retry is due at 55.
    private func silentState() -> AxObserverHealthState {
        var state = state([process])
        for at in [0, 10, 30] as [UInt64] {
            for capability in ask(&state, process, at) {
                _ = complete(&state, process, 1, capability, .failed(.cannotComplete), at)
            }
        }
        return state
    }

    private func states(_ state: AxObserverHealthState) -> [AxNotificationCapability: AxNotificationState] {
        (state.entry(for: process)?.notifications ?? [:]).filter { $0.key.isEnabled }
    }

    func testObserverCreationFailureHasABoundedRecoverableStage() {
        var state = state([process])
        guard case let .observerCreationStarted(generation) = AxObserverHealth.reduce(&state,
            .beginObserverCreation(process, at: time(0)), policy: policy) else {
            return XCTFail("creation did not start")
        }
        XCTAssertEqual(AxObserverHealth.reduce(&state, .observerCreationResult(process,
            observerGeneration: generation, error: .genericFailure, at: time(0)), policy: policy),
            .observerCreationRetry(at: time(25)))
        XCTAssertEqual(AxObserverHealth.reduce(&state, .beginObserverCreation(process, at: time(24)),
            policy: policy), .ignored(.cooldown))
        guard case let .observerCreationStarted(retryGeneration) = AxObserverHealth.reduce(&state,
            .beginObserverCreation(process, at: time(25)), policy: policy) else {
            return XCTFail("creation did not retry")
        }
        XCTAssertEqual(retryGeneration, generation + 1)
        XCTAssertEqual(AxObserverHealth.reduce(&state, .observerCreationResult(process,
            observerGeneration: retryGeneration, error: nil, at: time(26)), policy: policy),
            .observerReady(observerGeneration: retryGeneration))
        XCTAssertEqual(state.entry(for: process)?.observer, .ready)
    }

    func testSuccessfulObserverCreationResetsFailureBackoff() {
        var state = state([process])
        guard case let .observerCreationStarted(first) = AxObserverHealth.reduce(&state,
            .beginObserverCreation(process, at: time(0)), policy: policy) else {
            return XCTFail("creation did not start")
        }
        _ = AxObserverHealth.reduce(&state, .observerCreationResult(process,
            observerGeneration: first, error: .genericFailure, at: time(0)), policy: policy)
        guard case let .observerCreationStarted(second) = AxObserverHealth.reduce(&state,
            .beginObserverCreation(process, at: time(25)), policy: policy) else {
            return XCTFail("creation did not retry")
        }
        _ = AxObserverHealth.reduce(&state, .observerCreationResult(process,
            observerGeneration: second, error: nil, at: time(26)), policy: policy)
        guard case let .subscriptionStarted(_, generation) = AxObserverHealth.reduce(&state,
            .beginSubscription(process, .titleChanged)) else { return XCTFail("subscription did not start") }
        guard case let .observerRebuildRequired(_, replacement) = AxObserverHealth.reduce(&state,
            .subscriptionResult(process, observerGeneration: generation, .titleChanged,
                .failed(.invalidObserver), at: time(27)), policy: policy) else {
            return XCTFail("observer rebuild did not start")
        }
        XCTAssertEqual(AxObserverHealth.reduce(&state, .observerCreationResult(process,
            observerGeneration: replacement, error: .genericFailure, at: time(30)), policy: policy),
            .observerCreationRetry(at: time(55)))
    }

    func testSuccessAndAlreadyRegisteredSubscribeTheirCapability() {
        for result in [AxSubscriptionResult.success, .alreadyRegistered] {
            var state = state([process])
            let generation = begin(&state, process)
            XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, result, 7),
                           .capabilitySubscribed(.focusedWindowChanged))
            XCTAssertEqual(state.entry(for: process)?.capabilities, [.focusedWindowChanged])
            XCTAssertEqual(state.entry(for: process)?.lifecycle, .healthy)
        }
    }

    func testUnsupportedAndNotImplementedAreIndependent() {
        for result in [AxSubscriptionResult.failed(.notificationUnsupported), .failed(.notImplemented)] {
            var state = state([process])
            var generation = begin(&state, process, .focusedWindowChanged)
            _ = complete(&state, process, generation, .focusedWindowChanged, .success)
            generation = begin(&state, process, .mainWindowChanged)
            XCTAssertEqual(complete(&state, process, generation, .mainWindowChanged, result),
                           .capabilityUnsupported(.mainWindowChanged))
            XCTAssertEqual(state.entry(for: process)?.notifications[.focusedWindowChanged], .subscribed)
            XCTAssertEqual(state.entry(for: process)?.notifications[.mainWindowChanged], .unsupported)
            XCTAssertEqual(state.entry(for: process)?.lifecycle, .healthy)
        }
    }

    func testCannotCompleteUsesShortExponentialBudgetThenSparseCooldown() {
        var state = state([process])
        var generation = begin(&state, process)
        XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 0),
                       .retryScheduled(.focusedWindowChanged, at: time(10), sparse: false))
        XCTAssertEqual(state.entry(for: process)?.lifecycle, .unresponsive)
        _ = AxObserverHealth.reduce(&state, .cooldownElapsed(process, at: time(10)), policy: policy)
        generation = begin(&state, process)
        XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 10),
                       .retryScheduled(.focusedWindowChanged, at: time(30), sparse: false))
        _ = AxObserverHealth.reduce(&state, .cooldownElapsed(process, at: time(30)), policy: policy)
        generation = begin(&state, process)
        XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 30),
                       .retryScheduled(.focusedWindowChanged, at: time(55), sparse: true))
        XCTAssertEqual(state.entry(for: process)?.diagnostics.nextRetry, time(55))
    }

    /// The sparse tier doubles up to the cooldown and stays there, so an app that starts answering again is
    /// asked within seconds instead of waiting out a flat cooldown.
    func testSparseCooldownGrowsToTheCapAndStaysThere() {
        var state = state([process])
        var at: UInt64 = 0
        for expected in [10, 30, 55, 105, 205, 305] {
            let generation = begin(&state, process)
            XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), at),
                           .retryScheduled(.focusedWindowChanged, at: time(UInt64(expected)),
                                           sparse: expected >= 55))
            at = UInt64(expected)
            _ = AxObserverHealth.reduce(&state, .cooldownElapsed(process, at: time(at)), policy: policy)
        }
    }

    func testCannotCompleteBudgetIsIndependentPerCapability() {
        var state = state([process])
        var generation = begin(&state, process, .focusedWindowChanged)
        _ = complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 0)
        _ = AxObserverHealth.reduce(&state, .cooldownElapsed(process, at: time(10)), policy: policy)
        generation = begin(&state, process, .focusedWindowChanged)
        _ = complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 10)
        generation = begin(&state, process, .mainWindowChanged)
        XCTAssertEqual(complete(&state, process, generation, .mainWindowChanged, .failed(.cannotComplete), 10),
                       .retryScheduled(.mainWindowChanged, at: time(20), sparse: false))
        XCTAssertEqual(state.entry(for: process)?.diagnostics.capabilityConsecutiveCannotComplete,
                       [.focusedWindowChanged: 2, .mainWindowChanged: 1])
        XCTAssertEqual(state.entry(for: process)?.diagnostics.consecutiveCannotComplete, 2)
        XCTAssertEqual(state.entry(for: process)?.diagnostics.capabilityAttemptCounts,
                       [.focusedWindowChanged: 2, .mainWindowChanged: 1])
        XCTAssertEqual(state.entry(for: process)?.diagnostics.attemptCount, 3)
    }

    func testSuccessAndCallbackDoNotResetAnotherCapabilityBudget() {
        var state = state([process])
        var generation = begin(&state, process, .focusedWindowChanged)
        _ = complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 0)
        _ = AxObserverHealth.reduce(&state, .cooldownElapsed(process, at: time(10)), policy: policy)
        generation = begin(&state, process, .mainWindowChanged)
        _ = complete(&state, process, generation, .mainWindowChanged, .success, 10)
        _ = AxObserverHealth.reduce(&state, .callback(process, observerGeneration: generation,
                                                      .mainWindowChanged, at: time(11)), policy: policy)
        generation = begin(&state, process, .focusedWindowChanged)
        XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 11),
                       .retryScheduled(.focusedWindowChanged, at: time(31), sparse: false))
        XCTAssertEqual(state.entry(for: process)?.diagnostics.capabilityConsecutiveCannotComplete,
                       [.focusedWindowChanged: 2])
    }

    func testCooldownDoesNotBecomeHealthyAndCanRetryIndefinitely() {
        var state = state([process])
        let generation = begin(&state, process)
        _ = complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 0)
        XCTAssertEqual(
            AxObserverHealth.reduce(&state, .cooldownElapsed(process, at: time(9)), policy: policy),
            .ignored(.cooldown)
        )
        XCTAssertEqual(state.entry(for: process)?.lifecycle, .unresponsive)
        XCTAssertEqual(
            AxObserverHealth.reduce(&state, .cooldownElapsed(process, at: time(10)), policy: policy),
            .recoveryStarted(.recoveryTick)
        )
        XCTAssertEqual(state.entry(for: process)?.lifecycle, .recovering)
        XCTAssertEqual(state.entry(for: process)?.notifications[.focusedWindowChanged], .unattempted)
    }

    /// Nothing in cooldown, nothing to tick for: a healthy machine schedules no recovery wake-up at all.
    func testRecoveryTickIsOwedOnlyWhileSomethingWaitsOutACooldown() {
        var state = state([process, other])
        XCTAssertFalse(state.awaitsRecovery)
        let generation = begin(&state, process)
        _ = complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 0)
        XCTAssertTrue(state.awaitsRecovery)
        _ = AxObserverHealth.reduce(&state, .cooldownElapsed(process, at: time(10)), policy: policy)
        XCTAssertFalse(state.awaitsRecovery)
        guard case let .observerCreationStarted(creation) = AxObserverHealth.reduce(&state,
            .beginObserverCreation(other, at: time(0)), policy: policy) else { return XCTFail("creation did not start") }
        _ = AxObserverHealth.reduce(&state, .observerCreationResult(other, observerGeneration: creation,
            error: .genericFailure, at: time(0)), policy: policy)
        XCTAssertTrue(state.awaitsRecovery)
    }

    func testEveryBoundedRecoveryTriggerTransitionsWhenPermitted() {
        let triggers: [AxRecoveryTrigger] = [.processBecameFrontmost, .wake, .unlock, .recoveryTick]
        for trigger in triggers {
            var state = state([process])
            let generation = begin(&state, process)
            _ = complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 0)
            XCTAssertEqual(AxObserverHealth.reduce(&state, .recoveryTriggered(process, trigger, at: time(10)),
                                                   policy: policy), .recoveryStarted(trigger))
            XCTAssertEqual(state.entry(for: process)?.lifecycle, .recovering)
        }
    }

    func testSuccessfulAxCallBypassesCooldownWithoutResettingCapabilityBudget() {
        var state = state([process])
        let generation = begin(&state, process)
        _ = complete(&state, process, generation, .focusedWindowChanged, .failed(.cannotComplete), 0)
        XCTAssertEqual(AxObserverHealth.reduce(&state, .recoveryTriggered(process, .otherAxCallSucceeded,
                                                                          at: time(1)), policy: policy),
                       .recoveryStarted(.otherAxCallSucceeded))
        XCTAssertEqual(state.entry(for: process)?.diagnostics.capabilityConsecutiveCannotComplete,
                       [.focusedWindowChanged: 1])
    }

    /// The short retries ask for everything, and still do when only some notifications have run out of them.
    func testShortRetriesAskForEveryNotification() {
        var state = state([process])
        for at in [0, 10, 30] as [UInt64] {
            XCTAssertEqual(ask(&state, process, at), enabled)
            for capability in enabled where at < 30 || capability != .elementDestroyed {
                _ = complete(&state, process, 1, capability, .failed(.cannotComplete), at)
            }
        }
        XCTAssertEqual(ask(&state, process, 55), enabled.filter { $0 != .elementDestroyed },
                       "one is still out, so this process is not known to be silent")
    }

    /// One question per retry, whatever else wants to retry meanwhile: the timers of the last full round, the
    /// tick, an activation or a wake.
    func testSilentProcessIsAskedForOneNotificationAtATime() {
        var state = silentState()
        XCTAssertEqual(ask(&state, process, 54), [])
        XCTAssertEqual(ask(&state, process, 55), [.focusedWindowChanged])
        for trigger in [AxRecoveryTrigger.recoveryTick, .processBecameFrontmost, .wake, .unlock] {
            XCTAssertEqual(ask(&state, process, 200, trigger), [])
        }
        XCTAssertEqual(state.entry(for: process)?.diagnostics.attemptCount, enabled.count * 3 + 1)
    }

    /// An unanswered probe leaves exactly what asking for everything would have: same tiers, same deadline.
    func testUnansweredProbeCountsAsARefusalOfEverythingWaiting() {
        var probed = silentState()
        var askedForAll = probed
        XCTAssertEqual(ask(&probed, process, 55).count, 1)
        XCTAssertEqual(complete(&probed, process, 1, .focusedWindowChanged, .failed(.cannotComplete), 55),
                       .retryScheduled(.focusedWindowChanged, at: time(105), sparse: true))
        XCTAssertEqual(ask(&askedForAll, process, 55, .otherAxCallSucceeded), enabled)
        for capability in enabled { _ = complete(&askedForAll, process, 1, capability, .failed(.cannotComplete), 55) }
        XCTAssertEqual(states(probed), states(askedForAll))
        XCTAssertEqual(probed.entry(for: process)?.diagnostics.capabilityConsecutiveCannotComplete,
                       askedForAll.entry(for: process)?.diagnostics.capabilityConsecutiveCannotComplete)
        XCTAssertEqual(ask(&probed, process, 104), [])
        XCTAssertEqual(ask(&probed, process, 105).count, 1)
    }

    /// A hung app, which times out instead of refusing, is asked for everything on every retry.
    func testHungProcessIsAskedForEveryNotificationEveryTime() {
        var state = state([process])
        for at in [0, 10, 30, 55, 105, 205, 305] as [UInt64] {
            XCTAssertEqual(ask(&state, process, at), enabled)
            for capability in enabled { _ = complete(&state, process, 1, capability, .failed(.timedOut), at) }
        }
    }

    /// The probe follows what the process did last, so an app that hangs after refusing, or the other way
    /// round, changes over at its next retry. Either way the unanswered probe leaves the same deadline.
    func testProbeStopsWhenTheProcessHangsAndResumesWhenItRefuses() {
        var state = silentState()
        XCTAssertEqual(ask(&state, process, 55), [.focusedWindowChanged])
        XCTAssertEqual(complete(&state, process, 1, .focusedWindowChanged, .failed(.timedOut), 56),
                       .retryScheduled(.focusedWindowChanged, at: time(106), sparse: true))
        XCTAssertEqual(ask(&state, process, 106), enabled)
        for capability in enabled { _ = complete(&state, process, 1, capability, .failed(.cannotComplete), 106) }
        XCTAssertEqual(ask(&state, process, 206).count, 1)
    }

    func testUnansweredCallIsARefusalOrATimeoutByHowLongItTook() {
        XCTAssertEqual(AxObserverError.unanswered(after: 0.0001), .cannotComplete)
        XCTAssertEqual(AxObserverError.unanswered(after: 0.05), .cannotComplete)
        XCTAssertEqual(AxObserverError.unanswered(after: 0.95), .timedOut)
        XCTAssertEqual(AxObserverError.unanswered(after: 1), .timedOut)
    }

    func testAnsweredProbeReleasesEverythingWaitingAtOnce() {
        for result in [AxSubscriptionResult.success, .alreadyRegistered] {
            var state = silentState()
            _ = ask(&state, process, 55)
            XCTAssertEqual(complete(&state, process, 1, .focusedWindowChanged, result, 56),
                           .capabilitySubscribed(.focusedWindowChanged))
            for capability in enabled.dropFirst() {
                XCTAssertNotEqual(begin(&state, process, capability), 0)
                XCTAssertEqual(complete(&state, process, 1, capability, .success, 56), .capabilitySubscribed(capability))
            }
            XCTAssertEqual(state.entry(for: process)?.capabilities, Set(enabled))
            XCTAssertEqual(state.entry(for: process)?.lifecycle, .healthy)
        }
    }

    /// Refusing the one notification it was probed with is an answer: that refusal keeps its own handling,
    /// and the process is not taken for a silent one.
    func testProbeRefusedForItsOwnSakeStillReleasesTheRest() {
        let refusals: [(AxSubscriptionResult, AxNotificationState)] = [
            (.failed(.notificationUnsupported), .unsupported), (.failed(.notImplemented), .unsupported),
            (.failed(.genericFailure), .cooldown(until: time(156))), (.failed(.invalidArgument), .cooldown(until: time(156))),
        ]
        for (result, expected) in refusals {
            var state = silentState()
            _ = ask(&state, process, 55)
            _ = complete(&state, process, 1, .focusedWindowChanged, result, 56)
            XCTAssertEqual(state.entry(for: process)?.notifications[.focusedWindowChanged], expected)
            for capability in enabled.dropFirst() { XCTAssertNotEqual(begin(&state, process, capability), 0) }
        }
    }

    /// Answering once does not vouch for the rest: each that fails goes back to its own sparse wait, and with
    /// a working subscription the process gets them all retried, not probed.
    func testProbeSucceedsWhileTheRestFail() {
        var state = silentState()
        _ = ask(&state, process, 55)
        _ = complete(&state, process, 1, .focusedWindowChanged, .success, 56)
        for capability in enabled.dropFirst() {
            _ = begin(&state, process, capability)
            XCTAssertEqual(complete(&state, process, 1, capability, .failed(.cannotComplete), 56),
                           .retryScheduled(capability, at: time(106), sparse: true))
        }
        XCTAssertEqual(ask(&state, process, 106), Array(enabled.dropFirst()))
    }

    /// An app that accepts some notifications and refuses others is not silent.
    func testMixedAppKeepsRetryingEachRefusedNotification() {
        var state = state([process])
        for at in [0, 10, 30, 55, 105] as [UInt64] {
            let asked = ask(&state, process, at)
            XCTAssertEqual(asked, at == 0 ? enabled : [.titleChanged, .windowCreated])
            for capability in asked {
                let result: AxSubscriptionResult = capability == .mainWindowChanged ? .failed(.notificationUnsupported)
                    : [.titleChanged, .windowCreated].contains(capability) ? .failed(.cannotComplete) : .success
                _ = complete(&state, process, 1, capability, result, at)
            }
        }
        XCTAssertEqual(state.entry(for: process)?.capabilities, [.focusedWindowChanged, .elementDestroyed])
        XCTAssertEqual(state.entry(for: process)?.notifications[.mainWindowChanged], .unsupported)
    }

    /// A notification the app never completes must not be the only one ever asked for.
    func testProbeRotatesThroughTheWaitingNotifications() {
        var state = silentState()
        var probed = [AxNotificationCapability]()
        for at in [55, 105, 205, 305, 405, 505] as [UInt64] {
            let asked = ask(&state, process, at)
            XCTAssertEqual(asked.count, 1)
            probed += asked
            _ = complete(&state, process, 1, asked[0], .failed(.cannotComplete), at)
        }
        XCTAssertEqual(probed, enabled + [enabled[0]])
    }

    func testProcessDyingDuringAProbeLeavesNothingBehind() {
        var state = silentState()
        _ = ask(&state, process, 55)
        _ = AxObserverHealth.reduce(&state, .teardown(process), policy: policy)
        for result in [AxSubscriptionResult.success, .failed(.cannotComplete)] {
            XCTAssertEqual(complete(&state, process, 1, .focusedWindowChanged, result, 56), .ignored(.unknownProcess))
        }
        XCTAssertFalse(state.awaitsRecovery)
    }

    /// The pid's next process starts from scratch, whichever way the old probe ends.
    func testPidReusedDuringAProbeStartsOver() {
        for result in [AxSubscriptionResult.success, .failed(.cannotComplete)] {
            var state = silentState()
            _ = ask(&state, process, 55)
            _ = AxObserverHealth.reduce(&state, .processStarted(replacement), policy: policy)
            let fresh = state
            XCTAssertEqual(complete(&state, process, 1, .focusedWindowChanged, result, 56), .ignored(.staleProcessGeneration))
            XCTAssertEqual(ask(&state, process, 200), [])
            XCTAssertEqual(state, fresh)
            XCTAssertEqual(enabled.filter { begin(&state, replacement, $0) != 0 }, enabled)
        }
    }

    /// A rebuilt observer, and a permission that comes back, ask for everything again rather than wait on a
    /// probe whose answer can no longer count.
    func testRebuildAndPermissionLossDropTheProbe() {
        for error in [AxObserverError.invalidUIElement, .invalidObserver, .apiDisabled] {
            var state = silentState()
            _ = ask(&state, process, 55)
            _ = complete(&state, process, 1, .focusedWindowChanged, .failed(error), 56)
            _ = AxObserverHealth.reduce(&state, .globalPermissionRestored(at: time(57)), policy: policy)
            XCTAssertEqual(state.entry(for: process)?.isProbing, false)
            XCTAssertEqual(enabled.filter { begin(&state, process, $0) != 0 }, enabled)
        }
    }

    /// Proof that the process is alive does not wait for the probe.
    func testSuccessfulAxCallAsksForEverythingDuringAProbe() {
        var state = silentState()
        _ = ask(&state, process, 55)
        XCTAssertEqual(ask(&state, process, 56, .otherAxCallSucceeded), Array(enabled.dropFirst()))
        XCTAssertEqual(complete(&state, process, 1, .focusedWindowChanged, .success, 57), .capabilitySubscribed(.focusedWindowChanged))
        XCTAssertEqual(state.entry(for: process)?.notifications[.mainWindowChanged], .subscribing)
    }

    func testInvalidElementAndObserverRebuildAndRejectOldGeneration() {
        for result in [AxSubscriptionResult.failed(.invalidUIElement), .failed(.invalidObserver)] {
            var state = state([process])
            let generation = begin(&state, process)
            XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, result),
                           .observerRebuildRequired(cancelledGeneration: 1, replacementGeneration: 2))
            XCTAssertEqual(state.entry(for: process)?.lifecycle, .recovering)
            XCTAssertEqual(state.entry(for: process)?.notifications[.focusedWindowChanged], .unattempted)
            XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, .success),
                           .ignored(.staleObserverGeneration))
        }
    }

    func testInvalidArgumentAndGenericFailureUseSparseDegradedCooldown() {
        for result in [AxSubscriptionResult.failed(.invalidArgument), .failed(.genericFailure)] {
            var state = state([process])
            let generation = begin(&state, process)
            XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, result, 5),
                           .retryScheduled(.focusedWindowChanged, at: time(105), sparse: true))
            XCTAssertEqual(state.entry(for: process)?.lifecycle, .degraded)
        }
    }

    func testApiDisabledGatesEveryPidUntilGlobalRecovery() {
        var state = state([process, other])
        let generation = begin(&state, process)
        XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, .failed(.apiDisabled)),
                       .globalPermissionFailed)
        XCTAssertTrue(state.hasGlobalPermissionFailure)
        XCTAssertEqual(state.entry(for: other)?.lifecycle, .globalPermissionFailure)
        XCTAssertEqual(AxObserverHealth.reduce(&state, .beginSubscription(other, .mainWindowChanged),
                                               policy: policy), .ignored(.globalPermissionFailure))
        XCTAssertEqual(
            AxObserverHealth.reduce(&state, .globalPermissionRestored(at: time(20)), policy: policy),
            .globalRecoveryStarted([process, other])
        )
        XCTAssertFalse(state.hasGlobalPermissionFailure)
        XCTAssertEqual(state.entry(for: process)?.observer, .absent)
        XCTAssertEqual(AxObserverHealth.reduce(&state,
            .beginObserverCreation(process, at: time(20)), policy: policy),
            .observerCreationStarted(observerGeneration: 2))
        XCTAssertEqual(state.entry(for: other)?.lifecycle, .recovering)
    }

    func testProcessStartedDuringGlobalPermissionFailureJoinsGateAndRecovers() {
        var state = state([process])
        let generation = begin(&state, process)
        _ = complete(&state, process, generation, .focusedWindowChanged, .failed(.apiDisabled))
        XCTAssertEqual(AxObserverHealth.reduce(&state, .processStarted(other), policy: policy),
                       .processRegistered(other))
        XCTAssertEqual(state.entry(for: other)?.lifecycle, .globalPermissionFailure)
        XCTAssertEqual(state.entry(for: other)?.diagnostics.lastError, .apiDisabled)
        XCTAssertEqual(
            AxObserverHealth.reduce(&state, .globalPermissionRestored(at: time(20)), policy: policy),
            .globalRecoveryStarted([process, other])
        )
        XCTAssertEqual(state.entry(for: other)?.lifecycle, .recovering)
        XCTAssertEqual(begin(&state, other), 1)
    }

    func testProcessReplacementDuringGlobalPermissionFailureJoinsGateAndRecovers() {
        var state = state([process])
        let generation = begin(&state, process)
        _ = complete(&state, process, generation, .focusedWindowChanged, .failed(.apiDisabled))
        XCTAssertEqual(AxObserverHealth.reduce(&state, .processStarted(replacement), policy: policy),
                       .processGenerationReplaced(process, cancelledObserverGeneration: generation))
        XCTAssertEqual(state.entry(for: replacement)?.lifecycle, .globalPermissionFailure)
        XCTAssertEqual(state.entry(for: replacement)?.diagnostics.lastError, .apiDisabled)
        _ = AxObserverHealth.reduce(&state, .globalPermissionRestored(at: time(20)), policy: policy)
        XCTAssertEqual(state.entry(for: replacement)?.lifecycle, .recovering)
        XCTAssertEqual(begin(&state, replacement), 1)
    }

    func testCallbackRecordsLivenessWithoutRepairingOtherCapability() {
        var state = state([process])
        var generation = begin(&state, process, .focusedWindowChanged)
        _ = complete(&state, process, generation, .focusedWindowChanged, .success)
        generation = begin(&state, process, .mainWindowChanged)
        _ = complete(&state, process, generation, .mainWindowChanged, .failed(.genericFailure))
        XCTAssertEqual(AxObserverHealth.reduce(&state, .callback(process, observerGeneration: generation,
                                                                 .focusedWindowChanged, at: time(9)),
                                               policy: policy),
                       .callbackAccepted(.focusedWindowChanged))
        XCTAssertEqual(state.entry(for: process)?.lifecycle, .degraded)
        XCTAssertEqual(state.entry(for: process)?.notifications[.mainWindowChanged], .cooldown(until: time(100)))
    }

    func testPidGenerationReplacementKeepsOneFreshObserverState() {
        var state = state([process])
        _ = begin(&state, process)
        XCTAssertEqual(AxObserverHealth.reduce(&state, .processStarted(replacement), policy: policy),
                       .processGenerationReplaced(process, cancelledObserverGeneration: 1))
        XCTAssertEqual(state.entries.count, 1)
        XCTAssertNil(state.entry(for: process))
        XCTAssertEqual(state.entry(for: replacement)?.diagnostics, AxObserverDiagnostics())
        XCTAssertEqual(complete(&state, process, 1, .focusedWindowChanged, .success),
                       .ignored(.staleProcessGeneration))
    }

    func testTeardownCancelsGenerationAndLateWorkCannotReachPidReuse() {
        var state = state([process])
        let generation = begin(&state, process)
        XCTAssertEqual(AxObserverHealth.reduce(&state, .teardown(process), policy: policy),
                       .tornDown(cancelledObserverGeneration: generation))
        XCTAssertTrue(state.entries.isEmpty)
        XCTAssertEqual(complete(&state, process, generation, .focusedWindowChanged, .success),
                       .ignored(.unknownProcess))
        _ = AxObserverHealth.reduce(&state, .processStarted(replacement), policy: policy)
        XCTAssertEqual(state.entry(for: replacement)?.diagnostics.observerGeneration, 0)
        XCTAssertEqual(
            state.entry(for: replacement)?.notifications.values.filter { $0 == .unattempted }.count,
            AxNotificationCapability.allCases.count
        )
    }

    /// **The subscription surface stays narrow.** Broad AX subscriptions are what harmed JetBrains-derived
    /// apps, LibreOffice and MATLAB, so the set this provider DEPENDS on is enumerated here and anything
    /// else has to be optional and off by default. A new capability that is neither fails here, which is
    /// the point.
    ///
    /// Three have been added deliberately, and every one of them REPLACES work the app was already doing
    /// rather than widening the surface. `titleChanged` replaces AX reads made against every app on every
    /// order event. `elementDestroyed` is the only prompt signal for a close while minimized, app-hidden, on
    /// another Space or as a background tab, and its matching order-out consumes the one duplicate probe.
    /// `windowCreated` carries a live element and its tab group while WindowServer remains the primary
    /// physical discovery trigger. All three are window-level notifications, not element-level streams.
    /// `focusedUIElementChanged` is the one that must never appear here.
    func testCapabilitySurfaceHasOnlyNarrowCoreNotifications() {
        let core = Set(AxNotificationCapability.allCases.filter { $0.isEnabled })
        XCTAssertEqual(core, [.focusedWindowChanged, .mainWindowChanged, .titleChanged,
                              .windowCreated, .elementDestroyed],
                       "a capability was added to the set every app gets subscribed to")
        XCTAssertFalse(AxNotificationCapability.focusedTabProbeEnabled,
                       "the focused-tab probe is a measurement and must stay off by default")
    }


    // MARK: the optional focused-tab probe

    /// **An app refusing an optional notification is not an unhealthy app.** The probe registers a private
    /// notification on every process; most will not support it, and treating that as a provider failure would
    /// quarantine half the machine over a measurement nothing depends on.
    func testUnsupportedOptionalCapabilityLeavesTheProviderHealthy() {
        var s = state([process])
        for capability in [AxNotificationCapability.focusedWindowChanged, .mainWindowChanged] {
            _ = AxObserverHealth.reduce(&s, .beginSubscription(process, capability), policy: policy)
            _ = AxObserverHealth.reduce(&s, .subscriptionResult(process, observerGeneration: 1, capability,
                                                                .success, at: time(1)), policy: policy)
        }
        _ = AxObserverHealth.reduce(&s, .beginSubscription(process, .focusedTabChanged), policy: policy)
        _ = AxObserverHealth.reduce(&s, .subscriptionResult(process, observerGeneration: 1, .focusedTabChanged,
                                                            .failed(.notificationUnsupported), at: time(2)),
                                    policy: policy)
        XCTAssertEqual(s.entry(for: process)?.lifecycle, .healthy)
        XCTAssertEqual(s.entry(for: process)?.notifications[.focusedTabChanged], .unsupported)
        XCTAssertTrue(s.entry(for: process)!.capabilities.contains(.focusedWindowChanged))
    }

    func testDestroyDeliveryOnlySuppressesTheMatchingWindowsNextProbe() {
        var correlation = AxDestroyCorrelation()
        correlation.note(10, at: 1)
        XCTAssertTrue(correlation.shouldProbe(11, at: 1.1))
        XCTAssertFalse(correlation.shouldProbe(10, at: 1.2))
        XCTAssertTrue(correlation.shouldProbe(10, at: 1.3), "the correlation is single-use")
    }

    func testStaleDestroyDeliveryDoesNotSuppressAProbe() {
        var correlation = AxDestroyCorrelation()
        correlation.note(10, at: 1)
        XCTAssertTrue(correlation.shouldProbe(10, at: 1 + AxDestroyCorrelation.horizon + 0.001))
    }

    func testAxNodeReplacementAlwaysKeepsTheWindow() {
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .foundReplacement, surfacePresent: false,
            isTabbed: false, groupShrank: false, groupGone: false, axQueryCoversWindow: true, appHidden: false), .replacementFound)
    }

    func testAxDestroyAndWindowServerAbsenceConfirmClose() {
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .noAnswer, surfacePresent: false,
            isTabbed: true, groupShrank: false, groupGone: false, axQueryCoversWindow: false, appHidden: false), .confirmedClosed)
    }

    func testRetainedSurfaceDoesNotShieldSemanticClose() {
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .absent, surfacePresent: true,
            isTabbed: false, groupShrank: false, groupGone: false, axQueryCoversWindow: true, appHidden: false), .confirmedClosed)
    }

    func testWholeTabGroupCloseConfirmsWhenNoPublishedWindowHostsTheGroup() {
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .absent, surfacePresent: true,
            isTabbed: true, groupShrank: false, groupGone: true, axQueryCoversWindow: true, appHidden: false), .confirmedClosed)
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .noAnswer, surfacePresent: true,
            isTabbed: true, groupShrank: false, groupGone: true, axQueryCoversWindow: true, appHidden: false), .inconclusive)
    }

    func testHiddenAppAbsenceRemainsPending() {
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .absent, surfacePresent: true,
            isTabbed: false, groupShrank: false, groupGone: false, axQueryCoversWindow: true, appHidden: true), .inconclusive)
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .absent, surfacePresent: true,
            isTabbed: true, groupShrank: true, groupGone: true, axQueryCoversWindow: true, appHidden: true), .inconclusive)
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .absent, surfacePresent: false,
            isTabbed: false, groupShrank: false, groupGone: false, axQueryCoversWindow: true, appHidden: true), .confirmedClosed)
    }

    func testAmbiguousTabAndOutOfScopeAbsencesRemainPending() {
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .absent, surfacePresent: true,
            isTabbed: true, groupShrank: false, groupGone: false, axQueryCoversWindow: true, appHidden: false), .inconclusive)
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .absent, surfacePresent: true,
            isTabbed: false, groupShrank: false, groupGone: false, axQueryCoversWindow: false, appHidden: false), .inconclusive)
        XCTAssertEqual(AxElementEndPolicy.decide(ax: .absent, surfacePresent: true,
            isTabbed: true, groupShrank: true, groupGone: false, axQueryCoversWindow: true, appHidden: false), .confirmedClosed)
    }

}
