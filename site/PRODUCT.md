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

Kycle is a window switcher for macOS: hold a shortcut, see every open window as a thumbnail, an app
icon or a title, move the selection, release to focus it. It is free and open source (GPL-3.0), a fork
of AltTab 11.10.2, and exists so that every feature stays free. Success for the site: a visitor
understands what it does in one screen, trusts it enough to grant Accessibility, and downloads it.

## Positioning

Every feature included with no paid tier, trial, licence key or account, under GPL-3.0; no telemetry,
the only network request is the update check; measured faster than the code it started from with
200 windows open. Not affiliated with or endorsed by AltTab.

## Operating Context

Installed from a `.tar.xz` on GitHub releases (about 2.5 MB), moved to Applications, granted
Accessibility (required) and Screen Recording (only for thumbnails). Used hundreds of times a day for
under a second each time; configured once in Settings.

## Capabilities and Constraints

Three styles (Thumbnails, App Icons, Titles), light and dark, search by typing, up to nine shortcut
sets, per-shortcut filters, window actions from the switcher (close, minimize, fullscreen, hide, quit),
drag a file onto a thumbnail, imports AltTab's settings on first launch. Signed and notarized,
Apple silicon and Intel, macOS 12 or later, tested on macOS 27 only.

## Brand Commitments

- Name: Kycle. App icon: `assets/icon.svg` (violet gradient #B56BFF to #5A1DC2, two cards, a cycle arrow).
- The offset ring: what is chosen gets an accent ring with a gap, 3pt wide, 3pt out.
- The violet dusk: illustrations sit on a dusk in the icon's violet, with fictional apps drawn as plain
  geometry ("Browser", "Lists"). Never draw a real app's icon or use its name.
- Violet lives in artwork, not in controls (the app's rule; the site may use it more freely as a field).
- Never use AltTab's logo or icon, never mock AltTab.
- Copy follows pstack-unslop: no em dashes, sentence case, plain words, facts and numbers over feelings.

## Evidence on Hand

- Benchmark: 200 windows, switcher's own work to appear 5 to 7x faster than AltTab 11.10.2's code,
  search 3 to 6x; little gain with a handful of windows; the 100 ms "Show after" delay is unchanged
  (release notes v1.0.0, docs/benchmark.md for method).
- Captures with placeholder windows in `/tmp/kycle-ring-qa/shots/`; real press kit expected in
  `/Users/amanthanvi/.t3/projects/kycle/build/press-kit/`.
- No testimonials, user counts, awards or press exist. Do not invent any.

## Product Principles

1. Say what it does with a fact or a number.
2. Show the real app, or a demo labelled as a demo.
3. Free means every feature, and say so plainly.
4. The site keeps the app's promise: no trackers, no third-party requests.

## Accessibility & Inclusion

WCAG AA contrast, keyboard reachable, visible focus, reduced motion respected, readable and
downloadable without JavaScript.
