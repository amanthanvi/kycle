# BenchmarkPlan — Specs

## Summary

`BenchmarkPlan.swift` holds the pure half of `--benchmark suite`: the launch flags (`BenchmarkSuiteOptions`) and
the synthetic window set (`BenchmarkFixturePlan`). `BenchmarkSuite` runs the measurements in the app;
`BenchmarkFixture` turns the plan into `Application` / `Window` objects; `scripts/bench/bench.py` launches the
runs, interleaves builds and computes the statistics. How to run it, and what is real and what is synthetic,
is in `docs/benchmark.md`.

## Flags

`--benchmark suite` followed by any of:

| Flag | Default | Meaning |
|---|---|---|
| `--bench-windows=N` | 0 | 0 = the windows open on this Mac; N > 0 = the synthetic set of N windows |
| `--bench-style=thumbnails\|appIcons\|titles` | thumbnails | the appearance style |
| `--bench-iterations=K` | 20 | warm summons, after the one cold summon |
| `--bench-navigation-steps=S` | 5 | selection moves per summon |
| `--bench-query=Q` | rep | typed one character at a time, once per summon; empty: no search at all |
| `--bench-display-delay=MS` | app default | the "Delay before the switcher appears" |
| `--bench-output=PATH` | stdout | where the JSON report goes |
| `--bench-digest-dir=DIR` | none | also write each layout digest's full text into DIR |
| `--bench-exit-when-ready` | off | record the launch timings and quit without summoning |
| `--bench-hold` | off | QA: set up the windows, summon nothing, and stay up until the run's deadline (3 minutes) for `--qa-open=switcher` |
| `--bench-walk` | off | one session walked through every tile with a digest per step instead of the timed summons (`BenchmarkWalk`, `ai/bench.sh walk`) |
| `--bench-scene=demo` | off | `DemoScene`'s fictional working day instead of the generated set; `--bench-windows` is then ignored |

An unknown `--bench-` flag, a malformed number, an unknown style or scene, a negative count or delay, or zero
iterations rejects the whole configuration, so a typo cannot silently measure the wrong scenario.

## Synthetic window set

- The same window count always gives the same apps, titles, sizes and order.
- About 3.5 windows per app, rounded up: 10 windows → 3 apps, 50 → 15, 200 → 58.
- Not every app is guaranteed a window: half the windows go to the first quarter of the
  apps, so the tail can be empty, like apps that are running with no window open.
- Titles are distinct (each carries its 1-based position), so a search always narrows by title.
- Sizes come from a fixed list that includes a very wide (2560×1080) and a very tall (1100×1300) window.

## Navigation samples

A navigation step is timed only when it moved the selection to another window. A step that did not (one window, or
the switcher gone) is counted under `timeouts.navigationDidNotMove` and leaves no `navigation` sample: no highlight
moved, so the next commit would time something else. The window is compared, not the
index: after an earlier row has gone and before the deferred repaint has reconciled the selection, a step rewrites the
index while the same window stays selected, and that step counts as one that did not move. A step from no window
(the selected one closed before that repaint) to one that remains is timed: a highlight lands on a tile, which is the
repaint the sample measures.

## Scenarios

| Scenario | Spec |
|---|---|
| Defaults | No `--bench-` flag gives 0 windows, Thumbnails, 20 iterations, 5 steps, query "rep", no output path |
| All flags | Every flag above parses into its field |
| Rejects unknown flag | `--bench-colour=red`, and `--bench-` or `--bench-=hold` with no name → nil |
| Rejects malformed number | `--bench-windows=ten` → nil |
| Rejects unknown style | `--bench-style=grid` → nil |
| Rejects zero iterations | `--bench-iterations=0` → nil |
| Rejects negative delay | `--bench-display-delay=-1` → nil |
| Demo scene | `--bench-scene=demo` is synthetic and plans `DemoScene.plan`, even with `--bench-windows=50` |
| Rejects unknown scene | `--bench-scene=office` → nil |
| Ignores other arguments | `--qa-pristine-prefs`, `--benchmark`, `suite` are not `--bench-` flags |
| Plan is deterministic | two plans of the same count are equal |
| App count | 0 → 0, 1 → 1, 10 → 3, 50 → 15, 200 → 58 |
| Window count and app range | N windows, each pointing at an app index in range |
| Titles distinct | no two titles equal in a 200-window plan |
| Sizes include extremes | a 200-window plan holds the wide and the tall size |
| Navigation timed only when it moved | a moved selection, wrapping included, is timed, and so is one from no window to one that remains; one that stayed, its index moved or not, or no selection left, is not |
| LCG reference values | the generator's first outputs match the Numerical Recipes constants |
