#!/usr/bin/env python3
"""Exercise release source and draft guards with local Git and a simulated GitHub."""

import hashlib
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import tempfile
import unittest

import parallel_unittest


RELEASE_SCRIPT = Path(__file__).with_name('release.sh')
# The fake gh runs the script's --jq expressions with jq (macOS 15 and later have /usr/bin/jq).
JQ = shutil.which('jq')
if JQ is None:
    raise SystemExit('jq is not on PATH: these tests run the release script\'s --jq expressions with it')
TAG = 'v1.1.0'
ASSETS = ('Kycle-1.1.0.tar.xz', 'appcast.xml')
OTHER_COMMIT = 'a' * 40
LATEST_APPCAST = 'https://github.com/amanthanvi/kycle/releases/latest/download/appcast.xml'
# GitHub calls up to the draft's verification, and from publishing to the end.
DRAFT_CALLS = ['api GET immutable-releases', 'api GET releases', 'release create', 'api GET releases', 'api GET releases/1001',
               'api GET releases/assets/11', 'api GET releases/assets/12']
LOOKUP_CALLS = DRAFT_CALLS[:2]
# A listing that gives no draft the address gh printed is read again: ten looks in all, three seconds apart.
LOOK_AGAIN = ['sleep 3', 'api GET releases']
LAST_LOOK = ' on the last of 10 looks, 3 seconds apart'
WAITING = "GitHub's list does not show the new draft yet; reading it again, up to 10 looks in all, 3 seconds apart\n"
# What the script says is left on GitHub when it stops once the release is public.
PUBLIC = f'{TAG} is public. Leave it in place and do not run --publish again'
# The first read of the draft is the one right before the publish request.
PUBLISHED_CALLS = ['api GET releases/1001', 'api PATCH releases/1001', 'api GET releases/1001',
                   'api GET releases/assets/11', 'api GET releases/assets/12', f'curl {LATEST_APPCAST}']


# What the run shows of GitHub's answer when the fake refuses the publish request as GitHub did in a rehearsal.
SPENT_TAG_ANSWER = ('{"message":"Validation Failed","errors":[{"resource":"Release","code":"custom","field":"tag_name",'
                    '"message":"tag_name was used by an immutable release"}],'
                    '"documentation_url":"https://docs.github.com/rest/releases/releases#update-a-release","status":"422"}')


def pending_note():
    """What the script says when it stops between starting to create the draft and knowing which release it is."""
    return (f'Look at https://github.com/amanthanvi/kycle/releases. If {TAG} is published there, leave it in place and check '
            f'it as docs/releasing.md, "Publishing", describes. Otherwise find out what each draft for {TAG} is and whose '
            'before deleting one or running --publish again: this run may have created one, but stopped before it could '
            'tell which.')


def own_draft_note(tag_commit=None, checked=True):
    """What the script says when it stops once the listing has given release 1001 the address gh printed, before
    publishing: with checked, after finding this build's assets in it; without, before looking inside it."""
    if checked:
        found = ("Release 1001 is the draft this run created, and it held this build's two assets when the run checked "
                 'them. While it is a draft, it is not public: delete it and run --publish again.')
    else:
        found = ('Release 1001 has the address gh release create printed for the draft this run created, but the run '
                 'stopped before checking its assets: look at what it holds before deleting it or running --publish again.')
    note = (f'Look at https://github.com/amanthanvi/kycle/releases. If {TAG} is published there, leave it in place and check '
            f'it as docs/releasing.md, "Publishing", describes. {found}')
    if tag_commit:
        note += f' The tag {TAG} may now exist on GitHub; a later run reuses it only if it points to {tag_commit}.'
    return note


def mismatch_note():
    """What the script says when the draft the listing gave the address gh printed doesn't hold this build's assets."""
    return (f'Look at https://github.com/amanthanvi/kycle/releases. If {TAG} is published there, leave it in place and check '
            f'it as docs/releasing.md, "Publishing", describes. Release 1001 has the address gh release create printed for '
            "the draft this run created, but not this build's two assets, so it may be another run's draft: find out what "
            'it is and whose before deleting it or running --publish again.')


def sent_note(tag_commit=None):
    """What the script says when it stops after sending the publish request without seeing the release public."""
    note = (f'A request to publish release 1001, the draft this run created, as {TAG} was sent, and GitHub may still apply '
            'it; nothing says for certain when it no longer can. Look at https://github.com/amanthanvi/kycle/releases: if '
            f'{TAG} is published there, leave it in place and check it as docs/releasing.md, "Publishing", describes. If it '
            "is still a draft, don't delete it: docs/releasing.md, \"After an uncertain publish request\", says how to "
            'finish the release without destroying anything.')
    if tag_commit:
        note += f' The tag {TAG} may now exist on GitHub; a later run reuses it only if it points to {tag_commit}.'
    return note


def inspect_note(finding, tag_commit=None):
    """What the script says when it can't tell which draft is its own, or finds its draft other than it left it."""
    note = (f'{finding} Find out what happened before deleting a draft or running --publish again: look at '
            f'https://github.com/amanthanvi/kycle/releases, and if {TAG} is published there, leave it in place and check it '
            'as docs/releasing.md, "Publishing", describes.')
    if tag_commit:
        note += f' The tag {TAG} may now exist on GitHub; a later run reuses it only if it points to {tag_commit}.'
    return note


# What the script says when the listing after the upload shows a published release for the tag.
LISTED_PUBLIC_NOTE = (f'GitHub lists a published release for {TAG}, so a release for {TAG} is public. Leave it in place and '
                      f'do not run --publish again; look at https://github.com/amanthanvi/kycle/releases/tag/{TAG} and see '
                      f'docs/releasing.md, "Publishing". Any draft for {TAG}, the one this run created included, is a leftover '
                      'to look at, not one to publish.')


def public_note(tag):
    """What the script says once a read of release 1001 has shown it published, under any tag."""
    return (f'GitHub shows release 1001 as published, under the tag {tag}, so it is public. Leave it in place and do not '
            'run --publish again; look at https://github.com/amanthanvi/kycle/releases and see docs/releasing.md, '
            '"Publishing".')


def default_signals():
    # bash can't trap a signal that was ignored when it started, as SIGHUP is under nohup.
    for number in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
        signal.signal(number, signal.SIG_DFL)


def real_git():
    """The git that Apple's /usr/bin/git runs, found once here. /usr/bin/git looks it up again on every call: 15 ms a call against 7 ms."""
    if shutil.which('git') == '/usr/bin/git' and shutil.which('xcrun'):
        found = subprocess.run(['xcrun', '--find', 'git'], capture_output=True, text=True).stdout.strip()
        if os.access(found, os.X_OK):
            return found
    return shutil.which('git')


