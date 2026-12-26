#!/usr/bin/env python3
"""Self-test of the benchmark driver's statistics and scenario names. Run by ai/test.sh."""
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bench  # noqa: E402


class BenchTests(unittest.TestCase):
    def test_percentile_nearest_rank(self):
        values = list(range(1, 21))
        self.assertEqual(bench.percentile(values, 95), 19)
        self.assertEqual(bench.percentile(values, 50), 10)
        self.assertEqual(bench.percentile([7], 95), 7)
        self.assertIsNone(bench.percentile([], 95))

    def test_summary(self):
        s = bench.summarize([4, 1, 3, 2, None])
        self.assertEqual((s["n"], s["min"], s["median"], s["p95"], s["mean"]), (4, 1, 2.5, 4, 2.5))
        self.assertIsNone(bench.summarize([]))

    def test_scenarios(self):
        self.assertEqual(bench.scenario_args("thumbnails-50"), ["--bench-windows=50", "--bench-style=thumbnails"])
        self.assertEqual(bench.scenario_args("titles-large"), ["--bench-windows=200", "--bench-style=titles"])
        self.assertEqual(bench.scenario_args("real-appIcons"), ["--bench-windows=0", "--bench-style=appIcons"])
        self.assertIn("--bench-exit-when-ready", bench.scenario_args("launch"))
        self.assertEqual(bench.scenario_args("titles-10@0/nosearch")[-1], "--bench-query=")
        self.assertEqual(bench.scenario_args("titles-10@0"), ["--bench-windows=10", "--bench-style=titles", "--bench-display-delay=0"])
        with self.assertRaises(SystemExit):
            bench.scenario_args("grid-10")
        with self.assertRaises(SystemExit):
            bench.scenario_args("thumbnails-0")

    def test_aggregate_pools_warm_samples_and_per_run_values(self):
        runs = [{"samples": {"firstFrame": [1, 2]}, "cold": {"firstFrame": 9}, "values": {"launchToReadyMs": 5, "digestSearch": "ab"},
                 "timeouts": {"complete": 1}, "load": [3, 4]},
                {"samples": {"firstFrame": [3]}, "cold": {"firstFrame": 7}, "values": {"launchToReadyMs": 6},
                 "timeouts": {}, "load": [5, 6]},
                {"error": "timeout"}]
        a = bench.aggregate(runs)
        self.assertEqual(a["metrics"]["firstFrame"]["n"], 3)
        self.assertEqual(a["metrics"]["cold.firstFrame"]["median"], 8)
        self.assertEqual(a["metrics"]["launchToReadyMs"]["n"], 2)
        self.assertEqual(a["timeouts"], {"complete": 1})
        self.assertEqual(a["errors"], ["timeout"])
        self.assertEqual(a["digests"], {"digestSearch": ["ab"]})

    def test_compare_steps(self):
        base = [("summon", "a", "b", "c"), ("leading0", "d", "e", "f")]
        self.assertTrue(bench.compare_steps(base, list(base))["same"])
        changed = bench.compare_steps(base, [base[0], ("leading0", "d", "x", "f")])
        self.assertFalse(changed["same"])
        self.assertEqual(changed["first"][0]["differs"], ["vp"])
        self.assertFalse(bench.compare_steps(base, base[:1])["same"])
        self.assertTrue(bench.compare_steps(None, base)["missing"])

    def test_aggregate_leaves_out_a_run_that_stalled_or_had_no_screen(self):
        good = {"samples": {"firstFrame": [1, 2]}, "timeouts": {"complete": 1}, "load": [1, 1]}
        stalled = {"samples": {"firstFrame": [500]}, "timeouts": {"stalledAt.summon": 1}, "load": [9, 9]}
        dark = {"samples": {"firstFrame": [900]}, "timeouts": {"screenUnavailable": 3}, "load": [9, 9]}
        a = bench.aggregate([good, stalled, dark])
        self.assertEqual(a["discardedRuns"], 2)
        self.assertEqual(a["metrics"]["firstFrame"]["n"], 2)
        self.assertEqual(a["timeouts"], {"complete": 1})

    def test_compare_skips_the_sanity_counters(self):
        m = lambda: {"metrics": {"visibleTiles": {"median": 10, "p95": 10}, "loadAverage": {"median": 3, "p95": 4}}, "digests": {}}
        self.assertEqual(bench.compare({"s": {"a": m(), "b": m()}}, ["a", "b"])["s"]["b"], {"sameLayout": {}})

    def test_compare_reports_a_digest_missing_on_either_side(self):
        m = lambda digests: {"metrics": {}, "digests": digests}
        base = m({"digestSummon": ["x"], "digestSearch": ["y"]})
        candidate = m({"digestSummon": ["x"], "digestNavigation": ["z"]})
        c = bench.compare({"s": {"a": base, "b": candidate}}, ["a", "b"])["s"]["b"]
        self.assertEqual(c["sameLayout"], {"digestSummon": True, "digestSearch": False, "digestNavigation": False})
        self.assertEqual(c["missingDigests"], {"base": ["digestNavigation"], "candidate": ["digestSearch"]})

    def test_source_note_sits_beside_the_bundle(self):
        self.assertEqual(bench.source_note("/x/build/bench/base.app"), "/x/build/bench/base.source.txt")

    def test_failed_run_keeps_its_log_whatever_the_scenario_name_holds(self):
        with tempfile.TemporaryDirectory() as bench_dir, mock.patch.object(bench, "BENCH_DIR", bench_dir):
            for scenario in ["thumbnails-large@0", "thumbnails-large@0/nosearch"]:
                log = os.path.join(bench_dir, "run.log")
                open(log, "w").close()
                report = {"error": "timeout"}
                bench.keep_log(log, scenario, report)
                self.assertEqual(report["log"], "kept")
            kept = os.listdir(os.path.join(bench_dir, "logs"))
            self.assertEqual(len(kept), 2)
            self.assertEqual(len({name.split("-", 2)[2] for name in kept}), 2)

    def test_a_crash_is_not_reported_as_a_timeout(self):
        class App:
            pid = 1

            def __init__(self, returncode, hangs):
                self.returncode, self.hangs = returncode, hangs

            def wait(self, timeout):
                if self.hangs:
                    raise subprocess.TimeoutExpired("app", timeout)

        def error_of(returncode, hangs):
            def stop(proc, executable):
                proc.returncode = -signal.SIGTERM
            with tempfile.TemporaryDirectory() as bench_dir, mock.patch.object(bench, "BENCH_DIR", bench_dir), \
                    mock.patch.object(bench, "reset_settings"), mock.patch.object(bench, "stop", stop), \
                    mock.patch.object(bench.subprocess, "Popen", return_value=App(returncode, hangs)):
                return bench.run_once("/x/Kycle.app", "launch", 1)["error"]
        self.assertEqual(error_of(-signal.SIGSEGV, False), "crashed (SIGSEGV)")
        self.assertEqual(error_of(None, True), "timeout")
        self.assertEqual(error_of(3, False), "no report (exit 3)")

    def test_compare_ratio(self):
        m = lambda med, p95, d: {"metrics": {"firstFrame": {"median": med, "p95": p95}}, "digests": {"digestSearch": [d]}}
        c = bench.compare({"s": {"a": m(10, 20, "x"), "b": m(2, 4, "x")}}, ["a", "b"])
        self.assertEqual(c["s"]["b"]["sameLayout"], {"digestSearch": True})
        self.assertEqual(c["s"]["b"]["firstFrame"]["ratioMedian"], 5)
        self.assertEqual(c["s"]["b"]["firstFrame"]["ratioP95"], 5)


