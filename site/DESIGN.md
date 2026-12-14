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
  glass-light: "rgb(230 208 255 / 0.86)"
  glass-dark: "rgb(58 35 110 / 0.8)"
  search-field: "rgb(20 11 40 / 0.62)"
  search-prompt: "#e5d9ff"
typography:
  display:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "min(clamp(2.25rem, 1.4rem + 3.1vw, 3.75rem), 15vw)"
    fontWeight: 680
    lineHeight: 1.14
    letterSpacing: "-0.026em"
    fontVariation: "'wdth' 108"
  headline:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "clamp(1.75rem, 1.25rem + 1.7vw, 2.5rem)"
    fontWeight: 660
    lineHeight: 1.12
    letterSpacing: "-0.022em"
    fontVariation: "'wdth' 106"
  title:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "1.125rem"
    fontWeight: 640
    letterSpacing: "-0.008em"
    fontVariation: "'wdth' 104"
  hero-lead:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "clamp(1.0625rem, 1rem + 0.3vw, 1.1875rem)"
    fontWeight: 400
    lineHeight: 1.5
  demo-status:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "0.9375rem"
    fontWeight: 400
    lineHeight: 1.4
  demo-input:
    fontFamily: "Archivo, system-ui, sans-serif"
    fontSize: "1rem"
    fontWeight: 400
    lineHeight: 1.3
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
  figure:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "clamp(2.5rem, 1.9rem + 2.2vw, 3.5rem)"
    fontWeight: 640
    lineHeight: 1
    letterSpacing: "-0.03em"
    fontVariation: "'wdth' 104"
rounded:
  key: "0.32em"
  control: "0.6rem"
  card: "14px"
  frame: "16px"
  plate: "18px"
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
  section: "clamp(3.5rem, 7vw, 6rem)"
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
  capture-frame:
    backgroundColor: "{colors.paper-2}"
    rounded: "{rounded.frame}"
---

# Design System: Kycle site

## Overview

The page is a printed keyboard quick-reference card for one chord, hold Option and press Tab. Card
stock, ink, hairline rules and keycaps set inline as legends carry every section; one spot ink, the
app icon's violet, marks what is selected or focused. The one region painted in colour is the violet
dusk plate in the hero: a small desktop of made-up windows with a working copy of the switcher over it.

Built from `public/styles-3.css`. The page refuses the dark hero with a floating screenshot and a row of
feature cards; it also refuses glow backdrops, glass cards, scroll-triggered reveals and invented proof.

## Words

The owner's rule: a sentence stays on the page only if a visitor deciding whether to download Kycle needs it
and the page's pictures, demo and controls cannot say it. Everything else goes to the README or the docs behind
one link, or away. A section is a heading, at most one short sentence, and the thing itself.

The budget: 600 words or fewer for the whole page, not counting the demo's window titles and control labels or
the footer's licence notice (about 450 since round 11, from about 1,250 by the same count); no block over 25
words; headings of six words or fewer; at most one sentence under a heading before the picture, card or list it
introduces (two only in Free and open source). No caption that says what its picture shows, and no sentence
that tells the visitor the page can do something. No facts strung with dots, no colon as a connector, no arrows
or icons on buttons and links, whole plain sentences. Each claim keeps what makes it true in few words: the speed
figures their condition and what was compared, macOS 12 or later and tested on macOS 27, the update check once a
week and scheduled checks able to be turned off. The README and the docs hold the rest: the per-style benchmark figures and
the terms of the runs (`docs/benchmark.md`), the filter options, the update check's details and the local usage
history.

## Colors

Restrained: tinted neutrals plus one spot ink, and a single committed field (the plate).

