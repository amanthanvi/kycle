#!/usr/bin/env python3
"""Drives scripts/parallel_unittest.py against small throwaway test modules and checks its exit status and report."""

import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest

SCRIPTS = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPTS))
import parallel_unittest
HEADER = f'''import os, subprocess, sys, time, unittest
sys.path.insert(0, {str(SCRIPTS)!r})
import parallel_unittest
'''
FOOTER = '''
if __name__ == '__main__':
    parallel_unittest.main(__file__)
'''
TIMEOUT = 4


def run_module(directory, body, timeout='60', limit=30, python_flags=()):
    module = directory / 'example_tests.py'
    module.write_text(HEADER + textwrap.dedent(body) + FOOTER, encoding='utf-8')
    env = {**{name: value for name, value in os.environ.items() if name != 'PYTHONUNBUFFERED'}, 'RELEASE_TEST_TIMEOUT': timeout, 'RELEASE_TEST_WORKERS': '4', 'TMPDIR': str(directory)}
    return subprocess.run([sys.executable, *python_flags, str(module)], cwd=directory, env=env, stdin=subprocess.DEVNULL, capture_output=True,
                          text=True, timeout=limit)


def kill_pid_files(directory):
    for pid_file in directory.glob('*.pid'):
        try:
            os.kill(int(pid_file.read_text()), signal.SIGKILL)
        except (ValueError, ProcessLookupError):
            pass


class TimedOutRun:
    """One run of tests that all outlive TIMEOUT, shared by the tests that check what the runner does to a timed-out test.

    Each test calls reached(name) once it has done what its check relies on: a marker file appears only then, and a pid file
    holds the pid of any child it started. A check first asserts its marker, so a test killed before it got there fails the check
    instead of passing it. TIMEOUT only has to be far longer than starting an interpreter, not to race anything.
    """
    BODY = '''
        DIRECTORY = %r
        def reached(name):
            open(DIRECTORY + "/" + name + ".tmp", "w").close()
            os.replace(DIRECTORY + "/" + name + ".tmp", DIRECTORY + "/" + name + ".reached")
        def start_child(name, **options):
            child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"], **options)
            open(DIRECTORY + "/" + name + ".pid", "w").write(str(child.pid))
        class T(unittest.TestCase):
            def test_slow(self):
                reached("slow")
                time.sleep(60)
            def test_held(self):
                start_child("held", start_new_session=True)
                reached("held")
                time.sleep(60)
            def test_session(self):
                start_child("session")
                reached("session")
                time.sleep(60)
            def test_printed(self):
                print("printed-before-the-timeout")
                reached("printed")
                time.sleep(60)
        '''

    def __init__(self, directory):
        self.directory = directory
        self.result = run_module(directory, self.BODY % str(directory), timeout=str(TIMEOUT), limit=60, python_flags=['-W', 'always::ResourceWarning'])

    def reached(self, name):
        return (self.directory / f'{name}.reached').exists()


