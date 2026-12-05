#!/bin/bash
# Builds a Kycle release on the maintainer's Mac: Release build signed with their Developer ID,
# optional notarization, tar.xz archive and a signed one-item appcast.xml.
# A separate --publish invocation uploads and verifies a draft before making it public.
# See docs/releasing.md for the prerequisites.
#
# Usage: scripts/release.sh <version>         e.g. scripts/release.sh 1.0.0
#        scripts/release.sh <version> --publish
# Environment:
#   KYCLE_NOTARY_PROFILE  notarytool keychain profile (`xcrun notarytool store-credentials`).
#                         Unset: notarization is skipped with a warning.
#   KYCLE_SPARKLE_KEY_FILE  file holding the Sparkle EdDSA private key (for CI). Unset: the key is read
#                         from the login Keychain, account "kycle".
set -euo pipefail
# git replace can give a commit other parents, so that it reads as on origin/main, or another tree. The export is
# made in a repository with no replace refs (export_commit); this makes every other read of the commit here see
# the objects it is made from.
export GIT_NO_REPLACE_OBJECTS=1
# .git/info/grafts can give a commit parents it doesn't have, so that it reads as on origin/main. A path that
# can't exist: with /dev/null, git prints its grafts deprecation hint on every walk of the history.
export GIT_GRAFT_FILE=/dev/null/none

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

# CDPATH would send a relative cd, this one or one below, to another folder (and print it).
unset CDPATH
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

PUBLISH=no
if [ $# -eq 2 ] && [ "$2" = --publish ]; then
    PUBLISH=yes
    set -- "$1"
fi
[ $# -eq 1 ] || die "usage: scripts/release.sh <version> [--publish]   (e.g. 1.0.0)"
VERSION="$1"
# No leading zeros: bash arithmetic reads 08 as a malformed octal number. At most 9 digits: bash 3.2's
# arithmetic is 64-bit and wraps silently, so a longer part could compare as a small number. Tags with
# longer parts are ignored like any other tag that isn't a version, since no release can have one.
NUMBER='(0|[1-9][0-9]{0,8})'
[[ "$VERSION" =~ ^$NUMBER\.$NUMBER\.$NUMBER$ ]] || die "version must look like 1.0.0 (no leading zeros, at most 9 digits per part), got '$VERSION'"
[ "${BASH_REMATCH[1]}" -ge 1 ] || die "version must be 1.0.0 or above: the build number has to stay above upstream's (see docs/releasing.md)"
BUILD_VERSION="$((BASH_REMATCH[1] + BUILD_MAJOR_OFFSET)).${BASH_REMATCH[2]}.${BASH_REMATCH[3]}"

# The check of the build log looks for the paths of the checkout, the export and DerivedData written plain and with
# spaces escaped, but Xcode escapes other characters too (~ = ( ) [ ] " $ > and more, and @ on a script phase's
# command line), and gh reads # in an asset's path as the start of its label. So those paths may hold only these
# characters (listed, not ranges, which can match other letters in some locales). Dies unless path $2 does, naming
# it as the path of $1 and saying to move $3.
require_plain_path() {
    local odd="${2//[abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._\/+ -]/}"
    [ -z "$odd" ] || die "the path of $1, $2, holds '${odd:0:1}', which the release checks can't follow: Xcode's log writes" \
        "such characters escaped, where the check of what the build read doesn't look for them, and gh reads # in a" \
        "file's path as the start of a label. Move $3 to a path of ASCII letters, digits, spaces and . _ / + -"
}
# A command substitution drops every newline that ends its output, and a folder's name can end in one, which the
# rule above must see. So each resolved path is read with a character after pwd's own newline, and exactly those two
# are taken off.
NEWLINE=$'\n'
RESOLVED_ROOT="$(pwd -P && printf x)" || die "could not resolve the path of this checkout"
RESOLVED_ROOT=${RESOLVED_ROOT%x}
RESOLVED_ROOT=${RESOLVED_ROOT%"$NEWLINE"}
for path in "$ROOT" "$RESOLVED_ROOT"; do
    require_plain_path "this checkout" "$path" "the checkout"
done

TAG="v$VERSION"
ARCHIVE_NAME="$APP_NAME-$VERSION.tar.xz"
DOWNLOAD_URL="https://github.com/$REPO_SLUG/releases/download/$TAG/$ARCHIVE_NAME"
RELEASES_PAGE="https://github.com/$REPO_SLUG/releases"
RELEASE_DIR="$ROOT/build/release"
DERIVED_DATA="$RELEASE_DIR/DerivedData"
OUT="$RELEASE_DIR/$TAG"
APP="$DERIVED_DATA/Build/Products/Release/$APP_NAME.app"
ARCHIVE="$OUT/$ARCHIVE_NAME"
APPCAST="$OUT/appcast.xml"
NOTES="$OUT/release-notes.md"
PUBLISH_MANIFEST="$OUT/publish.sha256"
BUILD_LOG="$RELEASE_DIR/xcodebuild.log"
LOCK="$RELEASE_DIR/lock"

require_clean_tree() {
    local head status
    # First, so that a pull, a reset or a checkout during the run is named as such, not taken for uncommitted
    # changes, and the checks of origin below are about the commit the run started from.
    head="$(git rev-parse --verify --quiet HEAD)" || head=""
    [ "$head" = "$COMMIT" ] || die "HEAD changed during the run, from $COMMIT to ${head:-nothing git can read}: the checkout" \
        "was switched, pulled or reset while scripts/release.sh was building or publishing. Leave the checkout alone" \
        "while it runs, and put HEAD back at $COMMIT to release that commit"
    # A courtesy, which nothing depends on: the build reads an export of $COMMIT (export_commit), objects named by
    # a hash that origin/main vouches for, never the checkout, so uncommitted work would only be left out of the
    # release, and the maintainer should know that. git status can miss a change (stat data, an fsmonitor hook,
    # a forged index, git's settings); that is why the checkout is not a build input.
    # --untracked-files=all: status.showUntrackedFiles=no would hide untracked files.
    status="$(git status --porcelain --untracked-files=all)" || die "could not check the working tree"
    [ -z "$status" ] || die "the working tree has uncommitted or untracked changes, which the release would leave out:" \
        "it is built from commit $COMMIT alone. Commit or remove them first (git status)"
}

# git with nothing from this checkout or this user: env -i drops git's environment variables (GIT_DIR,
# GIT_INDEX_FILE, GIT_CONFIG_PARAMETERS and the rest), and the user's and the system's settings are off.
isolated_git() { env -i PATH="$PATH" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_ATTR_NOSYSTEM=1 git "$@"; }

# Writes commit $COMMIT into the new folder $EXPORT, which the build reads in place of the checkout, and checks
# that it holds the commit and nothing else. git checkout-index writes it from an index read from the commit, in
# a repository of its own that borrows this one's objects: none of the checkout's config, attributes, hooks or
# index applies, and its info/attributes, which outranks every other source of attributes, turns off line-ending
# conversion, filters, ident and working-tree encodings. Whatever those did, the checks below see the result.
export_commit() {
    local objects
    # Its own status, and not empty: in bash 3.2, cd "" succeeds and stays in the checkout.
    { objects="$(git rev-parse --git-path objects)" && [ -n "$objects" ] && objects="$(cd "$objects" && pwd -P)"; } \
        || die "could not find this repository's objects"
    mkdir "$EXPORT" || die "could not create $EXPORT"
    isolated_git init --quiet --bare --template= "$SCRATCH/export.git" || die "could not create a repository to export from"
    mkdir -p "$SCRATCH/export.git/objects/info" "$SCRATCH/export.git/info"
    printf '%s\n' "$objects" > "$SCRATCH/export.git/objects/info/alternates"
    printf '* -text -filter -ident -working-tree-encoding\n' > "$SCRATCH/export.git/info/attributes"
    { isolated_git --git-dir="$SCRATCH/export.git" read-tree "$COMMIT" \
        && isolated_git --git-dir="$SCRATCH/export.git" --work-tree="$EXPORT" checkout-index --all; } \
        || die "could not export commit $COMMIT"
    check_export "Something changed it as it was written, or this volume can't hold those names or kinds of file"
}

# The export as the commit has it: compare_with_commit, then require_only_commit_paths. $1 says how a difference
# could have come about; the rest name what may be there besides the commit's paths (see require_only_commit_paths).
check_export() {
    compare_with_commit "$EXPORT" "$1"
    require_only_commit_paths "$EXPORT" "$@"
}

# Compares the folder $1 with commit $COMMIT as the file system holds it. Every folder, file and symbolic link in
# the commit must be there as that kind of thing, a file with the commit's executable bit as test -x sees it, and
# a file's bytes or a link's target must hash to the commit's blob with git hash-object --no-filters, which applies
# no attribute, filter or line-ending setting. Lists the commit's paths, as ./path, in $SCRATCH/tree-paths for
# require_only_commit_paths. $2 is for the message.
compare_with_commit() {
    local root="$1" entry path expected actual differ=""
    git ls-tree -r -t -z --full-tree "$COMMIT" > "$SCRATCH/tree" || die "could not list the files of commit $COMMIT"
    # Files are hashed in one process, one absolute path per line; a path holding a newline or a CR, which
    # --stdin-paths would split or cut short, is hashed alone.
    while IFS= read -r -d '' entry; do
        path="${entry#*$'\t'}"
        expected="${entry%%$'\t'*}"
        expected="${expected##* }"
        printf './%s\0' "$path" >&5
        case "$entry" in
            "040000 tree "*)
                [ -d "$root/$path" ] && [ ! -L "$root/$path" ] && continue
                differ="$differ$(shown_path "$path") ($(kind_at "$root/$path"), not a folder)"$'\n' ;;
            "120000 blob "*)
                if [ -L "$root/$path" ]; then
                    # Straight into git: a command substitution would drop a newline that ends the target.
                    actual="$(readlink -n -- "$root/$path" | git hash-object --no-filters --stdin)" \
                        || die "could not read the symbolic link $(shown_path "$path")"
                    [ "$actual" = "$expected" ] || differ="$differ$(shown_path "$path") (target)"$'\n'
                    continue
                fi
                differ="$differ$(shown_path "$path") ($(kind_at "$root/$path"), not a symbolic link)"$'\n' ;;
            "100644 blob "* | "100755 blob "*)
                if [ -L "$root/$path" ] || [ ! -f "$root/$path" ]; then
                    differ="$differ$(shown_path "$path") ($(kind_at "$root/$path"), not a file)"$'\n'
                elif [ -x "$root/$path" ] && [ "${entry%% *}" = 100644 ]; then
                    differ="$differ$(shown_path "$path") (mode 100755, not 100644)"$'\n'
                elif [ ! -x "$root/$path" ] && [ "${entry%% *}" = 100755 ]; then
                    differ="$differ$(shown_path "$path") (mode 100644, not 100755)"$'\n'
                else
                    case "$root/$path" in
                        *[[:cntrl:]]*)
                            actual="$(git hash-object --no-filters -- "$root/$path")" || die "could not hash $(shown_path "$path")"
                            [ "$actual" = "$expected" ] || differ="$differ$(shown_path "$path") (content)"$'\n' ;;
                        *) printf '%s\n' "$root/$path" >&3; printf '%s %s\n' "$expected" "$path" >&4 ;;
                    esac
                fi ;;
            *) differ="$differ$(shown_path "$path") (a submodule, which a release can't hold)"$'\n' ;;
        esac
    done < "$SCRATCH/tree" 3> "$SCRATCH/hash-paths" 4> "$SCRATCH/hash-expected" 5> "$SCRATCH/tree-paths"
    git hash-object --no-filters --stdin-paths < "$SCRATCH/hash-paths" > "$SCRATCH/hash-actual" \
        || die "could not read the files of $root"
    while IFS= read -r entry; do
        IFS= read -r actual <&3 || actual=""
        [ "$actual" = "${entry%% *}" ] || differ="$differ$(shown_path "${entry#* }") (content)"$'\n'
    done < "$SCRATCH/hash-expected" 3< "$SCRATCH/hash-actual"
    differ="${differ%$'\n'}"
    [ -z "$differ" ] || die "the export of commit $COMMIT differs from it: $(first_few "$differ"). It is compared byte for" \
        "byte, with each file's kind and executable bit. $2"
}

