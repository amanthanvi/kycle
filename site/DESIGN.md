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

Built from `public/styles-2.css`. The page refuses the dark hero with a floating screenshot and a row of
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
- **Display** (680, 36 to 60px, 1.14, wdth 108): the hero headline with keycaps inline; "Hold ⌥" and
  "press ⇥" never break from their key, and up to 384px and from 560px "to see" stays together, so no line ends on
  "to" (between, at most widths, that would cost a third line). The page ends on the same chord at the same size.
- **Headline** (660, 28 to 40px, 1.12, wdth 106): section titles, at most 34ch, capped at 12vw (which only
  matters with enlarged text on a phone, where it keeps whole words on a line).
- **Title** (640, 1.125rem, wdth 104): sub-blocks and table captions.
- **Lead** (1.125rem, Ink) then **Body** (1.0625rem, Second Ink): a lead is never lighter than what follows.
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
to 6rem, so short sections have room around them; the styles section follows search without one. The first
screen at 1440 × 900 holds the headline, the one-sentence lead, the download with its file name and size, and
the whole plate; the style and accent controls start just below it. The hero's lines are short, and the room
they leave is given to space around them (more above the headline, between the lead and the buttons, and above
the demo), so the plate's top is where it was when they were longer: 431px at 1440 × 900, 402 at 1280 × 800,
441 at 768 × 1024 and 564 at 390 × 844. The download's details sit beside its button in two lines wherever 22rem
is left for them; where their lines need more than is left, they wrap there rather than dropping below the
buttons. On desktop screens under 900px tall (what
most Macs give a browser window) the hero's top padding and the space above the demo shrink and the plate gives
up height, with the switcher sizing itself from it, down to what twelve Titles rows of at least 24px need (about
24.6rem with a mouse or trackpad, 25.4rem on touch screens, whose status line is taller): with a mouse or
trackpad the whole plate shows with 9px to spare at 1512 × 870 and 1470 × 840 and 2 to 4px at 1440 × 800 and
1280 × 800, and at 1366 × 768 its bottom 30px fall below the fold (on touch screens 8 to 10px at 1440 × 800 and
1280 × 800, and 42px at 1366 × 768). Each section is a heading with its sentence under it, then the thing itself: a wide capture
(search), App Icons and Titles side by side at 7:5 and the same height (styles; equal columns would cut the
selected App Icons title off), a side note beside the text whose top lines up with the heading (free), steps
beside a table (install, the two tables' first hairlines level, side by side from 60em, which is 960px at the
default text size), a ruled card with one sentence on the filters under it (shortcuts), what was measured as the
lead, then two figures with their conditions under them and the link (speed), the request line (privacy), and the closing chord beside the download.
The header lists Styles, Install, Shortcuts, Privacy and Source in page order; below 861px it keeps Install
and Source, and the demo's caption carries a link to the shortcuts instead, at its end or under its words. From
601 to 899px the two style captures stack at 34rem, so their edges line up, and the App Icons crop (1.845:1,
its inset 2.95% of the frame's width) starts in the gap between two columns of icons at every width and text size.

"Build it from source" is a plain link beside the buttons. Phones get their own composition: full-width
actions with that link under them, the header keeps Install and Source, the demo shows four windows at 12px or larger (two by two in
Thumbnails, in two columns as wide as their pictures, so the glass hugs them), captions talk about tapping,
the 404 page offers only the way home (no download on a phone), and the three captures are cropped from the press kit so their
text stays readable.

No word splits and nothing scrolls sideways with Chromium's own text size at 16, 24 or 32px (100, 150 and
200%) from 320 to 1920px wide, with the script on or off: the header and controls wrap, headings are capped at
12vw and the two big headlines at 15vw, compounds (open-source, double-click, full-screen, made-up), the file
name and a link that ends a line move to the next line whole, Install's step numbers go above their steps below
14.5em, and only the file name, where no line can hold it (a phone under about 405px at 200%), breaks, at its hyphen. "Hold ⌥" and "press ⇥" never break; "to see your open windows" may. A header that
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
  of ⌥ lights the Return row only after ⌥⇥ in the same hold with no esc since, as only then does it switch. Side by side, the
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
  desktop. Without JavaScript the switcher is
  always open and names every window, so the windows behind it show no titles. Every window that can come to the front sits where its whole title
  shows, from 320px up; on phones that is the four windows the switcher lists there. Windows are drawn
  at 0.0174 of the plate's width per point (never under 0.17px), 0.03 on phones (never under 0.135px).
  The desktop stays hidden (not only transparent, so nothing in it can take focus) until its pictures
  have decoded, so it never shows empty frames, and until then the status line says "Loading the demo…". A
  style, an accent or the ⌥⇥ chord chosen before then shows the switcher at once over the bare dusk (names
  and icons are there; thumbnails fill in as their pictures arrive), and once it closes the windows are drawn
  as they are, a window still without its picture as its title bar on a blank body. Before the script has
  run, the plate is the same bare dusk, with the status line's band and the controls' room (and on touch
  screens the hero's place for sending the page to a Mac, see Buttons) already kept, so nothing moves when it
  takes over. If it hasn't taken over 1.5s after the page has arrived (4s after the first paint where :has()
  is missing), because it was blocked, failed or is very slow, the still picture the page shows without
  JavaScript fades in with that page's caption. The still keeps the controls' room under the plate, so nothing
  under the demo moves whether the script comes late or is blocked: beside the caption the room stays empty, and
  where the two stack the caption moves up into it and the room is left under the caption. The page without
  JavaScript (whose stylesheet holds up its first paint, so it is never anything else) keeps no room: its
  caption sits right under the picture. The caption's two texts ("The windows are made up." and "A still
  picture of made-up windows.", short enough that the link fits beside either on one line from 390px) share one place as wide and tall as the longer, and its link to the
  shortcuts sits outside them, so the caption keeps one shape and the link keeps keyboard focus through both
  hand-overs. A script that arrives after that takes the
  still over where it stands: the switcher stays open, the controls appear, and the intro is skipped for that
  visit. An ordinary load, throttled or not, never shows the still. The script waits for the stylesheet as the
  first paint does, so it has usually run before anything is drawn; if a frame is painted first, it is the bare
  dusk with every room kept, so nothing moves and nothing changes colour.
