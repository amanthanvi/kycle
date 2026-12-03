# Releasing Kycle

Releases are built on the maintainer's Mac by `scripts/release.sh`. Build and check the artifacts first, edit the release notes, then use the script's explicit `--publish` invocation to upload and publish them.

## Prerequisites (one-time)

- **The GitHub repository must be public.** The app's update feed, its "Source code" and feedback links, and the download URL in the appcast are plain `github.com` URLs. On a private repository they need a login, so the updater and those links fail for everyone else. A public repository is also the simplest way to meet the GPL's requirement to offer the source alongside the binary.

- **Xcode** with its command line tools, and the [GitHub CLI](https://cli.github.com) (`gh`) for publishing.
- **A Developer ID Application certificate** in your login keychain. `config/release.xcconfig` signs with any certificate whose name starts with "Developer ID Application". If you have more than one, put the full name in the gitignored `config/local.xcconfig`:

  ```
  CODE_SIGN_IDENTITY = Developer ID Application: <Your Name> (<TEAMID>)
  ```

  Keep this identity the same from one release to the next. macOS ties Accessibility and Screen Recording grants to the signature. Sparkle's documentation says an update may change either the Developer ID or the EdDSA key below, [never both at once](https://sparkle-project.org/documentation/#rotating-signing-keys), and Kycle keeps to that, but Sparkle doesn't enforce it: in both 2.9.1 and 2.10.1, an archive whose EdDSA signature verifies with the installed copy's key is accepted even when the app inside carries a new key and a different valid Developer ID ([`SUUpdateValidator.m`](https://github.com/sparkle-project/Sparkle/blob/2.10.1/Sparkle/SUUpdateValidator.m)).
- **A notarytool keychain profile**, so the script can notarize without handling your Apple credentials itself. Create it once, using an [app-specific password](https://support.apple.com/102654) for your Apple Account:

  ```sh
  xcrun notarytool store-credentials kycle-notary --apple-id "<apple-id-email>" --team-id "<TEAMID>"
  ```

  It prompts for the password and stores it in your keychain under the profile name `kycle-notary` (any name works). An App Store Connect API key works too: `--key <AuthKey.p8> --key-id <id> --issuer <uuid>`.
- **The Sparkle update-signing key** in your login keychain, under the account `kycle`. It was created with Sparkle's `generate_keys --account kycle`, and its public half is the `SUPublicEDKey` built into the app. `vendor/Sparkle/bin/sign_update --account kycle` reads it from there. The first time, macOS may ask you to allow Keychain access.

  **Back up this private key**, offline and encrypted. It signs both the update archive and the appcast. Keep the backup separate from GitHub and the machine hosting release assets. The `generate_keys` tool in the matching Sparkle release exports it with `generate_keys --account kycle -x <file>` and imports it on another Mac with `generate_keys --account kycle -f <file>`. Use a private, access-restricted location for the exported file and delete it once it is stored safely. [Sparkle releases](https://github.com/sparkle-project/Sparkle/releases)

### Key recovery and rotation

Versions after 1.0.0 run Sparkle 2.10.1 with `SURequireSignedFeed` and `SUVerifyUpdateBeforeExtraction` on in `Info.plist`, and check an update three times:

- **The feed**, against the `SUPublicEDKey` the installed copy was built with: its embedded EdDSA signature must verify with that key, or the feed is rejected. The one exception is the failsafe below, once those checks have been failing for 20 days ([`SUAppcastDriver.m`](https://github.com/sparkle-project/Sparkle/blob/2.10.1/Sparkle/SUAppcastDriver.m) lines 39 and 133-170).
- **The archive, before it is unpacked**, against the same key: its EdDSA signature, from the feed, must verify with it. Otherwise the archive is accepted only if the downloaded file itself has a valid Developer ID code signature from the installed copy's team ([`SUUpdateValidator.m`](https://github.com/sparkle-project/Sparkle/blob/2.10.1/Sparkle/SUUpdateValidator.m) lines 60-114, [`SUCodeSigningVerifier.m`](https://github.com/sparkle-project/Sparkle/blob/2.10.1/Autoupdate/SUCodeSigningVerifier.m) line 323). A disk image can have one; a `.tar.xz` can't, since `codesign` keeps the signature of such a file in extended attributes, which a download doesn't carry.
- **The app, once unpacked**, on its own terms rather than against the installed key: its `Info.plist` must still name a public key, `SUPublicEDKey` or the older `SUPublicDSAKey` (Sparkle checks only that one is there, not that it is a usable key), and since the installed copy is code-signed, the app must have a valid code signature, by any identity ([`SUUpdateValidator.m`](https://github.com/sparkle-project/Sparkle/blob/2.10.1/Sparkle/SUUpdateValidator.m) lines 172-208 and 238-294, [`SUSignatures.m`](https://github.com/sparkle-project/Sparkle/blob/2.10.1/Sparkle/SUSignatures.m) lines 180-196). Only after the Developer ID fallback must the archive also verify with the key the new app names (line 210). An archive that passed with the installed copy's key is accepted whatever key and Developer ID the new app carries.

`scripts/release.sh` asks for more than Sparkle does: the app must embed the committed `SUPublicEDKey`, and the script signs the feed and the archive with one key and verifies both signatures with that embedded key. So each release it makes passes all three checks on a copy that holds the same key, and no release it makes can change the key. If a release machine is lost, restore the key from the encrypted backup.

If every copy of the private key is lost, Sparkle's failsafe lets the Developer ID carry one more update. An installed copy records when a check of the feed's signature first fails, and a check that passes clears that date. Once its checks have been failing for 20 days (`SUSignedFeedFailureExpirationInterval`, left at Sparkle's default), it reads the feed in a restricted mode instead of rejecting it: no release notes or links, no critical or informational updates, and an update is shown to the user rather than downloaded in the background ([`SUAppcastDriver.m`](https://github.com/sparkle-project/Sparkle/blob/2.10.1/Sparkle/SUAppcastDriver.m)). The archive and the app are then checked as for any other update, as above: without the old key, the archive must be a disk image signed by the installed copy's Developer ID team, and verify with the key its app names. So someone who takes over the feed still can't install anything that isn't signed with either key. With the key lost, that release has to be made by hand: a notarized, Developer ID-signed `.dmg` of an app that embeds a new key, with the disk image and the appcast signed by the new key. `scripts/release.sh` only makes `.tar.xz` releases for the committed key. Lose the Developer ID as well, and users have to download a new version by hand. Setting the interval to `0` would remove this failsafe. [Signing feeds](https://sparkle-project.org/documentation/#signing-feeds) · [Security settings](https://sparkle-project.org/documentation/customization/#security-settings)

A rotation comes down to which key signs the feed and which signs the archive of the first release whose app names the new key. On a copy after 1.0.0 that still holds the old key:

- **Feed and archive signed with the old key.** The feed passes, the archive passes before it is unpacked, and after that Sparkle checks only that the app names a key and is validly signed: the copy installs the release and holds the new key from then on. This is the planned rotation, it needs the old key, and any archive format works.
- **Feed signed with the old key, archive with the new one.** The archive fails the check with the old key, so it passes only through the Developer ID fallback: a disk image signed by the installed copy's team, whose app's key then verifies it. A `.tar.xz` is rejected. The disk image answers the archive check only; the feed still has to be signed with the old key.
- **Feed signed with the new key.** The copy rejects the feed at every check until those checks have been failing for 20 days, then reads it in the restricted mode above, and checks the archive as in the two cases before: signed with the old key, it passes; signed with the new one, only as a signed disk image. This is the only way left once the old key is lost.

Copies of 1.0.0 don't check the feed, and check the archive only after unpacking it: with the old key, or, when the new app meets their designated requirement, with the key the new app carries (see "How installed copies find the update").

`scripts/release.sh` makes none of these releases: it signs the feed and the archive with the key built into the new app, the committed one. For copies still on the old key, its first release after the key changes is the third case with a `.tar.xz`, which they never accept. So make the transition release by hand. Every version polls the same fixed address, the latest release's `appcast.xml` (`src/api/Endpoints.swift`), so there is no separate feed for copies that haven't updated yet: the transition release reaches them only while it is the latest release. Keep it the latest until the copies you care about have moved to it. [Sparkle key rotation](https://sparkle-project.org/documentation/#rotating-signing-keys)

## Repository settings

Turn these on in the GitHub repository once; `--publish` relies on both, and checks the first:

- **Immutable releases** (Settings → General → Releases). Once a release is published, its assets and its tag can't change, so the checks the script runs right after publishing stay true for as long as the release exists. A draft can still change, which is why the script checks the assets again after publishing.
- **A tag ruleset for `v*` that restricts updates and deletions** (Settings → Rules → Rulesets). The script checks that the tag is at the release commit, creating it when needed, and then publishes; the ruleset keeps anyone from moving the tag in between, and keeps a tag left by a stopped run where it is. Leave creation allowed, or the script can't create the tag.

`--publish` asks GitHub whether immutable releases are on and refuses to publish while they are off; when GitHub doesn't answer (it answers only accounts with admin access), it warns that it hasn't confirmed the setting, so check it yourself, and goes on. It doesn't check the tag ruleset, though GitHub's rulesets API would let it.

## Versioning

Versions are `MAJOR.MINOR.PATCH`, each part without leading zeros and at most nine digits, and each version is used for a single release only. **The first Kycle release is `1.0.0`**. Use a version above all previous versions. The script checks local and remote version tags and accepts an existing tag for the requested version only if it points to the release commit.

Each release also has a build number, which users don't see. Kycle's preference migrations compare against upstream AltTab's version numbers (for example `11.10.2`), so the build number continues above upstream instead of restarting: its major is the public major plus 12. Version `1.0.0` is build `13.0.0`, `1.2.3` is build `13.2.3`, `2.0.0` is build `14.0.0`. A copy built from source without the script is build `12.0.0`, below every release, so the updater offers it the latest one. The script derives it; you only ever type the public version. The public version goes into `CFBundleShortVersionString` (`MARKETING_VERSION`) and names the tag and the download; the build number goes into `CFBundleVersion` (`CURRENT_PROJECT_VERSION`) and into the appcast's `sparkle:version`, which is what Sparkle and the migrations compare.

## Making a release

1. Start from a clean checkout of a commit already on the current `origin/main` history. The script checks the live remote, so an unpublished local commit or a stale remote-tracking ref cannot authorize a release.
2. Run:

   ```sh
   KYCLE_NOTARY_PROFILE=kycle-notary scripts/release.sh 1.0.1
   ```

   Without `KYCLE_NOTARY_PROFILE`, the script skips notarization and prints a loud warning. Such a build is fine for testing the pipeline, but Gatekeeper blocks it on every other Mac, so don't publish it.

The script:

1. checks the version, that HEAD is still the commit the run started from (so that a pull or a reset during the run is named as such), that the commit is on the live `origin/main`, and any existing tag for the version; replace refs and grafts, which could make a commit read as on `origin/main`, are ignored. It also refuses a checkout with uncommitted or untracked changes, as a courtesy that nothing depends on: they would only be left out of the release, since nothing is built from the checkout but the commit's objects, named by the hash that `origin/main` vouches for;
2. exports the commit into a new, empty folder under `build/release/`, which the build reads in place of the checkout. `git checkout-index` writes it in a repository of its own that borrows this one's objects, so none of the checkout's config, attributes, hooks or index applies, nor any of your or the system's git settings. The script then requires the export to be the commit: every folder, file and symbolic link of the commit there as that kind of thing, with the commit's executable bit and bytes (`git hash-object --no-filters`), and nothing else. It checks the available tools, and copies in `config/local.xcconfig`, the one input from outside the commit, which must set nothing but `CODE_SIGN_IDENTITY` and `DEVELOPMENT_TEAM`;
3. does a clean Release build of the export with that version (log in `build/release/xcodebuild.log`), then checks the export again: still the commit, with nothing added but its copy of `config/local.xcconfig`, if it made one, with the bytes it had when it was checked, and the empty folders that `xcodebuild`'s package handling leaves in a project (`xcshareddata/swiftpm/configuration` in the project's workspace, `.swiftpm/xcode` in each local package);
4. checks the version keys, that the app records the commit it was built from (`KycleSourceCommit` in its `Info.plist`), that the bundle identifier and `SUPublicEDKey` are the committed ones (so a stray override in `config/local.xcconfig` can't produce a release existing installs would reject), that `SURequireSignedFeed` and `SUVerifyUpdateBeforeExtraction` are on, `codesign --verify --deep --strict`, and that every Mach-O in the app carries your team's signature, a secure timestamp and the hardened runtime, and that none is signed with the entitlement that turns off library validation;
5. if a notary profile is set: zips the app (a throwaway file, because Apple's notary service doesn't accept tar archives), submits that zip, waits, staples the ticket to the app and checks it with Gatekeeper;
6. archives the app as `Kycle-<version>.tar.xz` (after stapling, so the ticket is inside), unpacks the archive again and requires the result to be identical to the built app (every file hash, symlink and permission) and to pass `codesign --verify --deep --strict`;
7. signs the archive with `sign_update --account kycle` (or `--ed-key-file` when `KYCLE_SPARKLE_KEY_FILE` is set) and checks the signature against the `SUPublicEDKey` in the built app;
8. writes `appcast.xml` with this release's version, minimum macOS, download URL, archive size and archive signature. Sparkle's `sign_update` embeds a separate EdDSA signature over the feed, then the script verifies it. The description is inline and covered by that signature;
9. writes `release-notes.md`, which names the source commit. Fill in what changed before publishing, after your last run of the script: each run replaces the file.

The checkout is not a build input, so its state (stat data, an fsmonitor hook, a forged index, git's settings and attributes, ignored files) can't change what is built. What the script can't vouch for: what the build reads from outside the export (Xcode, the macOS SDK, the toolchain, `~/Library`); a process that edits the export during the build and puts it back before the check after it; and environment variables that point git at another repository: the export's files are checked against the blob hashes that the commit's tree lists, but git takes commit and tree objects as they are stored, without hashing them again.

Only one run of the script, building or publishing, can use a checkout at a time: it holds `build/release/lock` until it ends. If a run was stopped before it could remove it, the next run says so; delete the folder only when no run is going on.

It leaves `build/release/v<version>/Kycle-<version>.tar.xz`, `appcast.xml` and `release-notes.md` there, plus the `.dSYM` of the app and of Sparkle for symbolicating crash logs (`build/` is gitignored). A successful notarized build also records the commit and both asset hashes in `publish.sha256`. Re-running the build replaces that release's output.

### How Sparkle's helpers are signed

Sparkle's `Autoupdate` and `Updater.app` are vendored ad-hoc signed. `Autoupdate` is exactly as Sparkle ships it; `Updater.app` has its `Info.plist` localization entries edited by `vendor/scripts/update_sparkle.sh` and is then ad-hoc sealed again. The app's "Copy Sparkle Helpers" build phase (`scripts/copy_sparkle_helpers.sh`) signs each helper, and then `Sparkle.framework`, with the identity the build uses: hardened runtime, a secure timestamp in Release, no `--deep`. This follows Sparkle's [manual re-signing instructions](https://sparkle-project.org/documentation/sandboxing/#code-signing). So a release only contains code signed by you.

Release uses macOS library validation. The app loads Apple system libraries and the embedded, same-team `Sparkle.framework`. The two updater executables only link Apple system libraries. Debug keeps the exception (`alt_tab_macos.entitlements`): it loads Sparkle from Xcode's ad-hoc-signed `PackageFrameworks` copy, and its default "Local Self-Signed" identity has no Team ID for library validation to match.

### Why a tar.xz

The download is a `.tar.xz`, about a third smaller than the zip it replaced (2.51 MB against 3.68 MB for the same build). Sparkle uses the download's suggested filename to pick the unarchiver. For `.tar.xz`, `Autoupdate` runs `/usr/bin/tar -zxC <directory>` and macOS's bsdtar detects xz compression automatically. The enclosure's `type` stays `application/octet-stream`. [Sparkle's unarchiver](https://github.com/sparkle-project/Sparkle/blob/2.10.1/Autoupdate/SUPipedUnarchiver.m)

People who download the release by hand can open it with a double-click: Archive Utility unpacks a `.tar.xz` to an identical app.

## Publishing

Edit `build/release/v<version>/release-notes.md` and keep its line identifying the source. From the same clean commit, publish with:

```sh
scripts/release.sh 1.0.1 --publish
```

The script checks the local artifacts against the notarized build, and refuses to start while immutable releases are off (see "Repository settings"), while GitHub lists a release or draft for the tag (naming a draft by its release id, and saying to find out what it is and whose before deleting it), or when it can't get that list. It creates a GitHub draft with both assets and from then on works on that draft by its id: it downloads both assets back and compares their hashes, checks the worktree again and the remote tag (a matching one is reused; otherwise it creates the tag at the verified commit), reads origin's tags and the draft once more right before the publish request, and publishes the draft as the latest release. After publishing, it checks that the release is no longer a draft and that the tag is at the commit, downloads both assets of the published release again and compares them with the notarized build, and fetches `releases/latest/download/appcast.xml` without signing in, as installed copies do, and compares it byte for byte with the uploaded one, with three tries five seconds apart in case GitHub is slow to serve the new release there. A higher version tag that appears on origin once the release is public doesn't cut these checks short: the script reports it after them, as a sign that GitHub may call that release the latest instead. This ordering keeps uploads compatible with GitHub immutable releases. [GitHub immutable releases](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases)

The hash check shows that the draft holds exactly this build's two assets. It doesn't show that this run uploaded them: `gh release create` prints only an address, so the draft's id comes from the listing after the upload, and a draft that a run in another checkout made of the same build, named by a listing slow to show this run's, would pass the check too. Publishing it would publish the verified bytes whoever uploaded them, so the script goes on; only the advice after a stop depends on whose draft it is.

The checks after publishing detect a change; they can't prevent one. Between the draft check and the publish request, anyone or anything with write access to the repository could still change the draft, and GitHub has no way to publish a release only if it is unchanged. Likewise, the read of origin's tags right before the publish request stops the run if a higher version has been tagged since the first, from another checkout for instance, so that this release doesn't take the latest release from it; the draft is read again then too, and must still be a draft for the tag with the assets that were checked, by id and name (GitHub's API can rename an asset, but new bytes need a new upload, which gets a new id). That narrows the window to the one publish request, and isn't a lock. Once published, an immutable release keeps its assets and tag, but it stays the latest release, the one installed copies are offered, only until another release is published or marked as the latest, or it is deleted.

When the script stops, it says what it left on GitHub:

- Until it sends the publish request, the script can't say that the release isn't public: anyone with write access can publish the draft. So it says to look at the releases page. If the release is published there, leave it in place and check it by hand: `gh release download v<version> --repo amanthanvi/kycle --dir <empty folder>` and compare `shasum -a 256` of both files with `build/release/v<version>/publish.sha256`, check that `curl -fsSL https://github.com/amanthanvi/kycle/releases/latest/download/appcast.xml | cmp - build/release/v<version>/appcast.xml` prints nothing, and that `git ls-remote origin "refs/tags/v<version>" "refs/tags/v<version>^{}"` shows the release commit: on the line ending in `^{}` for an annotated tag, or on its only line for a lightweight one. If there is only a draft, what to do depends on how far the run got. Until it has found this build's assets in a draft, it can't tell whether it created one (`gh release create` can fail after GitHub has made it) or which draft is its own (a run in another checkout may have one for the same tag, and a listing slow to show the new draft could name that one), so the note says to find out what each draft is and whose before deleting one or running `--publish` again. Once it has, the note names that draft by release id, as one that held exactly this build's assets and that the run took to be its own: if no other run is publishing the tag and it is still a draft, it isn't public. Read its state right before deleting it (the note gives the command, which prints `true` for a draft), then delete it and run `--publish` again. A tag the run created stays, and the next run reuses it if it points to the release commit.
- Once it has sent the publish request, GitHub may still apply it, even when gh reports it as failed or GitHub still shows a draft. The script asks GitHub whether the release went public and goes on from what GitHub shows. If it stops without seeing the release public, it says that a publish request was sent: look at the releases page again after several minutes, and if the release is published then, leave it in place and check it by hand as above. If it is still a draft then, it most likely stays one, but GitHub offers no way to be sure. So read its state right before deleting it, as above: GitHub's documentation on immutable releases says that the tag name of a deleted immutable release can't be reused, so deleting the release just after GitHub published it would leave the version unusable. Then run `--publish` again.
- If the run can't tell which draft is its own (GitHub lists more than one for the tag), or finds its draft changed (under another tag, say), before or after the publish request, it says only to find out what happened before deleting a draft or running `--publish` again. If GitHub lists a published release for the tag beside the new draft, a release for the tag is public: leave it in place, and look at the draft as a leftover, not as one to publish.
- Once GitHub shows the release as published, under its tag or any other, before or after the publish request, whatever check fails: leave it in place and don't run `--publish` again. With immutable releases on, its assets and tag can't change anyway; fix what the message names. A published asset that differs from the notarized build means something else with write access changed the release: find out what.

You can edit the published GitHub notes and add the release to `changelog.md`. Never edit `appcast.xml` by hand: its signature covers every byte, so a change means building the release again.

## How installed copies find the update

The app's feed URL is `https://github.com/amanthanvi/kycle/releases/latest/download/appcast.xml`, and GitHub redirects it to the `appcast.xml` attached to the latest release. Sparkle then:

1. in versions after 1.0.0, rejects the appcast unless the signature that `sign_update` embedded in it verifies with the installed `SUPublicEDKey`, except that once those checks have been failing for 20 days it reads the appcast in a restricted mode instead (see "Key recovery and rotation");
2. compares the item's `sparkle:version` with the installed `CFBundleVersion` and skips the update if macOS is older than `sparkle:minimumSystemVersion`;
3. downloads the archive and checks its EdDSA signature against the installed key: before unpacking it in versions after 1.0.0, right after in 1.0.0. An archive that fails that check is accepted only through the Developer ID fallback described in [`SECURITY.md`](../SECURITY.md) and "Key recovery and rotation". The unpacked app's Apple code signature must be valid too, and the installer refuses one with a lower build number than the installed copy.

Kycle 1.0.0 shipped Sparkle 2.9.1 without `SURequireSignedFeed`, so it hands the whole download to its XML parser ([`SUAppcastDriver.m`](https://github.com/sparkle-project/Sparkle/blob/2.9.1/Sparkle/SUAppcastDriver.m) lines 95 and 180). `sign_update` adds `standalone="yes"` to the XML declaration, a `sparkle-sign-warning` comment before `<rss>` asking not to edit the file, and the signature and signed length in a `sparkle-signatures` comment after the closing `</rss>`. The parser skips comments, so 1.0.0 reads the item exactly as before. Without `SUVerifyUpdateBeforeExtraction`, its installer unpacks the `.tar.xz` first ([`AppInstaller.m`](https://github.com/sparkle-project/Sparkle/blob/2.9.1/Autoupdate/AppInstaller.m) line 279) and then requires the archive's EdDSA signature to verify with 1.0.0's key, or else the new app to meet the installed copy's designated code-signing requirement and the archive to verify with the key the new app carries ([`SUUpdateValidator.m`](https://github.com/sparkle-project/Sparkle/blob/2.9.1/Sparkle/SUUpdateValidator.m) lines 335-375, [`SUCodeSigningVerifier.m`](https://github.com/sparkle-project/Sparkle/blob/2.9.1/Autoupdate/SUCodeSigningVerifier.m) line 48). For the published 1.0.0, that requirement is the identifier `com.amanthanvi.kycle`, signed with a Developer ID from the same team or by the Mac App Store. A release signed with the unchanged key and Developer ID passes both, and the version it installs enforces the signed feed from its first check. This is shown from Sparkle's source and by running 2.9.1's parser and validator on a release this script built; no update of an installed 1.0.0 has been run.

## Automating this later

The same steps could run in a GitHub Actions macOS job; this repository doesn't have one yet. It would need these secrets:

- the Developer ID certificate and its private key as a base64 `.p12`, its password, and a password for a temporary keychain to import it into;
- notarization credentials: an App Store Connect API key (`.p8` contents, key ID, issuer ID), or an Apple ID, app-specific password and team ID;
- the Sparkle private key, written to a file for the job.

The script already accepts the Sparkle key from a file: set `KYCLE_SPARKLE_KEY_FILE` to its path and it signs with `sign_update --ed-key-file` instead of reading the login keychain. The notary profile would still need a CI equivalent, since the script reads it from the keychain.
