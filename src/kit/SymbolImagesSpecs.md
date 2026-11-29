# SymbolImages — Specs

## Summary

Every icon the app draws from SF Symbols comes from macOS at runtime (`NSImage(systemSymbolName:)`).
Apple's licence for the SF fonts and symbols lets an app show them through the system but forbids
shipping them, so the bundle contains no Apple font and no exported symbol artwork. `Symbols` names each
icon by its system symbol name.

- **Settings icons** (sidebar, segmented controls, add/remove buttons, override buttons, Feedback window)
  use `NSImage.fromSymbol`: a template image cropped to the glyph's ink, so containers that centre their
  image centre the glyph.
- **Inline symbols** (the switcher's status icons, Settings' info buttons) stand in for a character of
  text: `InlineSymbolLayout` gives the cell and where the glyph sits on its baseline, `InlineSymbolCache`
  draws pre-rendered, tinted bitmaps of them.

## Behavior & edge cases

- Every symbol name exists on macOS 12, the deployment target. Space numbers use `0.circle` to `30.circle`.
- Symbols draw in monochrome at regular weight: from macOS 13 some symbols (`laptopcomputer`) prefer a
  rendering mode with a translucent second layer.
- The Appearance › Size icons are the app's own drawing (`MoonPhase`): the system's moon-phase symbols
  need macOS 13 and swap their filled part between the light and dark appearances.
- The "app is hidden" icon is `slash.circle`, a slash inside the ring like the other status icons
  (`circle.slash` crosses the ring on macOS 27). The "on every Space" icon is `asterisk.circle`.
- An inline symbol's cell is a circled symbol's advance wide (1.1709 × point size) and 0.85 × font height
  tall; its baseline sits 3pt above the cell's bottom and the glyph centres half a cap height above it.
  The baseline moves down to a device pixel as text's does; the bitmap then lands on whole pixels.
- Inline bitmaps are cached per name, point size, colour and scale and never evicted. The switcher warms
  the status icons at launch and on appearance changes, so the first lookup (which loads the system symbol
  catalog) never runs during a summon. Dynamic colours resolve against the drawing appearance, so light
  and dark get separate entries.
- A name the running macOS lacks draws nothing rather than crashing.

## Test scenarios

Mirrors `SymbolImagesTests.swift` 1:1.

- **testTheAppBundlesNoFontFile** — `resources/` holds no font file and `Info.plist` registers none.
- **testEverySymbolExistsOnMacOS12** — every looked-up name, space numbers included, predates macOS 12.0.
- **testFromSymbolCropsToTheGlyph** — settings icons keep the sizes the layouts were built around.
- **testFromSymbolCentresTheGlyphInsideItsMargin** — the margin is added evenly and the glyph stays centred.
- **testRotatedSymbolPointsTheOtherWay** — `rotated180` turns the glyph upside down.
- **testMoonPhasesFillMoreOfTheRingAsTheSizeGrows** — crescent, half, gibbous, filled on the left, in either theme.
- **testInlineLayoutMatchesTypesetCircledGlyphs** — cells and glyph height at each switcher font size.
- **testFlippedAndUnflippedContextsDrawTheSameGlyph** — upright and identically placed in both.
- **testInlineGlyphSitsOnTheCellsBaseline** — the glyph is centred in its cell, half a cap height above the baseline.