- The open switcher always sits inside the stage under the status line with at least 8px to spare, at every
  width from 320 to 2560px and in every style: thumbnails are sized by the height left as well as the width,
  Titles rows give up padding before the panel grows (under 900px tall, the icon gives up size first, so each
  row is at least 24px and the ring stays 0.25em clear of the icon), and plates from 601 to 720px list the four windows a
  phone lists, two by two, with thumbnails sized by the narrower of the height and width budgets, so they
  fit with text at 200% too. Browsers without container queries get the same from 641 to 819px.
- The switcher draws Thumbnails, App Icons and Titles from one markup, with the app's icons redrawn
  from `src/debug/DemoSceneArt.swift`. No animation anywhere: the panel appears 100ms after ⌥⇥, the
  ring jumps, and letting go brings the chosen window to the front.
- It answers the real chord only while the demo is on screen (the middle of the capsule, where its keycaps sit,
  in view below the header, or 40% of the plate) and focus is on the page or the hero, never plain Tab, never on
  a touch screen, and stops after the first plain Tab. The same test decides whether the capsule shows the chord's keycaps, so
  they show exactly where the chord works; without them it says only "Try it", in the same place and size. Every chord starts from the window behind the front one, even when
  the panel is already open. ⇧ on its own steps back, and ⇥ does nothing while ⇧ is held, as in the app; Arrows move the selection, Return switches, esc closes
  and returns focus to the capsule (or the control that opened the switcher), scrolled clear of the sticky
  header. The capsule is the button that takes focus; a click anywhere on the closed desktop opens the
  switcher too. Click and tap act on release, so a swipe scrolls. Focus stays outside the list during
  the chord, so the selected window's title is read out from a polite live region as it changes.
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
- The line across the top of the plate (at least 60px high; 72px on touch screens, 58px on phones; it grows
  with enlarged text, and the stage moves down with it) reports a switch the visitor made ("…is in front.") on the left, and is empty at rest before one (the window
  in front shows itself, so the line would only label the picture; the empty band reads as the menu bar it stands for),
  and, while the switcher is closed, a capsule at its right end invites a try: the ⌥ and ⇥ keycaps and
  "Try it", or "Tap to open the switcher" on touch screens. It keeps the keycaps' room when they go (8.9em at
  least, "Try it" centred), so it never changes size or place. Up there it never covers a window and is on
  the first screen wherever the plate's top is; the status text keeps clear of it. On phones (plates up
  to 600px wide) the capsule is centred under the line instead, with as much air above it, to the line's
  words, as below it, to the windows (15 and 16px), on bare dusk above the four windows a phone can switch to
  (no window starts above 16% of the stage there). It is dark and translucent (white text at 7:1 or more over what is behind it): 40px high with
  15px text and 10px from the plate's top and right edges, or 48px with 16px text and 12px on touch screens,
  so its focus ring is always whole. It goes while the switcher is open, when the line says how to use it
  from where focus is ("Click a window to switch to it." until the window list has focus, then "Click a
  window, or use the arrow keys. ↩ switches, esc closes."; on touch screens "Tap a window to switch to it."
  unless a keyboard put focus in the list; opened by the ⌥⇥ chord, on any screen, "Press ⇥ to move along,
  and let go of ⌥ to switch."), and comes back
  600ms after a switch, so the window that came forward is seen first (at once if it has keyboard focus).
  If the plate is already in view when the demo is ready, it stays back until after the intro, so it never
  shows for a second and vanishes; a capsule already showing (on phones, where the demo is scrolled to)
  stays through the lead-in and goes only when the intro opens the switcher. It comes back at once if the
  visitor stops the intro or scrolls the plate away before it starts. Keys that move the selection, the chord's
  steps included, keep the selected window in view, clear of the header, and so does a rotation or other change of width
  while the capsule or the list has keyboard focus (the selection first moves to a window still shown). Opening from
  the capsule (a tap, a click, ↩ or Space) where the panel would open partly out of view scrolls by the least that
  shows the whole panel (its top under the header where it is taller than the room). The intro never scrolls the page, and closing from the list returns focus to the style or accent checked now.
  Style and accent controls sit under the plate; the panel follows the page's light or dark scheme.
- The one authored motion: once the desktop is ready and the plate is half in view (95% on plates up to
  600px wide), motion allowed, after 1.2s the headline's keys press themselves: the panel at 100ms, ⇥ steps
  at 0.8s and 1.5s, and letting go at 2.4s brings the chosen window to the front. Meanwhile the line
  describes rather than instructs ("⌥ is held. Each ⇥ selects the next window; letting go switches to
  it."; on touch screens "On a Mac you hold ⌥, and each ⇥ selects the next window."). Before and after it, the
  line is empty. It plays once, and not at all if the visitor has already used
  the demo; any key, press or focus in the demo from the visitor stops it for good, as does a click
  anywhere in the 1.2s before it. Visibility is checked again as it starts, and if less than half the
  plate stays in view it stops where it is, without switching. With reduced motion or without JavaScript the switcher is shown open and
  still (turning reduced motion on while the closed capsule has keyboard focus opens it with focus on the
  list, and scrolls the selected window into view if the capsule sat at the foot of the screen); without JavaScript the caption calls it a picture.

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
