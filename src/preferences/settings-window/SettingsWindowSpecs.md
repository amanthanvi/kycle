# Settings window

## Sizing

The sidebar is at least 175 points wide. It expands when necessary to show the complete localized Quit button, including its native bezel and the sidebar's horizontal padding. The window keeps the same content-column width when the sidebar grows. A tooltip is supplementary; it must not be the only way to discover the button's action.

## Search

Command-F focuses the sidebar search field and selects the query. The active shortcut recorder keeps
the keystroke. A sheet or another key window handles its own shortcuts.

Search keeps the selected section when it still matches and otherwise selects the first matching
section. With no matches, the sidebar has no selection and the content pane explains how to change
or clear the search. VoiceOver receives the title once when results disappear. The message stays
centered on resize and leaves focus in the search field. Correcting a typo or clearing the field
restores the last selected section if it matches.

The Customize and Animations sheets highlight their row titles and menus too, until they close.

### When the content changes during a search

Recording a shortcut, adding or removing one, choosing another exception, opening a pane or switching the
input source changes what Settings shows while a query is active. The highlights then follow the text. The
pane does not scroll, the focus, the sidebar's selection and a field being edited stay as they are, "More actions" stays closed if it
was closed by hand, and a section stays shown even if nothing in it matches any more; the next query decides
again. A hidden section that now matches appears alone. The section at the top of the pane stays in place: if
the new one goes above it, the pane scrolls by its height. What is below the new one moves down. If there were
no results, it is selected.

### Bringing a match into view

A search, a sidebar selection with the mouse or arrow keys, or a link within Settings scrolls to the
section heading. With an active query, Settings then brings the first match in reading order fully
into view by the least distance needed. A match already in view needs no scroll. When no visible view
matches, the section stays at its heading. See `SettingsSectionSearchContentSpecs.md`.

- A search for an action behind "More actions" in Controls opens the disclosure. If nothing above that
  row matches, it becomes the first match.
- A button or text view without its own highlight counts. The Filtering, Appearance and Ordering tabs
  of a shortcut also count when text in their panes matches, even before the panes are built.
- A link to a hidden section clears the search and opens the section at its heading. A link that
  changes a section first makes that change. For example, the Appearance override note selects the
  shortcut and its Appearance pane before looking for the first match in Controls.
- When scrolling or Tab changes the selected section, the sidebar follows the current position or
  focused control. It leaves that position alone.

### Clicking the selected row

During a search, clicking the selected row again brings back the first match after scrolling away.
AppKit sends no selection change for that click, so `sidebarClicked` checks where the mouse was
released. The single column fills the selection highlight and leaves a 10-point margin on either side.
A release on the selected column counts even if the press started on another row. A release in a
margin, beside the sidebar or below the rows does not count.

AppKit can select a different row from its margins. The selection change scrolls there, and releasing
over the column scrolls to the same place again. A Command-click on the selected row keeps it selected.
With no query, clicking the selected row does nothing. Return and Space do nothing in the sidebar.
VoiceOver offers selection only, so choosing an already selected row sends no click.

## Editing an exception

What is typed for an exception is saved when the edit ends. Choosing, adding or removing an exception and closing
the window end it first, so the text goes to the exception it was typed for. So do exporting, importing and
resetting settings: the file has the text, and imported or default exceptions are not overwritten.

After an import, the tab shows the imported exceptions even if Kycle restarts later. The other tabs keep the old
values until Settings is opened again; each of their controls writes its own setting only.

## Keyboard

Tab and Shift-Tab run from the search field to the sidebar, through the controls of the selected section and back: `SettingsKeyViewLoopSpecs.md`.
