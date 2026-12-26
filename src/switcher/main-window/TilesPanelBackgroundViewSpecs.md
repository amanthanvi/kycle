# Switcher panel background — Specs

No unit tests: `NSGlassEffectView` needs macOS 26 at runtime, and CI runs on macOS 15.

## Summary

The switcher panel's background is one of three effect views, picked by `requiredEffectViewKind()`:
frosted (macOS 25 and earlier), regular glass, or the private clear-glass variant used by App Icons.
`TilesView` caches one instance per kind and calls `updateAppearance()` on every layout, once the size,
style and theme are settled. Anything that varies with them belongs there rather than at construction.
An unchanged background must cost nothing there: a search lays out on every keystroke.

## Manual scenarios

- **Glass corners clip to the glass shape** — the backing layer clips to the same continuous corner
  radius as `NSGlassEffectView`, which bounds the rectangular corner artifacts of
  [#5757](https://github.com/lwouis/alt-tab-macos/issues/5757). Summon and dismiss Titles and Thumbnails
  repeatedly, switch between those styles (23pt and 43pt corners), and change App Icons sizes
  (50pt, 55pt, 75pt corners). Inspect all four corners in light and dark appearances, including against
  contrasting backgrounds. Selection, scrolling and search stay usable.
- **Each shortcut gets its own look** — give two shortcuts a different style, a different fixed size and a
  different theme, then alternate them. The corners, the row height, the width of Titles and, before macOS 26,
  the light or dark material match the shortcut on screen, whichever came before it.
- **App Icons with the automatic size** — open enough windows for it to settle on Medium or Small. The
  corners match that size, not Large.
- **Light or dark change while open** — keep the switcher open and switch the system appearance. The tiles
  stay, in the new theme, at the same scroll position. A hovered tile keeps its window buttons.
- **Recheck on later macOS builds** — this works around a rendering bug rather than identifying it.
  Disabling the window shadow, allowing glass layout, and clipping to a rectangle all failed to fix it.
  Confirm the artifact is still there before keeping the rounded clip.
