#!/usr/bin/env python3
"""Runs a test command, unless it already passed on this Mac with exactly the same inputs.

  reuse_pass.py FILE... -- COMMAND...

The inputs are the command, the content of each FILE, the macOS and Python versions, the programs TOOLS resolves to and
the environment variables in ENVIRONMENT. PATH itself is not one: agents' shells each put a folder of their own in it.
A pass is recorded in the repository's git folder, which all its worktrees share, so a new worktree reuses it too. A
failure is never recorded, nor is a pass whose files changed while the command ran.

KYCLE_RUN_ALL_TESTS=1 runs the command whatever is recorded. CI calls the tests directly and never reuses a pass.
"""

import hashlib
import os
from pathlib import Path
import platform
import shutil
import signal
import subprocess
import sys
import time

# What scripts/release.sh and its tests run, apart from the tools the tests replace with fakes. `rm` is left out: Claude
# Code puts a wrapper for it on PATH, a different file for each session.
TOOLS = ('awk', 'bash', 'cmp', 'cp', 'cut', 'date', 'diff', 'find', 'git', 'jq', 'mktemp', 'mv', 'sed', 'shasum', 'sort',
         'stat', 'tar', 'tr', 'wc')
ENVIRONMENT = ('LANG', 'LC_ALL', 'LC_CTYPE', 'RELEASE_TEST_TIMEOUT', 'RELEASE_TEST_WORKERS')


def tool_identity(name):
    path = shutil.which(name)
    if path is None:
        return f'{name}: missing'
    status = os.stat(path)
    return f'{name}: {os.path.realpath(path)} {status.st_size} {status.st_mtime_ns}'


def git_version():
    """/usr/bin/git only starts the git of the selected Xcode, so the file alone doesn't tell which git runs."""
    return subprocess.run(('git', '--version'), capture_output=True, text=True, check=True).stdout


def fingerprint(files, command):
    parts = [*command, sys.version, platform.mac_ver()[0], git_version(), *map(tool_identity, TOOLS)]
    parts += [f'{name}={os.environ.get(name)}' for name in ENVIRONMENT]
    for file in files:
        parts += [file, hashlib.sha256(Path(file).read_bytes()).hexdigest()]
    return hashlib.sha256('\0'.join(parts).encode(errors='surrogateescape')).hexdigest()


def passes_folder():
    common = subprocess.run(('git', 'rev-parse', '--git-common-dir'), capture_output=True, text=True, check=True).stdout.strip()
    return Path(common).resolve() / 'kycle-test-passes'


def run(command):
    """Runs the command to its end and returns its exit status. Ctrl-C reaches the command too, which may have processes
    of its own to stop, so it is left to end by itself. A SIGTERM comes to this process alone, so it is passed on, also
    when it arrives while the command is being started."""
    process, terminated = None, False

    def pass_on(*_):
        nonlocal terminated
        terminated = True
        if process:
            process.terminate()
    signal.signal(signal.SIGINT, lambda *_: None)
    signal.signal(signal.SIGTERM, pass_on)
    process = subprocess.Popen(command)
    if terminated:
        process.terminate()
    status = process.wait()
    return 128 - status if status < 0 else status


def main(arguments):
    if '--' not in arguments[1:] or arguments[-1] == '--':
        raise SystemExit(__doc__)
    split = arguments.index('--')
    files, command = arguments[:split], arguments[split + 1:]
    before = fingerprint(files, command)
    record = passes_folder() / before
    if record.exists() and os.environ.get('KYCLE_RUN_ALL_TESTS') != '1':
        print(f'{" ".join(command)}: passed with these same files on {record.read_text(encoding="utf-8").strip()}; not run again '
              '(KYCLE_RUN_ALL_TESTS=1 runs it)')
        return 0
    status = run(command)
    if status == 0 and fingerprint(files, command) == before:
        record.parent.mkdir(exist_ok=True)
        record.write_text(time.strftime('%Y-%m-%d %H:%M') + '\n', encoding='utf-8')
    return status


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