# Requires the folder $1 to hold no path that commit $COMMIT doesn't, from the list compare_with_commit made, apart
# from the entries after $2, each by itself: ./path for a file, ./path/ for a folder (what is in it still counts).
# $2 is for the message.
require_only_commit_paths() {
    local root="$1" reason="$2" allowed extra
    local -a skip=()
    shift 2
    for allowed in "$@"; do
        case "$allowed" in
            */) skip=(${skip[@]+"${skip[@]}"} -path "${allowed%/}" -type d -o) ;;
            *) skip=(${skip[@]+"${skip[@]}"} -path "$allowed" -type f -o) ;;
        esac
    done
    LC_ALL=C sort -z "$SCRATCH/tree-paths" > "$SCRATCH/tree-paths.sorted" || die "could not sort the files of commit $COMMIT"
    { (cd "$root" && find . -mindepth 1 ${skip[@]+"${skip[@]}"} -print0) | LC_ALL=C sort -z > "$SCRATCH/found-paths"; } \
        || die "could not list the files of $root"
    cmp -s "$SCRATCH/tree-paths.sorted" "$SCRATCH/found-paths" && return 0
    # Both lists are sorted byte by byte, so one pass over them in step names what only the folder holds.
    extra="$(
        LC_ALL=C
        exec 3< "$SCRATCH/tree-paths.sorted"
        more=yes
        IFS= read -r -d '' listed <&3 || more=no
        while IFS= read -r -d '' found; do
            while [ "$more" = yes ] && [[ "$listed" < "$found" ]]; do IFS= read -r -d '' listed <&3 || more=no; done
            [ "$more" = yes ] && [ "$listed" = "$found" ] && continue
            shown_path "${found#./}"
        done < "$SCRATCH/found-paths"
    )"
    [ -n "$extra" ] || die "the export of commit $COMMIT doesn't hold the same paths as the commit, though none is extra" \
        "by name (two names that this volume takes for one?). $reason"
    die "the export of commit $COMMIT holds paths that the commit doesn't: $(first_few "$extra"). $reason"
}

# What is at $1, for a message.
kind_at() {
    if [ -L "$1" ]; then echo "a symbolic link"
    elif [ -d "$1" ]; then echo "a folder"
    elif [ -f "$1" ]; then echo "a file"
    elif [ -e "$1" ]; then echo "neither a file nor a folder"
    else echo "missing"
    fi
}

