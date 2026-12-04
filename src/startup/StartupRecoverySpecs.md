# Mandatory input recovery

When required keyboard, Escape, mouse, gesture or scroll monitoring cannot be installed, stop the startup continuation and invalidate all installed input ports and remove the local keyboard monitor and registered Carbon shortcuts. Do not summon the switcher while recovering. Losing Accessibility after startup uses the same budget. Updates, user-requested restarts and other deliberate relaunches do not consume it.

An episode permits seven attempts before the window. After each of the first six failures, restart after 1, 3, 5, 10, 20 and 30 seconds in turn: 69 seconds of waiting, plus the time each new process takes to reach the failing call, so a failure that passes within a minute of the first one heals with no window. After the seventh, keep the process alive with a nonmodal recovery window. The rule is the same at any time since boot, so a launch by hand into a failure that never passes reaches the window after about 69 seconds and six launches, where 1.0.0 took about 4 seconds: such a failure with Accessibility granted is rare, and a quiet login matters more. The exception is an episode that Try again starts: two timed restarts, after 1 and 3 seconds, then the window, as in 1.0.0, so that a click on a fault that persists is answered within seconds. The window's only buttons are Try again and Quit Kycle. Try again starts a new episode in a new process; it never resumes a partially initialized process. Quit exits without another scheduled restart. A repeated failure notification in one process neither consumes another attempt nor queues another restart.

