# AwaitedWindows — Specs

## Summary

A window an app just opened needs its accessibility element, and the only way to get one is to read the app's
whole window list and match it by wid. `AwaitedWindows` holds the windows waiting for that read, by app, so
one read answers for all of them. `Applications.acquireAwaitedWindows` takes them, and
`PublishedWindows.find` matches them.

Reading the list once per window cost about the square of the number of windows opening together.

## Behavior

- **One read per app at a time.** Windows that arrive during it wait for the next one. Each batch belongs
  to the process generation that requested it. Main accepts results only for the same live application.
- **Taken once.** A window the app did not describe is not put back. `Applications.retryAcquisition` asks the
  WindowServer about it again first, which is where a closed window or a quit app stops.
- **Silence quarantines the app.** `find` reports a timeout, and the scheduler moves the app to the retry lane
  until a call to it succeeds, so a frozen app stops taking workers from the lane new windows share.

## Test scenarios

Mirrors `AwaitedWindowsTests.swift` 1:1.

### One read for every window of the app
- **testOneReadTakesEveryWindowWaitingOnTheApp** — all of them, oldest first, and no other app's.
- **testTheLatestRowOfAWindowWins** — a window created and then ordered in is described as ordered in.
- **testAWindowArrivingDuringAReadWaitsForTheNextOne** — taking empties the app, so a later arrival is not lost.
- **testOneWaitingReadIsEnoughForEveryArrival** — 2,000 random orders of arrival, read start and read end:
  every window is read exactly once, with never more than one read waiting.
- **testArrivalsOnOneThreadAndReadsOnAnotherLoseNothing** — 5,000 windows added on one thread while another
  takes them.

### Windows that stop waiting
- **testAClosedWindowIsForgotten** — a window removed from the switcher is dropped; its siblings stay.
- **testAQuitAppIsForgotten** — a quit app leaves nothing behind.
- **testAnOldReadCannotTakeTheNewProcessWindows** — the replacement keeps its batch after pid reuse.

### Bounded retries
- **testDuplicatesCannotSpendTheThreePendingRetries** — duplicate events share the outstanding retry.
- **testRemovalAndReuseInvalidateDelayedRetries** — a completed or removed window, an exited process and
  a missing inventory entry all retire their callbacks. Another app keeps its own retry.