# $1 for a message: as it is, or, if it holds a double quote, a backslash or a control character, quoted and
# escaped as git quotes a path (control characters other than newline and tab become ?). Not printf %q:
# bash 3.2's escapes the bytes of non-ASCII letters.
shown_path() {
    local path="$1" bs="\\" dq='"' nl=$'\n' tab=$'\t'
    case "$path" in
        *[\"\\[:cntrl:]]*) ;;
        *) printf '%s\n' "$path"; return ;;
    esac
    # Unquoted replacements: bash 3.2 keeps quotes there as part of the text.
    path=${path//"$bs"/$bs$bs}
    path=${path//"$dq"/$bs$dq}
    path=${path//"$nl"/${bs}n}
    path=${path//"$tab"/${bs}t}
    path=${path//[[:cntrl:]]/?}
    printf '"%s"\n' "$path"
}

# The lines of $1 joined with ", " for a message, or "none".
joined() { if [ -z "$1" ]; then printf none; else awk 'NR > 1 { printf ", " } { printf "%s", $0 }' <<< "$1"; fi; }
# Names the first few lines of $1 and how many there are.
first_few() { printf '%s (%s in all)' "$(sed -n 1,5p <<< "$1" | paste -s -d ' ' -)" "$(wc -l <<< "$1" | tr -d ' ')"; }

# The highest version tag other than $TAG among the tag names on stdin.
newest_version_tag() {
    # [.] rather than \.: awk turns \. in a -v value into a bare . that matches any character.
    awk -v target="$TAG" -v pattern="^v${NUMBER}[.]${NUMBER}[.]${NUMBER}\$" '$0 != target && $0 ~ pattern' \
        | LC_ALL=C sort -Vr | sed -n '1p'
}

# Reads origin's main and tags: ORIGIN_MAIN, REMOTE_TAG_COMMIT (stopping if the tag is elsewhere), NEWEST_TAG,
# the highest other version tag here or on origin, and NEWEST_REMOTE_TAG, the highest on origin.
read_remote_refs() {
    local refs remote_tags
    refs="$(git ls-remote origin refs/heads/main 'refs/tags/v*')" || die "could not read refs from origin"
    ORIGIN_MAIN="$(awk '$2 == "refs/heads/main" { print $1 }' <<< "$refs")"
    [ -n "$ORIGIN_MAIN" ] || die "origin has no main branch"
    REMOTE_TAG_COMMIT="$(awk -v ref="refs/tags/$TAG" '$2 == ref { direct = $1 } $2 == ref "^{}" { peeled = $1 } END { print (peeled ? peeled : direct) }' <<< "$refs")"
    if [ -n "$REMOTE_TAG_COMMIT" ] && [ "$REMOTE_TAG_COMMIT" != "$COMMIT" ]; then
        die "remote tag $TAG points to $REMOTE_TAG_COMMIT, expected $COMMIT"
    fi
    remote_tags="$(awk '$2 ~ /^refs\/tags\// { sub(/^refs\/tags\//, "", $2); print $2 }' <<< "$refs")"
    NEWEST_TAG="$( { git tag --list 'v*' && printf '%s\n' "$remote_tags"; } | newest_version_tag)"
    NEWEST_REMOTE_TAG="$(newest_version_tag <<< "$remote_tags")"
}

# 0 if $VERSION is above NEWEST_TAG, as of the last read_remote_refs.
version_is_highest() { [ -z "$NEWEST_TAG" ] || version_gt "$VERSION" "${NEWEST_TAG#v}"; }

check_release_source() {
    require_clean_tree
    local origin local_tag
    # The URL after url.<base>.insteadOf rewrites, which is the one ls-remote and fetch below use.
    origin="$(git remote get-url origin)" || die "origin is not configured"
    case "$origin" in
        "https://github.com/$REPO_SLUG"|"https://github.com/$REPO_SLUG.git"|"git@github.com:$REPO_SLUG"|"git@github.com:$REPO_SLUG.git"|"ssh://git@github.com/$REPO_SLUG"|"ssh://git@github.com/$REPO_SLUG.git") ;;
        *) die "origin must be the GitHub repository $REPO_SLUG" ;;
    esac
    # One that exists must be the release commit; one that points at a tree or a blob is refused, not taken as absent.
    if git rev-parse --verify --quiet "refs/tags/$TAG" > /dev/null; then
        local_tag="$(git rev-parse --verify --quiet "refs/tags/$TAG^{commit}" 2>/dev/null)" \
            || die "local tag $TAG points to no commit, expected $COMMIT"
        [ "$local_tag" = "$COMMIT" ] || die "local tag $TAG points to $local_tag, expected $COMMIT"
    fi
    read_remote_refs
    version_is_highest || die "version must be above the latest release tag $NEWEST_TAG"
    if ! git cat-file -e "$ORIGIN_MAIN^{commit}" 2>/dev/null; then
        git fetch --quiet --no-tags --no-write-fetch-head origin "$ORIGIN_MAIN" || die "could not fetch the current origin/main"
    fi
    git merge-base --is-ancestor "$COMMIT" "$ORIGIN_MAIN" || die "commit $COMMIT is not on origin/main"
}

artifact_manifest() {
    printf 'commit %s\n' "$COMMIT"
    (cd "$1" && shasum -a 256 "$ARCHIVE_NAME" appcast.xml)
}

# GitHub's REST API on github.com, whatever GH_HOST says.
gh_api() { gh api --hostname github.com "$@"; }

# One "<id> <draft> <html_url>" line for each release and draft GitHub has for $TAG. Drafts are listed only to
# accounts that can push, which publishing needs anyway. Not `gh release view`: it reports "release not
# found" when its lookup of published releases finds none and its draft lookup fails, so a draft may exist.
tag_releases() {
    gh_api --paginate "repos/$REPO_SLUG/releases" --jq ".[] | select(.tag_name == \"$TAG\") | \"\\(.id) \\(.draft) \\(.html_url)\""
}

# 0 if the tag_releases lines on stdin include a published release, 1 if not. awk exits 2 when it fails, which stops
# the run rather than reading as none.
lists_published() {
    local status=0
    awk '$2 == "false" { found = 1 } END { exit !found }' || status=$?
    [ "$status" -le 1 ] || die "could not read GitHub's listing of the releases for $TAG (awk exited with $status)"
    return "$status"
}

# Reads release $RELEASE_ID: RELEASE_STATE is "<draft flag> <tag>", RELEASE_ASSETS one "<asset id> <name>" line
# per asset. Every read of the release comes here, so that once one shows it isn't a draft, under whatever tag,
# the note says it is public.
read_release() {
    local details
    details="$(gh_api "repos/$REPO_SLUG/releases/$RELEASE_ID" --jq '"\(.draft) \(.tag_name)", (.assets[] | "\(.id) \(.name)")')" \
        || return 1
    # The state first, and the note if it is published, so that a failed read of the assets can't leave another.
    RELEASE_STATE="$(sed -n 1p <<< "$details")" || return 1
    if [[ "$RELEASE_STATE" == "false "* ]]; then
        FAILURE_NOTE="GitHub shows release $RELEASE_ID as published, under the tag ${RELEASE_STATE#false }, so it is public. Leave it in place and do not run --publish again; look at $RELEASES_PAGE and see docs/releasing.md, \"Publishing\"."
    fi
    RELEASE_ASSETS="$(sed 1d <<< "$details")" || return 1
}

# The note for a run that stops between starting to create the draft and knowing which release it is: gh release
# create can fail after GitHub has made one, and until the listing gives a draft the address gh printed, the run
# can't tell its draft from another's, so it says what to find out and gives no draft to delete. It can't say the
# release isn't public either: anyone with write access can publish a draft.
pending_note() {
    FAILURE_NOTE="Look at $RELEASES_PAGE. If $TAG is published there, leave it in place and check it as docs/releasing.md, \"Publishing\", describes. Otherwise find out what each draft for $TAG is and whose before deleting one or running --publish again: this run may have created one, but stopped before it could tell which."
}

# The note once the listing has given release $RELEASE_ID the address gh release create printed for the draft it
# made, until the publish request. With "checked", it held this build's assets when the run downloaded them: the
# note takes it for this run's draft, not public while it is a draft, to delete. With "mismatch", the run found it
# without them: were GitHub to give two drafts one address, it could be another run's, so the note says only to find
# out what it is and whose. Without either, the run has not looked inside it yet, so the note says to look at what
# it holds first. Adds TAG_NOTE once the run may have created the tag.
own_draft_note() {
    local found="Release $RELEASE_ID is the draft this run created"
    case "${1:-}" in
        checked) found="$found, and it held this build's two assets when the run checked them. While it is a draft, it is not public: delete it and run --publish again." ;;
        mismatch) found="Release $RELEASE_ID has the address gh release create printed for the draft this run created, but not this build's two assets, so it may be another run's draft: find out what it is and whose before deleting it or running --publish again." ;;
        *) found="Release $RELEASE_ID has the address gh release create printed for the draft this run created, but the run stopped before checking its assets: look at what it holds before deleting it or running --publish again." ;;
    esac
    FAILURE_NOTE="Look at $RELEASES_PAGE. If $TAG is published there, leave it in place and check it as docs/releasing.md, \"Publishing\", describes. $found$TAG_NOTE"
}

# The note for a run that can't tell which draft is its own, or finds its draft other than it left it: it can't
# say which draft to delete, if any. $1 says what it found.
inspect_note() {
    FAILURE_NOTE="$1 Find out what happened before deleting a draft or running --publish again: look at $RELEASES_PAGE, and if $TAG is published there, leave it in place and check it as docs/releasing.md, \"Publishing\", describes.$TAG_NOTE"
}

# Downloads RELEASE_ASSETS, those of $2, into the new folder $1; they must be exactly the archive and appcast.xml.
# With $3, a run that stops because they are not sets own_draft_note "$3" first.
download_release_assets() {
    local id name names
    # Compared one name per line; joined only for the message.
    names="$(cut -d ' ' -f 2- <<< "$RELEASE_ASSETS" | LC_ALL=C sort)"
    if [ "$names" != "$(printf '%s\n' "$ARCHIVE_NAME" appcast.xml | LC_ALL=C sort)" ]; then
        [ -z "${3:-}" ] || own_draft_note "$3"
        die "$2 does not have exactly the expected assets, $ARCHIVE_NAME and appcast.xml" \
            "(GitHub lists: $(awk 'NR > 1 { printf ", " } { printf "%s", $0 } END { if ($0 == "") printf "none" }' <<< "$names"))"
    fi
    mkdir "$1"
    # </dev/null: the loop reads its lines from stdin, and gh must not take them.
    while read -r id name; do
        gh_api -H 'Accept: application/octet-stream' "repos/$REPO_SLUG/releases/assets/$id" < /dev/null > "$1/$name" \
            || die "could not download $name from $2"
    done <<< "$RELEASE_ASSETS"
}

