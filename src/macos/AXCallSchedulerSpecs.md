# AXCallScheduler

The scheduler limits each process to three running calls across its event, inventory and retry queues.
A waiting call holds no slot. When a slot opens, the oldest parked call can try again. Another lane can
start first. Reserving that slot for a busy queue can leave an idle worker unable to serve a healthy app.

The synchronous attempt records actual accessibility replies, including errors a caller handles internally.
Only a successful reply from an attempt started after the latest timeout restores normal routing. An
unanswered request can be retried by the scheduler or by its caller. A caught error alone never asks the
scheduler to retry. Quitting invalidates every key owned by the process while running calls retain their
slots until they return.

## Tests

The tests use the production scheduler with bounded operation queues and simulated replies.

- **testOnlyAnActualReplyEndsQuarantine** covers caught timeouts, invalid elements, empty work and recovery.
- **testPartialAnswerQueuesFollowUpOnRetryBeforeTheParentReturns** covers a match followed by a timeout.
- **testAQueuedReadMovesToRetryWhenAnotherWorkerTimesOut** covers a queue that was busy when a timeout arrived.
- **testRemovingOneKeyDoesNotDiscardAnotherKeyForThatApp** covers cancellation of a single queued operation.
- **testStaleSuccessCannotClearANewerTimeout** reverses the order of a reply and the return of its caller.
- **testQuitDropsParkedKeysAndLateResultsBeforePidReuse** fills all three slots, parks observer and window
  calls, replaces the process, then releases its old workers. Only the replacement calls may run.
