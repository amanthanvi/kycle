# Security policy

## Supported versions

Only the latest release of Kycle receives fixes. Please check that a problem still happens on the latest release, or on `main`, before reporting it.

## Reporting a vulnerability

Please report security problems privately: on this repository's **Security** tab, choose **Report a vulnerability**. Do not open a public issue for something that could put users at risk.

Include what you found, how to reproduce it, the Kycle version and the macOS version. You should get a reply within a week. Kycle is maintained by volunteers, so fixes are made as time allows, and there is no bug bounty.

## What to keep in mind

- Kycle needs the Accessibility permission, and the Screen Recording permission for window thumbnails. It is not sandboxed. A flaw that lets another program make Kycle act on its behalf is in scope.
- Kycle's command-line message port accepts requests from local processes that can reach it without checking the caller. The listing commands return window titles and other details from Kycle's inventory, and the focus commands can use Kycle's Accessibility permission. Callers can use these commands without their own Accessibility grant. Reports of unintended access through this interface are in scope.
- Sparkle checks for and downloads updates from this repository's GitHub releases. GitHub redirects the update feed request to its release asset host. By default, checks are scheduled weekly and installation requires approval. Settings offers an option to install automatically, which can also be imported from AltTab. Turning off scheduled checks leaves manual checks and the check that can run when you start a bug report in Kycle. An update is installed only if it carries an EdDSA signature from the project's key or, when that key is being replaced, is signed with the same Developer ID as the installed copy. Anything that weakens those checks is in scope.
- Problems in AltTab itself that also affect Kycle are welcome here; please also consider telling the [upstream project](https://github.com/lwouis/alt-tab-macos).
