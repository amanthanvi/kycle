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
# What the script says is left on GitHub when it stops once the release is public.
PUBLIC = f'{TAG} is public. Leave it in place and do not run --publish again'
PUBLISHED_CALLS = ['api PATCH releases/1001', 'api GET releases/1001',
                   'api GET releases/assets/11', 'api GET releases/assets/12', f'curl {LATEST_APPCAST}']


def pending_note(release_id=None, tag_commit=None):
    """What the script says is left on GitHub when it stops before it has seen the release public."""
    draft = f' (release id {release_id})' if release_id else ''
    note = (f'Look at https://github.com/amanthanvi/kycle/releases. If {TAG} is published there, leave it in place and check '
            f'it as docs/releasing.md, "Publishing", describes. If there is only a draft{draft}, it is not public: delete '
            'that draft and run --publish again.')
    if tag_commit:
        note += f' The tag {TAG} may now exist on GitHub; a later run reuses it only if it points to {tag_commit}.'
    return note


def sent_note(tag_commit=None):
    """What the script says when it stops after sending the publish request without seeing the release public."""
    note = (f'A request to publish release 1001 as {TAG} was sent, and GitHub may still apply it. Look at '
            'https://github.com/amanthanvi/kycle/releases again in a few minutes: if the release is published then, leave it '
            'in place and check it as docs/releasing.md, "Publishing", describes; only if it is still a draft then, delete it '
            'and run --publish again.')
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
            'REAL_GIT': shutil.which('git'),
            'JQ': JQ,
        }
        # ls-remote answers from $FIXTURE/remote-refs, only for origin and only with the refs asked for: like git,
        # a pattern matches the end of a ref name, with shell wildcards. From the call number on the first line of
        # $FIXTURE/later-refs, the refs on its other lines are there too; from the one on the first line of
        # $FIXTURE/later-local-tag, this clone has the tag on its second line.
        self.write_tool('git', r'''
[ "$1" = ls-remote ] || exec "$REAL_GIT" "$@"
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
        # stderr. The releases GitHub has are $FIXTURE/releases.json; the listing returns one release per page,
        # so only --paginate sees past the first. Release 1001's assets are the files in $FIXTURE/uploaded.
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
        if [ -f "$FIXTURE/create-fails" ]; then echo 'HTTP 502: Bad Gateway' >&2; exit 1; fi
        mkdir "$FIXTURE/uploaded"
        while IFS= read -r asset; do [ -z "$asset" ] || cp "$asset" "$FIXTURE/uploaded/"; done <<< "$assets"
        update_releases '. + [{"id": 1001, "tag_name": "v1.1.0", "draft": true}]'
        if [ -f "$FIXTURE/head-moves-to" ]; then "$REAL_GIT" -C "$FIXTURE/repo" reset --quiet --hard "$(cat "$FIXTURE/head-moves-to")"; fi
        if [ -f "$FIXTURE/second-draft" ]; then update_releases '. + [{"id": 1002, "tag_name": "v1.1.0", "draft": true}]'; fi
        if [ -f "$FIXTURE/published-twin" ]; then update_releases '. + [{"id": 1002, "tag_name": "v1.1.0", "draft": false}]'; fi
        if [ -f "$FIXTURE/extra-asset" ]; then echo extra > "$FIXTURE/uploaded/extra.txt"; fi
        # One asset whose name is both names joined by a space.
        if [ -f "$FIXTURE/joined-asset-name" ]; then rm "$FIXTURE"/uploaded/*; echo joined > "$FIXTURE/uploaded/Kycle-1.1.0.tar.xz appcast.xml"; fi
        ;;
    'api GET immutable-releases')
        if [ -f "$FIXTURE/immutable-unknown" ]; then http_error 404 'Not Found'; fi
        enabled=true
        if [ -f "$FIXTURE/immutable-off" ]; then enabled=false; fi
        respond <<< "{\"enabled\": $enabled, \"enforced_by_owner\": false}"
        ;;
    'api GET releases')
        pages="$("$JQ" -c '.[] | [.]' "$FIXTURE/releases.json")"
        [ "$paginate" = yes ] || pages="$(sed -n 1p <<< "$pages")"
        while IFS= read -r page; do [ -z "$page" ] || respond <<< "$page"; done <<< "$pages"
        ;;
    'api GET releases/1001')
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
        # Asset ids from 11 up, in byte order of the names.
        assets="$(LC_ALL=C ls "$FIXTURE/uploaded" | "$JQ" -R -s 'split("\n") | map(select(. != "")) | to_entries | map({id: (.key + 11), name: .value})')"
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
        name="$(LC_ALL=C ls "$FIXTURE/uploaded" | sed -n "$((${endpoint##*/} - 10))p")"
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
        ;;
    'api PATCH releases/1001')
        for field in '-F draft=false' '-f make_latest=true' '-f tag_name=v1.1.0'; do grep -qxe "$field" <<< "$fields" || exit 1; done
        touch "$FIXTURE/patched"
        if [ -f "$FIXTURE/publish-refused" ] || [ -f "$FIXTURE/offline-after-publishing" ] || [ -f "$FIXTURE/publish-applied-late" ]; then
            http_error 502 'Bad Gateway'
        fi
        if [ -f "$FIXTURE/tag-vanishes" ]; then grep -v refs/tags/ "$FIXTURE/remote-refs" > "$FIXTURE/refs" && mv "$FIXTURE/refs" "$FIXTURE/remote-refs"; fi
        [ -f "$FIXTURE/unpublished" ] || update_releases 'map(if .id == 1001 then .draft = false else . end)'
        if [ -f "$FIXTURE/extra-asset-after-publishing" ]; then echo extra > "$FIXTURE/uploaded/extra.txt"; fi
        if [ -f "$FIXTURE/renamed-on-publish" ]; then update_releases 'map(if .id == 1001 then .tag_name = "v1.1.1" else . end)'; fi
        signal_at publish
        # The change went through, but gh never saw the answer.
        if [ -f "$FIXTURE/publish-response-lost" ]; then echo 'net/http: timeout awaiting response headers' >&2; exit 1; fi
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

    def release(self, *args, version='1.1.0', stderr_closed=False):
        command = ['bash', 'scripts/release.sh', version, *args]
        if stderr_closed:
            command = ['bash', '-c', 'exec 2>&-; exec "$@"', 'release', *command]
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
        self.assert_refused(self.release(), 'working tree has uncommitted or untracked changes')

    def test_untracked_file_hidden_by_git_config(self):
        self.git('config', 'status.showUntrackedFiles', 'no')
        (self.repo / 'untracked').touch()
        self.assert_refused(self.release(), 'working tree has uncommitted or untracked changes')

    def test_tracked_file_whose_changes_git_ignores(self):
        for flag in ('--assume-unchanged', '--skip-worktree'):
            with self.subTest(flag=flag):
                self.git('update-index', flag, '.gitignore')
                with (self.repo / '.gitignore').open('a', encoding='utf-8') as rules:
                    rules.write('# edited\n')
                self.assert_refused(self.release(), 'git is set to ignore changes to these tracked files (assume-unchanged or '
                                    "skip-worktree), so the clean-tree check can't see them: .gitignore (1 in all)")
                self.git('update-index', flag.replace('--', '--no-'), '.gitignore')
                self.git('checkout', '--', '.gitignore')

    def test_ignored_files_where_the_build_reads_sources(self):
        excludes = self.root / 'excludes'
        self.git('config', 'core.excludesFile', str(excludes))
        for path, rules in (('vendor/Sparkle/Sources/Sparkle/Extra.m', '.git/info/exclude'),
                            ('src/Extra.h', 'core.excludesFile'),
                            ('ObjCExceptionCatcher.h', '.git/info/exclude'),
                            ('module.modulemap', 'core.excludesFile'),
                            ('Extra.swift', '.git/info/exclude'),
                            # Named as written, not quoted.
                            ('Ünïcode.h', 'core.excludesFile'),
                            ('resources/native-illustrations/extra.svg', 'core.excludesFile'),
                            ('config/extra.xcconfig', '.git/info/exclude'),
                            ('alt-tab-macos.xcodeproj/xcuserdata/me.xcuserdatad/xcschemes/Release.xcscheme', '.git/info/exclude'),
                            # copy_sparkle_helpers.sh copies Updater.app whole, Finder files and all.
                            ('vendor/Sparkle/Helpers/Updater.app/Contents/.DS_Store', '.git/info/exclude'),
                            # Only the exact names that may stay do.
                            ('src/notes.DS_Store', 'core.excludesFile'),
                            ('src/local.xcconfig', '.git/info/exclude'),
                            ('config/old/local.xcconfig', 'core.excludesFile'),
                            # The top-level filter's other kinds of file, and its case folding.
                            ('Extra.m', '.git/info/exclude'),
                            ('Extra.apinotes', 'core.excludesFile'),
                            ('module.map', '.git/info/exclude'),
                            ('ObjCExceptionCatcher.H', 'core.excludesFile'),
                            ('alt-tab-macos.xcodeproj/xcuserdata/me.xcuserdatad/xcschemes/Release.XCSCHEME', '.git/info/exclude'),
                            # Paths git quotes even with core.quotePath=false, shown quoted.
                            ('src/Bob"s folder/Extra.h', '.git/info/exclude'),
                            ('src/back\\slash/Extra.h', 'core.excludesFile'),
                            ('src/new\nline/Extra.h', '.git/info/exclude')):
            with self.subTest(path=path, rules=rules):
                hidden = self.repo / path
                hidden.parent.mkdir(parents=True, exist_ok=True)
                hidden.write_text('extra\n', encoding='utf-8')
                rules_file = excludes if rules == 'core.excludesFile' else self.repo / rules
                # A rule can't hold a newline, and a backslash in one escapes the next character.
                rules_file.write_text('Extra.h\n' if any(c in path for c in '\\\n"') else f'/{path}\n', encoding='utf-8')
                shown = path
                if any(c in path for c in '\\\n"'):
                    shown = '"' + path.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n') + '"'
                try:
                    self.assert_refused(self.release(), f'these files are ignored by git but sit where the build reads its '
                                        f'sources, so a release could include them: {shown} (1 in all)')
                finally:
                    hidden.unlink()
                    rules_file.write_text('', encoding='utf-8')

    def test_ignored_files_the_build_does_not_read(self):
        (self.repo / '.git/info/exclude').write_text('/config/local.xcconfig\n/DerivedData/\n__pycache__/\n.DS_Store\n'
                                                     'codesign.*\nxcuserdata/\nIDEWorkspaceChecks.plist\n', encoding='utf-8')
        for path in ('config/local.xcconfig', 'DerivedData/Build/x.o', 'scripts/__pycache__/x.pyc', 'build/other/x',
                     '.DS_Store', 'src/.DS_Store', 'resources/native-illustrations/.DS_Store', 'src/Ünïcode/.DS_Store',
                     # Paths git quotes even with core.quotePath=false.
                     'src/Bob"s folder/.DS_Store', 'src/back\\slash/.DS_Store', 'src/new\nline/.DS_Store',
                     # What scripts/codesign/setup_local.sh leaves.
                     'codesign.conf', 'codesign.crt', 'codesign.key', 'codesign.p12',
                     # What Xcode writes when the project is opened.
                     'alt-tab-macos.xcodeproj/xcuserdata/me.xcuserdatad/xcschemes/xcschememanagement.plist',
                     'alt-tab-macos.xcodeproj/project.xcworkspace/xcuserdata/me.xcuserdatad/UserInterfaceState.xcuserstate',
                     'alt-tab-macos.xcodeproj/project.xcworkspace/xcshareddata/IDEWorkspaceChecks.plist'):
            (self.repo / path).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / path).write_text('extra\n', encoding='utf-8')
        self.assert_refused(self.release(), 'sign_update is missing or not executable')

    def test_attributes_from_outside_the_commit(self):
        # They could set a clean filter that makes an edited file read as unchanged to git status. The comparison
        # with the commit finds such an edit first (test_edit_hidden_by_a_clean_filter); these files are refused
        # even with no edit, as a second line.
        self.git('config', 'filter.committed.clean', 'git show HEAD:%f')
        for where, attributes in (('.git/info/attributes', self.repo / '.git/info/attributes'),
                                  ('core.attributesFile', self.root / 'attributes'),
                                  ('default', self.root / 'xdg/git/attributes')):
            with self.subTest(where=where):
                if where == 'core.attributesFile':
                    self.git('config', 'core.attributesFile', str(attributes))
                attributes.parent.mkdir(parents=True, exist_ok=True)
                attributes.write_text('*.swift filter=committed\n', encoding='utf-8')
                try:
                    shown = '.git/info/attributes' if where == '.git/info/attributes' else str(attributes)
                    self.assert_refused(self.release(), f'git reads attributes from {shown}, which is not part of the commit')
                finally:
                    attributes.write_text('', encoding='utf-8')
                    if where == 'core.attributesFile':
                        self.git('config', '--unset', 'core.attributesFile')
        # Empty attribute files and a filter that no attribute names are fine (git-lfs sets filter.lfs.* globally).
        self.assert_refused(self.release(), 'sign_update is missing or not executable')

    def test_head_replaced_by_another_commit(self):
        # git replace can make HEAD read as a commit holding the edit, so the edited tree reads as clean.
        with (self.repo / '.gitignore').open('a', encoding='utf-8') as rules:
            rules.write('# edited\n')
        self.git('add', '.gitignore')
        replacement = self.git('commit-tree', self.git('write-tree').stdout.strip(), '-m', 'Replacement').stdout.strip()
        self.git('replace', 'HEAD', replacement)
        self.assertEqual(self.git('status', '--porcelain').stdout, '')
        self.assert_refused(self.release(), 'the working tree has uncommitted or untracked changes')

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

    def test_attributes_from_a_tree(self):
        # attr.tree and GIT_ATTR_SOURCE make git read attributes from a tree instead of the checkout; refused even
        # with no edit, as in test_attributes_from_outside_the_commit.
        self.git('config', 'filter.committed.clean', 'git show HEAD:%f')
        blob = subprocess.run(['git', 'hash-object', '-w', '--stdin'], cwd=self.repo, env=self.env, input='*.swift filter=committed\n',
                              check=True, capture_output=True, text=True, encoding='utf-8').stdout.strip()
        tree = subprocess.run(['git', 'mktree'], cwd=self.repo, env=self.env, input=f'100644 blob {blob}\t.gitattributes\n',
                              check=True, capture_output=True, text=True, encoding='utf-8').stdout.strip()
        for where in ('attr.tree', 'GIT_ATTR_SOURCE'):
            with self.subTest(where=where):
                if where == 'attr.tree':
                    self.git('config', 'attr.tree', tree)
                else:
                    self.env['GIT_ATTR_SOURCE'] = tree
                try:
                    self.assert_refused(self.release(), f'{where} is set, so git reads attributes from a tree instead of the '
                                        'checkout, and they could set a filter that makes an edited file read as unchanged')
                finally:
                    if where == 'attr.tree':
                        self.git('config', '--unset', 'attr.tree')
                    else:
                        del self.env['GIT_ATTR_SOURCE']

    def commit_source(self):
        # A tracked file whose modification time is well before the index's, so git doesn't take it as racy.
        source = self.repo / 'src/App.swift'
        source.parent.mkdir()
        source.write_text('let edited = 0\n', encoding='utf-8')
        os.utime(source, (1_700_000_000, 1_700_000_000))
        self.git('add', 'src/App.swift')
        self.git('commit', '--quiet', '-m', 'Source')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
        return source

    def assert_edit_found_against_the_commit(self, shown='src/App.swift (content)'):
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.assert_refused(self.release(), f'these files differ from commit {self.git("rev-parse", "HEAD").stdout.strip()} '
                            f'as the file system holds them, which git status can miss: {shown} (1 in all). They are '
                            'compared byte for byte, with their kind and executable bit, whatever git\'s settings say; '
                            'restore the committed bytes or commit the change')

    def test_executable_bit_changed_where_git_ignores_it(self):
        # core.fileMode=false: git takes a file's executable bit from the index, whatever the file system says.
        helper = self.repo / 'scripts/helper.sh'
        helper.write_text('#!/bin/sh\n', encoding='utf-8')
        helper.chmod(0o755)
        self.git('add', 'scripts/helper.sh')
        self.git('commit', '--quiet', '-m', 'Helper')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
        self.git('config', 'core.fileMode', 'false')
        helper.chmod(0o644)
        self.assert_edit_found_against_the_commit('scripts/helper.sh (mode 100644, not 100755)')
        helper.chmod(0o755)
        self.git('update-index', '--chmod=-x', 'scripts/helper.sh')
        self.git('commit', '--quiet', '-m', 'Not executable')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
        self.assert_edit_found_against_the_commit('scripts/helper.sh (mode 100755, not 100644)')

    def test_edit_hidden_by_a_clean_filter(self):
        # A clean filter that answers with the committed copy makes an edit read as unchanged, as long as the size
        # stays the same. Here the tracked .gitattributes names it, so no attribute check applies; from outside the
        # commit it is found before those checks run.
        source = self.commit_source()
        self.git('config', 'filter.committed.clean', 'git show HEAD:%f')
        for where in ('.gitattributes', '.git/info/attributes'):
            with self.subTest(where=where):
                (self.repo / where).write_text('*.swift filter=committed\n', encoding='utf-8')
                if where == '.gitattributes':
                    self.git('add', '.gitattributes')
                    self.git('commit', '--quiet', '-m', 'Filter')
                    self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n',
                                         encoding='utf-8')
                source.write_text('let edited = 1\n', encoding='utf-8')
                try:
                    self.assert_edit_found_against_the_commit()
                finally:
                    source.write_text('let edited = 0\n', encoding='utf-8')
                    if where == '.gitattributes':
                        self.git('rm', '--quiet', '.gitattributes')
                        self.git('commit', '--quiet', '-m', 'No filter')
                        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n',
                                             encoding='utf-8')
                    else:
                        (self.repo / where).write_text('', encoding='utf-8')

    def test_line_endings_converted_by_git(self):
        # core.autocrlf true or input: git reads CRLF as LF, so new line endings read as unchanged once git has
        # refreshed the index (git add, here).
        source = self.commit_source()
        for value in ('true', 'input'):
            with self.subTest(value=value):
                self.git('config', 'core.autocrlf', value)
                source.write_bytes(b'let edited = 0\r\n')
                self.git('add', 'src/App.swift')
                try:
                    self.assert_edit_found_against_the_commit()
                finally:
                    self.git('config', '--unset', 'core.autocrlf')
                    source.write_bytes(b'let edited = 0\n')
                    self.git('add', 'src/App.swift')

    def test_symbolic_link_replaced_where_git_ignores_links(self):
        # core.symlinks=false: git takes a file holding a link's target for the link.
        (self.repo / 'resources').mkdir()
        (self.repo / 'resources/current').symlink_to('v1')
        self.git('add', 'resources/current')
        self.git('commit', '--quiet', '-m', 'Link')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
        self.git('config', 'core.symlinks', 'false')
        (self.repo / 'resources/current').unlink()
        (self.repo / 'resources/current').write_text('v1', encoding='utf-8')
        self.assert_edit_found_against_the_commit('resources/current (a file, not a symbolic link)')
        # Pointed elsewhere, it reads as changed whatever the setting.
        (self.repo / 'resources/current').unlink()
        (self.repo / 'resources/current').symlink_to('v2')
        self.assert_refused(self.release(), 'the working tree has uncommitted or untracked changes')

    def test_untracked_file_hidden_by_an_fsmonitor_hook(self):
        # With the untracked cache and status.showUntrackedFiles=all, git status lists untracked files from the
        # cache, which a hook that reports nothing keeps from being refreshed.
        hook = self.repo.parent / 'fsmonitor-nothing'
        hook.write_text("#!/bin/sh\nprintf 'token\\0'\n", encoding='utf-8')
        hook.chmod(0o755)
        self.commit_source()
        for name, value in (('core.fsmonitor', str(hook)), ('core.fsmonitorHookVersion', '2'),
                            ('core.untrackedCache', 'true'), ('status.showUntrackedFiles', 'all')):
            self.git('config', name, value)
        self.git('update-index', '--untracked-cache', '--fsmonitor')
        for _ in range(3):
            self.git('status', '--porcelain')
        (self.repo / 'src/Extra.swift').write_text('let extra = 1\n', encoding='utf-8')
        self.assertEqual(self.git('status', '--porcelain', '--untracked-files=all').stdout, '')
        self.assert_refused(self.release(), 'these files are untracked, though git status doesn\'t list them: '
                            'src/Extra.swift (1 in all). An fsmonitor hook with the untracked cache can hide them; '
                            'commit or remove them')

    def test_status_set_to_look_at_less(self):
        # With core.checkStat=minimal and core.trustctime=false, an edit that keeps a file's size and modification
        # time reads as clean in the checkout's index.
        source = self.commit_source()
        self.git('config', 'core.checkStat', 'minimal')
        self.git('config', 'core.trustctime', 'false')
        source.write_text('let edited = 1\n', encoding='utf-8')
        os.utime(source, (1_700_000_000, 1_700_000_000))
        self.assert_edit_found_against_the_commit()

    def test_index_whose_stat_data_matches_an_edited_file(self):
        # What an edit in the same second as the index's last update, keeping the file's size, leaves behind, and
        # what an index edited by hand can hold: stat data that matches the edited file.
        source = self.commit_source()
        source.write_text('let edited = 1\n', encoding='utf-8')
        os.utime(source, (1_700_000_000, 1_700_000_000))
        index = self.repo / '.git/index'
        data = bytearray(index.read_bytes())
        self.assertEqual((data[:4], int.from_bytes(data[4:8], 'big')), (b'DIRC', 2))
        offset, stat = 12, source.stat()
        for _ in range(int.from_bytes(data[8:12], 'big')):
            name_end = data.index(b'\0', offset + 62)
            if data[offset + 62:name_end] == b'src/App.swift':
                fields = (stat.st_ctime_ns // 10**9, stat.st_ctime_ns % 10**9, stat.st_mtime_ns // 10**9,
                          stat.st_mtime_ns % 10**9, stat.st_dev, stat.st_ino)
                for number, value in enumerate(fields):
                    data[offset + 4 * number:offset + 4 * number + 4] = (value & 0xFFFFFFFF).to_bytes(4, 'big')
                data[offset + 36:offset + 40] = stat.st_size.to_bytes(4, 'big')
            # Entries are padded with NULs to a multiple of 8 bytes, with at least one.
            offset += (name_end - offset + 8) & ~7
        data[-20:] = hashlib.sha1(data[:-20]).digest()
        index.write_bytes(data)
        self.assert_edit_found_against_the_commit()

    def watch_with_a_hook_that_reports_nothing(self):
        hook = self.repo.parent / 'fsmonitor-nothing'
        hook.write_text("#!/bin/sh\nprintf 'token\\0'\n", encoding='utf-8')
        hook.chmod(0o755)
        self.git('config', 'core.fsmonitor', str(hook))
        self.git('config', 'core.fsmonitorHookVersion', '2')
        # Twice: the first status with the hook reads every file and marks it as watched.
        self.git('status', '--porcelain')
        self.git('status', '--porcelain')

    def test_fsmonitor_hook_that_reports_nothing(self):
        source = self.commit_source()
        self.watch_with_a_hook_that_reports_nothing()
        source.write_text('let edited = 2\n', encoding='utf-8')
        self.assert_edit_found_against_the_commit()

    def test_kinds_changed_behind_an_fsmonitor_hook(self):
        # With a hook that reports nothing, git status takes every tracked path as unchanged, whatever is there.
        source = self.commit_source()
        link = self.repo / 'resources/current'
        link.parent.mkdir()
        link.symlink_to('v1')
        self.git('add', 'resources/current')
        self.git('commit', '--quiet', '-m', 'Link')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
        self.watch_with_a_hook_that_reports_nothing()
        source.unlink()
        self.assert_edit_found_against_the_commit('src/App.swift (missing, not a file)')
        source.write_text('let edited = 0\n', encoding='utf-8')
        link.unlink()
        link.symlink_to('v2')
        self.assert_edit_found_against_the_commit('resources/current (target)')
        link.unlink()
        link.symlink_to('v1')
        # A folder replaced by a link to a copy that holds one more source, the link itself ignored: the files the
        # commit has read the same through it.
        copy = self.root / 'copy'
        shutil.copytree(self.repo / 'src', copy)
        (copy / 'Extra.swift').write_text('let extra = 1\n', encoding='utf-8')
        shutil.rmtree(self.repo / 'src')
        (self.repo / 'src').symlink_to(copy)
        (self.repo / '.git/info/exclude').write_text('/src\n', encoding='utf-8')
        self.assert_edit_found_against_the_commit('src (a symbolic link, not a folder)')

    def test_paths_hashed_one_at_a_time(self):
        # git hash-object --stdin-paths unquotes a path that starts with a double quote and drops a trailing CR, and
        # a newline ends a path there.
        names = {'"quoted".txt': '"\\"quoted\\".txt"', 'notes/line\nbreak.txt': '"notes/line\\nbreak.txt"',
                 'notes/carriage\r': '"notes/carriage?"'}
        for name in names:
            path = self.repo / name
            path.parent.mkdir(exist_ok=True)
            path.write_text('original\n', encoding='utf-8')
            os.utime(path, (1_700_000_000, 1_700_000_000))
            self.git('add', '--', f':(literal){name}')
        self.git('commit', '--quiet', '-m', 'Odd names')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
        self.assert_refused(self.release(), 'sign_update is missing or not executable')
        self.git('config', 'core.checkStat', 'minimal')
        self.git('config', 'core.trustctime', 'false')
        for name, shown in names.items():
            with self.subTest(name=name):
                path = self.repo / name
                path.write_text('replaced\n', encoding='utf-8')
                os.utime(path, (1_700_000_000, 1_700_000_000))
                try:
                    self.assert_edit_found_against_the_commit(f'{shown} (content)')
                finally:
                    path.write_text('original\n', encoding='utf-8')
                    os.utime(path, (1_700_000_000, 1_700_000_000))

    def test_submodule_in_the_commit(self):
        self.git('update-index', '--add', '--cacheinfo', f'160000,{OTHER_COMMIT},vendor/Module')
        self.git('commit', '--quiet', '-m', 'Submodule')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
        # As git leaves a submodule that isn't set up.
        (self.repo / 'vendor/Module').mkdir(parents=True)
        self.assert_edit_found_against_the_commit("vendor/Module (a submodule, which a release can't hold)")

    def test_ignored_attributes_files(self):
        # An ignored .gitattributes applies to the tracked files beside and below it.
        (self.repo / '.git/info/exclude').write_text('.gitattributes\n/node_modules/\n', encoding='utf-8')
        for path in ('.gitattributes', 'scripts/.gitattributes', 'scripts/Bob"s folder/.gitattributes'):
            with self.subTest(path=path):
                attributes = self.repo / path
                attributes.parent.mkdir(parents=True, exist_ok=True)
                attributes.write_text('* filter=committed\n', encoding='utf-8')
                if '"' in path:
                    tracked = attributes.parent / 'tool.sh'
                    tracked.write_text('true\n', encoding='utf-8')
                    self.git('add', str(tracked.relative_to(self.repo)))
                    self.git('commit', '--quiet', '-m', 'Tool')
                    self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
                shown = '"scripts/Bob\\"s folder/.gitattributes"' if '"' in path else path
                try:
                    self.assert_refused(self.release(), f'these ignored .gitattributes files apply to tracked files, and could '
                                        f'set a filter that makes an edited file read as unchanged: {shown} (1 in all)')
                finally:
                    attributes.unlink()
        # Whatever the case of its name, which a case-insensitive volume ignores, and whatever git's pathspec
        # settings in the environment say.
        attributes = self.repo / 'scripts/.GitAttributes'
        attributes.write_text('* filter=committed\n', encoding='utf-8')
        self.assert_refused(self.release(), 'these ignored .gitattributes files apply to tracked files, and could set a '
                            'filter that makes an edited file read as unchanged: scripts/.GitAttributes (1 in all)')
        attributes.unlink()
        attributes = self.repo / 'scripts/.gitattributes'
        attributes.write_text('* filter=committed\n', encoding='utf-8')
        for setting in ('GIT_LITERAL_PATHSPECS', 'GIT_GLOB_PATHSPECS', 'GIT_NOGLOB_PATHSPECS', 'GIT_ICASE_PATHSPECS'):
            with self.subTest(setting=setting):
                self.env[setting] = '1'
                try:
                    self.assert_refused(self.release(), 'these ignored .gitattributes files apply to tracked files, and '
                                        'could set a filter that makes an edited file read as unchanged: '
                                        'scripts/.gitattributes (1 in all)')
                finally:
                    del self.env[setting]
        attributes.unlink()
        # One in a folder whose name holds pattern characters, read as the name it is.
        folder = self.repo / 'tools/a*?[X]b'
        folder.mkdir(parents=True)
        (folder / 'tool.sh').write_text('true\n', encoding='utf-8')
        self.git('add', '--', ':(literal)tools/a*?[X]b/tool.sh')
        self.git('commit', '--quiet', '-m', 'Tool')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
        (folder / '.gitattributes').write_text('* filter=committed\n', encoding='utf-8')
        self.assert_refused(self.release(), 'these ignored .gitattributes files apply to tracked files, and could set a '
                            'filter that makes an edited file read as unchanged: tools/a*?[X]b/.gitattributes (1 in all)')
        (folder / '.gitattributes').unlink()
        # One in a folder whose name starts with a colon, which git would otherwise read as pathspec magic.
        folder = self.repo / ':colon'
        folder.mkdir()
        (folder / 'tool.sh').write_text('true\n', encoding='utf-8')
        self.git('add', '--', ':(literal):colon/tool.sh')
        self.git('commit', '--quiet', '-m', 'Tool')
        self.refs.write_text(f'{self.git("rev-parse", "HEAD").stdout.strip()}\trefs/heads/main\n', encoding='utf-8')
        (folder / '.gitattributes').write_text('* filter=committed\n', encoding='utf-8')
        self.assert_refused(self.release(), 'these ignored .gitattributes files apply to tracked files, and could set a '
                            'filter that makes an edited file read as unchanged: :colon/.gitattributes (1 in all)')
        (folder / '.gitattributes').unlink()
        # Not one below which nothing is tracked, as in npm packages.
        packaged = self.repo / 'node_modules/package/.gitattributes'
        packaged.parent.mkdir(parents=True)
        packaged.write_text('* filter=committed\n', encoding='utf-8')
        self.assert_refused(self.release(), 'sign_update is missing or not executable')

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
        self.prepare_build()
        later = self.later_commit_with_a_rename()
        self.write_tool('xcodebuild', r'''
while [ "$1" != -derivedDataPath ]; do shift; done
mkdir -p "$2/Build/Products/Release/Kycle.app"
"$REAL_GIT" -C "$FIXTURE/repo" reset --quiet --hard "$(cat "$FIXTURE/head-moves-to")"
''')
        self.assert_head_moved(self.release(), later)

    def test_head_moves_during_the_upload(self):
        later = self.later_commit_with_a_rename()
        self.simulate_verified_build()
        result = self.release('--publish')
        self.assert_head_moved(result, later)
        self.assert_note(result, pending_note(1001))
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
        self.assert_note(result, pending_note(1001))
        self.assertFalse((self.repo / 'build/release/lock').exists())
        self.assertEqual(self.github_calls(), DRAFT_CALLS)

    def test_draft_creation_fails(self):
        self.simulate_verified_build()
        (self.root / 'create-fails').touch()
        result = self.release('--publish')
        self.assert_refused(result, 'HTTP 502: Bad Gateway')
        self.assert_note(result, pending_note())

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
        self.assert_note(result, pending_note(1001))
        self.assertFalse((self.repo / 'build/release/lock').exists())

    def test_interrupted_while_checking_the_draft(self):
        self.simulate_verified_build()
        self.signal_at('draft-assets', 'INT')
        result = self.release('--publish')
        self.assertEqual(result.returncode, 130, result.stderr)
        self.assert_note(result, pending_note(1001))
        self.assertNotIn('api PATCH releases/1001', self.github_calls())

    def test_hung_up_while_checking_the_draft(self):
        self.simulate_verified_build()
        self.signal_at('draft-assets', 'HUP')
        result = self.release('--publish')
        self.assertEqual(result.returncode, 129, result.stderr)
        self.assert_note(result, pending_note(1001))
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
        (self.root / 'second-draft').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'GitHub should list only the draft just created for {TAG}, but lists: 1001 true;1002 true')
        self.assert_note(result, inspect_note(f"GitHub lists more than one draft for {TAG}, and this run can't tell which "
                                              'one it created.'))
        self.assertNotIn('delete that draft', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:4])

    def test_listing_shows_a_published_release_for_the_tag(self):
        self.simulate_verified_build()
        (self.root / 'published-twin').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'GitHub should list only the draft just created for {TAG}, but lists: 1001 true;1002 false')
        self.assert_note(result, LISTED_PUBLIC_NOTE)
        self.assertNotIn('delete', result.stderr)

    def test_leftover_draft(self):
        self.simulate_verified_build()
        self.add_release(900, draft=True)
        self.assert_refused(self.release('--publish'), f'GitHub already has a draft for {TAG}')
        self.assertEqual(self.github_calls(), LOOKUP_CALLS)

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
        self.assert_note(result, inspect_note('GitHub no longer shows the draft this run created, release 1001, as a draft '
                                              f"for {TAG} (it shows 'true v9.9.9')."))
        self.assertNotIn('delete that draft', result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:5])

    def test_draft_has_an_extra_asset(self):
        self.simulate_verified_build()
        (self.root / 'extra-asset').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'the draft for {TAG} does not have exactly the expected assets, {ASSETS[0]} and '
                            f'appcast.xml (GitHub lists: {ASSETS[0]}, appcast.xml, extra.txt)')
        self.assert_note(result, pending_note(1001))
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
        self.assert_note(result, pending_note(1001))
        self.assertEqual(self.github_calls(), DRAFT_CALLS[:6])

    def test_published_release_has_an_extra_asset(self):
        self.simulate_verified_build()
        (self.root / 'extra-asset-after-publishing').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'the published release {TAG} does not have exactly the expected assets, {ASSETS[0]} '
                            f'and appcast.xml (GitHub lists: {ASSETS[0]}, appcast.xml, extra.txt)')
        self.assertIn(PUBLIC, result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS[:2])

    def test_published_asset_cannot_be_downloaded(self):
        self.simulate_verified_build()
        (self.root / 'download-fails').write_text('published', encoding='utf-8')
        result = self.release('--publish')
        self.assert_refused(result, f'could not download {ASSETS[0]} from the published release {TAG}')
        self.assertIn(PUBLIC, result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS[:3])

    def test_new_tag_did_not_appear(self):
        self.simulate_verified_build()
        (self.root / 'tag-not-created').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'origin has no tag {TAG} at {self.commit} just before publishing')
        self.assert_note(result, pending_note(1001, self.commit))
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
        self.assert_note(result, sent_note(self.commit))
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS[:2])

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
        self.assert_note(result, pending_note(1001, self.commit))
        self.assertNotIn('api PATCH releases/1001', self.github_calls())

    def test_publishing_loses_its_answer_but_the_release_is_public(self):
        self.simulate_verified_build()
        (self.root / 'publish-response-lost').touch()
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f'gh reported an error, but GitHub shows {TAG} as published; checking it as usual', result.stdout)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS)

    def test_publishing_fails_and_github_cannot_be_asked(self):
        self.simulate_verified_build()
        (self.root / 'offline-after-publishing').touch()
        result = self.release('--publish')
        self.assert_refused(result, f'could not tell whether {TAG} is now public')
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
        self.assertEqual(self.github_calls(), DRAFT_CALLS + ['api POST git/refs'] + PUBLISHED_CALLS[:2])

    def test_still_a_draft_under_another_tag_after_publishing(self):
        self.simulate_verified_build()
        (self.root / 'renamed-on-publish').touch()
        (self.root / 'unpublished').touch()
        result = self.release('--publish')
        self.assert_refused(result, f"after the request to publish {TAG}, GitHub shows release 1001 as 'true v1.1.1', "
                            f'not as published for {TAG}')
        self.assert_note(result, inspect_note(f'A request to publish release 1001 as {TAG} was sent, and GitHub may still '
                                              f"apply it, but it no longer shows the release as a draft for {TAG} (it shows "
                                              "'true v1.1.1').", self.commit))
        self.assertNotIn('delete it', result.stderr)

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
        self.assert_note(result, pending_note(1001))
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
        self.assert_note(result, pending_note(1001))
        self.assertEqual(self.github_calls(), DRAFT_CALLS)

    def test_verified_draft_can_use_existing_matching_tag(self):
        self.simulate_verified_build()
        with self.refs.open('a', encoding='utf-8') as refs:
            refs.write(f'{self.commit}\trefs/tags/{TAG}\n')
        result = self.release('--publish')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.github_calls(), DRAFT_CALLS + PUBLISHED_CALLS)


if __name__ == '__main__':
    unittest.main()
