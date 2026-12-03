#!/usr/bin/env bash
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
# git replace can make HEAD read as another commit, and so an edited tree as clean. A build from git archive
# or a fresh worktree, the planned follow-up, must keep this or pass --no-replace-objects: git archive
# honours replace refs.
export GIT_NO_REPLACE_OBJECTS=1
# .git/info/grafts can give a commit parents it doesn't have, so that it reads as on origin/main. A path that
# can't exist: with /dev/null, git prints its grafts deprecation hint on every walk of the history.
export GIT_GRAFT_FILE=/dev/null/none
# So that the pathspec magic below, :(literal) and :(glob,icase), means what it says.
unset GIT_LITERAL_PATHSPECS GIT_GLOB_PATHSPECS GIT_NOGLOB_PATHSPECS GIT_ICASE_PATHSPECS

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
SIGN_UPDATE="$ROOT/vendor/Sparkle/bin/sign_update"

require_clean_tree() {
    local head status hidden path
    # First: once a pull, a reset or a checkout has moved HEAD, the tree differs from $COMMIT for that reason
    # alone, and the checks below would blame the files.
    head="$(git rev-parse --verify --quiet HEAD)" || head=""
    [ "$head" = "$COMMIT" ] || die "HEAD changed during the run, from $COMMIT to ${head:-nothing git can read}: the checkout" \
        "was switched, pulled or reset while scripts/release.sh was building or publishing. Leave the checkout alone" \
        "while it runs, and put HEAD back at $COMMIT to release that commit"
    # Against the checkout's own index, which shows staged changes too. --untracked-files=all:
    # status.showUntrackedFiles=no would otherwise hide untracked files.
    status="$(git status --porcelain --untracked-files=all)" || die "could not check the working tree"
    [ -z "$status" ] || die "the working tree has uncommitted or untracked changes; commit or remove them first (git status)"
    # ls-files -v tags an assume-unchanged file with a lowercase letter and a skip-worktree one with S. The
    # comparison with the commit below makes these flags moot; this check stays for its clearer message.
    hidden="$(git -c core.quotePath=false ls-files -v | awk '/^([a-z]|S) / { print substr($0, 3) }')" \
        || die "could not list the tracked files"
    [ -z "$hidden" ] || die "git is set to ignore changes to these tracked files (assume-unchanged or skip-worktree)," \
        "so the clean-tree check can't see them: $(first_few "$hidden"). Clear that with" \
        "git update-index --no-assume-unchanged --no-skip-worktree <file>"
    # git status takes untracked files from the untracked cache when status.showUntrackedFiles=all, and an
    # fsmonitor hook that reports nothing keeps the cache from being refreshed. git ls-files uses neither.
    git ls-files -z --others --exclude-standard > "$SCRATCH/untracked" || die "could not list the untracked files"
    hidden=""
    while IFS= read -r -d '' path; do
        hidden="$hidden$(shown_path "$path")"$'\n'
    done < "$SCRATCH/untracked"
    hidden="${hidden%$'\n'}"
    [ -z "$hidden" ] || die "these files are untracked, though git status doesn't list them: $(first_few "$hidden")." \
        "An fsmonitor hook with the untracked cache can hide them; commit or remove them"
    compare_with_commit
}

