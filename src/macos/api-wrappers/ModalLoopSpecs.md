# ModalLoop — Specs

## Summary

An app-modal alert runs a loop of its own until the user answers. `RunLoop.performOutsideMainQueue` (in `HelperExtensionsTestable.swift`) starts such a loop so that the main queue keeps running under it, and the switcher with it.

## Behavior & edge cases

- **Why not a main-queue block.** The main queue is serial. A modal loop started from one of its blocks handles events but runs no other block and no main-queue timer until it ends: the switcher's shortcut opens a session whose panel never appears.
- **One at a time.** The loop starts in the default run-loop mode only, which does not run inside another modal loop or an open menu, so a second alert waits for the first one's answer.
- **Who uses it.** `NSAlert.present(attachedTo:)` when there is no window to attach to, `PreferencesPersistenceCheck`, Sparkle's result and error alerts (`UpdaterController`) and the QA surfaces.
- **Who can't.** `NSAlert.runAttached(to:)` returns the answer, so it can't be deferred. Its callers run from an event (a click, a recorded key), which is outside the main queue already.

## Test scenarios

Mirrors `ModalLoopTests.swift` 1:1.

- **testTheMainQueueRunsDuringALoopStartedOutsideIt** — from a main-queue block, a nested loop started through the helper runs a main-queue block queued after it began.