class SharedBuildTests(unittest.TestCase):
    """Builds in throwaway repositories, with an xcodebuild that only counts its builds and writes a small app."""
    XCODEBUILD = """#!/bin/bash
if [ "$1" = -version ]; then cat "$XCODE_VERSION"; exit; fi
echo build >> "$BUILDS"; sleep 0.1
while [ $# -gt 0 ]; do [ "$1" = -derivedDataPath ] && out="$2/Build/Products/Debug/Kycle.app"; shift; done
mkdir -p "$out"; cat source > "$out/app"; eval "$DURING_BUILD"
"""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="kycle-bench-builds-")
        self.addCleanup(temporary.cleanup)
        self.root = temporary.name
        os.mkdir(self.path("bin"))
        self.write("bin/xcodebuild", self.XCODEBUILD)
        os.chmod(self.path("bin/xcodebuild"), 0o755)
        self.write("version", "Xcode 1")
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env.update(PATH=self.path("bin") + ":" + os.environ["PATH"], HOME=self.root, BUILDS=self.path("builds"),
                        XCODE_VERSION=self.path("version"), GIT_CONFIG_GLOBAL="/dev/null", DURING_BUILD="")
        os.makedirs(self.path("one/scripts/bench"))
        shutil.copy(bench.__file__, self.path("one/scripts/bench/bench.py"))
        scripts = os.path.join(bench.ROOT, "scripts")
        for module in os.listdir(scripts):  # what bench.py may import
            if module.endswith(".py"):
                shutil.copy(os.path.join(scripts, module), self.path("one/scripts"))
        self.write("one/source", "a")
        self.write("one/.gitignore", "/build/\n/config/local.xcconfig\n__pycache__/\n")
        self.git("one", "init", "-q")
        self.commit("one")
        self.git("one", "worktree", "add", "-q", self.path("two"))

    def path(self, name):
        return os.path.join(self.root, name)

    def write(self, name, text):
        with open(self.path(name), "w") as f:
            f.write(text)

    def git(self, tree, *arguments):
        subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", *arguments], cwd=self.path(tree), env=self.env,
                       check=True, capture_output=True)

    def commit(self, tree):
        self.git(tree, "add", ".")
        self.git(tree, "commit", "-qm", "source")

    def start(self, tree, *arguments):
        return subprocess.Popen([sys.executable, self.path(tree + "/scripts/bench/bench.py"), "build", "base", *arguments],
                                env=self.env, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)

    def build(self, tree, *arguments):
        """Builds, checks what was printed, and returns the app's content and how many compilations there have been."""
        process = self.start(tree, *arguments)
        output = process.communicate(timeout=60)[0]
        self.assertEqual(process.returncode, 0)
        app = os.path.realpath(self.path(tree)) + "/build/bench/base.app"
        self.assertEqual(os.path.realpath(output.strip()), app)
        with open(app + "/app") as f, open(self.path("builds")) as builds:
            return f.read(), len(builds.readlines())

    def test_another_worktree_at_the_same_source_copies_the_build(self):
        self.assertEqual(self.build("one"), ("a", 1))
        self.assertEqual(self.build("two"), ("a", 1))
        with open(self.path("one/build/bench/base.source.txt")) as one, open(self.path("two/build/bench/base.source.txt")) as two:
            self.assertEqual(one.read(), two.read())

    def test_worktrees_building_at_once_compile_once(self):
        for process in [self.start("one"), self.start("two")]:
            process.communicate(timeout=60)
            self.assertEqual(process.returncode, 0)
        with open(self.path("builds")) as builds:
            self.assertEqual(len(builds.readlines()), 1)

    def test_an_uncommitted_or_untracked_change_is_compiled_and_not_shared(self):
        self.build("one")
        self.write("two/source", "b")
        self.assertEqual(self.build("two"), ("b", 2))
        self.write("two/source", "a")
        self.write("two/new", "")
        self.assertEqual(self.build("two"), ("a", 3))
        self.assertEqual(self.build("one"), ("a", 3))

    def test_other_source_xcode_or_local_settings_compile_again(self):
        self.build("one")
        self.write("two/source", "b")
        self.commit("two")
        self.assertEqual(self.build("two"), ("b", 2))
        self.write("version", "Xcode 2")
        self.assertEqual(self.build("one"), ("a", 3))
        os.mkdir(self.path("one/config"))
        self.write("one/config/local.xcconfig", "CODE_SIGN_IDENTITY = other")
        self.assertEqual(self.build("one"), ("a", 4))

    def test_source_changed_while_it_compiled_is_not_shared(self):
        self.env["DURING_BUILD"] = "echo changed > source"
        self.build("one")
        self.env["DURING_BUILD"] = ""
        self.assertEqual(self.build("two"), ("a", 2))

    def test_fresh_compiles_again(self):
        self.build("one")
        self.assertEqual(self.build("two", "--fresh"), ("a", 2))

    def test_only_the_latest_shared_builds_are_kept(self):
        with mock.patch.object(bench, "SHARED_BUILDS", self.path("shared")), mock.patch.object(bench, "SHARED_BUILDS_KEPT", 2):
            os.makedirs(self.path("shared"))
            os.mkdir(self.path("some.app"))
            for age, name in [(30, "oldest"), (20, "older"), (0, "newest")]:
                bench.share(self.path("some.app"), self.path(f"shared/{name}.app"))
                os.utime(self.path(f"shared/{name}.app"), (time.time() - age,) * 2)
            self.assertEqual(sorted(os.listdir(self.path("shared"))), ["newest.app", "older.app"])


if __name__ == "__main__":
    unittest.main()
