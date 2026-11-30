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
   the style card's picture (`ImageTextButtonView.ringWidth`, `ringGap`). The switcher spec below
   uses the same ring.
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
fixed points today: the selection is the accent colour (3pt border, 2pt for Titles, over a 20% accent
fill), hover is the same at lower strength, and the panel radius follows the macOS release (23pt
before macOS 26, larger with Liquid Glass). The spec at the end of this document replaces the fill.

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

**Status:** specified, not built. It changes `src/switcher/`, which is being reworked for speed; build
it after that work lands, and measure summon latency with `Benchmark` before and after. It refines the
selection-ring proposal (commit `aa887c8a`). Window contents in any mock-up are placeholders.

### What changes

Today the selected tile gets a 20% accent fill behind its whole cell plus a 3pt accent border (2pt in
Titles), drawn by the shared `TileUnderLayer.focusedLayer`. The fill tints the thumbnail exactly where
the user is looking, and the look is AltTab's. Kycle's selection becomes the offset ring used in
Settings, with no fill:

| Property | Thumbnails | App Icons | Titles |
|---|---|---|---|
| Ring frame | the cell's `highlightFrame`, unchanged | `highlightFrame` (icon plus `edgeInsetsSize` above and below), unchanged | the row's `highlightFrame`, unchanged |
| Ring width | 3 | 3 | 2 |
| Gap to content | `intraCellPadding` (5) minus the ring width = 2 | the icon's own inset, ≥ 2 | 3 (text inset) |
| Corner radius | `cellCornerRadius`, unchanged | `cellCornerRadius`, unchanged | `cellCornerRadius`, unchanged |
| Fill | none | none | 8% accent, kept: a row of text has no picture to tint, and the fill helps the eye run along the row |
| Selected title | semibold | semibold (already) | semibold |
| Unselected thumbnails | 100% opacity (see "Dimming", not built by default) | — | — |

Hover keeps today's treatment at lower strength: ring at 70% accent, 1.5pt (1pt in Titles), no fill.

The ring is the existing `focusedLayer` with `backgroundColor` cleared: no new layer, no new
geometry. `highlightFrame` and every size in `Appearance` stay as they are, so tile layout and the
panel size do not move.

### Colours per appearance

- Ring: `NSColor.controlAccentColor` in light, dark, and every accent including Graphite and
  multicolour; resolve it with `performAsCurrentDrawingAppearance` on the panel's appearance, as
  `Appearance.highlightFocusedBorderColor` already does.
- The default blue accent against flat stand-ins for the panel (computed, not measured on the live
  material): #0A84FF on #1E1E1E is 4.6:1 and on #2A2A2A 3.9:1; #007AFF on #ECECEC is 3.4:1. All clear
  the 3:1 floor for a UI component; check the real materials, and other accents, when building.
- Increase Contrast: ring width +1 (4, 3 in Titles), and a 1pt inner stroke in `labelColor` at 35% so
  the ring separates from a thumbnail of the same hue as the accent.
- Reduce Transparency: no change; the ring does not depend on the material.

### Behaviour

- Selection moves by updating the one ring layer's frame, as today: no animation (CATransaction with
  actions disabled, `noAnimation`), so Reduce Motion needs no special case.
- Search results: the ring marks the selected result; match highlighting (`searchMatchHighlightColor`)
  is unchanged.
- The window currently focused in macOS (not the selection) keeps no extra mark.

### Accessibility

- VoiceOver: the selected tile already reports `AXSelected`; announce "title, app" for it (the title
  first, since it is what the user is confirming). No change to the key handling.
- The ring is never the only cue for the keyboard: the selected title is semibold in every style.

### Cost

One property change per selection change (`borderColor` stays, `backgroundColor` becomes clear,
`borderWidth` per style), on a layer that is already updated then. No offscreen pass: the ring is a
plain border on a leaf layer. Nothing added to the summon path.

### Later, each behind its own decision

- **Dimming.** Unselected thumbnails at 78% opacity make the selection stand out without colour. Set
  `opacity` on each tile's thumbnail image layer (a leaf), never on the tile view, whose sublayers
  would then be composited offscreen on every frame. Off in Titles, with Increase Contrast, and with
  Reduce Transparency. Test whether it slows scanning for a window by its picture before shipping.
- **Caption line.** One 13pt line under the grid with the selected window's full title (truncated in
  the middle at the panel width) and its app name in `secondaryLabelColor`; 8pt above, 10pt below.
  It costs one row of height (about 40pt), so limit it to Thumbnails and App Icons and measure
  layout time, since it adds a text layout per selection change.
