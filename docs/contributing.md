# Contributing to Kycle

Kycle is a free and open source fork of AltTab, licensed under GPL-3.0. Contributions are welcome through issues and pull requests on [amanthanvi/kycle](https://github.com/amanthanvi/kycle).

## Ground rules

* The project's commitment is that every feature is free for everyone. Changes that add paid tiers, trials, licence checks, accounts, telemetry, or third-party crash reporting will not be accepted.
* Contributions are licensed under GPL-3.0, the same as the rest of the project.
* Keep unrelated changes in separate pull requests. Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/).
* The code conventions are in [AGENTS.md](../AGENTS.md): pure Swift, no Interface Builder or SwiftUI, compact methods, and the Specs/Tests/implementation triad where it applies.
* Where Kycle borrows an idea or fix from upstream AltTab, which is also GPL-3.0, keep the attribution intact.

## Building the project

The project has minimal dependency on Xcode-only features. Some pieces keep their AltTab names on purpose (the project file, the entitlements file, type names, comments), so that upstream bug fixes keep merging cleanly.

* Run `scripts/codesign/setup_local.sh` once to create a self-signed certificate named "Local Self-Signed" in your default keychain. `config/debug.xcconfig` signs Debug builds with that name. macOS ties the Accessibility and Screen Recording grants to an app's code signature, so builds signed differently each time (or ad hoc) are each treated as a new app: the permissions are asked for again and stale entries pile up in System Settings.
* To sign with a different identity, put `CODE_SIGN_IDENTITY = <name>` in `config/local.xcconfig`, which is gitignored and included by the Debug and Release configurations.
* Build with `xcodebuild -project alt-tab-macos.xcodeproj -scheme Debug -configuration Debug -derivedDataPath DerivedData`, or open the project in Xcode. `ai/build.sh` does the same after an asset check.
* Run the unit tests with `ai/test.sh`. `scripts/run_tests.sh` is the CI entrypoint. `ai/test.sh` also runs `scripts/test_release.py`, the release script's tests, which need `jq` on `PATH` (macOS 15 and later include it as `/usr/bin/jq`). It runs the tests in parallel (`RELEASE_TEST_WORKERS=1` runs them one at a time) and fails if any test fails, hangs, or does not run (a test that skips itself is listed, not failed); name a test, as in `python3 scripts/test_release.py ReleaseTests.test_name`, to run just that one and see its output. A test with many cases is split into parts that run side by side (`in_parts`: `test_name_1`, `test_name_2` and so on); `-k test_name` runs all of them.
* Releases are built locally with `scripts/release.sh`; see [releasing.md](releasing.md).
* In a git worktree, copy `config/local.xcconfig` from your main checkout, since it is gitignored.
* `ai/test.sh` leaves out the release script's tests while the files they test are the same as in an earlier pass on this Mac (`scripts/reuse_pass.py`). `KYCLE_RUN_ALL_TESTS=1 ai/test.sh` runs them anyway, and CI never reuses a pass.

Dependencies are vendored under `vendor/` and consumed as local Swift Package Manager packages. Each has an update script under `vendor/scripts/`. There is no remote dependency resolution at build time.

