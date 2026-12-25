<p align="center">
  <img src="assets/icon.svg" width="96" height="96" alt="">
</p>

<h1 align="center">Kycle</h1>

<p align="center">
  A free, open-source window switcher for macOS.<br>
  Hold a shortcut, see your windows, release on the one you want.
</p>

<p align="center">
  <a href="https://github.com/amanthanvi/kycle/releases/latest"><strong>Download Kycle 1.0.3</strong></a><br>
  <sub>macOS 12 or later · Apple silicon and Intel · 2.5 MB · signed and notarized</sub>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/switcher-thumbnails-dark.png">
    <img src="docs/images/switcher-thumbnails-light.png" width="800" alt="The Kycle switcher showing twelve open windows as thumbnails, with a blue ring around the selected one">
  </picture>
</p>

## What it does

`cmd+tab` switches apps. Kycle switches windows. Hold `option`, press `tab` to step through your windows, and release `option` to bring the selected one forward.

- **Search.** Press `S` to filter by window title or app name.
- **Window actions.** Press `W` to close, `M` to minimize or restore, `F` to toggle fullscreen, `H` to hide or show the app, or `Q` to quit it.
- **More shortcuts.** `option` plus the key above `tab` shows only the current app's windows. Add up to nine, each with its own filters.
- **Any input.** Use `tab`, the arrow keys, or a click. Turn on vim keys or trackpad swipes in Settings.
- **Fast.** With 200 windows, warm opens reach first frame 5.4 to 6.9 times faster than Kycle's pre-optimization code at 0 ms delay, and 1.3 to 1.5 times faster at the default 100 ms delay with search. See the [benchmark](docs/benchmark.md#results).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/switcher-search-dark.png">
    <img src="docs/images/switcher-search-light.png" width="800" alt="Search in the switcher: the query &quot;launch&quot; narrows twelve windows to four, with the match highlighted in each title">
  </picture>
</p>

### Three styles

| App Icons | Titles |
|---|---|
| <img src="docs/images/switcher-app-icons.png" alt="The switcher in the App Icons style: one large icon per window, with the selected window's title below it"> | <img src="docs/images/switcher-titles.png" alt="The switcher in the Titles style: a list of window titles with small app icons"> |

Thumbnails, shown at the top, previews each window. App Icons and Titles need no Screen Recording permission. Each style has light, dark, and system themes and Small, Medium, Large, and Auto sizes. Screenshots show Kycle 1.0.0.

<details>
<summary>What you can customize in Settings</summary>

- Up to nine shortcuts, each with its own keys and filters for apps, Spaces, screens, and windows under the cursor.
- Show, hide, or move to the end any minimized, hidden, or fullscreen windows and windowless apps.
- Sort by recent focus, creation, name, or Space.
- On release, focus the window, keep the switcher open, or open search.
- Trackpad swipe, vim keys, haptics, window previews, and cursor-follows-focus.
- Custom keys for each window action, and drag-and-drop of files or links onto a window to open them in that app.
- Style, size, theme, title truncation, screen placement, animations, and show delay.
- Per-app exceptions, menu bar icon, launch at login, language, and update checks.

</details>

## Install

1. Download `Kycle-1.0.3.tar.xz` from the [latest release](https://github.com/amanthanvi/kycle/releases/latest) and double-click it to unpack.
2. Move Kycle to Applications and open it.
3. Grant permissions in System Settings > Privacy & Security.

| Permission | Needed for |
|---|---|
| Accessibility, called "Device Control and Data Access" on macOS 27 | Required. Lets Kycle list, focus, close, and minimize windows and detect your shortcuts. |
| Screen Recording | Optional. Lets Kycle capture window images for the Thumbnails style and previews. |

Kycle lives in the menu bar, starts at login, and checks for updates weekly. You can change all three in Settings.

Coming from AltTab? Kycle imports your compatible settings on first launch, leaves AltTab's files alone, and restores choices its trial expiry reset. It also offers to quit a running AltTab so the shortcuts don't clash.

Kycle supports macOS 12 and later. We test on macOS 27, so please [open an issue](https://github.com/amanthanvi/kycle/issues) if an older version breaks.

## Free, with everything included

- Licensed under [GPL-3.0](LICENCE.md). Use, study, change, and share it.
- No paid tier, trial, licence key, or account.
- Every feature ships free, including search, the App Icons and Titles styles, Auto size, extra shortcuts, and opening search on release, which AltTab 11.10.2 puts in its paid [Pro tier](https://alt-tab.app/pricing).

## Privacy

Kycle sends no usage data, settings, or window details off your Mac. It has no telemetry, analytics, or third-party crash reporting.

- **Update checks.** The bundled [Sparkle](https://sparkle-project.org) framework checks GitHub releases. Kycle turns off Sparkle's system profile, so GitHub sees only standard request details such as your IP address and a user agent with the Kycle and Sparkle versions.
- **Bug reports.** "Create GitHub issue" opens a pre-filled issue and copies a debug profile to your clipboard for you to paste or not. It holds Kycle settings, app and window counts, macOS and hardware details, and any startup recovery log.
- **Usage timestamps.** `com.amanthanvi.kycle.usage.plist` and `com.amanthanvi.kycle.usage.recent.plist` in `~/Library/Preferences/` store when you opened the switcher or started a search, for About stats and hints. They never hold titles, app names, or queries, and Kycle drops entries older than 365 days.
- **Startup recovery.** If Accessibility or input setup fails, Kycle writes a small state file and a 100-line log to `~/Library/Application Support/com.amanthanvi.kycle/`. Neither records your windows or apps.

## Where Kycle comes from

Kycle is a GPL-3.0 fork of [AltTab](https://github.com/lwouis/alt-tab-macos) 11.10.2 by Louis Pontoise and contributors. The AltTab project has no affiliation with Kycle and does not endorse it. When AltTab added a paid Pro tier, Kycle forked 11.10.2 and removed the licence checks, trial, and upgrade prompts. It adds its own name, icon, faster switcher, and reorganized Settings. The source keeps "AltTab" in file names, type names, and comments so upstream fixes merge cleanly.

## Build from source

You need `git` and Xcode. Kycle builds and tests with Xcode 27.2.

```sh
git clone https://github.com/amanthanvi/kycle.git
cd kycle
scripts/codesign/setup_local.sh
xcodebuild -project alt-tab-macos.xcodeproj -scheme Debug -configuration Debug -derivedDataPath DerivedData
```

`setup_local.sh` creates a one-time self-signed certificate so macOS keeps your permission grants across rebuilds. The app lands in `DerivedData/Build/Products/Debug/`. Run unit tests with `ai/test.sh`.

Read [docs/contributing.md](docs/contributing.md) before changing code, [docs/releasing.md](docs/releasing.md) for release builds, and [SECURITY.md](SECURITY.md) to report a vulnerability.

## Licence and credits

Kycle uses the [GNU General Public License v3.0](LICENCE.md). [NOTICE.md](NOTICE.md) has the modification notice and attribution.

Kycle builds on the work of Louis Pontoise, the [AltTab contributors and translators](docs/contributors.md), and the libraries in [docs/acknowledgments.md](docs/acknowledgments.md). "AltTab" names the upstream project and appears here only to say where Kycle comes from.
