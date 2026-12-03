# Security policy

## Supported versions

Only the latest release of Kycle receives fixes. Please check that a problem still happens on the latest release, or on `main`, before reporting it.

## Reporting a vulnerability

Please report security problems privately: on this repository's **Security** tab, choose **Report a vulnerability**. Do not open a public issue for something that could put users at risk.

Include what you found, how to reproduce it, the Kycle version and the macOS version. You should get a reply within a week. Kycle is maintained by volunteers, so fixes are made as time allows, and there is no bug bounty.

## What to keep in mind

- Kycle needs the Accessibility permission, and the Screen Recording permission for window thumbnails. It is not sandboxed. A flaw that lets another program make Kycle act on its behalf is in scope.
- Kycle's command-line interface (`Kycle --list`, `--focus` and so on) answers any program running as the same macOS user. That is by design: such a program can already read and control that user's windows in other ways.
- The only network request Kycle makes is the update check, to this repository's releases. An update is installed only if it carries an EdDSA signature from the project's key or, when that key is being replaced, is signed with the same Developer ID as the installed copy. Versions after 1.0.0 also check the download before unpacking it and require the update feed to carry that key's signature, except that a feed failing that check for 20 days is read in a restricted mode, where only a Developer ID-signed disk image can replace the key ([details](docs/releasing.md#key-recovery-and-rotation)). Anything that weakens those checks is in scope.
- Problems in AltTab itself that also affect Kycle are welcome here; please also consider telling the [upstream project](https://github.com/lwouis/alt-tab-macos).