publish_release() {
    command -v gh >/dev/null || die "'gh' is required for publishing"
    command -v curl >/dev/null || die "'curl' is required for publishing"
    [ -f "$PUBLISH_MANIFEST" ] || die "no notarized build for $TAG; run scripts/release.sh $VERSION with KYCLE_NOTARY_PROFILE first"
    local repo="github.com/$REPO_SLUG" snapshot="$SCRATCH/publish" existing releases publish_failed try latest_seen immutable checked_assets
    local assets_now higher="" answer answer_size
    local created matches printed drafts looks seen latest_url="https://github.com/$REPO_SLUG/releases/latest/download/appcast.xml"
    mkdir "$snapshot"
    cp "$ARCHIVE" "$APPCAST" "$NOTES" "$snapshot/"
    artifact_manifest "$snapshot" > "$SCRATCH/publish.sha256"
    cmp -s "$PUBLISH_MANIFEST" "$SCRATCH/publish.sha256" || die "the current commit or assets differ from the notarized build for $TAG"
    # Immutable releases keep a published release's assets and tag as the checks after publishing found them
    # (docs/releasing.md, "Repository settings"). GitHub answers only accounts with admin access. With the
    # setting off it answered `enabled: false` in a rehearsal; its REST reference documents a 404, which lands
    # in the warning below.
    immutable="$(gh_api "repos/$REPO_SLUG/immutable-releases" --jq .enabled 2>"$SCRATCH/immutable-error")" || immutable=unknown
    case "$immutable" in
        true) ;;
        false) die "immutable releases are off for $REPO_SLUG; turn them on in Settings > General > Releases before publishing (docs/releasing.md, \"Repository settings\")" ;;
        *) warn "Could not ask GitHub whether immutable releases are on for $REPO_SLUG: $(cat "$SCRATCH/immutable-error")" \
                "This run has not confirmed that they are on, and publishes anyway." \
                "Check it yourself in Settings > General > Releases (docs/releasing.md, \"Repository settings\"): while they are off, the published release's assets and tag can still change after the checks below." ;;
    esac
    # Refuse to start while GitHub lists a release or draft for the tag. That does not make the draft made below
    # the only one: the listing showed a new draft a second or two late in a rehearsal (docs/releasing.md).
    # A failed lookup (signed out, offline, rate-limited) proves nothing.
    existing="$(tag_releases 2>"$SCRATCH/lookup-error")" \
        || die "could not ask GitHub whether $TAG already has a release: $(cat "$SCRATCH/lookup-error")"
    if [ -n "$existing" ]; then
        ! lists_published <<< "$existing" \
            || die "GitHub already has a published release $TAG; leave it in place and check it at https://github.com/$REPO_SLUG/releases/tag/$TAG"
        case "$existing" in
            *$'\n'*) die "GitHub already lists drafts for $TAG that this run didn't create, release ids $(awk '{ print $1 }' <<< "$existing" | paste -s -d ' ' -)." \
                "Find out what each is and whose (a run in another checkout may be using one) before deleting any or running --publish again" ;;
            *) die "GitHub already lists a draft for $TAG that this run didn't create, release id ${existing%% *}. Find out what it" \
                "is and whose (a run in another checkout may be using it) before deleting it or running --publish again" ;;
        esac
    fi

    step "Creating draft and uploading both assets"
    pending_note
    # gh release create prints the new release's html_url on stdout, after the uploads, and nothing else there
    # (pkg/cmd/release/create/create.go, gh 2.96.0 to 2.105.0). From here on the draft is addressed by the id of the
    # one release for the tag that the listing gives that address. That the listing gives the new draft that
    # address is GitHub's behaviour, observed in two runs of a rehearsal and by hand for 1.0.1's two drafts;
    # that it never gives two drafts the same one is not observed (docs/releasing.md). The hash check below
    # still requires the draft to hold exactly this build's two assets.
    created="$(gh release create "$TAG" --repo "$repo" --draft --target "$COMMIT" --title "$APP_NAME $VERSION" \
        --notes-file "$snapshot/release-notes.md" "$snapshot/$ARCHIVE_NAME" "$snapshot/appcast.xml")"
    # GitHub's listing can lack a draft just after it was created: by a second or two in the trials that
    # measured it, and GitHub documents no bound (docs/releasing.md, "What a rehearsal showed" and "What
    # publishing 1.0.1 showed"). So when gh printed one address and a listing gives no draft that address, the
    # listing is read again: 10 looks in all, 3 seconds apart (test_draft_listed_a_few_seconds_after_it_was_created).
    # Whatever else a listing shows is acted on at once, and when what gh printed is not one address, the
    # listing is read once.
    looks=0
    while :; do
        looks=$((looks + 1))
        releases="$(tag_releases)" || die "could not look up the draft just created for $TAG"
        if lists_published <<< "$releases"; then
            FAILURE_NOTE="GitHub lists a published release for $TAG, so a release for $TAG is public. Leave it in place and do not run --publish again; look at https://github.com/$REPO_SLUG/releases/tag/$TAG and see docs/releasing.md, \"Publishing\". Any draft for $TAG, the one this run created included, is a leftover to look at, not one to publish."
            die "GitHub lists a published release for $TAG. Its listing for $TAG: $(paste -s -d ';' - <<< "$releases")"
        fi
        # One address: no space or control character (the command substitution has dropped the newline gh ends it with).
        matches=""
        [[ "$created" =~ ^[^[:space:][:cntrl:]]+$ ]] || break
        matches="$(CREATED="$created" awk '$2 == "true" && $3 == ENVIRON["CREATED"] { print $1 }' <<< "$releases")"
        [ -z "$matches" ] && [ "$looks" -lt 10 ] || break
        [ "$looks" -gt 1 ] || echo "GitHub's list does not show the new draft yet; reading it again, up to 10 looks in all, 3 seconds apart"
        sleep 3
    done
    case "$matches" in
        "" | *$'\n'*)
            printed="$(if [ -n "$created" ]; then shown_path "$created"; else echo nothing; fi)"
            # NF: an empty listing reaches awk as one empty line, which names no release.
            drafts="$(awk 'NF { print "release " $1 " at " ($3 == "" ? "no address" : $3) }' <<< "$releases" | paste -s -d ';' -)"
            seen=""
            [ "$looks" = 1 ] || seen=" on the last of $looks looks, 3 seconds apart"
            inspect_note "gh release create printed $printed, and GitHub lists ${drafts:-no release} for $TAG$seen: $(if [ -z "$matches" ]; then echo no draft has that address; else echo more than one draft has it; fi), so this run can't tell which draft it created."
            die "could not tell which draft for $TAG this run created: gh release create printed $printed, and GitHub lists ${drafts:-no release} for $TAG$seen"
            ;;
    esac
    RELEASE_ID="$matches"
    own_draft_note
    [ "$looks" = 1 ] || echo "GitHub's list showed the new draft on look $looks"

    step "Verifying uploaded draft assets"
    read_release || die "could not read release $RELEASE_ID, the draft this run created for $TAG"
    if [ "$RELEASE_STATE" != "true $TAG" ]; then
        # Published, under any tag, read_release has set the note.
        [[ "$RELEASE_STATE" == "false "* ]] \
            || inspect_note "GitHub no longer shows release $RELEASE_ID, the draft this run created, as a draft for $TAG (it shows '$RELEASE_STATE')."
        die "GitHub does not show release $RELEASE_ID as a draft for $TAG (it shows '$RELEASE_STATE')"
    fi
    download_release_assets "$SCRATCH/draft" "the draft for $TAG" mismatch
    artifact_manifest "$SCRATCH/draft" > "$SCRATCH/draft.sha256" || die "could not hash the assets downloaded from the draft"
    if ! cmp -s "$SCRATCH/publish.sha256" "$SCRATCH/draft.sha256"; then
        own_draft_note mismatch
        die "the uploaded assets differ from the verified build"
    fi
    # Kept in byte order, so that the same assets listed in another order compare equal.
    checked_assets="$(LC_ALL=C sort <<< "$RELEASE_ASSETS")"
    own_draft_note checked

    # GitHub ignores the draft's target if a tag appears before publish. Create the exact ref
    # when absent, failing if someone else created it first; the read below checks both forms of tag again.
    check_release_source
    if [ -z "$REMOTE_TAG_COMMIT" ]; then
        TAG_NOTE=" The tag $TAG may now exist on GitHub; a later run reuses it only if it points to $COMMIT."
        own_draft_note checked
        gh_api --method POST "repos/$REPO_SLUG/git/refs" -f "ref=refs/tags/$TAG" -f "sha=$COMMIT" >/dev/null \
            || die "could not create the tag $TAG at $COMMIT on GitHub"
    fi
    step "Publishing $TAG as the latest release"
    # Origin's tags once more, right before the request: the tag must be at $COMMIT, and a higher version
    # tagged since the checks above (from another checkout, say) must not lose the latest release to this one.
    # That narrows the window to the two requests below, the read of the draft and the publish request; it is not
    # a lock.
    read_remote_refs
    version_is_highest || die "version must be above the latest release tag $NEWEST_TAG"
    [ "$REMOTE_TAG_COMMIT" = "$COMMIT" ] || die "origin has no tag $TAG at $COMMIT just before publishing"
    # The draft once more, as well: still a draft for $TAG, with the assets whose bytes were checked, by id and name.
    # GitHub's API can rename an asset, but new bytes need a new upload, which gets a new id.
    read_release || die "could not read release $RELEASE_ID again just before publishing it"
    if [ "$RELEASE_STATE" != "true $TAG" ]; then
        [[ "$RELEASE_STATE" == "false "* ]] \
            || inspect_note "Just before the request to publish it, GitHub didn't show release $RELEASE_ID as a draft for $TAG (it showed '$RELEASE_STATE')."
        die "just before publishing, GitHub shows release $RELEASE_ID as '$RELEASE_STATE', not as a draft for $TAG"
    fi
    assets_now="$(LC_ALL=C sort <<< "$RELEASE_ASSETS")"
    if [ "$assets_now" != "$checked_assets" ]; then
        inspect_note "Just before the request to publish it, release $RELEASE_ID had other assets than the ones this run checked."
        die "release $RELEASE_ID's assets changed after this run checked them: it checked $(joined "$checked_assets")," \
            "and GitHub now lists $(joined "$assets_now") (id and name)"
    fi
    # Where the answer to the publish request goes, to show it if the request fails. Opened here, once, so that
    # a file that can't be opened stops the run before the request, not in place of it.
    exec 9> "$SCRATCH/publish-answer" || die "could not create a file in $SCRATCH for the answer to the publish request"
    # A request gh reports as failed may still have reached GitHub, so what GitHub shows afterwards decides
    # what comes next. From the request on, GitHub may still apply it whatever it shows, and a read of the state and
    # a delete are two requests, so the note directs no deletion: finishing the publish by hand ends the same way
    # whether or not GitHub applies this request late (docs/releasing.md).
    FAILURE_NOTE="A request to publish release $RELEASE_ID, the draft this run created, as $TAG was sent, and GitHub may still apply it; nothing says for certain when it no longer can. Look at $RELEASES_PAGE: if $TAG is published there, leave it in place and check it as docs/releasing.md, \"Publishing\", describes. If it is still a draft, don't delete it: docs/releasing.md, \"After an uncertain publish request\", says how to finish the release without destroying anything.$TAG_NOTE"
    publish_failed=no
    # The fields `gh release edit --draft=false --latest` sends (cli/cli pkg/cmd/release/edit).
    # No colour: with CLICOLOR_FORCE or GH_FORCE_TTY set, gh colours and indents an error's body even into a file.
    # In a subshell, so that the two settings reach this request only, in bash's POSIX mode too.
    (CLICOLOR_FORCE= NO_COLOR=1 gh_api --method PATCH "repos/$REPO_SLUG/releases/$RELEASE_ID" \
        -F draft=false -f make_latest=true -f "tag_name=$TAG" >&9) || publish_failed=yes
    exec 9>&-
    # gh prints only a summary of an error on stderr; GitHub's own reason is in the answer, on stdout, and says
    # what to do next (docs/releasing.md, "After an uncertain publish request"). Whatever answered chose those
    # bytes, so this line shows at most the answer's first 1000, with tabs and line ends as spaces and nothing
    # else outside printable ASCII. Nothing here may stop the run before it reads the release: every step is
    # allowed to fail, and the line is printed in a subshell, which a closed or broken stderr ends in its place.
    if [ "$publish_failed" = yes ]; then
        answer="$(head -c 1000 "$SCRATCH/publish-answer" | LC_ALL=C tr '\011\012\015' '   ' | LC_ALL=C tr -cd '\040-\176')" || answer=""
        answer_size="$(wc -c < "$SCRATCH/publish-answer")" || answer_size=0
        [ -z "$answer" ] || [ "$((answer_size))" -le 1000 ] || answer="$answer (the first 1000 of $((answer_size)) bytes)"
        [ -z "$answer" ] || (printf "\nThe answer to the publish request: %s\n" "$answer" >&2) || true
    fi
    rm -f "$SCRATCH/publish-answer" || true
    read_release || RELEASE_STATE=unknown
    case "$RELEASE_STATE" in
        "false $TAG") [ "$publish_failed" = no ] || echo "gh reported an error, but GitHub shows $TAG as published; checking it as usual" ;;
        "true $TAG")
            [ "$publish_failed" = yes ] || die "GitHub accepted the request to publish $TAG but still shows it as a draft"
            die "the request to publish $TAG failed, and GitHub still shows it as a draft"
            ;;
        unknown) die "could not tell whether $TAG is now public" ;;
        *)
            [[ "$RELEASE_STATE" == "false "* ]] \
                || FAILURE_NOTE="A request to publish release $RELEASE_ID, the draft this run created, as $TAG was sent, and GitHub may still apply it, but it no longer shows the release as a draft for $TAG (it shows '$RELEASE_STATE'). Don't delete it: the request may still make it public. Look at $RELEASES_PAGE: if $TAG is published there, leave it in place and check it as docs/releasing.md, \"Publishing\", describes; otherwise find out what changed it before running --publish again (docs/releasing.md, \"After an uncertain publish request\").$TAG_NOTE"
            die "after the request to publish $TAG, GitHub shows release $RELEASE_ID as '$RELEASE_STATE', not as published for $TAG"
            ;;
    esac
    FAILURE_NOTE="$TAG is public. Leave it in place and do not run --publish again; look at https://github.com/$REPO_SLUG/releases/tag/$TAG and see docs/releasing.md, \"Publishing\"."

    # Something with write access could have changed the draft since it was checked, so check what is public now.
    # The order of versions was checked before the request: a higher tag on origin, which may have a release GitHub
    # calls the latest, is reported after the checks. Tags only in this clone have no release.
    step "Checking the published release"
    read_remote_refs
    [ "$REMOTE_TAG_COMMIT" = "$COMMIT" ] || die "tag $TAG is not at $COMMIT after publishing"
    [ -z "$NEWEST_REMOTE_TAG" ] || version_gt "$VERSION" "${NEWEST_REMOTE_TAG#v}" || higher="$NEWEST_REMOTE_TAG"
    download_release_assets "$SCRATCH/published" "the published release $TAG"
    artifact_manifest "$SCRATCH/published" | cmp -s "$SCRATCH/publish.sha256" - || die "the published assets differ from the verified build"
    # Installed copies fetch the feed from this fixed address (src/api/Endpoints.swift) without signing in.
    # -q first: no ~/.curlrc, so nothing adds credentials or headers. GitHub may take a moment to serve a
    # release it has just published there, so a failed fetch or another file gets three tries.
    mkdir "$SCRATCH/latest"
    for try in 1 2 3; do
        [ "$try" = 1 ] || sleep 5
        latest_seen="could not be downloaded"
        curl -q -fsSL --proto '=https' --max-time 30 -o "$SCRATCH/latest/appcast.xml" "$latest_url" || continue
        latest_seen="served another appcast.xml"
        if cmp -s "$snapshot/appcast.xml" "$SCRATCH/latest/appcast.xml"; then latest_seen=ours; break; fi
    done
    [ "$latest_seen" = ours ] || die "on the last of 3 tries, 5 seconds apart, $latest_url $latest_seen;" \
        "installed copies are offered $TAG only once it serves the appcast.xml just published${higher:+. Origin now also has the tag $higher, above $TAG, and GitHub may already call its release the latest}"
    [ -z "$higher" ] || die "$TAG is public and tagged at $COMMIT, its assets are the notarized build's and $latest_url serves" \
        "its appcast.xml, but origin now also has the tag $higher, above $TAG: once a release for it is published as the" \
        "latest, installed copies are offered that one instead"
    echo "$TAG is published and tagged at $COMMIT; its assets are the notarized build's, and $latest_url serves its appcast.xml"
}

