# Status icons: when they repaint

`StatusIconsView` draws the Space number or star and the hidden, fullscreen and minimized icons of a tile.
Every summon, search keystroke and window event lays out every displayed tile, in view or not. Most tiles have
no status icon, and nearly always the ones that do keep the same icons. `StatusIconsDrawing` holds everything the
icons are drawn with, and a layout asks AppKit to repaint only when it changes. The layer keeps its pixels in between,
as a title's does.

## Behavior & edge cases

- **The first layout of a tile always paints**, with or without icons.
- **A tile that takes another window** repaints when the icons differ. Two windows with the same icons look the same.
- **A tile whose last icon goes away** repaints once, which clears it.
- **Theme, text size and style** change the color, the font height or the icon metrics. The automatic size and a
  shortcut with its own style, size or theme change them between two layouts without a reset, so they are compared
  on every layout.
- **A reset** (settings, system appearance or displays) forgets the last drawing, so the next layout repaints all.
- **A move to a display of another scale** is AppKit's to repaint: the scale is not known at layout, which runs
  before the panel moves.
- **Tooltips** follow the layout, not the drawing: their rectangles are rebuilt on the next hover after any layout.

## Test scenarios

`StatusIconsDrawingTests.swift`

- **testAnUnchangedLayoutDoesNotRepaint** covers a tile with icons and one without.
- **testTheSameThemeAppliedAgainDoesNotRepaint** asks for the theme's color again, as every summon does.
- **testTheFirstLayoutPaints** covers a tile with icons and one without.
- **testAnyChangeOfIconsRepaints** removes, adds, replaces and reorders icons.
- **testAnyChangeOfAppearanceRepaints** changes the theme color, font, icon metrics, row height and layout direction.
