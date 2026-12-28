#!/usr/bin/env python3
"""Runs scripts/build_slots.py in several processes and checks which of them overlap."""

import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest

SCRIPT = Path(__file__).resolve().with_name('build_slots.py')
PATIENCE = 30


class BuildSlotsTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix='kycle-slots-')
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        inherited = {name: value for name, value in os.environ.items() if not name.startswith('KYCLE_')}
        self.environment = inherited | {'KYCLE_SLOT_FOLDER': str(self.root / 'slots'), 'KYCLE_BUILD_SLOTS': '2'}

    def start(self, kind, name, **environment):
        """Starts a command that says it runs, then stays until the test calls finish(name)."""
        body = f'touch "{self.root}/{name}.runs"; while [ ! -e "{self.root}/{name}.finish" ]; do sleep 0.05; done'
        process = subprocess.Popen((sys.executable, str(SCRIPT), kind, '--', 'bash', '-c', body),
                                   env=self.environment | environment, stderr=subprocess.DEVNULL, start_new_session=True)
        self.addCleanup(self.end, process)
        return process

    def end(self, process):
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
        process.wait()

    def runs(self, name):
        return (self.root / f'{name}.runs').exists()

    def assert_starts(self, name):
        deadline = time.monotonic() + PATIENCE
        while not self.runs(name):
            self.assertLess(time.monotonic(), deadline, f'{name} did not start')
            time.sleep(0.02)

    def assert_waits(self, name):
        time.sleep(0.7)
        self.assertFalse(self.runs(name), f'{name} did not wait')

    def finish(self, name, process):
        (self.root / f'{name}.finish').touch()
        self.assertEqual(process.wait(PATIENCE), 0)

    def test_as_many_builds_as_slots_run_and_the_next_waits(self):
        first = self.start('build', 'first')
        self.start('build', 'second')
        self.assert_starts('first')
        self.assert_starts('second')
        self.start('build', 'third')
        self.assert_waits('third')
        self.finish('first', first)
        self.assert_starts('third')

    def test_a_measurement_runs_alone(self):
        build = self.start('build', 'build')
        self.assert_starts('build')
        measure = self.start('measure', 'measure')
        self.assert_waits('measure')
        self.finish('build', build)
        self.assert_starts('measure')
        self.start('build', 'later')
        self.assert_waits('later')
        self.finish('measure', measure)
        self.assert_starts('later')

    def test_a_waiting_measurement_is_not_overtaken_by_later_builds(self):
        build = self.start('build', 'build')
        self.assert_starts('build')
        self.start('measure', 'measure')
        self.assert_waits('measure')
        self.start('build', 'later')
        self.assert_waits('later')
        self.finish('build', build)
        self.assert_starts('measure')
        self.assertFalse(self.runs('later'))

    def test_a_killed_holder_frees_its_slot(self):
        killed = self.start('measure', 'killed')
        self.assert_starts('killed')
        self.end(killed)
        self.start('build', 'next')
        self.assert_starts('next')

    def test_zero_slots_turn_the_waiting_off(self):
        self.start('measure', 'measure')
        self.assert_starts('measure')
        self.start('build', 'build', KYCLE_BUILD_SLOTS='0')
        self.assert_starts('build')

    def call(self, *arguments, **environment):
        return subprocess.run((sys.executable, str(SCRIPT), *arguments), env=self.environment | environment,
                              capture_output=True, text=True, timeout=PATIENCE)

    def test_a_script_in_a_slot_can_call_one_that_takes_a_slot(self):
        nested = (sys.executable, str(SCRIPT), 'build', '--', 'echo', 'ran')
        self.assertEqual(self.call('build', '--', *nested, KYCLE_BUILD_SLOTS='1').stdout, 'ran\n')
        self.assertEqual(self.call('measure', '--', *nested).stdout, 'ran\n')

    def test_a_measurement_inside_a_build_slot_is_refused(self):
        result = self.call('build', '--', sys.executable, str(SCRIPT), 'measure', '--', 'echo', 'ran')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('ran\n', result.stdout)

    def test_an_interrupted_command_ends_before_its_slot_is_freed(self):
        """Ctrl-C signals the whole process group, `kill` only the helper."""
        body = f'trap "sleep 0.5; touch {self.root}/cleaned; exit 9" INT TERM; touch {self.root}/started; while :; do sleep 0.05; done'
        for number, everyone in ((signal.SIGINT, True), (signal.SIGTERM, False)):
            with self.subTest(number):
                for name in ('started', 'cleaned'):
                    (self.root / name).unlink(missing_ok=True)
                process = subprocess.Popen((sys.executable, str(SCRIPT), 'build', '--', 'bash', '-c', body), env=self.environment,
                                           start_new_session=True)
                self.addCleanup(self.end, process)
                deadline = time.monotonic() + PATIENCE
                while not (self.root / 'started').exists() and time.monotonic() < deadline:
                    time.sleep(0.02)
                (os.killpg if everyone else os.kill)(process.pid, number)
                self.assertEqual(process.wait(PATIENCE), 9)
                self.assertTrue((self.root / 'cleaned').exists())

    def test_the_commands_exit_status_is_returned(self):
        self.assertEqual(self.call('build', '--', 'bash', '-c', 'exit 65').returncode, 65)

    def test_without_a_writable_folder_the_command_still_runs(self):
        result = self.call('build', '--', 'echo', 'ran', KYCLE_SLOT_FOLDER='/dev/null/slots')
        self.assertEqual((result.returncode, result.stdout), (0, 'ran\n'))
        self.assertIn('not limited', result.stderr)


if __name__ == '__main__':
    unittest.main()
