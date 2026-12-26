# OnActionExtension — Specs

## Summary

`NSControl.onAction` is a convenience extension (defined in `HelperExtensionsTestable.swift`) that
replaces the classic target/action pair with a stored **closure**: assigning `control.onAction = { … }`
wires the control's `target`/`action` to invoke that closure, and reading the property back returns the
stored closure.

## Behavior & edge cases

- The **getter returns the same closure** that was stored (not nil).
- Setting a new closure **replaces** the previous one — the old closure must not fire afterward.
- Setting `onAction = nil` clears `target`, `action`, and the stored closure.

## Test scenarios

Mirrors `OnActionExtensionTests.swift` 1:1.

### A. Getter round-trip
- **testGetterReturnsNilWhenUnset** — a fresh control reports `onAction == nil`.
- **testGetterReturnsClosureAfterSet** — after assigning a closure, the getter is non-nil.
- **testGetterReturnsSameClosureThatSetterStored** — invoking the read-back closure runs the stored one (once).

### B. Target/action plumbing
- **testSetterConfiguresTargetAndAction** — assigning a closure populates `target` and `action`.
- **testSetterReplacesPreviousClosure** — a second assignment replaces the first; only the new one fires.
- **testSettingNilClearsTargetAndAction** — assigning nil clears `target`, `action`, and the closure.
- **testActionFiresClosureViaTargetActionPlumbing** — invoking the wired action (the real AppKit call path: `target.perform(action, with: control)`) reaches the stored closure through `SelectorWrapper.callClosure`, with the sender forwarded.
