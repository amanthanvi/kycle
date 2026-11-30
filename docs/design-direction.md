# Kycle design direction

Kycle is a tool someone uses hundreds of times a day for under a second each time, and configures
once. Its interface should feel like part of macOS and still be recognisably Kycle. These principles
and tokens are what changes to the interface are judged against.

## Principles

1. **The switcher is felt, not looked at.** It appears instantly, shows the selection unmistakably,
   and leaves. No entrance animation, blur stack or per-frame work is added to summoning it. Its
   identity comes from proportion and the selection treatment, not from decoration.
2. **Settings reads like System Settings, written by someone who uses the app.** Native controls,
   grouped rows, one idea per row. Labels say what happens in the user's terms ("Delay before the
   switcher appears"), never the implementation's ("Apparition delay of Switcher").
3. **Say things once, in one place.** A setting has one home. A button that opens more settings sits
   inside the group it extends, not floating below another group. Prefer showing options in place to
   hiding them in a sheet; when a group runs past about seven rows, put its least used rows behind a
   disclosure row inside the group, and make Settings search open it.
4. **Explanations are reachable by everyone.** Anything shown on hover is also available to
   VoiceOver and the keyboard. Image-only controls carry an accessibility label.
5. **Colour carries meaning, not mood.** The user's accent colour marks selection and the primary
   action; red marks only what destroys data; green and orange mark granted and skipped
   permissions, on a badge or symbol, never as the only colour of a word. Kycle's violet lives in
   artwork: the app icon, the illustrations and the section tiles. It never fills a control.
6. **Every surface holds up in 21 languages and both directions.** Layout uses leading and trailing,
   labels wrap or truncate deliberately, and nothing depends on English word lengths.

## What makes it Kycle's

Kycle keeps native controls and System Settings' layout, and is recognisable by four things:

1. **The violet tile.** Each Settings section's symbol sits on a rounded tile in the app icon's
   gradient (`SectionTile`: #A35CF6 at the top to #6E25D6 at the base, white symbol at 62% of the
   tile), 20pt in the sidebar and 26pt beside the section's title, so the page and the sidebar read
   as one. The Feedback choices use the same tile at 36pt. The tile is artwork: it keeps its colours
   in dark mode and when its row is selected.
2. **The offset ring.** What is chosen gets an accent ring with a gap between it and the thing, the
   shape macOS gives keyboard focus, so a picture is never tinted or covered: 3pt wide, 3pt out from
   the style card's picture (`ImageTextButtonView.ringWidth`, `ringGap`). The switcher's selection
   is the same 3pt accent ring, drawn at the tile's edge with the tile's own padding as the gap.
3. **The violet dusk.** Every illustration is set on a dusk in the app icon's violet, with fictional
   apps ("Browser", a ringed planet on teal; "Lists", ticked rows on coral) drawn as plain geometry.
   Never draw a real app's icon or use its name.
4. **One header for secondary windows.** Permissions and Feedback open with the app icon (50pt), a
   title that says what the window is for (19.5pt semibold) and, when it helps, a line under it
   (`WindowHeader`).

## Tokens

Settings, sheets and secondary windows (points):