To refresh Sparkle, resolve the stable release tag to a full source commit and record the `.tar.xz` asset's `digest` from the GitHub release API in `vendor/scripts/update_sparkle.sh`. Run that script with `--update` so the framework, helpers and signing tool move together. It verifies the commit and compares `shasum -a 256` to the recorded digest before extraction. Review the release notes and the Kycle translation catalogs, then run `python3 scripts/l10n/validate_localizations.py`. Sparkle 2.10.x requires macOS 12, which matches Kycle. Kycle publishes plain `.app` archives, which Sparkle's package rollback advisory explicitly excludes. It builds the Sparkle framework without package support (`SPARKLE_BUILD_PACKAGE_SUPPORT` is `0` in `vendor/Sparkle/Package.swift`), so the app always tells the installer to expect an app. The prebuilt `Autoupdate` helper, which comes from Sparkle's release archive, does support packages, but refuses to install one when the app told it to expect an app ([`SUInstaller.m`](https://github.com/sparkle-project/Sparkle/blob/2.10.1/Autoupdate/SUInstaller.m)). The signed feed is that advisory's first mitigation; its second, `SURequireFeedBundleIdentifier`, needs Sparkle 2.11. [Sparkle releases](https://github.com/sparkle-project/Sparkle/releases) · [Package advisory](https://github.com/sparkle-project/Sparkle/security/advisories/GHSA-gcjm-h3jh-p2vc)

## Merging fixes from upstream AltTab

Kycle keeps AltTab's full git history, so upstream bug fixes can be merged rather than re-implemented. Add upstream as a remote once per clone, then merge its `master`:

```sh
git remote add upstream https://github.com/lwouis/alt-tab-macos
git fetch upstream master
git checkout -b merge-upstream
git merge upstream/master
```

Expect conflicts, and resolve them by these rules:

* Anything under `src/pro/`, `UpgradeTab.swift`, AppCenter, the licence, trial or upgrade prompts: keep Kycle's deletion. If upstream changed a deleted file, the conflict is "modified by them, deleted by us"; delete it again.
* A new gate (a call that checks a licence, trial or "Pro" state before allowing a feature): remove the gate and keep the feature.
* New user-facing strings that say "AltTab": rename to "Kycle" in the source and in every catalog under `resources/l10n/`, then run `scripts/l10n/extract_l10n_strings.sh` and `python3 scripts/l10n/validate_localizations.py`.
* New preference migrations: keep them, and keep their version thresholds as AltTab version numbers (upstream's, unless one is not the last release with the old form: "Thresholds" in `src/preferences/PreferencesMigrationsSpecs.md`), which is what settings imported from AltTab are compared against. That alone is not enough: a migration runs only when the stored version is at or below its threshold, and an existing Kycle install stores Kycle's own, higher version, so it would skip the new migration. Say so in the pull request, and make the migration also run once for existing Kycle installs; it must be safe to run on settings AltTab already migrated.
* New network endpoints, analytics, or links to upstream's website: remove them. `src/api/Endpoints.swift` should only hold this repository's URLs and the attribution link.
* New bundled assets: check that the project may redistribute them. Apple's fonts must not be bundled.
* `project.pbxproj`: both targets keep hand-maintained file lists, so re-check that files Kycle deleted stay out and new upstream files are in the right target.

`gh` prefers a remote named `upstream` as the default repository. Once the remote exists, run `gh repo set-default amanthanvi/kycle` in the clone before opening a pull request, or it will target AltTab's repository.

Afterwards run `bash ai/build.sh` and `bash ai/test.sh`, and search the result for `Pro`, `trial`, `license` and `alt-tab.app` before opening the pull request.

## Mac development notes

The app is deeply integrated with the OS and relies on retro-engineered private APIs (for example, to find windows across Spaces). They are undocumented, may change in any macOS release, and are why the app cannot be distributed on the Mac App Store. The ones in use are documented next to the code that calls them, in `src/macos/api-wrappers/`.

A Debug build has its own bundle identifier, `com.amanthanvi.kycle.dev`, so it keeps its own settings and privacy grants and never touches an installed Kycle's. It also never registers itself to start at login. It still listens for the same shortcuts, so while one is running next to an installed Kycle, both answer.

## Project layout

| Path | Role |
|------|-------|
| `config/`    | Xcode build settings (`.xcconfig` files) |
| `docs/`      | supporting material |
| `resources/` | files shipped inside the `.app` (icons, localizations, illustrations) and the SVG sources of the illustrations |
| `scripts/`   | scripts for CI and local workflows |
| `vendor/`    | vendored open-source libraries |
| `src/`       | Swift source code |

`src/` groups files by feature, so files that change together live together. For the parts worth pinning down, a feature has `Foo.swift` (implementation), `FooSpecs.md` (specs), and `FooTests.swift` (unit tests). Notable folders: `src/switcher/` (the switcher itself), `src/windowserver/` (the window event pipeline), `src/events/` (keyboard, mouse, Dock), `src/macos/` (OS wrappers and permissions), `src/preferences/` (settings and the Settings window), `src/kit/` (reusable AppKit views), and `src/util/`.

## QA

**Kycle** is deeply integrated with the OS and other apps. Thus doing end-to-end automated QA would be a nightmare. For the time being QA is done manually.

In an attempt to not have too many regressions, this document lists OS interactions. This should be useful as some of them are very exotic and not many people know about them.

## List of use-cases

### Which windows to list, and be able to focus

* Minimized windows
* Windows from hidden apps
* Windows of fullscreen apps
* Windows of fullscreen apps with split-screen
* Windows merged into 1 as tabs (e.g. Finder "Merge All Windows", drag-and-drop a window onto an existing window, etc) 
* Windows on multiple monitors
* Windows on multiple Spaces
* Should not show: dialogs, pop-overs, context menus (e.g. Outlook meeting reminder, iStats Pro menus)

### App is summoned during an OS animation

* The UI should only appear after the animation completes for:
  * Space transition
  * an app going fullscreen
* The UI should not show at all (i.e. ignore the shortcut) if Mission Control is open
* The UI should show instantly during:
  * Window minimizing/de-minimizing
  * Window maximizing (i.e. double-click the titlebar)
  * An app is launching/quitting

### Thumbnail layout corner-cases

* Very small windows (i.e. smaller than the thumbnail min size)
* Very wide/tall windows
* Should show the app name for windows without a title
* Long titles should be truncated
* Many windows are opened
* There is no open window
* Kycle should appear on top of all windows, dialogs, pop-overs, the Dock, etc

### OS events to handle while Kycle’s UI is shown

* An app is launching/quitting
* A new window opens
* An existing window is closed

### Drag-and-drop on top of the thumbnails

* Drag-and-dropping a URL onto a window thumbnail should open it with that window’s app
* Drag-and-dropping a file onto a window thumbnail should open it with that window’s app

### System Preferences

* General > Appearance > "Dark": switches to Dark Mode
* General > Accent color > "Graphite": traffic lights on thumbnails should be gray
* Accessibility > Display > Reduce transparency: Kycle background should be a solid color
* General > Show scroll bars > "Always": regenerates all scrollbars
* Display > Resolution > Scaled: changes DPI and rescale Kycle
* Mission Control > "Displays have separate Spaces": changes Spaces behavior on multi-displays setups

### Spaces

* Spaces get created/destroyed
* A window is moved to another space by drag-and-dropping on the Spaces thumbnails at the top of the Mission Control UI
* A window is moved to another space by dragging it on the side of the current Space, and waiting for a Space transition, then dropping it
* A window is moved to another space by destroying the Space it is in
* An app is assigned to a specific space or all spaces by clicking its Dock icon > Options > Assign to

### Shortcuts

* The hold "key" can be multiple modifiers (e.g. `⌥⇧`)
* Shortcuts should have priority over system shortcuts such as `cmd+tab`, so the user can replace these
* The "select next window" shortcut can be modifiers, modifiers+key, or just key; it can also contain the same modifiers as the hold "key"
* All shortcuts, except the hold key, can be disabled by the user
* Shortcuts can include the `escape` and `delete` key; these should not stop recording shortcuts
* [Secure Input](https://github.com/lwouis/alt-tab-macos/issues/157#issuecomment-659170293) can prevent Kycle from listening to the keyboard
* Some shortcuts should only work when Kycle is open
  * These shortcuts should active whether the hold shortcut is held or not
* Shortcuts should work with capslock active or inactive
* Shortcuts should repeat if kept pressed
  * Repeat rate and initial delay should match the values set in `System Preference` > `Keyboard`
  * when navigating left/right/up/down, the repeating behavior should stop when hitting the last window in the list. The user can then manually do the shortcut once more to cycle to the other side; it then repeats again
* The shortcut sets 1 and 2 should not interact with each other (e.g. opening Kycle with one, then using the other to navigate)
* Shortcuts can focus the window on release, or be pressing a key or using the mouse
* Keyboards from other countries have different layout which impact shortcuts
  * e.g. the default ``` ⌥` ``` shortcut should become `⌥<` on a Spanish ISO keyboard

### Localization

* Right-to-left languages (e.g. arabic) have the whole layout reversed
  * For the main window, even navigation is reversed
  * For preferences and feedback windows, all layout is reversed
* Text length can vary per languages which can create layout issues

### Misc

* Kycle is launched after some apps/windows are already opened
* Displays/mouses/trackpads/keyboards get connected/disconnected while Kycle is used
* Sudden Termination
