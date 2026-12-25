# Switcher benchmark

One command measures what a user waits for when using the switcher, and compares builds:

```sh
bash ai/bench.sh build base                      # this tree, optimized, into build/bench/base.app
# …change code…
bash ai/bench.sh build cand
bash ai/bench.sh run --apps base,cand --rounds 2 > result.json
```

`build` copies the app instead of compiling it when any worktree on this Mac already built the same committed source with
the same Xcode and `config/local.xcconfig`. A tree with uncommitted or untracked files is always compiled, and so is
`build --fresh NAME`. The last 10 such builds are kept in `~/Library/Caches/kycle-bench-builds`.

`run` prints a JSON summary on stdout (progress goes to stderr) and keeps the raw per-run reports in
`ai/output/bench-<time>.json`. For each scenario and build it reports `n`, `min`, `median`, `p95` and `mean`
per metric, and `comparison` gives `base / cand` ratios of the medians and p95s (above 1: the candidate is
faster or smaller). `--scenarios` picks a subset, `--iterations` sets the warm summons per run (default 20),
`--launch-runs` the launches per round of the launch scenarios (default 20).

## Results

PR #18 compared the optimized switcher with Kycle's previous switcher code on `main`, using the same
benchmark harness and 200 synthetic windows. Each figure is the previous code's median divided by the new
code's, so 2.0 means the new code took half as long:

| Measure | Scenarios | Thumbnails | App Icons | Titles |
|---|---|---|---|---|
| Time to first frame | `<style>-large@0/nosearch`: no delay, no search typed | 5.4 | 6.1 | 6.9 |
| Time to first frame | `<style>-large`: default 100 ms delay, each summon also types a search | 1.5 | 1.3 | 1.4 |
| Search keystroke to filtered frame | `<style>-large` | 3.3 | 2.0 | 5.8 |

Each build had 40 warm summons per scenario (20 per run, 2 rounds), so each first-frame median above is of
40 samples and each search-keystroke median of 120 (three keystrokes per summon). With few windows there is
little to speed up: with 10 synthetic windows (`thumbnails-small`) the first-frame and search-keystroke
ratios were 1.0 and 1.2, and on the windows open on that Mac (`real-thumbnails`) they were 0.98 and 0.93,
so the new code was slightly slower there. With 50 synthetic windows, which were run in Thumbnails and
Titles only (`thumbnails-medium`, `titles-medium`), the first-frame ratio was 1.1 in both and the
search-keystroke ratios were 2.3 and 2.6.
These are warm figures. For the first time the switcher opens after launch, each median is of only two
launches per build. With 200 synthetic windows the ratio was 1.3 to 1.4 with no delay and no search, and
1.1 to 1.2 at the default delay; with 50 it was 1.2 and 1.1; with 10, and on the windows open on that Mac,
it was 0.96 and 0.92, so the new code was slightly slower there.
The machine was busy, so read the ratios rather than the absolute times.
[Full results in PR #18](https://github.com/amanthanvi/kycle/pull/18) (its table rounds the Thumbnails
first-frame figure, 5.45, up to 5.5).
These figures were taken with the earlier endpoint, which stopped the clock before AppKit drew the titles a step
had changed (see "What a run does"). Search keystrokes, summons after a search and App Icons selection moves were
timed short: in one 200-window run on macOS 27.2, the median search keystroke in Thumbnails and Titles took 8 to
11ms to the earlier endpoint and 17 to 23ms to the current one. Do not compare them with runs made since.

## What a run does

`bench.py` starts the built binary directly (so it inherits the terminal's Accessibility and Screen Recording
grants) with `--qa-pristine-prefs --qa-no-menu --benchmark suite`. Every preference reads as its default, with
`BenchmarkSuite.prepare` laying a few overrides on top in the argument domain: the appearance style, no
menubar icon, no first-launch Settings window, and no next-window or window-action shortcuts, so the instance
never answers the shortcuts of the Kycle you are using and keys typed while its panel is up cannot close, quit,
hide or focus a window. It also leaves the system's own ⌘⇥ switched as it found it, where another instance
turns it back on when it quits. It writes nothing to Kycle's saved settings, and the driver deletes the
benchmark build's own settings domains (its settings and its usage counters) before and after every run.

