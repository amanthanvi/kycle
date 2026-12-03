# NativeCommandTabPolicy — Specs

## Summary

Kycle answers ⌘⇥ by turning off macOS's own ⌘⇥ and ⌘⇧⇥ (`CGSSymbolicHotKey`, `setNativeCommandTabEnabled`), whose Dock handler would otherwise take the keys first. That setting is one switch for the whole login session: the last process to write it wins, and it outlives the process. Kycle writes it whenever its global shortcuts change (`ControlsTab.toggleNativeCommandTabIfNeeded`, `NativeHotkeyResolverSpecs.md`) and turns it back on when it exits. `NativeCommandTabPolicy` covers the other processes that write it too.

## Behavior & edge cases

- **AltTab quitting.** AltTab turns both keys back on whenever it quits (its `applicationWillTerminate`, and its crash path), including when Kycle's notice asked it to (`AltTabRunningNoticeSpecs.md`). When the running-applications observer sees an AltTab among the apps that quit, Kycle writes its own state again from its current shortcuts, so ⌘⇥ stays Kycle's. Any AltTab exit counts, not only the one Kycle asked for. The identifiers are read once, off the main thread, like the launch check, and the log names only the apps that caused the write, not every app in the batch that quit.
- **Another Kycle quitting.** The installed app (`com.amanthanvi.kycle`) and a development build (`com.amanthanvi.kycle.dev`) each write the setting for their own shortcuts, which the other cannot see. When either sees another Kycle quit, it writes its own state again, whichever of the two quit first and however it quit (a crash or a forced quit included). A benchmark build (`.dev.perf`) never writes the setting, so its quitting is ignored.
- **A Kycle still waiting for its permissions** observes quits too: from launch, before the permission gate (`RunningApplicationsEvents.observeQuitsForNativeCommandTab`), while everything else that follows running apps starts once permissions are granted. It has no shortcut registered yet, so its own state is both keys on (`NativeHotkeyResolverSpecs.md`, `testEmptyConfigReleasesAllNativeHotkeys`): a development build that claimed ⌘⇥ and quits leaves it to this copy, which turns it back on until its shortcuts are registered. A Kycle that quits in the first moment of this copy's launch, before it observes quits, leaves ⌘⇥ as it was until this copy registers its shortcuts.
- **A development build exiting.** A DEBUG build that exits while a process carrying the release identifier runs leaves the setting as it is, on the quit and the queued TERM/INT/HUP paths: that is right when the installed Kycle claims ⌘⇥, and when it does not, the installed Kycle corrects it as it sees the build gone. A development build that carries the release identifier itself does not count itself. With no installed Kycle running, it turns both keys back on as before. A benchmark instance never writes the setting at all (`setNativeCommandTabEnabled`).
- **A development build crashing** (a trap, an uncaught exception) turns both keys back on without asking who else runs: the crash may have stopped a thread inside LaunchServices, so the lookup could hang instead of crashing. On is the safer default: ⌘⇥ left off with nothing bound to it would stay dead, while an installed Kycle that claims it writes it again.
- A Release build always turns both keys back on when it exits; a development build left running writes its own state again.
- **The exit's write is the last.** Every write of the setting from Kycle goes through one gate (`NativeCommandTabWrites`). An exit path (the quit, the queued TERM/INT/HUP path, a crash) closes it first, then writes, or not for a development build that leaves the setting alone. Any later write is dropped, including a re-apply after AltTab or another Kycle quits, and a write already under way on another thread lands before the exit's. This matters on TERM, INT and HUP: Kycle writes the setting from the signal queue, then waits up to five seconds for screen captures while the main thread runs on, so a re-apply in that wait would otherwise switch ⌘⇥ off again just before Kycle ends.
- **The identifiers** are copies of `PRODUCT_BUNDLE_IDENTIFIER` in `config/base.xcconfig` and `config/debug.xcconfig`; a test reads both files, and fails if `config/release.xcconfig` sets its own. It does not read the gitignored `config/local.xcconfig` that both configurations include.

## Two Kycles at once

With the installed app R and a development build D both running, and either of them binding ⌘⇥:

- **After one quits**, in either order and for every combination of which one binds ⌘⇥, the one left writes its own state, so the setting ends right. Between the quit and that write there is a moment where it is wrong: ⌘⇥ is dead after D quits when only D bound it, and goes to macOS after R quits when D binds it. An installed app from before this rule does not write again when D quits: ⌘⇥ then stays as D left it until the installed app relaunches or its shortcuts change, which is dead when only D bound it.
- **While both run**, the setting is whatever the last writer needs. It is wrong when the last one to write (by launching, changing its shortcuts, or reapplying after AltTab quit) does not bind ⌘⇥ and the other does: ⌘⇥ then goes to macOS until the other writes again. It cannot be made right without the two sharing their shortcuts: each only sees its own preferences domain, and the setting keeps only the last value written.

## Test scenarios

Mirrors `NativeCommandTabPolicyTests.swift` 1:1.

- **testAltTabQuittingMakesKycleReapplyItsState** — an AltTab among the quit apps → reapply, with AltTab alone named as the cause; other apps, no app, or a build carrying AltTab's identifier seeing itself → nothing.
- **testAnotherKycleQuittingMakesTheOneLeftReapplyItsState** — a development build quitting makes the installed app reapply, and the other way round, and another development build counts too; a benchmark build does not.
- **testADevelopmentBuildLeavesCommandTabToTheInstalledKycle** — another process with the release identifier → leave it; none, or only this process → turn it back on.
- **testACrashRestoresWithoutLookingForTheInstalledKycle** — a crash turns it back on and never asks who else runs.
- **testTheExitWriteIsTheLastOne** — a write before the exit lands; after the exit's write, a write from the running app is dropped.
- **testAnExitThatWritesNothingStillEndsTheWrites** — an exit path that writes nothing still drops every later write.
- **testAWriteUnderWayLandsBeforeTheExitWrite** — a write under way on one thread when the exit begins on another lands first, then the exit's.
- **testACrashInsideAWriteStillWritesAtExit** — an exit path started on the thread inside a write (a crash there) still writes.
- **testTheIdentifiersMatchTheBuildConfigurations** — the release and development identifiers equal `PRODUCT_BUNDLE_IDENTIFIER` in `config/base.xcconfig` and `config/debug.xcconfig`, and `config/release.xcconfig` sets none.