| Token | Value | Use |
|---|---|---|
| Spacing scale | 4, 8, 12, 16, 20, 28 | gaps between related items step up the scale; groups are 20 apart, sections 28, 12 under a section title |
| Row inset | 10 horizontal | content inside a grouped row (`TableGroupView.padding`) |
| Radius, control | system | native controls keep their own shape |
| Radius, group | system card | grouped rows draw on the native group box (12 on macOS 26 and later) |
| Radius, artwork | 12 per 320 wide | illustrations in Settings |
| Radius, tile | 24% of the side | section tiles |
| Type, sidebar | 13 regular | sidebar rows, as macOS sidebars |
| Type, body | 13 regular | row labels, controls |
| Type, secondary | 11–12 regular, `secondaryLabelColor` | subtitles, explanations, statuses; never a fixed grey |
| Type, group title | 13 semibold | group headings |
| Type, section title | 17 semibold, after a 26pt tile | Settings section headings |
| Type, window title | 19.5 semibold | `WindowHeader` |
| Border, artwork | 1 `separatorColor` | around every illustration; the selection adds the ring |
| Ring | 3 wide, 3 gap, `controlAccentColor` (unemphasised selection colour when the window isn't key) | the chosen item |
| Colour | system semantic colours, plus the tile violet in artwork only | `labelColor`, `secondaryLabelColor`, `separatorColor`, `controlAccentColor` |
| Motion, state change | 0.15–0.2 s ease-out | sheets, popovers, selection; none when Reduce Motion is on, unless it is a cross-fade |

The switcher keeps its own scale in `src/switcher/Appearance.swift` (per style and size), with these
fixed points: the selection is a 3pt accent ring with no fill (2pt in Titles, over an 8% accent fill),
hover is a 1.5pt ring at 70% of the accent (1pt in Titles) with no fill, Increase Contrast adds 1pt to
every ring and a 1pt inner stroke to the selection (`TileHighlightStyle`), and the panel radius follows
the macOS release (23pt before macOS 26, larger with Liquid Glass). The spec at the end of this
document records how the ring was chosen.

## Copy

- Sentence case for labels, buttons and window titles. Title case for menu bar menu items, as macOS
  does.
- Name the action: "Reset settings and restart", not "OK".
- An alert has a title that states the question. The detail text says what happens next.
- An ellipsis (…) only on a control that opens something needing more input.
- A menu item names what it opens: "Show Switcher", not "Show".
- Settings switches say what they turn on ("Show status icons"). A stored `hide…` key keeps its name
  and meaning behind a positively worded switch (`ShowSwitch`).
- Each changed string costs 20 translations nobody has reviewed: change wording only when the old
  words misled or hid something.

## Switcher selection: build spec

**Status:** built, except the semibold selected title (see the table) and the VoiceOver wording (see
"Accessibility"). The ring, hover and Increase Contrast treatment are `TileHighlightStyle` (in
`AppearanceTestable.swift`), drawn by `TileUnderLayer`. Measured with `ai/bench.sh` against the build
before it (2 rounds, 200 selection moves and 40 summons per scenario, synthetic windows): selection
moves did not get slower in any style (medians 0.02–0.15 ms in both builds), first-frame medians moved
by up to 3.5 ms in both directions with no consistent sign while the machine was heavily loaded, and
every scenario drew the same layout. It refines the selection-ring proposal (commit `aa887c8a`). Window
contents in any mock-up are placeholders.

### What changes

Before this change the selected tile got a 20% accent fill behind its whole cell plus a 3pt accent
border (2pt in Titles), drawn by the shared `TileUnderLayer.focusedLayer`. The fill tinted the thumbnail exactly where
the user was looking, and the look was AltTab's. Kycle's selection is the offset ring used in
Settings, with no fill:

| Property | Thumbnails | App Icons | Titles |
|---|---|---|---|
| Ring frame | the cell's `highlightFrame`, unchanged | `highlightFrame` (icon plus `edgeInsetsSize` above and below), unchanged | the row's `highlightFrame`, unchanged |
| Ring width | 3 | 3 | 2 |
| Gap to content | `edgeInsetsSize` (12) minus the ring width = 9 | 5 or 6 minus the ring width = 2 or 3, plus the icon's own transparent margin | 7 minus the ring width = 5 |
| Corner radius | `cellCornerRadius`, unchanged | `cellCornerRadius`, unchanged | `cellCornerRadius`, unchanged |
| Fill | none | none | 8% accent, kept: a row of text has no picture to tint, and the fill helps the eye run along the row |
| Selected title | unchanged (not built) | semibold on macOS 26 and later (already) | unchanged (not built) |
| Unselected thumbnails | 100% opacity (see "Dimming", not built by default) | — | — |

Hover keeps today's treatment at lower strength: ring at 70% accent, 1.5pt (1pt in Titles), no fill.

The ring is the existing `focusedLayer` with `backgroundColor` cleared: no new geometry.
`highlightFrame` and every size in `Appearance` stay as they are, so tile layout and the panel size do
not move. Increase Contrast's inner stroke is one sublayer of `focusedLayer`, hidden otherwise.

The semibold selected title was built and measured, then left out: the title's attributed string
carries its own font, so changing the weight rebuilds two titles per selection move, and that doubled
the median selection move in Thumbnails and Titles (0.04 to 0.08–0.09 ms, p95 0.4 to 0.6–0.8 ms, 200
moves per scenario). It would also truncate the selected title sooner, the one the user is confirming.

### Colours per appearance

- Ring: `NSColor.controlAccentColor` in light and dark, resolved once per summon with
  `performAsCurrentDrawingAppearance` on the panel's appearance (`Appearance.updateHighlight`), so a
  selection move only assigns colours.
- Graphite is the exception. It has no hue, and as a mid grey it measured 1.5:1 against the light panel,
  weaker than the old filled look. An accent that close to grey (`TileHighlightStyle.isGrey`) is replaced
  by `labelColor`: the ring at 60%, the Titles fill at 8%. Seen on the live material: a dark grey ring on
  the light panel, a light grey ring on the dark one.
- Measured on the live material (macOS 27, Thumbnails, panel over a dark desktop), ring against the
  panel: dark panel #202020 — blue 4.0:1, orange 6.2:1, Graphite 4.9:1; light panel #B9B9B9 — blue
  2.3:1, orange 1.3:1, Graphite 1.5:1. On a #ECECEC stand-in for the light panel over a light desktop:
  blue 3.9:1, orange 2.2:1, Graphite 2.4:1. The Graphite figures are from before the rule above. Dark
  clears the 3:1 floor with every accent; light does not with the warm accents, which still read by hue.
- Increase Contrast: ring width +1 (4, 3 in Titles), and a 1pt inner stroke in `labelColor` at 35% so
  the ring separates from a thumbnail of the same hue as the accent.
- Reduce Transparency: no change; the ring does not depend on the material.

### The App Icons title on clear glass

On macOS 26 and later the App Icons panel is clear glass, which takes its brightness from whatever is
behind it, while the title takes its colour from the theme. A light theme over a dark window drew a dark
title on dark glass, and a dark theme over a white page a white title on pale glass. The title now carries
a halo in the colour opposite to its own (`Appearance.titleHaloColor`, 2.5pt blur, on the text and on the
label). Checked on screen in both themes over a white and a black backdrop: readable in all four, and
the halo does not show where the backdrop matches the theme. During a search the label's halo is dropped
and matched characters carry none, so the yellow pill behind a match stays clean.

### Behaviour

- Selection moves by updating the one ring layer's frame, as today: no animation (CATransaction with
  actions disabled, `noAnimation`), so Reduce Motion needs no special case.