The terminal needs the Screen Recording grant even for the synthetic scenarios: without it the switcher asks
for no captures, the Thumbnails tiles stay placeholders and `complete` times out.

Inside the app (`src/debug/BenchmarkSuite.swift`), after launch settles:

1. 5s with the switcher closed: CPU.
2. One cold summon, then `--bench-iterations` warm ones. Each summon calls `App.showUi`, the function the
   global shortcut calls, then: waits for the frame; holds the switcher open and idle for 300ms (CPU); moves
   the selection `--bench-navigation-steps` times with `App.cycleSelection`; enters search and types the query
   one character at a time through the field editor's `insertText`; dismisses with `App.hideUi`.
3. Writes the JSON report and quits.

Every latency is measured to the commit that puts its result on screen: the first pass of a run-loop observer
ordered after CoreAnimation's own commit observer (`BenchmarkProbe`) at which the step's result is in and no title
in the viewport has a draw pending. The second half matters on macOS 27.2, where AppKit's update cycle flushes the
transaction and draws the titles from an observer of its own, often a turn after the change, so the first pass
alone would stop the clock before the titles a search or a summon rewrote are drawn. A title has a draw pending
while its layer needs display after it was asked to redraw or shown again (`BenchmarkProbe.isDrawn`); a hidden
title is not drawn, so it is not waited for. A title that is drawn without having been asked to redraw, as
AppKit did in standalone experiments on macOS 27.2 after a label only moved, is not waited for either; no title
was drawn after the endpoint in any of the 1,638 steps of the eight scenarios measured. The WindowServer
composites that frame at the next display refresh,
which adds up to one refresh interval no code in the app can shorten.

## Metrics