While the window is up and the episode has an automatic restart left, check whether input works again, one check at a time, off the main thread at user-initiated priority: 24 checks 5 seconds apart (the first 5 seconds after the window opens, each of the other 23 5 seconds after the previous answer: two minutes of waiting, plus each check's own time), then one 60 seconds after each answer, for as long as the window is up. A window that a restart after a check brought back waits 60 seconds per restart already spent before its first check, in place of the first 5 seconds, then follows that cadence (23 more checks 5 seconds apart, then one every 60 seconds): a false pass costs a restart, and this spreads three of them over minutes instead of seconds. Each check first reads the record; if it is gone, cannot be read, belongs to another failure, or has no restart left (another instance replaced, cleared or used it up, as a rule), the window's checks stop. A check passes when Accessibility reads as granted (asking tccd while `TCCAccessCheckAuditToken` resolves; otherwise `AXIsProcessTrustedWithOptions`, which answers from a cache) and, when the failure was a tap, WindowServer accepts a listen-only tap at the same location for the same events as the first tap this process could not create, and that tap is enabled; it is never added to a run loop and is invalidated at once. Listen-only, because an active tap that nothing services would hold the user's input, Try again's click included, whenever the checking thread waits for the processor (the mechanism behind #5911 in `TrackpadEvents`). So a pass shows that WindowServer accepts a tap from this process, not that it would accept the exact tap that failed; a false pass costs one of the bounded restarts. Enabled, because macOS 27.2 can return a listen-only tap that is born disabled while it refuses the active one (upstream AltTab #6160). What a pass shows depends on the control: for `keyboard` and `trackpad-detect`, which are listen-only taps already, exactly what the real tap needs; for `escape`, that key events may be listened to, not that an active tap is allowed; for `mouse`, `scroll` and `trackpad`, only that WindowServer answers. In the plain false pass, when the `trackpad` absorb tap failed and `trackpad-detect` succeeded, the check's tap is the very tap that just succeeded; the minute per restart spent, above, is what bounds that cost. The check makes a key tap only after Accessibility reads as granted, and it is a listen-only key tap of the kind every normal startup already makes (`keyboard`), so it asks macOS for nothing new. Since macOS 10.15 a listen-only tap of key events is governed by Input Monitoring (`kTCCServiceListenEvent`), which macOS ordinarily derives from an Accessibility grant made in System Settings. Where it does not (Accessibility granted by a management profile on macOS 27, upstream AltTab #6160), or if Accessibility is taken away between the read and the tap, creating the tap can fail and can put up macOS's Input Monitoring request. A failure that is not a tap (Accessibility read as revoked) is checked by Accessibility alone. A passing check asks the store for a restart, off the main thread. The store grants it only if the record is still the one this process's failure wrote (the same generation, at the window) and the episode has a restart left, and persists it before answering. The process then restarts on the main thread, unless a Try again or a Quit ran first. An episode allows three such restarts. They leave the failure count at the window, so a process one of them starts that fails again goes straight back to the window and its checks. The checks also stop when the store refuses (the three are spent, or the record is gone or belongs to another failure) or cannot persist the restart; the window then keeps only its buttons. Nothing notifies when WindowServer would accept a tap again, which is why this window polls. A TCC change does notify, and this process listens for it, but the 5-second cadence already covers the first two minutes.

So an episode restarts by itself at most nine times: six timed restarts and three after a passing check, or five (two and three) for an episode that Try again started. The record belongs to one boot, so the bound holds per episode and per boot. An episode ends when Try again starts another, when a completed startup stays out of recovery for 60 seconds (below), or when the Mac restarts. Input that keeps failing therefore never restarts Kycle more than nine times without a click, a minute of working input or a restart of the Mac in between.

Reopening Kycle while it recovers (from Finder, Spotlight or the Dock) brings the window forward if it is up, and otherwise does nothing, instead of opening Settings for the next restart to close.

Before startup, the permission check reads Accessibility on every launch, the timed restarts included. When a readable record of this boot was on disk at launch and Accessibility reads as not granted, hold the permissions window back and read again once a second, through the ordinary permission check, until 10 seconds have passed since the first such read. A grant within them starts as usual. Still not granted after them, request the window as without a record, but keep reading on the recovery window's cadence (every 5 seconds for 24 reads, then every 60 seconds) for as long as startup has not begun, since a grant can arrive with no TCC notification; a read that says granted starts as usual, and the start closes the permissions window. A read that says granted also ends the wait, whether or not one had begun and also when it completed the permissions and queued the start, so a later "not granted" requests the window at once. One read is scheduled at a time: a permission check between reads, such as a burst of TCC notifications right after login, schedules none of its own. Without a record (a first run, an ordinary launch), nothing is held or read; with Accessibility granted and Screen Recording missing, nothing is held. The post-startup "accessibility revoked" path is not held: with Accessibility really gone, live active taps can stall input.

Persist the failure, and each restart after a check, before scheduling the restart. Share the budget across failing controls and processes, serialize read/modify/write with a separate file lock (`startup-recovery.lock`, the file 1.0.0 locks too; retried when a signal interrupts the wait, and failing with the real error), and replace one complete record atomically. The record, `startup-recovery-2.json`, holds the failure count, the restarts after a check, a random generation, whether Try again started the episode, and the boot's `kern.bootsessionuuid`. A missing record, or a readable one written in another boot, starts a fresh episode. The boot is compared after decoding, so a record that does not decode counts in any boot, failing closed, until a completed startup's healthy minute removes it. A corrupt, out-of-range or unwritable record stops automatic recovery at a failure rather than granting unlimited retries. Try again writes a new record without reading the old one, so it recovers from any of these; it must succeed before relaunching.

1.0.0 kept its record in `startup-recovery.json`, allowed at most three failures, and treats a larger count as corrupt, which its healthy startups never clear. So this version never writes that file, and going back to 1.0.0 finds no record of this version's. In the other direction, this version ignores 1.0.0's record and removes it under the lock, as a file only and at best effort, whenever it writes or clears its own, so that, once this version has written or cleared a record of its own, a stale one cannot surprise a later return to 1.0.0. A healthy update that writes no record of its own leaves 1.0.0's record in place, which is harmless: 1.0.0 can read it and clears it after a healthy minute. Its count is not carried over; the fresh episode is bounded as above. Coming back to this version within the same boot finds its own record again.

Only a completed startup followed by 60 seconds without entering recovery clears the budget, timed with `ProcessInfo.systemUptime` (time awake since boot). A stable older instance cannot erase a newer failure: clearing compares the record generation captured at successful startup, and every failure, restart after a check and Try again writes a new one. A record this version cannot read is removed the same way, if its bytes are unchanged since that startup, with a line in the log; at the moment of a failure it still fails closed. Closing, quitting or crashing early retains the budget, and a manual launch alone does not reset it; restarting the Mac does. So, by decision, logging out and in within one boot keeps the record, and so does Quit Kycle followed by a launch in the same boot. An episode that had reached the window (Quit Kycle is offered only there) sends the next failure straight to the window, with checks if a restart is left; one still in its timed restarts carries on with the waits it has left.

Beside the record, `startup-recovery.log` keeps the latest 100 lines, oldest first. Each starts with `boot <tag> uptime <n>s:`: the first eight hex digits of the boot's `kern.bootsessionuuid`, which tell boots apart without saying when the Mac started, and the whole seconds of `ProcessInfo.systemUptime`. Lines are in the order they were appended, which across processes need not be the order of their uptimes. Each line states what was decided when it was written, not an outcome still to come. There is a line for:

- each failure: its number, the control of the tap that failed (`keyboard`, `escape`, `mouse`, `trackpad`, `trackpad-detect` or `scroll`) or `accessibility revoked`, and the restart delay or `window requested`; after a tap failure, also what Accessibility read just after it;
- a failure whose record could not be read or written (`failure ?`), and the same for a restart after a check and for Try again;
- the first failing check, and each change of its reason (`accessibility not granted`, `tap refused`), and a window's checks stopping because its record changed;
- each restart after a check that the store granted (`granted`, written before the main thread restarts, where a Try again or a Quit can still come first), and each refusal with its reason;
- each Try again;
- each completed startup while a record of this boot exists, including one it could not read, and the removal of such a record 60 seconds later;
- before startup, Accessibility read as not granted while a record of this boot exists, and the permissions window requested when the wait ends.

A startup with no record writes nothing. Clearing the record and Try again leave the log. It names no window or app. Of what the user does, it records only a choice of Try again, and Accessibility read as not granted, which is all Kycle knows of the user turning it off, before startup or while Kycle runs. Writing it is best effort under the same lock: an error never changes what the budget allows, and may drop the log (one that is not UTF-8 is replaced whole by the next line); if the lock file cannot be opened, nothing is logged at all. The debug profile that Send Feedback copies includes it as "Startup recovery", or `none`; the README's privacy section describes both files.

DEBUG lifecycle QA uses the session's isolated Application Support directory. Configuring a failure removes the record, starting a fresh episode rather than one after Try again. It can fail individual real input-installation sites until a configured number of failures, and inspect the persisted count; a number above the episode's last failure is never reached. The window's check goes through the same injection. It uses production delays, real process relaunches and the real recovery window. Cleanup removes that session's recovery directory and its defaults suite. No signature identity change is part of this feature.

---

## Test scenarios

Mirrors `StartupRecoveryPolicyTests.swift` 1:1, in its order. The window, the checks' IPC, the permission hold's wiring and the relaunch are AppKit and system calls, not unit-tested; `PermissionStartupTests` holds the hold's effect on the permissions window (`src/secondary-windows/permission-window/PermissionFlowSpecs.md`).

### A. Persisted budget

- **testSixTimedRestartsWithGrowingDelaysThenTheWindow** — new instances see delays of 1, 3, 5, 10, 20 and 30 seconds, then none; the count stays at seven.
- **testTryAgainStartsAnEpisodeOfTwoTimedRestarts** — after the window and a restart after a check, Try again leaves a record with no failure; then delays of 1 and 3 seconds, then none, with no restarts spent.
- **testAnEpisodeAfterTryAgainRestartsByItselfAtMostFiveTimes** — two timed restarts and three after a check, then none.
- **testOnlyUnchangedFailureCanBeClearedByAStableInstance** — clearing with an older generation leaves a newer failure; the current generation clears it.
- **testCorruptRecordDoesNotRestoreAutomaticRetries** — an unreadable record throws for a failure and for a restart after a check; Try again recovers.
- **testOutOfRangeRecordFailsClosed** — a failure count outside 1…7 (0…3 after Try again) or a restart count outside 0…3 throws, for failures and for restarts after a check.
- **testStorageFailureCannotAuthorizeARestart** — an unwritable directory throws for failures, restarts after a check and Try again.
- **testALockErrorCarriesItsOwnCode** — a lock file that cannot be opened fails with its own error, not a generic one.
- **testConcurrentInstancesCannotLoseFailureCounts** — twelve concurrent failures yield exactly six timed restarts and a count of seven.

### B. Boots and versions

- **testARecordFromAnotherBootIsNoRecord** — a spent episode of one boot is no record in the next: delay 1 and no restarts spent.
- **testANewBootAfterTryAgainStartsAnOrdinaryEpisode** — an episode that Try again started in one boot gives the next boot's failures the six timed restarts.
- **testVersion100sRecordIsNeitherReadNorLeftBehind** — 1.0.0's file is ignored, and removed when this version writes or clears its own.
- **testAFolderWhere100KeptItsRecordIsLeftAlone** — only a file at 1.0.0's path is removed; a folder there, and what it holds, stays, and the write still succeeds.
- **testThisBootCanBeRead** — the boot's session id reads as a UUID, and is what a store uses by default.

### C. Restarts after a passing check

- **testAPassingCheckRestartsAtMostThreeTimesPerEpisode** — three restarts are granted across instances, then the window does not check and a restart is refused as none left.
- **testAProcessRestartedByACheckThatFailsAgainGoesStraightToTheWindow** — its failure gets no timed restart and keeps the restarts already spent.
- **testACheckCannotRestartWithoutARecordedFailure** — with no record, no restart is granted and nothing is written.
- **testACheckSpendsARestartOnlyForItsOwnWindow** — after a newer failure at the window, only the newer window's check is granted; after another instance's Try again and failure, an older window's check is refused, and the next failure still gets its timed restart.
- **testACheckBeforeTheWindowIsRefused** — a restart for a failure that got a timed restart is refused.
- **testConcurrentChecksCannotSpendMoreThanThreeRestarts** — twelve instances failing and checking at once never spend more than three, and the record counts exactly what was granted.
- **testTwelveChecksForTheSameWindowGrantExactlyOneRestart** — twelve instances spending a restart for the same window at once: exactly one is granted and eleven are refused.
- **testARestartAfterACheckReplacesTheGenerationAStableInstanceCaptured** — a stable instance holding the failure's generation cannot clear the record after a restart was spent.
- **testTheWindowChecksEveryFiveSecondsForTwoMinutesThenEveryMinute** — 24 checks 5 seconds apart, then 60 seconds apart.
- **testAWindowBroughtBackByACheckWaitsAMinutePerRestartSpent** — the first check waits 60 seconds per restart after a check already spent, and the later ones keep the usual cadence.

### D. The coordinator's decisions

- **testAfterAFailureOnlyTheWindowOfARecordWithARestartLeftChecks** — no record: the window without checks; a timed restart: no checks; the window checks only at the window with a restart left, so never for a record Try again left with no failure.
- **testAWindowStopsCheckingOnceItsRecordIsSuperseded** — a window checks only while the record is its own failure's, at the window with a restart left; a missing, replaced, spent or Try again record stops it.
- **testAFailureThatIsNotATapIsCheckedByAccessibilityAlone** — no tap is tried without one that failed or while Accessibility reads as not granted.
- **testAPassingCheckRestartsOnlyWhenTheStoreGrantsIt** — a failing check checks again without asking the store; a refusal or an error stops the checks.
- **testOnlyTheFirstFailingCheckAndEachChangeOfReasonIsLogged** — repeats of the same reason and passing checks write nothing.

### E. Log

- **testTheLogNamesEachFailureAndWhatFollowedWithSecondsOfUptime** — failures, a restart after a check, completed startups and Try again each write one line, across instances.
- **testEachLineNamesItsBoot** — lines from two boots carry their own tags.
- **testAFailureWhoseRecordIsUnusableIsStillLogged** — a failure and a restart after a check with an unreadable record, and Try again with an unwritable one, each write a line.
- **testARecordThatCannotBeWrittenIsStillLoggedForAFailureAndARestart** — with the record unwritable, a failure and a restart after a check each write a line, and the record is unchanged.
- **testTheLogSurvivesTryAgainAndTheStableClear** — clearing the record and Try again keep earlier lines.
- **testOnlyAStartupThatFollowsAFailureIsLogged** — a startup with no record returns none and writes no log; one after a failure returns its record and logs it.
- **testAnUnreadableRecordIsRemovedOnlyIfUnchangedAfterAStableStartup** — changed bytes keep it; unchanged bytes remove it, with a line.
- **testTheLogKeepsItsLatest100Lines** — 150 events leave the latest 100.
- **testALogThatIsNotUTF8IsReplacedByTheNextLine** — the next line replaces it whole.
- **testAnUnwritableLogNeverChangesTheBudget** — with the log path unwritable, failures, a restart after a check, a startup and Try again all behave as with a log.

### F. One process

- **testRepeatedFailureNotificationsAreHandledOncePerProcess** — a second failure in the same process is ignored, and a failed process never clears the budget.
- **testClearNeedsOneMinuteAfterReadyNotAfterProcessLaunch** — clearing needs 60 seconds after the completed startup.
- **testFailureDuringTheStableIntervalCancelsReset** — a failure during those 60 seconds keeps the budget.

### G. Permissions before startup

- **testDuringAnEpisodeAccessibilityNotGrantedHoldsThePermissionsWindowForTenSeconds** — reads again once a second up to 10 seconds from the first read, then requests the window, with a line at the start and at the end.
- **testAfterTheWaitAccessibilityIsReadAgainOnTheRecoveryWindowsCadence** — after the wait, reads every 5 seconds for 24 reads, then every 60 seconds, with no more lines.
- **testAGrantThatComesWithoutANotificationAfterTheWaitIsRead** — with no notification at all, a grant at 15 seconds is read by 20 seconds, and that read schedules nothing.
- **testChecksBetweenReadsScheduleNoSecondChain** — checks while a read is scheduled, during the wait and after it, schedule none.
- **testAGrantedReadEndsTheWait** — after a granted read, "not granted" no longer holds the window and writes no line, but is still read on the cadence.
- **testAGrantedReadThatQueuedTheStartEndsTheWaitToo** — a granted read ends the wait when it completed the permissions and never reached the hold, and when no wait had begun: a later "not granted" is not held and writes no line.
- **testWithoutARecordOrWithAccessibilityGrantedNothingIsHeld** — without a record nothing is held, read or logged; with Accessibility granted nothing is held.