# Compares the working tree with commit $COMMIT as the file system holds it. Every folder, file and symbolic link
# in the commit must be there as that kind of thing, a file with the commit's executable bit as test -x sees it,
# and a file's bytes or a link's target must hash to the commit's blob with git hash-object --no-filters. git
# status can't serve here, even against an index read from the commit: it takes a file whose stat data matches
# the index as unchanged (an edit in the same second, core.checkStat, core.trustctime, an fsmonitor hook, an
# index edited by hand), and it reads files through settings that can make an edit read as unchanged:
# core.fileMode=false (the executable bit), core.autocrlf and the text, eol and working-tree-encoding attributes,
# core.symlinks=false (a link replaced by a file holding its target) and clean filters, none of which
# --no-filters applies. So attributes can't hide an edit from this; the checks on them in
# require_no_hidden_build_inputs are a second line.
compare_with_commit() {
    local entry path expected actual target differ=""
    git ls-tree -r -t -z --full-tree "$COMMIT" > "$SCRATCH/tree" || die "could not list the files of commit $COMMIT"
    # Files are hashed in one process, one path per line; paths it would misread (--stdin-paths unquotes a leading
    # double quote and drops a trailing CR, and a newline ends a path) are hashed one at a time.
    while IFS= read -r -d '' entry; do
        path="${entry#*$'\t'}"
        expected="${entry%%$'\t'*}"
        expected="${expected##* }"
        case "$entry" in
            "040000 tree "*)
                [ -d "$path" ] && [ ! -L "$path" ] && continue
                differ="$differ$(shown_path "$path") ($(kind_at "$path"), not a folder)"$'\n' ;;
            "120000 blob "*)
                if [ -L "$path" ]; then
                    target="$(readlink -- "$path")" || die "could not read the symbolic link $path"
                    actual="$(printf '%s' "$target" | git hash-object --no-filters --stdin)" || die "could not hash $path"
                    [ "$actual" = "$expected" ] || differ="$differ$(shown_path "$path") (target)"$'\n'
                    continue
                fi
                differ="$differ$(shown_path "$path") ($(kind_at "$path"), not a symbolic link)"$'\n' ;;
            "100644 blob "* | "100755 blob "*)
                if [ -L "$path" ] || [ ! -f "$path" ]; then
                    differ="$differ$(shown_path "$path") ($(kind_at "$path"), not a file)"$'\n'
                elif [ -x "$path" ] && [ "${entry%% *}" = 100644 ]; then
                    differ="$differ$(shown_path "$path") (mode 100755, not 100644)"$'\n'
                elif [ ! -x "$path" ] && [ "${entry%% *}" = 100755 ]; then
                    differ="$differ$(shown_path "$path") (mode 100644, not 100755)"$'\n'
                else
                    case "$path" in
                        \"* | *[[:cntrl:]]*)
                            actual="$(git hash-object --no-filters -- "$path")" || die "could not hash $path"
                            [ "$actual" = "$expected" ] || differ="$differ$(shown_path "$path") (content)"$'\n' ;;
                        *) printf '%s\n' "$path" >&3; printf '%s %s\n' "$expected" "$path" >&4 ;;
                    esac
                fi ;;
            *) differ="$differ$(shown_path "$path") (a submodule, which a release can't hold)"$'\n' ;;
        esac
    done < "$SCRATCH/tree" 3> "$SCRATCH/hash-paths" 4> "$SCRATCH/hash-expected"
    git hash-object --no-filters --stdin-paths < "$SCRATCH/hash-paths" > "$SCRATCH/hash-actual" \
        || die "could not read the files of commit $COMMIT in the working tree"
    while IFS= read -r entry; do
        IFS= read -r actual <&3 || actual=""
        [ "$actual" = "${entry%% *}" ] || differ="$differ$(shown_path "${entry#* }") (content)"$'\n'
    done < "$SCRATCH/hash-expected" 3< "$SCRATCH/hash-actual"
    differ="${differ%$'\n'}"
    [ -z "$differ" ] || die "these files differ from commit $COMMIT as the file system holds them, which git status can" \
        "miss: $(first_few "$differ"). They are compared byte for byte, with their kind and executable bit, whatever" \
        "git's settings say; restore the committed bytes or commit the change"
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

# Names the first few lines of $1 and how many there are.
first_few() { printf '%s (%s in all)' "$(sed -n 1,5p <<< "$1" | paste -s -d ' ' -)" "$(wc -l <<< "$1" | tr -d ' ')"; }

# Build inputs that the clean-tree check doesn't see: ignored files, which the build can still read where it
# takes whatever a folder holds. And, as a second line behind its byte comparison, attributes from outside the
# commit, which can set up a clean filter that makes an edited file read as unchanged to git status.
# The folders read whole:
# - vendor/: SwiftPM compiles every source under vendor/Sparkle and vendor/ShortcutRecorder, and
#   copy_sparkle_helpers.sh copies vendor/Sparkle/Helpers/Updater.app whole with cp -R;
# - resources/ has a folder reference and asset catalogs, src/ headers (one beside an importing file shadows
#   one elsewhere), config/ the xcconfigs;
# - the top level holds alt-tab-macos-Bridging-Header.h, so a header there shadows the ObjCExceptionCatcher.h
#   it imports and can include anything else. Headers, module maps and API notes are refused there, and C,
#   Objective-C and Swift sources in case the tracked project names one; nothing else there is read by the
#   build, such as the codesign.* files scripts/codesign/setup_local.sh leaves;
# - in alt-tab-macos.xcodeproj, a scheme in the ignored xcuserdata/ can stand in for the shared Release
#   scheme. The rest of what Xcode writes there (scheme order and visibility, window state,
#   IDEWorkspaceChecks.plist) holds no build settings.
# Not scanned: build/ and DerivedData/, which hold outputs, and scripts/, of which the build runs only the
# tracked copy_sparkle_helpers.sh. config/local.xcconfig is allowed: the check before the build lets it
# set only CODE_SIGN_IDENTITY and DEVELOPMENT_TEAM. So are the .DS_Store files Finder leaves in any folder
# it shows, except under vendor/: nothing compiles them and Xcode's copy of a folder reference leaves them
# out, but cp -R doesn't.
# Not covered: environment variables that point git at another repository or work tree, and what the build
# reads from outside the checkout.
require_no_hidden_build_inputs() {
    local hidden attributes path tracked
    # Not filter.* settings alone: they do nothing until an attribute names them, and git-lfs sets them globally.
    for attributes in "$(git rev-parse --git-path info/attributes)" \
        "$(git config --path core.attributesFile || echo "${XDG_CONFIG_HOME:-$HOME/.config}/git/attributes")"; do
        [ ! -s "$attributes" ] || die "git reads attributes from $attributes, which is not part of the commit, and they" \
            "could set a filter that makes an edited file read as unchanged; empty it (or unset core.attributesFile) to release"
    done
    local from_tree="git reads attributes from a tree instead of the checkout, and they could set a filter that makes"
    from_tree="$from_tree an edited file read as unchanged; unset it to release"
    [ -z "$(git config attr.tree || true)" ] || die "attr.tree is set, so $from_tree"
    [ -z "${GIT_ATTR_SOURCE+set}" ] || die "GIT_ATTR_SOURCE is set, so $from_tree"
    # An ignored .gitattributes applies to the tracked files beside and below it; one with none there (in an
    # npm package, say) changes nothing git status checks. icase: git reads .GitAttributes on a volume that
    # ignores case, as macOS's usually do.
    git ls-files -z --others --ignored --exclude-standard -- ':(glob,icase)**/.gitattributes' > "$SCRATCH/ignored-attributes" \
        || die "could not list the ignored .gitattributes files"
    hidden=""
    while IFS= read -r -d '' path; do
        case "$path" in
            */*) tracked="$(git ls-files -- ":(literal)${path%/*}/" | sed -n 1p)" ;;
            *) tracked="$(git ls-files | sed -n 1p)" ;;
        esac
        [ -z "$tracked" ] || hidden="$hidden$(shown_path "$path")"$'\n'
    done < "$SCRATCH/ignored-attributes"
    hidden="${hidden%$'\n'}"
    [ -z "$hidden" ] || die "these ignored .gitattributes files apply to tracked files, and could set a filter that makes" \
        "an edited file read as unchanged: $(first_few "$hidden"). Delete them or move them out of the checkout"
    # Even with core.quotePath=false, git quotes a path holding a double quote, a backslash or a control
    # character, so the paths are listed with -z, compared as they are and quoted only for the message. They are
    # read with read -d '', since BSD awk can't split records on NUL.
    { git ls-files -z --others --ignored --exclude-standard -- config resources src vendor > "$SCRATCH/ignored-folders" \
        && git ls-files -z --others --ignored --exclude-standard -- alt-tab-macos.xcodeproj > "$SCRATCH/ignored-project" \
        && git ls-files -z --others --ignored --exclude-standard --directory > "$SCRATCH/ignored-top"; } \
        || die "could not list the ignored files"
    hidden=""
    while IFS= read -r -d '' path; do
        case "$path" in
            config/local.xcconfig) continue ;;
            vendor/*) ;;
            .DS_Store | */.DS_Store) continue ;;
        esac
        hidden="$hidden$(shown_path "$path")"$'\n'
    done < "$SCRATCH/ignored-folders"
    # Whatever the case of the name, as macOS file systems usually ignore it.
    shopt -s nocasematch
    while IFS= read -r -d '' path; do
        case "$path" in *.xcscheme) hidden="$hidden$(shown_path "$path")"$'\n' ;; esac
    done < "$SCRATCH/ignored-project"
    # Directories end with a slash.
    while IFS= read -r -d '' path; do
        case "$path" in
            */*) ;;
            *.h | *.hh | *.hpp | *.hxx | *.inc | *.modulemap | *.apinotes | *.c | *.cc | *.cpp | *.cxx | *.m | *.mm | *.swift | module.map)
                hidden="$hidden$(shown_path "$path")"$'\n' ;;
        esac
    done < "$SCRATCH/ignored-top"
    shopt -u nocasematch
    hidden="${hidden%$'\n'}"
    [ -z "$hidden" ] || die "these files are ignored by git but sit where the build reads its sources, so a release could" \
        "include them: $(first_few "$hidden"). Move or delete them; only config/local.xcconfig and .DS_Store files outside vendor/ may stay"
}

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

# One "<id> <draft>" line for each release and draft GitHub has for $TAG. Drafts are listed only to
# accounts that can push, which publishing needs anyway. Not `gh release view`: it reports "release not
# found" when its lookup of published releases finds none and its draft lookup fails, so a draft may exist.
tag_releases() {
    gh_api --paginate "repos/$REPO_SLUG/releases" --jq ".[] | select(.tag_name == \"$TAG\") | \"\\(.id) \\(.draft)\""
}

# Reads release $RELEASE_ID: RELEASE_STATE is "<draft flag> <tag>", RELEASE_ASSETS one "<asset id> <name>" line
# per asset. Every read of the release comes here, so that once one shows it isn't a draft, under whatever tag,
# the note says it is public.
read_release() {
    local details
    details="$(gh_api "repos/$REPO_SLUG/releases/$RELEASE_ID" --jq '"\(.draft) \(.tag_name)", (.assets[] | "\(.id) \(.name)")')" \
        || return 1
    RELEASE_STATE="$(sed -n 1p <<< "$details")"
    RELEASE_ASSETS="$(sed 1d <<< "$details")"
    if [[ "$RELEASE_STATE" == "false "* ]]; then
        FAILURE_NOTE="GitHub shows release $RELEASE_ID as published, under the tag ${RELEASE_STATE#false }, so it is public. Leave it in place and do not run --publish again; look at $RELEASES_PAGE and see docs/releasing.md, \"Publishing\"."
    fi
}

# The note for a run that stops between creating the draft and seeing the release public. It can't say the
# release isn't public: GitHub may still apply a publish request gh reported as failed, and anyone with write
# access can publish the draft. Names the draft once its id is known, and adds TAG_NOTE once the run may
# have created the tag.
pending_note() {
    FAILURE_NOTE="Look at $RELEASES_PAGE. If $TAG is published there, leave it in place and check it as docs/releasing.md, \"Publishing\", describes. If there is only a draft${RELEASE_ID:+ (release id $RELEASE_ID)}, it is not public: delete that draft and run --publish again.$TAG_NOTE"
}

# The note for a run that can't tell which draft is its own, or finds its draft other than it left it: it can't
# say which draft to delete, if any. $1 says what it found.
inspect_note() {
    FAILURE_NOTE="$1 Find out what happened before deleting a draft or running --publish again: look at $RELEASES_PAGE, and if $TAG is published there, leave it in place and check it as docs/releasing.md, \"Publishing\", describes.$TAG_NOTE"
}

# Downloads RELEASE_ASSETS, those of $2, into the new folder $1; they must be exactly the archive and appcast.xml.
download_release_assets() {
    local id name names
    # Compared one name per line; joined only for the message.
    names="$(cut -d ' ' -f 2- <<< "$RELEASE_ASSETS" | LC_ALL=C sort)"
    [ "$names" = "$(printf '%s\n' "$ARCHIVE_NAME" appcast.xml | LC_ALL=C sort)" ] \
        || die "$2 does not have exactly the expected assets, $ARCHIVE_NAME and appcast.xml" \
            "(GitHub lists: $(awk 'NR > 1 { printf ", " } { printf "%s", $0 } END { if ($0 == "") printf "none" }' <<< "$names"))"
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
    local repo="github.com/$REPO_SLUG" snapshot="$SCRATCH/publish" existing releases publish_failed try latest_seen immutable higher=""
    local id_pattern='^[0-9]+ true$' latest_url="https://github.com/$REPO_SLUG/releases/latest/download/appcast.xml"
    mkdir "$snapshot"
    cp "$ARCHIVE" "$APPCAST" "$NOTES" "$snapshot/"
    artifact_manifest "$snapshot" > "$SCRATCH/publish.sha256"
    cmp -s "$PUBLISH_MANIFEST" "$SCRATCH/publish.sha256" || die "the current commit or assets differ from the notarized build for $TAG"
    # Immutable releases keep a published release's assets and tag as the checks after publishing found them
    # (docs/releasing.md, "Repository settings"). GitHub answers only accounts with admin access.
    immutable="$(gh_api "repos/$REPO_SLUG/immutable-releases" --jq .enabled 2>"$SCRATCH/immutable-error")" || immutable=unknown
    case "$immutable" in
        true) ;;
        false) die "immutable releases are off for $REPO_SLUG; turn them on in Settings > General > Releases before publishing (docs/releasing.md, \"Repository settings\")" ;;
        *) warn "Could not ask GitHub whether immutable releases are on for $REPO_SLUG: $(cat "$SCRATCH/immutable-error")" \
                "This run has not confirmed that they are on, and publishes anyway." \
                "Check it yourself in Settings > General > Releases (docs/releasing.md, \"Repository settings\"): while they are off, the published release's assets and tag can still change after the checks below." ;;
    esac
    # Start with no release or draft for the tag, so the draft made below is the only one.
    # A failed lookup (signed out, offline, rate-limited) proves nothing.
    existing="$(tag_releases 2>"$SCRATCH/lookup-error")" \
        || die "could not ask GitHub whether $TAG already has a release: $(cat "$SCRATCH/lookup-error")"
    case "$existing" in
        "") ;;
        *" false"*) die "GitHub already has a published release $TAG; leave it in place and check it at https://github.com/$REPO_SLUG/releases/tag/$TAG" ;;
        *) die "GitHub already has a draft for $TAG; inspect and delete that leftover draft before retrying" ;;
    esac

    step "Creating draft and uploading both assets"
    pending_note
    gh release create "$TAG" --repo "$repo" --draft --target "$COMMIT" --title "$APP_NAME $VERSION" \
        --notes-file "$snapshot/release-notes.md" "$snapshot/$ARCHIVE_NAME" "$snapshot/appcast.xml"
    # From here on the draft is addressed by its id, so no other release or draft for the tag can stand in for
    # it. gh release create prints only an address, so the id comes from this listing, which must hold nothing
    # but one draft for the tag. Another draft swapped in before the listing would still have to pass the hash
    # checks below, and whoever could do that has write access and could change the published notes anyway.
    releases="$(tag_releases)" || die "could not look up the draft just created for $TAG"
    if ! [[ "$releases" =~ $id_pattern ]]; then
        case "$releases" in
            *" false"*) FAILURE_NOTE="GitHub lists a published release for $TAG, so a release for $TAG is public. Leave it in place and do not run --publish again; look at https://github.com/$REPO_SLUG/releases/tag/$TAG and see docs/releasing.md, \"Publishing\". Any draft for $TAG, the one this run created included, is a leftover to look at, not one to publish." ;;
            *$'\n'*) inspect_note "GitHub lists more than one draft for $TAG, and this run can't tell which one it created." ;;
        esac
        die "GitHub should list only the draft just created for $TAG, but lists: $(paste -s -d ';' - <<< "$releases")"
    fi
    RELEASE_ID="${releases% true}"
    pending_note

    step "Verifying uploaded draft assets"
    read_release || die "could not read the draft just created for $TAG"
    if [ "$RELEASE_STATE" != "true $TAG" ]; then
        # Published, under any tag, read_release has set the note.
        [[ "$RELEASE_STATE" == "false "* ]] \
            || inspect_note "GitHub no longer shows the draft this run created, release $RELEASE_ID, as a draft for $TAG (it shows '$RELEASE_STATE')."
        die "GitHub does not show release $RELEASE_ID as a draft for $TAG (it shows '$RELEASE_STATE')"
    fi
    download_release_assets "$SCRATCH/draft" "the draft for $TAG"
    artifact_manifest "$SCRATCH/draft" | cmp -s "$SCRATCH/publish.sha256" - || die "the uploaded assets differ from the verified build"

    # GitHub ignores the draft's target if a tag appears before publish. Create the exact ref
    # when absent, failing if someone else created it first; the read below checks both forms of tag again.
    check_release_source
    if [ -z "$REMOTE_TAG_COMMIT" ]; then
        TAG_NOTE=" The tag $TAG may now exist on GitHub; a later run reuses it only if it points to $COMMIT."
        pending_note
        gh_api --method POST "repos/$REPO_SLUG/git/refs" -f "ref=refs/tags/$TAG" -f "sha=$COMMIT" >/dev/null \
            || die "could not create the tag $TAG at $COMMIT on GitHub"
    fi
    step "Publishing $TAG as the latest release"
    # Origin's tags once more, right before the request: the tag must be at $COMMIT, and a higher version
    # tagged since the checks above (from another checkout, say) must not lose the latest release to this one.
    # That narrows the window to the one request below; it is not a lock.
    read_remote_refs
    version_is_highest || die "version must be above the latest release tag $NEWEST_TAG"
    [ "$REMOTE_TAG_COMMIT" = "$COMMIT" ] || die "origin has no tag $TAG at $COMMIT just before publishing"
    # A request gh reports as failed may still have reached GitHub, so what GitHub shows afterwards decides
    # what comes next. From the request on, GitHub may still apply it whatever it shows, so deleting the draft
    # can't be the next step.
    FAILURE_NOTE="A request to publish release $RELEASE_ID as $TAG was sent, and GitHub may still apply it. Look at $RELEASES_PAGE again in a few minutes: if the release is published then, leave it in place and check it as docs/releasing.md, \"Publishing\", describes; only if it is still a draft then, delete it and run --publish again.$TAG_NOTE"
    publish_failed=no
    # The fields `gh release edit --draft=false --latest` sends (cli/cli pkg/cmd/release/edit).
    gh_api --method PATCH "repos/$REPO_SLUG/releases/$RELEASE_ID" -F draft=false -f make_latest=true -f "tag_name=$TAG" >/dev/null \
        || publish_failed=yes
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
                || inspect_note "A request to publish release $RELEASE_ID as $TAG was sent, and GitHub may still apply it, but it no longer shows the release as a draft for $TAG (it shows '$RELEASE_STATE')."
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
    [ -z "$SCRATCH" ] || rm -rf "$SCRATCH"
    [ "$LOCKED" = no ] || rm -rf "$LOCK"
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
if ! mkdir "$LOCK" 2>/dev/null; then
    die "another run of scripts/release.sh is using this checkout ($(cat "$LOCK/owner" 2>/dev/null || echo 'owner not recorded'))." \
        "If no run is going on, one was stopped before it could clean up: remove the lock with rm -r ${LOCK#"$ROOT"/} and try again"
fi
LOCKED=yes
echo "pid $$, started $(date -u '+%Y-%m-%d %H:%M:%S UTC')" > "$LOCK/owner"

# Before the first clean-tree check, which keeps its lists of files here.
SCRATCH="$(mktemp -d "$RELEASE_DIR/scratch.XXXXXXXX")"

step "Checking the working tree and origin/main"
COMMIT="$(git rev-parse HEAD)"
check_release_source
echo "Releasing $TAG from commit $COMMIT"

if [ "$PUBLISH" = yes ]; then
    publish_release
    exit 0
fi

step "Checking for build inputs that git status doesn't show"
require_no_hidden_build_inputs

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

# The release must be buildable from its tagged source alone, so the gitignored local file may only
# choose who signs it.
[ -z "${XCODE_XCCONFIG_FILE:-}" ] || die "XCODE_XCCONFIG_FILE is set; a release must not depend on uncommitted build settings"
if [ -f config/local.xcconfig ]; then
    extra_settings="$(sed -E 's://.*$::' config/local.xcconfig | tr -d '\r' \
        | awk -F= '{ n = $1; gsub(/[[:space:]]/, "", n); sub(/\[.*/, "", n) } n != "" && n != "CODE_SIGN_IDENTITY" && n != "DEVELOPMENT_TEAM" { print n }' \
        | sort -u | tr '\n' ' ')"
    [ -z "$extra_settings" ] || die "config/local.xcconfig sets more than CODE_SIGN_IDENTITY and DEVELOPMENT_TEAM (${extra_settings% }); a release must not depend on uncommitted build settings"