class ParallelUnittestTests(unittest.TestCase):
    timed_out_run = None

    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory()
        cls.addClassCleanup(directory.cleanup)
        cls.addClassCleanup(kill_pid_files, Path(directory.name))
        cls.timed_out_run = TimedOutRun(Path(directory.name))

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)

    def run_module(self, body):
        return run_module(self.directory, body)

    def assert_counts(self, result, ran, passed, skipped, failed, missing=0):
        self.assertIn(f'Ran {ran} tests in', result.stdout.replace(f'of {ran} ', ''), result.stdout)
        self.assertRegex(result.stdout, rf'{passed} passed, {skipped} skipped, {failed} failed, {missing} did not run\n')

    def test_passing_tests_exit_zero(self):
        result = self.run_module('''
            class T(unittest.TestCase):
                def test_a(self): pass
                def test_b(self): self.assertEqual(1, 1)
            ''')
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assert_counts(result, 2, 2, 0, 0)

    def test_a_test_that_does_not_pass_fails_the_run_and_is_named(self):
        causes = {
            'a failing test': 'def test_x(self): self.fail("nope")',
            'an erroring test': 'def test_x(self): raise ValueError("nope")',
            'a setUpClass that raises': 'def test_x(self): pass\n@classmethod\ndef setUpClass(cls): raise ValueError("nope")',
            'a test that exits with status 0': 'def test_x(self): os._exit(0)',
            'a test killed by a signal': 'def test_x(self): os.kill(os.getpid(), 9)',
            'an expected failure': '@unittest.expectedFailure\ndef test_x(self): self.fail("nope")',
            'an unexpected success': '@unittest.expectedFailure\ndef test_x(self): pass',
        }
        for cause, test in causes.items():
            with self.subTest(cause):
                result = self.run_module('class T(unittest.TestCase):\n' + textwrap.indent(test, '    ') + '\n')
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn('FAILED T.test_x:', result.stdout)
                self.assertIn('  not ok: T.test_x', result.stdout)
                self.assert_counts(result, 1, 0, 0, 1)

    def test_a_module_with_no_tests_fails_the_run(self):
        result = self.run_module('class NotATest: pass\n')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('no tests were discovered', result.stderr)

    def test_a_test_that_outlives_the_timeout_fails_the_run_and_is_named(self):
        result = self.timed_out_run.result
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(f'FAILED T.test_slow: timed out after {TIMEOUT} s, killed', result.stdout)
        self.assert_counts(result, 4, 0, 0, 4)

    def test_a_timed_out_test_whose_child_keeps_the_output_open_still_ends_the_run_with_nothing_left_unreaped_or_open(self):
        self.assertTrue(self.timed_out_run.reached('held'), self.timed_out_run.result.stdout)
        self.assertEqual(self.timed_out_run.result.returncode, 1, self.timed_out_run.result.stdout)
        self.assertIn(f'FAILED T.test_held: timed out after {TIMEOUT} s, killed', self.timed_out_run.result.stdout)
        self.assertNotIn('ResourceWarning', self.timed_out_run.result.stderr)

    def test_a_timed_out_test_is_killed_with_the_children_in_its_session(self):
        self.assertTrue(self.timed_out_run.reached('session'), self.timed_out_run.result.stdout)
        self.assertTrue(self.is_gone(int((self.timed_out_run.directory / 'session.pid').read_text())), 'the child of the timed-out test is still running')

    def is_gone(self, pid):
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                return True
            time.sleep(0.05)
        return False

    def test_what_a_timed_out_test_printed_before_the_timeout_is_in_the_failure_output(self):
        self.assertTrue(self.timed_out_run.reached('printed'), self.timed_out_run.result.stdout)
        self.assertRegex(self.timed_out_run.result.stdout, rf'FAILED T.test_printed: timed out after {TIMEOUT} s, killed\n-+\n(?s:.*)printed-before-the-timeout')

    def test_output_after_kill_returns_what_was_printed_when_a_surviving_child_holds_the_pipe_and_does_not_wait_for_it(self):
        pid_file = self.directory / 'holder.pid'
        script = (f'import os, subprocess, sys, time\n'
                  f'print("first-line", flush=True)\nsys.stdout.buffer.write(b"bad-byte-\\xff\\n")\nprint("last-line", flush=True)\n'
                  f'child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(30)"], start_new_session=True)\n'
                  f'open({str(pid_file)!r} + ".tmp", "w").write(str(child.pid))\nos.replace({str(pid_file)!r} + ".tmp", {str(pid_file)!r})\ntime.sleep(60)\n')
        process = subprocess.Popen([sys.executable, '-c', script], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                   text=True, errors='replace', start_new_session=True)
        self.addCleanup(self.end_process, process)
        self.addCleanup(kill_pid_files, self.directory)
        deadline = time.monotonic() + 30
        while not pid_file.exists() and time.monotonic() < deadline:
            time.sleep(0.05)
        self.assertTrue(pid_file.exists(), 'the test process never started its child')
        child_pid = int(pid_file.read_text())
        parallel_unittest.kill_group(process)
        wait = parallel_unittest.KILLED_OUTPUT_WAIT
        started = time.monotonic()
        output = parallel_unittest.output_after_kill(process)
        elapsed = time.monotonic() - started
        os.kill(child_pid, 0)
        self.assertLessEqual(wait, 3, 'the wait for a killed test\'s output is meant to be short')
        self.assertLess(elapsed, wait + 3, 'output_after_kill waited for the surviving child, which holds the pipe for 30 s')
        self.assertEqual(output.splitlines(), ['first-line', 'bad-byte-\ufffd', 'last-line'])
        self.assertIsNotNone(process.returncode, 'output_after_kill did not reap the killed process')
        self.assertTrue(process.stdout.closed)

    def end_process(self, process):
        parallel_unittest.kill_group(process)
        process.wait()
        process.stdout.close()

    def test_a_test_that_prints_before_skipping_is_reported_skipped_with_its_reason(self):
        result = self.run_module('''
            class T(unittest.TestCase):
                def test_x(self):
                    print("printed first")
                    self.skipTest("no display")
            ''')
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn('  skipped: T.test_x (no display)', result.stdout)

    def test_each_test_has_a_temporary_directory_of_its_own_that_is_gone_after_the_run(self):
        result = self.run_module(f'''
            class T(unittest.TestCase):
                def record(self, name):
                    folder = os.environ["TMPDIR"]
                    with open(os.path.join(folder, "probe"), "w") as probe:
                        probe.write("x")
                    open({str(self.directory)!r} + "/" + name, "w").write(folder + "\\n" + str(os.path.isdir(folder)))
                def test_a(self): self.record("a")
                def test_b(self): self.record("b")
            ''')
        self.assertEqual(result.returncode, 0, result.stdout)
        recorded = [(self.directory / name).read_text().split('\n') for name in ('a', 'b')]
        folders = [folder for folder, _ in recorded]
        self.assertNotEqual(folders[0], folders[1])
        self.assertEqual([existed for _, existed in recorded], ['True', 'True'], 'the directory did not exist, or could not be written to, while its test ran')
        for folder in folders:
            self.assertFalse(os.path.exists(folder), folder)
            self.assertFalse(os.path.exists(os.path.dirname(folder)), folder)

    def test_a_skipped_test_passes_the_run_and_is_reported_with_its_reason(self):
        result = self.run_module('''
            class T(unittest.TestCase):
                def test_ok(self): pass
                @unittest.skip("no display")
                def test_skipped(self): pass
            ''')
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assert_counts(result, 2, 1, 1, 0)
        self.assertIn('  skipped: T.test_skipped (no display)', result.stdout)

    def test_one_test_skipping_in_several_subtests_is_a_skip(self):
        result = self.run_module('''
            class T(unittest.TestCase):
                def test_each(self):
                    for number in (1, 2, 3):
                        with self.subTest(number=number):
                            self.skipTest("no display")
            ''')
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assert_counts(result, 1, 0, 1, 0)
        self.assertIn('  skipped: T.test_each (no display)', result.stdout)

    def test_every_discovered_test_is_counted(self):
        result = self.run_module('''
            class First(unittest.TestCase):
                def test_ok(self): pass
                def test_bad(self): self.fail("nope")
            class Second(unittest.TestCase):
                def test_ok(self): pass
                @unittest.skip("later")
                def test_skipped(self): pass
                def test_dies(self): os._exit(0)
            ''')
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assert_counts(result, 5, 2, 1, 2)
        self.assertEqual(re.findall(r'^FAILED (\S+):', result.stdout, re.MULTILINE), ['First.test_bad', 'Second.test_dies'])


if __name__ == '__main__':
    unittest.main()