| Metric | Unit | From → to |
|---|---|---|
| `firstFrame` | ms | `App.showUi` → the commit that orders the panel in, with every shown title in the viewport drawn. Includes the "Delay before the switcher appears" setting (default 100ms) |
| `complete` | ms | `App.showUi` → the first commit where every tile in the viewport has its title drawn (if shown), its icon and, in Thumbnails, a window screenshot rather than the icon placeholder |
| `thumbnailsFresh` | ms | `App.showUi` → every viewport thumbnail replaced by one captured during this summon (Thumbnails only) |
| `navigation` | ms | `App.cycleSelection` → the commit that repaints the selection, with any title it changed drawn |
| `searchKeystroke` | ms | one `insertText` → the commit with the filtered tiles, with every shown title in the viewport drawn |
| `openIdleCpuPercent` | % of one core | CPU during 300ms with the switcher open, after `complete`, with no input |
| `cpuMsPerSummon` | ms of CPU | all CPU from the summon to 300ms after the dismissal |
| `closedIdleCpuPercent` | % of one core | CPU during 5s with the switcher closed, before any summon |
| `footprint*MB` | MB | physical footprint (Activity Monitor's "Memory") at ready, after setup, at the end, and the peak |
| `launchToReadyMs` | ms | process start (kernel start time) → launch finished (`BenchmarkRunner.startIfNeeded`) |
| `launchToInventoryMs` | ms | process start → first window inventory landed (real windows only) |
| `cold.*` | | the first summon after launch, reported apart from the warm samples |

Warm samples are pooled across rounds; one-per-run values (`cold.*`, launch, idle, footprint) become one
sample per run. Sanity counters sit next to them: `visibleTiles`, `windowsInModel`, `searchResults`,
`staleTiles`, and `timeouts` (a step that did not finish within 5s, `navigationDidNotMove` for a navigation step
that did not move the selection to another window and so has no `navigation` sample, `screenUnavailable` for a
summon made while the screen was locked or the display asleep, which stops captures,
and `stalledAt.<stage>` for a run cut off by its 3-minute deadline). A run that has any of the last two is left
out of every statistic and counted in `discardedRuns`. A step that times out leaves no sample, so read a
metric's median together with its `n` and the `timeouts` beside it: a build that times out more often is not
faster for it. `comparison` leaves the sanity counters out.

Each run also fingerprints what the switcher draws on its first warm summon (`digestSummon`, then
`digestNavigation` once the navigation steps are done, even when none ran or none moved the selection, and
`digestSearch` after the query): the panel, the visible rect, the selection and, for every displayed tile, its
window, frame and the frames of its thumbnail, icon, status icons, badge and match highlight, and, for a tile in the
viewport, its title's frame and text. A title out of view is left out: it is not on screen, and a build may set it
only once it scrolls in, which the walk checks step by step.
`comparison.<scenario>.<build>.sameLayout` says whether two builds show the same thing, for every digest either
build recorded. A digest only one build recorded is never the same, and `missingDigests` lists it under the
build that lacks it (`base` or `candidate`). On synthetic scenarios it is deterministic; on real windows it
moves with whatever changed on screen between runs.

## Scenarios: what is real and what is synthetic

`<style>-<size>`, with style `thumbnails`, `appIcons` or `titles` and size `small` (10 windows), `medium` (50)
or `large` (200), use a synthetic window set (`BenchmarkFixturePlan`), identical on every run and every Mac:

- **Synthetic:** the apps and windows (built straight into the model on pids and window ids no real process
  or surface can have, ~3.5 windows per app, fixed titles and sizes), and the thumbnail pixels (drawn once per
  window at the size a capture would request, in the display's color space as ScreenCaptureKit returns them,
  then each capture hands out a new image over those pixels on the screenshots queue and delivers it through
  `Window.refreshThumbnail`, as a capture does).
- **Not exercised:** ScreenCaptureKit, accessibility discovery, and the post-show reconcile
  (`Applications.manuallyRefreshAllWindows`) and Space sync, which would rightly discard windows the
  WindowServer never issued. No real process enters the model while the fixture is active.
- **Real:** everything else the switcher does: filtering, sorting, selection, layout, tile views, text, icons
  (rendered from /System/Applications), search, CoreAnimation and the panel.

`real-<style>` (`real-thumbnails` by default) uses the windows open on this Mac with the whole pipeline real,
captures included. Its numbers depend on what is open and on the machine, so it is a sanity check, not a
comparison across days. `launch` (synthetic) and `launch-real` start the app and quit once ready.

Two suffixes work on any scenario:

- `@MS` sets "Delay before the switcher appears" (`windowDisplayDelay`, default 100ms), e.g. `thumbnails-large@0`. With the
  default, `firstFrame` can never drop below 100ms, so `@0` is what shows the switcher's own work.
- `/nosearch` (after any `@MS`) leaves out the search. Most summons in real use follow one that had no search,
  and find every title as the last summon left it. With the search, each summon follows one whose search
  rewrote the titles, so it has every title to redraw.

## Trustworthy numbers

- Builds are the Debug configuration (the benchmark hooks are `#if DEBUG`) with the Release configuration's
  code generation forced on the command line: `-Osize`, whole-module, `GCC_OPTIMIZATION_LEVEL=s`, ThinLTO. The
  bundle identifier is `com.amanthanvi.kycle.dev.perf`, so its settings and command-line port are its own.
  Debug-only extras still run: the main-thread watchdog thread and the `#if DEBUG` bookkeeping.
- Compare builds only within one `run`: it interleaves them per scenario and alternates their order each
  round, so machine load affects both alike. The load average is recorded per run (`loadAverage`).
- The switcher appears on screen for each summon (about half a second), and its panel takes keyboard focus
  while it is up.

## Comparing what two builds show: the walk

A change meant to be invisible (such as doing less work for tiles out of view) is checked with the walk rather than
the timings:

```sh
bash ai/bench.sh walk --apps base,cand --scenarios thumbnails-large,titles-large,appIcons-large > walk.json
```

`--bench-walk` replaces the timed summons with one session driven through every step a user can take, in the
synthetic scenarios only (`BenchmarkWalk`): the summon; the selection moved to every tile and past the last one, back
past the first, and down and up through the rows; the scroll view scrolled directly in steps that never line up with
a row and in jumps, and by wheel events delivered to it; hovers and a drag over tiles that have just scrolled in, and
a drag that autoscrolls; a search typed, then walked, scrolled, wheeled, hovered and dragged through, the window
changes below made and scrolled through, a window retitled out of view, the switcher reset as a screen or appearance
change resets it, the search deleted, a query that matches nothing, and the search cleared; a window retitled,
captured and closed in the viewport and out of it, and one opened, then everything scrolled through again; two more
summons.

Then the switcher is left by each way out, Return, a click on a tile and Escape, with a search for `e` typed (more
windows than fit in view, in every style) and nothing scrolled, so the titles out of view are still held back where
a build holds them back. After each, a summon on each shortcut without a query and one with `e`, each scrolled
through; after Return, those searches are also walked down the rows, wheeled, hovered, dragged through and changed
under. A second shortcut with its own style, size, theme and search on release takes part: the click and Escape
leave it, Return the first. Right after Escape comes a reset, as a screen or appearance change makes, with the
second shortcut's titles held back under its appearance. Then, on each shortcut, a reset while the switcher is up
with `e` typed, made by changing that shortcut's size, so the tiles were filled at another font; the selection moved
down the rows before anything repaints (in App Icons each move frames the selected tile's title), a keystroke, a
scroll through and the rows again.

Then three settings changes, each followed by a summon, a scroll through, a search for `e`, the last window out of
view with a match in its title retitled to its app's name and scrolled into view before the switcher repaints for
it, the repaint, a scroll through, the search cleared and `e` typed again, so the next change comes with titles held
back: another style; the title truncated in the middle and showing the app name and window title, where the retitle
moves where the match falls in the title; truncated at the start and showing the app name. The repaint is kept back
for 1.5s (`App.deferRepaintsForQa`); in use, a repaint's quiet period keeps it back up to 200ms after a costly one.
Last, fifteen summon and dismiss cycles, with the physical footprint after each (`walkFootprintsMB`).

Settings, the second shortcut's included, are changed as the Settings window changes them, through `Preferences.set`,
which saves them in the benchmark build's own settings (cleared around every run) and dispatches the change, so a
setting that resets the switcher in use resets it here and one that does not, does not. Each is also put in the
argument domain, which the run's pinned settings occupy and reads come from first. Return and the click focus the
selected window as they do in use, with the focus refused before it reaches the OS
(`FocusIntents.refuseNextForQa`), so no window is focused; the windows are synthetic in any case.

`walkTilesWithUnusedImages` reports the most tiles holding an image after losing their
window or retaining a thumbnail in a style that hides it. `walkHitsThroughSearchField`
counts steps where a pointer at the center of the search field would reach a tile or
window control behind it. `walkMissedVisibleTiles` counts failed hit tests at the center
of each tile's visible portion. `walkInvalidTileBindings` counts hidden or incorrectly
linked window tiles and unused slots that remain visible, accessible or focusable.
It reports the largest count at any step. All four should be zero.
`walkOutOfViewWhileSearching` reports the most tiles displayed out of view at a step with a query typed.
`walkHeldTitles` counts the displayed tiles holding their title back just before each step that leaves
(`return-leave`, `click-leave`, `escape-leave`), resets (`escape-reset`, `open-reset-s0`, `open-reset-s1`) or changes
settings (`prefs0-hide` to `prefs2-hide`); `prefsN-retitle-scroll-in` is 1 when the retitled tile held its title, and
`prefsN-retitled` 1 when the retitle took effect before the scroll. It reads `TileView.pendingTitle` by reflection:
`walkHoldsTitlesBack` says whether the build has it, and a build that holds nothing back counts 0. Such a build still
matches step for step: the walk checks that two builds show and announce the same thing, not that one of them skips
work, which the timings measure.

`walkPanelNotKeySteps` lists the steps (lines of `steps.tsv`) during which the panel was up with a session open but
not the key window. `walkPanelKeyTakenBy` names what took the key: a window of the app by its class, or another app
while this one was active; the panel does not activate the app, so a listed step without an entry most likely lost
the key to another app. `TilesView.scheduleAccessibilityFocus` moves accessibility focus to a tile only while
the panel is key, so in any build a step like that can leave the focus on the previous tile. `walk` marks a
differing step that either build took like that (`panelNotKey`, counted in `differingWhilePanelNotKey`); it still
counts in `differingSteps`.

After each step it records three digests in `steps.tsv`, and the text of each distinct one beside it:

- `fc`: what the viewport shows at the first commit after the step: per tile in view, its window, frame, title text
  with every attribute run (font, colours, highlight pill, truncation), the parts' frames, whether the thumbnail and
  icon are the window's own images, the status icons, badge, selection and hover rings, window controls and tooltip.
  A tile completed a run-loop turn late differs here even if it is right by the end of the step. Also where each
  displayed tile's title sits vertically, in view or not, the one part of a title `--qa-state` reports. The tiles
  are those the last layout placed, including one whose window no longer matches the search but that stays on screen
  until the repaint.
- `vp`: the same once no title in the viewport has a draw pending, the endpoint of the timed steps.
- `ax`: the panel's accessibility tree as AppKit answers it (each element's unignored children, in order, with role,
  label, title, value, help, focus and frame), every tile included, in view or not.

`walk` prints, per scenario, whether every step of each build matches the first build's, and the first steps that
differ with the kinds that differ; the digests stay in `ai/output/walk-<time>/` (or `--out`). The walk turns the
search hint off: it appears on a one-second timer, so whether it is up at a given step would depend on the pace of
the run. Not covered: real trackpad or mouse events through the WindowServer (the wheel events are handed to the
scroll view directly), a click delivered through the WindowServer (the walk calls what the click calls), a focus
the OS carries out, and real windows. The first search types the scenario's query, which in `appIcons-large` matches
only windows that fit in view. App Icons keeps hidden labels pending until selected or hovered.
The searches for `e` exercise both hidden and offscreen labels.

## Photographing the switcher

`--bench-hold` (with `--benchmark suite --bench-windows=N --bench-style=…`, as `bench.py` launches it) sets up
the synthetic windows and then summons nothing until the run's 3-minute deadline, where it ends like a stalled
run (`stalledAt.…` in its report). Opening the switcher over the
command-line port with `--qa-open=switcher` and asking `--qa-shown` for its window number then gives the same
picture on any Mac, with no real window titles in it. Launch arguments pick the rest without touching the
system: `-appearanceTheme 0` or `1` for light or dark, `-AppleAccentColor 1` (orange; `'<integer>-1</integer>'`
for Graphite) for the accent, and `--qa-increase-contrast` draws the selection as Increase Contrast does.
`--bench-scene=demo` swaps the generated set for twelve fictional windows made to be looked at, with icons and
window contents drawn in code; `scripts/press/` uses it for the screenshots and recordings in the README and
on the website.

## Trying changes in a held fixture

A held synthetic run has a separate app identifier. The build overrides
`KYCLE_DEBUG_BUNDLE_IDENTIFIER` on Kycle alone so Swift package resource bundles keep
their own identifiers. This matters when opening Settings, which loads ShortcutRecorder.

With the switcher open in that fixture, send these commands through its QA port.

- `--qa-title=<text>` retitles the selected window through the observed-title path.
- `--qa-badge=42` changes the badge on every window of the selected app. Use
  `--qa-badge=-` to clear it.
- `--qa-windowless=Music` adds a synthetic app with no open window.
- `--qa-remove=<index>` removes a synthetic window. To test cycling during a
  delayed repaint, select the third window, send `--qa-defer-repaints=2000`,
  `--qa-remove=0` and `--qa-step=leading`. The fourth window of the original
  list should be selected both before and after the repaint.
- `--qa-hover=<index>` hovers a displayed window. In Thumbnails, defer repaint
  and remove it. Its controls and hover ring should disappear at once. In
  `--qa-state`, both `windowControlsWid` and `hoveredIndex` should be absent.
- `--qa-ax-press=<index>` presses the tile's accessibility button. Use the index
  from `--qa-state`. A held synthetic panel dismisses without asking macOS to
  switch apps. A filtered tile, windowless app or hidden panel must reject the press.

To check a shortcut change during search, set `--bench-display-delay=500` on a held
demo fixture. Send `--show=1`, wait for the panel and send `--qa-search` followed by
`--qa-type=launch`. Send `--show=0` twice within 500 ms. The second press advances
the selection from index 1 to 2. Verify in `--qa-state` that it stays at 2 when the
panel reappears.

For a first-launch check, use `--qa-lifecycle-session=<UUID> --qa-permissions=granted`
with `--benchmark suite --bench-hold --bench-scene=demo`. Omit `--qa-pristine-prefs`
so the disposable lifecycle suite records completion. The real shortcut appears in
the lesson. This combination skips global shortcut registration. The lifecycle actions
`quick-switch`, `return-onboarding` and `escape-onboarding` exercise dismissal.
`find-settings` sends Command-F to the key Settings window and `type-settings` inserts
the request's `text` through its search field editor. The keyboard events stay in Kycle.
After quitting the fixture, run the same executable with
`--qa-lifecycle-cleanup=<UUID>` to remove that session's preferences and support files.
