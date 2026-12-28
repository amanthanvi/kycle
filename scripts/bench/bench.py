#!/usr/bin/env python3
"""Kycle switcher benchmark driver. See docs/benchmark.md.

  bench.py build NAME                 build the working tree (optimized, own bundle id) into build/bench/NAME.app
  bench.py run [--apps A,B] [...]     run scenarios against one or more built apps, interleaved, print JSON
  bench.py walk --apps A,B [...]      walk one session per scenario and app, compare each step's digests to A's
"""
import argparse
import fcntl
import hashlib
import json
import os
import plistlib
import shutil
import signal
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BENCH_DIR = os.path.join(ROOT, "build", "bench")
DERIVED_DATA = os.path.join(BENCH_DIR, "DerivedData")
# Builds of committed source, shared by every worktree on this Mac. An app is about 11 MB.
SHARED_BUILDS = os.path.expanduser("~/Library/Caches/kycle-bench-builds")
SHARED_BUILDS_KEPT = 10
BUNDLE_ID = "com.amanthanvi.kycle.dev.perf"
# The Debug configuration keeps the `#if DEBUG` benchmark hooks; these overrides give it the Release
# configuration's code generation (config/release.xcconfig), so what is measured is what ships.
OPTIMIZED = ["SWIFT_OPTIMIZATION_LEVEL=-Osize", "SWIFT_COMPILATION_MODE=wholemodule", "GCC_OPTIMIZATION_LEVEL=s",
             "LLVM_LTO=YES_THIN"]
STYLES = ["thumbnails", "appIcons", "titles"]
SIZES = {"small": 10, "medium": 50, "large": 200}
RUN_TIMEOUT = 240
# The walk's own deadline (`BenchmarkSuite.walkDeadline`) plus a margin.
WALK_TIMEOUT = 960


def scenario_args(name):
    """`thumbnails-50` -> synthetic set of 50; `real-thumbnails` -> this Mac's windows; `launch` -> launch only.
    A `@MS` suffix sets the "Delay before the switcher appears", e.g. `thumbnails-large@0`; `/nosearch` skips the search."""
    name, _, variant = name.partition("/")
    if variant == "nosearch":
        return scenario_args(name) + ["--bench-query="]
    if variant:
        raise SystemExit(f"unknown scenario variant {variant}")
    name, _, delay = name.partition("@")
    if delay:
        if not delay.isdigit():
            raise SystemExit(f"unknown scenario {name}@{delay}: the delay is in milliseconds")
        return scenario_args(name) + [f"--bench-display-delay={delay}"]
    if name == "launch":
        return ["--bench-windows=50", "--bench-exit-when-ready"]
    if name == "launch-real":
        return ["--bench-windows=0", "--bench-exit-when-ready"]
    kind, _, rest = name.partition("-")
    if kind == "real" and rest in STYLES:
        return ["--bench-windows=0", f"--bench-style={rest}"]
    if kind not in STYLES or not (rest in SIZES or rest.isdigit()):
        raise SystemExit(f"unknown scenario {name}")
    count = SIZES.get(rest) or int(rest)
    if count < 1:
        raise SystemExit(f"{name}: a synthetic set needs at least one window (real-{kind} uses this Mac's windows)")
    return [f"--bench-windows={count}", f"--bench-style={kind}"]


DEFAULT_SCENARIOS = [f"{s}-{n}" for s in STYLES for n in SIZES] + ["real-thumbnails"]


