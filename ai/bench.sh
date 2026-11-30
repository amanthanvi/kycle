#!/bin/bash
# Switcher performance benchmark. See docs/benchmark.md.
#   bash ai/bench.sh build NAME                       # build this tree into build/bench/NAME.app
#   bash ai/bench.sh run --apps base,cand [--rounds 2] # interleaved runs, JSON summary on stdout
cd "$(dirname "$0")/.." || exit 1
exec python3 scripts/bench/bench.py "$@"
