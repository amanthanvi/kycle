# Settings window

## Sizing

The sidebar is at least 175 points wide. It expands when necessary to show the complete localized Quit button, including its native bezel and the sidebar's horizontal padding. The window keeps the same content-column width when the sidebar grows. A tooltip is supplementary; it must not be the only way to discover the button's action.

## Search

A search scrolls to the heading of the selected section, or of the first section that matches. A query that matches an action behind Controls' "More actions" opens the disclosure, and once the section is laid out and scrolled to, the first matching action's row is scrolled into view too, so a short window does not leave it below the fold.

## Keyboard

Tab and Shift-Tab run from the search field to the sidebar, through the controls of the selected section and back: `SettingsKeyViewLoopSpecs.md`.
