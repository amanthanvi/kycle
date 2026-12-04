# Releasing Kycle

Releases are built on the maintainer's Mac by `scripts/release.sh`. The script builds, signs, notarizes, packages and checks a release. It does not publish, tag or push anything, or upload anything to GitHub: you do that afterwards with the `gh` command it prints. When a notary profile is set, it does submit a zip of the app to Apple's notary service.

## Prerequisites (one-time)

- **The GitHub repository must be public.** The app's update feed, its "Source code" and feedback links, and the download URL in the appcast are plain `github.com` URLs. On a private repository they need a login, so the updater and those links fail for everyone else. A public repository is also the simplest way to meet the GPL's requirement to offer the source alongside the binary.

- **Xcode** with its command line tools, and the [GitHub CLI](https://cli.github.com) (`gh`) for publishing.
- **A Developer ID Application certificate** in your login keychain. `config/release.xcconfig` signs with any certificate whose name starts with "Developer ID Application". If you have more than one, put the full name in the gitignored `config/local.xcconfig`:

  ```
  CODE_SIGN_IDENTITY = Developer ID Application: <Your Name> (<TEAMID>)
  ```

  Keep this identity the same from one release to the next. macOS ties Accessibility and Screen Recording grants to the signature, and Sparkle's guidance is to change either the Developer ID or the EdDSA key below in one update, [never both at once](https://sparkle-project.org/documentation/#rotating-signing-keys).
- **A notarytool keychain profile**, so the script can notarize without handling your Apple credentials itself. Create it once, using an [app-specific password](https://support.apple.com/102654) for your Apple Account:

  ```sh
  xcrun notarytool store-credentials kycle-notary --apple-id "<apple-id-email>" --team-id "<TEAMID>"
  ```

  It prompts for the password and stores it in your keychain under the profile name `kycle-notary` (any name works). An App Store Connect API key works too: `--key <AuthKey.p8> --key-id <id> --issuer <uuid>`.
- **The Sparkle update-signing key** in your login keychain, under the account `kycle`. It was created with Sparkle's `generate_keys --account kycle`, and its public half is the `SUPublicEDKey` built into the app. `vendor/Sparkle/bin/sign_update --account kycle` reads it from there. The first time, macOS may ask you to allow Keychain access.

  **Back up this private key**, offline and encrypted. Installed copies of Kycle accept an update only if its archive is signed with this key, or if the new app is signed with the same Developer ID as the installed copy and carries a new key that signs the archive (Sparkle's key rotation; the exact rule is under "How installed copies find the update"). If you lose the key, you can still update existing installs with a Developer ID Application certificate for the same Apple team and a new EdDSA key. If you also lose the ability to sign for that team, existing installs can't be updated, and their users have to download a new version by hand. `generate_keys` (in the `bin/` folder of the [Sparkle release](https://github.com/sparkle-project/Sparkle/releases) matching `vendor/Sparkle/UPSTREAM`) exports it with `generate_keys --account kycle -x <file>` and imports it on another Mac with `-f <file>`. Delete the exported file once it's stored safely.

## Versioning

Versions are `MAJOR.MINOR.PATCH`, and each one is used for a single release only. **The first Kycle release is `1.0.0`**, and every later one must be higher than the one before; the script refuses anything at or below the highest `v*` tag in the repository.

Each release also has a build number, which users don't see. Kycle's preference migrations compare against upstream AltTab's version numbers (for example `11.10.2`), so the build number continues above upstream instead of restarting: its major is the public major plus 12. Version `1.0.0` is build `13.0.0`, `1.2.3` is build `13.2.3`, `2.0.0` is build `14.0.0`. A copy built from source without the script is build `12.0.0`, below every release, so the updater offers it the latest one. The script derives it; you only ever type the public version. The public version goes into `CFBundleShortVersionString` (`MARKETING_VERSION`) and names the tag and the download; the build number goes into `CFBundleVersion` (`CURRENT_PROJECT_VERSION`) and into the appcast's `sparkle:version`, which is what Sparkle and the migrations compare.

## Making a release

1. Commit everything. The script refuses to run on a dirty tree, so the release matches a commit exactly.
2. Run:

   ```sh
   KYCLE_NOTARY_PROFILE=kycle-notary scripts/release.sh 1.0.0
   ```

   Without `KYCLE_NOTARY_PROFILE`, the script skips notarization and prints a loud warning. Such a build is fine for testing the pipeline, but Gatekeeper blocks it on every other Mac, so don't publish it.

The script:

1. checks the version, the tools, that the tree is clean, and that `config/local.xcconfig` sets nothing besides the signing identity and team, `CODE_SIGN_IDENTITY` and `DEVELOPMENT_TEAM` (so the release depends only on committed build settings);
2. does a clean Release build with that version (log in `build/release/xcodebuild.log`);
3. checks the version keys, that the app records the commit it was built from (`KycleSourceCommit` in its `Info.plist`), that the bundle identifier and `SUPublicEDKey` are the committed ones (so a stray override in `config/local.xcconfig` can't produce a release existing installs would reject), `codesign --verify --deep --strict`, and that every Mach-O in the app carries your team's signature, a secure timestamp and the hardened runtime;
4. if a notary profile is set: zips the app (a throwaway file, because Apple's notary service doesn't accept tar archives), submits that zip, waits, staples the ticket to the app and checks it with Gatekeeper;
5. archives the app as `Kycle-<version>.tar.xz` (after stapling, so the ticket is inside), unpacks the archive again and requires the result to be identical to the built app (every file hash, symlink and permission) and to pass `codesign --verify --deep --strict`;
6. signs the archive with `sign_update --account kycle` (or `--ed-key-file` when `KYCLE_SPARKLE_KEY_FILE` is set) and checks the signature against the `SUPublicEDKey` in the built app;
7. writes `appcast.xml`, listing just this release: version, minimum macOS (`MACOSX_DEPLOYMENT_TARGET` from `config/base.xcconfig`), download URL, size and EdDSA signature;
8. writes `release-notes.md`, which names the source commit. Fill in what changed before publishing, after your last run of the script: each run replaces the file.

It leaves `build/release/v<version>/Kycle-<version>.tar.xz`, `appcast.xml` and `release-notes.md` there, plus the `.dSYM` of the app and of Sparkle for symbolicating crash logs (`build/` is gitignored). Re-running it replaces that release's output. The `gh release create` command is printed only for a notarized build.

### How Sparkle's helpers are signed

Sparkle's `Autoupdate` and `Updater.app` are vendored ad-hoc signed. `Autoupdate` is exactly as Sparkle ships it; `Updater.app` has its `Info.plist` localization entries edited by `vendor/scripts/update_sparkle.sh` and is then ad-hoc sealed again. The app's "Copy Sparkle Helpers" build phase (`scripts/copy_sparkle_helpers.sh`) signs each helper, and then `Sparkle.framework`, with the identity the build uses: hardened runtime, a secure timestamp in Release, no `--deep`. This follows Sparkle's [manual re-signing instructions](https://sparkle-project.org/documentation/sandboxing/#code-signing). So a release only contains code signed by you.

### Why a tar.xz

The download is a `.tar.xz`, about a third smaller than the zip it replaced (2.51 MB against 3.68 MB for the same build). Sparkle picks its unarchiver from the downloaded file's name, which it takes from the response's suggested filename, so the asset must keep the `.tar.xz` ending. For that suffix its installer helper (`Autoupdate`) runs `/usr/bin/tar -zxC <directory>` (Sparkle 2.9.1, `Autoupdate/SUPipedUnarchiver.m` lines 26-28 and 39). The `-z` is harmless on an xz file: macOS's `tar` is bsdtar, which recognizes the compression itself. Nothing has to be installed on the user's Mac, and nothing in the app changes. The enclosure's `type` stays `application/octet-stream`, which Sparkle doesn't use to choose an unarchiver.

People who download the release by hand can open it with a double-click: Archive Utility unpacks a `.tar.xz` to an identical app.

## Publishing

Push the commit you built from, then run the `gh release create` command the script printed. It looks like this:

```sh
gh release create v1.0.0 --repo amanthanvi/kycle --target <commit> --title "Kycle 1.0.0" --notes-file build/release/v1.0.0/release-notes.md \
  build/release/v1.0.0/Kycle-1.0.0.tar.xz build/release/v1.0.0/appcast.xml
```

That creates the `v1.0.0` tag on GitHub and uploads both files. Publish it as a normal release, not a draft or pre-release, so it becomes the "latest" one. You can edit the notes on GitHub afterwards. Add each Kycle release to the top of `changelog.md` with a link to its GitHub release notes.

## How installed copies find the update

The app's feed URL is `https://github.com/amanthanvi/kycle/releases/latest/download/appcast.xml`. GitHub redirects the request to the latest release's `appcast.xml` on its release asset host. Sparkle then:

1. compares the item's `sparkle:version` with the installed `CFBundleVersion`, and skips the update if the Mac's macOS is older than `sparkle:minimumSystemVersion`;
2. downloads the archive from the enclosure URL, which points at that same release;
3. unpacks the archive. The new app must be code-signed and must carry an update signing key (`SUPublicEDKey` in Kycle's releases; Sparkle would also accept the older DSA kind). Sparkle then installs it only if the archive's EdDSA signature verifies with the `SUPublicEDKey` built into the installed copy, or if the new app meets the installed copy's code-signing requirement (the same Developer ID and bundle identifier) and the archive verifies with the new app's `SUPublicEDKey`.

So each release must upload its own `appcast.xml`, and the archive name and tag must match what the appcast says. The script makes sure of both.

## Automating this later

The same steps could run in a GitHub Actions macOS job; this repository doesn't have one yet. It would need these secrets:

- the Developer ID certificate and its private key as a base64 `.p12`, its password, and a password for a temporary keychain to import it into;
- notarization credentials: an App Store Connect API key (`.p8` contents, key ID, issuer ID), or an Apple ID, app-specific password and team ID;
- the Sparkle private key, written to a file for the job.

The script already accepts the Sparkle key from a file: set `KYCLE_SPARKLE_KEY_FILE` to its path and it signs with `sign_update --ed-key-file` instead of reading the login keychain. The notary profile would still need a CI equivalent, since the script reads it from the keychain.
