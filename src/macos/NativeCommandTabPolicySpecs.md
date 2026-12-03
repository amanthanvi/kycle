# NativeCommandTabPolicy — Specs

## Summary

Kycle answers ⌘⇥ by turning off macOS's own ⌘⇥ and ⌘⇧⇥ (`CGSSymbolicHotKey`, `setNativeCommandTabEnabled`), whose Dock handler would otherwise take the keys first. That setting is one switch for the whole login session: the last process to write it wins, and it outlives the process. Kycle writes it whenever its global shortcuts change (`ControlsTab.toggleNativeCommandTabIfNeeded`, `NativeHotkeyResolverSpecs.md`) and turns it back on when it exits. `NativeCommandTabPolicy` covers the other processes that write it too.

## Behavior & edge cases

- **AltTab quitting.** AltTab turns both keys back on whenever it quits (its `applicationWillTerminate`, and its crash path), including when Kycle's notice asked it to (`AltTabRunningNoticeSpecs.md`). When the running-applications observer sees an AltTab among the apps that quit, Kycle writes its own state again from its current shortcuts, so ⌘⇥ stays Kycle's. Any AltTab exit counts, not only the one Kycle asked for. The identifiers are read off the main thread, like the launch check.
- **A development build exiting.** A DEBUG build that exits while a process carrying the release identifier (`com.amanthanvi.kycle`) runs leaves the setting as it is, on every exit path (quit, the queued TERM/INT/HUP, a crash): turning it back on would give ⌘⇥ to macOS under the installed Kycle, which still claims it. A development build that carries the release identifier itself does not count itself. With no installed Kycle running, it turns both keys back on as before. A benchmark instance never writes the setting at all (`setNativeCommandTabEnabled`).
- A Release build always turns both keys back on when it exits.

## Test scenarios

Mirrors `NativeCommandTabPolicyTests.swift` 1:1.

- **testAltTabQuittingMakesKycleReapplyItsState** — an AltTab among the quit apps → reapply; other apps, no app, or a build carrying AltTab's identifier seeing itself → nothing.
- **testADevelopmentBuildLeavesCommandTabToTheInstalledKycle** — another process with the release identifier → leave it; none, or only this process → turn it back on.
