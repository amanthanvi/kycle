# SettingsKeyViewLoop — Specs

## Summary

The order Tab and Shift-Tab follow in the Settings window. `SettingsWindow` overrides the window's key-view selection (`selectNextKeyView`, `selectPreviousKeyView`, `selectKeyView(following:)`, `selectKeyView(preceding:)`) and asks `SettingsKeyViewLoop` for the next stop, built from the live view tree at each press. AppKit's own loop is not used: it would visit every section, and the inner parts of the search field, the scroll views and the split view.

## Behavior & edge cases

- Command-F focuses the search field from another control and selects the current text. The key is the one that types "f" with Command held, as in menus: the F key on a Russian, Greek or Hebrew layout, and the QWERTY one on "Dvorak – QWERTY ⌘". Pressing it again selects the text again. The active shortcut recorder, sheets and other windows keep their own shortcuts.
- **The loop** is the search field, the sidebar, then the stops of one section in view-tree order, then back to the search field. Shift-Tab walks it backwards: from the search field to the section's last stop, from the section's first stop to the sidebar.
- **Which section.** The one holding the focused view; otherwise the one selected in the sidebar. Switching sections in the sidebar (click, arrow keys, or scrolling) changes where the next Tab from the sidebar goes. A search that matched nothing leaves the search field and the sidebar alone in the loop.
- **Stops** are the views AppKit's `canBecomeKeyView` accepts. That already refuses hidden views and disabled controls, and follows macOS's "Keyboard navigation" setting (below). Hidden subtrees are skipped, so the rows behind a closed "More actions" disclosure are not stops, and become stops as soon as it opens. A control that is a stop is not entered (the field editor of a text field is part of it); a stop that is not a control, like the Exceptions list that takes the arrow keys, is entered. `TableGroupSetView` accepts first responder but shows no focus, so it is never a stop.
- **Keyboard navigation off** (System Settings > Keyboard, off by default): buttons, switches, pop-up menus and shortcut recorders are not Tab stops, in Settings as in every Mac app. Settings follows the system setting and does not override `canBecomeKeyView`. Text fields and the Exceptions list remain stops, and the search field and the sidebar are always in the loop. A section with no text field and no list has no stops, so Tab goes from the sidebar back to the search field. With keyboard navigation on, every enabled control is a stop.
- **Focus inside a stop** (a text field being edited) counts as that stop; with stops nested, the innermost one holding the focus counts.
- **A text field being edited.** Tab and Shift-Tab go to its field editor, which ends the edit and then asks the field, not the window, for its neighbour (`nextValidKeyView`, `previousValidKeyView`). A plain `NSTextField` names none, since the window sets no `nextKeyView`, so the edit ends and the focus stays in it. Every editable text field in Settings (the Exceptions bundle identifier and window title fields) is therefore a `SettingsTextField`, which names the loop's neighbour, as the search field and the sidebar do.
- **A section's background.** A click on a section's background focuses its `TableGroupSetView`, which is in the section but in none of its stops. That position sits just before the section's first stop: Tab goes to the first stop (or on to the search field when the section has none), Shift-Tab to the sidebar.
- **Outside the loop.** With no focused view, or one outside the loop and every section, Tab goes to the search field and Shift-Tab to the section's last stop.
- **Scrolling.** A stop that receives focus is scrolled fully into view, within a list with its own scroll view first when it sits in one, then within the sections, as a search's first match is; that scroll does not change the sidebar's selection: the sidebar selects the section the focus moved into. So after scrolling the sidebar's selection to another section, Tab moves on in the section holding the focus, scrolls back to it, and the sidebar follows.
- **Not in the loop:** the "Quit" button under the sidebar, and controls in sheets and popovers, which are separate windows with their own loops. Nor is the list of shortcuts in Controls, its "Gesture" row included, which takes mouse clicks only, as on main: its container accepts the focus only with an arrow-key handler (`SidebarListContainer.onArrowKey`), which the Exceptions list sets and Controls does not, and its rows (`SidebarListRow`) never do. The + and − buttons under it are stops like any segmented control.

## Test scenarios

Mirrors `SettingsKeyViewLoopTests.swift` 1:1.

- **testTabLeavesTheSidebarForTheSectionAndComesBackToTheSearchField** — search field → sidebar → the section's controls in order → search field; Shift-Tab from the search field reaches the last control, and from the first control the sidebar.
- **testHiddenRowsAreSkippedUntilShown** — rows hidden with `setRows(_:hidden:)` are not stops; shown again, they are.
- **testWithoutASectionTabStaysInTheSidebar** — with no section, Tab and Shift-Tab move between the search field and the sidebar.
- `testFindSelectsTheSearchTextFromAnotherFieldAndWhileSearching` checks Command-F, other modifiers, shortcut recording, a Russian layout and "Dvorak – QWERTY ⌘" in an offscreen window.
- **testAControlIsOneStopAndWhatIsInsideItCountsAsIt** — a view inside a text field is not a stop, and Tab from it goes to the stop after the text field.
- **testAContainerStopIsEnteredAndTheInnermostStopCounts** — a non-control stop is followed by the controls inside it; Shift-Tab from an inner control goes to the container.
- **testFocusOnASectionsBackgroundSitsBeforeItsFirstStop** — from the section's `TableGroupSetView`, Tab goes to its first control and Shift-Tab to the sidebar; with no stops in the section, Tab goes to the search field.
- **testTabAndShiftTabLeaveATextFieldBeingEdited** — in a window that sets no `nextKeyView`, a `SettingsTextField` being edited: Tab and Shift-Tab end the edit (its action fires) and the loop's next and previous stops are then being edited.
- **testFromOutsideTheLoopTabStartsAtAnEnd** — from a view outside the loop Tab goes to the first stop; with no view Shift-Tab goes to the last; a lone stop or an empty loop has nowhere to go.