- Search results: the ring marks the selected result; match highlighting (`searchMatchHighlightColor`)
  is unchanged.
- The window currently focused in macOS (not the selection) keeps no extra mark.

### Accessibility

- VoiceOver: unchanged. Each selection move makes the selected tile first responder
  (`Windows.voiceOverWindow`), and the tile's label is its title and its help the app name, so the title
  is read first. "Title, app" as one label was not built: it would need a localized separator, and it
  repeats the app name when titles already show it.
- The ring is a shape, not only a colour, so it reads in grayscale; the selected title is not set
  apart by weight (see the table).

### Cost

A selection move assigns the same properties as before on the two shared layers (frame, corner radius,
fill, border colour and width); with Increase Contrast it also places the inner stroke, one sublayer of the
selection layer. The ring itself is a plain layer border, with no offscreen pass. The summon path resolves
the colours once, where every selection move used to resolve two. Measured against the filled look:
selection moves and first frame unchanged (the benchmark, 200 windows, each style).

The App Icons title halo is the one new offscreen pass: a layer shadow under the one or two titles that
style shows at a time, on macOS 26 and later only.

### Later, each behind its own decision

- **Dimming.** Unselected thumbnails at 78% opacity make the selection stand out without colour. Set
  `opacity` on each tile's thumbnail image layer (a leaf), never on the tile view, whose sublayers
  would then be composited offscreen on every frame. Off in Titles, with Increase Contrast, and with
  Reduce Transparency. Test whether it slows scanning for a window by its picture before shipping.
- **Caption line.** One 13pt line under the grid with the selected window's full title (truncated in
  the middle at the panel width) and its app name in `secondaryLabelColor`; 8pt above, 10pt below.
  It costs one row of height (about 40pt), so limit it to Thumbnails and App Icons and measure
  layout time, since it adds a text layout per selection change.
