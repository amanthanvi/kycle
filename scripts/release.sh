#!/usr/bin/env bash
# Builds a Kycle release on the maintainer's Mac: Release build signed with their Developer ID,
# optional notarization, tar.xz archive, Sparkle EdDSA signature, and a one-item appcast.xml.
# It publishes nothing: no tag, no push, no upload. It prints the `gh release create` command.
# See docs/releasing.md for the prerequisites.
#
# Usage: scripts/release.sh <version>         e.g. scripts/release.sh 1.0.0
# Environment:
#   KYCLE_NOTARY_PROFILE  notarytool keychain profile (`xcrun notarytool store-credentials`).
#                         Unset: notarization is skipped with a warning.
#   KYCLE_SPARKLE_KEY_FILE  file holding the Sparkle EdDSA private key (for CI). Unset: the key is read
#                         from the login Keychain, account "kycle".
set -euo pipefail

# Before the cd below, so a relative path is relative to the caller's directory.
case "${KYCLE_SPARKLE_KEY_FILE:-}" in
    "" | /*) ;;
    *) KYCLE_SPARKLE_KEY_FILE="$PWD/$KYCLE_SPARKLE_KEY_FILE" ;;
esac

REPO_SLUG="amanthanvi/kycle"
APP_NAME="Kycle"
BUNDLE_ID="com.amanthanvi.kycle"
SPARKLE_KEY_ACCOUNT="kycle"
# The build number continues upstream AltTab's numbering, because preference migrations compare against
# upstream's versions and ours must stay above them. Public 1.2.3 is build 13.2.3. Builds made from source
# before the first release are build 12.0.0, so 1.0.0 has to be above that for the updater to offer it.
BUILD_MAJOR_OFFSET=12

cd "$(dirname "$0")/.."
ROOT="$PWD"

die() { printf '\nerror: %s\n' "$*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }
warn() { printf '\n!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!\n'; printf '!!! %s\n' "$@"; printf '!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!\n'; } >&2

# 0 if $1 > $2, for dotted numeric versions.
version_gt() {
    local -a a b
    local i
    IFS=. read -ra a <<< "$1"
    IFS=. read -ra b <<< "$2"
    for i in 0 1 2; do
        (( ${a[i]:-0} > ${b[i]:-0} )) && return 0
        (( ${a[i]:-0} < ${b[i]:-0} )) && return 1
    done
    return 1
}

[ $# -eq 1 ] || die "usage: scripts/release.sh <version>   (e.g. 1.0.0)"
VERSION="$1"
# No leading zeros: bash arithmetic reads 08 as a malformed octal number.
NUMBER='(0|[1-9][0-9]*)'
[[ "$VERSION" =~ ^$NUMBER\.$NUMBER\.$NUMBER$ ]] || die "version must look like 1.0.0 (no leading zeros), got '$VERSION'"
[ "${BASH_REMATCH[1]}" -ge 1 ] || die "version must be 1.0.0 or above: the build number has to stay above upstream's (see docs/releasing.md)"
BUILD_VERSION="$((BASH_REMATCH[1] + BUILD_MAJOR_OFFSET)).${BASH_REMATCH[2]}.${BASH_REMATCH[3]}"

TAG="v$VERSION"
ARCHIVE_NAME="$APP_NAME-$VERSION.tar.xz"
DOWNLOAD_URL="https://github.com/$REPO_SLUG/releases/download/$TAG/$ARCHIVE_NAME"
RELEASE_DIR="$ROOT/build/release"
DERIVED_DATA="$RELEASE_DIR/DerivedData"
OUT="$RELEASE_DIR/$TAG"
APP="$DERIVED_DATA/Build/Products/Release/$APP_NAME.app"
ARCHIVE="$OUT/$ARCHIVE_NAME"
APPCAST="$OUT/appcast.xml"
NOTES="$OUT/release-notes.md"
BUILD_LOG="$RELEASE_DIR/xcodebuild.log"
SIGN_UPDATE="$ROOT/vendor/Sparkle/bin/sign_update"
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT

step "Checking tools"
for tool in git xcodebuild xcrun codesign ditto zip tar shasum plutil spctl stat file xmllint; do
    command -v "$tool" >/dev/null || die "'$tool' not found (install Xcode and its command line tools)"
done
xcrun --find swift >/dev/null 2>&1 || die "'swift' not found through xcrun (install Xcode)"
[ -x "$SIGN_UPDATE" ] || die "$SIGN_UPDATE is missing or not executable"
if [ -n "${KYCLE_NOTARY_PROFILE:-}" ]; then
    xcrun --find notarytool >/dev/null 2>&1 || die "'notarytool' not found through xcrun (needs Xcode 13+)"
    xcrun --find stapler >/dev/null 2>&1 || die "'stapler' not found through xcrun"
fi
if [ -n "${KYCLE_SPARKLE_KEY_FILE:-}" ]; then
    { [ -f "$KYCLE_SPARKLE_KEY_FILE" ] && [ -r "$KYCLE_SPARKLE_KEY_FILE" ]; } || die "KYCLE_SPARKLE_KEY_FILE is set but '$KYCLE_SPARKLE_KEY_FILE' is not a readable file"
fi

step "Checking the working tree"
[ -z "$(git status --porcelain)" ] || die "the working tree has uncommitted or untracked changes; commit or remove them first (git status)"
COMMIT="$(git rev-parse HEAD)"
echo "Releasing $TAG from commit $COMMIT"

# The release must be buildable from its tagged source alone, so the gitignored local file may only
# choose who signs it.
[ -z "${XCODE_XCCONFIG_FILE:-}" ] || die "XCODE_XCCONFIG_FILE is set; a release must not depend on uncommitted build settings"
if [ -f config/local.xcconfig ]; then
    extra_settings="$(sed -E 's://.*$::' config/local.xcconfig | tr -d '\r' \
        | awk -F= '{ n = $1; gsub(/[[:space:]]/, "", n); sub(/\[.*/, "", n) } n != "" && n != "CODE_SIGN_IDENTITY" && n != "DEVELOPMENT_TEAM" { print n }' \
        | sort -u | tr '\n' ' ')"
    [ -z "$extra_settings" ] || die "config/local.xcconfig sets more than the signing identity (${extra_settings% }); a release must not depend on uncommitted build settings"
