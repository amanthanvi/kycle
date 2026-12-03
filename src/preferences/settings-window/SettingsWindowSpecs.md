# Settings window

## Sizing

The sidebar is at least 175 points wide. It expands when necessary to show the complete localized Quit button, including its native bezel and the sidebar's horizontal padding. The window keeps the same content-column width when the sidebar grows. A tooltip is supplementary; it must not be the only way to discover the button's action.

## Search

A search keeps the selected section when it still matches, and otherwise selects the first section that matches. While a query is active, whenever a section becomes the selected one, by the search itself or by a pick in the filtered sidebar, Settings scrolls to its heading and then to its first match: the highlighted item a reader reaches first (`SettingsSectionSearchContentSpecs.md`). If that match is in view after the scroll to the heading, nothing more moves; otherwise it is scrolled fully into view by the least distance. A row the search had to show counts like any other: a query that matches an action behind Controls' "More actions" opens the disclosure, and that row is the first match when nothing above it matches. Scrolling by hand selects sections as before and never scrolls to a match. A shown control matched without a highlight of its own (a plain button, a text view) is a first match like any other; a section matched only by text that stands for no control, such as the panes of a shortcut not built yet, stays at its heading.

## Keyboard

Tab and Shift-Tab run from the search field to the sidebar, through the controls of the selected section and back: `SettingsKeyViewLoopSpecs.md`.
