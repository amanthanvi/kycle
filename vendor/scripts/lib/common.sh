#!/usr/bin/env bash
# Shared helpers for vendor/scripts/update_*.sh
# Source from each update script: . "$(dirname "$0")/lib/common.sh"
#
# Each update script follows the same shape:
#   require_update_flag "$@" "$0" "<desc>"   # arg check + usage line
#   mktempdir                                # sets $TMP, registers cleanup trap
#   git_clone_commit <url> <commit> "$TMP/src"
#   ... per-dep copying / pruning ...
#   write_upstream "$DEST" <version> <url>
#   done_msg "$DEST" <version>

# require_update_flag <user-args...> -- <script_path> <description>
# Bash can't easily take "$@" then trailing args, so the calling convention is:
#   require_update_flag "${1:-}" "$0" "refreshes vendor/Sparkle to 2.9.1"
require_update_flag() {
    local arg="$1" script="$2" desc="$3"
    if [[ "$arg" != "--update" ]]; then
        echo "usage: $script --update   ($desc)"
        exit 0
    fi
}

# mktempdir: creates a temp dir, exports $TMP, registers a cleanup trap.
# Trap is process-wide so this is safe to call from a function.
mktempdir() {
    TMP="$(mktemp -d)"
    trap "rm -rf '$TMP'" EXIT
}

# git_clone_commit <url> <commit> <dest>
# Full clone + checkout at a specific commit. Echoes the resolved SHA on stdout; progress
# goes to stderr so $(git_clone_commit …) captures just the SHA.
git_clone_commit() {
    local url="$1" commit="$2" dest="$3"
    echo "→ cloning $url and checking out ${commit:0:8}" >&2
    git clone "$url" "$dest" >&2
    git -C "$dest" checkout --quiet "$commit" >&2 || return $?
    git -C "$dest" rev-parse HEAD
}

# rebuild_dest <dest_dir> <subdirs...>
# Wipes $dest_dir and re-creates it with the given subdirs.
rebuild_dest() {
    local dest="$1"; shift
    rm -rf "$dest"
    mkdir -p "$dest"
    for sub in "$@"; do mkdir -p "$dest/$sub"; done
}

# write_upstream <dest_dir> <version> <source_url>
write_upstream() {
    local dest="$1" version="$2" url="$3"
    cat > "$dest/UPSTREAM" <<EOF
VERSION=$version
SOURCE=$url
DATE=$(date -u +%Y-%m-%d)
EOF
}

# done_msg <dest_dir> <version>
done_msg() {
    local dest="$1" version="$2"
    echo
    echo "✓ Updated $dest to $version."
    echo "  Review the diff, then: git add $dest && git commit"
}

# apply_local_patches <dest_dir> <vendor_dir>
# If <vendor>/patches exists, copy it into <dest>, so the refresh keeps it, and apply its *.diff files with
# `patch -p1` from inside <dest>.
# --forward makes a patch whose change is already present fail the update: macOS patch would
# otherwise reverse it and exit 0.
apply_local_patches() {
    local dest="$1" vendor="$2"
    [ -d "$vendor/patches" ] || return 0
    cp -R "$vendor/patches" "$dest/"
    local p
    for p in "$dest/patches"/*.diff; do
        [ -e "$p" ] || continue
        echo "→ applying $(basename "$p")"
        patch --forward -p1 -d "$dest" < "$p" || return $?
    done
}
