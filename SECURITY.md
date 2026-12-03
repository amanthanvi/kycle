# Security policy

## Supported versions

Only the latest release of Kycle receives fixes. Please check that a problem still happens on the latest release, or on `main`, before reporting it.

## Reporting a vulnerability

Please report security problems privately: on this repository's **Security** tab, choose **Report a vulnerability**. Do not open a public issue for something that could put users at risk.

Include what you found, how to reproduce it, the Kycle version and the macOS version. You should get a reply within a week. Kycle is maintained by volunteers, so fixes are made as time allows, and there is no bug bounty.

## What to keep in mind

- Kycle needs the Accessibility permission, and the Screen Recording permission for window thumbnails. It is not sandboxed. A flaw that lets another program make Kycle act on its behalf is in scope.
- Kycle's command-line interface (`Kycle --list`, `--focus` and so on) answers any program running as the same macOS user. That is by design: such a program can already read and control that user's windows in other ways.
- The only network request Kycle makes is the update check, to this repository's releases. In 1.0.0, an update is accepted if the archive's EdDSA signature verifies with the installed copy's key, or if the new app meets the installed copy's code-signing requirement (the app identifier `com.amanthanvi.kycle`, signed with a Developer ID from the same team or by the Mac App Store) and the archive verifies with the key the new app carries. Later versions check three things ([details](docs/releasing.md#key-recovery-and-rotation)): the feed's EdDSA signature, against the installed copy's key, except that a feed whose signature checks have been failing for 20 days is read in a restricted mode instead of being rejected; the archive's EdDSA signature, against the same key, before unpacking it, which only a disk image signed by the installed copy's Developer ID team can do without; and, once it is unpacked, the new app on its own terms: it must still name a public key and have a valid code signature, and, for an archive let through by its Developer ID signature, its key must verify the archive. Releases sign the feed and the archive with the key built into the new app, which must be the committed one. In 1.0.0 and later versions alike, an archive that verifies with the installed copy's key is accepted whatever Developer ID and key the new app carries, as long as it still names a key and has a valid code signature. Anything that weakens those checks is in scope.
- Problems in AltTab itself that also affect Kycle are welcome here; please also consider telling the [upstream project](https://github.com/lwouis/alt-tab-macos).
