#!/usr/bin/env bash
# Vendor Sparkle as: source library (we compile, DCE-friendly) + prebuilt helpers (ad-hoc signed, as
# upstream ships them; scripts/copy_sparkle_helpers.sh re-signs them with the build's identity).
# Usage: ./vendor/scripts/update_sparkle.sh --update
#
# The Sparkle library target in upstream's xcodeproj compiles 67 .m files across 6 directories
# (Sparkle, Autoupdate, Downloader, InstallerConnection, InstallerLauncher, InstallerStatus) plus
# the ed25519 C library. The 23 public headers (and what consumers should import) live in
# Sparkle.framework/Versions/B/Headers/ in the prebuilt release. We mirror all of this into a
# single SPM target under vendor/Sparkle/Sources/Sparkle/, except internal headers that no vendored
# source imports, directly or through another header.
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

UPSTREAM_VERSION="2.10.1"
# What the 2.10.1 tag (lightweight) points to: GitHub REST git/ref/tags/2.10.1.
UPSTREAM_COMMIT="ab7d71291238df6e0492143b120c9b696a35f603"
# GitHub REST release asset 673946481, `digest` from releases/tags/2.10.1; confirmed with shasum -a 256.
RELEASE_SHA256="1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27"
RELEASE_URL="https://github.com/sparkle-project/Sparkle/releases/download/${UPSTREAM_VERSION}/Sparkle-${UPSTREAM_VERSION}.tar.xz"
GIT_URL="https://github.com/sparkle-project/Sparkle.git"
VENDOR_DEST="vendor/Sparkle"

# Exact .m files the upstream "Sparkle" framework target compiles. Extracted from
# Sparkle.xcodeproj's PBXSourcesBuildPhase for that target. 67 files, sorted.
SPARKLE_LIB_SOURCES=(
    Autoupdate/SPUInstallationInfo.m
    Autoupdate/SPUInstallationInputData.m
    Autoupdate/SPUMessageTypes.m
    Autoupdate/SUCodeSigningVerifier.m
    Autoupdate/SUSignatureVerifier.m
    Downloader/SPUDownloader.m
    InstallerConnection/SUInstallerConnection.m
    InstallerConnection/SUXPCInstallerConnection.m
    InstallerLauncher/SUInstallerLauncher.m
    InstallerStatus/SUInstallerStatus.m
    InstallerStatus/SUXPCInstallerStatus.m
    Sparkle/SPUAppcastItemState.m
    Sparkle/SPUAppcastItemStateResolver.m
    Sparkle/SPUAutomaticUpdateDriver.m
    Sparkle/SPUBasicUpdateDriver.m
    Sparkle/SPUCoreBasedUpdateDriver.m
    Sparkle/SPUDownloadData.m
    Sparkle/SPUDownloadDriver.m
    Sparkle/SPUDownloadedUpdate.m
    Sparkle/SPUExtractSignedFeed.m
    Sparkle/SPUInformationalUpdate.m
    Sparkle/SPUInstallerDriver.m
    Sparkle/SPULocalCacheDirectory.m
    Sparkle/SPUNoUpdateFoundInfo.m
    Sparkle/SPUProbeInstallStatus.m
    Sparkle/SPUProbingUpdateDriver.m
    Sparkle/SPUScheduledUpdateDriver.m
    Sparkle/SPUSecureCoding.m
    Sparkle/SPUSkippedUpdate.m
    Sparkle/SPUStandardUpdaterController.m
    Sparkle/SPUStandardUserDriver.m
    Sparkle/SPUStandardVersionDisplay.m
    Sparkle/SPUUIBasedUpdateDriver.m
    Sparkle/SPUUpdatePermissionRequest.m
    Sparkle/SPUUpdater.m
    Sparkle/SPUUpdaterCycle.m
    Sparkle/SPUUpdaterSettings.m
    Sparkle/SPUUpdaterTimer.m
    Sparkle/SPUUserAgent+Private.m
    Sparkle/SPUUserInitiatedUpdateDriver.m
    Sparkle/SPUUserUpdateState.m
    Sparkle/SPUVerifierInformation.m
    Sparkle/SPUXPCServiceInfo.m
    Sparkle/SUAppcast.m
    Sparkle/SUAppcastDriver.m
    Sparkle/SUAppcastItem.m
    Sparkle/SUApplicationInfo.m
    Sparkle/SUConstants.m
    Sparkle/SUFileManager.m
    Sparkle/SUHost.m
    Sparkle/SULegacyWebView.m
    Sparkle/SULog+NSError.m
    Sparkle/SULog.m
    Sparkle/SUOperatingSystem.m
    Sparkle/SUPhasedUpdateGroupInfo.m
    Sparkle/SUReleaseNotesCommon.m
    Sparkle/SUSignatures.m
    Sparkle/SUStandardVersionComparator.m
    Sparkle/SUStatusController.m
    Sparkle/SUSystemProfiler.m
    Sparkle/SUTextViewReleaseNotesView.m
    Sparkle/SUTouchBarButtonGroup.m
    Sparkle/SUUpdateAlert.m
    Sparkle/SUUpdatePermissionPrompt.m
    Sparkle/SUUpdatePermissionResponse.m
    Sparkle/SUUpdater.m
    Sparkle/SUWKWebView.m
)

