# Product

<!-- impeccable:product-schema 1 -->

Scope: the kycle.app marketing site in `site/`. Inferred from the owner's written brief and the
repository (README.md, NOTICE.md, SECURITY.md, docs/design-direction.md, docs/benchmark.md, the
v1.0.0 release notes); no interview was possible (this was built by a delegated agent). Items marked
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

Updates and privacy. The site says only this: no telemetry; Kycle checks GitHub for updates once a
week (the interval is fixed, `SUScheduledCheckInterval` 604800 in `Info.plist`), and scheduled checks can be turned off; the request itself; and this site has no
analytics either, with a link to the README's Privacy section, which holds the rest. As the README states it:
nothing about use leaves the Mac. By default Sparkle checks GitHub once a week and asks before installing; an optional mode downloads and
installs updates on its own; with scheduled checks off, manual checks remain, and starting a bug report
checks unless a check is running or has finished since Kycle launched (`src/secondary-windows/FeedbackWindow.swift`). Updates
download from GitHub, which redirects the appcast request to its file host
(release-assets.githubusercontent.com). "Create GitHub issue" opens GitHub in the browser with as much of the
report's title and text as fits in the address (`src/secondary-windows/FeedbackIssueUrl.swift` clips both), so GitHub receives it before the visitor submits.
The app keeps timestamps of switcher and search use for the counts in its About window and its shortcut
hints, and removes entries older than a year when it starts (`src/util/UsageStats.swift`). The site says it
has no analytics either; that holds only with Cloudflare's injected Web Analytics turned off before a deploy
(`site/README.md`).

## Brand Commitments

- Name: Kycle. App icon: `assets/icon.svg` (violet gradient #B56BFF to #5A1DC2, two cards, a cycle arrow).
- The offset ring: what is chosen gets an accent ring with a gap, 3pt wide, 3pt out.
- The violet dusk: illustrations sit on a dusk in the icon's violet, with fictional apps drawn as plain
  geometry ("Browser", "Lists"). Never draw a real app's icon or use its name.
- Violet lives in artwork, not in controls (the app's rule; the site may use it more freely as a field).
- Never use AltTab's logo or icon, never mock AltTab.
- Copy follows pstack-unslop: no em dashes, sentence case, plain words, facts and numbers over feelings.
  Spelling follows the README: "licence" (noun), "color", "minimize", "notarized".

## Evidence on Hand

- Benchmark (pull request #18; `docs/benchmark.md#results` and the README after the docs pull request #25):
  200 synthetic windows, every other preference at its default, against Kycle's code before the speed-up
  (raw output: `comparison` → scenario → `cand` → metric → `ratioMedian`). First frame with "Delay before the
  switcher appears" at zero and no search typed (`@0/nosearch`): 5.45 in Thumbnails, 6.14 in App Icons,
  6.92 in Titles (the page says 5-7x). The default scenarios (100 ms delay, each run
  also types a search): first frame 1.49 in Thumbnails, 1.44 in Titles, 1.34 in App Icons (the page says
  1.3 to 1.5 times at the default 100 ms delay); search keystroke to filtered frame 1.97 in App Icons, 3.31 in
  Thumbnails, 5.83 in Titles (2.0, 3.3 and 5.8, rounded to 2-6x). The setting's label in the app is
  "Delay before the switcher appears"; nothing in the app calls it "Show after". Each figure is a ratio of
  medians of the warm opens. On the first open after launch the first frame gained less in all three styles
  (1.3 to 1.4 with no delay and no search, 1.1 to 1.2 at the default delay), while App Icons' search gained
  more (2.97 against 1.97), as `docs/benchmark.md` and the README say. The page keeps each figure's
  condition beside it, and its lead says what was measured (repeat opens against Kycle's own earlier code, with
  200 synthetic windows), with the link to how it was measured under the figures; the rest of the terms (that
  the filter figures come from the default-delay runs, the only ones that typed a search) are in `docs/benchmark.md`. The faster
  build measured was commit 224d5218, 15 commits before the v1.0.0 tag (`apps` in the raw output), so the page
  never ties the figures to a version.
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
   controls can't say it; 600 words or fewer for the page, no block over 25 (DESIGN.md, Words).

## Accessibility & Inclusion

WCAG AA contrast, keyboard reachable, visible focus, reduced motion respected, readable and
downloadable without JavaScript.
