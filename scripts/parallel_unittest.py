"""Runs each test of a unittest file in its own process, several at a time, and fails on anything but a pass or a skip.

A test file calls main(__file__) where unittest.main() would go. With a test named on the command line
(or any unittest option) it is unittest.main() as before; with none, every test the file defines runs in parallel.
Each test is `python3 -u <file> -v <Class.test>` (unbuffered, so what it printed survives a kill) in a session of its own, with a TMPDIR of its own, so that a test that
hangs or dies is killed with what it started and leaves nothing behind.

A test that skips itself (unittest prints "OK (skipped=N)", N > 0) does not fail the run; it is counted and listed with its reason.
Failing, erroring, killed, hung and unrun tests, expected failures and unexpected successes all fail it.

RELEASE_TEST_WORKERS sets the number of processes (default: the CPU count, at most 8; 1 runs the tests one at a time).
RELEASE_TEST_TIMEOUT sets the seconds a single test may take (default 600).
"""

import concurrent.futures
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest


KILLED_OUTPUT_WAIT = 2


def environment_number(name, default):
    value = os.environ.get(name, str(default))
    if not (value.isascii() and value.isdigit()) or int(value) < 1:
        raise SystemExit(f'{name} must be a whole number of at least 1, not {value!r}')
    return int(value)


def discovered_tests(module):
    """The names (Class.test) of the tests the module defines, from unittest's own loader."""
    names = []
    pending = [unittest.defaultTestLoader.loadTestsFromModule(module)]
    while pending:
        for test in pending.pop():
            if isinstance(test, unittest.TestSuite):
                pending.append(test)
            else:
                names.append(test.id().split('.', 1)[1])
    return sorted(names)


def verdict(returncode, output):
    """unittest's own verdict on a single test: 'passed' or 'skipped' if it ran once and ended OK or OK (skipped=N), else None."""
    lines = output.strip().splitlines()
    if returncode != 0 or 'Ran 1 test in' not in output:
        return None
    last = lines[-1] if lines else ''
    return 'passed' if last == 'OK' else 'skipped' if re.fullmatch(r'OK \(skipped=[1-9]\d*\)', last) else None


def skip_reason(output):
    """The reason unittest's verbose line gives for a skipped test, or '' if it printed none. What the test printed first may sit between the '... ' and the word skipped."""
    match = re.search(r"^(?:.*\.\.\. )?skipped '(.*)'$", output, re.MULTILINE)
    return match.group(1) if match else ''


def run_one(path, name, timeout, scratch, running):
    """Returns (name, "passed", "skipped" or "failed", why it did not pass or its skip reason, its output)."""
    folder = tempfile.mkdtemp(dir=scratch)
    process = subprocess.Popen([sys.executable, '-u', path, '-v', name], env={**os.environ, 'TMPDIR': folder}, stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace',
                               start_new_session=True)
    running.add(process)
    try:
        output, _ = process.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        kill_group(process)
        return name, 'failed', f'timed out after {timeout} s, killed', output_after_kill(process)
    finally:
        kill_group(process)
        running.discard(process)
    outcome = verdict(process.returncode, output)
    if outcome:
        return name, outcome, skip_reason(output) if outcome == 'skipped' else '', output
    if process.returncode < 0:
        return name, 'failed', f'its process was killed by signal {-process.returncode}', output
    if process.returncode == 0:
        return name, 'failed', 'it did not end in OK or OK (skipped=N) (it expected to fail, or ran no test)', output
    return name, 'failed', f'exit status {process.returncode}', output


def output_after_kill(process):
    """What the test printed. A child it started in a session of its own can hold the pipe open past the kill, so the wait is bounded; the pipe is then closed and the killed process reaped."""
    try:
        return process.communicate(timeout=KILLED_OUTPUT_WAIT)[0]
    except subprocess.TimeoutExpired as late:
        process.stdout.close()
        process.wait()
        return late.output.decode(errors='replace') if isinstance(late.output, bytes) else late.output or ''


def kill_group(process):
    """Ends whatever the test left running in its session; harmless once there is none."""
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):
        pass


def run_all(path, names):
    workers = environment_number('RELEASE_TEST_WORKERS', min(os.cpu_count() or 1, 8))
    timeout = environment_number('RELEASE_TEST_TIMEOUT', 600)
    started = time.monotonic()
    scratch = tempfile.mkdtemp(prefix='parallel-unittest-')
    results, running = {}, set()
    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
            futures = [pool.submit(run_one, path, name, timeout, scratch, running) for name in names]
            try:
                for future in concurrent.futures.as_completed(futures):
                    name, outcome, why, output = future.result()
                    results[name] = (outcome, why, output)
                    print({'passed': '.', 'skipped': 's'}.get(outcome, 'F'), end='', flush=True)
            except BaseException:
                for future in futures:
                    future.cancel()
                for process in list(running):
                    kill_group(process)
                raise
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
    failed = sorted(name for name, (outcome, _, _) in results.items() if outcome == 'failed')
    skipped = sorted(name for name, (outcome, _, _) in results.items() if outcome == 'skipped')
    missing = sorted(set(names) - set(results))
    print()
    for name in failed:
        print(f'\n{"=" * 70}\nFAILED {name}: {results[name][1]}\n{"-" * 70}\n{results[name][2]}')
    passed = len(results) - len(failed) - len(skipped)
    print(f'\nRan {len(results)} of {len(names)} tests in {time.monotonic() - started:.1f} s with {workers} workers: '
          f'{passed} passed, {len(skipped)} skipped, {len(failed)} failed, {len(missing)} did not run')
    for name in skipped:
        print(f'  skipped: {name}' + (f' ({results[name][1]})' if results[name][1] else ''))
    for name in failed + missing:
        print(f'  not ok: {name}')
    return 0 if passed + len(skipped) == len(names) and not missing else 1


def main(path):
    if len(sys.argv) > 1:
        return unittest.main()
    names = discovered_tests(sys.modules['__main__'])
    if not names:
        raise SystemExit('no tests were discovered')
    sys.exit(run_all(path, names))
