---
name: Kycle site
description: The kycle.app page, set as a keyboard quick-reference card for one chord
colors:
  paper: "#fcfbfe"
  paper-2: "#f4f1f9"
  ink: "#16121d"
  ink-2: "#574f66"
  rule: "#e6e1ee"
  rule-2: "#cfc7dc"
  spot: "#7339e0"
  spot-ink: "#6328d0"
  paper-dark: "#110d17"
  paper-2-dark: "#18131f"
  ink-dark: "#efebf5"
  ink-2-dark: "#aaa2b9"
  rule-dark: "#2a2433"
  rule-2-dark: "#3d3549"
  spot-dark: "#b591ff"
  spot-ink-dark: "#c4a6ff"
  dusk-top: "#21114a"
  dusk-mid: "#40287f"
  dusk-low: "#6c4dac"
typography:
  display:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "clamp(2.5rem, 1.3rem + 4.6vw, 4.625rem)"
    fontWeight: 720
    lineHeight: 1.04
    letterSpacing: "-0.032em"
    fontVariation: "'wdth' 114"
  headline:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "clamp(1.75rem, 1.15rem + 2.3vw, 2.75rem)"
    fontWeight: 680
    lineHeight: 1.1
    letterSpacing: "-0.026em"
    fontVariation: "'wdth' 110"
  title:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "1.125rem"
    fontWeight: 650
    letterSpacing: "-0.01em"
    fontVariation: "'wdth' 106"
  body:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "1.0625rem"
    fontWeight: 400
    lineHeight: 1.55
  label:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "0.875rem"
    fontWeight: 400
    lineHeight: 1.5
rounded:
  key: "0.32em"
  control: "0.6rem"
  card: "14px"
  plate: "16px"
spacing:
  s1: "0.25rem"
  s2: "0.5rem"
  s3: "0.75rem"
  s4: "1rem"
  s5: "1.5rem"
  s6: "2rem"
  s7: "3rem"
  s8: "4rem"
  s9: "6rem"
components:
  button-primary:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.paper}"
    rounded: "{rounded.control}"
    height: "2.875rem"
    padding: "0 1.25rem"
  button-quiet:
    backgroundColor: "transparent"
    textColor: "{colors.ink}"
    rounded: "{rounded.control}"
    height: "2.875rem"
    padding: "0 1.25rem"
  keycap:
    backgroundColor: "#ffffff"
    textColor: "{colors.ink}"
    rounded: "{rounded.key}"
    height: "1.6em"
    padding: "0 0.4em"
  ruled-card:
    backgroundColor: "{colors.paper}"
    rounded: "{rounded.card}"
---

# Design System: Kycle site

## Overview

The page is a printed keyboard quick-reference card for one chord, hold Option and press Tab. Card
stock, ink, hairline rules and keycaps set inline as legends carry every section; one spot ink, the
app icon's violet, marks what is selected or focused. The one region painted in colour is the violet
dusk plate, the same dusk the app's own illustrations use, which holds a working copy of the switcher.

Built from `site/public/styles.css`; the direction contract is in `.impeccable/surfaces/index-html.md`.
It refuses the dark hero with a floating screenshot and a row of feature cards.

## Colors

Restrained: tinted neutrals plus one spot ink, and a single committed field (the plate).

### Primary
- **Icon Violet** (#7339e0, dark #b591ff): focus rings, the selected row of the shortcut card, check
  marks, the GET label. Never a button fill.
- **Violet Dusk** (#21114a to #40287f to #6c4dac, with a #b892f2 glow and four ridges from
  `resources/svg-illustrations`): the hero plate and the style figures, nowhere else.

### Neutral
- **Card Stock** (#fcfbfe, dark #110d17): the page. Faintly violet, never cream.
- **Panel Stock** (#f4f1f9, dark #18131f): side notes, the request URL row, segmented controls.
- **Ink** (#16121d, dark #efebf5): text and the primary button.
- **Second Ink** (#574f66, dark #aaa2b9): leads, captions, table values; 7.5:1 and 7.8:1.
- **Rule** (#e6e1ee / #2a2433) and **Strong Rule** (#cfc7dc / #3d3549): hairlines and card edges.

### Named Rules
**One spot ink.** Violet appears only where something is chosen, focused or lit, and on the plate.
**The demo keeps the app's colours.** Inside the switcher the ring is the macOS accent (blue #0a84ff
dark, #007aff light, purple, orange, Graphite as the label colour at 60%), as the app draws it.

## Typography

Archivo (SIL OFL), one variable family used at several widths: 114% for display, 110% for headlines,
100% for body. Keycap legends are drawn SVG glyphs for modifier keys, Archivo for letters.

### Hierarchy
- **Display** (720, clamp 2.5 to 4.625rem, 1.04, wdth 114): the hero headline with keycaps inline.
- **Headline** (680, clamp 1.75 to 2.75rem, 1.1, wdth 110): section titles, at most 22ch.
- **Title** (650, 1.125rem, wdth 106): side notes and sub-blocks.
- **Body** (400, 1.0625rem, 1.55): at most 40rem; leads at 1.125rem in Second Ink.
- **Label** (400, 0.875rem): meta lines, captions.
- **Figures** (650 with 760 numerals, clamp 2 to 3.5rem, tabular): the benchmark only.

### Named Rules
**Keys are typography.** A key is named by a keycap, inline in the sentence, at the size of the text.
**No eyebrows, no all-caps labels.** Headings stand alone.

## Layout

A 72rem column with a fluid gutter (1.25 to 2.5rem), left-aligned. Sections are separated by a
full-width hairline and padded 4 to 7rem. Spacing steps through the 0.25rem-based scale above.
Two-column sections (1.5fr / 1fr) fold to one column at 900px; the shortcut card's two columns fold at
820px; the hero's lead and actions sit side by side from 1040px.

## Elevation & Depth

Flat. Depth comes from rules and tonal panels, not shadows. Two exceptions: keycaps carry a 2px
bottom edge and a 1px soft shadow, and the demo switcher carries the app panel's own soft shadow.

## Shapes

Keycaps 0.32em, controls 0.6rem, ruled cards 14px, the plate 16px, figures 12px. Pills are not used.

## Components

### Buttons
- **Primary:** ink fill, paper text, 2.875rem high, 0.6rem radius, 600 weight at wdth 104. Press:
  scale 0.97 over 140ms ease-out.
- **Quiet:** transparent with a Strong Rule border, the same size.

### Keycaps
- White face (dark #1f1928), 1px edge with a 2px bottom, legend at 0.8em. Pressed state: moves down
  1px, bottom edge to 1px, legend and edge in the spot ink.

### Ruled cards
- Strong Rule border, 14px radius, rows split by hairlines. Used for the shortcut card and the update
  request. Rows light in the spot ink at 18% when their key is pressed.

### The demo switcher
- Matches `docs/design-direction.md`: Thumbnails, App Icons and Titles from one markup; a 3pt-equivalent
  accent ring at the tile edge with no fill (2pt plus an 8% fill in Titles), hover at 70% and half
  width, no animation on selection.

## Do's and Don'ts

- Do state every number with its conditions, next to it.
- Do label demonstrations as drawn and made up.
- Don't load anything from another server; `_headers` blocks it.
- Don't draw a real app's icon or use its name, and don't use AltTab's logo.
- Don't animate selection changes; the one authored motion is the headline keys pressing once.