SCRATCH=""
LOCKED=no
RELEASE_ID=""
TAG_NOTE=""
# What a failure leaves on GitHub and what to do about it, printed when the run ends with an error.
FAILURE_NOTE=""
cleanup() {
    local status=$?
    # || true: under set -e, bash 3.2 ends the trap at a failed command, which would leave the lock and the note.
    [ -z "$SCRATCH" ] || rm -rf "$SCRATCH" || true
    [ "$LOCKED" = no ] || rm -rf "$LOCK" || true
    # Last, and unable to end the trap: after a hangup, stderr may be gone.
    if [ "$status" -ne 0 ] && [ -n "$FAILURE_NOTE" ]; then printf '%s\n' "$FAILURE_NOTE" >&2 || true; fi
}
trap cleanup EXIT
# Bash runs the EXIT trap on these with a status of 0, which would hide the note.
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
# One run at a time per checkout, building or publishing: builds share $DERIVED_DATA and the app's path,
# so two at once could package one run's app under the other's version. mkdir is atomic.
mkdir -p "$RELEASE_DIR"
# The export and DerivedData are made in it, so a link (build/ or build/release) must lead to a path the checks can
# follow too.
resolved_release_dir="$(cd "$RELEASE_DIR" && pwd -P && printf x)" || die "could not resolve the path of $RELEASE_DIR"
resolved_release_dir=${resolved_release_dir%x}
resolved_release_dir=${resolved_release_dir%"$NEWLINE"}
require_plain_path build/release "$resolved_release_dir" "the folder behind build/release"
if ! mkdir "$LOCK" 2>/dev/null; then
    die "another run of scripts/release.sh is using this checkout ($(cat "$LOCK/owner" 2>/dev/null || echo 'owner not recorded'))." \
        "If no run is going on, one was stopped before it could clean up: remove the lock with rm -r ${LOCK#"$ROOT"/} and try again"
