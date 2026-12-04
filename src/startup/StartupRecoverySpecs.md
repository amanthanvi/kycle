# Mandatory input recovery

When required keyboard, Escape, mouse, gesture or scroll monitoring cannot be installed, stop the startup continuation and invalidate all installed input ports and remove the local keyboard monitor and registered Carbon shortcuts. Do not summon the switcher while recovering. Losing Accessibility after startup uses the same budget. Updates, user-requested restarts and other deliberate relaunches do not consume it.

An episode permits seven attempts before the window. After each of the first six failures, restart after 1, 3, 5, 10, 20 and 30 seconds in turn: 69 seconds of waiting, plus the time each new process takes to reach the failing call, so a failure that passes within a minute of the first one heals with no window. After the seventh, keep the process alive with a nonmodal recovery window. The rule is the same at any time since boot. The window's only buttons are Try again and Quit Kycle. Try again explicitly resets the budget and starts a new process; it never resumes a partially initialized process. Quit exits without another scheduled restart. A repeated failure notification in one process neither consumes another attempt nor queues another restart.

While the window is up and the episode has an automatic restart left, check whether input works again, one check at a time and off the main thread: 5 seconds after the window opens and then 5 seconds after each answer, for 24 checks (about two minutes), then 60 seconds after each answer. A check passes when Accessibility reads as granted (asking tccd, as the permission check does) and, when the failure was a tap, a throwaway tap with the same location, options and events as the first tap this process could not create is created; it is never added to a run loop and is invalidated at once. A failure that is not a tap (Accessibility read as revoked) is checked by Accessibility alone. A passing check persists one automatic restart and then restarts; an episode allows three. Restarts after a check leave the failure count at seven, so a process one of them starts that fails again goes straight back to the window and its checks. Once the three are spent, or one cannot be persisted, the window stays with no further checks and only its buttons. Nothing notifies when WindowServer would accept a tap again, which is why this window polls.

So one episode restarts by itself at most nine times: six timed restarts and three after a passing check. An episode ends only when Try again resets it or when a completed startup stays out of recovery for 60 seconds (below). Input that keeps failing therefore never restarts Kycle more than nine times without a click or a minute of working input in between.

Persist the failure, and each automatic restart after a check, before scheduling the restart. Share the budget across failing controls and processes, serialize read/modify/write with a separate file lock, and replace one complete record atomically. A missing record starts a fresh episode. A record without a restart count, written before checks existed, has used none. A corrupt, out-of-range or unwritable record stops automatic recovery immediately rather than granting unlimited retries. Manual retry must successfully reset the record before relaunching.

Only a completed startup followed by 60 seconds without entering recovery clears the budget. Use monotonic process uptime for this interval. A stable older instance cannot erase a newer failure: clearing compares the record generation captured at successful startup, and every failure and automatic restart after a check writes a new one. Closing or crashing early retains the budget; a manual launch alone does not reset it.

Beside the record, `startup-recovery.log` keeps the latest 100 lines, oldest first, each starting with `uptime <n>s:`, the whole seconds of `ProcessInfo.systemUptime` (time awake since the Mac started; a smaller number than the line before means a new boot). It gets a line for each failure (its number, the control that failed, or `accessibility revoked`, and the restart delay or `window shown`), each restart after a passing check (its number of three), each Try again, and each completed startup while a record exists (the failure count it follows). A startup with no record writes nothing. Clearing the record and Try again leave the log. It names no window, app or anything else about what the user is doing. Writing it is best effort under the same lock: an error never changes what the budget allows. The debug profile that Send Feedback copies includes it as "Startup recovery", or `none`; the README's privacy section describes both.

DEBUG lifecycle QA uses the session's isolated Application Support directory. It can fail individual real input-installation sites until a configured number of failures, and inspect the persisted count; the window's check goes through the same injection. It uses production delays, real process relaunches and the real recovery window. Cleanup removes that session's recovery directory and its defaults suite. No signature identity change is part of this feature.

---

## Test scenarios

Mirrors `StartupRecoveryPolicyTests.swift` 1:1. The window, the checks' IPC and the relaunch are AppKit and system calls, not unit-tested.

### A. Persisted budget

- **testSixTimedRestartsWithGrowingDelaysThenTheWindow** — new instances see delays of 1, 3, 5, 10, 20 and 30 seconds, then none; the count stays at seven.
- **testManualRetryStartsANewBudget** — after the window and a restart after a check, Try again starts over at one failure and no automatic restarts.
- **testOnlyUnchangedFailureCanBeClearedByAStableInstance** — clearing with an older generation leaves a newer failure; the current generation clears it.
- **testCorruptRecordDoesNotRestoreAutomaticRetries** — an unreadable record throws instead of granting a restart; Try again recovers.
- **testOutOfRangeRecordFailsClosed** — a failure count outside 1…7 or a restart count outside 0…3 throws, for failures and for restarts after a check.
- **testStorageFailureCannotAuthorizeARestart** — an unwritable directory throws for failures and for restarts after a check.
- **testConcurrentInstancesCannotLoseFailureCounts** — twelve concurrent failures yield exactly six timed restarts and a count of seven.
- **testARecordFromBeforeAutomaticRestartsCountsNoneUsed** — a record with no restart count decodes with none used and keeps its failure count.

### B. Restarts after a passing check

- **testAPassingCheckRestartsAtMostThreeTimesPerEpisode** — three restarts are granted across instances, then none.
- **testAProcessRestartedByACheckThatFailsAgainGoesStraightToTheWindow** — its failure gets no timed restart and keeps the restarts already spent.
- **testACheckCannotRestartWithoutARecordedFailure** — with no record, no restart is granted and nothing is written.
- **testARestartAfterACheckReplacesTheGenerationAStableInstanceCaptured** — a stable instance holding the failure's generation cannot clear the record after a restart was spent.
- **testTheWindowChecksEveryFiveSecondsForTwoMinutesThenEveryMinute** — 24 checks 5 seconds apart, then 60 seconds apart.

### C. Log

- **testTheLogNamesEachFailureAndWhatFollowedWithSecondsOfUptime** — failures, a restart after a check, a completed startup and Try again each write one line with whole seconds of uptime, across instances.
- **testTheLogSurvivesTryAgainAndTheStableClear** — clearing the record and Try again keep earlier lines.
- **testOnlyAStartupThatFollowsAFailureIsLogged** — a startup with no record returns none and writes no log; one after a failure returns its record and logs it.
- **testTheLogKeepsItsLatest100Lines** — 150 events leave the latest 100.
- **testAnUnwritableLogNeverChangesTheBudget** — with the log path unwritable, failures still get their restart delays.

### D. One process

- **testRepeatedFailureNotificationsAreHandledOncePerProcess** — a second failure in the same process is ignored, and a failed process never clears the budget.
- **testClearNeedsOneMinuteAfterReadyNotAfterProcessLaunch** — clearing needs 60 seconds after the completed startup.
- **testFailureDuringTheStableIntervalCancelsReset** — a failure during those 60 seconds keeps the budget.
