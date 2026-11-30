<img src="assets/icon.svg" width="64" height="64" alt="">

# Kycle

Kycle is a window switcher for macOS. It replaces the one-line `cmd+tab` list with a window-level switcher: hold a shortcut, see every open window (with a live thumbnail, an app icon, or just a title), pick one, and release to focus it.

Kycle is free and open source, under the GNU General Public License v3.0. Every feature is available to everyone.

## Why this fork exists

Kycle is a fork of [AltTab](https://github.com/lwouis/alt-tab-macos), created by Louis Pontoise and its contributors and released under GPL-3.0. Kycle is based on AltTab 11.10.2. It is not affiliated with or endorsed by the AltTab project.

AltTab has added a paid "Pro" tier with a trial, and features that used to be free now sit behind it. That is its maintainer's decision to make, and the GPL licence is what lets this fork exist. Kycle starts from AltTab 11.10.2, removes the licence checks, trial and upgrade prompts, and commits to staying free.

## The commitment

- Free and open source under GPL-3.0. Kycle will not add paid tiers, and the licence keeps every released version free. See [LICENCE.md](LICENCE.md).
- Every feature is included. The features AltTab gates behind Pro (search in the switcher, the App Icons and Titles styles, Auto size, additional shortcut sets, and the search-on-release shortcut mode) are simply part of Kycle.
- No paid tier, no trial, no licence keys, no account.
- No telemetry and no third-party crash reporting.

The app contains no networking code of its own. The only network activity is the update check, which the bundled [Sparkle](https://sparkle-project.org) framework makes against this repository's GitHub releases. It sends nothing beyond the request itself, so GitHub sees your IP address, the app's name and the Kycle and Sparkle versions. By default it runs weekly, and downloads an update only when you accept one; you can turn automatic checks off in Settings. It also runs at most once per session when you start a bug report from the feedback window, even with automatic checks off, so that you are not reporting a bug that is already fixed. "Send Feedback" opens a prefilled GitHub issue in your browser and submits nothing by itself.

## Features

Everything below comes from the app's settings.

**Switching**
- Up to nine independent shortcut sets, each with its own hold key and "next window" key, plus an optional trackpad swipe gesture.
- Per-shortcut filters: all apps, the active app, other apps, or windows/apps under the cursor; windows from all, visible, or other Spaces; windows on all screens or specific ones.
- Per-shortcut choice of whether minimized, hidden, fullscreen, and window-less apps are shown, shown at the end, or hidden.
- Window order: recently focused, recently created, alphabetical, or by Space.
- On release of the hold key: focus the selected window, keep the switcher open, or open search.
- Navigate with arrow keys, vim-style keys, the mouse, or the trackpad (with optional haptic feedback). Optionally preview the selected window, or move the cursor to follow focus.

**Acting on windows from the switcher**
- Search windows by typing.
- Close, minimize or restore, toggle fullscreen, hide or show an app, or quit an app, each with a configurable shortcut.
- Drag a file or URL onto a thumbnail to open it with that window's app.

**Appearance**
- Thumbnails, App Icons, or Titles styles; Small, Medium, Large, or Auto size.
- Light, dark, or system theme; configurable title truncation and which titles are shown; show-on-screen choice; optional animations and display delay.

**General**
- Per-app exceptions: hide an app's windows from the switcher, or ignore Kycle's shortcuts while that app is in use.
- Menu bar icon (or none), launch at login, and a choice of interface language from many translations.
- Automatic update checks, which you can turn off.
- On first launch, Kycle adopts the settings of an existing AltTab installation, including choices AltTab's trial expiry had downgraded. AltTab's own settings are only read.

## Status

Kycle is pre-release. No release has been published yet, so there are no binary downloads and the in-app updater has nothing to find; for now you build it from source.

Done: the licence, trial and paywall code and the third-party crash reporter are removed; the app is renamed, with its own bundle identifier, icons and update-signing key; the updater points at this repository's releases; AltTab settings are imported on first launch; and a local release script exists ([docs/releasing.md](docs/releasing.md)).

Checked by running it: the switcher in all three styles, Auto size, search, search-on-release, extra shortcuts, the settings import and the command-line interface.

Still to do: publish the first signed, notarized release (12.0.0). Until it exists, the in-app update check has nothing to find, and checking by hand reports an error.

File names, type names and comments in the source still say "AltTab" on purpose, so that upstream bug fixes keep merging cleanly.

## Building from source

You need a Mac with Xcode and `git`. The project is built and tested with Xcode 27.2; the app's deployment target is macOS 12.0.

```sh
git clone https://github.com/amanthanvi/kycle.git
cd kycle
scripts/codesign/setup_local.sh
xcodebuild -project alt-tab-macos.xcodeproj -scheme Debug -configuration Debug -derivedDataPath DerivedData
```

`ai/build.sh` runs the same build (after an asset check that needs `python3`). The app ends up under `DerivedData/Build/Products/Debug/`. Run the unit tests with `ai/test.sh`. Read [docs/contributing.md](docs/contributing.md) before changing code.

### Why a stable signing identity matters

macOS ties the Accessibility and Screen Recording grants to an app's code signature. If each build is signed differently (or ad hoc), macOS treats every build as a new app and asks for the permissions again, and stale entries pile up in System Settings.

`scripts/codesign/setup_local.sh` creates a self-signed code-signing certificate named "Local Self-Signed" and imports it into your default keychain. `config/debug.xcconfig` already signs Debug builds with that name, so every build you make has the same signature. To use a different identity, put `CODE_SIGN_IDENTITY = <name>` in `config/local.xcconfig`, which is gitignored and included by the Debug and Release configurations. Run `setup_local.sh` once.

The Release configuration (`config/release.xcconfig`) signs with any "Developer ID Application" certificate in your keychain; name a specific one in `config/local.xcconfig`. Release builds and publishing are described in [docs/releasing.md](docs/releasing.md).

## Permissions

Kycle asks for two macOS permissions, in System Settings > Privacy & Security:

- **Accessibility** (called "Device Control and Data Access" on macOS 27). Required. It is how the app lists windows, focuses, closes, minimizes, and otherwise controls them, and receives your switcher shortcuts.
- **Screen Recording**. Needed only to show pictures of windows: the Thumbnails style and the preview of the selected window. You can skip it; the App Icons and Titles styles do not need it.

## Licence and credits

Kycle is licensed under the [GNU General Public License v3.0](LICENCE.md). See [NOTICE.md](NOTICE.md) for the modification notice and attribution.

Kycle is built on the work of Louis Pontoise and the other [AltTab contributors and translators](docs/contributors.md), and on third-party libraries listed in [docs/acknowledgments.md](docs/acknowledgments.md). "AltTab" is the name of the upstream project and is used here only to describe where Kycle comes from.
