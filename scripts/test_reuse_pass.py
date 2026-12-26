#!/usr/bin/env python3
"""Checks when scripts/reuse_pass.py runs a command and when it reuses a recorded pass."""

import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest

SCRIPT = Path(__file__).resolve().with_name('reuse_pass.py')


class ReusePassTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix='kycle-reuse-pass-')
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.repo = self.root / 'repo'
        self.git('init', '-q', str(self.repo), cwd=self.root)
        (self.repo / 'input').write_text('one', encoding='utf-8')

    def git(self, *arguments, cwd=None):
        environment = {name: value for name, value in os.environ.items() if not name.startswith('GIT_')}
        subprocess.run(('git', '-c', 'user.name=t', '-c', 'user.email=t@example.com', *arguments), cwd=cwd or self.repo,
                       env=environment | {'GIT_CONFIG_GLOBAL': '/dev/null'}, check=True, capture_output=True)

    def run_it(self, body='', cwd=None, **environment):
        """Runs a command that counts itself, then does body. Returns the exit status and how often it has run so far."""
        count = self.root / 'count'
        command = f'echo x >> "{count}"; {body or ":"}'
        inherited = {name: value for name, value in os.environ.items() if not name.startswith(('GIT_', 'KYCLE_'))}
        self.result = subprocess.run((sys.executable, str(SCRIPT), 'input', '--', 'bash', '-c', command), cwd=cwd or self.repo,
                                     env=inherited | environment, capture_output=True, text=True)
        return self.result.returncode, len(count.read_text(encoding='utf-8').splitlines())

    def test_a_pass_is_reused_and_says_so(self):
        self.assertEqual(self.run_it(), (0, 1))
        self.assertEqual(self.run_it(), (0, 1))
        self.assertIn('not run again', self.result.stdout)

    def test_a_changed_file_runs_it_again(self):
        self.run_it()
        (self.repo / 'input').write_text('two', encoding='utf-8')
        self.assertEqual(self.run_it(), (0, 2))
        (self.repo / 'input').write_text('one', encoding='utf-8')
        self.assertEqual(self.run_it(), (0, 2))

    def test_a_failure_is_returned_and_never_recorded(self):
        self.assertEqual(self.run_it('exit 3'), (3, 1))
        self.assertEqual(self.run_it('exit 3'), (3, 2))

    def test_a_file_changed_during_the_run_is_not_recorded(self):
        change = 'echo changed > input'
        self.assertEqual(self.run_it(change), (0, 1))
        (self.repo / 'input').write_text('one', encoding='utf-8')
        self.assertEqual(self.run_it(change), (0, 2))

    def test_another_locale_runs_it_again(self):
        self.run_it(LC_ALL='C')
        self.assertEqual(self.run_it(LC_ALL='en_US.UTF-8'), (0, 2))

    def test_another_tool_runs_it_again_but_another_path_to_the_same_tools_does_not(self):
        self.run_it()
        tools = self.root / 'bin'
        tools.mkdir()
        path = f'{tools}:{os.environ["PATH"]}'
        self.assertEqual(self.run_it(PATH=path), (0, 1))
        (tools / 'jq').write_text('#!/bin/sh\n', encoding='utf-8')
        (tools / 'jq').chmod(0o755)
        self.assertEqual(self.run_it(PATH=path), (0, 2))

    def test_the_override_runs_it_again(self):
        self.run_it()
        self.assertEqual(self.run_it(KYCLE_RUN_ALL_TESTS='1'), (0, 2))

    def test_an_interrupted_command_cleans_up_before_the_helper_returns(self):
        """Ctrl-C signals the whole process group, `kill` only the helper. The command gets longer to clean up than the
        quarter of a second subprocess.call would give it."""
        body = 'trap "sleep 0.5; touch cleaned; exit 9" INT TERM; touch started; while :; do sleep 0.05; done'
        for number, everyone in ((signal.SIGINT, True), (signal.SIGTERM, False)):
            with self.subTest(number):
                for name in ('started', 'cleaned'):
                    (self.repo / name).unlink(missing_ok=True)
                process = subprocess.Popen((sys.executable, str(SCRIPT), 'input', '--', 'bash', '-c', body), cwd=self.repo, start_new_session=True)
                deadline = time.monotonic() + 30
                while not (self.repo / 'started').exists() and time.monotonic() < deadline:
                    time.sleep(0.02)
                (os.killpg if everyone else os.kill)(process.pid, number)
                self.assertEqual(process.wait(30), 9)
                self.assertTrue((self.repo / 'cleaned').exists())

    def test_a_missing_file_is_an_error(self):
        (self.repo / 'input').unlink()
        result = subprocess.run((sys.executable, str(SCRIPT), 'input', '--', 'true'), cwd=self.repo, capture_output=True)
        self.assertNotEqual(result.returncode, 0)

    def test_another_worktree_reuses_the_pass(self):
        self.git('add', 'input')
        self.git('commit', '-qm', 'input')
        self.run_it()
        self.git('worktree', 'add', '-q', str(self.root / 'other'))
        self.assertEqual(self.run_it(cwd=self.root / 'other'), (0, 1))


if __name__ == '__main__':
    unittest.main()