fi
LOCKED=yes
echo "pid $$, started $(date -u '+%Y-%m-%d %H:%M:%S UTC')" > "$LOCK/owner"

# Removed by cleanup. The export the build reads is made here: inside the checkout, under the ignored build/, so
# the check for this checkout's path in the built app covers it.
SCRATCH="$(mktemp -d "$RELEASE_DIR/scratch.XXXXXXXX")"

step "Checking the working tree and origin/main"
COMMIT="$(git rev-parse HEAD)"
check_release_source
echo "Releasing $TAG from commit $COMMIT"

if [ "$PUBLISH" = yes ]; then
    publish_release
    exit 0
fi

step "Exporting commit $COMMIT to build from"
EXPORT="$SCRATCH/export"
export_commit
echo "The export holds commit $COMMIT and nothing else"
SIGN_UPDATE="$EXPORT/vendor/Sparkle/bin/sign_update"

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

# The release must be buildable from its tagged source alone, so the gitignored local file, the one input from
# outside the commit, may only choose who signs it. It is copied into the export first, and the copy, which is
# what the build reads, is checked; LOCAL_SETTINGS names it for the check after the build, and LOCAL_SETTINGS_SUM
# is its hash as checked.
[ -z "${XCODE_XCCONFIG_FILE:-}" ] || die "XCODE_XCCONFIG_FILE is set; a release must not depend on uncommitted build settings"
LOCAL_SETTINGS=()
if [ -f config/local.xcconfig ]; then
    cp config/local.xcconfig "$EXPORT/config/local.xcconfig" || die "could not copy config/local.xcconfig into the export"
    extra_settings="$(sed -E 's://.*$::' "$EXPORT/config/local.xcconfig" | tr -d '\r' \
        | awk -F= '{ n = $1; gsub(/[[:space:]]/, "", n); sub(/\[.*/, "", n) } n != "" && n != "CODE_SIGN_IDENTITY" && n != "DEVELOPMENT_TEAM" { print n }' \
        | sort -u | tr '\n' ' ')"
    [ -z "$extra_settings" ] || die "config/local.xcconfig sets more than CODE_SIGN_IDENTITY and DEVELOPMENT_TEAM (${extra_settings% }); a release must not depend on uncommitted build settings"
    LOCAL_SETTINGS=(./config/local.xcconfig)
    LOCAL_SETTINGS_SUM="$(shasum -a 256 < "$EXPORT/config/local.xcconfig")" || die "could not hash the export's config/local.xcconfig"
fi

