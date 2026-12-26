#!/usr/bin/env bash
# Vendor ShortcutRecorder as pure source. No helpers, no prebuilt binaries.
# Usage: ./vendor/scripts/update_shortcut_recorder.sh --update
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

UPSTREAM_COMMIT="52c6273d233f7794e4fd5d22f50d2de0e4e41b19"
UPSTREAM_BRANCH="alt-tab-current"
GIT_URL="https://github.com/lwouis/ShortcutRecorder.git"
VENDOR_DEST="vendor/ShortcutRecorder"

require_update_flag "${1:-}" "$0" "refreshes $VENDOR_DEST to ${UPSTREAM_COMMIT:0:8}"
mktempdir

UPSTREAM_SHA="$(git_clone_commit "$GIT_URL" "$UPSTREAM_COMMIT" "$TMP/src")"

DEST="$TMP/vendor"
rebuild_dest "$DEST" Sources/ShortcutRecorder/include/ShortcutRecorder

# Only the units Kycle reaches. Drops SRKeyBindingTransformer, SRKeyEquivalentTransformer,
# SRKeyEquivalentModifierMaskTransformer, SRShortcutAction, SRShortcutController, and SRShortcutValidator.
# .m files go at the target root; headers go into include/ShortcutRecorder/ so SPM's
# publicHeadersPath = "include" resolves `#import <ShortcutRecorder/Foo.h>`.
KEPT_UNITS=(
    SRCommon
    SRKeyCodeTransformer
    SRModifierFlagsTransformer
    SRRecorderControl
    SRRecorderControlStyle
    SRShortcut
    SRShortcutFormatter
)
for unit in "${KEPT_UNITS[@]}"; do
    cp "$TMP/src/Library/$unit.m" "$DEST/Sources/ShortcutRecorder/"
    cp "$TMP/src/Library/$unit.h" "$DEST/Sources/ShortcutRecorder/include/ShortcutRecorder/"
done
cp "$TMP/src/Library/ShortcutRecorder.h" "$DEST/Sources/ShortcutRecorder/include/ShortcutRecorder/"

# Resources at the target root. SPM auto-detects .xcassets and .lproj when defaultLocalization is set.
# Drop pre-10.14 Yosemite style assets (Kycle's MACOSX_DEPLOYMENT_TARGET is 12.0, so SRRecorderControlStyle
# always picks sr-mojave). Refresh upstream catalogs under Kycle's canonical locale names
# (zh-Hans -> zh-CN, zh-Hant -> zh-HK and zh-TW), and keep Kycle's own catalogs for languages absent upstream.
if [ -d "$TMP/src/Resources" ]; then
    cp -R "$TMP/src/Resources/Images.xcassets" "$DEST/Sources/ShortcutRecorder/" 2>/dev/null || true
    rm -rf "$DEST/Sources/ShortcutRecorder/Images.xcassets"/sr-yosemite-*
    for locale in resources/l10n/*.lproj; do
        name="$(basename "$locale")"
        case "$name" in
            zh-CN.lproj) upstream="$TMP/src/Resources/zh-Hans.lproj" ;;
            zh-HK.lproj|zh-TW.lproj) upstream="$TMP/src/Resources/zh-Hant.lproj" ;;
            *) upstream="$TMP/src/Resources/$name" ;;
        esac
        if [ -d "$upstream" ]; then
            cp -R "$upstream" "$DEST/Sources/ShortcutRecorder/$name"
        elif [ -d "$VENDOR_DEST/Sources/ShortcutRecorder/$name" ]; then
            cp -R "$VENDOR_DEST/Sources/ShortcutRecorder/$name" "$DEST/Sources/ShortcutRecorder/$name"
        else
            echo "ERROR: missing ShortcutRecorder localization for $name" >&2
            exit 1
        fi
    done
    # Drop the messages of SRShortcutValidator, each with the comment above it and the blank line below.
    perl -0pi -e 's{(/\*[^\n]*\*/\n)?"The \\"%\@\\" shortcut [^\n]*\n\n?}{}g' "$DEST"/Sources/ShortcutRecorder/*.lproj/ShortcutRecorder.strings
fi

# Patch SRBundle() to find the SPM-generated resource bundle. The vendored source uses
# `bundleWithIdentifier:@"com.kulakov.ShortcutRecorder"` which only works when distributed
# as a framework (CocoaPods). With SPM static linking the bundle has a different identifier;
# look it up by name from the main bundle's resources path.
patch_sr_bundle() {
    local f="$DEST/Sources/ShortcutRecorder/SRCommon.m"
    [ -f "$f" ] || return 0
    sed -i.bak '/Bundle = \[NSBundle bundleWithIdentifier:@"com.kulakov.ShortcutRecorder"\];/c\
        NSURL *bundleURL = [[NSBundle mainBundle] URLForResource:@"ShortcutRecorder_ShortcutRecorder" withExtension:@"bundle"];\
        Bundle = bundleURL ? [NSBundle bundleWithURL:bundleURL] : [NSBundle bundleWithIdentifier:@"com.kulakov.ShortcutRecorder"];
' "$f"
    rm -f "$f.bak"
}
patch_sr_bundle

# The licence travels with the code: CC BY 4.0 requires the licence and attribution to accompany it.
# docs/acknowledgments.md reproduces this text for the app to show: update it if the diff touches it.
cp "$TMP/src/LICENSE.txt" "$TMP/src/ATTRIBUTION.md" "$DEST/"

apply_local_patches "$DEST" "$VENDOR_DEST"

# Write Package.swift (regenerated each update so the manifest stays in sync with the layout)
cat > "$DEST/Package.swift" <<'EOF'
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ShortcutRecorder",
    defaultLocalization: "en",
    platforms: [.macOS(.v10_13)],
    products: [
        .library(name: "ShortcutRecorder", type: .static, targets: ["ShortcutRecorder"]),
    ],
    targets: [
        .target(
            name: "ShortcutRecorder",
            path: "Sources/ShortcutRecorder",
            resources: [.process("Images.xcassets")],
            publicHeadersPath: "include",
            cSettings: [
                // Lets .m files use `#import "SRCommon.h"` as well as `<ShortcutRecorder/SRCommon.h>`.
                .headerSearchPath("include/ShortcutRecorder"),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
            ]
        ),
    ]
)
EOF

write_upstream "$DEST" "$UPSTREAM_BRANCH@$UPSTREAM_SHA" "$GIT_URL"
rm -rf "$VENDOR_DEST"
mv "$DEST" "$VENDOR_DEST"
done_msg "$VENDOR_DEST" "${UPSTREAM_SHA:0:8}"
