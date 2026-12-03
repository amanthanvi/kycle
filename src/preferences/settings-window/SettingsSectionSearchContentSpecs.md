# SettingsSectionSearchContent — Specs

## Summary

Holds a Settings section's searchable content as two parts:

- **base** — captured once during the section's build-time `SettingsSearchIndex.indexed { }` scope
  (section title, dropdowns, buttons, static labels). Immutable for the session.
- **dynamic** — content rebuilt while the section is live and re-published wholesale via `setDynamic`.
  This is where a section parks sidebar rows that get torn down and recreated after the initial build
  (ControlsTab's "Shortcut 1" / "Shortcut 2" rows). Those rows are deliberately skipped by the
  build-time walk so they live *only* here, and every rebuild swaps the dynamic part out completely.

This is the fix for the regression where typing "sho" stopped highlighting rebuilt shortcut rows:
the recreated rows' inline registration no-ops outside the build scope, and the base targets kept
pointing at the removed labels. Re-publishing the current rows into the dynamic part — replacing,
not appending — keeps highlight targets in sync with the live rows.

## Behavior & edge cases

- `matches` is true for an empty query, or when any base **or** dynamic string/target matches.
- `setDynamic` **replaces** the dynamic part: targets for removed rows are dropped (no stale
  targets), and newly-added rows become searchable immediately.
- `highlightMatches` / `clearHighlights` drive both base and dynamic targets.
- A section with no dynamic content behaves exactly like its base.
- `firstMatch` is where the section's first match sits: of the highlight targets the query matches, the shown view a reader reaches first in the section's top-down document space, top to bottom, then from the leading edge (the right one in a right-to-left language). Hidden views and targets with no view do not count; text matched without a highlight of its own (a plain button's title, the text views in About) has no place. Called after `highlightMatches`, a row the search showed counts like any other.

## Test scenarios

Mirrors `SettingsSectionSearchContentTests.swift` 1:1.

- **testEmptyQueryAlwaysMatches** — an empty/whitespace query matches regardless of content.
- **testBaseStringIsSearchable** — a base string drives a match.
- **testDynamicStringIsSearchable** — a string published via `setDynamic` drives a match.
- **testDynamicTargetReportsAndHighlightsMatch** — a dynamic highlight target both reports a match and gets highlighted by `highlightMatches`.
- **testSetDynamicReplacesAndDropsStaleTargets** — re-publishing recreated rows replaces the dynamic part: the new rows match and highlight, the previous rows are gone (the "rebuilt Shortcut N rows still highlight" regression).
- **testSetDynamicReplaceDoesNotAccumulate** — replacing dynamic content twice leaves only the latest set, never the union.
- **testClearHighlightsClearsDynamicTargets** — `clearHighlights` reverts dynamic targets too.
- **testFirstMatchIsTheTopmostShownHighlightedView** — the highest matching label wins over one registered earlier, a nested label is placed in the section's space, a hidden label and a target with no view do not count, and a label once shown does; no match, no place.
- **testReadingOrderGoesDownThenFromTheLeadingEdge** — a higher frame comes first; on one line the left one, or the right one right-to-left; no frame, no index.