fi

# The key every installed copy trusts. A build that embeds another one (a stray override in the
# gitignored config/local.xcconfig) would verify against itself and still strand those installs.
# Read as xcconfig reads it: `//` starts a comment, and `$()`, an empty setting, is how base.xcconfig writes
# a `//` inside the key. Any other `$(...)` would need Xcode to expand, so it is refused.
COMMITTED_ED_PUBLIC_KEY="$(awk '/^SPARKLE_PUBLIC_ED_KEY *=/ { sub(/^[^=]*= */, ""); sub(/[[:space:]]*\/\/.*$/, ""); gsub(/[$][(][)]/, ""); sub(/[[:space:]]+$/, ""); print; exit }' config/base.xcconfig)"
[[ "$COMMITTED_ED_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]+=*$ ]] \
    || die "SPARKLE_PUBLIC_ED_KEY in config/base.xcconfig is not a plain base64 key once comments and \$() are removed"

MIN_SYSTEM_VERSION="$(awk -F ' *= *' '$1 == "MACOSX_DEPLOYMENT_TARGET" { print $2 }' config/base.xcconfig)"
[[ "$MIN_SYSTEM_VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]] || die "could not read a bare MACOSX_DEPLOYMENT_TARGET from config/base.xcconfig (got '$MIN_SYSTEM_VERSION')"

step "Building $APP_NAME $VERSION (build $BUILD_VERSION, Release); log: ${BUILD_LOG#"$ROOT"/}"
rm -rf "$DERIVED_DATA" "$OUT"
if ! xcodebuild -project alt-tab-macos.xcodeproj -scheme Release -configuration Release \
        -derivedDataPath "$DERIVED_DATA" MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_VERSION" KYCLE_SOURCE_COMMIT="$COMMIT" build >"$BUILD_LOG" 2>&1; then
    tail -n 40 "$BUILD_LOG" >&2
    die "the Release build failed; full log in $BUILD_LOG"
fi
[ -d "$APP" ] || die "build succeeded but $APP is missing"
require_clean_tree

step "Checking the app's version and code signatures"
info() { plutil -extract "$1" raw -o - "$APP/Contents/Info.plist"; }
[ "$(info CFBundleShortVersionString)" = "$VERSION" ] || die "CFBundleShortVersionString is '$(info CFBundleShortVersionString)', expected $VERSION"
[ "$(info CFBundleVersion)" = "$BUILD_VERSION" ] || die "CFBundleVersion is '$(info CFBundleVersion)', expected $BUILD_VERSION"
[ "$(info LSMinimumSystemVersion)" = "$MIN_SYSTEM_VERSION" ] || die "LSMinimumSystemVersion is '$(info LSMinimumSystemVersion)', expected $MIN_SYSTEM_VERSION"
[ "$(info CFBundleIdentifier)" = "$BUNDLE_ID" ] || die "CFBundleIdentifier is '$(info CFBundleIdentifier)', expected $BUNDLE_ID; remove the override from config/local.xcconfig"
[ "$(info KycleSourceCommit)" = "$COMMIT" ] || die "the app's KycleSourceCommit is '$(info KycleSourceCommit)', expected $COMMIT"
[ "$(info SURequireSignedFeed)" = true ] || die "Sparkle must require a signed feed"
[ "$(info SUVerifyUpdateBeforeExtraction)" = true ] || die "Sparkle must verify updates before extraction"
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
    # Release keeps macOS library validation; only Debug signs with alt_tab_macos.entitlements (config/debug.xcconfig).
    entitlements="$(codesign -d --entitlements - --xml "$file" 2>/dev/null)" || die "could not read the entitlements of $rel"
    [[ "$entitlements" != *disable-library-validation* ]] || die "$rel is signed with the entitlement that turns off library validation"
    checked=$((checked + 1))
done < <(find "$APP" -type f -print0)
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
stray="$(find "$SCRATCH/unpacked" \( -name '._*' -o -name '__MACOSX' \) | sed -n 1p)"
[ -z "$stray" ] || die "$ARCHIVE_NAME contains macOS metadata files (${stray#"$SCRATCH"/unpacked/}); the tar options did not keep them out"
tree_digest "$APP" > "$SCRATCH/app.digest"
tree_digest "$UNPACKED_APP" > "$SCRATCH/unpacked.digest"
cmp -s "$SCRATCH/app.digest" "$SCRATCH/unpacked.digest" || die "the unpacked $ARCHIVE_NAME differs from the built app (file hashes, links and modes: $(diff "$SCRATCH/app.digest" "$SCRATCH/unpacked.digest" | sed -n 1,5p | tr '\n' ';'))"
codesign --verify --deep --strict "$UNPACKED_APP" || die "codesign --verify --deep --strict rejected the app unpacked from $ARCHIVE_NAME"
echo "Unpacked $ARCHIVE_NAME is identical to the built app ($(wc -l < "$SCRATCH/app.digest" | tr -d ' ') entries) and passes codesign --verify --deep --strict"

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