def percentile(sorted_values, p):
    """Nearest-rank percentile: the smallest sample with at least p% of samples at or below it."""
    rank = max(1, -(-len(sorted_values) * p // 100))
    return sorted_values[int(rank) - 1]


def summarize(values):
    values = sorted(v for v in values if v is not None)
    if not values:
        return None
    n = len(values)
    median = values[n // 2] if n % 2 else (values[n // 2 - 1] + values[n // 2]) / 2
    return {"n": n, "min": values[0], "median": median, "p95": percentile(values, 95), "mean": sum(values) / n}


def bundle_id(app):
    with open(os.path.join(app, "Contents", "Info.plist"), "rb") as f:
        return plistlib.load(f).get("CFBundleIdentifier")


def output_of(*command):
    return subprocess.run(command, cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()


def source_key():
    """Names what a build of this tree depends on, or None if the tree has changes that are not committed. This file,
    with the build settings it passes, is part of the committed tree; config/local.xcconfig is gitignored."""
    if output_of("git", "status", "--porcelain"):
        return None
    parts = [output_of("git", "rev-parse", "HEAD^{tree}"), output_of("xcodebuild", "-version")]
    local = os.path.join(ROOT, "config", "local.xcconfig")
    if os.path.exists(local):
        with open(local) as f:
            parts.append(f.read())
    return hashlib.sha256("\0".join(parts).encode()).hexdigest()[:32]


def build(name, fresh=False):
    """Copies the app if any worktree already built this same committed source, else compiles it. Of several worktrees
    that ask for the same source at once, one compiles and the others wait for its app."""
    key = source_key()
    if key is None:
        return compile_app(name)
    os.makedirs(SHARED_BUILDS, exist_ok=True)
    shared = os.path.join(SHARED_BUILDS, f"{key}.app")
    with open(os.path.join(SHARED_BUILDS, f"{key}.lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if os.path.exists(shared) and not fresh:
            os.makedirs(BENCH_DIR, exist_ok=True)
            install(shared, name)
            os.utime(shared)
            print("copied from an earlier build of the same source; `build --fresh` compiles it again", file=sys.stderr)
            print(os.path.join(BENCH_DIR, f"{name}.app"))
            return
        compile_app(name)
        if source_key() == key:
            share(os.path.join(BENCH_DIR, f"{name}.app"), shared)


def share(app, shared):
    """Puts the app in place whole, and deletes the shared builds used longest ago."""
    partial = f"{shared}.partial"
    shutil.rmtree(partial, ignore_errors=True)
    subprocess.check_call(["ditto", app, partial])
    shutil.rmtree(shared, ignore_errors=True)
    os.rename(partial, shared)
    builds = [os.path.join(SHARED_BUILDS, f) for f in os.listdir(SHARED_BUILDS) if f.endswith(".app")]
    os.utime(shared)
    for old in sorted(builds, key=os.path.getmtime, reverse=True)[SHARED_BUILDS_KEPT:]:
        shutil.rmtree(old, ignore_errors=True)


def compile_app(name):
    os.makedirs(BENCH_DIR, exist_ok=True)
    log = os.path.join(BENCH_DIR, f"build-{name}.log")
    cmd = ["xcodebuild", "-project", "alt-tab-macos.xcodeproj", "-scheme", "Debug", "-configuration", "Debug",
           "-derivedDataPath", DERIVED_DATA, f"KYCLE_DEBUG_BUNDLE_IDENTIFIER={BUNDLE_ID}"] + OPTIMIZED
    with open(log, "w") as f:
        if subprocess.call(cmd, cwd=ROOT, stdout=f, stderr=subprocess.STDOUT) != 0:
            raise SystemExit(f"build failed, see {log}")
    built = os.path.join(DERIVED_DATA, "Build", "Products", "Debug", "Kycle.app")
    install(built, name)
    print(os.path.join(BENCH_DIR, f"{name}.app"))


def install(app, name):
    """Copies a built app to build/bench/NAME.app, with a note of the commit this tree is at."""
    target = os.path.join(BENCH_DIR, f"{name}.app")
    subprocess.check_call(["rm", "-rf", target])
    subprocess.check_call(["ditto", app, target])
    head = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip()
    dirty = subprocess.run(["git", "status", "--porcelain", "--untracked-files=no"], cwd=ROOT, capture_output=True, text=True).stdout.strip()
    # beside the bundle, not in it: a file added to a signed bundle breaks its signature
    with open(source_note(target), "w") as f:
        f.write(head + ("-dirty" if dirty else "") + "\n")


def source_note(app):
    """Where `build` records the commit an app was built from."""
    return os.path.splitext(app.rstrip("/"))[0] + ".source.txt"


def app_path(name):
    path = name if name.endswith(".app") else os.path.join(BENCH_DIR, f"{name}.app")
    if bundle_id(path) != BUNDLE_ID:
        raise SystemExit(f"{path} is not a benchmark build (bundle id {bundle_id(path)}, want {BUNDLE_ID})")
    return path


def reset_settings():
    """The build's own settings, and the usage counters `UsageStats` keeps in a suite of their own."""
    for domain in [BUNDLE_ID, BUNDLE_ID + ".usage"]:
        subprocess.call(["defaults", "delete", domain], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def stop(proc):
    """Ends a run this driver started and has not reaped, so its pid cannot name another process."""
    proc.send_signal(signal.SIGTERM)
    try:
        proc.wait(10)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()


def failure(returncode, timed_out):
    """Why a run left no report. `stop` ends a run that timed out with a signal, so the signal alone cannot say a crash from a timeout."""
    if timed_out:
        return "timeout"
    if returncode < 0:
        return f"crashed ({signal.Signals(-returncode).name})"
    return f"no report (exit {returncode})"


def run_once(app, scenario, iterations, extra=(), timeout=RUN_TIMEOUT):
    executable = os.path.join(app, "Contents", "MacOS", "Kycle")
    with tempfile.NamedTemporaryFile(suffix=".json", delete=False) as out:
        output = out.name
    os.unlink(output)
    reset_settings()
    load_before = os.getloadavg()[0]
    args = [executable, "--qa-pristine-prefs", "--qa-no-menu", "--benchmark", "suite",
            f"--bench-iterations={iterations}", f"--bench-output={output}"] + scenario_args(scenario) + list(extra)
    log = output + ".log"
    with open(log, "w") as log_file:
        proc = subprocess.Popen(args, stdout=log_file, stderr=subprocess.STDOUT)
        timed_out = False
        try:
            proc.wait(timeout)
        except subprocess.TimeoutExpired:
            timed_out = True
            stop(proc)
        finally:
            reset_settings()
    report = {"error": failure(proc.returncode, timed_out)}
    if os.path.exists(output):
        with open(output) as f:
            report = json.load(f)
        os.unlink(output)
        report["load"] = [load_before, os.getloadavg()[0]]
    keep_log(log, app, scenario, report)
    return report


def unusable(report):
    """A run cut off by its deadline, or made while the screen was locked or asleep: its samples say nothing."""
    return any(k.startswith(("stalledAt", "screenUnavailable")) for k in report.get("timeouts", {}))


def keep_log(log, app, scenario, report):
    """The app's output (errors only, its default) is kept only for a run that went wrong. The log's own name is
    unique, so builds failing the same scenario in the same second keep one each."""
    if "error" in report or unusable(report):
        logs = os.path.join(BENCH_DIR, "logs")
        os.makedirs(logs, exist_ok=True)
        name = os.path.splitext(os.path.basename(app))[0]
        report["log"] = os.path.join(logs, f"{time.strftime('%Y%m%d-%H%M%S')}-{name}-{scenario.replace('/', '_')}-{os.path.basename(log)}")
        os.replace(log, report["log"])
    else:
        os.unlink(log)


def aggregate(runs):
    """runs: list of reports for one (app, scenario). Pools warm samples; one-per-run values become samples.
    A run with no report, or an unusable one, contributes nothing but a count."""
    pooled, per_run, digests = {}, {}, {}
    timeouts, errors, discarded = {}, [], 0
    for r in runs:
        if "error" in r:
            errors.append(r["error"])
            continue
        if unusable(r):
            discarded += 1
            continue
        for metric, values in r.get("samples", {}).items():
            pooled.setdefault(metric, []).extend(values)
        for metric, value in r.get("cold", {}).items():
            per_run.setdefault("cold." + metric, []).append(value)
        for metric, value in r.get("values", {}).items():
            if isinstance(value, str):
                digests.setdefault(metric, set()).add(value)
            elif isinstance(value, (int, float)):
                per_run.setdefault(metric, []).append(value)
        for metric, count in r.get("timeouts", {}).items():
            timeouts[metric] = timeouts.get(metric, 0) + count
        per_run.setdefault("loadAverage", []).extend(r.get("load", []))
    metrics = {m: summarize(v) for m, v in sorted({**pooled, **per_run}.items())}
    return {"runs": len(runs), "errors": errors, "discardedRuns": discarded, "timeouts": timeouts, "metrics": metrics,
            "digests": {k: sorted(v) for k, v in sorted(digests.items())}}


# Reported per build as a sanity check; a ratio of them between builds means nothing.
NOT_COMPARED = {"visibleTiles", "windowsInModel", "searchResults", "staleTiles", "loadAverage"}


def compare(results, apps):
    """Median and p95 ratios of the first app over each other one: >1 means the other one is faster/smaller."""
    base = apps[0]
    out = {}
    for scenario, by_app in results.items():
        for other in apps[1:]:
            rows = {}
            for metric, b in by_app[base]["metrics"].items():
                c = by_app[other]["metrics"].get(metric)
                if not b or not c or metric in NOT_COMPARED:
                    continue
                rows[metric] = {"base": b["median"], "candidate": c["median"],
                                "ratioMedian": b["median"] / c["median"] if c["median"] else None,
                                "ratioP95": b["p95"] / c["p95"] if c["p95"] else None}
            rows.update(compare_digests(by_app[base].get("digests", {}), by_app[other].get("digests", {})))
            out.setdefault(scenario, {})[other] = rows
    return out


def compare_digests(base, candidate):
    """`sameLayout` for every digest either build recorded: one recorded by a single build is not the same layout,
    and `missingDigests` names the build that lacks it."""
    rows = {"sameLayout": {k: k in base and k in candidate and base[k] == candidate[k] for k in sorted(base.keys() | candidate.keys())}}
    missing = {"base": sorted(candidate.keys() - base.keys()), "candidate": sorted(base.keys() - candidate.keys())}
    if missing["base"] or missing["candidate"]:
        rows["missingDigests"] = missing
    return rows


def check_scenarios(scenarios):
    """Exits on a mistyped name before the first run, not when its turn comes."""
    for scenario in scenarios:
        scenario_args(scenario)


def run(options):
    apps = options.apps.split(",")
    paths = {a: app_path(a) for a in apps}
    scenarios = options.scenarios.split(",") if options.scenarios else DEFAULT_SCENARIOS
    check_scenarios(scenarios)
    raw = {s: {a: [] for a in apps} for s in scenarios}
    started = time.time()
    for round_index in range(options.rounds):
        for scenario in scenarios:
            repeats = options.launch_runs if scenario.startswith("launch") else 1
            order = apps if round_index % 2 == 0 else list(reversed(apps))
            for _ in range(repeats):
                for app in order:
                    report = run_once(paths[app], scenario, max(1, options.iterations))
                    raw[scenario][app].append(report)
                    note = report.get("error") or f"load {report['load'][0]:.0f}"
                    print(f"[{time.time() - started:6.0f}s] round {round_index + 1} {scenario} {app}: {note}", file=sys.stderr)
    results = {s: {a: aggregate(raw[s][a]) for a in apps} for s in scenarios}
    sources = {}
    for a in apps:
        source = source_note(paths[a])
        sources[a] = open(source).read().strip() if os.path.exists(source) else None
    summary = {"apps": sources, "rounds": options.rounds, "iterations": options.iterations,
               "ncpu": os.cpu_count(), "results": results, "comparison": compare(results, apps)}
    os.makedirs(os.path.join(ROOT, "ai", "output"), exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    with open(os.path.join(ROOT, "ai", "output", f"bench-{stamp}.json"), "w") as f:
        json.dump({**summary, "raw": raw}, f, indent=1, sort_keys=True)
    json.dump(summary, sys.stdout, indent=1, sort_keys=True)
    print()


def read_steps(directory):
    """`steps.tsv` as written by `BenchmarkWalk`: one (name, fc, vp, ax) per step."""
    path = os.path.join(directory, "steps.tsv")
    if not os.path.exists(path):
        return None
    with open(path) as f:
        return [tuple(line.rstrip("\n").split("\t")) for line in f if line.strip()]


def compare_steps(base, other, panel_not_key=frozenset()):
    """Steps whose digests differ, by kind, and whether both walks took the same steps. A differing step that either
    walk took while its panel was not the key window (`panel_not_key`, line numbers) is marked: the accessibility
    focus can be left behind there in any build. It still counts as differing."""
    if base is None or other is None:
        return {"same": False, "missing": True}
    diffs = []
    for i, (b, o) in enumerate(zip(base, other)):
        kinds = [k for k, x, y in zip(("name", "fc", "vp", "ax"), b, o) if x != y]
        if kinds:
            diffs.append({"step": b[0], "otherStep": o[0], "differs": kinds, "base": list(b[1:]), "other": list(o[1:]),
                          "panelNotKey": i in panel_not_key})
    same = not diffs and len(base) == len(other)
    return {"same": same, "steps": [len(base), len(other)], "differingSteps": len(diffs),
            "differingWhilePanelNotKey": sum(d["panelNotKey"] for d in diffs), "first": diffs[:10]}


def panel_not_key(report):
    return set(report.get("values", {}).get("walkPanelNotKeySteps", []))


def walk(options):
    apps = options.apps.split(",")
    paths = {a: app_path(a) for a in apps}
    scenarios = options.scenarios.split(",")
    check_scenarios(scenarios)
    out = options.out or os.path.join(ROOT, "ai", "output", f"walk-{time.strftime('%Y%m%d-%H%M%S')}")
    started = time.time()
    summary = {}
    for scenario in scenarios:
        dirs, reports = {}, {}
        scenario_dir = os.path.join(out, scenario.replace("/", "_"))
        os.makedirs(scenario_dir, exist_ok=True)
        for app in apps:
            dirs[app] = tempfile.mkdtemp(prefix=f"{os.path.basename(app)[:40]}-", dir=scenario_dir)
            reports[app] = run_once(paths[app], scenario, 1, ["--bench-walk", f"--bench-digest-dir={dirs[app]}"], WALK_TIMEOUT)
            note = reports[app].get("error") or f"{reports[app].get('values', {}).get('walkSteps')} steps"
            print(f"[{time.time() - started:6.0f}s] walk {scenario} {app}: {note}", file=sys.stderr)
        base = read_steps(dirs[apps[0]])
        summary[scenario] = {a: {"report": {k: v for k, v in reports[a].items() if k not in ("samples", "cold")}} for a in apps}
        for a in apps[1:]:
            summary[scenario][a]["vsFirst"] = compare_steps(base, read_steps(dirs[a]),
                                                            panel_not_key(reports[apps[0]]) | panel_not_key(reports[a]))
    json.dump({"out": out, "apps": apps, "results": summary}, sys.stdout, indent=1, sort_keys=True)
    print()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    b = sub.add_parser("build")
    b.add_argument("name")
    b.add_argument("--fresh", action="store_true", help="compile even if this Mac has a build of the same committed source")
    r = sub.add_parser("run")
    r.add_argument("--apps", default="current", help="comma-separated build names (build/bench/NAME.app); the first is the baseline")
    r.add_argument("--scenarios", help="comma-separated, default: " + ",".join(DEFAULT_SCENARIOS) + " (also: launch, launch-real)")
    r.add_argument("--rounds", type=int, default=1, help="each round runs every scenario once per app, alternating app order")
    r.add_argument("--iterations", type=int, default=20, help="warm summons per run")
    r.add_argument("--launch-runs", type=int, default=20, help="launches per round for the launch scenarios")
    w = sub.add_parser("walk")
    w.add_argument("--apps", required=True, help="comma-separated build names; each is compared step by step with the first")
    w.add_argument("--scenarios", default="thumbnails-large", help="comma-separated synthetic scenarios")
    w.add_argument("--out", help="where the digests go, default ai/output/walk-<time>")
    options = parser.parse_args()
    if options.command == "build":
        build(options.name, options.fresh)
    elif options.command == "walk":
        walk(options)
    else:
        run(options)


if __name__ == "__main__":
    main()