# The key every installed copy trusts. A build that embeds another one (a stray override in the
# gitignored config/local.xcconfig) would verify against itself and still strand those installs.
# Read as xcconfig reads it: `//` starts a comment, and `$()`, an empty setting, is how base.xcconfig writes
# a `//` inside the key. Any other `$(...)` would need Xcode to expand, so it is refused.
COMMITTED_ED_PUBLIC_KEY="$(awk '/^SPARKLE_PUBLIC_ED_KEY *=/ { sub(/^[^=]*= */, ""); sub(/[[:space:]]*\/\/.*$/, ""); gsub(/[$][(][)]/, ""); sub(/[[:space:]]+$/, ""); print; exit }' "$EXPORT/config/base.xcconfig")"
[[ "$COMMITTED_ED_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]+=*$ ]] \
    || die "SPARKLE_PUBLIC_ED_KEY in config/base.xcconfig is not a plain base64 key once comments and \$() are removed"

MIN_SYSTEM_VERSION="$(awk -F ' *= *' '$1 == "MACOSX_DEPLOYMENT_TARGET" { print $2 }' "$EXPORT/config/base.xcconfig")"
[[ "$MIN_SYSTEM_VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]] || die "could not read a bare MACOSX_DEPLOYMENT_TARGET from config/base.xcconfig (got '$MIN_SYSTEM_VERSION')"

step "Building $APP_NAME $VERSION (build $BUILD_VERSION, Release); log: ${BUILD_LOG#"$ROOT"/}"
rm -rf "$DERIVED_DATA" "$OUT"
if ! (cd "$EXPORT" && xcodebuild -project alt-tab-macos.xcodeproj -scheme Release -configuration Release \
        -derivedDataPath "$DERIVED_DATA" MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_VERSION" KYCLE_SOURCE_COMMIT="$COMMIT" build) >"$BUILD_LOG" 2>&1; then
    tail -n 40 "$BUILD_LOG" >&2
    die "the Release build failed; full log in $BUILD_LOG"
fi
[ -d "$APP" ] || die "build succeeded but $APP is missing"
# The export again, as the build left it. Besides the copy of config/local.xcconfig, if the run made one, still as
# it was checked, it may hold only the empty folders that xcodebuild's package handling leaves in a project: in
# the workspace, and in each local package.
check_export "Something changed the export during the build, and the build may have read the change" \
    ${LOCAL_SETTINGS[@]+"${LOCAL_SETTINGS[@]}"} ./alt-tab-macos.xcodeproj/project.xcworkspace/xcshareddata/ \
    ./alt-tab-macos.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/ \
    ./alt-tab-macos.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/configuration/ \
    ./vendor/Sparkle/.swiftpm/ ./vendor/Sparkle/.swiftpm/xcode/ ./vendor/ShortcutRecorder/.swiftpm/ ./vendor/ShortcutRecorder/.swiftpm/xcode/
if [ ${#LOCAL_SETTINGS[@]} -gt 0 ]; then
    settings_sum=""
    if [ -f "$EXPORT/config/local.xcconfig" ]; then
        settings_sum="$(shasum -a 256 < "$EXPORT/config/local.xcconfig")" \
            || die "could not hash the export's config/local.xcconfig after the build"
    fi
    [ "$settings_sum" = "$LOCAL_SETTINGS_SUM" ] \
        || die "the export's copy of config/local.xcconfig is not as it was checked before the build. Something changed it" \
            "during the build, and the build may have read the change"
fi

# The build reads its sources from the export alone, so its log should name no path in the checkout but those of the
# export and DerivedData: the dry run found Xcode searching a framework reference that climbed four folders out of
# the project. The checkout's path is looked for as cd gave it and with links resolved. The export and DerivedData
# are allowed as named from either, and with links resolved, in case build/release is a link; each path is also
# written with spaces escaped, as Xcode writes some paths. Each occurrence is read as the log wrote the path: to the
# quote that closes it if one is open where the path starts (its word read from the start, with backslash escapes
# outside single quotes), else to the first whitespace that no backslash escapes. It passes only if one of the
# allowed paths starts it, followed by the end of the path, or by more of it with no ".." segment, or, unquoted, by
# : ; ) ] } or a quote that ends it, as in a list or a diagnostic. Another folder whose name starts with the
# checkout's (any other character after it, or in an unquoted path, any but those, a comma and quotes) is skipped.
# Anything else stops the run, as a path that can't be told apart cheaply should. LC_ALL=C: bytes, whatever the
# locale.
log_forms() { local path; for path; do printf '%s\n' "$path" "${path// /\\ }"; done | LC_ALL=C sort -u; }
RESOLVED_EXPORT="$(cd "$EXPORT" && pwd -P)" || die "could not resolve the path of $EXPORT"
resolved_derived_data="$(cd "$DERIVED_DATA" && pwd -P)" || die "could not resolve the path of $DERIVED_DATA"
log_roots="$(log_forms "$ROOT" "$RESOLVED_ROOT")"
log_allowed="$(log_forms "$EXPORT" "$DERIVED_DATA" "$RESOLVED_ROOT/${EXPORT#"$ROOT"/}" "$RESOLVED_ROOT/${DERIVED_DATA#"$ROOT"/}" \
    "$RESOLVED_EXPORT" "$resolved_derived_data")"
outside="$(LC_ALL=C LOG_ROOTS="$log_roots" LOG_ALLOWED="$log_allowed" awk '
    # The quote still open at position p of s, or "". The word holding p starts after whitespace that no backslash
    # escapes (an even number of backslashes before it), and is read from there: outside single quotes, a backslash
    # keeps the next character.
    function open_quote(s, p,   k, b, q, c) {
        for (k = p - 1; k >= 1; k--) {
            if (substr(s, k, 1) !~ /[[:space:]]/) continue
            for (b = k - 1; b >= 1 && substr(s, b, 1) == "\\"; b--) continue
            if ((k - 1 - b) % 2 == 0) break
        }
        q = ""
        for (k++; k < p; k++) {
            c = substr(s, k, 1)
            if (c == "\\" && q != "\047") k++
            else if (q != "") { if (c == q) q = "" }
            else if (c == "\"" || c == "\047") q = c
        }
        return q
    }
    # The path at the start of s: to the quote q, or with none, to whitespace. Outside single quotes, a backslash
    # keeps the next character. If more of the word follows the closing quote, it is kept, quote and all, read as
    # unquoted: -I"<path>"/../src goes on with the same path.
    function path_at(s, q,   n, k, c) {
        n = length(s)
        for (k = 1; k <= n; k++) {
            c = substr(s, k, 1)
            if (c == "\\" && q != "\047") k++
            else if (q == "" && c ~ /[[:space:]]/) return substr(s, 1, k - 1)
            else if (c == q) {
                if (k == n || substr(s, k + 1, 1) ~ /[[:space:]]/) return substr(s, 1, k - 1)
                q = ""
            }
        }
        return s
    }
    # The path for the message: an unquoted one up to what ends a path in a list or a diagnostic.
    function shown(s, q,   n, k, c) {
        n = q == "" ? length(s) : 0
        for (k = 1; k <= n; k++) {
            c = substr(s, k, 1)
            if (c == "\\") k++
            else if (c ~ /[]"\047:,;)}]/) return substr(s, 1, k - 1)
        }
        return s
    }
    BEGIN { nroots = split(ENVIRON["LOG_ROOTS"], roots, "\n"); nallowed = split(ENVIRON["LOG_ALLOWED"], allowed, "\n") }
    {
        for (r = 1; r <= nroots; r++) {
            from = 1
            while ((i = index(substr($0, from), roots[r])) > 0) {
                at = from + i - 1
                from = at + length(roots[r])
                q = open_quote($0, at)
                # The path of the checkout and the allowed paths are matched as written, spaces and all; the rest
                # of the path is read after them.
                after = path_at(substr($0, from), q)
                c = substr(after, 1, 1)
                if (c != "" && c != "/" && c != q && (q != "" || c !~ /[]:,;)}"\047]/)) continue
                ok = 0
                for (a = 1; a <= nallowed && !ok; a++) {
                    if (index(substr($0, at), allowed[a]) != 1) continue
                    rest = path_at(substr($0, at + length(allowed[a])), q)
                    # Unquoted, or after the closing quote, a quote ends the path only before the end or one of
                    # the others: a shell reads <path>"/../src" as one path.
                    ok = rest == "" || ((q == "" || substr(rest, 1, 1) == q) && rest ~ /^["\047]?([]:;)}]|$)/) ||
                        (rest ~ /^\// && rest !~ /\/\.\.([]\/:,;)}"\047]|$)/)
                }
                if (!ok) print roots[r] shown(after, q)
            }
        }
    }' "$BUILD_LOG" | LC_ALL=C sort -u)" || die "could not search $BUILD_LOG"
[ -z "$outside" ] || die "the build log names paths in this checkout other than the export and DerivedData, which the build" \
    "should not have read or searched: $(first_few "$outside"). Look for a reference in the project or the xcconfigs that" \
    "climbs out of the project folder, or for a PATH entry inside the checkout (from direnv or a virtual environment, say):" \
    "xcodebuild runs each script phase with PATH, and the Sparkle helpers phase runs rsync, codesign and plutil through it"

step "Checking the app's version and code signatures"
# Key $1 of the app's Info.plist, from plutil's output only when plutil succeeded.
info() { local value; value="$(plutil -extract "$1" raw -o - "$APP/Contents/Info.plist")" || return 1; printf '%s\n' "$value"; }
# Dies unless key $1 reads as $2: with message $3 if given, where %s stands for the value read, else naming it.
require_info() {
    local value message="${3:-"$1 is '%s', expected $2"}"
    value="$(info "$1")" || die "could not read $1 from the app's Info.plist"
    [ "$value" = "$2" ] || die "${message//%s/$value}"
}
require_info CFBundleShortVersionString "$VERSION"
require_info CFBundleVersion "$BUILD_VERSION"
require_info LSMinimumSystemVersion "$MIN_SYSTEM_VERSION"
require_info CFBundleIdentifier "$BUNDLE_ID" "CFBundleIdentifier is '%s', expected $BUNDLE_ID; remove the override from config/local.xcconfig"
require_info KycleSourceCommit "$COMMIT" "the app's KycleSourceCommit is '%s', expected $COMMIT"
require_info SURequireSignedFeed true "Sparkle must require a signed feed"
require_info SUVerifyUpdateBeforeExtraction true "Sparkle must verify updates before extraction"
# 0 if a file in the app contains $1. grep exits 1 when it finds nothing and 2 when it can't search; only 1 passes.
# $2 names what is looked for in the message.
app_contains() {
    local status=0
    grep -rqF -- "$1" "$APP" || status=$?
    [ "$status" -le 1 ] || die "could not search $APP for $2 (grep exited with $status)"
    return "$status"
}
# Paths baked into the binary would publish the builder's user name and folder layout. The export's path starts with
# the checkout's as cd gave it; with symbolic links resolved, as a build may write it, it starts with the checkout's
# resolved path, unless build/ or build/release is a link, so the export's own resolved path is searched for too.
for path in "$ROOT" "$RESOLVED_ROOT" "$RESOLVED_EXPORT"; do
    ! app_contains "$path" "$path" || die "the built app contains $path, the path of this checkout or of the export the build read; look for #file or #filePath in the sources"
done
! app_contains "$HOME/" "the path of your home folder" || die "the built app contains a path under your home folder"
ED_PUBLIC_KEY="$(info SUPublicEDKey)" || die "the app's Info.plist has no SUPublicEDKey"
[ "$ED_PUBLIC_KEY" = "$COMMITTED_ED_PUBLIC_KEY" ] || die "the app embeds SUPublicEDKey '$ED_PUBLIC_KEY', not the committed one in config/base.xcconfig; remove the override from config/local.xcconfig"
codesign --verify --deep --strict "$APP" || die "codesign --verify --deep --strict rejected $APP"
# Field $1 of the signature details $2 (codesign -dvv's output, read with its status checked).
signature_field() { awk -F= -v k="$1" '$1 == k { print substr($0, length(k) + 2); exit }' <<< "$2"; }
app_signature="$(codesign -dvv "$APP" 2>&1)" || die "could not read the signature of $APP_NAME.app"
APP_TEAM="$(signature_field TeamIdentifier "$app_signature")"
if [ -z "$APP_TEAM" ] || [ "$APP_TEAM" = "not set" ]; then
    die "$APP_NAME.app has no team identifier; Release must be signed with a Developer ID (set CODE_SIGN_IDENTITY in config/local.xcconfig)"
fi
grep -q '^Authority=Developer ID Application' <<< "$app_signature" || die "$APP_NAME.app is not signed with a 'Developer ID Application' certificate"
# Every Mach-O inside the bundle must carry the app's own team, a secure timestamp and the hardened
# runtime: notarization rejects anything else, and nothing may keep someone else's signature. A file that can't be
# listed or classified stops the run, and the app's main executable must be among those checked.
main_executable="Contents/MacOS/$(info CFBundleExecutable)" || die "the app's Info.plist has no CFBundleExecutable"
find "$APP" -type f -print0 > "$SCRATCH/app-files" || die "could not list the files in $APP"
checked=0
main_checked=no
while IFS= read -r -d '' file; do
    rel="${file#"$APP"/}"
    # file -E exits nonzero when it can't find a file; it reports one it can't open as "cannot open" and exits 0.
    kind="$(file -b -E "$file")" && [[ "$kind" != "cannot open"* ]] || die "could not tell whether $rel is a Mach-O file"
    [[ "$kind" == Mach-O* ]] || continue
    details="$(codesign -dvv "$file" 2>&1)" || die "$rel is not signed"
    # codesign -d shows one architecture of a universal binary, the native one, so each is read by name; "thin" stands
    # for the only one of a thin binary.
    archs="$(sed -n 's/^Format=.*Mach-O universal (\(.*\))$/\1/p' <<< "$details")"
    for arch in ${archs:-thin}; do
        [ "$arch" != thin ] || arch=""
        if [ -n "$arch" ]; then details="$(codesign -dvv -a "$arch" "$file" 2>&1)" || die "$rel ($arch) is not signed"; fi
        slice="$rel${arch:+ ($arch)}"
        team="$(signature_field TeamIdentifier "$details")"
        [ "$team" = "$APP_TEAM" ] || die "$slice is signed by team '$team', not the app's team"
        grep -q '^Authority=Developer ID Application' <<< "$details" \
            || die "$slice is not signed with a 'Developer ID Application' certificate"
        grep -q '^Timestamp=' <<< "$details" || die "$slice has no secure timestamp"
        # From the CodeDirectory line's flags only: other lines, such as Executable=, hold paths.
        grep -Eq '^CodeDirectory .*flags=0x[[:xdigit:]]+\(([^)]*,)?runtime[,)]' <<< "$details" \
            || die "$slice lacks the hardened runtime"
        # Release keeps macOS library validation; only Debug signs with alt_tab_macos.entitlements (config/debug.xcconfig).
        entitlements="$(codesign -d ${arch:+-a "$arch"} --entitlements - --xml "$file" 2>/dev/null)" \
            || die "could not read the entitlements of $slice"
        [[ "$entitlements" != *disable-library-validation* ]] || die "$slice is signed with the entitlement that turns off library validation"
    done
    checked=$((checked + 1))
    [ "$rel" != "$main_executable" ] || main_checked=yes
done < "$SCRATCH/app-files"
[ "$main_checked" = yes ] || die "the app's main executable, $main_executable, is not among the $checked Mach-O files checked"
echo "codesign --verify --deep --strict: OK; $checked Mach-O files signed by the app's team with timestamp, hardened runtime and library validation"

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
    # A value counts only when plutil read it.
    status="$(plutil -extract status raw -o - "$SCRATCH/notary.json" 2>/dev/null)" || status=""
    submission="$(plutil -extract id raw -o - "$SCRATCH/notary.json" 2>/dev/null)" || submission=""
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
# every symlink's target (its exact bytes, in hex, read with readlink's status checked), and every entry's type and
# permission bits. Not mtimes or extended attributes, which the code signature does not cover.
tree_digest() {
    (cd "$1" && {
        find . -type f -exec shasum -a 256 {} + \
            && find . -type l -exec bash -c 'set -o pipefail
                for link; do
                    target="$(readlink -n -- "$link" | od -An -v -tx1 | tr -d " \n")" || exit 1
                    printf "link %s -> %s\n" "$link" "$target"
                done' bash {} + \
            && find . -exec stat -f 'mode %Lp %HT %N' {} +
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
unpacked="$(ls -A "$SCRATCH/unpacked")" || die "could not list what $ARCHIVE_NAME unpacks to"
[ "$unpacked" = "$APP_NAME.app" ] || die "$ARCHIVE_NAME unpacks to more than $APP_NAME.app"
stray="$(find "$SCRATCH/unpacked" \( -name '._*' -o -name '__MACOSX' \) | sed -n 1p)" || die "could not search the unpacked $ARCHIVE_NAME"
[ -z "$stray" ] || die "$ARCHIVE_NAME contains macOS metadata files (${stray#"$SCRATCH"/unpacked/}); the tar options did not keep them out"
tree_digest "$APP" > "$SCRATCH/app.digest" || die "could not list the files, links and modes of $APP"
tree_digest "$UNPACKED_APP" > "$SCRATCH/unpacked.digest" || die "could not list the files, links and modes of the unpacked $ARCHIVE_NAME"
cmp -s "$SCRATCH/app.digest" "$SCRATCH/unpacked.digest" || die "the unpacked $ARCHIVE_NAME differs from the built app (file hashes, links and modes: $(diff "$SCRATCH/app.digest" "$SCRATCH/unpacked.digest" | sed -n 1,5p | tr '\n' ';'))"
codesign --verify --deep --strict "$UNPACKED_APP" || die "codesign --verify --deep --strict rejected the app unpacked from $ARCHIVE_NAME"
echo "Unpacked $ARCHIVE_NAME is identical to the built app ($(wc -l < "$SCRATCH/app.digest" | tr -d ' ') records: file hashes, link targets and modes) and passes codesign --verify --deep --strict"

sign_update() {
    if [ -n "${KYCLE_SPARKLE_KEY_FILE:-}" ]; then
        "$SIGN_UPDATE" --ed-key-file "$KYCLE_SPARKLE_KEY_FILE" "$@"
    else
        "$SIGN_UPDATE" --account "$SPARKLE_KEY_ACCOUNT" "$@"
    fi
}

step "Signing the archive for Sparkle"
# On a malformed key, sign_update prints the key file's contents to stdout.
signature_and_length="$(sign_update "$ARCHIVE")" || die "sign_update failed with the configured Sparkle key"
ED_SIGNATURE="$(sed -nE 's/.*sparkle:edSignature="([^"]+)".*/\1/p' <<< "$signature_and_length")"
LENGTH="$(stat -f %z "$ARCHIVE")"
[ -n "$ED_SIGNATURE" ] || die "could not read the signature from sign_update's output"
grep -q "length=\"$LENGTH\"" <<< "$signature_and_length" || die "sign_update's length doesn't match the archive's size ($LENGTH)"
step "Writing and signing appcast.xml"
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
sign_update "$APPCAST" >/dev/null || die "sign_update failed to sign the appcast"
xmllint --noout "$APPCAST" || die "the generated appcast.xml is not well-formed XML"

# Verify both signatures with the installed app's key, independently of the signer's key source.
cat > "$SCRATCH/verify.swift" <<'SWIFT'
import CryptoKit
import Foundation

func verifyFeed(_ feed: Data, with key: Curve25519.Signing.PublicKey) -> Bool {
    // Sparkle's sign_update appends this comment after the exact XML bytes it signed.
    let comment = Data("<!-- sparkle-signatures:\nedSignature: ".utf8)
    guard let range = feed.range(of: comment, options: .backwards),
          let trailer = String(data: feed.suffix(from: range.upperBound), encoding: .utf8) else { return false }
    let lines = trailer.split(separator: "\n")
    guard lines.count == 3, lines[1] == "length: \(range.lowerBound)", lines[2] == "-->",
          let signature = Data(base64Encoded: String(lines[0])) else { return false }
    return key.isValidSignature(signature, for: feed.prefix(upTo: range.lowerBound))
}

let args = CommandLine.arguments
guard args.count == 5, let keyData = Data(base64Encoded: args[1]), let signature = Data(base64Encoded: args[2]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
      let archive = FileManager.default.contents(atPath: args[3]),
      let feed = FileManager.default.contents(atPath: args[4]) else { exit(2) }
guard key.isValidSignature(signature, for: archive) else { exit(3) }
guard verifyFeed(feed, with: key) else { exit(4) }
SWIFT
verification_status=0
xcrun swift "$SCRATCH/verify.swift" "$ED_PUBLIC_KEY" "$ED_SIGNATURE" "$ARCHIVE" "$APPCAST" || verification_status=$?
case "$verification_status" in
    0) echo "Archive and appcast EdDSA signatures verify with the app's SUPublicEDKey" ;;
    3) die "the archive's EdDSA signature does not verify with the app's SUPublicEDKey" ;;
    4) die "the appcast's EdDSA signature does not verify with the app's SUPublicEDKey" ;;
    *) die "could not run EdDSA verification for the archive and appcast" ;;
esac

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
artifact_manifest "$OUT" > "$SCRATCH/publish.sha256"
mv "$SCRATCH/publish.sha256" "$PUBLISH_MANIFEST"
cat <<EOF

Edit ${NOTES#"$ROOT"/} first to say what changed; keep its line naming the source commit.
Running this script again replaces that file.

To upload, verify and publish as the latest release, run:

  scripts/release.sh $VERSION --publish
EOF
