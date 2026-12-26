# Product

<!-- impeccable:product-schema 1 -->

Scope: the kycle.app marketing site in `site/`. Written from the repository's documents; items marked
(inferred) were not confirmed by the owner.

## Platform

web

## Stack

Delegated: plain static HTML and CSS with one small script, no build step, served by Cloudflare Pages.

## Users

Mac users who keep many windows open and switch between them all day: developers, designers,
writers. Two groups arrive (inferred): people who already use AltTab and met its paid Pro tier, and
people who find macOS's own cmd+tab (one icon per app, no windows) too coarse.

## Product Purpose

Kycle is a window switcher for macOS: hold a shortcut, see your open windows as thumbnails, app
icons or titles, move the selection, release to focus it. Where the Mac's own cmd+tab moves between
apps, Kycle moves between windows. It is free and open source (GPL-3.0), a fork
of AltTab 11.10.2, and exists so that every feature stays free. Success for the site: a visitor
understands what it does in one screen, trusts it enough to grant Accessibility, and downloads it.

## Positioning

Every feature included with no paid tier, trial, licence key or account, under GPL-3.0; no telemetry,
and Kycle talks to GitHub only for updates; measured faster than Kycle's code before the speed-up,
with 200 synthetic windows. Not affiliated with or endorsed by AltTab.

## Operating Context

Installed from a `.tar.xz` on GitHub releases (about 2.5 MB; the site's `/download` redirects to it),
moved to Applications, granted Accessibility (required) and Screen Recording (only for window
pictures). Used hundreds of times a day for under a second each time; configured once in Settings.
Visitors on phones cannot install it, so the site offers to send the page to their Mac.

## Capabilities and Constraints

Three styles (Thumbnails, App Icons, Titles), light and dark, search by window title or app name, up
to nine shortcuts in all, the two defaults among them (the second default uses the key above Tab,
backtick on a US layout; Settings calls them "Shortcut 1" to "Shortcut 9", and the page says "shortcut"),
per-shortcut filters (apps: all apps, the active app, every other app, only the windows under the pointer,
or every window of the app under the pointer, per `AppsToShowPreference`; screens: all screens or the screen showing Kycle; minimized and hidden windows and
apps with no windows: shown, shown at the end or left out; full-screen windows: shown or left out), window
actions from the switcher (close, minimize, fullscreen, hide, quit), drag a file onto a thumbnail, and on
first launch imports the AltTab settings it supports (restoring a choice AltTab's trial switched off, if
the visitor left that setting alone). Thumbnails shows each window's app icon until Screen Recording is
granted. Some kinds of window are left out of the switcher, so the site says "your
open windows", not "every window". Signed and notarized, Apple silicon and Intel, macOS 12 or later,
tested on macOS 27 only.

Updates and privacy. The site links to the update feed and the README’s Privacy section.
It states that Kycle has no telemetry and the site has no analytics. Visitors can turn off
scheduled update checks. The weekly interval comes from `SUScheduledCheckInterval` in
`Info.plist` (604800 seconds). For the rest, including the check a bug report can start, see the README's
Privacy section, `SECURITY.md` and `SUPPORT.md`.

## Brand Commitments

- Name: Kycle. App icon: `assets/icon.svg` (violet gradient #B56BFF to #5A1DC2, two cards, a cycle arrow).
- The offset ring: what is chosen gets an accent ring with a gap, 3pt wide, 3pt out.
- The violet dusk: illustrations sit on a dusk in the icon's violet, with fictional apps drawn as plain
  geometry ("Browser", "Lists"). Never draw a real app's icon or use its name.
- Violet lives in artwork, not in controls (the app's rule; the site may use it more freely as a field).
- Never use AltTab's logo or icon, never mock AltTab.
- Copy: no em dashes, sentence case, plain words, facts and numbers over feelings.
  Spelling follows the README: "licence" (noun), "color", "minimize", "notarized".

## Evidence on Hand

- Benchmark: [`docs/benchmark.md`](../docs/benchmark.md#results). The page may say 5 to 7 times faster to first
  frame with the delay off and no search, 1.3 to 1.5 times at the default 100 ms delay, and 2 to 6 times for a
  filtered search (from the default-delay runs, the only ones that typed a search). Always say beside them that
  they compare repeat opens with Kycle's own earlier code, with 200 synthetic windows. Never tie them to a version:
  the faster build measured was commit 224d5218, 15 commits before the v1.0.0 tag.
- Pictures: the press kit of Kycle 1.0.0 (stills, hero and clips of the fictional demo scene in
  `src/debug/DemoScene.swift`), kept outside the repository in the project's build folder
  (`build/press-kit/`). Everything in `site/public/img/win` and `site/public/img/shots` is cut from it.
- No testimonials, user counts, awards or press exist. Do not invent any.

## Product Principles

1. Say what it does with a fact or a number.
2. Show the real app, or a demo labelled as a demo.
3. Free means every feature, and say so plainly.
4. The site keeps the app's promise: no trackers, no third-party requests.
5. Few words: a sentence stays only if a visitor deciding to download needs it and the pictures, demo and
   controls can't say it; 600 words or fewer for the page, no block over 25 (DESIGN.md, Writing).

## Accessibility & Inclusion

WCAG AA contrast, keyboard reachable, visible focus, reduced motion respected, readable and
downloadable without JavaScript.
