# SettingsSearchHighlight — Specs

> **Line coverage:** `SettingsSearchHighlight.swift` 92% · _refreshed 2026-05-27 by `/coverage-explore`_

## Summary

The Settings window has its own search box that filters + highlights matching controls. Two pieces make
that work and are pinned here:

- **Highlight targets** — a matched row reports whether the query matches its label and, if so, paints
  the search-match color over the matched range (and clears back to plain when the query changes). Works
  for both `NSTextField` rows (sidebar) and `LightLabel` rows (rounded sections).
- **Inline index registration** — the row-title factory (`TableGroupView.makeText`) must, as a side
  effect of construction, register its string + a highlight target into the active
  `SettingsSearchIndex.Builder`.

## Behavior & edge cases

- A target reports a match only when the label is non-empty and contains the query; an empty label
  yields a nil target.
- Highlighting applies the search color to exactly the matched range and fully reverts on clear.
- A target keeps the view it highlights, which places the match in its section (`SettingsSectionSearchContent.firstMatch`). A shown control the index records without a highlight of its own (a plain button, a text view) gets a place instead (`place(for:text:)`): a target that matches the control's text, draws nothing, and keeps the control. A target that stands for no view, such as the one that opens Controls' "More actions", has none.
- `makeText` registers into whatever builder is active; called **outside** an indexed scope (no active
  builder) it silently no-ops. Content that changes after the section's build scope (sidebar rows, the
  editors of Controls and Exceptions) is therefore re-published through
  `SettingsWindow.refreshSectionSearchContent`, which walks those views — see [[SettingsSectionSearchContent]].
- A text field being edited has no highlight. The field editor draws the text as it is typed, so the yellow
  boxes go when the edit starts (`SettingsTextField`) and a refresh leaves the edit, its selection and the
  focus alone. The refresh after the edit marks the match where it is now.
- The highlight of a menu keeps covering it when its choice, and so its width, changes.
- A segmented control's segments are numbered from its leading edge: from the right in Arabic and Hebrew.

## Test scenarios

Mirrors `SettingsSearchHighlightTests.swift` 1:1.

### Tier A — NSTextField highlight target (sidebar rows)
- **testTextFieldTargetReportsMatch** — a matching field reports a match.
- **testTextFieldTargetIsNilForEmptyLabel** — an empty label yields no target.
- **testTextFieldHighlightAppliesSearchColorToMatchedRange** — the match color is applied to the matched range.
- **testTextFieldHighlightClearsBackToPlain** — clearing the query reverts the styling.

### Tier A — LightLabel highlight target (rounded-section rows)
- **testLightLabelTargetAppliesAndClearsRanges** — apply + clear highlight ranges on a `LightLabel`.

### Tier A — what else can stand under a highlight
- **testAFieldBeingEditedHasNoHighlightAndKeepsItsEdit** — focusing a highlighted field removes its box; highlighting and clearing it during the edit change neither the text, the selection nor the focus; after the edit the box is where the match moved.
- **testSegmentRectsFollowTheLayoutDirection** — three segments, one sized to the rest, from the left and, right to left, from the right.

### Tier B — factory ⇄ index registration wiring
- **testMakeTextRegistersStringAndTargetInActiveBuilder** — `makeText` pushes its string + target into the active builder (the regression guard).
- **testMakeTextOutsideIndexedScopeDoesNotCrashOrLeak** — with no active builder, `makeText` silently no-ops.
