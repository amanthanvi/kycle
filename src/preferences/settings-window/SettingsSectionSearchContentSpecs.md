# SettingsSectionSearchContent — Specs

## Summary

Holds a Settings section's searchable content as two parts:

- **base** — captured once during the section's build-time `SettingsSearchIndex.indexed { }` scope
  (section title, dropdowns, buttons, static labels). Immutable for the session.
- **dynamic** — content that changes while the section is live, re-published wholesale via `setDynamic`:
  the sidebar rows of Controls and Exceptions, and the editors beside them. A shortcut's panes are built
  when first opened, and picking another exception rewrites the editor's text. The build-time walk leaves
  those views out so they live *only* here, and every change swaps the dynamic part out completely.

## Matching

Filtering, highlighting and first-match navigation share one `SettingsSearch` per query. Each distinct
label text is matched once, including misses. Changing the query drops its results. Editing a label
or rebuilding a row uses its current text. A target registered both by a factory and by the view-tree
walk highlights once. The walk takes priority because it sees the completed control. Every action
that opens a disclosure still runs.

Terms match independently. Whitespace, punctuation and symbols separate terms. With multiple terms,
the highlight spans intervening separators. A label that contains a term always matches it, however long
the word around it: a Japanese or Thai label is one word. The highlight marks that word, not one that only
resembles the term. Only a term the label does not contain has to be close enough. Offsets refer to characters in the displayed label, even
when matching folds an accent, a full-width letter or a character like ß into several letters.

## Behavior & edge cases

- `matches` is true for an empty query, or when any base **or** dynamic string/target matches.
- `setDynamic` **replaces** the dynamic part: targets for removed rows are dropped (no stale
  targets), and newly-added rows become searchable immediately. The replaced targets are cleared first,
  since their views can still be shown with other text.
- `highlightDynamicMatches` highlights what `setDynamic` published and leaves the base alone. The base's
  text is the same, and one of its targets opens "More actions", which may have been closed by hand since
  the search.
- `highlightMatches` / `clearHighlights` drive both base and dynamic targets.
- A section with no dynamic content behaves exactly like its base.
- `firstMatch` is where the section's first match sits: of the highlight targets the query matches, the shown view in the section a reader reaches first. Hidden views, views no longer in the section (when rows are rebuilt, the old ones' targets stay until the refresh that follows) and targets with no view do not count; a shown control the index records without a highlight of its own (a plain button such as "Export settings…", a text view) counts all the same, through a place that matches its text and draws nothing (`SettingsSearchHighlight.targetOrPlace`); only text that no shown view stands for has no place. The Filtering, Appearance and Ordering tabs stand for the text of a shortcut's panes, built or not (`SettingsWindowSpecs.md`). Reading order is top to bottom, then from the leading edge (the right one in a right-to-left language), in the section's layout: a row in a list with its own scroll view ranks where the list sits, then where the row sits in the list, so the list's scroll offset never moves it above the heading or below what follows the list. Of the topmost frame (on a tie, the leading one, then the shorter; width cannot change the row, which is measured from that frame's top and centre) and the frames whose top edge or centre is within 4 points of it, its row, the leading one comes first (on a tie, the higher, then the shorter, then the narrower: the one place width decides), so a label leads the taller control beside it. The row is measured from the topmost frame alone, so the first match does not depend on the order the matches come in, even where frames lie 4 points apart in turn, unless two matches have the same frame at every level: then the one registered first wins (rows of one list share the list's frame, and are told apart by their frames in the list). Called after `highlightMatches`, a row the search showed counts like any other.

## Test scenarios

Mirrors `SettingsSectionSearchContentTests.swift` 1:1.

- **testEmptyQueryAlwaysMatches** — an empty/whitespace query matches regardless of content.
- `testRepeatedQueriesUseTheCurrentLabelText` checks a hit, a miss and a hit at a new position on one live label.
- `testEachViewHighlightsOnceAndDisclosureActionsStillRun` checks overlapping registrations and two disclosure actions.
- `testSearchKeepsTheOriginalCharacterRanges` checks Unicode folding, separators, a term inside a long word, a term both inside a long word and close to a short one, exact and fuzzy matches, missing terms and a long paste.
- **testBaseStringIsSearchable** — a base string drives a match.
- **testDynamicStringIsSearchable** — a string published via `setDynamic` drives a match.
- **testDynamicTargetReportsAndHighlightsMatch** — a dynamic highlight target both reports a match and gets highlighted by `highlightMatches`.
- **testSetDynamicReplacesAndDropsStaleTargets** — re-publishing recreated rows replaces the dynamic part: the new rows match and highlight, the previous rows are gone (the "rebuilt Shortcut N rows still highlight" regression).
- **testSetDynamicReplaceDoesNotAccumulate** — replacing dynamic content twice leaves only the latest set, never the union.
- **testSetDynamicClearsTheHighlightOfTheTargetsItReplaces** — a highlighted row whose summary changes loses its yellow box when its target is replaced.
- **testHighlightingTheDynamicPartLeavesTheBaseAlone** — `highlightDynamicMatches` highlights a dynamic row and does not run a disclosure's target in the base.
- **testClearHighlightsClearsDynamicTargets** — `clearHighlights` reverts dynamic targets too.
- **testFirstMatchIsTheTopmostShownHighlightedView** — the highest matching label wins over one registered earlier and over a nested label that sits higher in its own group but lower in the section; a label in a hidden row and a target with no view do not count, and the label once its row is shown does; no match, no place.
- **testAMatchNoLongerInTheSectionDoesNotCount** — a label removed from the section, and one in the same window outside the section, do not count, though both sit higher.
- **testAListRowRanksByTheListNotByItsScrollOffset** — a list row scrolled above the heading still ranks after it, and a row far down the list ranks before what follows the list.
- **testReadingOrderGoesDownThenFromTheLeadingEdge** — a higher row comes first; a label leads the control on its row whose top is two points higher and centre one point lower, and right-to-left the control leads; tops within the tolerance or centres within it each make one row; positions compare level by level; no frame, no index.
- **testTheFirstMatchDoesNotDependOnTheOrderMatchesComeIn** — three frames 4 points apart in turn, in all six orders: the leading one on the topmost frame's row, left to right and right to left; two frames with the same top and leading edges beside a third that only the taller one's row reaches: the shorter one, in every order and either direction; and two frames with the same top, leading edge and height, one narrower, above a third: the narrower one, in every order and either direction.
- **testAControlWithoutAHighlightOfItsOwnHasAPlace** — a plain button at the bottom of the section is the first match for its title and draws nothing; a control with a highlight of its own keeps it; a control with no text gets no place.
- **testAClickOnTheSelectedSidebarRowBringsTheFirstMatchBack** — a click released on the sidebar row selected once it is over, with a query: the first match is brought back; with no query or a blank one, a click released on a row that is not the selected one, below the rows, or off the selected row's one column (beside the sidebar, or in the 10-point margin at either end of the row), or one in a sidebar the query left with no rows: not.