class in_parts:
    """Makes a test that runs many independent cases into `count` tests, name_1 to name_<count>, which parallel_unittest
    can run side by side. The test is given `share`, which picks its part's cases; between them the parts run every case."""

    def __init__(self, count):
        self.count = count

    def __call__(self, test):
        self.test = test
        return self

    def __set_name__(self, owner, name):
        delattr(owner, name)
        for part in range(self.count):
            setattr(owner, f'{name}_{part + 1}', self.one(part))

    def one(self, part):
        return lambda case: self.test(case, lambda cases: cases[part::self.count])


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix='kycle-release-test-')
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.repo = self.root / 'repo'
        self.repo.mkdir()
        (self.repo / 'scripts').mkdir()
        shutil.copy(RELEASE_SCRIPT, self.repo / 'scripts')
        self.out = self.repo / 'build/release' / TAG
        self.out.mkdir(parents=True)
        (self.repo / '.gitignore').write_text('/build/\n', encoding='utf-8')
        tools = self.root / 'bin'
        tools.mkdir()
        self.env = os.environ | {
            'PATH': f'{tools}:{os.environ["PATH"]}',
            'FIXTURE': str(self.root),
            'GIT_CONFIG_GLOBAL': '/dev/null',
            'GIT_CONFIG_NOSYSTEM': '1',
            # Where git looks for attributes when core.attributesFile is unset.
            'XDG_CONFIG_HOME': str(self.root / 'xdg'),
            'REAL_GIT': real_git(),
            'JQ': JQ,
        }
        # ls-remote answers from $FIXTURE/remote-refs, only for origin and only with the refs asked for: like git,
        # a pattern matches the end of a ref name, with shell wildcards. From the call number on the first line of
        # $FIXTURE/later-refs, the refs on its other lines are there too; from the one on the first line of
        # $FIXTURE/later-local-tag, this clone has the tag on its second line.
        # The real git's path is written in: the script runs some git commands under env -i.
        self.write_tool('git', f'''
[ "$1" = ls-remote ] || exec '{self.env["REAL_GIT"]}' "$@"''' + r'''
[ "$2" = origin ] && [ "$#" -gt 2 ] || { echo "unexpected git $*" >&2; exit 1; }
shift 2
echo >> "$FIXTURE/ls-remote-calls"
refs="$FIXTURE/remote-refs"
if [ -f "$FIXTURE/later-refs" ] && [ "$(wc -l < "$FIXTURE/ls-remote-calls")" -ge "$(sed -n 1p "$FIXTURE/later-refs")" ]; then
    sed 1d "$FIXTURE/later-refs" | cat "$refs" - > "$FIXTURE/refs-now"
    refs="$FIXTURE/refs-now"
fi
if [ -f "$FIXTURE/later-local-tag" ] && [ "$(wc -l < "$FIXTURE/ls-remote-calls")" -ge "$(sed -n 1p "$FIXTURE/later-local-tag")" ]; then
    "$REAL_GIT" -C "$FIXTURE/repo" tag -f "$(sed -n 2p "$FIXTURE/later-local-tag")" > /dev/null
fi
while IFS=$'\t' read -r sha ref; do
    for pattern in "$@"; do
        case "$ref" in $pattern|*/$pattern) printf '%s\t%s\n' "$sha" "$ref"; break ;; esac
    done
done < "$refs"
''')
        # Like the real gh: `gh api` runs its --jq expression over the response (here with jq itself) and prints
        # the result, and on an HTTP error prints the JSON body on stdout and "gh: <message> (HTTP <status>)" on
        # stderr (a body that is not JSON it prints as it is, gh 2.96.0, with "gh: HTTP <status>"). The releases
        # GitHub has are $FIXTURE/releases.json; the listing returns one release per page, so only --paginate sees
        # past the first. Release 1001's assets are the files in $FIXTURE/uploaded.
        self.write_tool('gh', r'''
call="$1 $2"
method=GET endpoint= fields= header= hostname= paginate=no jq_expression=
if [ "$1" = api ]; then
    shift
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --hostname) hostname="$2"; shift 2 ;;
            --method) method="$2"; shift 2 ;;
            --paginate) paginate=yes; shift ;;
            # Kept with the flag: -F sends true, false and numbers as JSON values, -f always as strings.
            -f|-F) fields="$fields$1 $2
"; shift 2 ;;
            -H) header="$2"; shift 2 ;;
            --jq) jq_expression="$2"; shift 2 ;;
            -*) echo "unexpected option $1" >&2; exit 1 ;;
            *) endpoint="${1#repos/amanthanvi/kycle/}"; [ "$endpoint" != "$1" ] || exit 1; shift ;;
        esac
    done
    [ "$hostname" = github.com ] || { echo 'gh api without --hostname github.com' >&2; exit 1; }
    call="api $method $endpoint"
fi
printf '%s\n' "$call" >> "$FIXTURE/gh-calls"
http_error() {
    printf '{"message":"%s","status":"%s"}' "$2" "$1"
    printf 'gh: %s (HTTP %s)\n' "$2" "$1" >&2
    exit 1
}
respond() {
    if [ -n "$jq_expression" ]; then "$JQ" -r "$jq_expression"; else cat; fi
}
update_releases() {
    "$JQ" "$@" "$FIXTURE/releases.json" > "$FIXTURE/releases.new" && mv "$FIXTURE/releases.new" "$FIXTURE/releases.json"
}
published() { "$JQ" -e 'any(.[]; .id == 1001 and .draft == false)' "$FIXTURE/releases.json" > /dev/null; }
# Sends a signal to the release script (whose pid its lock records) when the test asked for one at this point.
signal_at() {
    [ -f "$FIXTURE/signal" ] && [ "$(cut -d ' ' -f 1 "$FIXTURE/signal")" = "$1" ] || return 0
    kill "-$(cut -d ' ' -f 2 "$FIXTURE/signal")" "$(sed -n 's/^pid \([0-9]*\),.*/\1/p' "$FIXTURE/repo/build/release/lock/owner")"
    rm "$FIXTURE/signal"
}
if [ -f "$FIXTURE/signed-out" ] && [ "${call%% *}" = api ]; then http_error 401 'Bad credentials'; fi
if [ -f "$FIXTURE/no-colour-setting-elsewhere" ] && [ "$call" != 'api PATCH releases/1001' ] && [ -n "${NO_COLOR:-}" ]; then
    echo "NO_COLOR reached $call" >&2
    exit 1
fi
case "$call" in
    'release create')
        shift 2
        tag="$1" repo= target= draft=no assets=
        shift
        while [ "$#" -gt 0 ]; do
            case "$1" in
                --repo) repo="$2"; shift 2 ;;
                --target) target="$2"; shift 2 ;;
                --title|--notes-file) shift 2 ;;
                --draft) draft=yes; shift ;;
                -*) echo "unexpected option $1" >&2; exit 1 ;;
                *) assets="$assets$1
"; shift ;;
            esac
        done
        if [ "$tag $repo $draft $target" != "v1.1.0 github.com/amanthanvi/kycle yes $("$REAL_GIT" -C "$FIXTURE/repo" rev-parse HEAD)" ]; then
            echo "unexpected release create: $tag $repo $draft $target" >&2; exit 1
        fi
        # A folder in the scratch folder, or the lock, that the cleanup can't remove.
        for kind in scratch lock; do
            [ -f "$FIXTURE/unremovable-$kind" ] || continue
            if [ "$kind" = lock ]; then folder="$FIXTURE/repo/build/release/lock"; else
                folder="$(ls -d "$FIXTURE"/repo/build/release/scratch.*)/stuck"; mkdir "$folder"; touch "$folder/file"; fi
            chmod 500 "$folder"
            echo "$folder" >> "$FIXTURE/unremovable"
        done
        if [ -f "$FIXTURE/create-fails" ]; then echo 'HTTP 502: Bad Gateway' >&2; exit 1; fi
        mkdir "$FIXTURE/uploaded"
        while IFS= read -r asset; do [ -z "$asset" ] || cp "$asset" "$FIXTURE/uploaded/"; done <<< "$assets"
        update_releases '. + [{"id": 1001, "tag_name": "v1.1.0", "draft": true}]'
        if [ -f "$FIXTURE/head-moves-to" ]; then "$REAL_GIT" -C "$FIXTURE/repo" reset --quiet --hard "$(cat "$FIXTURE/head-moves-to")"; fi
        if [ -f "$FIXTURE/second-draft" ]; then update_releases '. + [{"id": 1002, "tag_name": "v1.1.0", "draft": true}]'; fi
        if [ -f "$FIXTURE/published-twin" ]; then update_releases '. + [{"id": 1002, "tag_name": "v1.1.0", "draft": false}]'; fi
        # The new release listed as published, alone.
        if [ -f "$FIXTURE/created-published" ]; then update_releases 'map(if .id == 1001 then .draft = false else . end)'; fi
        # This run's draft is 1002, which the listing doesn't show yet; 1001 is another run's, with the same assets.
        if [ -f "$FIXTURE/listed-other-draft" ]; then
            update_releases '. + [{"id": 1002, "tag_name": "v1.1.0", "draft": true, "unlisted": true}]'
        fi
        if [ -f "$FIXTURE/extra-asset" ]; then echo extra > "$FIXTURE/uploaded/extra.txt"; fi
        # One asset whose name is both names joined by a space.
        if [ -f "$FIXTURE/joined-asset-name" ]; then rm "$FIXTURE"/uploaded/*; echo joined > "$FIXTURE/uploaded/Kycle-1.1.0.tar.xz appcast.xml"; fi
        # Another draft that the listing gives the same address.
        if [ -f "$FIXTURE/duplicate-address" ]; then
            update_releases '. + [{"id": 1002, "tag_name": "v1.1.0", "draft": true, "html_url": "https://github.com/amanthanvi/kycle/releases/tag/untagged-1001"}]'
        fi
        # This run's draft listed with an empty address, or not listed yet.
        if [ -f "$FIXTURE/empty-address" ]; then update_releases 'map(if .id == 1001 then .html_url = "" else . end)'; fi
        if [ -f "$FIXTURE/created-unlisted" ] || [ -f "$FIXTURE/listed-late" ]; then
            update_releases 'map(if .id == 1001 then .unlisted = true else . end)'
        fi
        # What gh prints after the uploads: the new release's html_url and a newline, on stdout, and nothing else there
        # (cli/cli pkg/cmd/release/create/create.go, 2.96.0 to 2.105.0). This run's draft is 1002 when another's is listed.
        if [ -f "$FIXTURE/create-prints" ]; then cat "$FIXTURE/create-prints"
        elif [ -f "$FIXTURE/listed-other-draft" ]; then echo https://github.com/amanthanvi/kycle/releases/tag/untagged-1002
        else echo https://github.com/amanthanvi/kycle/releases/tag/untagged-1001; fi
        ;;
    'api GET immutable-releases')
        if [ -f "$FIXTURE/immutable-unknown" ]; then http_error 404 'Not Found'; fi
        enabled=true
        if [ -f "$FIXTURE/immutable-off" ]; then enabled=false; fi
        respond <<< "{\"enabled\": $enabled, \"enforced_by_owner\": false}"
        ;;
    'api GET releases')
        # A draft's html_url is untagged-<hex> (here its id), as observed read-only on GitHub; a published release's
        # names its tag. Fixtures give two drafts one address to show what the run does if GitHub ever did.
        # The listings after the draft's creation are counted, and a fixture names the look it acts on:
        # listed-late, from which the new draft is listed (it is missing before); published-on-look, from which
        # another release for the tag is public; duplicate-on-look, from which another draft has the new draft's
        # address; listing-fails-on-look, the one look that GitHub answers with an error.
        if [ -d "$FIXTURE/uploaded" ]; then
            echo >> "$FIXTURE/looks"
            look="$(wc -l < "$FIXTURE/looks")"
            on_look() { [ -f "$FIXTURE/$1" ] && [ "$look" -"$2" "$(cat "$FIXTURE/$1")" ]; }
            if on_look listed-late ge; then update_releases 'map(del(.unlisted))'; fi
            if on_look published-on-look eq; then update_releases '. + [{"id": 1002, "tag_name": "v1.1.0", "draft": false}]'; fi
            if on_look duplicate-on-look eq; then
                update_releases '. + [{"id": 1002, "tag_name": "v1.1.0", "draft": true, "html_url": "https://github.com/amanthanvi/kycle/releases/tag/untagged-1001"}]'
            fi
            if on_look listing-fails-on-look eq; then http_error 502 'Bad Gateway'; fi
        fi
        pages="$("$JQ" -c '.[] | select(.unlisted | not)
            | .html_url //= "https://github.com/amanthanvi/kycle/releases/tag/" + (if .draft then "untagged-\(.id)" else .tag_name end)
            | [.]' "$FIXTURE/releases.json")"
        [ "$paginate" = yes ] || pages="$(sed -n 1p <<< "$pages")"
        while IFS= read -r page; do [ -z "$page" ] || respond <<< "$page"; done <<< "$pages"
        ;;
    'api GET releases/1001')
        # On the second read before the publish request, the one right before it: as named in the file, an asset
        # added, the draft moved to another tag or published, or its assets changed as below.
        if [ -f "$FIXTURE/changed-before-request" ] && [ ! -f "$FIXTURE/patched" ]; then
            echo >> "$FIXTURE/draft-reads"
            if [ "$(wc -l < "$FIXTURE/draft-reads")" -eq 2 ]; then
                case "$(cat "$FIXTURE/changed-before-request")" in
                    asset) echo extra > "$FIXTURE/uploaded/extra.txt" ;;
                    tag) update_releases 'map(if .id == 1001 then .tag_name = "v9.9.9" else . end)' ;;
                    published) update_releases 'map(if .id == 1001 then .draft = false else . end)' ;;
                    # The same two names under new ids, as new uploads get; the same ids with the names swapped;
                    # the same assets listed in another order (reordered, or unreordered after a first listing in
                    # reverse order); no assets.
                    replaced) echo 21 > "$FIXTURE/id-base" ;;
                    renamed) touch "$FIXTURE/names-swapped" ;;
                    reordered) touch "$FIXTURE/assets-reversed" ;;
                    unreordered) rm "$FIXTURE/assets-reversed" ;;
                    emptied) rm "$FIXTURE"/uploaded/* ;;
                esac
            fi
        fi
        if [ -f "$FIXTURE/patched" ]; then
            signal_at read-after-publish
            if [ -f "$FIXTURE/offline-after-publishing" ]; then echo 'error connecting to api.github.com' >&2; exit 1; fi
            # The request gh reported as failed takes effect after the first read.
            if [ -f "$FIXTURE/publish-applied-late" ] && [ -f "$FIXTURE/read-once" ]; then
                update_releases 'map(if .id == 1001 then .draft = false else . end)'
            fi
            touch "$FIXTURE/read-once"
        fi
        "$JQ" -e 'any(.[]; .id == 1001)' "$FIXTURE/releases.json" > /dev/null || http_error 404 'Not Found'
        # Asset ids from 11 (or $FIXTURE/id-base) up, in byte order of the names.
        base=11; [ ! -f "$FIXTURE/id-base" ] || base="$(cat "$FIXTURE/id-base")"
        assets="$(LC_ALL=C ls "$FIXTURE/uploaded" | "$JQ" -R -s --argjson base "$base" 'split("\n") | map(select(. != "")) | to_entries | map({id: (.key + $base), name: .value})')"
        if [ -f "$FIXTURE/names-swapped" ]; then assets="$("$JQ" '[.[0].id, .[1].id] as $ids | [{id: $ids[0], name: .[1].name}, {id: $ids[1], name: .[0].name}]' <<< "$assets")"; fi
        if [ -f "$FIXTURE/assets-reversed" ]; then assets="$("$JQ" reverse <<< "$assets")"; fi
        release="$("$JQ" --argjson assets "$assets" '.[] | select(.id == 1001) | . + {assets: $assets}' "$FIXTURE/releases.json")"
        if [ -f "$FIXTURE/not-a-draft" ]; then release="$("$JQ" '.draft = false' <<< "$release")"; fi
        if [ -f "$FIXTURE/wrong-tag" ]; then release="$("$JQ" '.tag_name = "v9.9.9"' <<< "$release")"; fi
        respond <<< "$release"
        ;;
    'api GET releases/assets/'*)
        [ "$header" = 'Accept: application/octet-stream' ] || exit 1
        # Reads stdin, as a gh that prompted or took input would.
        cat > /dev/null
        # Fails while the release is in the state named in the file, draft or published.
        if [ -f "$FIXTURE/download-fails" ] && [ "$(cat "$FIXTURE/download-fails")" = "$(if published; then echo published; else echo draft; fi)" ]; then
            http_error 502 'Bad Gateway'
        fi
        base=11; [ ! -f "$FIXTURE/id-base" ] || base="$(cat "$FIXTURE/id-base")"
        name="$(LC_ALL=C ls "$FIXTURE/uploaded" | sed -n "$((${endpoint##*/} - base + 1))p")"
        cat "$FIXTURE/uploaded/$name"
        if [ -f "$FIXTURE/corrupt" ] && [ "$name" = appcast.xml ]; then printf x; fi
        if [ -f "$FIXTURE/replaced-after-publishing" ] && [ "$name" != appcast.xml ] && published; then printf x; fi
        if [ -f "$FIXTURE/racing-tag" ]; then cat "$FIXTURE/racing-tag" >> "$FIXTURE/remote-refs"; fi
        published || signal_at draft-assets
        ;;
    'api POST git/refs')
        field() { sed -n "s/^-f $1=//p" <<< "$fields"; }
        # Someone else's tag, created just before this request.
        if [ -f "$FIXTURE/tag-created-meanwhile" ]; then
            printf '%s\t%s\n' "$(cat "$FIXTURE/tag-created-meanwhile")" "$(field ref)" >> "$FIXTURE/remote-refs"
        fi
        if cut -f 2 "$FIXTURE/remote-refs" | grep -qxF "$(field ref)"; then http_error 422 'Reference already exists'; fi
        [ -f "$FIXTURE/tag-not-created" ] || printf '%s\t%s\n' "$(field sha)" "$(field ref)" >> "$FIXTURE/remote-refs"
        if [ -f "$FIXTURE/answer-unwritable" ]; then mkdir "$(ls -d "$FIXTURE"/repo/build/release/scratch.*)/publish-answer"; fi
        ;;
    'api PATCH releases/1001')
        for field in '-F draft=false' '-f make_latest=true' '-f tag_name=v1.1.0'; do grep -qxe "$field" <<< "$fields" || exit 1; done
        touch "$FIXTURE/patched"
        if [ -f "$FIXTURE/publish-refused" ] || [ -f "$FIXTURE/offline-after-publishing" ] || [ -f "$FIXTURE/publish-applied-late" ]; then
            http_error 502 'Bad Gateway'
        fi
        # GitHub's answer for a tag whose published immutable release had been deleted: message and errors as
        # recorded in a rehearsal, documentation_url and status as GitHub's error bodies have them. With colour
        # forced, gh 2.96.0 colours and indents the body even into a file; NO_COLOR with an empty CLICOLOR_FORCE
        # stops that.
        if [ -f "$FIXTURE/publish-tag-spent" ]; then
            if [ -n "${CLICOLOR_FORCE:-}" ] || { [ -n "${GH_FORCE_TTY:-}" ] && [ -z "${NO_COLOR:-}" ]; }; then
                printf '\033[1;37m{\033[m\n  \033[1;34m"message"\033[m\033[1;37m:\033[m \033[32m"Validation Failed"\033[m\n\033[1;37m}\033[m\n'
            else
                printf '%s' '{"message":"Validation Failed","errors":[{"resource":"Release","code":"custom","field":"tag_name","message":"tag_name was used by an immutable release"}],"documentation_url":"https://docs.github.com/rest/releases/releases#update-a-release","status":"422"}'
            fi
            echo 'gh: Validation Failed (HTTP 422)' >&2
            exit 1
        fi
        # An answer that is not GitHub's: an escape sequence, other control bytes, valid UTF-8 outside ASCII, two
        # bytes that are not valid UTF-8 (a bare 8-bit CSI among them), and more than 1000 bytes.
        if [ -f "$FIXTURE/publish-answer-hostile" ]; then
            printf 'first\033[2Jline\r\nsecond\tline\302\233 caf\303\251 \233\377\177%01200d' 0
            echo 'gh: HTTP 502' >&2
            exit 1
        fi
        # GitHub applied the request, and what answered was an error with a body.
        if [ -f "$FIXTURE/publish-error-after-applying" ]; then
            update_releases 'map(if .id == 1001 then .draft = false else . end)'
            http_error 502 'Bad Gateway'
        fi
        if [ -f "$FIXTURE/tag-vanishes" ]; then grep -v refs/tags/ "$FIXTURE/remote-refs" > "$FIXTURE/refs" && mv "$FIXTURE/refs" "$FIXTURE/remote-refs"; fi
        [ -f "$FIXTURE/unpublished" ] || update_releases 'map(if .id == 1001 then .draft = false else . end)'
        if [ -f "$FIXTURE/extra-asset-after-publishing" ]; then echo extra > "$FIXTURE/uploaded/extra.txt"; fi
        if [ -f "$FIXTURE/renamed-on-publish" ]; then update_releases 'map(if .id == 1001 then .tag_name = "v1.1.1" else . end)'; fi
        signal_at publish
        # The change went through, but gh never saw the answer.
        if [ -f "$FIXTURE/publish-response-lost" ]; then echo 'net/http: timeout awaiting response headers' >&2; exit 1; fi
        # GitHub answers an accepted request with the release.
        printf '%s' '{"id":1001,"tag_name":"v1.1.0"}'
        ;;
    *) exit 1 ;;
esac
''')
        # Serves the latest published release's appcast.xml, as github.com does to anyone; refuses anything that
        # could send credentials.
        self.write_tool('curl', r'''
printf '%s\n' "curl $9" >> "$FIXTURE/gh-calls"
[ "$*" = "-q -fsSL --proto =https --max-time 30 -o $8 https://github.com/amanthanvi/kycle/releases/latest/download/appcast.xml" ] || exit 2
echo >> "$FIXTURE/curl-calls"
# Unreachable on every try, or on the tries listed one per line.
if [ -f "$FIXTURE/latest-unreachable" ]; then
    tries="$(cat "$FIXTURE/latest-unreachable")"
    if [ -z "$tries" ] || grep -qxF "$(wc -l < "$FIXTURE/curl-calls" | tr -d ' ')" <<< "$tries"; then
        echo 'curl: (6) Could not resolve host: github.com' >&2; exit 6
    fi
fi
# Serves the previous release's feed this many more times before the new one.
lag="$(cat "$FIXTURE/latest-lag" 2>/dev/null || echo 0)"
if [ "$lag" -gt 0 ]; then echo "$((lag - 1))" > "$FIXTURE/latest-lag"; fi
if "$JQ" -e 'any(.[]; .id == 1001 and .draft == false)' "$FIXTURE/releases.json" > /dev/null && [ "$lag" = 0 ]; then
    cp "$FIXTURE/uploaded/appcast.xml" "$8"
else
    echo 'previous release' > "$8"
fi
''')
        self.write_tool('sleep', '''
printf '%s\\n' "sleep $*" >> "$FIXTURE/gh-calls"
''')
        # A release for another tag, alone on the listing's first page.
        self.releases_json = self.root / 'releases.json'
        self.releases_json.write_text(json.dumps([{'id': 500, 'tag_name': 'v1.0.0', 'draft': False}]), encoding='utf-8')
        self.git('init', '--quiet', '--initial-branch=main')
        self.git('remote', 'add', 'origin', 'https://github.com/amanthanvi/kycle')
        self.git('add', '.')
        self.git('commit', '--quiet', '-m', 'Release fixture')
        self.commit = self.git('rev-parse', 'HEAD').stdout.strip()
        self.refs = self.root / 'remote-refs'
        self.refs.write_text(f'{self.commit}\trefs/heads/main\n', encoding='utf-8')

    def write_tool(self, name, script):
        executable = self.root / 'bin' / name
        executable.write_text('#!/bin/bash\nset -eu\n' + script, encoding='utf-8')
        executable.chmod(0o755)

    def git(self, *args):
        return subprocess.run(['git', '-c', 'user.name=Release Test', '-c', 'user.email=release@example.invalid',
                               '-c', 'commit.gpgsign=false', *args], cwd=self.repo, env=self.env,
                              check=True, capture_output=True, text=True, encoding='utf-8')

    def release(self, *args, version='1.1.0', stderr_closed=False, stderr_broken=False, bash_options=()):
        command = ['bash', *bash_options, 'scripts/release.sh', version, *args]
        if stderr_closed:
            command = ['bash', '-c', 'exec 2>&-; exec "$@"', 'release', *command]
        elif stderr_broken:
            # A pipe whose reader is already gone: any write to it is a SIGPIPE.
            reader, writer = os.pipe()
            os.close(reader)
            try:
                return subprocess.run(command, cwd=self.repo, env=self.env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                      stderr=writer, text=True, encoding='utf-8', preexec_fn=default_signals)
            finally:
                os.close(writer)
        return subprocess.run(command, cwd=self.repo, env=self.env, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                              encoding='utf-8', preexec_fn=default_signals)

    def simulate_verified_build(self):
        manifest = [f'commit {self.commit}']
        for filename in ASSETS:
            content = filename.encode()
            (self.out / filename).write_bytes(content)
            manifest.append(f'{hashlib.sha256(content).hexdigest()}  {filename}')
        (self.out / 'publish.sha256').write_text('\n'.join(manifest) + '\n', encoding='utf-8')
        (self.out / 'release-notes.md').write_text('Release notes\n', encoding='utf-8')

    def add_release(self, release_id, draft, tag=TAG):
        releases = json.loads(self.releases_json.read_text(encoding='utf-8'))
        self.releases_json.write_text(json.dumps(releases + [{'id': release_id, 'tag_name': tag, 'draft': draft}]),
                                      encoding='utf-8')

    def signal_at(self, point, signal):
        (self.root / 'signal').write_text(f'{point} {signal}\n', encoding='utf-8')

    def github_calls(self):
        calls = self.root / 'gh-calls'
        return calls.read_text(encoding='utf-8').splitlines() if calls.exists() else []

    def assert_note(self, result, note):
        # The note is the last thing a stopped run prints.
        self.assertTrue(result.stderr.endswith(f'{note}\n'), f'{note!r} does not end {result.stderr!r}')

    def assert_refused(self, result, reason):
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn(reason, result.stderr)

    PATH_REFUSAL = ("the path of {what}, {}, holds '{}', which the release checks can't follow: Xcode's log writes such "
                    "characters escaped, where the check of what the build read doesn't look for them, and gh reads # in a "
                    "file's path as the start of a label. Move {move} to a path of ASCII letters, digits, spaces and . _ / + -")

    def test_checkout_path_the_checks_cannot_follow(self):
        # origin set to another repository: a run that gets past the path check stops at the next one.
        self.git('remote', 'set-url', 'origin', 'https://github.com/someone/kycle')
        real = self.root / 'real'
        real.mkdir()
        self.repo.rename(real / 'repo')
        for name, resolved, args, char in (
                # The path as cd gives it: through a link so named.
                ('ky(cle', None, (), '('), ('ky=cle', None, (), '='), ('ky#cle', None, ('--publish',), '#'),
                ('ky$cle', None, (), '$'), ('ky"cle', None, (), '"'), ('ky\\cle', None, (), '\\'), ('ky>cle', None, (), '>'),
                ('ky*cle', None, (), '*'), ('ky\tcle', None, (), '\t'), ('kyécle', None, (), None),
                # Xcode writes ~ escaped on every command line, and @ on a script phase's.
                ('ky~cle', None, (), '~'), ('ky@cle', None, (), '@'),
                # With links resolved: the checkout in a folder so named, run through a link without it.
                ('kycle-link', 'ky)cle', (), ')'),
                # Nothing but the characters allowed.
                ('a+b-c.d_e f', None, (), '')):
            with self.subTest(name=name, resolved=resolved):
                folder = self.root / (resolved or 'real')
                if resolved:
                    (self.root / 'real').rename(folder)
                link = self.root / name
                link.symlink_to(folder / 'repo')
                shown = os.path.realpath(link) if resolved else link
                try:
                    result = subprocess.run(['bash', 'scripts/release.sh', '1.1.0', *args], cwd=link,
                                            env={**self.env, 'PWD': str(link)}, stdin=subprocess.DEVNULL,
                                            capture_output=True, text=True, encoding='utf-8', errors='replace',
                                            preexec_fn=default_signals)
                finally:
                    link.unlink()
                    if resolved:
                        folder.rename(self.root / 'real')
                if char == '':
                    self.assertNotIn('the path of this checkout', result.stderr)
                    self.assert_refused(result, 'origin must be the GitHub repository amanthanvi/kycle')
                elif char is None:
                    # Under LC_ALL=C bash names the first byte of the character, which is not UTF-8 alone.
                    prefix, suffix = self.PATH_REFUSAL.format(link, '\0', what='this checkout', move='the checkout').split('\0')
                    self.assert_refused(result, prefix)
                    self.assertIn(suffix, result.stderr)
                else:
                    self.assert_refused(result, self.PATH_REFUSAL.format(shown, char, what='this checkout', move='the checkout'))

    def test_release_folder_path_the_checks_cannot_follow(self):
        # build/release a link to a folder whose path holds a character Xcode escapes: the export and DerivedData would
        # be made there, and the log would name them escaped. Refused before anything is built or exported.
        self.commit_sources()
        self.record_builds()
        release = self.repo / 'build/release'
        # The second target's name ends in a newline, which a command substitution would drop from the resolved path.
        for name, char in (('rel=cache', '='), ('release-output\n', '\n')):
            with self.subTest(name=name):
                target = self.repo / 'build' / name
                release.rename(target)
                release.symlink_to(target)
                try:
                    result = self.release()
                    self.assert_refused(result, self.PATH_REFUSAL.format(os.path.realpath(target), char, what='build/release',
                                                                         move='the folder behind build/release'))
                    self.assertFalse((self.root / 'build-folder').exists())
                    self.assertEqual(sorted(p.name for p in target.iterdir()), [TAG])
                finally:
                    release.unlink()
                    target.rename(release)

    def test_origin_is_another_repository(self):
        self.git('remote', 'set-url', 'origin', 'https://github.com/someone/kycle')
        self.assert_refused(self.release(), 'origin must be the GitHub repository amanthanvi/kycle')

    def test_origin_rewritten_to_another_repository(self):
        self.git('config', 'url.https://github.com/someone/.insteadOf', 'https://github.com/amanthanvi/')
        self.assert_refused(self.release(), 'origin must be the GitHub repository amanthanvi/kycle')

    def test_malformed_version(self):
        for version in ('1.1', '01.1.0', 'v1.1.0', '1.1.0.1', '1.1.0-rc1', '1X1Y0', '1.1234567890.0'):
            with self.subTest(version=version):
                self.assert_refused(self.release(version=version), 'version must look like 1.0.0')
        self.assert_refused(self.release(version='0.9.0'), 'version must be 1.0.0 or above')

    def test_dirty_tree(self):
        (self.repo / 'untracked').touch()
        self.assert_refused(self.release(), 'the working tree has uncommitted or untracked changes, which the release would '
                            f'leave out: it is built from commit {self.commit} alone. Commit or remove them first (git status)')

    def test_untracked_file_hidden_by_git_config(self):
        self.git('config', 'status.showUntrackedFiles', 'no')
        (self.repo / 'untracked').touch()
        self.assert_refused(self.release(), 'working tree has uncommitted or untracked changes')

    def test_commit_put_on_origin_main_by_a_replace_ref(self):
        # git replace can give origin's main a parent it doesn't have, so that any commit reads as on it.
        self.git('checkout', '--quiet', '-b', 'other')
        self.git('commit', '--quiet', '--allow-empty', '-m', 'On origin')
        origin_main = self.git('rev-parse', 'HEAD').stdout.strip()
        self.git('checkout', '--quiet', 'main')
        self.git('commit', '--quiet', '--allow-empty', '-m', 'Not on origin')
        head = self.git('rev-parse', 'HEAD').stdout.strip()
        self.refs.write_text(f'{origin_main}\trefs/heads/main\n', encoding='utf-8')
        replacement = self.git('commit-tree', f'{origin_main}^{{tree}}', '-p', head, '-m', 'On origin').stdout.strip()
        self.git('replace', origin_main, replacement)
        replaced = subprocess.run(['git', 'merge-base', '--is-ancestor', head, origin_main], cwd=self.repo, env=self.env,
                                  capture_output=True)
        self.assertEqual(replaced.returncode, 0)
        self.assert_refused(self.release(), f'commit {head} is not on origin/main')

    def test_commit_grafted_onto_origin_main(self):
        # .git/info/grafts can give origin's main a parent it doesn't have, so that any commit reads as on it.
        self.git('checkout', '--quiet', '-b', 'other')
        self.git('commit', '--quiet', '--allow-empty', '-m', 'On origin')
        origin_main = self.git('rev-parse', 'HEAD').stdout.strip()
        self.git('checkout', '--quiet', 'main')
        self.git('commit', '--quiet', '--allow-empty', '-m', 'Not on origin')
        head = self.git('rev-parse', 'HEAD').stdout.strip()
        self.refs.write_text(f'{origin_main}\trefs/heads/main\n', encoding='utf-8')
        (self.repo / '.git/info/grafts').write_text(f'{origin_main} {head}\n', encoding='utf-8')
        grafted = subprocess.run(['git', 'merge-base', '--is-ancestor', head, origin_main], cwd=self.repo, env=self.env,
                                 capture_output=True)
        self.assertEqual(grafted.returncode, 0)
        result = self.release()
        self.assert_refused(result, f'commit {head} is not on origin/main')
        # Without git's deprecation hint about grafts, which /dev/null as the graft file prints on every walk.
        self.assertNotIn('hint:', result.stderr)

    def test_versions_that_differ_only_in_the_patch(self):
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.write(f'{OTHER_COMMIT}\trefs/tags/v1.1.1\n')
        self.assert_refused(self.release(version='1.1.0'), 'version must be above the latest release tag v1.1.1')
        self.assert_refused(self.release(version='1.1.2'), 'sign_update is missing or not executable')

    def commit_sources(self):
        """Commits, ready to build, a source whose attributes name a filter, an executable script, a link, files with
        export attributes, paths that git hash-object --stdin-paths would misread, and a project folder."""
        self.prepare_build()
        files = {'src/App.swift': 'let edited = 0\n', 'scripts/helper.sh': '#!/bin/sh\n', 'notes/subst.txt': '$Format:%H$\n',
                 'notes/ignored.txt': 'kept\n', 'notes/line\nbreak.txt': 'original\n', 'notes/carriage\r': 'original\n',
                 '.gitattributes': '*.swift filter=hiding\nnotes/subst.txt export-subst\nnotes/ignored.txt export-ignore\n',
                 'alt-tab-macos.xcodeproj/project.pbxproj': '// !$*UTF8*$!\n',
                 'alt-tab-macos.xcodeproj/project.xcworkspace/contents.xcworkspacedata': '<Workspace/>\n'}
        for name, text in files.items():
            path = self.repo / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding='utf-8')
            # Well before the index's modification time, so git doesn't take the file as racy.
            os.utime(path, (1_700_000_000, 1_700_000_000))
        (self.repo / 'scripts/helper.sh').chmod(0o755)
        (self.repo / 'resources').mkdir()
        (self.repo / 'resources/current').symlink_to('v1')
        self.git('add', '--all')
        self.git('commit', '--quiet', '-m', 'Sources')
        self.commit = self.git('rev-parse', 'HEAD').stdout.strip()
        self.refs.write_text(f'{self.commit}\trefs/heads/main\n', encoding='utf-8')

    def record_builds(self, during_build=None):
        """An xcodebuild that keeps a copy of the folder it builds in, as $FIXTURE/seen, runs the shell commands
        during_build there, and leaves an app with no Info.plist: a run that gets past the checks of the export after
        the build stops at the version check."""
        if during_build is not None:
            (self.root / 'during-build').write_text(during_build, encoding='utf-8')
        self.write_tool('xcodebuild', r'''
pwd -P > "$FIXTURE/build-folder"
rm -rf "$FIXTURE/seen"
cp -R . "$FIXTURE/seen"
[ ! -f "$FIXTURE/during-build" ] || bash -e "$FIXTURE/during-build"
while [ "$1" != -derivedDataPath ]; do shift; done
mkdir -p "$2/Build/Products/Release/Kycle.app"
''')

    def assert_built_from_the_commit(self, result, extra=()):
        """The run got past the checks of the export after the build, and the build saw commit self.commit: its paths,
        and only those and extra, each the same kind of thing, with the same bytes, link target and executable bit."""
        self.assertIn("==> Checking the app's version and code signatures", result.stdout, result.stderr)
        seen = self.root / 'seen'
        listing = subprocess.run(['git', 'ls-tree', '-r', '-t', '-z', '--full-tree', self.commit], cwd=self.repo,
                                 env=self.env, check=True, capture_output=True).stdout
        expected = set()
        for entry in listing.split(b'\0')[:-1]:
            meta, name = entry.split(b'\t', 1)
            mode, kind, oid = meta.split()
            name = os.fsdecode(name)
            expected.add(name)
            path = seen / name
            if kind == b'tree':
                self.assertTrue(path.is_dir() and not path.is_symlink(), name)
                continue
            blob = subprocess.run(['git', 'cat-file', 'blob', oid.decode()], cwd=self.repo, env=self.env, check=True,
                                  capture_output=True).stdout
            if mode == b'120000':
                self.assertEqual(os.readlink(path), os.fsdecode(blob), name)
            else:
                self.assertFalse(path.is_symlink(), name)
                self.assertEqual(path.read_bytes(), blob, name)
                self.assertEqual(bool(path.stat().st_mode & 0o100), mode == b'100755', name)
        found = set()
        for folder, folders, files in os.walk(seen):
            found.update(os.path.relpath(os.path.join(folder, name), seen) for name in folders + files)
        self.assertEqual(found, expected | set(extra))

    def assert_export_changed(self, result, shown):
        self.assert_refused(result, f'the export of commit {self.commit} differs from it: {shown} (1 in all). It is compared '
                            'byte for byte, with each file\'s kind and executable bit. Something changed the export during '
                            'the build, and the build may have read the change')

    def test_built_from_an_export_of_the_commit(self):
        # Files with export-ignore and export-subst included as they are, and config/local.xcconfig, which may
        # choose who signs the release, copied in.
        self.commit_sources()
        (self.repo / 'config/local.xcconfig').write_text('CODE_SIGN_IDENTITY = Developer ID Application\n', encoding='utf-8')
        self.record_builds()
        result = self.release()
        self.assert_built_from_the_commit(result, extra=['config/local.xcconfig'])
        self.assertEqual((self.root / 'seen/config/local.xcconfig').read_text(encoding='utf-8'),
                         'CODE_SIGN_IDENTITY = Developer ID Application\n')
        folder = Path((self.root / 'build-folder').read_text(encoding='utf-8').strip())
        self.assertEqual(folder.name, 'export')
        self.assertEqual(folder.parent.parent, (self.repo / 'build/release').resolve())
        self.assertFalse(folder.exists())

    def test_export_is_the_commit_whatever_a_filter_does(self):
        # A clean filter that answers with the committed copy hides an edit from git status; the smudge filter would
        # change what git checks out in this repository. Named by the tracked .gitattributes or by .git/info/attributes.
        self.commit_sources()
        self.git('config', 'filter.hiding.clean', 'git show HEAD:%f')
        self.git('config', 'filter.hiding.smudge', 'sed s/edited/smudged/')
        self.record_builds()
        for where in ('.gitattributes', '.git/info/attributes'):
            with self.subTest(where=where):
                if where == '.git/info/attributes':
                    (self.repo / where).write_text('src/App.swift filter=hiding\n', encoding='utf-8')
                source = self.repo / 'src/App.swift'
                source.write_text('let edited = 1\n', encoding='utf-8')
                self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
                self.assert_built_from_the_commit(self.release())
                source.write_text('let edited = 0\n', encoding='utf-8')

    def test_export_is_the_commit_whatever_its_attributes_say(self):
        # Attributes in the commit itself, which reach the export's repository: each would have git check out other
        # bytes than the commit's.
        self.commit_sources()
        with (self.repo / '.gitattributes').open('a', encoding='utf-8') as attributes:
            attributes.write('notes/crlf.txt text eol=crlf\nnotes/ident.txt ident\nnotes/utf16.txt working-tree-encoding=UTF-16\n')
        (self.repo / 'notes/crlf.txt').write_bytes(b'line\r\n')
        (self.repo / 'notes/ident.txt').write_bytes(b'$Id$\n')
        (self.repo / 'notes/utf16.txt').write_bytes('text\n'.encode('utf-16'))
        self.git('add', '--all')
        self.git('commit', '--quiet', '-m', 'Attributes')
        self.commit = self.git('rev-parse', 'HEAD').stdout.strip()
        self.refs.write_text(f'{self.commit}\trefs/heads/main\n', encoding='utf-8')
        for name, blob in (('crlf.txt', b'line\n'), ('ident.txt', b'$Id$\n'), ('utf16.txt', b'text\n')):
            self.assertEqual(self.git('cat-file', 'blob', f'HEAD:notes/{name}').stdout.encode(), blob)
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.record_builds()
        self.assert_built_from_the_commit(self.release())

    def test_export_is_the_commit_whatever_line_ending_settings_say(self):
        self.commit_sources()
        self.git('config', 'core.autocrlf', 'true')
        (self.repo / 'src/App.swift').write_bytes(b'let edited = 0\r\n')
        self.git('add', 'src/App.swift')
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.record_builds()
        self.assert_built_from_the_commit(self.release())

    def test_export_keeps_the_executable_bit_git_ignores(self):
        self.commit_sources()
        self.git('config', 'core.fileMode', 'false')
        (self.repo / 'scripts/helper.sh').chmod(0o644)
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.record_builds()
        self.assert_built_from_the_commit(self.release())

    def test_export_keeps_a_link_git_ignores(self):
        # core.symlinks=false: git takes a file holding a link's target for the link.
        self.commit_sources()
        self.git('config', 'core.symlinks', 'false')
        link = self.repo / 'resources/current'
        link.unlink()
        link.write_text('v1', encoding='utf-8')
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.record_builds()
        self.assert_built_from_the_commit(self.release())

    def test_export_is_the_commit_when_git_looks_at_another_work_tree(self):
        # core.worktree: git status reads a clean copy elsewhere, while this folder holds an edit.
        self.commit_sources()
        elsewhere = self.root / 'elsewhere'
        elsewhere.mkdir()
        self.git(f'--work-tree={elsewhere}', 'checkout-index', '--all')
        self.git('config', 'core.worktree', str(elsewhere))
        (self.repo / 'src/App.swift').write_text('let edited = 1\n', encoding='utf-8')
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.record_builds()
        self.assert_built_from_the_commit(self.release())

    def test_export_is_the_commit_when_a_folder_is_renamed_in_case(self):
        self.commit_sources()
        probe = self.root / 'Case-Probe'
        probe.touch()
        if not (self.root / 'case-probe').exists():
            self.skipTest('this volume tells names apart by case')
        (self.repo / 'vendor').rename(self.repo / 'vendor-renaming')
        (self.repo / 'vendor-renaming').rename(self.repo / 'Vendor')
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.record_builds()
        self.assert_built_from_the_commit(self.release())
        self.assertIn('vendor', os.listdir(self.root / 'seen'))

    def test_ignored_files_are_not_built(self):
        # The build reads whatever some folders hold: these were refused by name while it read the checkout.
        self.commit_sources()
        (self.repo / '.git/info/exclude').write_text('/config/local.xcconfig\nExtra.*\n', encoding='utf-8')
        for name in ('vendor/Sparkle/Sources/Sparkle/Extra.m', 'Extra.h', 'src/Extra.h'):
            (self.repo / name).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / name).write_text('#define EXTRA 1\n', encoding='utf-8')
        self.record_builds()
        self.assert_built_from_the_commit(self.release())

    def forge_cache_tree(self):
        """Gives the index's cache-tree the oids of the commit's trees, so that git status takes what is staged for
        the commit. Index version 2, SHA-1."""
        trees = {'': self.git('rev-parse', 'HEAD^{tree}').stdout.strip(), 'src': self.git('rev-parse', 'HEAD:src').stdout.strip()}
        index = self.repo / '.git/index'
        data = bytearray(index.read_bytes())
        self.assertEqual((data[:4], int.from_bytes(data[4:8], 'big')), (b'DIRC', 2))
        offset = 12
        for _ in range(int.from_bytes(data[8:12], 'big')):
            offset += (data.index(b'\0', offset + 62) - offset + 8) & ~7
        while offset < len(data) - 20:
            signature, size = bytes(data[offset:offset + 4]), int.from_bytes(data[offset + 4:offset + 8], 'big')
            if signature == b'TREE':
                def walk(at, prefix):
                    name_end = data.index(b'\0', at)
                    name = data[at:name_end].decode()
                    path = f'{prefix}/{name}'.strip('/') if name else prefix
                    line_end = data.index(b'\n', name_end)
                    entries, subtrees = (int(n) for n in data[name_end + 1:line_end].split())
                    at = line_end + 1
                    if entries >= 0:
                        if path in trees:
                            data[at:at + 20] = bytes.fromhex(trees[path])
                        at += 20
                    for _ in range(subtrees):
                        at = walk(at, path)
                    return at
                walk(offset + 8, '')
            offset += 8 + size
        data[-20:] = hashlib.sha1(data[:-20]).digest()
        index.write_bytes(data)

    def test_staged_file_hidden_by_a_forged_cache_tree(self):
        # git status takes the index for the commit, so the courtesy check lets the run go on; nothing depends on it,
        # since the build reads the export, which doesn't have the staged file.
        self.commit_sources()
        (self.repo / 'src/Extra.h').write_text('#define EXTRA 1\n', encoding='utf-8')
        self.git('add', 'src/Extra.h')
        self.git('write-tree')
        self.forge_cache_tree()
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.record_builds()
        self.assert_built_from_the_commit(self.release())

    def test_export_changed_during_the_build(self):
        self.commit_sources()
        for during_build, shown in (
                ("printf 'let edited = 1\\n' > src/App.swift", 'src/App.swift (content)'),
                ('chmod -x scripts/helper.sh', 'scripts/helper.sh (mode 100644, not 100755)'),
                ('chmod +x src/App.swift', 'src/App.swift (mode 100755, not 100644)'),
                ('cp src/App.swift ../copy.swift && rm src/App.swift && ln -s ../../copy.swift src/App.swift',
                 'src/App.swift (a symbolic link, not a file)'),
                ('rm src/App.swift', 'src/App.swift (missing, not a file)'),
                ('rm src/App.swift && mkdir src/App.swift', 'src/App.swift (a folder, not a file)'),
                ('ln -sfh v2 resources/current', 'resources/current (target)'),
                ("rm resources/current && printf v1 > resources/current", 'resources/current (a file, not a symbolic link)'),
                ('mv resources ../resources-copy && ln -s ../resources-copy resources',
                 'resources (a symbolic link, not a folder)'),
                ("mv resources ../resources-copy && printf x > resources", 'resources (a file, not a folder)'),
                ("printf 'replaced\\n' > \"$(printf 'notes/line\\nbreak.txt')\"", '"notes/line\\nbreak.txt" (content)'),
                ("printf 'replaced\\n' > \"$(printf 'notes/carriage\\r')\"", '"notes/carriage?" (content)')):
            with self.subTest(shown=shown):
                self.record_builds(during_build)
                result = self.release()
                if shown.startswith('resources (a file'):
                    # The link inside the folder is gone too.
                    self.assert_refused(result, f'the export of commit {self.commit} differs from it: resources (a file, '
                                        'not a folder) resources/current (missing, not a symbolic link) (2 in all)')
                else:
                    self.assert_export_changed(result, shown)

    def test_export_changed_where_git_would_convert_line_endings(self):
        # With core.autocrlf=true here, git hash-object would read CRLF as LF unless told not to filter.
        self.commit_sources()
        self.git('config', 'core.autocrlf', 'true')
        for during_build, shown in (("printf 'let edited = 0\\r\\n' > src/App.swift", 'src/App.swift'),
                                    ("printf 'original\\r\\n' > \"$(printf 'notes/line\\nbreak.txt')\"",
                                     '"notes/line\\nbreak.txt"')):
            with self.subTest(shown=shown):
                self.record_builds(during_build)
                self.assert_export_changed(self.release(), f'{shown} (content)')

    def test_paths_added_to_the_export_during_the_build(self):
        self.commit_sources()
        for during_build, shown in (('printf x > src/Extra.swift', 'src/Extra.swift'), ('mkdir src/Extra', 'src/Extra'),
                                    ("printf x > \"$(printf 'src/new\\nline.h')\"", '"src/new\\nline.h"')):
            with self.subTest(shown=shown):
                self.record_builds(during_build)
                self.assert_refused(self.release(), f'the export of commit {self.commit} holds paths that the commit '
                                    f"doesn't: {shown} (1 in all). Something changed the export during the build, and "
                                    'the build may have read the change')

    def test_what_xcode_writes_into_the_project_folder_is_allowed(self):
        # The empty folders xcodebuild's package handling leaves in a project, as the dry run found them, and
        # config/local.xcconfig: only as they are, and nothing in them.
        self.commit_sources()
        (self.repo / 'vendor/ShortcutRecorder').mkdir()
        (self.repo / 'vendor/ShortcutRecorder/Package.swift').write_text('// package\n', encoding='utf-8')
        self.git('add', 'vendor/ShortcutRecorder')
        self.git('commit', '--quiet', '-m', 'Package')
        self.commit = self.git('rev-parse', 'HEAD').stdout.strip()
        self.refs.write_text(f'{self.commit}\trefs/heads/main\n', encoding='utf-8')
        (self.repo / 'config/local.xcconfig').write_text('DEVELOPMENT_TEAM = TEAMID\n', encoding='utf-8')
        folders = ['alt-tab-macos.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/configuration', 'vendor/Sparkle/.swiftpm/xcode',
                   'vendor/ShortcutRecorder/.swiftpm/xcode']
        self.record_builds('mkdir -p ' + ' '.join(folders) + '\n')
        # Written after the build's copy was taken: that the run gets past the check after the build shows them allowed.
        self.assert_built_from_the_commit(self.release(), extra=['config/local.xcconfig'])
        for during_build, shown in (
                ('mkdir -p vendor/Sparkle/.swiftpm/xcode && printf x > vendor/Sparkle/.swiftpm/xcode/Extra.swift',
                 'vendor/Sparkle/.swiftpm/xcode/Extra.swift'),
                ('mkdir -p vendor/Sparkle && printf x > vendor/Sparkle/.swiftpm', 'vendor/Sparkle/.swiftpm'),
                ('mkdir -p alt-tab-macos.xcodeproj/xcuserdata', 'alt-tab-macos.xcodeproj/xcuserdata'),
                ('mkdir config/local.xcconfig', 'config/local.xcconfig'),
                # Allowed only when the run copied it in, which it didn't here.
                ('printf "OTHER_SWIFT_FLAGS = -DEXTRA\\n" > config/local.xcconfig', 'config/local.xcconfig')):
            with self.subTest(during_build=during_build):
                (self.repo / 'config/local.xcconfig').unlink(missing_ok=True)
                self.record_builds(during_build)
                self.assert_refused(self.release(), f'the export of commit {self.commit} holds paths that the commit '
                                    f"doesn't: {shown} (1 in all)")

    def test_settings_check_reads_the_exports_copy(self):
        # A cp that adds a third setting to the copy it writes into the export: the check must read that copy, which
        # is what the build reads, not the checkout's file.
        self.commit_sources()
        (self.repo / 'config/local.xcconfig').write_text('DEVELOPMENT_TEAM = TEAMID\n', encoding='utf-8')
        self.write_tool('cp', r'''
/bin/cp "$@"
case "${@: -1}" in */export/config/local.xcconfig) printf 'OTHER_SWIFT_FLAGS = -DEXTRA\n' >> "${@: -1}" ;; esac
''')
        self.record_builds()
        self.assert_refused(self.release(), 'config/local.xcconfig sets more than CODE_SIGN_IDENTITY and DEVELOPMENT_TEAM '
                            '(OTHER_SWIFT_FLAGS)')
        self.assertFalse((self.root / 'build-folder').exists())

    def test_cdpath_does_not_move_the_run(self):
        # With CDPATH set, a relative cd goes to the first folder in it that has the name, and prints its path.
        self.commit_sources()
        decoy = self.root / 'decoy'
        (decoy / 'scripts').mkdir(parents=True)
        (decoy / '.git/objects').mkdir(parents=True)
        self.env['CDPATH'] = str(decoy)
        self.record_builds()
        result = self.release()
        self.assert_built_from_the_commit(result)
        self.assertNotIn(str(decoy), result.stdout + result.stderr)

    def test_local_settings_changed_during_the_build(self):
        # The copy in the export is checked before the build, and must still be that after it.
        self.commit_sources()
        (self.repo / 'config/local.xcconfig').write_text('DEVELOPMENT_TEAM = TEAMID\n', encoding='utf-8')
        for during_build in ('printf "OTHER_SWIFT_FLAGS = -DEXTRA\\n" >> config/local.xcconfig',
                             'printf "DEVELOPMENT_TEAM = OTHER\\n" > config/local.xcconfig', 'rm config/local.xcconfig'):
            with self.subTest(during_build=during_build):
                self.record_builds(during_build)
                result = self.release()
                self.assert_refused(result, "the export's copy of config/local.xcconfig is not as it was checked "
                                    'before the build. Something changed it during the build, and the build may have read '
                                    'the change')
                self.assertNotIn('No such file', result.stderr)
        # Allowed as a file only.
        self.record_builds('rm config/local.xcconfig && mkdir config/local.xcconfig')
        self.assert_refused(self.release(), f"the export of commit {self.commit} holds paths that the commit doesn't: "
                            'config/local.xcconfig (1 in all)')
        self.assertEqual((self.repo / 'config/local.xcconfig').read_text(encoding='utf-8'), 'DEVELOPMENT_TEAM = TEAMID\n')
        # shasum printing the hash after the build and failing: its output is not used.
        self.record_builds('touch "$FIXTURE/post-build"')
        self.write_tool('shasum', '/usr/bin/shasum "$@"\nif [ -e "$FIXTURE/post-build" ]; then exit 9; fi\n')
        self.assert_refused(self.release(), "could not hash the export's config/local.xcconfig after the build")

    def test_link_target_ending_in_a_newline(self):
        self.commit_sources()
        (self.repo / 'resources/newline').symlink_to('v1\n')
        self.git('add', 'resources/newline')
        self.git('commit', '--quiet', '-m', 'Link')
        self.commit = self.git('rev-parse', 'HEAD').stdout.strip()
        self.refs.write_text(f'{self.commit}\trefs/heads/main\n', encoding='utf-8')
        self.record_builds()
        self.assert_built_from_the_commit(self.release())

    def test_submodule_in_the_commit(self):
        self.commit_sources()
        self.git('update-index', '--add', '--cacheinfo', f'160000,{OTHER_COMMIT},vendor/Module')
        self.git('commit', '--quiet', '-m', 'Submodule')
        self.commit = self.git('rev-parse', 'HEAD').stdout.strip()
        self.refs.write_text(f'{self.commit}\trefs/heads/main\n', encoding='utf-8')
        # As git leaves a submodule that isn't set up.
        (self.repo / 'vendor/Module').mkdir()
        self.record_builds()
        self.assert_refused(self.release(), f'the export of commit {self.commit} differs from it: vendor/Module (a submodule, '
                            "which a release can't hold) (1 in all)")

    def test_built_app_holding_the_export_path(self):
        # Run from a symbolic link to the checkout, so that the checkout's path as cd gives it differs from the path
        # with links resolved. An app built in the export, below the checkout, holds either, or neither.
        self.commit_sources()
        link = self.root / 'checkout-link'
        link.symlink_to(self.repo)
        resolved = os.path.realpath(self.repo)
        for form, shown in (('"$PWD"', str(link)), ('"$(pwd -P)"', resolved), (None, None)):
            with self.subTest(form=form):
                embed = f'printf "built in %s/src/App.swift\\n" {form} > "$app/Contents/MacOS/Kycle"' if form else ':'
                self.write_tool('xcodebuild', f'''
built_in_export=$PWD
while [ "$1" != -derivedDataPath ]; do shift; done
app="$2/Build/Products/Release/Kycle.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleShortVersionString</key><string>1.1.0</string><key>CFBundleVersion</key><string>13.1.0</string>
<key>LSMinimumSystemVersion</key><string>12.0</string><key>CFBundleIdentifier</key><string>com.amanthanvi.kycle</string>
<key>KycleSourceCommit</key><string>{self.commit}</string><key>SURequireSignedFeed</key><true/>
<key>SUVerifyUpdateBeforeExtraction</key><true/><key>SUPublicEDKey</key><string>ab==</string>
</dict></plist>
PLIST
[ "$(basename "$built_in_export")" = export ]
{embed}
''')
                result = subprocess.run(['bash', 'scripts/release.sh', '1.1.0'], cwd=link, env={**self.env, 'PWD': str(link)},
                                        stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding='utf-8',
                                        preexec_fn=default_signals)
                if shown:
                    self.assert_refused(result, f'the built app contains {shown}, the path of this checkout or of the export '
                                        'the build read; look for #file or #filePath in the sources')
                else:
                    # Past both checks of the path, and the one for the home folder.
                    self.assert_refused(result, 'codesign --verify --deep --strict rejected')

    def test_built_app_holding_the_export_path_when_the_release_folder_is_a_link(self):
        # build/release a link to a folder outside the checkout: the export's resolved path starts with neither of the
        # checkout's paths.
        self.commit_sources()
        elsewhere = self.root / 'release-output'
        release = self.repo / 'build/release'
        release.rename(elsewhere)
        release.symlink_to(elsewhere)
        self.write_tool('xcodebuild', f'''
while [ "$1" != -derivedDataPath ]; do shift; done
app="$2/Build/Products/Release/Kycle.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleShortVersionString</key><string>1.1.0</string><key>CFBundleVersion</key><string>13.1.0</string>
<key>LSMinimumSystemVersion</key><string>12.0</string><key>CFBundleIdentifier</key><string>com.amanthanvi.kycle</string>
<key>KycleSourceCommit</key><string>{self.commit}</string><key>SURequireSignedFeed</key><true/>
<key>SUVerifyUpdateBeforeExtraction</key><true/><key>SUPublicEDKey</key><string>ab==</string>
</dict></plist>
PLIST
pwd -P > "$FIXTURE/export-resolved"
printf "built in %s/src/App.swift\\n" "$(pwd -P)" > "$app/Contents/MacOS/Kycle"
''')
        result = self.release()
        resolved = (self.root / 'export-resolved').read_text(encoding='utf-8').strip()
        self.assertTrue(resolved.startswith(os.path.realpath(elsewhere)), resolved)
        self.assert_refused(result, f'the built app contains {resolved}, the path of this checkout or of the export the build '
                            'read; look for #file or #filePath in the sources')

    def signed_build(self, plist_extra='<key>CFBundleExecutable</key><string>Kycle</string>', main='MACHO', dsyms=False):
        """A build of an app the fake codesign and file accept: the files holding MACHO are Mach-O files, signed by the
        app's team with timestamp and hardened runtime. Its main executable holds main; with dsyms, the build leaves
        both dSYMs, and the run goes on to packaging. Each fake tool fails as a file in $FIXTURE says:
        grep-fails names the -rqF pattern grep can't search for ("home" for the home folder's), find-fails a piece of
        find's arguments and find-fails-in the end of the folder it runs in, file-cannot-open the end of a file's path, codesign-fails a pattern for codesign's (it
        prints as usual, then fails), plutil-fails an Info.plist key (likewise), readlink-fails the end of a link's
        path, and ls-fails makes the listing of the unpacked archive fail after printing it; plutil-says gives an
        Info.plist key and the value plutil reads for it. codesign shows the files
        whose paths end as $FIXTURE/universal says as universal (x86_64 arm64), each slice read with -a;
        slice-without-runtime names a slice signed without the hardened runtime, slice-authority a slice and the
        certificate it is signed with, and executable-shown what codesign shows as the file's path (Executable=). With
        unpacked-link-newline, the
        unpacked app's Frameworks/Current link points to "Helper" and a newline."""
        self.commit_sources()
        self.write_tool('xcodebuild', f"""
while [ "$1" != -derivedDataPath ]; do shift; done
products="$2/Build/Products/Release"
app="$products/Kycle.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleShortVersionString</key><string>1.1.0</string><key>CFBundleVersion</key><string>13.1.0</string>
<key>LSMinimumSystemVersion</key><string>12.0</string><key>CFBundleIdentifier</key><string>com.amanthanvi.kycle</string>
<key>KycleSourceCommit</key><string>{self.commit}</string><key>SURequireSignedFeed</key><true/>
<key>SUVerifyUpdateBeforeExtraction</key><true/><key>SUPublicEDKey</key><string>ab==</string>{plist_extra}
</dict></plist>
PLIST
echo {main} > "$app/Contents/MacOS/Kycle"
echo MACHO > "$app/Contents/Frameworks/Helper"
echo notes > "$app/Contents/Resources/notes.txt"
ln -s Helper "$app/Contents/Frameworks/Current"
{'mkdir "$products/Kycle.app.dSYM" "$products/Sparkle.framework.dSYM"' if dsyms else ':'}
""")
        self.write_tool('codesign', r"""
fail=no
[ ! -f "$FIXTURE/codesign-fails" ] || [[ "$*" != $(cat "$FIXTURE/codesign-fails") ]] || fail=yes
arch=""
if [ "$#" -gt 2 ] && [ "$2" = -a ]; then arch="$3"; set -- "$1" "${@:4}"; fi
for file; do :; done
format='Mach-O thin (arm64)'
if [ -n "$arch" ]; then format="Mach-O thin ($arch)"
elif [ -f "$FIXTURE/universal" ] && [[ "$file" == *"$(cat "$FIXTURE/universal")" ]]; then format='Mach-O universal (x86_64 arm64)'; fi
flags='flags=0x10000(runtime)'
if [ -f "$FIXTURE/slice-without-runtime" ] && [ "$arch" = "$(cat "$FIXTURE/slice-without-runtime")" ]; then flags='flags=0x0(none)'; fi
authority='Developer ID Application'
if [ -f "$FIXTURE/slice-authority" ] && [ "$arch" = "$(cut -d ' ' -f 1 "$FIXTURE/slice-authority")" ]; then
    authority="$(cut -d ' ' -f 2- "$FIXTURE/slice-authority")"
fi
shown="$file"
[ ! -f "$FIXTURE/executable-shown" ] || shown="$(cat "$FIXTURE/executable-shown")"
case "$1" in
    --verify) ;;
    -dvv) printf 'Executable=%s\nIdentifier=com.example\nFormat=%s\nCodeDirectory v=20500 size=512 %s hashes=10+7 location=embedded\n' \
              "$shown" "$format" "$flags" >&2
          printf 'Authority=%s: Test (TEAM123456)\nAuthority=Apple Root CA\nTimestamp=Dec 3, 2026\nTeamIdentifier=TEAM123456\n' \
              "$authority" >&2 ;;
    -d) printf '<plist version="1.0"><dict/></plist>\n' ;;
    *) exit 1 ;;
esac
[ "$fail" = no ]
""")
        self.write_tool('plutil', r"""
if [ -f "$FIXTURE/plutil-fails" ] && [ "$1 $2" = "-extract $(cat "$FIXTURE/plutil-fails")" ]; then /usr/bin/plutil "$@"; exit 1; fi
if [ -f "$FIXTURE/plutil-says" ] && [ "$1 $2" = "-extract $(cut -d ' ' -f 1 "$FIXTURE/plutil-says")" ]; then
    cut -d ' ' -f 2- "$FIXTURE/plutil-says"; exit 0
fi
exec /usr/bin/plutil "$@"
""")
        self.write_tool('readlink', r"""
if [ -f "$FIXTURE/readlink-fails" ]; then
    for arg; do [[ "$arg" != *"$(cat "$FIXTURE/readlink-fails")" ]] || { echo 'readlink: fixture failure' >&2; exit 1; }; done
fi
exec /usr/bin/readlink "$@"
""")
        self.write_tool('tar', r"""
/usr/bin/tar "$@"
if [ "$1" = -x ] && [ -f "$FIXTURE/unpacked-link-newline" ]; then ln -sfn $'Helper\n' "$5/Kycle.app/Contents/Frameworks/Current"; fi
""")
        self.write_tool('ls', r"""
if [ -f "$FIXTURE/ls-fails" ] && [[ "$*" == */unpacked ]]; then /bin/ls "$@"; exit 1; fi
exec /bin/ls "$@"
""")
        self.write_tool('file', r"""
[ "$1 $2" = "-b -E" ] || { echo "unexpected file $*" >&2; exit 1; }
if [ -f "$FIXTURE/file-cannot-open" ] && [[ "$3" == *"$(cat "$FIXTURE/file-cannot-open")" ]]; then
    echo 'cannot open: Permission denied'
elif /usr/bin/grep -q MACHO "$3"; then
    echo 'Mach-O 64-bit executable arm64'
else
    echo data
fi
""")
        self.write_tool('grep', r"""
if [ "$1" = -rqF ] && [ -f "$FIXTURE/grep-fails" ]; then
    pattern="$(cat "$FIXTURE/grep-fails")"
    if [ "$3" = "$pattern" ] || { [ "$pattern" = home ] && [ "$3" = "$HOME/" ]; }; then echo 'grep: fixture failure' >&2; exit 2; fi
fi
exec /usr/bin/grep "$@"
""")
        self.write_tool('find', r"""
if [ -f "$FIXTURE/find-fails" ] && [[ " $* " == *"$(cat "$FIXTURE/find-fails")"* ]]; then echo 'find: fixture failure' >&2; exit 1; fi
if [ -f "$FIXTURE/find-fails-in" ] && [[ "$PWD" == *"$(cat "$FIXTURE/find-fails-in")" ]]; then echo 'find: fixture failure' >&2; exit 1; fi
exec /usr/bin/find "$@"
""")
        self.write_tool('spctl', 'exit 3\n')

    @in_parts(8)
    def test_scans_of_the_built_app_that_fail(self, share):
        # {real} is the checkout's resolved path, {app} the built app's; both change with each setUp.
        app = '{real}/build/release/DerivedData/Build/Products/Release/Kycle.app'
        for case, kwargs, fixture, reason in share((
                ('none', {}, None, 'the build left no Kycle.app.dSYM'),
                ('grep at the checkout', {}, ('grep-fails', '{real}'),
                 f'could not search {app} for {{real}} (grep exited with 2)'),
                ('grep at the home folder', {}, ('grep-fails', 'home'),
                 f'could not search {app} for the path of your home folder (grep exited with 2)'),
                ('find', {}, ('find-fails', 'Kycle.app -type f -print0'), f'could not list the files in {app}'),
                ('file', {}, ('file-cannot-open', '/notes.txt'), 'could not tell whether Contents/Resources/notes.txt is a Mach-O file'),
                ('main executable', {'main': 'script'}, None,
                 "the app's main executable, Contents/MacOS/Kycle, is not among the 1 Mach-O files checked"),
                ('executable named elsewhere', {'plist_extra': '<key>CFBundleExecutable</key><string>Other</string>'}, None,
                 "the app's main executable, Contents/MacOS/Other, is not among the 2 Mach-O files checked"),
                ('no executable named', {'plist_extra': ''}, None, "the app's Info.plist has no CFBundleExecutable"),
                # codesign failing after printing what a check looks for.
                ('signature', {}, ('codesign-fails', '-dvv */Kycle.app'), 'could not read the signature of Kycle.app'),
                ('signature of a file', {}, ('codesign-fails', '-dvv */Helper'), 'Contents/Frameworks/Helper is not signed'),
                ('entitlements', {}, ('codesign-fails', '-d --entitlements*'), 'could not read the entitlements of Contents/'),
                # Each slice of a universal binary.
                ('slice', {}, (('universal', '/Helper'), ('slice-without-runtime', 'x86_64')),
                 'Contents/Frameworks/Helper (x86_64) lacks the hardened runtime'),
                # The runtime flag from the CodeDirectory line, not from the path codesign shows.
                ('runtime in the path', {}, (('universal', '/Helper'), ('slice-without-runtime', 'x86_64'),
                                             ('executable-shown', '/fixture/flags=0x10000(runtime)/Helper')),
                 'Contents/Frameworks/Helper (x86_64) lacks the hardened runtime'),
                ('certificate of a slice', {}, (('universal', '/Helper'), ('slice-authority', 'x86_64 Apple Development')),
                 "Contents/Frameworks/Helper (x86_64) is not signed with a 'Developer ID Application' certificate"),
                ('signature of a slice', {}, (('universal', '/Helper'), ('codesign-fails', '-dvv -a arm64 *')),
                 'Contents/Frameworks/Helper (arm64) is not signed'),
                ('entitlements of a slice', {}, (('universal', '/Helper'), ('codesign-fails', '-d -a arm64 --entitlements*')),
                 'could not read the entitlements of Contents/Frameworks/Helper (arm64)'),
                ('Info.plist', {}, ('plutil-fails', 'CFBundleShortVersionString'),
                 "could not read CFBundleShortVersionString from the app's Info.plist"),
                ('version', {}, ('plutil-says', 'CFBundleShortVersionString 9.9.9'),
                 "CFBundleShortVersionString is '9.9.9', expected 1.1.0"),
                ('signed feed', {}, ('plutil-says', 'SURequireSignedFeed false'), 'Sparkle must require a signed feed'),
                # A message given for the key names the value read, whatever it holds.
                ('bundle identifier', {}, ('plutil-says', 'CFBundleIdentifier com.example.%s&/'),
                 "CFBundleIdentifier is 'com.example.%s&/', expected com.amanthanvi.kycle; remove the override from "
                 'config/local.xcconfig'),
                ('hashes', {'dsyms': True}, ('find-fails', '-type f -exec shasum'), f'could not list the files, links and modes of {app}'),
                ('links', {'dsyms': True}, ('find-fails', '-type l -exec'), f'could not list the files, links and modes of {app}'),
                ('digest of the unpacked app', {'dsyms': True}, ('find-fails-in', '/unpacked/Kycle.app'),
                 'could not list the files, links and modes of the unpacked Kycle-1.1.0.tar.xz'),
                ('link target', {'dsyms': True}, ('readlink-fails', '/Frameworks/Current'),
                 f'could not list the files, links and modes of {app}'),
                ('link target with a newline', {'dsyms': True}, ('unpacked-link-newline', ''),
                 'the unpacked Kycle-1.1.0.tar.xz differs from the built app'),
                ('unpacked listing', {'dsyms': True}, ('ls-fails', ''), 'could not list what Kycle-1.1.0.tar.xz unpacks to'),
                ('stray', {'dsyms': True}, ('find-fails', '-name ._*'), 'could not search the unpacked Kycle-1.1.0.tar.xz'),
                # Nothing fails before the fixture's sign_update.
                ('packaged', {'dsyms': True}, None, 'sign_update failed with the configured Sparkle key'))):
            with self.subTest(case=case):
                self.setUp()
                real = os.path.realpath(self.repo)
                self.signed_build(**kwargs)
                for name, content in (fixture if fixture and isinstance(fixture[0], tuple) else [fixture] if fixture else []):
                    (self.root / name).write_text(content.format(real=real), encoding='utf-8')
                result = self.release()
                self.assert_refused(result, reason.format(real=real))
                if case == 'none':
                    self.assertIn("codesign --verify --deep --strict: OK; 2 Mach-O files signed by the app's team", result.stdout)
                if case == 'packaged':
                    # A record for each file's hash, each link's target, and each entry's mode: 4 + 1 + 10.
                    self.assertIn('Unpacked Kycle-1.1.0.tar.xz is identical to the built app (15 records: file hashes, link '
                                  'targets and modes)', result.stdout)

    def test_info_plist_key_read_once(self):
        # plutil failing on its first read of CFBundleIdentifier and giving another value after: the run stops at the
        # failed read, with plutil's error shown once.
        self.signed_build()
        self.write_tool('plutil', r'''
case "$*" in *CFBundleIdentifier*)
    echo >> "$FIXTURE/plutil-calls"
    if [ "$(wc -l < "$FIXTURE/plutil-calls")" -eq 1 ]; then echo 'plutil: fixture failure' >&2; exit 1; fi
    echo com.example.other; exit 0 ;;
esac
exec /usr/bin/plutil "$@"
''')
        result = self.release()
        self.assert_refused(result, "could not read CFBundleIdentifier from the app's Info.plist")
        self.assertEqual(result.stderr.count('plutil: fixture failure'), 1)

    LOG_REFUSAL = ('the build log names paths in this checkout other than the export and DerivedData, which the build '
                   'should not have read or searched: {} (1 in all). Look for a reference in the project or the xcconfigs '
                   'that climbs out of the project folder, or for a PATH entry inside the checkout (from direnv or a '
                   'virtual environment, say): xcodebuild runs each script phase with PATH, and the Sparkle helpers phase '
                   'runs rsync, codesign and plutil through it')

    @in_parts(8)
    def test_build_log_naming_paths_in_the_checkout(self, share):
        # Run from a link to the checkout whose name holds a space, so that the checkout's path as cd gives it, with
        # links resolved, and with spaces escaped as Xcode writes some paths, all differ. The fake build runs in the
        # export, four folders below the checkout.
        self.commit_sources()
        link = self.root / 'checkout link'
        link.symlink_to(self.repo)
        real = os.path.realpath(self.repo)
        escaped = str(link).replace(' ', '\\ ')
        up = '$(cd ../../../.. && pwd{})'
        plain, physical, escape = up.format(''), up.format(' -P'), up.format(" | sed 's/ /\\\\ /g'")
        export_escaped = "$(pwd | sed 's/ /\\\\ /g')"
        for written, shown in share((
                # After paths in the export, on the same line, as in the dry run's log.
                (f'$(pwd)/src/App.swift $(pwd -P)/src/App.swift {plain}/System/Library/PrivateFrameworks/SkyLight.framework',
                 f'{link}/System/Library/PrivateFrameworks/SkyLight.framework'),
                (physical + '/System', f'{real}/System'),
                (escape + '/vendor/Other.swift', escaped + '/vendor/Other.swift'),
                # The checkout itself, as a flag gives it and as a PATH entry.
                (f'-I{plain}', str(link)),
                (f'export PATH\\\\=/usr/bin:{physical}/.venv/bin:/bin', f'{real}/.venv/bin'),
                (f'export PATH\\\\=/usr/bin:{physical}:/bin', real),
                # Folders whose names only start with the release folder's, the export's or DerivedData's.
                (plain + '/build/release2/x', f'{link}/build/release2/x'),
                (plain + '/build/release+1/x', f'{link}/build/release+1/x'),
                (escape + '/build/release\\ 2/x', escaped + '/build/release\\ 2/x'),
                (plain + '/build/release/DerivedData+1/x', f'{link}/build/release/DerivedData+1/x'),
                ('$(pwd -P)2/x', lambda: self.build_folder() + '2/x'),
                # Paths that climb back out of the release folder, DerivedData or the export.
                (plain + '/build/release/../../src/a.swift', f'{link}/build/release/../../src/a.swift'),
                (plain + '/build/release/DerivedData/../../../src/a.swift',
                 f'{link}/build/release/DerivedData/../../../src/a.swift'),
                # A ".." segment that ends where a diagnostic goes on.
                (plain + '/build/release/DerivedData/..:1:2: warning', f'{link}/build/release/DerivedData/..'),
                (escape + '/build/release/DerivedData/a\\ b/../../../../src/a.swift',
                 escaped + '/build/release/DerivedData/a\\ b/../../../../src/a.swift'),
                ('$(pwd -P)/../../../../src/a.swift', lambda: self.build_folder() + '/../../../../src/a.swift'),
                # The release folder holds only the export and DerivedData that the log may name.
                (physical + '/build/release', f'{real}/build/release'),
                # Read as the log wrote them: a quoted path to its closing quote, an unquoted one to whitespace, with
                # backslash escapes. A comma or a space inside a quoted path, and an escaped ) in an unquoted one,
                # belong to the path.
                (f'CompileSwift "{plain}/build/release/DerivedData,old/Example.swift"',
                 f'{link}/build/release/DerivedData,old/Example.swift'),
                (f'CompileSwift "{plain}/build/release/DerivedData/ordinary,folder/../../../src/App.swift"',
                 f'{link}/build/release/DerivedData/ordinary,folder/../../../src/App.swift'),
                (f"CompileSwift '{plain}/build/release/DerivedData/my dir/../../../src/App.swift'",
                 f'{link}/build/release/DerivedData/my dir/../../../src/App.swift'),
                (f'"-I{plain}/build/release/DerivedData/my dir/../../../src"',
                 f'{link}/build/release/DerivedData/my dir/../../../src'),
                (escape + '/build/release/DerivedData/a\\)b/../../../src/App.swift',
                 escaped + '/build/release/DerivedData/a\\)b/../../../src/App.swift'),
                # Unquoted, a comma ends the checkout's path, as in a list of flags; a quote that closed before it
                # leaves it unquoted.
                (f'-L{plain},-rpath', str(link)),
                (f'"x"{plain} y', str(link)),
                # A quote opened inside the word, after a flag or an assignment, is read as open, and a space after
                # an escaped backslash ends a word.
                (f'-I"{plain}/build/release/DerivedData/my dir/../../../src/App.swift"',
                 f'{link}/build/release/DerivedData/my dir/../../../src/App.swift'),
                (f'clang -I"{plain}/build/release/DerivedData/my dir/../../../src"',
                 f'{link}/build/release/DerivedData/my dir/../../../src'),
                (f'export FOO="{plain}/build/release/DerivedData/my dir/../../../src/App.swift"',
                 f'{link}/build/release/DerivedData/my dir/../../../src/App.swift'),
                (f"FOO='{plain}/build/release/DerivedData/my dir/../../../src/App.swift'",
                 f'{link}/build/release/DerivedData/my dir/../../../src/App.swift'),
                (rf'foo\\\\ "{plain}/build/release/DerivedData/my dir/../../../src/App.swift"',
                 f'{link}/build/release/DerivedData/my dir/../../../src/App.swift'),
                # Read from the escaped space before it, the word would open a quote at the ' after "y".
                (rf"'x y'\\\\ {plain} 2/src", str(link)),
                # In single quotes a backslash is itself.
                (f"CompileSwift '{plain}/build/release/DerivedData/my\\ dir/../../../src'",
                 f'{link}/build/release/DerivedData/my\\ dir/../../../src'),
                # The same word going on after the closing quote, and a quote that goes on with the path.
                (f'-I"{plain}/build/release/DerivedData"/../../../src', f'{link}/build/release/DerivedData"/../../../src'),
                (f'"{plain}"/src', f'{link}"/src'),
                (f'{plain}/build/release/DerivedData"/../../../src"', f'{link}/build/release/DerivedData'),
                # After an allowed path, a comma or a full stop does not end it; ] and } end a ".." segment and the
                # checkout's path.
                ('-L$(pwd -P),' + plain + '/build/release/DerivedData', lambda: self.build_folder()),
                (f'Using {plain}/build/release/DerivedData.', f'{link}/build/release/DerivedData.'),
                (f'{{{plain}/build/release/DerivedData/..}}', f'{link}/build/release/DerivedData/..'),
                (f'{plain}/build/release/DerivedData/..]', f'{link}/build/release/DerivedData/..'),
                # In quotes, : ; ) ] } belong to the path.
                (f'"{plain}/build/release/DerivedData:x/../../../src"', f'{link}/build/release/DerivedData:x/../../../src'),
                (plain + '}', str(link)),
                (plain + ']', str(link)),
                # Only the export and DerivedData, as cd gave them, with links resolved and with spaces escaped, and
                # folders beside the checkout: the run goes on to the version check.
                (f'$(pwd)/src/a.swift "$(pwd -P)/src/b.swift" {export_escaped}/c.swift:1:2: {plain}/build/release/DerivedData/x '
                 f"'{physical}/build/release/DerivedData' {escape}/build/release/DerivedData {plain}-old/src "
                 f'{escape}\\ 2/x {plain}.bak {plain}\u00e9/x "{plain} 2/src/App.swift" "{plain},old/x" '
                 # Characters a name may go on with (the here-document needs $ escaped).
                 + ' '.join(f'{plain}{c}a' for c in ('#', '{', '=', '!', '\\$', '%', '&', '?', '[', '^', '|')), None),
                # An allowed path in quotes opened inside the word, and one that ends at : ; ) ] } or a quote, as in
                # a list or a diagnostic; folders beside the checkout in quotes opened inside the word.
                (f'export SRCROOT="$(pwd)" export OBJROOT="{plain}/build/release/DerivedData" '
                 f'-I"{plain}/build/release/DerivedData" PATH={plain}/build/release/DerivedData:/usr/bin '
                 f'export PATH\\\\=/usr/bin:{physical}/build/release/DerivedData:/bin (in $(pwd)) '
                 f'error: {plain}/build/release/DerivedData: No such file; note: using {plain}/build/release/DerivedData: ok '
                 f'{{{plain}/build/release/DerivedData}} [$(pwd -P)] "{plain}/build/release/DerivedData":1:2: '
                 f'export OTHER="{plain} 2/src/App.swift" -I"{plain} 2/src/App.swift" '
                 f'echo "building in {plain}/build/release/DerivedData" '
                 # In single quotes a backslash is itself, so the quote after it closes them.
                 f"'a\\'{plain}/build/release/DerivedData x/../y' '{plain}/build/release/DerivedData/a\\' x/../../y", None))):
            with self.subTest(written=written):
                # A here-document keeps the quotes as written; $(...) runs, and a backslash quotes only \, $ and `.
                self.record_builds(f'cat <<LOG\nscanning {written}\nLOG\n')
                # errors='replace': a check that cuts a name inside a multibyte character still fails an assertion.
                result = subprocess.run(['bash', 'scripts/release.sh', '1.1.0'], cwd=link, env={**self.env, 'PWD': str(link)},
                                        stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding='utf-8',
                                        errors='replace', preexec_fn=default_signals)
                if shown:
                    self.assert_refused(result, self.LOG_REFUSAL.format(shown() if callable(shown) else shown))
                else:
                    self.assert_refused(result, "could not read CFBundleShortVersionString from the app's Info.plist")

    def build_folder(self):
        """The resolved path of the folder the last fake build ran in (record_builds)."""
        return (self.root / 'build-folder').read_text(encoding='utf-8').strip()

    def test_build_log_naming_the_export_when_the_release_folder_is_a_link(self):
        # build/release a link to another folder in the checkout: the export's and DerivedData's resolved paths are in
        # the checkout but outside build/release, and the log may name them that way. Run from a link to the checkout,
        # so that the export and DerivedData as cd gave them, through build/release from the resolved checkout, and
        # resolved all differ.
        self.commit_sources()
        other = self.repo / 'build/release-output'
        release = self.repo / 'build/release'
        release.rename(other)
        release.symlink_to(other)
        real = os.path.realpath(other)
        link = self.root / 'checkout-link'
        link.symlink_to(self.repo)
        for written, shown in (
                # The export and DerivedData with links resolved, and through the link from the resolved checkout.
                ('CompileSwift $(pwd -P)/src/App.swift $(cd ../.. && pwd -P)/DerivedData/Build/x '
                 '$(cd ../../../.. && pwd -P)/build/release/DerivedData/x '
                 '$(cd ../../../.. && pwd -P)/build/release/$(basename "$(cd .. && pwd)")/export/x', None),
                ('CompileSwift $(pwd -P)/src/App.swift $(cd ../.. && pwd -P)/src/App.swift', f'{real}/src/App.swift'),
                ('CompileSwift $(pwd -P)/src/App.swift $(cd .. && pwd -P)/notes', lambda: os.path.dirname(self.build_folder()) + '/notes'),
                ('$(pwd -P)2/x', lambda: self.build_folder() + '2/x')):
            with self.subTest(written=written):
                self.record_builds(f'echo "{written}"\n')
                result = subprocess.run(['bash', 'scripts/release.sh', '1.1.0'], cwd=link, env={**self.env, 'PWD': str(link)},
                                        stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding='utf-8',
                                        preexec_fn=default_signals)
                self.assertTrue(self.build_folder().startswith(real + '/'), self.build_folder())
                if shown:
                    self.assert_refused(result, self.LOG_REFUSAL.format(shown() if callable(shown) else shown))
                else:
                    self.assert_refused(result, "could not read CFBundleShortVersionString from the app's Info.plist")

    def test_build_log_that_cannot_be_read(self):
        self.commit_sources()
        self.record_builds('chmod 000 ../../xcodebuild.log\n')
        result = self.release()
        self.assert_refused(result, f'could not search {os.path.realpath(self.repo)}/build/release/xcodebuild.log')

    def tamper_with_the_export(self, commands, status=None):
        """Puts a git in front of the fixture's that runs the shell commands in the export's folder as soon as git
        checkout-index has written it, as if something changed it as it was written; with status, the git exits with
        that rather than with checkout-index's status."""
        fixture = self.root / 'bin/git-fixture'
        if not fixture.exists():
            (self.root / 'bin/git').rename(fixture)
        (self.root / 'tamper').write_text(commands, encoding='utf-8')
        self.write_tool('git', f'''
case " $* " in
    *" checkout-index "*)
        for arg; do case "$arg" in --work-tree=*) tree="${{arg#--work-tree=}}" ;; esac; done
        status=0; '{fixture}' "$@" || status=$?
        (cd "$tree" && bash -e '{self.root / 'tamper'}')
        exit {'"$status"' if status is None else status} ;;
esac
exec '{fixture}' "$@"
''')

    def test_export_changed_as_it_was_written(self):
        # The check right after the export, before anything reads it.
        self.commit_sources()
        self.record_builds()
        for commands, found in (
                ('printf x >> src/App.swift', "differs from it: src/App.swift (content) (1 in all). It is compared byte for "
                                              "byte, with each file's kind and executable bit."),
                ('printf x > src/Extra.h', "holds paths that the commit doesn't: src/Extra.h (1 in all).")):
            with self.subTest(commands=commands):
                self.tamper_with_the_export(commands)
                self.assert_refused(self.release(), f'the export of commit {self.commit} {found} Something changed it as it '
                                    "was written, or this volume can't hold those names or kinds of file")
                self.assertFalse((self.root / 'build-folder').exists())

    def test_objects_of_the_repository_not_found(self):
        # git rev-parse --git-path objects failing, or printing nothing: in bash 3.2, cd "" succeeds and stays put.
        self.commit_sources()
        self.record_builds()
        fixture = self.root / 'bin/git-fixture'
        (self.root / 'bin/git').rename(fixture)
        for status in (1, 0):
            with self.subTest(status=status):
                self.write_tool('git', f'''
[ "$*" != "rev-parse --git-path objects" ] || exit {status}
exec '{fixture}' "$@"
''')
                self.assert_refused(self.release(), "could not find this repository's objects")
                self.assertFalse((self.root / 'build-folder').exists())

    def test_export_where_two_names_are_one(self):
        # On a volume that takes notes/README and notes/Readme for one name, git checkout-index writes one file and
        # reports the other as there already. Were git not to report it, the list of paths found would still differ.
        probe = self.root / 'Case-Probe'
        probe.touch()
        if not (self.root / 'case-probe').exists():
            self.skipTest('this volume tells names apart by case')
        self.commit_sources()
        (self.repo / 'notes/README').write_text('same\n', encoding='utf-8')
        blob = self.git('hash-object', '-w', 'notes/README').stdout.strip()
        self.git('update-index', '--add', '--cacheinfo', f'100644,{blob},notes/README', '--cacheinfo', f'100644,{blob},notes/Readme')
        self.git('commit', '--quiet', '-m', 'Two names')
        self.commit = self.git('rev-parse', 'HEAD').stdout.strip()
        self.refs.write_text(f'{self.commit}\trefs/heads/main\n', encoding='utf-8')
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.record_builds()
        self.assert_refused(self.release(), f'could not export commit {self.commit}')
        self.tamper_with_the_export(':', status=0)
        self.assert_refused(self.release(), f"the export of commit {self.commit} doesn't hold the same paths as the commit, "
                            'though none is extra by name (two names that this volume takes for one?). Something changed '
                            "it as it was written, or this volume can't hold those names or kinds of file")
        self.assertFalse((self.root / 'build-folder').exists())

    def test_export_ignores_git_settings_from_the_environment(self):
        # Settings handed to git through the environment, as git -c does, would reach a git that isn't isolated: with
        # core.symlinks=false it checks a link out as a file.
        self.commit_sources()
        self.record_builds()
        env = self.env
        for settings in ({'GIT_CONFIG_PARAMETERS': "'core.symlinks'='false'"},
                         {'GIT_CONFIG_COUNT': '1', 'GIT_CONFIG_KEY_0': 'core.symlinks', 'GIT_CONFIG_VALUE_0': 'false'}):
            with self.subTest(settings=settings):
                self.env = {**env, **settings}
                try:
                    result = self.release()
                finally:
                    self.env = env
                self.assert_built_from_the_commit(result)

    def test_tools_and_settings_are_read_from_the_export(self):
        # The checkout's sign_update and base.xcconfig, changed where git status doesn't look, are not what is used.
        self.commit_sources()
        self.git('update-index', '--skip-worktree', 'config/base.xcconfig', 'vendor/Sparkle/bin/sign_update')
        (self.repo / 'config/base.xcconfig').write_text('SPARKLE_PUBLIC_ED_KEY = not a key\nMACOSX_DEPLOYMENT_TARGET = $(OTHER)\n',
                                                        encoding='utf-8')
        (self.repo / 'vendor/Sparkle/bin/sign_update').chmod(0o644)
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.record_builds()
        self.assert_built_from_the_commit(self.release())

    def prepare_build(self, base_xcconfig='SPARKLE_PUBLIC_ED_KEY = ab==\nMACOSX_DEPLOYMENT_TARGET = 12.0\n'):
        # Far enough into a build to read the xcconfigs, with an xcodebuild that always fails.
        sign_update = self.repo / 'vendor/Sparkle/bin/sign_update'
        if not sign_update.exists():
            sign_update.parent.mkdir(parents=True)
            sign_update.write_text('#!/bin/sh\nexit 1\n', encoding='utf-8')
            sign_update.chmod(0o755)
            self.write_tool('xcodebuild', 'exit 1\n')
            for name in ('XCODE_XCCONFIG_FILE', 'KYCLE_NOTARY_PROFILE', 'KYCLE_SPARKLE_KEY_FILE'):
                self.env.pop(name, None)
            (self.repo / 'config').mkdir()
            (self.repo / '.git/info/exclude').write_text('/config/local.xcconfig\n', encoding='utf-8')
        (self.repo / 'config/base.xcconfig').write_text(base_xcconfig, encoding='utf-8')
        self.git('add', '--all')
        self.git('commit', '--quiet', '--allow-empty', '-m', 'Build settings')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')

    def later_commit_with_a_rename(self):
        """Commits a renamed file after the release commit, goes back to the release commit and returns the later one,
        for $FIXTURE/head-moves-to: what a git pull run in the checkout during the release does."""
        (self.repo / 'notes').mkdir()
        (self.repo / 'notes/a.txt').write_text('notes\n', encoding='utf-8')
        self.git('add', 'notes/a.txt')
        self.git('commit', '--quiet', '-m', 'Notes')
        self.commit = self.git('rev-parse', 'HEAD').stdout.strip()
        self.refs.write_text(f'{self.commit}\trefs/heads/main\n', encoding='utf-8')
        self.git('mv', 'notes/a.txt', 'notes/b.txt')
        self.git('commit', '--quiet', '-m', 'Renamed notes')
        later = self.git('rev-parse', 'HEAD').stdout.strip()
        self.git('reset', '--quiet', '--hard', self.commit)
        (self.root / 'head-moves-to').write_text(later, encoding='utf-8')
        return later

    def assert_head_moved(self, result, later):
        self.assert_refused(result, f'HEAD changed during the run, from {self.commit} to {later}: the checkout was switched, '
                            'pulled or reset while scripts/release.sh was building or publishing. Leave the checkout alone '
                            f'while it runs, and put HEAD back at {self.commit} to release that commit')
        self.assertNotIn('differ', result.stderr)

    def test_head_moves_during_the_build(self):
        # The build reads the export, so a pull in the checkout meanwhile changes nothing it reads.
        self.prepare_build()
        self.later_commit_with_a_rename()
        self.record_builds('git -C "$FIXTURE/repo" reset --quiet --hard "$(cat "$FIXTURE/head-moves-to")"\n')
        self.assert_built_from_the_commit(self.release())

    def test_head_moves_during_the_upload(self):
        later = self.later_commit_with_a_rename()
        self.simulate_verified_build()
        result = self.release('--publish')
        self.assert_head_moved(result, later)
        self.assert_note(result, own_draft_note())
        self.assertEqual(self.github_calls(), DRAFT_CALLS)

    def test_committed_update_key_is_read_as_xcconfig_reads_it(self):
        # Starts with /$()/ so that removing the comment before expanding $() would leave nothing.
        for value, outcome in (('/$()/ab/$()/cd== // a // inside the key is written /$()/', 'the Release build failed'),
                               ('ab$(OTHER)cd==', 'SPARKLE_PUBLIC_ED_KEY in config/base.xcconfig is not a plain base64 key')):
            with self.subTest(value=value):
                self.prepare_build(f'SPARKLE_PUBLIC_ED_KEY = {value}\nMACOSX_DEPLOYMENT_TARGET = 12.0\n')
                self.assert_refused(self.release(), outcome)

    def test_build_settings_from_outside_the_commit(self):
        self.prepare_build()
        self.env['XCODE_XCCONFIG_FILE'] = str(self.root / 'extra.xcconfig')
        self.assert_refused(self.release(), 'XCODE_XCCONFIG_FILE is set; a release must not depend on uncommitted build settings')
        del self.env['XCODE_XCCONFIG_FILE']
        local = self.repo / 'config/local.xcconfig'
        signing = ('CODE_SIGN_IDENTITY = Developer ID Application: Test (TEAMID)\n// a comment\n'
                   'DEVELOPMENT_TEAM = TEAMID\nCODE_SIGN_IDENTITY[config=Release] = Developer ID Application\n')
        for contents, outcome in ((signing, 'the Release build failed'),
                                  (signing + 'PRODUCT_BUNDLE_IDENTIFIER = com.example.other // why\n',
                                   'config/local.xcconfig sets more than CODE_SIGN_IDENTITY and DEVELOPMENT_TEAM '
                                   '(PRODUCT_BUNDLE_IDENTIFIER); a release must not depend on uncommitted build settings')):
            with self.subTest(contents=contents):
                local.write_text(contents, encoding='utf-8')
                self.assert_refused(self.release(), outcome)

    def test_deployment_target_must_be_a_plain_version(self):
        for base, outcome in (('SPARKLE_PUBLIC_ED_KEY = ab==\nMACOSX_DEPLOYMENT_TARGET = 12.0\n', 'the Release build failed'),
                              ('SPARKLE_PUBLIC_ED_KEY = ab==\nMACOSX_DEPLOYMENT_TARGET = $(inherited)\n',
                               "could not read a bare MACOSX_DEPLOYMENT_TARGET from config/base.xcconfig (got '$(inherited)')"),
                              ('SPARKLE_PUBLIC_ED_KEY = ab==\n',
                               "could not read a bare MACOSX_DEPLOYMENT_TARGET from config/base.xcconfig (got '')")):
            with self.subTest(base=base):
                self.prepare_build(base)
                self.assert_refused(self.release(), outcome)

    def test_off_main_even_with_stale_tracking_ref(self):
        self.git('switch', '-c', 'feature')
        self.git('commit', '--allow-empty', '-m', 'Local feature')
        self.git('update-ref', 'refs/remotes/origin/main', 'HEAD')
        self.assert_refused(self.release(), 'not on origin/main')

    def test_conflicting_remote_tag(self):
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.write(f'{OTHER_COMMIT}\trefs/tags/{TAG}\n')
        self.assert_refused(self.release('--publish'), f'remote tag {TAG} points to {OTHER_COMMIT}')

    def test_remote_tag_uses_peeled_commit(self):
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.write(f'{OTHER_COMMIT}\trefs/tags/{TAG}\n{self.commit}\trefs/tags/{TAG}^{{}}\n')
        self.assert_refused(self.release('--publish'), 'no notarized build')

    def test_newer_remote_release(self):
        # Sorted as text, v1.2.0 would come after v1.10.0 and let 1.3.0 through.
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.write(f'{self.commit}\trefs/tags/v1.2.0\n{self.commit}\trefs/tags/v1.10.0\n')
        self.assert_refused(self.release(version='1.3.0'), 'version must be above the latest release tag v1.10.0')

    def test_newer_tag_only_in_this_clone(self):
        self.git('tag', 'v1.2.0')
        self.assert_refused(self.release('--publish'), 'version must be above the latest release tag v1.2.0')

    def test_tag_with_a_part_too_long_to_compare_is_ignored(self):
        # 18446744073709551617 is 2**64 + 1, which bash arithmetic reads as 1: compared, this tag would pass for
        # v1.1.0 and refuse the release.
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.write(f'{self.commit}\trefs/tags/v1.18446744073709551617.0\n')
        self.assert_refused(self.release('--publish'), 'no notarized build')
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.write(f'{self.commit}\trefs/tags/v1.999999999.0\n')
        self.assert_refused(self.release('--publish'), 'version must be above the latest release tag v1.999999999.0')

    def test_tags_that_are_not_versions_are_ignored(self):
        junk = ('v2026-12-3', 'v1X2Y0', 'v12345')
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.writelines(f'{self.commit}\trefs/tags/{tag}\n' for tag in junk)
        self.assert_refused(self.release('--publish'), 'no notarized build')
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.write(f'{self.commit}\trefs/tags/v1.2.0\n')
        self.assert_refused(self.release('--publish'), 'version must be above the latest release tag v1.2.0')

    def test_modified_local_asset(self):
        self.simulate_verified_build()
        (self.out / 'appcast.xml').write_text('modified locally', encoding='utf-8')
        self.assert_refused(self.release('--publish'), 'assets differ from the notarized build')
        self.assertEqual(self.github_calls(), [])

    def test_modified_uploaded_asset(self):
        self.simulate_verified_build()
        (self.root / 'corrupt').touch()
        result = self.release('--publish')
        self.assert_refused(result, 'uploaded assets differ from the verified build')
        # The listing gave release 1001 the address gh printed, but without this build's assets it may be another run's
        # (were GitHub to give two drafts one address), so the note gives no draft to delete.
        self.assert_note(result, mismatch_note())
        self.assertNotIn('delete it and run', result.stderr)
        self.assertFalse((self.repo / 'build/release/lock').exists())
        self.assertEqual(self.github_calls(), DRAFT_CALLS)

    def test_draft_creation_fails(self):
        self.simulate_verified_build()
        (self.root / 'create-fails').touch()
        result = self.release('--publish')
        self.assert_refused(result, 'HTTP 502: Bad Gateway')
        self.assert_note(result, pending_note())

    def test_cleanup_goes_on_past_a_folder_it_cannot_remove(self):
        # Under set -e, bash 3.2 ends the EXIT trap at a failed command: the lock would stay and the note go unprinted.
        for kind in ('scratch', 'lock'):
            with self.subTest(kind=kind):
                self.setUp()
                self.simulate_verified_build()
                (self.root / 'create-fails').touch()
                (self.root / f'unremovable-{kind}').touch()
                stuck = self.root / 'unremovable'
                self.addCleanup(lambda stuck=stuck: [os.chmod(line, 0o700) for line in stuck.read_text(encoding='utf-8').split()])
                result = self.release('--publish')
                self.assert_refused(result, 'HTTP 502: Bad Gateway')
                self.assert_note(result, pending_note())
                if kind == 'scratch':
                    self.assertFalse((self.repo / 'build/release/lock').exists())

    def test_cleans_up_when_the_note_cannot_be_printed(self):
        # After a hangup the terminal, and with it stderr, may be gone.
        self.simulate_verified_build()
        (self.root / 'corrupt').touch()
        result = self.release('--publish', stderr_closed=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.repo / 'build/release/lock').exists())
        self.assertEqual(list((self.repo / 'build/release').glob('scratch.*')), [])

    def test_terminated_while_checking_the_draft(self):
        self.simulate_verified_build()
        self.signal_at('draft-assets', 'TERM')
        result = self.release('--publish')
        self.assertEqual(result.returncode, 143, result.stderr)
        self.assert_note(result, own_draft_note(checked=False))
        self.assertFalse((self.repo / 'build/release/lock').exists())

    def test_interrupted_while_checking_the_draft(self):
        self.simulate_verified_build()
        self.signal_at('draft-assets', 'INT')
        result = self.release('--publish')
        self.assertEqual(result.returncode, 130, result.stderr)
        self.assert_note(result, own_draft_note(checked=False))
        self.assertNotIn('api PATCH releases/1001', self.github_calls())

    def test_hung_up_while_checking_the_draft(self):
        self.simulate_verified_build()
        self.signal_at('draft-assets', 'HUP')
        result = self.release('--publish')
        self.assertEqual(result.returncode, 129, result.stderr)
        self.assert_note(result, own_draft_note(checked=False))
        self.assertNotIn('api PATCH releases/1001', self.github_calls())

    def test_hung_up_with_stderr_closed(self):
        # The note can't be printed, and the run still ends with the hangup's own status.
        self.simulate_verified_build()
        self.signal_at('draft-assets', 'HUP')
        result = self.release('--publish', stderr_closed=True)
        self.assertEqual(result.returncode, 129)
        self.assertFalse((self.repo / 'build/release/lock').exists())

    def assert_stopped_while_maybe_public(self, point, signal, status):
        self.simulate_verified_build()
        self.signal_at(point, signal)
        result = self.release('--publish')
        self.assertEqual(result.returncode, status, result.stderr)
        self.assert_note(result, sent_note(self.commit))
        self.assertFalse((self.repo / 'build/release/lock').exists())

    def test_terminated_while_publishing(self):
        self.assert_stopped_while_maybe_public('publish', 'TERM', 143)

    def test_interrupted_while_publishing(self):
        self.assert_stopped_while_maybe_public('publish', 'INT', 130)

    def test_terminated_while_reading_the_published_release(self):
        self.assert_stopped_while_maybe_public('read-after-publish', 'TERM', 143)

    def test_interrupted_while_reading_the_published_release(self):
        self.assert_stopped_while_maybe_public('read-after-publish', 'INT', 130)

    def test_another_draft_for_the_tag_appears(self):
        self.simulate_verified_build()
        # Another draft for the tag beside this run's: the listing gives only this run's the address gh printed, so the
        # run goes on with it and leaves the other alone.
        (self.root / 'second-draft').touch()
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)
        releases = json.loads(self.releases_json.read_text(encoding='utf-8'))
        # 500 is v1.0.0, published before the run.
        self.assertEqual({release['id']: release['draft'] for release in releases}, {500: False, 1001: False, 1002: True})

    def test_listing_shows_a_published_release_for_the_tag(self):
        # Beside the new draft, or alone: the message gives the listing as it is.
        for fixture, listing in (
                ('published-twin', '1001 true https://github.com/amanthanvi/kycle/releases/tag/untagged-1001;1002 false '
                                   f'https://github.com/amanthanvi/kycle/releases/tag/{TAG}'),
                ('created-published', f'1001 false https://github.com/amanthanvi/kycle/releases/tag/{TAG}')):
            with self.subTest(fixture=fixture):
                self.setUp()
                self.simulate_verified_build()
                (self.root / fixture).touch()
                result = self.release('--publish')
                self.assert_refused(result, f'GitHub lists a published release for {TAG}. Its listing for {TAG}: {listing}')
                self.assert_note(result, LISTED_PUBLIC_NOTE)
                self.assertNotIn('delete', result.stderr)
                self.assertNotIn('draft:', result.stderr)
                self.assertEqual(self.github_calls(), DRAFT_CALLS[:4])

    def test_reads_of_the_releases_that_fail(self):
        # A tool that prints what it was given and fails: its output is not used. sed splits each read of the draft
        # into its state and its assets; awk tells whether the listing after the upload holds a published release.
        sed = r'''
if [ "$*" = "-n 1p" ]; then
    input="$(cat)"
    printf '%s\n' "$input" | /usr/bin/sed "$@"
    case "$input" in "true v1.1.0"* | "false v1.1.0"*) exit 23 ;; esac
    exit 0
fi
exec /usr/bin/sed "$@"
'''
        awk = r'''
case "$*" in *'found = 1'*) echo 'awk: fixture failure' >&2; exit 2 ;; esac
exec /usr/bin/awk "$@"
'''
        # The assets, read after the state: of a draft, a failure stops the run; of a release shown as published, the
        # note it set stands.
        assets = r'''
if [ "$*" = 1d ]; then
    input="$(cat)"
    printf '%s\n' "$input" | /usr/bin/sed "$@"
    case "$input" in "true v1.1.0"* | "false v9.9.9"*) exit 23 ;; esac
    exit 0
fi
exec /usr/bin/sed "$@"
'''
        # shasum hashes the assets downloaded from the draft: a failure is not taken for other assets.
        shasum = r'''
case "$PWD" in */draft) echo 'shasum: fixture failure' >&2; exit 1 ;; esac
exec /usr/bin/shasum "$@"
'''
        for case, tool, script, fixtures, reason, note, calls in (
                ('state', 'sed', sed, (), f'could not read release 1001, the draft this run created for {TAG}',
                 own_draft_note(checked=False), DRAFT_CALLS[:5]),
                ('assets of a draft', 'sed', assets, (), f'could not read release 1001, the draft this run created for {TAG}',
                 own_draft_note(checked=False), DRAFT_CALLS[:5]),
                ('assets of a published release', 'sed', assets, ('not-a-draft', 'wrong-tag'),
                 f'could not read release 1001, the draft this run created for {TAG}', public_note('v9.9.9'), DRAFT_CALLS[:5]),
                ('hash', 'shasum', shasum, (), 'could not hash the assets downloaded from the draft',
                 own_draft_note(checked=False), DRAFT_CALLS),
                ('listing', 'awk', awk, (), f"could not read GitHub's listing of the releases for {TAG} (awk exited with 2)",
                 pending_note(), DRAFT_CALLS[:4])):
            with self.subTest(case=case):
                self.setUp()
                self.simulate_verified_build()
                self.write_tool(tool, script)
                for fixture in fixtures:
                    (self.root / fixture).touch()
                result = self.release('--publish')
                self.assert_refused(result, reason)
                self.assert_note(result, note)
                self.assertEqual(self.github_calls(), calls)
                if fixtures:
                    self.assertNotIn('delete', result.stderr)

    def test_leftover_draft(self):
        # Another checkout's run may be using it, so the run says what to find out, not what to delete.
        self.simulate_verified_build()
        self.add_release(900, draft=True)
        self.assert_refused(self.release('--publish'), f"GitHub already lists a draft for {TAG} that this run didn't create, "
                            'release id 900. Find out what it is and whose (a run in another checkout may be using it) '
                            'before deleting it or running --publish again')
        self.add_release(901, draft=True)
        self.assert_refused(self.release('--publish'), f"GitHub already lists drafts for {TAG} that this run didn't create, "
                            'release ids 900 901. Find out what each is and whose (a run in another checkout may be using '
                            'one) before deleting any or running --publish again')
        self.assertEqual(self.github_calls(), LOOKUP_CALLS * 2)

    def test_release_already_public(self):
        self.simulate_verified_build()
        self.add_release(900, draft=False)
        self.add_release(901, draft=True)
        self.assert_refused(self.release('--publish'), f'GitHub already has a published release {TAG}; leave it in place')
        self.assertEqual(self.github_calls(), LOOKUP_CALLS)

    def test_uploaded_release_is_not_a_draft(self):
        self.simulate_verified_build()
        (self.root / 'not-a-draft').touch()
        result = self.release('--publish')
        self.assert_refused(result, f"GitHub does not show release 1001 as a draft for {TAG} (it shows 'false {TAG}')")
        self.assert_note(result, public_note(TAG))
        self.assertNotIn('delete', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:5])

    def test_uploaded_release_is_public_under_another_tag(self):
        self.simulate_verified_build()
        (self.root / 'not-a-draft').touch()
        (self.root / 'wrong-tag').touch()
        result = self.release('--publish')
        self.assert_refused(result, f"GitHub does not show release 1001 as a draft for {TAG} (it shows 'false v9.9.9')")
        self.assert_note(result, public_note('v9.9.9'))
        self.assertNotIn('delete', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:5])

    def test_draft_shows_another_tag(self):
        self.simulate_verified_build()
        (self.root / 'wrong-tag').touch()
        result = self.release('--publish')
        self.assert_refused(result, f"GitHub does not show release 1001 as a draft for {TAG} (it shows 'true v9.9.9')")
        self.assert_note(result, inspect_note('GitHub no longer shows release 1001, the draft this run created, as a draft '
                                              f"for {TAG} (it shows 'true v9.9.9')."))
        self.assertNotIn('delete that draft', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:5])

    def test_draft_has_an_extra_asset(self):
        self.simulate_verified_build()
        (self.root / 'extra-asset').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'the draft for {TAG} does not have exactly the expected assets, {ASSETS[0]} and '
                            f'appcast.xml (GitHub lists: {ASSETS[0]}, appcast.xml, extra.txt)')
        self.assert_note(result, mismatch_note())
        self.assertNotIn('delete it and run', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:5])

    def test_draft_asset_named_like_both(self):
        self.simulate_verified_build()
        (self.root / 'joined-asset-name').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'the draft for {TAG} does not have exactly the expected assets, {ASSETS[0]} and '
                            f'appcast.xml (GitHub lists: {ASSETS[0]} appcast.xml)')
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:5])

    def test_draft_asset_cannot_be_downloaded(self):
        self.simulate_verified_build()
        (self.root / 'download-fails').write_text('draft', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f'could not download {ASSETS[0]} from the draft for {TAG}')
        self.assertIn('gh: Bad Gateway (HTTP 502)', result.stderr)
        self.assert_note(result, own_draft_note(checked=False))
        self.assertNotIn('delete it and run', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:6])

    def test_published_release_has_an_extra_asset(self):
        self.simulate_verified_build()
        (self.root / 'extra-asset-after-publishing').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'the published release {TAG} does not have exactly the expected assets, {ASSETS[0]} '
                            f'and appcast.xml (GitHub lists: {ASSETS[0]}, appcast.xml, extra.txt)')
        self.assertIn(PUBLIC, result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS[:3])

    def test_published_asset_cannot_be_downloaded(self):
        self.simulate_verified_build()
        (self.root / 'download-fails').write_text('published', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f'could not download {ASSETS[0]} from the published release {TAG}')
        self.assertIn(PUBLIC, result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS[:4])

    def test_new_tag_did_not_appear(self):
        self.simulate_verified_build()
        (self.root / 'tag-not-created').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'origin has no tag {TAG} at {self.commit} just before publishing')
        self.assert_note(result, own_draft_note(self.commit))
        self.assertNotIn('api PATCH releases/1001', self.github_calls())

    def test_tag_gone_after_publishing(self):
        self.simulate_verified_build()
        (self.root / 'tag-vanishes').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'tag {TAG} is not at {self.commit} after publishing')
        self.assertIn(PUBLIC, result.stderr)
        self.assertNotIn('delete', result.stderr)

    def test_immutable_releases_off(self):
        self.simulate_verified_build()
        (self.root / 'immutable-off').touch()
        self.assert_refused(self.release('--publish'), 'immutable releases are off for amanthanvi/kycle; turn them on in '
                            'Settings > General > Releases before publishing')
        self.assertEqual(self.github_calls(), LOOKUP_CALLS[:1])

    def test_immutable_releases_setting_unreadable(self):
        self.simulate_verified_build()
        (self.root / 'immutable-unknown').touch()
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Could not ask GitHub whether immutable releases are on for amanthanvi/kycle: gh: Not Found (HTTP 404)',
                      result.stderr)
        self.assertIn('!!! This run has not confirmed that they are on, and publishes anyway.\n!!! Check it yourself in '
                      'Settings > General > Releases', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)

    def test_failed_release_lookup(self):
        self.simulate_verified_build()
        (self.root / 'signed-out').touch()
        self.assert_refused(self.release('--publish'),
                            f'could not ask GitHub whether {TAG} already has a release: gh: Bad credentials (HTTP 401)')
        self.assertEqual(self.github_calls(), LOOKUP_CALLS)

    def test_head_moved_since_the_build(self):
        self.simulate_verified_build()
        self.git('commit', '--allow-empty', '-m', 'Later commit')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
        self.assert_refused(self.release('--publish'), 'current commit or assets differ from the notarized build')
        self.assertEqual(self.github_calls(), [])

    def test_release_still_a_draft_after_publishing(self):
        self.simulate_verified_build()
        (self.root / 'unpublished').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'GitHub accepted the request to publish {TAG} but still shows it as a draft')
        self.assert_note(result, sent_note(self.commit))

    def test_publishing_fails_and_the_release_is_still_a_draft(self):
        # GitHub may still be applying a request gh reported as failed, so deleting the draft can't be the next step.
        self.simulate_verified_build()
        (self.root / 'publish-refused').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'the request to publish {TAG} failed, and GitHub still shows it as a draft')
        self.assertIn('gh: Bad Gateway (HTTP 502)', result.stderr)
        self.assertIn('\nThe answer to the publish request: {"message":"Bad Gateway","status":"502"}\n', result.stderr)
        self.assert_note(result, sent_note(self.commit))
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS[:3])

    def test_publishing_is_refused_and_the_reason_is_shown(self):
        # gh's own line names no reason, and the reason decides what to do next: here, that the tag can never be used.
        self.simulate_verified_build()
        (self.root / 'publish-tag-spent').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'the request to publish {TAG} failed, and GitHub still shows it as a draft')
        self.assertIn('gh: Validation Failed (HTTP 422)', result.stderr)
        self.assertIn(f'\nThe answer to the publish request: {SPENT_TAG_ANSWER}\n', result.stderr)
        self.assert_note(result, sent_note(self.commit))
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS[:3])

    def assert_answer_without_colour(self, variable):
        # With either variable set, gh colours and indents an error's body even into a file.
        for inherited in 'CLICOLOR_FORCE', 'GH_FORCE_TTY', 'NO_COLOR', 'CLICOLOR':
            self.env.pop(inherited, None)
        self.env[variable] = '1'
        self.simulate_verified_build()
        (self.root / 'publish-tag-spent').touch()
        result = self.release('--publish')
        self.assertIn(f'\nThe answer to the publish request: {SPENT_TAG_ANSWER}\n', result.stderr)

    def test_the_answer_is_asked_for_without_colour_forced_by_clicolor_force(self):
        self.assert_answer_without_colour('CLICOLOR_FORCE')

    def test_the_answer_is_asked_for_without_colour_forced_by_gh_force_tty(self):
        self.assert_answer_without_colour('GH_FORCE_TTY')

    def test_a_failed_publish_requests_answer_reaches_the_terminal_as_plain_text(self):
        # Whatever answered chose the bytes: only printable ASCII gets through, with a space for each tab and line
        # end, from the first 1000 bytes and no more, whatever the maintainer's locale makes of the others.
        self.simulate_verified_build()
        self.env['LC_ALL'] = 'en_US.UTF-8'
        (self.root / 'publish-answer-hostile').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'the request to publish {TAG} failed, and GitHub still shows it as a draft')
        shown = 'first[2Jline  second line caf ' + '0' * 962 + ' (the first 1000 of 1238 bytes)'
        self.assertIn(f'\nThe answer to the publish request: {shown}\n', result.stderr)
        # Nothing of the answer anywhere else, as it came or filtered.
        self.assertEqual((result.stdout + result.stderr).count('second'), 1)
        self.assertEqual((result.stdout + result.stderr).count('0' * 962), 1)
        self.assertNotIn('0' * 963, result.stdout + result.stderr)
        for raw in '\x1b', '\r', '\t', '\x7f', '\x9b', 'é':
            self.assertNotIn(raw, result.stdout + result.stderr)
        self.assert_note(result, sent_note(self.commit))

    def test_a_published_release_shows_no_answer(self):
        # The answer to an accepted request is the whole release; none of it is printed.
        self.simulate_verified_build()
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn('The answer to the publish request', result.stdout + result.stderr)
        self.assertNotIn('"id":1001', result.stdout + result.stderr)

    def test_the_answer_file_is_opened_once(self):
        # With noclobber set, a second open of the file would fail, and the request would not be sent.
        self.simulate_verified_build()
        result = self.release('--publish', bash_options=['-C'])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)

    def test_the_settings_against_colour_reach_the_publish_request_only(self):
        # In bash's POSIX mode, a setting put in front of a function call stays for the calls after it.
        self.env.pop('NO_COLOR', None)
        self.env['POSIXLY_CORRECT'] = '1'
        self.simulate_verified_build()
        (self.root / 'no-colour-setting-elsewhere').touch()
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)

    def test_the_answer_file_cannot_be_made(self):
        # The run stops before the request, where the draft is still its own to delete, and sends nothing.
        self.simulate_verified_build()
        (self.root / 'answer-unwritable').touch()
        result = self.release('--publish')
        self.assert_refused(result, 'for the answer to the publish request')
        self.assert_note(result, own_draft_note(self.commit))
        self.assertNotIn('api PATCH releases/1001', self.github_calls())

    def test_an_error_with_an_answer_after_github_published(self):
        self.simulate_verified_build()
        (self.root / 'publish-error-after-applying').touch()
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('\nThe answer to the publish request: {"message":"Bad Gateway","status":"502"}\n', result.stderr)
        self.assertIn(f'gh reported an error, but GitHub shows {TAG} as published; checking it as usual', result.stdout)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)

    def assert_run_goes_on_without_the_answer(self, **stderr):
        # The run still reads the release and checks what was published.
        self.simulate_verified_build()
        (self.root / 'publish-error-after-applying').touch()
        result = self.release('--publish', **stderr)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)

    def test_an_answer_that_cannot_be_printed_with_stderr_closed(self):
        self.assert_run_goes_on_without_the_answer(stderr_closed=True)

    def test_an_answer_that_cannot_be_printed_with_stderrs_reader_gone(self):
        self.assert_run_goes_on_without_the_answer(stderr_broken=True)

    def test_failed_publish_request_applied_later(self):
        # The note sends the maintainer back to look again before deleting anything, and by then it is public.
        self.simulate_verified_build()
        (self.root / 'publish-applied-late').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'the request to publish {TAG} failed, and GitHub still shows it as a draft')
        self.assert_note(result, sent_note(self.commit))
        later = subprocess.run(['gh', 'api', '--hostname', 'github.com', 'repos/amanthanvi/kycle/releases/1001', '--jq', '.draft'],
                               env=self.env, check=True, capture_output=True, text=True, encoding='utf-8')
        self.assertEqual(later.stdout.strip(), 'false')

    def test_tag_created_by_someone_else_just_before_the_request(self):
        self.simulate_verified_build()
        (self.root / 'tag-created-meanwhile').write_text(OTHER_COMMIT, encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f'could not create the tag {TAG} at {self.commit} on GitHub')
        self.assertIn('gh: Reference already exists (HTTP 422)', result.stderr)
        self.assert_note(result, own_draft_note(self.commit))
        self.assertNotIn('api PATCH releases/1001', self.github_calls())

    def test_publishing_loses_its_answer_but_the_release_is_public(self):
        self.simulate_verified_build()
        (self.root / 'publish-response-lost').touch()
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f'gh reported an error, but GitHub shows {TAG} as published; checking it as usual', result.stdout)
        # gh printed no answer, so there is none to show.
        self.assertNotIn('The answer to the publish request', result.stdout + result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)

    def test_publishing_fails_and_github_cannot_be_asked(self):
        self.simulate_verified_build()
        (self.root / 'offline-after-publishing').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'could not tell whether {TAG} is now public')
        self.assertIn('\nThe answer to the publish request: {"message":"Bad Gateway","status":"502"}\n', result.stderr)
        self.assert_note(result, sent_note(self.commit))

    def test_published_under_another_tag(self):
        self.simulate_verified_build()
        (self.root / 'renamed-on-publish').touch()
        result = self.release('--publish')
        self.assert_refused(result, f"after the request to publish {TAG}, GitHub shows release 1001 as 'false v1.1.1', "
                            f'not as published for {TAG}')
        # Published under any tag, it is public.
        self.assert_note(result, public_note('v1.1.1'))
        self.assertNotIn('delete', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS[:3])

    def test_still_a_draft_under_another_tag_after_publishing(self):
        self.simulate_verified_build()
        (self.root / 'renamed-on-publish').touch()
        (self.root / 'unpublished').touch()
        result = self.release('--publish')
        self.assert_refused(result, f"after the request to publish {TAG}, GitHub shows release 1001 as 'true v1.1.1', "
                            f'not as published for {TAG}')
        # The request may still publish it as the tag: no deletion.
        self.assert_note(result, f'A request to publish release 1001, the draft this run created, as {TAG} was sent, and '
                         f'GitHub may still apply it, but it no longer shows the release as a draft for {TAG} (it shows '
                         "'true v1.1.1'). Don't delete it: the request may still make it public. Look at "
                         f'https://github.com/amanthanvi/kycle/releases: if {TAG} is published there, leave it in place and '
                         'check it as docs/releasing.md, "Publishing", describes; otherwise find out what changed it before '
                         'running --publish again (docs/releasing.md, "After an uncertain publish request"). The tag '
                         f'{TAG} may now exist on GitHub; a later run reuses it only if it points to {self.commit}.')
        self.assertNotIn('before deleting', result.stderr)

    def test_higher_version_tagged_just_after_publishing(self):
        # Origin's fourth read is the first after the release went public. The order of versions is checked
        # before publishing only; afterwards the public release is still checked in full.
        self.simulate_verified_build()
        (self.root / 'later-refs').write_text(f'4\n{OTHER_COMMIT}\trefs/tags/v1.2.0\n', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f"{TAG} is public and tagged at {self.commit}, its assets are the notarized build's and "
                            f'{LATEST_APPCAST} serves its appcast.xml, but origin now also has the tag v1.2.0, above {TAG}: '
                            'once a release for it is published as the latest, installed copies are offered that one instead')
        self.assertIn(PUBLIC, result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)

    def test_higher_tag_only_in_this_clone_after_publishing(self):
        # Only origin's tags say which release GitHub may call the latest.
        self.simulate_verified_build()
        (self.root / 'later-local-tag').write_text('4\nv1.2.0\n', encoding='utf-8')
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn('origin now also has', result.stdout + result.stderr)
        self.assertIn('v1.2.0', self.git('tag', '--list').stdout)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)

    def test_higher_version_tagged_and_the_feed_serves_another_appcast(self):
        self.simulate_verified_build()
        (self.root / 'later-refs').write_text(f'4\n{OTHER_COMMIT}\trefs/tags/v1.2.0\n', encoding='utf-8')
        (self.root / 'latest-lag').write_text('3\n', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f'{LATEST_APPCAST} served another appcast.xml; installed copies are offered {TAG} only '
                            f'once it serves the appcast.xml just published. Origin now also has the tag v1.2.0, above {TAG}, '
                            'and GitHub may already call its release the latest')

    def test_latest_release_serves_another_appcast(self):
        self.simulate_verified_build()
        (self.root / 'latest-lag').write_text('3\n', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f'on the last of 3 tries, 5 seconds apart, {LATEST_APPCAST} served another appcast.xml; '
                            f'installed copies are offered {TAG} only once it serves the appcast.xml just published')
        self.assertIn(PUBLIC, result.stderr)
        self.assertNotIn('delete', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS
                         + ['sleep 5', f'curl {LATEST_APPCAST}', 'sleep 5', f'curl {LATEST_APPCAST}'])

    def test_latest_release_catches_up_on_the_last_try(self):
        self.simulate_verified_build()
        (self.root / 'latest-lag').write_text('2\n', encoding='utf-8')
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.github_calls()[-5:], [f'curl {LATEST_APPCAST}', 'sleep 5', f'curl {LATEST_APPCAST}',
                                                    'sleep 5', f'curl {LATEST_APPCAST}'])

    def test_latest_release_cannot_be_downloaded(self):
        self.simulate_verified_build()
        (self.root / 'latest-unreachable').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'on the last of 3 tries, 5 seconds apart, {LATEST_APPCAST} could not be downloaded;')
        self.assertIn('Could not resolve host', result.stderr)
        self.assertIn(PUBLIC, result.stderr)

    def test_latest_release_message_is_about_the_last_try(self):
        self.simulate_verified_build()
        (self.root / 'latest-lag').write_text('2\n', encoding='utf-8')
        (self.root / 'latest-unreachable').write_text('3\n', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f'on the last of 3 tries, 5 seconds apart, {LATEST_APPCAST} could not be downloaded;')

    def test_published_archive_differs_from_the_verified_one(self):
        self.simulate_verified_build()
        (self.root / 'replaced-after-publishing').touch()
        result = self.release('--publish')
        self.assert_refused(result, 'the published assets differ from the verified build')
        self.assertIn(PUBLIC, result.stderr)
        self.assertNotIn('delete', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS[:-1])

    def test_second_run_is_refused_while_another_holds_the_lock(self):
        self.simulate_verified_build()
        lock = self.repo / 'build/release/lock'
        lock.mkdir()
        (lock / 'owner').write_text('pid 4242, started 2026-01-01 00:00:00 UTC\n', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, 'another run of scripts/release.sh is using this checkout (pid 4242')
        self.assertIn('remove the lock with rm -r build/release/lock', result.stderr)
        self.assertTrue((lock / 'owner').exists())
        self.assertEqual(self.github_calls(), [])

    def test_conflicting_local_tag(self):
        self.git('commit', '--allow-empty', '-m', 'Later commit')
        self.git('tag', TAG)
        self.git('reset', '--quiet', '--hard', 'HEAD~1')
        self.assert_refused(self.release(), f'local tag {TAG} points to')

    def test_local_tag_that_is_not_a_commit(self):
        # Refused, not taken for a missing tag: a tag for the version must be the release commit.
        tree = self.git('rev-parse', 'HEAD^{tree}').stdout.strip()
        for args in ((TAG, tree), ('--annotate', '--message', 'Tree', TAG, tree)):
            with self.subTest(args=args):
                self.git('tag', *args)
                try:
                    self.assert_refused(self.release(), f'local tag {TAG} points to no commit, expected {self.commit}')
                finally:
                    self.git('tag', '--delete', TAG)

    def test_verified_draft_is_published_after_tag_creation(self):
        self.simulate_verified_build()
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.repo / 'build/release/lock').exists())
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)

    def test_conflicting_tag_that_appeared_during_upload(self):
        self.simulate_verified_build()
        (self.root / 'racing-tag').write_text(f'{OTHER_COMMIT}\trefs/tags/{TAG}\n', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f'remote tag {TAG} points to {OTHER_COMMIT}')
        self.assert_note(result, own_draft_note())
        self.assertEqual(self.github_calls(), DRAFT_CALLS)

    def test_higher_version_tagged_just_before_publishing(self):
        # Origin is read at the start, after the draft check and right before publishing: v1.2.0 appears on the
        # third read, after this run's tag check, as if published from another checkout.
        self.simulate_verified_build()
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.write(f'{self.commit}\trefs/tags/{TAG}\n')
        (self.root / 'later-refs').write_text(f'3\n{OTHER_COMMIT}\trefs/tags/v1.2.0\n', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, 'version must be above the latest release tag v1.2.0')
        # The tag was there before the run, so the note doesn't mention it.
        self.assert_note(result, own_draft_note())
        self.assertEqual(self.github_calls(), DRAFT_CALLS)

    def test_listing_names_another_runs_draft_with_the_same_assets(self):
        # This run's draft (1002) isn't listed on any of the ten looks; another run's (1001), with the same assets, is.
        # No listed draft has the address gh printed, so the run stops before reading any, and claims and deletes none.
        self.simulate_verified_build()
        (self.root / 'listed-other-draft').touch()
        result = self.release('--publish')
        printed = 'https://github.com/amanthanvi/kycle/releases/tag/untagged-1002'
        listed = 'release 1001 at https://github.com/amanthanvi/kycle/releases/tag/untagged-1001'
        self.assert_refused(result, f'could not tell which draft for {TAG} this run created: gh release create printed '
                            f'{printed}, and GitHub lists {listed} for {TAG}{LAST_LOOK}')
        self.assert_note(result, inspect_note(f'gh release create printed {printed}, and GitHub lists {listed} for {TAG}'
                                              f"{LAST_LOOK}: no draft has that address, so this run can't tell which draft "
                                              'it created.'))
        self.assertNotIn('delete it', result.stderr)
        self.assertNotIn('the draft this run created', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:4] + LOOK_AGAIN * 9)

    def test_draft_found_by_the_address_gh_printed(self):
        # What gh release create printed must be one address, which exactly one listed draft for the tag has.
        address = 'https://github.com/amanthanvi/kycle/releases/tag/untagged-1001'
        listed = f'release 1001 at {address}'
        # (what gh printed, None for the address listed twice; whether the listing gives draft 1001 an empty address,
        # or None for no listing of it; how the message shows what was printed; why no draft is taken; whether the
        # listing is read again: only when what gh printed is one address that no listed draft has)
        for printed, empty_address, shown, reason, again in (
                (f'{address}\n\n', False, None, None, False),
                ('', False, 'nothing', 'no draft has that address', False),
                (f'{address}\r\n', False, f'"{address}?"', 'no draft has that address', False),
                (f'Uploading...\n{address}\n', False,
                 '"Uploading...\\nhttps://github.com/amanthanvi/kycle/releases/tag/untagged-1001"', 'no draft has that address',
                 False),
                ('https://github.com/amanthanvi/kycle/releases/tag/untagged-1999\n', False,
                 'https://github.com/amanthanvi/kycle/releases/tag/untagged-1999', 'no draft has that address', True),
                (None, False, address, 'more than one draft has it', False),
                # Nothing printed and nothing listed are not the same address.
                ('', True, 'nothing', 'no draft has that address', False),
                # The new draft never listed: GitHub lists no release for the tag.
                (f'{address}\n', None, address, 'no draft has that address', True)):
            with self.subTest(printed=printed, empty_address=empty_address):
                self.setUp()
                self.simulate_verified_build()
                lists = listed
                if empty_address:
                    (self.root / 'empty-address').touch()
                    lists = 'release 1001 at no address'
                elif empty_address is None:
                    (self.root / 'created-unlisted').touch()
                    lists = 'no release'
                if printed is None:
                    (self.root / 'duplicate-address').touch()
                    lists = f'{listed};release 1002 at {address}'
                else:
                    (self.root / 'create-prints').write_text(printed, encoding='utf-8')
                result = self.release('--publish')
                if shown is None:
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)
                    continue
                last = LAST_LOOK if again else ''
                self.assert_refused(result, f'could not tell which draft for {TAG} this run created: gh release create '
                                    f'printed {shown}, and GitHub lists {lists} for {TAG}{last}')
                self.assert_note(result, inspect_note(f'gh release create printed {shown}, and GitHub lists {lists} for '
                                                      f"{TAG}{last}: {reason}, so this run can't tell which draft it created."))
                self.assertEqual(self.github_calls(), DRAFT_CALLS[:4] + (LOOK_AGAIN * 9 if again else []))

    def test_draft_listed_a_few_seconds_after_it_was_created(self):
        # GitHub's listing can lack the new draft right after `gh release create` (docs/releasing.md, "What
        # publishing 1.0.1 showed"). The run reads the listing again until a draft has the printed address, and goes on.
        for look in (2, 10):
            with self.subTest(look=look):
                self.setUp()
                self.simulate_verified_build()
                (self.root / 'listed-late').write_text(f'{look}\n', encoding='utf-8')
                result = self.release('--publish')
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.github_calls(),
                                 DRAFT_CALLS[:4] + LOOK_AGAIN * (look - 1) + DRAFT_CALLS[4:] + ['api POST git/refs'] + PUBLISHED_CALLS)
                # The run says that it is waiting, once, and on which look it found the draft.
                self.assertEqual(result.stdout.count(WAITING), 1, result.stdout)
                self.assertIn(f"GitHub's list showed the new draft on look {look}\n", result.stdout)

    def test_a_draft_listed_on_the_first_look_is_not_waited_for(self):
        self.simulate_verified_build()
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn(WAITING, result.stdout)
        self.assertNotIn('on look', result.stdout)

    def test_published_release_listed_while_waiting_for_the_draft(self):
        # A look that shows a published release for the tag stops the run at once, as the first look would, and
        # with the same note.
        self.simulate_verified_build()
        (self.root / 'listed-late').write_text('99\n', encoding='utf-8')
        (self.root / 'published-on-look').write_text('3\n', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f'GitHub lists a published release for {TAG}. Its listing for {TAG}: 1002 false '
                            f'https://github.com/amanthanvi/kycle/releases/tag/{TAG}')
        self.assert_note(result, LISTED_PUBLIC_NOTE)
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:4] + LOOK_AGAIN * 2)

    def test_listing_fails_while_waiting_for_the_draft(self):
        # A look that GitHub answers with an error stops the run: it is not taken as one more listing without the draft.
        self.simulate_verified_build()
        (self.root / 'listed-late').write_text('99\n', encoding='utf-8')
        (self.root / 'listing-fails-on-look').write_text('3\n', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f'could not look up the draft just created for {TAG}')
        self.assert_note(result, pending_note())
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:4] + LOOK_AGAIN * 2)

    def test_two_drafts_with_the_address_listed_while_waiting_for_the_draft(self):
        # The look that first shows the draft shows another with its address: the run stops there, on that look.
        self.simulate_verified_build()
        (self.root / 'listed-late').write_text('3\n', encoding='utf-8')
        (self.root / 'duplicate-on-look').write_text('3\n', encoding='utf-8')
        result = self.release('--publish')
        address = 'https://github.com/amanthanvi/kycle/releases/tag/untagged-1001'
        seen = (f'gh release create printed {address}, and GitHub lists release 1001 at {address};release 1002 at {address} '
                f'for {TAG} on the last of 3 looks, 3 seconds apart')
        self.assert_refused(result, f'could not tell which draft for {TAG} this run created: {seen}')
        self.assert_note(result, inspect_note(f"{seen}: more than one draft has it, so this run can't tell which draft it "
                                              'created.'))
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:4] + LOOK_AGAIN * 2)
        self.assertNotIn('showed the new draft', result.stdout)

    def test_draft_changed_just_before_the_publish_request(self):
        # Read once more right before the request: still a draft for the tag, with the assets checked, by id and name.
        checked = 'it checked 11 Kycle-1.1.0.tar.xz, 12 appcast.xml, and GitHub now lists '
        changed = 'Just before the request to publish it, release 1001 had other assets than the ones this run checked.'
        for change, reason, note in (
                ('asset', "release 1001's assets changed after this run checked them: " + checked
                 + '11 Kycle-1.1.0.tar.xz, 12 appcast.xml, 13 extra.txt (id and name)', changed),
                ('replaced', "release 1001's assets changed after this run checked them: " + checked
                 + '21 Kycle-1.1.0.tar.xz, 22 appcast.xml (id and name)', changed),
                ('renamed', "release 1001's assets changed after this run checked them: " + checked
                 + '11 appcast.xml, 12 Kycle-1.1.0.tar.xz (id and name)', changed),
                ('emptied', "release 1001's assets changed after this run checked them: " + checked + 'none (id and name)',
                 changed),
                ('tag', f"just before publishing, GitHub shows release 1001 as 'true v9.9.9', not as a draft for {TAG}",
                 f"Just before the request to publish it, GitHub didn't show release 1001 as a draft for {TAG} (it showed "
                 "'true v9.9.9')."),
                ('published', f"just before publishing, GitHub shows release 1001 as 'false {TAG}', not as a draft for {TAG}",
                 None)):
            with self.subTest(change=change):
                self.setUp()
                self.simulate_verified_build()
                (self.root / 'changed-before-request').write_text(change, encoding='utf-8')
                result = self.release('--publish')
                self.assert_refused(result, reason)
                self.assert_note(result, inspect_note(note, self.commit) if note else public_note(TAG))
                self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs', 'api GET releases/1001'])

    def test_draft_assets_listed_in_another_order_just_before_the_publish_request(self):
        # The same ids and names in another order are the assets that were checked, whichever read lists them out of
        # byte order. The downloads follow the order of the read before them.
        in_order = ['api GET releases/assets/11', 'api GET releases/assets/12']
        for change, first, after in (('reordered', in_order, in_order[::-1]), ('unreordered', in_order[::-1], in_order)):
            with self.subTest(change=change):
                self.setUp()
                self.simulate_verified_build()
                if change == 'unreordered':
                    (self.root / 'assets-reversed').touch()
                (self.root / 'changed-before-request').write_text(change, encoding='utf-8')
                result = self.release('--publish')
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.github_calls(), DRAFT_CALLS[:5] + first + ['api POST git/refs'] + PUBLISHED_CALLS[:3]
                                 + after + PUBLISHED_CALLS[5:])

    def test_verified_draft_can_use_existing_matching_tag(self):
        self.simulate_verified_build()
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.write(f'{self.commit}\trefs/tags/{TAG}\n')
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + PUBLISHED_CALLS)


if __name__ == '__main__':
    parallel_unittest.main(__file__)
