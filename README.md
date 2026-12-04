<p align="center">
  <img src="assets/icon.svg" width="96" height="96" alt="">
</p>

<h1 align="center">Kycle</h1>

<p align="center">
  A free, open-source window switcher for macOS.<br>
  Hold a shortcut, see your windows, release on the one you want.
</p>

<p align="center">
  <a href="https://github.com/amanthanvi/kycle/releases/latest"><strong>Download Kycle 1.0.0</strong></a><br>
  <sub>macOS 12 or later · Apple silicon and Intel · 2.5 MB · signed and notarized</sub>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/switcher-thumbnails-dark.png">
    <img src="docs/images/switcher-thumbnails-light.png" width="800" alt="The Kycle switcher showing twelve open windows as thumbnails, with a blue ring around the selected one">
  </picture>
</p>

## What it does

The `cmd+tab` switcher in macOS moves between apps. Kycle moves between windows. With the default settings, hold `option` and press `tab`, and your windows appear as thumbnails. Press `tab` again to move along, then release `option` to bring that window forward. Thumbnails need the Screen Recording permission: without it, each window shows its app's icon instead. Some kinds of window are never listed, such as an app's floating tool palettes.

- Search. Press `S` while the switcher is open and type part of a window title or app name.
- Act on a window without leaving the switcher. `W` closes it, `M` minimizes or restores it, `F` puts it in or out of fullscreen, `H` hides or shows its app and `Q` quits its app.
- A second shortcut, `option` plus the key above `tab`, shows only the windows of the app you are in. You can set up nine shortcuts, each with its own keys and its own filter for apps, Spaces and screens.
- Move the selection with `tab` or the arrow keys, or click a window to switch to it straight away. Vim-style keys and a trackpad swipe are in Settings.
- It stays quick with many windows. In a benchmark with 200 synthetic windows, with "Delay before the switcher appears" at 0 ms and no search typed, the median time to the switcher's first frame was 5.4 to 6.9 times shorter than with Kycle's code before the speed-up, depending on the style. At the default 100 ms delay, in runs that also typed a search, it was 1.3 to 1.5 times shorter. These figures leave out the first time the switcher opens after Kycle starts, which gained less. [Benchmark results and method](docs/benchmark.md#results).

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

Thumbnails (at the top) shows a picture of each window. App Icons and Titles need no Screen Recording permission. Each style comes in light and dark, in three sizes or an automatic one.

The screenshots are of Kycle 1.0.0. The apps and windows in them are made up for the pictures.

<details>
<summary>Some of what you can change in Settings</summary>

**Switching**
- Up to nine shortcut sets, each with its own hold key and "next window" key, plus an optional trackpad swipe gesture.
- Per-shortcut filters: all apps, the active app, other apps, or windows and apps under the cursor. Windows from all Spaces, visible Spaces or other Spaces. Windows on all screens or only on the screen showing Kycle.
- Per-shortcut choice of whether minimized windows, hidden windows and apps with no window are shown, shown at the end, or left out, and whether fullscreen windows are shown or left out.
- Window order: recently focused, recently created, alphabetical, or by Space.
- When you release the hold key: focus the selected window, keep the switcher open, or open search.
- Arrow keys, vim-style keys, the mouse or the trackpad, with optional haptic feedback. Optionally preview the selected window, or move the cursor to follow focus.

**Acting on windows**
- Close, minimize or restore, toggle fullscreen, hide or show an app, or quit an app, each with its own shortcut.
- Drag a file or a link onto a window in the switcher to open it with that window's app.

**Appearance**
- Thumbnails, App Icons or Titles. Small, Medium, Large or Auto size.
- Light, dark or system theme. How titles are truncated and which titles are shown. Which screen the switcher appears on. Optional animations and a delay before the switcher shows.

**General**
- Per-app exceptions: leave an app's windows out of the switcher, or ignore Kycle's shortcuts while that app is in use.
- A menu bar icon or none, launch at login, and a choice of interface language.
- Scheduled update checks, with a choice to install updates automatically or turn scheduled checks off.

</details>

## Install

1. Download `Kycle-1.0.0.tar.xz` from the [latest release](https://github.com/amanthanvi/kycle/releases/latest) and double-click it to unpack.
2. Move Kycle to your Applications folder and open it.
3. Grant the permissions it asks for, in System Settings > Privacy & Security.

| Permission | Needed for |
|---|---|
| Accessibility ("Device Control and Data Access" on macOS 27) | Required. Kycle uses it to list windows, focus, close and minimize them, and receive your shortcuts. |
| Screen Recording | Optional. Kycle uses it only to show pictures of windows: the Thumbnails style and the preview of the selected window. |

Kycle then runs in the menu bar and starts at login. By default, it checks for updates once a week and asks before installing them. You can choose "Auto-install updates periodically" in Settings, or, while scheduled checks are on, tick "Automatically download and install updates in the future" when an update is offered. Turning off scheduled checks still lets you check manually. Starting a bug report in Kycle also checks for an update, unless a check is already under way or Kycle already has a result from one since it was launched.

If AltTab's settings are on your Mac, Kycle imports the ones it supports on first launch, including the update setting (no scheduled checks, scheduled checks, or automatic installs). Where AltTab's trial expiry had replaced one of your choices with a free one, and the setting still holds that replacement, Kycle restores the choice you had made. It only reads AltTab's settings and never changes them. If AltTab is running too, Kycle offers to quit it, so that the two don't answer the same shortcuts.

Kycle 1.0.0 was tested on macOS 27. It should run on macOS 12 and later, and nobody has tried the older versions yet. If you do, [open an issue](https://github.com/amanthanvi/kycle/issues) with what you find.

## Free, with everything in it

- The GPL-3.0 licence protects your freedom to use, study, change and share Kycle. See [LICENCE.md](LICENCE.md).
- Kycle will always be available at no charge. There is no paid tier, trial, licence key or account, and Kycle will not add one.
- Every feature is in the one download. That includes the features AltTab 11.10.2 reserves for its paid [Pro tier](https://alt-tab.app/pricing): search in the switcher, the App Icons and Titles styles, Auto size, additional shortcut sets, and opening search on release.

## Privacy

Kycle does not send your usage, settings or window details off your Mac. There is no telemetry, no analytics and no third-party crash reporting, and Kycle contains no networking code of its own. Two things do go over the network, and the paragraphs below describe them: the update check, and a bug report or suggestion you choose to file.

Kycle does keep a local usage history, in a separate preferences file on your Mac (`~/Library/Preferences/com.amanthanvi.kycle.usage.plist`). It records the time of each request to open the switcher or move it on to the next window: from a shortcut (each repeat of a held "next window" key counts), from the trackpad swipe that opens it, from the menu bar, or from the command line's `--show`. A request counts whether or not the selection moves. Moving the selection with the arrow or vim-style keys, the "previous window" key, the mouse or the rest of a swipe is not recorded. It notes which of those times came from a shortcut set other than the first, such as the default second shortcut, and it records the time of the first search in each switcher session. It stores only these times, not what you searched for or which windows you picked. Entries older than 365 days are removed only when Kycle starts, once its permission setup is done. The About Kycle window uses this history for its usage counts, and the switcher's two hints, one for search and one for the second shortcut, use it to decide when to appear.

Kycle's main preferences file (`~/Library/Preferences/com.amanthanvi.kycle.plist`) also keeps a few values for those hints, with no age limit: whether you have ever searched, whether you have used a shortcut other than the first, which hint was shown last, how many times a hint has been shown, and the date of the last time. "Reset settings and restart" clears these values but not the usage history, and when Kycle next starts it works out again from that history whether you have searched or used a shortcut other than the first.

Kycle keeps two small files about trouble with its access to the keyboard and mouse in `~/Library/Application Support/com.amanthanvi.kycle/`, beside an empty lock file, `startup-recovery.lock`, that stops two copies of Kycle from writing them at once. They are written when Kycle cannot set up that access as it starts, or when its Accessibility permission reads as off while it runs. `startup-recovery-2.json` holds how many times setting up has failed, how many times Kycle has granted itself a restart after finding that access works again, whether you chose "Try again", a random number, and the identifier macOS gives the current boot of your Mac, which changes at every restart and says nothing about when the Mac started. Kycle deletes this file once it has worked for a minute, unless the file changed in that minute. After the Mac restarts it ignores the file, if it can read it; one it cannot read still counts until Kycle has worked for a minute. `startup-recovery.log` keeps the latest 100 lines, each beginning with the first eight characters of that boot identifier and the number of seconds the Mac had been awake since it started. There is a line for each failure, with the input that could not be set up, or Accessibility read as off, and what Kycle decided next: to wait and restart, or to show its "Kycle couldn't start." window; whether Accessibility read as granted just after a failed setup; while that window is up, why Kycle's check of that access failed, the first time and whenever the reason changes, and that the window stopped checking because the record had changed, gone or become unreadable, as when another copy of Kycle rewrites it; each time Kycle found that access works again, and whether it granted itself a restart, with the reason if not; each time you choose "Try again"; each time Kycle starts while a record from the current boot, or one it cannot read, exists, and when it removes a record it could not read; and, when Kycle starts during such trouble with Accessibility read as not granted, that it held its permissions window back for up to 10 seconds, and that it then asked for that window if Accessibility still read as not granted. Neither file names your windows or apps. Of what you do, they record only that you chose "Try again", and that Kycle's Accessibility permission read as off, which is all Kycle sees when you turn it off.

The bundled [Sparkle](https://sparkle-project.org) framework checks for updates on GitHub, which redirects the update feed request to its release asset host. From those requests GitHub sees your IP address and the usual details a web request carries, including a user agent with the app name and the Kycle and Sparkle versions. Sparkle's optional system profile (Mac model, macOS version, processor and so on) is turned off. Sparkle also downloads updates from GitHub releases.

When you choose "Create GitHub issue" in the feedback window and confirm, your browser opens a GitHub page whose address carries the title and as much of the text as fits. GitHub receives what is in that address when the page opens, before you submit the issue. Kycle copies a debug profile to your clipboard, replacing what was there, for you to paste if you want to share it: the Kycle and macOS versions; your Kycle settings, including the apps and window-title rules in your exceptions list; how many apps, windows and Spaces Kycle is tracking, and the sizes of app icons; your language and region, keyboard layout, dark mode and "Displays have separate Spaces" settings; your Mac's model, processor, memory and screens; that startup log, if there is one; and how much processor and memory Kycle is using, and how many threads. If the draft is too long to fit in the address, the full body of your report is copied to your clipboard together with the debug profile.

## Where Kycle comes from

Kycle is a fork of [AltTab](https://github.com/lwouis/alt-tab-macos), created by Louis Pontoise and its contributors and released under GPL-3.0. It is based on AltTab 11.10.2 and is not affiliated with or endorsed by the AltTab project.

AltTab has added a paid "Pro" tier with a trial, and features that used to be free now sit behind it. That is its maintainer's decision to make, and the GPL is what lets this fork exist. Kycle starts from AltTab 11.10.2, removes the licence checks, the trial and the upgrade prompts, and commits to staying free.

Since the fork, Kycle has its own name, icon and look, a faster switcher, and a reorganised Settings window. File names, type names and comments in the source still say "AltTab" on purpose, so that upstream bug fixes keep merging cleanly.

## Build from source

You need a Mac with Xcode and `git`. The project is built and tested with Xcode 27.2.

```sh
git clone https://github.com/amanthanvi/kycle.git
cd kycle
scripts/codesign/setup_local.sh
xcodebuild -project alt-tab-macos.xcodeproj -scheme Debug -configuration Debug -derivedDataPath DerivedData
```

`setup_local.sh` creates a self-signed certificate, once. Signing every build the same way stops macOS asking for the permissions again each time. The app ends up under `DerivedData/Build/Products/Debug/`, and `ai/test.sh` runs the unit tests.

Read [docs/contributing.md](docs/contributing.md) before changing code. [docs/releasing.md](docs/releasing.md) covers release builds, and [SECURITY.md](SECURITY.md) says how to report a vulnerability.

## Licence and credits

Kycle is licensed under the [GNU General Public License v3.0](LICENCE.md). [NOTICE.md](NOTICE.md) has the modification notice and attribution.

Kycle is built on the work of Louis Pontoise and the other [AltTab contributors and translators](docs/contributors.md), and on the third-party libraries listed in [docs/acknowledgments.md](docs/acknowledgments.md). "AltTab" is the name of the upstream project and is used here only to describe where Kycle comes from.
