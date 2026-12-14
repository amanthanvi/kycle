# Demo scene

## Summary

`DemoScene.swift` is the window set of `--benchmark suite --bench-scene=demo --bench-hold`: a fictional
working day for press screenshots and recordings in `scripts/press/`. `DemoSceneArt.swift` draws its
app icons and window pictures in code. `BenchmarkFixture` puts it into the model exactly as it does the
generated set, so it exists only in Debug builds and only in a run started with that flag.
`QaSwitcherDrive.swift` lets a script move the selection, search and scroll Settings over the command-line
port while it is on screen.

## The scene

- 12 windows of 8 apps, in a fixed most-recently-focused-first order; the same on every launch.
- Each window has its own kind of picture: a code editor, a README, a wiki page, a recipe page, two chats
  (light and dark), a spreadsheet, a portrait photo, a photo album, a terminal, a month calendar and a
  checklist. Window proportions range from portrait (860×1060) to wide (1512×945).
- App names are plain nouns ("Browser", "Editor", "Chat", "Ledger", "Gallery", "Shell", "Planner",
  "Lists"); each app has its own icon, drawn as geometry on a gradient tile. No real app's name or icon.
- Titles are fictional and written as real ones are ("router.swift — harbor", "Launch budget 2027").
- Text inside the pictures is drawn as bars, so no wording, font or language can appear.
- Four titles share the word "launch" and no app name holds it, so typing it narrows 12 tiles to 4, and
  every prefix of it narrows the list or keeps it.

## Test scenarios

| Test | Expected result |
|---|---|
| `testWindowCount` | Between 9 and 14 windows. |
| `testAppsInRangeAllUsed` | Every window points at an existing app and every app has a window. |
| `testOwnIconPerApp` | No two apps share an icon. |
| `testEveryPictureOnce` | Each kind of picture is used by exactly one window. |
| `testTitlesDistinct` | No two titles are equal. |
| `testProportionsVary` | At least one portrait and one window at least 1.6 times as wide as tall. |
| `testSearchNarrows` | Searching titles and app names for "launch" returns exactly the four launch windows. |
| `testSearchNarrowsKeyByKey` | Each prefix of "launch" matches no more windows than the one before it. |
| `testPlanMirrorsTheScene` | `DemoScene.plan` holds the scene's app names, titles and sizes in order. |
