#!/bin/bash

python3 scripts/l10n/validate_localizations.py || exit $?
python3 scripts/assets/compile_illustrations.py --check || exit $?
python3 scripts/assets/test_compile_illustrations.py || exit $?
python3 scripts/bench/test_bench.py || exit $?
python3 scripts/test_reuse_pass.py || exit $?
python3 scripts/reuse_pass.py scripts/build_slots.py scripts/test_build_slots.py -- python3 scripts/test_build_slots.py || exit $?

# The three suites below share nothing, so they run at the same time, and the two in the background are shown once
# they end. The release script's tests are the one in the foreground: Ctrl-C doesn't reach a script's background
# jobs, and these need it to stop the processes they started.
logs="$(mktemp -d -t kycle-tests)" || exit $?
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$logs"' EXIT

# The `Test` scheme's own TestAction targets Debug; only CI (scripts/run_tests.sh) overrides it to
# Release. Release means wholemodule + -Osize, so ANY edit to a shared source recompiles all 131 files of
# the test target: measured 34s vs 1.3s here, to buy 1.7s less runtime (8.8s vs 10.8s). Debug also
# runs the `#if DEBUG` tests that Release drops.
python3 scripts/build_slots.py build -- xcodebuild test \
  -project alt-tab-macos.xcodeproj \
  -scheme Test \
  -configuration Debug \
  -derivedDataPath DerivedData > "$logs/unit" 2>&1 &
unit=$!
# The release script's tests cost more CPU than the rest of this script together, and most changes don't
# touch what they test. Run them directly, as docs/contributing.md shows, to repeat them.
runnerFiles="scripts/parallel_unittest.py scripts/test_parallel_unittest.py"
python3 scripts/reuse_pass.py $runnerFiles -- python3 scripts/test_parallel_unittest.py > "$logs/runner" 2>&1 &
runner=$!
python3 scripts/reuse_pass.py $runnerFiles scripts/release.sh scripts/test_release.py -- python3 scripts/test_release.py
releaseStatus=$?
wait "$runner"
runnerStatus=$?
cat "$logs/runner"
wait "$unit"
unitStatus=$?
cat "$logs/unit"
echo "exit status: release script tests $releaseStatus, their runner's tests $runnerStatus, unit tests $unitStatus"
exit $((releaseStatus ? releaseStatus : runnerStatus ? runnerStatus : unitStatus))