require_update_flag "${1:-}" "$0" "refreshes $VENDOR_DEST to Sparkle $UPSTREAM_VERSION (source library + prebuilt helpers)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/sparkle.XXXXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "→ fetching Sparkle source @ $UPSTREAM_COMMIT"
git init --quiet "$TMP/src"
git -C "$TMP/src" fetch --quiet --depth=1 --no-tags "$GIT_URL" "$UPSTREAM_COMMIT"
[ "$(git -C "$TMP/src" rev-parse 'FETCH_HEAD^{commit}')" = "$UPSTREAM_COMMIT" ] || { echo "ERROR: Sparkle commit mismatch" >&2; exit 1; }
git -C "$TMP/src" checkout --quiet --detach "$UPSTREAM_COMMIT"

ARCHIVE="$TMP/${RELEASE_URL##*/}"
echo "→ downloading ${ARCHIVE##*/}"
curl -fsSL "$RELEASE_URL" -o "$ARCHIVE"
printf '%s  %s\n' "$RELEASE_SHA256" "$ARCHIVE" | shasum -a 256 --check
tar -xf "$ARCHIVE" -C "$TMP"
PREBUILT_FW="$TMP/Sparkle.framework"

DEST="$TMP/vendor"
rebuild_dest "$DEST" Sources/Sparkle/include/Sparkle Sources/Sparkle/internal Sources/Sparkle/ed25519 Helpers bin
if [ -d "$VENDOR_DEST/patches" ]; then
    cp -R "$VENDOR_DEST/patches" "$DEST/"
fi

# Headers split:
#   - The 23 public-API headers (from the prebuilt framework's Headers/) go in include/Sparkle/.
#     These define the module's umbrella surface — what Sparkle.h imports.
#   - Every other .h (internal) goes in internal/ alongside the .m files.
#     Internal headers stay reachable via `#import "Foo.h"` (cSettings.headerSearchPath("internal"))
#     but aren't visible to the module verifier.
# Headers that need to live in include/Sparkle/ so internal code can reach them via
# <Sparkle/X.h> imports. Two groups:
#   - Public API (23 headers from Sparkle.framework/Versions/B/Headers/) — what consumers import.
#   - Cross-target internal headers (7 headers from PrivateHeaders/) — internal code references
#     them via <Sparkle/X.h> because in upstream's framework build they live alongside public
#     ones inside Sparkle.framework/Versions/B/PrivateHeaders/.
SPARKLE_PUBLIC_HEADERS=(
    SPUAppcastSigningValidationStatus.h SPUDownloadData.h SPUStandardUpdaterController.h
    SPUStandardUserDriver.h SPUStandardUserDriverDelegate.h SPUUpdateCheck.h
    SPUUpdatePermissionRequest.h SPUUpdater.h SPUUpdaterDelegate.h SPUUpdaterSettings.h
    SPUUserDriver.h SPUUserUpdateState.h SUAppcast.h SUAppcastItem.h SUErrors.h SUExport.h
    SUStandardVersionComparator.h SUUpdatePermissionResponse.h SUUpdater.h SUUpdaterDelegate.h
    SUVersionComparisonProtocol.h SUVersionDisplayProtocol.h Sparkle.h
    SPUAppcastItemStateResolver.h SPUGentleUserDriverReminders.h SPUInstallationType.h
    SPUStandardUserDriver+Private.h SPUUserAgent+Private.h SUAppcastItem+Private.h
    SUInstallerLauncher+Private.h
)

