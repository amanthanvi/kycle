---
name: Kycle site
description: Kycle for Mac with a working switcher, launch film and keyboard reference
colors:
  paper: "#fcfbfe"
  paper-2: "#f4f1f9"
  ink: "#16141c"
  ink-2: "#595663"
  rule: "#e6e1ee"
  rule-2: "#cfc7dc"
  spot: "#6834cf"
  spot-ink: "#6328d0"
  paper-dark: "#100f14"
  paper-2-dark: "#1b1921"
  ink-dark: "#f7f6fb"
  ink-2-dark: "#b0aebc"
  rule-dark: "#2b2932"
  rule-2-dark: "#433e50"
  spot-dark: "#b591ff"
  spot-ink-dark: "#c4a6ff"
  glass-light: "rgb(245 241 255 / 0.76)"
  glass-dark: "rgb(31 24 58 / 0.74)"
  search-field: "rgb(20 11 40 / 0.48)"
  search-prompt: "#e5d9ff"
typography:
  display:
    fontFamily: "Archivo, ui-sans-serif, system-ui, sans-serif"
    fontSize: "min(clamp(3.3rem, 5.9vw, 5rem), 12.65vw)"
    fontWeight: 630
    lineHeight: 1.045
    letterSpacing: "-0.04em"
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
    fontSize: "clamp(1.0625rem, 1.46vw, 1.25rem)"
    fontWeight: 400
    lineHeight: 1.75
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
rounded:
  key: "0.32em"
  control: "0.6rem"
  card: "14px"
  frame: "16px"
  plate: "clamp(16px, 2vw, 24px)"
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
    height: "3rem"
    padding: "0.55rem 1.3rem"
  button-quiet:
    backgroundColor: "transparent"
    textColor: "{colors.ink}"
    rounded: "{rounded.control}"
    height: "3rem"
    padding: "0.55rem 1.3rem"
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

# Kycle for Mac

## First screen

Center one question the product answers, which window to choose. Show the Option and Tab keys
at reading size in the instruction. A visitor can download, watch the film or use Kycle’s switcher
right there. Keep the demo open on arrival. The first interaction belongs to the visitor.

Use self-hosted Archivo for the page and the Mac system face inside the simulated desktop. Keep
the main column at 70rem with shared edges for the navigation, desktop, shortcut reference and
install instructions. Balance the title across two lines on phones. Use thin rules for the rows
of keys and permissions. Let the operating system choose light or dark mode.

## Artwork and motion

The violet of Kycle’s icon appears in the twilight lake, the keycap render and the focus indicator.
The switcher itself has a translucent panel and the app’s four selection colours. Keep background
windows hidden when the switcher is open so its titles are readable. Reveal the desktop in its
current stacking order when a visitor picks a window. Never delay the selection ring for animation.

The poster, web film and social image use the Blender composition. The window contents are fictional.
The film serves locally on demand with native controls, optional captions and a visible credit.
“Try the search” takes the viewer straight to the demo with the film’s query selected for editing.
The film link also works without scripting. Respect reduced motion for in-page scrolling.

## Reading order

1. Open with the shortcut and interactive demo. Offer to send the link to a Mac on touch screens.
2. Show the S key and the App Icons and Titles captures. The buttons return to the demo, select
   the view and put focus on the chosen control. Search preselects "launch" for replacement.
3. Keep the printable keyboard reference and filters together. Show installation steps beside
   the permissions, including the difference between required and optional access.
4. Group licence, privacy, AltTab migration and performance details under About Kycle. Preserve
   fragment URLs. State what was measured, which code was compared and the delay setting.
5. End with the icon, download, current version and licence notice.

## Writing

Use sentence case and the same setting names as the app. Keep explanations short. Keep the
page under 600 words, excluding legal notices, window contents and controls. Avoid claims about
all windows, unqualified speed comparisons, analytics or support for untested macOS releases.
Use a consistent label for each action. The interface must still explain Kycle and provide the
download when JavaScript is unavailable.

## Interaction details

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
  desktop. With JavaScript disabled the switcher stays open as a still.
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
