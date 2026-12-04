# Security policy

## Supported versions

Only the latest release of Kycle receives fixes. Please check that a problem still happens on the latest release, or on `main`, before reporting it.

## Reporting a vulnerability

Please report security problems privately: on this repository's **Security** tab, choose **Report a vulnerability**. Do not open a public issue for something that could put users at risk.

Include what you found, how to reproduce it, the Kycle version and the macOS version. You should get a reply within a week. Kycle is maintained by volunteers, so fixes are made as time allows, and there is no bug bounty.

## What to keep in mind

- Kycle needs the Accessibility permission. It uses the optional Screen Recording permission for window thumbnails and for the preview of the selected window. It is not sandboxed. A flaw that lets another program make Kycle act on its behalf, beyond the command-line interface described next, is in scope.
- Kycle's command-line interface (`Kycle --list`, `--detailed-list`, `--focus`, `--show`, `--hide` and so on) talks to the running app through a message port that answers programs running as the same macOS user, without checking which program is asking. Such a program can get the ID and title of every window Kycle tracks, including windows the switcher's filters leave out, and with `--detailed-list` also each window's app, Space, position and size, focus and creation order, and state (such as minimized, hidden or fullscreen). It can also focus windows and show or hide the switcher. A program that can reach the port can use these commands without an Accessibility permission of its own. This is known. A way to make Kycle do more than these commands, or to reach the port from another user account or a sandboxed app, is in scope.
- Sparkle checks for and downloads updates from this repository's GitHub releases. GitHub redirects the update feed request to its release asset host. The feed itself is not signed: Sparkle fetches it over HTTPS. By default, checks are scheduled weekly and installation requires approval. Settings offers an option to install automatically, and so does the update prompt while scheduled checks are on. On first launch Kycle takes AltTab's update setting if AltTab's settings are on the Mac. Turning off scheduled checks leaves manual checks and the check that can run when you start a bug report in Kycle. Sparkle unpacks a downloaded update before checking it. The new app must be code-signed and must carry an update signing key (Kycle's releases carry an EdDSA key; Sparkle would also accept the older DSA kind). Sparkle then installs it only if the archive's EdDSA signature verifies with the key in the installed copy, or if the new app meets the installed copy's code-signing requirement (the same Developer ID and app identifier) and the archive verifies with the new app's key. So whoever holds that Developer ID can sign an update that installs without the project's EdDSA key. Anything that weakens those checks is in scope.
- Problems in AltTab itself that also affect Kycle are welcome here; please also consider telling the [upstream project](https://github.com/lwouis/alt-tab-macos).
