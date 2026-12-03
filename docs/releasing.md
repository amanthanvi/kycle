# Releasing Kycle

Releases are built on the maintainer's Mac by `scripts/release.sh`. Build and check the artifacts first, edit the release notes, then use the script's explicit `--publish` invocation to upload and publish them.

## Prerequisites (one-time)

- **The GitHub repository must be public.** The app's update feed, its "Source code" and feedback links, and the download URL in the appcast are plain `github.com` URLs. On a private repository they need a login, so the updater and those links fail for everyone else. A public repository is also the simplest way to meet the GPL's requirement to offer the source alongside the binary.

- **Xcode** with its command line tools, and the [GitHub CLI](https://cli.github.com) (`gh`) for publishing.
- **A Developer ID Application certificate** in your login keychain. `config/release.xcconfig` signs with any certificate whose name starts with "Developer ID Application". If you have more than one, put the full name in the gitignored `config/local.xcconfig`:

  ```
  CODE_SIGN_IDENTITY = Developer ID Application: <Your Name> (<TEAMID>)
  ```

  Keep this identity the same from one release to the next. macOS ties Accessibility and Screen Recording grants to the signature, and Sparkle lets an update change either the Developer ID or the EdDSA key below, [never both at once](https://sparkle-project.org/documentation/#rotating-signing-keys).
- **A notarytool keychain profile**, so the script can notarize without handling your Apple credentials itself. Create it once, using an [app-specific password](https://support.apple.com/102654) for your Apple Account:

  ```sh
  xcrun notarytool store-credentials kycle-notary --apple-id "<apple-id-email>" --team-id "<TEAMID>"
  ```

  It prompts for the password and stores it in your keychain under the profile name `kycle-notary` (any name works). An App Store Connect API key works too: `--key <AuthKey.p8> --key-id <id> --issuer <uuid>`.
- **The Sparkle update-signing key** in your login keychain, under the account `kycle`. It was created with Sparkle's `generate_keys --account kycle`, and its public half is the `SUPublicEDKey` built into the app. `vendor/Sparkle/bin/sign_update --account kycle` reads it from there. The first time, macOS may ask you to allow Keychain access.

  **Back up this private key**, offline and encrypted. It signs both the update archive and the appcast. Keep the backup separate from GitHub and the machine hosting release assets. The `generate_keys` tool in the matching Sparkle release exports it with `generate_keys --account kycle -x <file>` and imports it on another Mac with `generate_keys --account kycle -f <file>`. Use a private, access-restricted location for the exported file and delete it once it is stored safely. [Sparkle releases](https://github.com/sparkle-project/Sparkle/releases)

### Key recovery and rotation

Restore the original EdDSA key from the encrypted backup if a release machine is lost. With signed feeds required and `SUSignedFeedFailureExpirationInterval` set to `0`, an installed copy always needs a feed signed by the key it already trusts. If every copy of that private key is lost, distribute a signed, notarized replacement for users to download and install manually. The Developer ID alone cannot authenticate the feed.

For a planned EdDSA rotation, keep the old key to sign the transition feed. Sparkle's verification before extraction requires a Developer ID-signed DMG under the existing team for the archive fallback, with the enclosure signed by the new EdDSA key and the updated app embedding that key. The regular `.tar.xz` script is for unchanged EdDSA keys. Plan how older installs will keep reaching the transition feed before switching the latest feed to the new key. [Sparkle key rotation](https://sparkle-project.org/documentation/#rotating-signing-keys)

## Versioning

Versions are `MAJOR.MINOR.PATCH`, and each one is used for a single release only. **The first Kycle release is `1.0.0`**. Use a version above all previous versions. The script checks local and remote version tags and accepts an existing tag for the requested version only if it points to the release commit.

Each release also has a build number, which users don't see. Kycle's preference migrations compare against upstream AltTab's version numbers (for example `11.10.2`), so the build number continues above upstream instead of restarting: its major is the public major plus 12. Version `1.0.0` is build `13.0.0`, `1.2.3` is build `13.2.3`, `2.0.0` is build `14.0.0`. A copy built from source without the script is build `12.0.0`, below every release, so the updater offers it the latest one. The script derives it; you only ever type the public version. The public version goes into `CFBundleShortVersionString` (`MARKETING_VERSION`) and names the tag and the download; the build number goes into `CFBundleVersion` (`CURRENT_PROJECT_VERSION`) and into the appcast's `sparkle:version`, which is what Sparkle and the migrations compare.

## Making a release

1. Start from a clean checkout of a commit already on the current `origin/main` history. The script checks the live remote, so an unpublished local commit or a stale remote-tracking ref cannot authorize a release.
2. Run:

   ```sh
   KYCLE_NOTARY_PROFILE=kycle-notary scripts/release.sh 1.0.1
   ```

   Without `KYCLE_NOTARY_PROFILE`, the script skips notarization and prints a loud warning. Such a build is fine for testing the pipeline, but Gatekeeper blocks it on every other Mac, so don't publish it.

The script:

1. checks the version, available tools, the clean worktree and its `origin/main` ancestry, any existing tag for the version, and that `config/local.xcconfig` sets only the signing identity;
2. does a clean Release build with that version (log in `build/release/xcodebuild.log`);
3. checks the version keys, that the app records the commit it was built from (`KycleSourceCommit` in its `Info.plist`), that the bundle identifier and `SUPublicEDKey` are the committed ones (so a stray override in `config/local.xcconfig` can't produce a release existing installs would reject), `codesign --verify --deep --strict`, and that every Mach-O in the app carries your team's signature, a secure timestamp and the hardened runtime;
4. if a notary profile is set: zips the app (a throwaway file, because Apple's notary service doesn't accept tar archives), submits that zip, waits, staples the ticket to the app and checks it with Gatekeeper;
5. archives the app as `Kycle-<version>.tar.xz` (after stapling, so the ticket is inside), unpacks the archive again and requires the result to be identical to the built app (every file hash, symlink and permission) and to pass `codesign --verify --deep --strict`;
6. signs the archive with `sign_update --account kycle` (or `--ed-key-file` when `KYCLE_SPARKLE_KEY_FILE` is set) and checks the signature against the `SUPublicEDKey` in the built app;
7. writes `appcast.xml` with this release's version, minimum macOS, download URL, archive size and archive signature. Sparkle's `sign_update` embeds a separate EdDSA signature over the feed, then the script verifies it. The description is inline and covered by that signature;
8. writes `release-notes.md`, which names the source commit. Fill in what changed before publishing, after your last run of the script: each run replaces the file.

It leaves `build/release/v<version>/Kycle-<version>.tar.xz`, `appcast.xml` and `release-notes.md` there, plus the `.dSYM` of the app and of Sparkle for symbolicating crash logs (`build/` is gitignored). A successful notarized build also records the commit and both asset hashes in `publish.sha256`. Re-running the build replaces that release's output.

### How Sparkle's helpers are signed

Sparkle's `Autoupdate` and `Updater.app` are vendored ad-hoc signed. `Autoupdate` is exactly as Sparkle ships it; `Updater.app` has its `Info.plist` localization entries edited by `vendor/scripts/update_sparkle.sh` and is then ad-hoc sealed again. The app's "Copy Sparkle Helpers" build phase (`scripts/copy_sparkle_helpers.sh`) signs each helper, and then `Sparkle.framework`, with the identity the build uses: hardened runtime, a secure timestamp in Release, no `--deep`. This follows Sparkle's [manual re-signing instructions](https://sparkle-project.org/documentation/sandboxing/#code-signing). So a release only contains code signed by you.

Release uses macOS library validation. The app loads Apple system libraries and the embedded, same-team `Sparkle.framework`. The two updater executables only link Apple system libraries. Debug retains its exception for Xcode's ad-hoc-signed `PackageFrameworks` copy.

### Why a tar.xz

The download is a `.tar.xz`, about a third smaller than the zip it replaced (2.51 MB against 3.68 MB for the same build). Sparkle uses the download's suggested filename to pick the unarchiver. For `.tar.xz`, `Autoupdate` runs `/usr/bin/tar -zxC <directory>` and macOS's bsdtar detects xz compression automatically. The enclosure's `type` stays `application/octet-stream`. [Sparkle's unarchiver](https://github.com/sparkle-project/Sparkle/blob/2.10.1/Autoupdate/SUPipedUnarchiver.m)

People who download the release by hand can open it with a double-click: Archive Utility unpacks a `.tar.xz` to an identical app.

## Publishing

Edit `build/release/v<version>/release-notes.md` and keep its line identifying the source. From the same clean commit, publish with:

```sh
scripts/release.sh 1.0.1 --publish
```

The script checks the local artifacts against the notarized build, creates a GitHub draft with both assets, downloads them back and compares their hashes, and checks the remote tag before publishing the draft as the latest release. It creates the tag at the verified commit when needed. This ordering keeps uploads compatible with GitHub immutable releases. If a failure leaves a draft, inspect and remove the unpublished draft before retrying. A matching remote tag can be reused. You can edit the published GitHub notes and add the release to `changelog.md`. Any change to the appcast bytes requires signing it again before building a new release. [GitHub immutable releases](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases)

## How installed copies find the update

The app's feed URL is `https://github.com/amanthanvi/kycle/releases/latest/download/appcast.xml`, and GitHub redirects it to the `appcast.xml` attached to the latest release. Sparkle then:

1. checks the appcast signature against the installed `SUPublicEDKey` when the installed copy requires signed feeds;
2. compares the item's `sparkle:version` with the installed `CFBundleVersion` and skips the update if macOS is older than `sparkle:minimumSystemVersion`;
3. downloads the archive and checks its EdDSA signature against the installed key before extraction on hardened builds, then validates the extracted app.

Kycle 1.0.0 uses Sparkle 2.9.1. With `SURequireSignedFeed` unset, that version sends the full response to its XML parser. `sign_update` embeds the feed signature in an XML comment, so the version, minimum OS and enclosure still parse normally. The old installer already handles `.tar.xz` and checks the archive against its installed EdDSA key after extraction. The usual same-key, same-signing-identity release can therefore add the signed-feed requirement for subsequent checks. This is source compatibility evidence; it does not exercise a live update or macOS trust prompts. [2.9.1 feed reader](https://github.com/sparkle-project/Sparkle/blob/2.9.1/Sparkle/SUAppcastDriver.m) · [2.9.1 update validator](https://github.com/sparkle-project/Sparkle/blob/2.9.1/Sparkle/SUUpdateValidator.m)

## Automating this later

The same steps could run in a GitHub Actions macOS job; this repository doesn't have one yet. It would need these secrets:

- the Developer ID certificate and its private key as a base64 `.p12`, its password, and a password for a temporary keychain to import it into;
- notarization credentials: an App Store Connect API key (`.p8` contents, key ID, issuer ID), or an Apple ID, app-specific password and team ID;
- the Sparkle private key, written to a file for the job.

The script already accepts the Sparkle key from a file: set `KYCLE_SPARKLE_KEY_FILE` to its path and it signs with `sign_update --ed-key-file` instead of reading the login keychain. The notary profile would still need a CI equivalent, since the script reads it from the keychain.