### Primary
- **Icon Violet** (#7339e0, dark #b591ff): focus rings, the lit row of the shortcut card, step numbers, the
  GET label. Never a button fill.
- **Violet Dusk** (#21114a to #40287f to #6c4dac, with a #b892f2 glow and four ridges from the app's
  illustrations in `resources/svg-illustrations`): the hero plate and the social card, nowhere else.

### Neutral
- **Card Stock** (#fcfbfe, dark #110d17): the page. Faintly violet, never cream.
- **Panel Stock** (#f4f1f9, dark #18131f): capture frames, the side note, the request line, segmented
  controls.
- **Ink** (#16121d, dark #efebf5): text, leads and the primary button.
- **Second Ink** (#574f66, dark #aaa2b9): secondary paragraphs, captions, table values; 7.5:1 and 7.8:1.
- **Rule** (#e6e1ee / #2a2433) and **Strong Rule** (#cfc7dc / #3d3549): hairlines and card edges.
- Link underlines are the text colour at 50%, full strength on hover.

### The switcher's own colours
- **Glass**: lavender in light (rgb(230 208 255 / 0.86)), violet in dark (rgb(58 35 110 / 0.8)), over a
  28px blur with 1.8 saturation, matched by eyedropper to the press-kit captures over the dusk. App Icons
  is clear glass (about 20% tint), as in the app.
- **Ring**: the macOS accent (blue #007aff light, #0a84ff dark, purple, orange, Graphite as a grey), as
  the app draws it, plus a 1px companion edge (dark on light glass, light on dark glass, both on clear
  glass) so the selection reads at 3:1 or more on any backdrop. On clear glass the dark edge is at 90%, so
  over the artwork one of the two edges holds 3:1 at every point sampled.

### Named Rules
**One spot ink.** Violet appears only where something is chosen, focused or lit, and in the plate.
**The demo keeps the app's colours.** Inside the switcher, everything comes from the app.

## Typography

Archivo (SIL OFL), one variable family used at several widths: 108% for display, 106% for headlines,
104% for titles and figures, 100% for body. The subset font covers ASCII plus a few marks; it has no en
dash or em dash, so the benchmark's range dash is drawn in CSS.
Keycap legends are drawn SVG glyphs for modifier keys, Archivo for letters, and "esc" as a word, as
Apple keyboards print it. The switcher itself uses the system font, like the app. The file name and the
update request's address are set in the system monospace (ui-monospace, SF Mono, Menlo).
The font is preloaded and set to `font-display: optional`, so it is drawn only if it is there when the page
is first laid out. It arrives with the stylesheet on any ordinary load, slow ones too; when it alone is held
up, that visit stays in the system font and nothing moves when it lands (a swap at 200% text pushed the hero's
actions below the fold), and the next page draws it from the cache.

### Hierarchy
- **Display** (680, 1.14, wdth 108). The two lines of the headline pair the keys with their action.
  "Hold ⌥" and "press ⇥" stay together. Above 600px, each key carries the symbol in its upper right
  corner and its name in the lower left. Phones keep the symbols and give the names to screen readers.
  Desktop type scales up to 60px. Below 900px tall it follows the available height, down to 40px.
  Phones use 8.25vw within the limits in the stylesheet.
- **Headline** (660, 28 to 40px, 1.12, wdth 106): section titles, at most 34ch, capped at 12vw (which only
  matters with enlarged text on a phone, where it keeps whole words on a line).
- **Title** (640, 1.125rem, wdth 104): sub-blocks and table captions.
- The hero lead scales from 17 to 19px. Section leads use 1.125rem in Ink and body
  text uses 1.0625rem in Second Ink. The demo uses 15px for hints and 16px for input
  so focusing the field on a phone keeps the page at the visitor's chosen zoom.
- **Label** (0.875rem): meta lines, captions.
- **Figures** (640, 40 to 56px, tabular lining numerals): the benchmark's two ranges, with the × in
  Second Ink. Under each, what it measures with its condition, in Ink at 580; under the first, at label size in
  Second Ink, the range at the default delay. The section's lead says what was compared; under both figures,
  at label size, only the link to how it was measured.

### Named Rules
**Keys are typography.** A key is named by a keycap, inline in the sentence, at the size of the text.
**No eyebrows, no all-caps labels, no section numbers.** Headings stand alone.

## Layout

A 72rem column with a fluid gutter (1.25 to 2.5rem), left-aligned. Paragraphs keep to about 80
characters a line (leads 37rem, body 35rem). Sections are separated by a full-width hairline and padded 3.5
to 6rem, so short sections have room around them; the styles section follows search without one. At 1440 × 900 and 1280 × 800 with default text,
the first screen includes the headline, the one-sentence lead, the download and its details, the open
switcher and the controls for style and accent. The details sit beside the download wherever 22rem
remains for them. On shorter screens the headline and the plate share the available height, down
to what twelve Titles rows of at least 24px need. At 390 × 844 all four thumbnails fit below the
two touch actions, the file details and the demo's search field.

Each section is a heading with its sentence under it, then the thing itself: a wide capture
(search), App Icons and Titles side by side at 7:5 and the same height (styles; equal columns would cut the
selected App Icons title off), a side note beside the text whose top lines up with the heading (free), steps
beside a table (install, the two tables' first hairlines level, side by side from 60em, which is 960px at the
default text size), a ruled card with one sentence on the filters under it (shortcuts), what was measured as the
lead, then two figures with their conditions under them and the link (speed), the request line (privacy), and the closing chord beside the download.
The header lists Styles, Install, Shortcuts, Privacy and Source in page order; below 861px it keeps Install
and Source, and the demo's caption carries a link to the shortcuts instead, at its end or under its words. From
601 to 899px the two style captures stack at 34rem, so their edges line up, and the App Icons crop (1.845:1,
its inset 2.95% of the frame's width) starts in the gap between two columns of icons at every width and text size.

Phones get full-width actions. The header keeps Install and Source. The demo shows four windows
at 12px or larger, two by two in Thumbnails. A single search result keeps room for the selected
title even where its picture is narrower. On a touch screen the 404 page offers only the way home (no download on a phone), and the three captures are cropped from the press kit so their
text stays readable.

No word splits and nothing scrolls sideways with Chromium's own text size at 16, 24 or 32px (100, 150 and
200%) from 320 to 1920px wide, with the script on or off: the header and controls wrap, headings are capped at
12vw and the two big headlines at 15vw, compounds (open-source, double-click, full-screen, made-up), the file
name and a link that ends a line move to the next line whole, Install's step numbers go above their steps below
14.5em, and only the file name, where no line can hold it (a phone under about 405px at 200%), breaks, at its hyphen. The second line of the headline can wrap. A header that
enlarged text wraps gets room above, between and below its rows, and a section reached from a link lands clear
of it at whatever height it has: with the script, by its measured height; without, by em media queries for
where the header takes two rows (6.75rem) or three (9.5rem). Where the header would take more than about a third
of the window's height (a short window with enlarged text: three times one row, two rows or three rows, again in em
media queries, so it holds without the script), it scrolls away with the page instead of sticking, and a section
reached from a link lands 1rem from the top.
Clicks on the page's own section links scroll smoothly (motion allowed); arriving at an address that names
a section jumps straight there.

On paper the shortcut card prints on one sheet of US Letter or A4, in two columns, under the address alone,
with the filters' sentence (its link left off, since it goes nowhere on paper) and the attribution; the
letter keys get an 8.5mm track, wide enough for each key beside its description. Its outer rule is half a
pixel heavier on paper (a shadow beside the border, since printed borders round to whole pixels), so every edge
prints as a firm line on both paper sizes.

## Elevation & Depth

Flat paper. Depth exists only where the app has it: the switcher panel and the desktop windows carry
macOS-like shadows (the front window a deeper one), and the whole Search capture carries the panel's
shadow inside its hairline frame; crops cut by their frames carry none. Keycaps have a 2px bottom edge and a 1px soft shadow.

## Shapes

Keycaps 0.32em, controls 0.6rem, ruled cards 14px, capture frames 16px, the plate 18px. The one capsule is the
demo's invitation in its status line, drawn like a macOS HUD; nothing else on the page is a pill.

## Components

### Buttons
- **Primary:** ink fill, paper text, 2.875rem high (3rem and full width on phones), 0.6rem radius,
  600 weight at wdth 104. Hover lifts the fill one step and adds a soft shadow; press scales to 0.97. The
  colours ease (150ms) only where hover exists, so a button is never seen part-way between two looks.
- **Quiet:** transparent with a Strong Rule border; hover fills with Panel Stock.
- Buttons are words only, with no icons (Download, Send to your Mac, Copy link for your Mac).
- On touch screens the primary action is "Send to your Mac" (or "Copy link for your Mac"
  where the browser has a clipboard but no share sheet; the button holds both labels, so its width is the same
  either way), and every Download is the quiet button after it (in that order in the markup too), the
  header's as well (44px tall there). It opens the share sheet; if sharing fails for any reason but the
  visitor closing it, it copies the link. For eight seconds the button's own label says how it went ("Link copied",
  "Link copied instead", "Couldn't copy the link", "Couldn't send the link"), a third label in the same place, never
  wider than "Copy link for your Mac", so the button keeps its size; screen readers hear the whole sentence from a
  status line ("Link copied. Send it to your Mac."). The notes under the buttons, with Release notes, stay in
  place, except when nothing was copied: then the line shows "On your Mac, go to kycle.app." over them for
  those eight seconds, one line in the same place, so nothing on the page moves. Before each
  Download (the hero's, Install's and the closing one) that action has a place of its own, first and as wide
  as the button's longer label (full width on phones), kept in every state, so nothing on the page moves as
  it loads: the button once the script has run and the browser can share or copy; before that, without the
  script, and where the browser can do neither, the sentence the page uses when sharing fails, "On your Mac,
  go to kycle.app." (from the first paint without JavaScript; 0.1s after the page is styled while the script
  is awaited, so a script that is on time puts its button there without the sentence ever showing).
  Download is quiet on touch screens in every state, by the stylesheet, whatever the browser can do.

### Keycaps
- White face (dark #1f1928), 1px edge with a 2px bottom, legend at 0.8em. Pressed: down 1px, bottom
  edge to 1px, legend and edge in the spot ink, at once (no transition on the way down, 80ms back up).

### Ruled cards
- Strong Rule border, 14px radius, rows split by hairlines: the shortcut card, whose rows are six words or
  fewer and each read on its own.
  A shortcut row lights in the spot ink at 16% while its key is held (at least 280ms), and its keys press
  down filled with the spot colour, legend in paper (Highlight in forced colours), so the press is plain to see. Each lit row has its
  own timer, so a row always goes out and a newer press is never cut short; ⌥⇧⇥ lights only ⇧, and letting go
  of ⌥ lights the Return row only after ⌥⇥ without Escape or S. Typing in search leaves the card alone. Side by side, the
  card's two columns share its rows, so the hairlines run straight across the divider. The card also follows its
  own width measured in its own text size, so enlarged text stacks what no longer fits side by side, as a narrower
  screen does: the two columns (where 820px puts them at the default size), then the letter keys one to a row
  in the top rows' key column, so the card keeps one indent (under 18em, which at the default size is the
  narrowest phones), then each key above its description (under 16em). Browsers without container queries
  can't measure the card, so on screens up to 820px (51.25em) they get the layout that can't clip at any text
  size: one column, each key above its description; print keeps its two columns. No word of a description runs
  past its row at any width with text at 100%, 150% or 200%.

### The demo
- A desktop of the twelve windows from the app's demo scene (`src/debug/DemoScene.swift`), with their
  real pictures from the press kit. Each carries its title in a title bar drawn over the picture's own
  (12px, the system font); the front window has coloured traffic lights, a dark title and a deep
  shadow, the others grey lights, a grey title and a light shadow. The title bar leaves room for the
  lights on the left only. On phones only the front window's title shows, because the windows overlap
  too much for the rest to read; wider, a title is hidden while anything covers or cuts part of it: a window
  above, the open switcher, the capsule (where it sits on the desktop, as on narrow plates) or the edge of the
  desktop. Without JavaScript the switcher is always open, so the windows behind it show no titles.
  Narrow screens show four windows and defer loading the other eight images. If the screen narrows
  after a switch, the chosen window stays in front. When it falls outside the shorter list, reopening
  selects the first available window. Windows are drawn
  at 0.0174 of the plate's width per point (never under 0.17px), 0.03 on phones (never under 0.135px).
- The switcher is open on arrival. It stays open until the visitor switches windows or closes it.
  The list and the selection are in the HTML. Each picture fills in as it arrives.
  While the script loads, the still retains the space for the controls. The caption describes a still
  picture until the controls work. With scripting turned off, the picture uses the space of the status
  line and the controls disappear. Download works in all three states.
- The open switcher always sits inside the stage under the status line with at least 8px to spare, at every
  width from 320 to 2560px and in every style: thumbnails are sized by the height left as well as the width,
  Titles rows give up padding before the panel grows (under 900px tall, the icon gives up size first, so each
  row is at least 24px and the ring stays 0.25em clear of the icon), and plates from 601 to 720px list the four windows a
  phone lists, two by two, with thumbnails sized by the narrower of the height and width budgets, so they
  fit with text at 200% too. Browsers without container queries get the same from 641 to 819px.
- The switcher draws Thumbnails, App Icons and Titles from one markup, with the app's icons redrawn
  from `src/debug/DemoSceneArt.swift`. The ring jumps to the selection. A switch moves the chosen
  window to the front of the desktop and to the start of the list.
- The demo only answers ⌥⇥ while its status line or at least 40% of the desktop is in view and
  focus is on the page or the hero. Touch screens, an active search and the first plain Tab leave
  this chord to the browser. Plain Tab always moves focus. A new chord starts on the window behind
  the front one. When closed, the panel appears after 100ms. Releasing Option sooner still switches.
  Shift on its own steps back. Arrows move the selection, Return switches and Escape cancels.
  During the chord a polite live region reads the selected title without moving focus.
- The search field matches part of a title or app name in the visible demo windows, ignoring case.
  It keeps their recent order. The Mac app also ranks fuzzy matches. The page handles the query
  locally and sends nothing. Matching letters in titles are underlined. The result count and selection
  follow the query, including when a resize changes the set of windows. An empty list has no
  selection. A short message gives the visitor another way to search.
- S while holding the chord or with the list focused moves focus to search. Releasing Option
  leaves the field open. Up and Down select results. Left and Right edit the query. Return switches
  when a result is selected. Clear restores the windows and keeps focus in the field. Escape returns
  to the full list, then a second Escape closes it. A click or tap on a window switches on release,
  so swiping scrolls.
- In App Icons the selected window's title has its own lane under its row of icons, as in the app, on a
  chip (white at 92%, deep violet in dark) that keeps it at 4.5:1 or more over whatever is behind it. In
  Thumbnails, where a phone under 390px (or larger text) cuts the selected title short, the same chip shows it
  whole along the bottom edge of the selected window's picture, where it covers no other window's title.
- Hover is a neutral wash on the tile (white at 42%, 22% in dark), not a second ring, so it shows over any
  icon and never reads as the selection, in any accent, Graphite included. Hover marks a window and a click
  switches to it; hover doesn't select, as in the app, where "Select windows on mouse hover" is off by default.
  The still picture (no script, or not yet) takes no hand cursor and no hover wash. Focus
  rings are drawn on :focus and removed after a click only where :focus-visible is known; the list opened by
  a click or a tap shows no ring until a key is pressed. In App Icons,
  whose glass is clear, keyboard focus rings the whole panel instead, white between two dark bands as on
  the capsule, clear of the title chip (where :has() is known). In forced colours the chosen accent is
  marked by its border, so focus adds an outline set apart from it, and on touch screens the labelled accent
  buttons keep their 44px.
- The status line and search field share the top of the desktop. The line gives a pointer, touch
  or keyboard instruction, then a count while filtering. After a switch the line names the front
  window and the field gives way to the button that opens the switcher again. On phones the button
  sits beneath the line. Its keycaps appear only when the demo answers the chord.
- Opening from the button focuses the list. The page scrolls just enough to keep the panel clear
  of the header. Keyboard navigation keeps the selection visible. Closing from the list returns
  focus to the button that opened it or the current choice in the style or accent controls.
  Changing style or accent shows the result immediately in the page's light or dark scheme.

### Captures
- Real screenshots of Kycle 1.0.0 sit on Panel Stock in a hairline frame, light or dark to match the page.
  Search is shown whole from 1000px; App Icons and Titles are crops at a size where their titles read, in frames of
  the same height that mirror each other: App Icons sits on the paper with the panel's real rounded right
  end in view and runs off the left, Titles runs off the right and bottom. Phones get tighter crops in
  14px frames: Search and Titles start at the panel's real top-left corner, 14px in, and run off the right
  and bottom; App Icons starts at the panel's real top edge, 14px down, and runs off both sides and the
  bottom (a corner would shrink the selected title past reading). The phone Search crop moves the search
  field to the middle on its own outline, so no seam shows, and carries on up to 899px at 34rem, the style
  captures' width there. From 900 to 999px, above the full-width Styles grid, the Search frame fills the column with
  a crop of the whole-panel picture whose right edge always falls in the gap between the third and fourth windows,
  so the field and three titles are whole (their text 12.5px or more); the frame keeps one height and the picture
  runs off its bottom, through the panel's empty foot, near 999px. From 1000 to 1099px the whole panel shows 1rem
  from the frame's sides and 1.5rem from its top and bottom (910px wide at 1024px). The section's height moves by
  58px at most across 600 to 1200px at the default text size. A changed image gets a new file name, because
  images are cached for a week.

## Do's and Don'ts

- Do keep each sentence to what a visitor deciding to download needs and the pictures can't say (Words, above).
- Do state every number with its condition, next to it, in few words.
- Do say once that the demo's windows are made up.
- Don't put icons or arrows on buttons and links, string facts with dots, or use a colon as a connector.
- Don't load anything from another server; `_headers` blocks it.
- Don't draw a real app's icon or use its name, and don't use AltTab's logo.
- Don't animate selection changes, the panel or the windows.
- Don't intercept plain Tab, or ⌥⇥ once the visitor has used Tab to move around the page.
