# Settings window

## Sizing

The sidebar is at least 175 points wide. It expands when necessary to show the complete localized Quit button, including its native bezel and the sidebar's horizontal padding. The window keeps the same content-column width when the sidebar grows. A tooltip is supplementary; it must not be the only way to discover the button's action.

## Search

A search keeps the selected section when it still matches, and otherwise selects the first section that matches. While a query is active, when the search selects a section, when the reader picks one in the filtered sidebar (a click, or the arrow keys there), or when a link elsewhere in Settings opens one (`navigateToSection`), Settings scrolls to its heading and then to its first match: the highlighted item a reader reaches first (`SettingsSectionSearchContentSpecs.md`). A link to a section the search has filtered out clears the search first, so the section it opens is one the reader can see and the sidebar lists, and Settings scrolls to its heading; selecting it under the query would leave it hidden, with no sidebar row, and keeping it hidden would make the link do nothing. A link that also changes what the section shows, like Appearance's override note, which selects a shortcut and its Appearance pane in Controls, makes that change before it opens the section, so the first match is found in what the link shows. If that match is in view after the scroll to the heading, nothing more moves; otherwise it is scrolled fully into view by the least distance. A row the search had to show counts like any other: a query that matches an action behind Controls' "More actions" opens the disclosure, and that row is the first match when nothing above it matches. A section that becomes the selected one because the reader scrolled to it by hand, or because Tab moved the focus into it, is not scrolled to its first match (`selectSection` with `scroll: false`): that selection follows what the reader is already looking at, the scroll position or the focused control, and a scroll to the match would take the view away from it. A shown control matched without a highlight of its own (a plain button, a text view) is a first match like any other; a section matched only by text that stands for no control, such as the panes of a shortcut not built yet, stays at its heading.

## Keyboard

Tab and Shift-Tab run from the search field to the sidebar, through the controls of the selected section and back: `SettingsKeyViewLoopSpecs.md`.
