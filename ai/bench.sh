#!/bin/bash
# Switcher performance benchmark. See docs/benchmark.md.
cd "$(dirname "$0")/.." || exit 1
exec python3 scripts/bench/bench.py "$@"
