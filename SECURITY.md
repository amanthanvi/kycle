# Security policy

## Supported versions

Only the latest release of Kycle receives fixes. Please check that a problem still happens on the latest release, or on `main`, before reporting it.

## Reporting a vulnerability

Please report security problems privately: on this repository's **Security** tab, choose **Report a vulnerability**. Do not open a public issue for something that could put users at risk.

Include what you found, how to reproduce it, the Kycle version and the macOS version. You should get a reply within a week. Kycle is maintained by volunteers, so fixes are made as time allows, and there is no bug bounty.

## What to keep in mind

- Kycle needs the Accessibility permission. It uses the optional Screen Recording permission for window thumbnails and for the preview of the selected window. It is not sandboxed. A flaw that lets another program make Kycle act on its behalf, beyond the command-line interface described next, is in scope.
- Kycle's command-line interface (`Kycle --list`, `--detailed-list`, `--focus`, `--show`, `--hide` and so on) talks to the running app through a message port that answers programs running as the same macOS user, without checking which program is asking. Such a program can get the ID and title of every window Kycle tracks, including windows the switcher's filters leave out, and with `--detailed-list` also each window's app, Space, position and size, focus and creation order, and state (such as minimized, hidden or fullscreen). It can also focus windows and show or hide the switcher. A program that can reach the port can use these commands without an Accessibility permission of its own. This is known. A way to make Kycle do more than these commands, or to reach the port from another user account or a sandboxed app, is in scope.
- Sparkle checks for and downloads updates from this repository's GitHub releases. GitHub redirects the update feed request to its release asset host. By default, checks are scheduled weekly and installation requires approval. Settings offers an option to install automatically, and so does the update prompt while scheduled checks are on. On first launch Kycle takes AltTab's update setting if AltTab's settings are on the Mac. Turning off scheduled checks leaves manual checks and the check that can run when you start a bug report in Kycle. Updates are checked against the project's EdDSA key, and the new app must have a valid code signature. The known exceptions are Sparkle's restricted mode for a feed that has failed its checks for 20 days, its acceptance of a disk image signed by the installed copy's Developer ID team, and the looser rule in 1.0.0, which also installs an update signed only with the project's Developer ID, without the EdDSA key; [docs/releasing.md](docs/releasing.md#key-recovery-and-rotation) has the exact rules. Anything that weakens those checks is in scope.
- Problems in AltTab itself that also affect Kycle are welcome here; please also consider telling the [upstream project](https://github.com/lwouis/alt-tab-macos).
