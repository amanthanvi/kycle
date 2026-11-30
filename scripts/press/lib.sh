#!/bin/bash
# Shared helpers for the press-kit captures. Sourced by stills.sh and clips.sh; see README.md.
#
# Every burst on screen starts only after the keyboard and mouse have been idle for 120 s, stays short, and
# ends (also on failure or interruption) with nothing of ours left on screen: the switcher closed, the Debug
# build and the backdrop quit by their exact PIDs, the pointer back where it was and the frontmost app back
# in front.
set -u
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
APP_BIN="$REPO/DerivedData/Build/Products/Debug/Kycle.app/Contents/MacOS/Kycle"
WORK=${PRESS_WORK:-/tmp/kycle-press}
BIN="$WORK/bin"
OUT=${PRESS_OUT:?set PRESS_OUT to the press-kit folder}
IDLE_NEEDED=120
KYCLE_PID=""
BACKDROP_PID=""
RECORD_PID=""
FRONT_PID=""
POINTER_AT=""

log() { echo "$(date +%H:%M:%S) $*" >&2; }
pause() { python3 -I -c "import time,sys; time.sleep(float(sys.argv[1]))" "$1"; }
idle() { ioreg -c IOHIDSystem -d 4 | awk '/HIDIdleTime/ {print int($NF/1000000000); exit}'; }

build_tools() {
    mkdir -p "$BIN"
    for tool in qacli pointer front backdrop record; do
        swiftc -suppress-warnings -O -o "$BIN/$tool" "$REPO/scripts/press/tools/$tool.swift" || return 1
    done
}

wait_idle() {
    local waited=0
    while [ "$(idle)" -lt $IDLE_NEEDED ]; do
        [ $waited -eq 0 ] && log "waiting for 120 s of idle input (now $(idle) s)"
        waited=1
        pause 5
    done
}

# True while nobody has touched the Mac since the burst began. Our own commands never count as input; only
# `pointer` moves do, so the hover recordings check before they move.
still_idle() { [ "$(idle)" -ge $IDLE_NEEDED ]; }

cli() { "$BIN/qacli" "$1"; }

# Stops a process we started, by exact PID, after checking it is the executable we launched.
stop_exact() {
    local pid=$1 exe=$2
    [ -n "$pid" ] || return 0
    kill -0 "$pid" 2>/dev/null || return 0
    [ "$(ps -o comm= -p "$pid")" = "$exe" ] || { log "pid $pid is not $exe; left alone"; return 0; }
    kill -TERM "$pid"
    for _ in $(seq 1 40); do kill -0 "$pid" 2>/dev/null || return 0; pause 0.1; done
    log "pid $pid did not stop"
}

burst_end() {
    [ -n "$KYCLE_PID" ] && kill -0 "$KYCLE_PID" 2>/dev/null && cli --qa-close >/dev/null 2>&1
    stop_exact "$RECORD_PID" "$BIN/record"
    stop_exact "$KYCLE_PID" "$APP_BIN"
    stop_exact "$BACKDROP_PID" "$BIN/backdrop"
    # A posted move counts as input and resets the idle time, so only when the pointer did move.
    [ -n "$POINTER_AT" ] && [ "$("$BIN/pointer" pos)" != "$POINTER_AT" ] && "$BIN/pointer" move $POINTER_AT
    [ -n "$FRONT_PID" ] && [ "$FRONT_PID" != 0 ] && "$BIN/front" activate "$FRONT_PID" 2>/dev/null
    KYCLE_PID=""; BACKDROP_PID=""; RECORD_PID=""; FRONT_PID=""; POINTER_AT=""
}
trap 'burst_end' EXIT
trap 'burst_end; exit 130' INT TERM

# burst_start <dusk|dark> <top|normal> <seconds>: waits for idle, then puts the backdrop up.
burst_start() {
    wait_idle
    FRONT_PID=$("$BIN/front" get)
    POINTER_AT=$("$BIN/pointer" pos)
    "$BIN/backdrop" show "$1" "$2" "$3" &
    BACKDROP_PID=$!
}

# launch <thumbnails|appIcons|titles> <0 light|1 dark|2 system> [extra args]: the Debug build over the demo scene.
launch() {
    local style=$1 theme=$2
    shift 2
    "$APP_BIN" --qa-pristine-prefs --qa-no-menu --benchmark suite --bench-scene=demo --bench-style="$style" --bench-hold \
        -appearanceTheme "$theme" -AppleAccentColor 4 "$@" >"$WORK/app.log" 2>&1 &
    KYCLE_PID=$!
    pause 0.3
    [ "$(ps -o comm= -p $KYCLE_PID)" = "$APP_BIN" ] || { log "unexpected executable for $KYCLE_PID"; return 1; }
    for _ in $(seq 1 60); do cli --qa-state >/dev/null 2>&1 && break; pause 0.1; done
    pause 1.0
}

# Prints "ok" when the model holds exactly the demo scene and nothing real: every app and window on a
# synthetic pid, the expected number of windows shown and, with the switcher open, of tiles.
scene_check() {
    local tiles=${1:-}
    cli --qa-state | python3 -I -c '
import json, sys
s = json.load(sys.stdin)
real = [a for a in s["apps"] if a["pid"] < 200000] + [w for w in s["windows"] if w["pid"] < 200000]
shown = sum(1 for w in s["windows"] if w["shown"])
tiles = len(s.get("tiles") or [])
want = sys.argv[1]
ok = not real and shown == 12 and (want == "" or tiles == int(want))
print(("ok" if ok else "BAD") + f" real={len(real)} shown={shown} tiles={tiles}")' "$tiles"
}

# The switcher's window number, once it is drawn.
open_switcher() {
    cli --qa-open=switcher >/dev/null
    shown_wid
}

shown_wid() {
    for _ in $(seq 1 40); do
        local wid
        wid=$(cli --qa-shown 2>/dev/null | python3 -I -c 'import sys, json
try:
    d = json.load(sys.stdin); print(d["wids"][0] if d["wids"] else "")
except Exception:
    print("")')
        [ -n "$wid" ] && { echo "$wid"; return 0; }
        pause 0.1
    done
    return 1
}
