#!/usr/bin/env python3
"""Keeps this Mac's Kycle builds and benchmarks from competing for its cores, whichever worktree or agent starts them.

  build_slots.py build -- COMMAND...     waits for one of the build slots, then runs the command
  build_slots.py measure -- COMMAND...   waits until no build or other measurement runs, and holds the rest back meanwhile

ai/build.sh, ai/test.sh and ai/bench.sh already take their slots; use this for a direct xcodebuild or a timing of your
own. The slots are file locks, so the system frees them when their holder ends, however it ends. Whoever waits first is
served first or nearly so: one process at a time looks for a free slot, and the others wait behind it.

KYCLE_BUILD_SLOTS sets the number of build slots (default: one per 6 cores, at least 1); 0 turns the waiting off. A clean
Debug build of the app keeps about 3 cores busy on average, and every core for short stretches.
"""

import contextlib
import fcntl
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

FOLDER = Path(os.environ.get('KYCLE_SLOT_FOLDER') or Path.home() / 'Library/Caches/kycle-build-slots')
# Set for what runs in a slot, so that a script which takes a slot can call another one that does.
HELD = 'KYCLE_SLOT_HELD'
# How often the process at the head of the queue looks again. flock can't wait for whichever of several files is free first.
LOOK_AGAIN = 0.2


def slot_count():
    value = os.environ.get('KYCLE_BUILD_SLOTS', '')
    if value and not (value.isascii() and value.isdigit()):
        raise SystemExit(f'KYCLE_BUILD_SLOTS must be a whole number, not {value!r}')
    return int(value) if value else max(1, (os.cpu_count() or 1) // 6)


def take_one(slots):
    while True:
        for slot in slots:
            try:
                fcntl.flock(slot, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return
            except BlockingIOError:
                pass
        time.sleep(LOOK_AGAIN)


@contextlib.contextmanager
def held(kind):
    """Holds a build slot, or for 'measure' all of them, while the body runs."""
    count, outer = slot_count(), os.environ.get(HELD)
    if kind == 'measure' and outer == 'build':
        raise SystemExit('build_slots.py: a measurement inside a build slot would share the Mac with other builds')
    if count == 0 or outer:
        yield
        return
    started = time.monotonic()
    with contextlib.ExitStack() as files:
        try:
            FOLDER.mkdir(parents=True, exist_ok=True)
            slots = [files.enter_context(open(FOLDER / f'slot-{number}', 'w')) for number in range(count)]
            queue = files.enter_context(open(FOLDER / 'queue', 'w'))
        except OSError as error:
            # A sandboxed shell may not write there. Its build still has to run.
            print(f'[slot] not limited: {error}', file=sys.stderr, flush=True)
            yield
            return
        fcntl.flock(queue, fcntl.LOCK_EX)
        if kind == 'measure':
            for slot in slots:
                fcntl.flock(slot, fcntl.LOCK_EX)
        else:
            take_one(slots)
        fcntl.flock(queue, fcntl.LOCK_UN)
        waited = time.monotonic() - started
        if waited >= 1:
            print(f'[slot] waited {waited:.0f} s to {kind}', file=sys.stderr, flush=True)
        os.environ[HELD] = kind
        try:
            yield
        finally:
            del os.environ[HELD]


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
    if len(arguments) < 3 or arguments[0] not in ('build', 'measure') or arguments[1] != '--':
        raise SystemExit(__doc__)
    with held(arguments[0]):
        return run(arguments[2:])


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