fi

# Installed copies only accept a higher version, so a release at or below an earlier one would never be offered.
LATEST_TAG="$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -n 1)"
if [ -n "$LATEST_TAG" ]; then
    version_gt "$VERSION" "${LATEST_TAG#v}" || die "version must be above the latest release tag $LATEST_TAG"
fi

# The key every installed copy trusts. A build that embeds another one (a stray override in the
# gitignored config/local.xcconfig) would verify against itself and still strand those installs.
COMMITTED_ED_PUBLIC_KEY="$(awk '/^SPARKLE_PUBLIC_ED_KEY *=/ { sub(/^[^=]*= */, ""); print; exit }' config/base.xcconfig)"
[ -n "$COMMITTED_ED_PUBLIC_KEY" ] || die "could not read SPARKLE_PUBLIC_ED_KEY from config/base.xcconfig"

MIN_SYSTEM_VERSION="$(awk -F ' *= *' '$1 == "MACOSX_DEPLOYMENT_TARGET" { print $2 }' config/base.xcconfig)"
[[ "$MIN_SYSTEM_VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]] || die "could not read a bare MACOSX_DEPLOYMENT_TARGET from config/base.xcconfig (got '$MIN_SYSTEM_VERSION')"

step "Building $APP_NAME $VERSION (build $BUILD_VERSION, Release); log: ${BUILD_LOG#"$ROOT"/}"
mkdir -p "$RELEASE_DIR"
rm -rf "$DERIVED_DATA" "$OUT"
if ! xcodebuild -project alt-tab-macos.xcodeproj -scheme Release -configuration Release \
        -derivedDataPath "$DERIVED_DATA" MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_VERSION" KYCLE_SOURCE_COMMIT="$COMMIT" build >"$BUILD_LOG" 2>&1; then
    tail -n 40 "$BUILD_LOG" >&2
    die "the Release build failed; full log in $BUILD_LOG"
fi
[ -d "$APP" ] || die "build succeeded but $APP is missing"

step "Checking the app's version and code signatures"
info() { plutil -extract "$1" raw -o - "$APP/Contents/Info.plist"; }
[ "$(info CFBundleShortVersionString)" = "$VERSION" ] || die "CFBundleShortVersionString is '$(info CFBundleShortVersionString)', expected $VERSION"
[ "$(info CFBundleVersion)" = "$BUILD_VERSION" ] || die "CFBundleVersion is '$(info CFBundleVersion)', expected $BUILD_VERSION"
[ "$(info LSMinimumSystemVersion)" = "$MIN_SYSTEM_VERSION" ] || die "LSMinimumSystemVersion is '$(info LSMinimumSystemVersion)', expected $MIN_SYSTEM_VERSION"
[ "$(info CFBundleIdentifier)" = "$BUNDLE_ID" ] || die "CFBundleIdentifier is '$(info CFBundleIdentifier)', expected $BUNDLE_ID; remove the override from config/local.xcconfig"
[ "$(info KycleSourceCommit)" = "$COMMIT" ] || die "the app's KycleSourceCommit is '$(info KycleSourceCommit)', expected $COMMIT"
# Paths baked into the binary would publish the builder's user name and folder layout.
! grep -rqF -- "$ROOT" "$APP" || die "the built app contains this checkout's path ($ROOT); look for #file or #filePath in the sources"
! grep -rqF -- "$HOME/" "$APP" || die "the built app contains a path under your home folder"
ED_PUBLIC_KEY="$(info SUPublicEDKey)" || die "the app's Info.plist has no SUPublicEDKey"
[ "$ED_PUBLIC_KEY" = "$COMMITTED_ED_PUBLIC_KEY" ] || die "the app embeds SUPublicEDKey '$ED_PUBLIC_KEY', not the committed one in config/base.xcconfig; remove the override from config/local.xcconfig"
codesign --verify --deep --strict "$APP" || die "codesign --verify --deep --strict rejected $APP"
signature_field() { codesign -dv "$2" 2>&1 | awk -F= -v k="$1" '$1 == k { print substr($0, length(k) + 2); exit }'; }
APP_TEAM="$(signature_field TeamIdentifier "$APP")"
if [ -z "$APP_TEAM" ] || [ "$APP_TEAM" = "not set" ]; then
    die "$APP_NAME.app has no team identifier; Release must be signed with a Developer ID (set CODE_SIGN_IDENTITY in config/local.xcconfig)"
fi
grep -q '^Authority=Developer ID Application' <<< "$(codesign -dvv "$APP" 2>&1)" || die "$APP_NAME.app is not signed with a 'Developer ID Application' certificate"
# Every Mach-O inside the bundle must carry the app's own team, a secure timestamp and the hardened
# runtime: notarization rejects anything else, and nothing may keep someone else's signature.
checked=0
while IFS= read -r -d '' file; do
    [[ "$(file -b "$file")" == Mach-O* ]] || continue
    rel="${file#"$APP"/}"
    details="$(codesign -dvv "$file" 2>&1)" || die "$rel is not signed"
    team="$(signature_field TeamIdentifier "$file")"
    [ "$team" = "$APP_TEAM" ] || die "$rel is signed by team '$team', not the app's team"
    grep -q '^Timestamp=' <<< "$details" || die "$rel has no secure timestamp"
    grep -q 'flags=.*runtime' <<< "$details" || die "$rel lacks the hardened runtime"
    checked=$((checked + 1))
done < <(find "$APP" -type f -print0)
echo "codesign --verify --deep --strict: OK; $checked Mach-O files signed by the app's team with timestamp and hardened runtime"

step "Keeping the debug symbols"
mkdir -p "$OUT"
# Kept beside the release for symbolicating crash logs; not part of what gets published. Sparkle's is
# needed too: the embedded Sparkle binary has no symbol names (scripts/copy_sparkle_helpers.sh).
SPARKLE_DSYM="$(dirname "$APP")/Sparkle.framework.dSYM"
for dsym in "$APP.dSYM" "$SPARKLE_DSYM"; do
    [ -d "$dsym" ] || die "the build left no $(basename "$dsym"); without it, crash logs from this release cannot be symbolicated"
    ditto "$dsym" "$OUT/$(basename "$dsym")"
done

if [ -n "${KYCLE_NOTARY_PROFILE:-}" ]; then
    # Apple's notary service takes a zip, not a tar. This one is only the submission; it lives in $SCRATCH and
    # is never published. The published archive is made below from the stapled app.
    NOTARY_ZIP="$SCRATCH/$APP_NAME-$VERSION-notarization-only.zip"
    # -y keeps symlinks as symlinks (Sparkle.framework is full of them), -X leaves out the macOS extra attributes.
    (cd "$(dirname "$APP")" && zip -q -y -r -X "$NOTARY_ZIP" "$(basename "$APP")")
    step "Notarizing with keychain profile '$KYCLE_NOTARY_PROFILE' (this uploads a zip of the app to Apple)"
    xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$KYCLE_NOTARY_PROFILE" --wait --timeout 30m \
        --output-format json > "$SCRATCH/notary.json" || true
    status="$(plutil -extract status raw -o - "$SCRATCH/notary.json" 2>/dev/null || true)"
    submission="$(plutil -extract id raw -o - "$SCRATCH/notary.json" 2>/dev/null || true)"
    if [ "$status" != "Accepted" ]; then
        [ -n "$submission" ] && xcrun notarytool log "$submission" --keychain-profile "$KYCLE_NOTARY_PROFILE" >&2 || true
        die "notarization did not succeed (status '${status:-unknown}', submission '${submission:-none}')"
    fi
    echo "Notarization accepted (submission $submission)"
    rm -f "$NOTARY_ZIP"
    xcrun stapler staple "$APP"
    xcrun stapler validate "$APP"
    spctl --assess --type execute -vv "$APP" || die "Gatekeeper rejected the notarized app"
    NOTARIZED=yes
else
    warn "KYCLE_NOTARY_PROFILE is not set: SKIPPING NOTARIZATION." \
         "Gatekeeper will block this build on every other Mac. Do not publish it." \
         "To notarize, see docs/releasing.md, then: KYCLE_NOTARY_PROFILE=<profile> scripts/release.sh $VERSION"
    NOTARIZED=no
    echo "Gatekeeper's verdict on the un-notarized app (a rejection is expected):"
    spctl --assess --type execute -vv "$APP" 2>&1 | sed 's/^/  /' || true
fi

step "Packaging $ARCHIVE_NAME"
# What the release is made of, for comparing the app with what comes out of the archive: a hash for every file,
# every symlink's target, and every entry's type and permission bits. Not mtimes or extended attributes,
# which the code signature does not cover.
tree_digest() {
    (cd "$1" && {
        find . -type f -exec shasum -a 256 {} +
        find . -type l -exec sh -c 'for link; do printf "link %s -> %s\n" "$link" "$(readlink "$link")"; done' sh {} +
        find . -exec stat -f 'mode %Lp %HT %N' {} +
    } | LC_ALL=C sort)
}
# The app is archived as a tar.xz, about a third smaller than the zip it replaced; Sparkle's installer
# unpacks it with /usr/bin/tar (see docs/releasing.md).
#   --no-xattrs --no-acls     bsdtar otherwise stores the build Mac's extended attributes and ACLs (quarantine and
#                             provenance marks, say) as pax headers, and tar restores them on the user's Mac.
#                             Nothing the code signature seals lives in one; the stapled ticket is a plain file.
#   --no-mac-metadata         no AppleDouble "._name" entries, which Archive Utility and non-macOS tars would
#                             extract as stray files inside the signed bundle and break its seal.
#   --uid 0 --gid 0 --uname root --gname wheel
#                             no build-machine user in the archive, and the owner an app in /Applications has.
#                             Extraction as a normal user ignores it.
#   xz:compression-level=6    the default, named so it stays put. Measured on the 8.8 MB tar of a Release build:
#                             level 0 3.07 MB, 3 2.69 MB, 6 to 9 and "extreme" all 2.51 MB. Levels above 6 only
#                             enlarge the dictionary past the size of the input, so they gain nothing and make
#                             unpacking need up to 65 MB of memory instead of 8 MB. One thread (libarchive's
#                             default), so the same input gives the same bytes.
# Symlinks (Sparkle.framework's) are archived as symlinks, which is bsdtar's default.
rm -f "$ARCHIVE"
tar -c -J --options xz:compression-level=6 --no-mac-metadata --no-xattrs --no-acls \
    --uid 0 --gid 0 --uname root --gname wheel \
    -C "$(dirname "$APP")" -f "$ARCHIVE" "$(basename "$APP")"
# Unpack the archive as a downloader would and require the app back, byte for byte, with a valid signature.
mkdir "$SCRATCH/unpacked"
tar -x -f "$ARCHIVE" -C "$SCRATCH/unpacked"
UNPACKED_APP="$SCRATCH/unpacked/$APP_NAME.app"
[ -d "$UNPACKED_APP" ] || die "$ARCHIVE_NAME does not unpack to $APP_NAME.app"
[ "$(ls -A "$SCRATCH/unpacked")" = "$APP_NAME.app" ] || die "$ARCHIVE_NAME unpacks to more than $APP_NAME.app"
stray="$(find "$SCRATCH/unpacked" \( -name '._*' -o -name '__MACOSX' \) | head -n 1)"
[ -z "$stray" ] || die "$ARCHIVE_NAME contains macOS metadata files (${stray#"$SCRATCH"/unpacked/}); the tar options did not keep them out"
tree_digest "$APP" > "$SCRATCH/app.digest"
tree_digest "$UNPACKED_APP" > "$SCRATCH/unpacked.digest"
cmp -s "$SCRATCH/app.digest" "$SCRATCH/unpacked.digest" || die "the unpacked $ARCHIVE_NAME differs from the built app (file hashes, links and modes: $(diff "$SCRATCH/app.digest" "$SCRATCH/unpacked.digest" | head -n 5 | tr '\n' ';'))"
codesign --verify --deep --strict "$UNPACKED_APP" || die "codesign --verify --deep --strict rejected the app unpacked from $ARCHIVE_NAME"
echo "Unpacked $ARCHIVE_NAME is identical to the built app ($(wc -l < "$SCRATCH/app.digest" | tr -d ' ') entries) and passes codesign --verify --deep --strict"

if [ -n "${KYCLE_SPARKLE_KEY_FILE:-}" ]; then
    step "Signing the archive for Sparkle (key file from KYCLE_SPARKLE_KEY_FILE)"
    # On a malformed key, sign_update prints the key file's contents to stdout. Never echo this capture.
    signature_and_length="$("$SIGN_UPDATE" --ed-key-file "$KYCLE_SPARKLE_KEY_FILE" "$ARCHIVE")" || die "sign_update failed with the key file"
else
    step "Signing the archive for Sparkle (Keychain account '$SPARKLE_KEY_ACCOUNT'; macOS may ask to allow Keychain access)"
    signature_and_length="$("$SIGN_UPDATE" --account "$SPARKLE_KEY_ACCOUNT" "$ARCHIVE")" || die "sign_update failed; is the Sparkle key in this Mac's login Keychain under account '$SPARKLE_KEY_ACCOUNT'?"
fi
ED_SIGNATURE="$(sed -nE 's/.*sparkle:edSignature="([^"]+)".*/\1/p' <<< "$signature_and_length")"
LENGTH="$(stat -f %z "$ARCHIVE")"
[ -n "$ED_SIGNATURE" ] || die "could not read the signature from sign_update's output"
grep -q "length=\"$LENGTH\"" <<< "$signature_and_length" || die "sign_update's length doesn't match the archive's size ($LENGTH)"
# Installed copies verify updates against their own SUPublicEDKey, so check against the one this
# build embeds. A mismatch means the signing key (Keychain or file) or the app's key is wrong; publishing would
# strand every install.
cat > "$SCRATCH/verify.swift" <<'SWIFT'
import CryptoKit
import Foundation
let args = CommandLine.arguments
guard args.count == 4, let keyData = Data(base64Encoded: args[1]), let signature = Data(base64Encoded: args[2]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
      let file = FileManager.default.contents(atPath: args[3]) else { exit(2) }
exit(key.isValidSignature(signature, for: file) ? 0 : 1)
SWIFT
xcrun swift "$SCRATCH/verify.swift" "$ED_PUBLIC_KEY" "$ED_SIGNATURE" "$ARCHIVE" \
    || die "the archive's EdDSA signature does not verify with the app's SUPublicEDKey ($ED_PUBLIC_KEY)"
echo "EdDSA signature verifies with the app's SUPublicEDKey"

step "Writing appcast.xml"
PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
cat > "$APPCAST" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>$APP_NAME</title>
    <link>https://github.com/$REPO_SLUG</link>
    <language>en</language>
    <item>
      <title>Version $VERSION</title>
      <pubDate>$PUB_DATE</pubDate>
      <sparkle:version>$BUILD_VERSION</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_SYSTEM_VERSION</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/$REPO_SLUG/releases/tag/$TAG</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<p><a href="https://github.com/$REPO_SLUG/releases/tag/$TAG">Release notes for $APP_NAME $VERSION</a></p>]]></description>
      <enclosure url="$DOWNLOAD_URL" length="$LENGTH" type="application/octet-stream" sparkle:edSignature="$ED_SIGNATURE"/>
    </item>
  </channel>
</rss>
XML
xmllint --noout "$APPCAST" || die "the generated appcast.xml is not well-formed XML"

# GPL-3.0 section 6: whoever gets the binary must be able to find the exact source it was built from.
cat > "$NOTES" <<EOF
## What's new

- (describe the changes)

## Source

This release was built from commit [${COMMIT:0:12}](https://github.com/$REPO_SLUG/tree/$COMMIT), tagged $TAG. The "Source code" archives below are that commit. Kycle is free software under [GPL-3.0](https://github.com/$REPO_SLUG/blob/$COMMIT/LICENCE.md), with no warranty.
EOF

step "Done"
echo "Output (not published):"
ls -l "$ARCHIVE" "$APPCAST" "$NOTES"
if [ "$NOTARIZED" = no ]; then
    warn "This build is NOT notarized. Gatekeeper blocks it on other Macs; don't publish it." \
         "Run again with KYCLE_NOTARY_PROFILE set to get a publishable build."
    exit 0
fi
cat <<EOF

To publish, push commit ${COMMIT:0:12} to GitHub, then run:

  gh release create $TAG --repo $REPO_SLUG --target $COMMIT --title "$APP_NAME $VERSION" --notes-file "${NOTES#"$ROOT"/}" \\
    "${ARCHIVE#"$ROOT"/}" "${APPCAST#"$ROOT"/}"

Edit ${NOTES#"$ROOT"/} first to say what changed; keep its line naming the source commit.
Running this script again replaces that file.

Installed copies poll https://github.com/$REPO_SLUG/releases/latest/download/appcast.xml,
so this release must be published as the latest one (not a draft or pre-release).
EOF