# Newline-separated public-header basenames (no associative arrays: macOS ships bash 3.2).
PUBLIC_HEADER_LIST="$(printf '%s\n' "${SPARKLE_PUBLIC_HEADERS[@]}")"

# Walk every .h in the 6 library directories. Route public headers to include/Sparkle/,
# everything else to internal/.
for dir in Sparkle Autoupdate Downloader InstallerConnection InstallerLauncher InstallerStatus; do
    for src in "$TMP/src/$dir"/*.h; do
        [ -e "$src" ] || continue
        base="$(basename "$src")"
        if grep -Fxq -- "$base" <<< "$PUBLIC_HEADER_LIST"; then
            cp "$src" "$DEST/Sources/Sparkle/include/Sparkle/"
        else
            cp "$src" "$DEST/Sources/Sparkle/internal/"
        fi
    done
done

# 2. Copy only the .m files that compile into the library target (the 67 listed above).
for src in "${SPARKLE_LIB_SOURCES[@]}"; do
    cp "$TMP/src/$src" "$DEST/Sources/Sparkle/"
done
# Upstream imports "SUlog.h" here, but the header is SULog.h, which a case-sensitive disk doesn't match.
sed -i '' 's/#import "SUlog.h"/#import "SULog.h"/' "$DEST/Sources/Sparkle/SPUNoUpdateFoundInfo.m"

# 3. Copy the xibs (compiled to .nib at SPM build time).
cp "$TMP/src/Sparkle/SUUpdateAlert.xib"              "$DEST/Sources/Sparkle/"
cp "$TMP/src/Sparkle/SUUpdatePermissionPrompt.xib"   "$DEST/Sources/Sparkle/"

# 4. Refresh English from upstream. The other tracked catalogs are Kycle's completed translations.
# Keep those catalogs and canonical locale names for Sparkle, including Indonesian, absent upstream.
for locale in resources/l10n/*.lproj; do
    name="$(basename "$locale")"
    catalog="$VENDOR_DEST/Sources/Sparkle/$name"
    case "$name" in
        en.lproj) catalog="$TMP/src/Sparkle/Base.lproj" ;;
        *)
            if [ ! -d "$catalog" ]; then
                catalog="$TMP/src/Sparkle/$name"
                [[ "$name" != zh-*.lproj ]] || catalog="$TMP/src/Sparkle/${name/zh-/zh_}"
            fi
            ;;
    esac
    cp -R "$catalog" "$DEST/Sources/Sparkle/$name"
done

# 5. Copy release-notes CSS from top-level Resources/.
cp "$TMP/src/Resources/ReleaseNotesColorStyle.css" "$DEST/Sources/Sparkle/"

# 6. Vendor ed25519 C source into a sub-target directory (compiled into the same library).
cp "$TMP/src/Vendor/ed25519-sparkle/src/"*.{c,h} "$DEST/Sources/Sparkle/ed25519/"

# Prune internal/*.h not transitively #import/#include'd by the vendored .m, ed25519 .c, or include/Sparkle/*.h.
# Drops private headers that belong only to unvendored Autoupdate/XPC targets.
python3 - "$DEST/Sources/Sparkle" <<'PY'
import os
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
inc_re = re.compile(r'^\s*#\s*(?:import|include)\s*["<]([^">]+)[">]')
headers = {}
for p in root.rglob('*.h'):
    headers.setdefault(p.name, []).append(p)
queue = [
    *root.glob('*.m'),
    *(root / 'ed25519').glob('*.c'),
    *(root / 'include/Sparkle').glob('*.h'),
]
visited = set()
while queue:
    cur = queue.pop()
    if cur in visited:
        continue
    visited.add(cur)
    for line in cur.read_text(errors='ignore').splitlines():
        m = inc_re.match(line)
        if m:
            for target in headers.get(os.path.basename(m.group(1)), ()):
                if target not in visited:
                    queue.append(target)
for p in (root / 'internal').glob('*.h'):
    if p not in visited:
        p.unlink()
PY

# Every quoted import must name a vendored header in its exact case, or a case-sensitive disk can't build it.
grep -rhoE '^[[:space:]]*#[[:space:]]*(import|include)[[:space:]]*"[^"]+"' "$DEST/Sources/Sparkle" \
    | sed -E 's/.*"(.*)"/\1/' | sort -u | while read -r header; do
        [ -n "$(find "$DEST/Sources/Sparkle" -name "$(basename "$header")" -print -quit)" ] \
            || { echo "ERROR: no vendored header is named exactly $header" >&2; exit 1; }
    done

# 7. Custom modulemap at include/ defines the umbrella module. Directory umbrella ("Sparkle")
#    means EVERY .h in include/Sparkle/ becomes a module member — this includes the 7 internal
#    cross-target headers we copied above. Without a directory umbrella, Clang's strict mode
#    rejects each header that the explicit umbrella header (Sparkle.h) doesn't #import.
cat > "$DEST/Sources/Sparkle/include/module.modulemap" <<'EOF'
module Sparkle {
    umbrella "Sparkle"
    export *
    module * { export * }
}
EOF

# 9. Prebuilt helpers from the release tarball, which ships them ad-hoc signed with the hardened
# runtime. They stay ad-hoc here, never signed with a Developer ID: whoever builds Kycle.app signs
# them with their own identity at build time (scripts/copy_sparkle_helpers.sh), so the committed
# copies carry nobody's identity.
cp -R "$PREBUILT_FW/Versions/B/Updater.app" "$DEST/Helpers/"
cp    "$PREBUILT_FW/Versions/B/Autoupdate"  "$DEST/Helpers/"
# Since Sparkle 2.10 the helper doesn't read our catalogs: its three strings are compiled in from upstream's
# translations (Sparkle/InstallerProgress/SPUInstallerProgressLocalizedStrings.h), so what upstream lacks there
# (all of Indonesian, Arabic's "Installing update…") shows in English. It picks the language with
# +[NSBundle preferredLocalizationsFromArray:], which only returns one that this Info.plist's
# CFBundleLocalizations lists, so listing Kycle's languages keeps the helper in a language the app also uses.
python3 - "$DEST/Helpers/Updater.app/Contents/Info.plist" <<'PY'
import plistlib
import sys
from pathlib import Path

path = Path(sys.argv[1])
info = plistlib.loads(path.read_bytes())
info['CFBundleLocalizations'] = sorted(p.stem for p in Path('resources/l10n').glob('*.lproj'))
path.write_bytes(plistlib.dumps(info, sort_keys=False))
PY
# Editing Info.plist broke Updater.app's seal; restore an ad-hoc one so the vendored copy verifies.
codesign --force --sign - --options runtime "$DEST/Helpers/Updater.app"

# 10. Only the sign_update CLI tool (drop generate_appcast, generate_keys, BinaryDelta).
cp "$TMP/bin/sign_update" "$DEST/bin/"
chmod +x "$DEST/bin/sign_update" "$DEST/Helpers/Autoupdate"

# 11. The licence, which also reproduces the notices of the third-party code Sparkle bundles (ed25519,
#     bsdiff, ...). The MIT terms require it to accompany every copy.
#     docs/acknowledgments.md reproduces this text for the app to show: update it if the diff touches it.
cp "$TMP/src/LICENSE" "$DEST/"

apply_local_patches "$DEST"

# Write Package.swift (regenerated each update so the manifest stays in sync with the layout).
cat > "$DEST/Package.swift" <<'EOF'
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Sparkle",
    defaultLocalization: "en",
    platforms: [.macOS(.v12)],
    products: [
        .library(name: "Sparkle", type: .dynamic, targets: ["Sparkle"]),
    ],
    targets: [
        .target(
            name: "Sparkle",
            path: "Sources/Sparkle",
            resources: [
                .process("SUUpdateAlert.xib"),
                .process("SUUpdatePermissionPrompt.xib"),
                .process("ReleaseNotesColorStyle.css"),
            ],
            publicHeadersPath: "include",
            cSettings: [
                // internal/ holds the private headers the sources import (public ones are in include/Sparkle/
                // via publicHeadersPath). Lets .m files use `#import "Foo.h"` for private headers.
                .headerSearchPath("internal"),
                // include/Sparkle/ for `#import "Foo.h"` style references to public headers.
                .headerSearchPath("include/Sparkle"),
                // include/ (parent of Sparkle/) for `#import <Sparkle/Foo.h>` style references —
                // used by private headers that depend on the public API.
                .headerSearchPath("include"),
                // Lets SUSignatureVerifier.m use `#import "ed25519.h"`.
                .headerSearchPath("ed25519"),

                // Defines from upstream's ConfigCommon.xcconfig + ConfigFramework.xcconfig.
                // Macros mapping objc_direct attributes — required for headers using SPU_OBJC_DIRECT.
                .define("SPU_OBJC_DIRECT", to: "__attribute__((objc_direct))"),
                .define("SPU_OBJC_DIRECT_MEMBERS", to: "__attribute__((objc_direct_members))"),
                // Identifies us as the Sparkle library build (not a Sparkle helper or consumer).
                .define("BUILDING_SPARKLE", to: "1"),
                // Feature toggles. Setting legacy code paths to 0 lets the linker strip them.
                .define("SPARKLE_BUILD_UI_BITS", to: "1"),
                .define("SPARKLE_COPY_LOCALIZATIONS", to: "1"),
                .define("SPARKLE_NORMALIZE_INSTALLED_APPLICATION_NAME", to: "0"),
                .define("SPARKLE_BUILD_LEGACY_SUUPDATER", to: "0"),
                .define("SPARKLE_BUILD_LEGACY_DSA_SUPPORT", to: "0"),
                .define("SPARKLE_BUILD_PACKAGE_SUPPORT", to: "0"),
                .define("SPARKLE_BUILD_LEGACY_DELTA_SUPPORT", to: "0"),
                .define("SPARKLE_BUILD_BZIP2_DELTA_SUPPORT", to: "0"),
                .define("GENERATE_APPCAST_BUILD_LEGACY_DSA_SUPPORT", to: "0"),
                // String constants the library references at runtime. We don't embed XPC services.
                .define("SPARKLE_BUNDLE_IDENTIFIER", to: "\"org.sparkle-project.Sparkle\""),
                .define("CURRENT_PROJECT_VERSION", to: "\"2065\""),
                .define("MARKETING_VERSION", to: "\"2.10.1\""),
                .define("SPARKLE_RELAUNCH_TOOL_NAME", to: "\"Autoupdate\""),
                .define("SPARKLE_INSTALLER_PROGRESS_TOOL_NAME", to: "\"Updater\""),
                .define("SPARKLE_INSTALLER_PROGRESS_TOOL_BUNDLE_ID", to: "\"org.sparkle-project.Sparkle.Updater\""),
                .define("SPARKLE_ICON_NAME", to: "\"AppIcon\""),
                .define("INSTALLER_LAUNCHER_NAME", to: "\"Installer\""),
                .define("INSTALLER_LAUNCHER_BUNDLE_ID", to: "\"org.sparkle-project.InstallerLauncher\""),
                .define("INSTALLER_LAUNCHER_XPC_SERVICE_EMBEDDED", to: "0"),
                .define("INSTALLER_CONNECTION_NAME", to: "\"InstallerConnection\""),
                .define("INSTALLER_CONNECTION_BUNDLE_ID", to: "\"org.sparkle-project.InstallerConnection\""),
                .define("INSTALLER_CONNECTION_XPC_SERVICE_EMBEDDED", to: "0"),
                .define("INSTALLER_STATUS_NAME", to: "\"InstallerStatus\""),
                .define("INSTALLER_STATUS_BUNDLE_ID", to: "\"org.sparkle-project.InstallerStatus\""),
                .define("INSTALLER_STATUS_XPC_SERVICE_EMBEDDED", to: "0"),
                .define("DOWNLOADER_NAME", to: "\"Downloader\""),
                .define("DOWNLOADER_BUNDLE_ID", to: "\"org.sparkle-project.DownloaderService\""),
                .define("DOWNLOADER_XPC_SERVICE_EMBEDDED", to: "0"),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("WebKit"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
            ]
        ),
    ]
)
EOF

write_upstream "$DEST" "$UPSTREAM_VERSION" "$RELEASE_URL"
printf 'COMMIT=%s\nSHA256=%s\n' "$UPSTREAM_COMMIT" "$RELEASE_SHA256" >> "$DEST/UPSTREAM"
rm -rf "$VENDOR_DEST"
mv "$DEST" "$VENDOR_DEST"
done_msg "$VENDOR_DEST" "$UPSTREAM_VERSION"
