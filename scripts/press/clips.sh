#!/bin/bash
# Screen recordings of the demo scene and of Settings, for the press kit. See README.md.
# usage: PRESS_OUT=<folder> scripts/press/clips.sh [<clip> ...]   (default: every clip, takes 1 and 2 on dusk, 1 on dark)
source "$(dirname "$0")/lib.sh"
CLIPS="$OUT/clips"
mkdir -p "$CLIPS"
build_tools || exit 1

# record_start <file> <seconds> <cursor 0|1>: starts recording the backdrop and the Debug build, and returns
# once the first frame is in.
record_start() {
    rm -f "$1.ready"
    "$BIN/record" "$1" "$2" "$3" "$BACKDROP_PID" "$KYCLE_PID" >"$WORK/record.log" 2>&1 &
    RECORD_PID=$!
    for _ in $(seq 1 50); do [ -e "$1.ready" ] && return 0; pause 0.1; done
    log "recording did not start: $(cat "$WORK/record.log")"
    return 1
}

record_wait() {
    wait "$RECORD_PID" 2>/dev/null
    local status=$?
    RECORD_PID=""
    log "  $(cat "$WORK/record.log")"
    return $status
}

steps() { for _ in $(seq 1 "$1"); do cli --qa-step=leading >/dev/null; pause 0.45; done; }

# Summon, step through five windows at a human pace, release.
shot_cycle() {
    pause 0.8
    open_switcher >/dev/null || return 1
    pause 0.9
    steps 5
    pause 0.5
    CHECK=$(scene_check 12)
    cli --hide >/dev/null
}

shot_search() {
    pause 0.8
    open_switcher >/dev/null || return 1
    pause 1.0
    cli --qa-search >/dev/null
    pause 0.6
    for key in l a u n c h; do cli --qa-type=$key >/dev/null; pause 0.22; done
    pause 0.9
    cli --qa-step=leading >/dev/null
    pause 0.7
    CHECK=$(scene_check 4)
    cli --hide >/dev/null
}

# The pointer glides along the first row of tiles, then down to the second.
shot_hover() {
    pause 0.6
    local wid x y w h
    wid=$(open_switcher) || return 1
    read -r x y w h <<<"$("$BIN/pointer" bounds "$wid")"
    "$BIN/pointer" move $((x + w / 2)) $((y + h + 120))
    pause 0.6
    "$BIN/pointer" glide $((x + w / 2)) $((y + h + 120)) $((x + w * 10 / 100)) $((y + h * 30 / 100)) 0.9
    "$BIN/pointer" glide $((x + w * 10 / 100)) $((y + h * 30 / 100)) $((x + w * 90 / 100)) $((y + h * 30 / 100)) 2.4
    "$BIN/pointer" glide $((x + w * 90 / 100)) $((y + h * 30 / 100)) $((x + w * 40 / 100)) $((y + h * 72 / 100)) 1.2
    pause 0.8
    CHECK=$(scene_check 12)
    cli --hide >/dev/null
}

# Settings: the style cards, one after the other, so the selection ring moves across the illustrations.
shot_style() {
    pause 0.9
    for label in "App Icons" "Titles" "Thumbnails"; do cli "--qa-press=$label" >/dev/null || return 1; pause 1.3; done
    CHECK=ok
}

shot_scroll() {
    pause 0.8
    cli --qa-scroll-by=400 >/dev/null || return 1
    pause 2.2
    cli --qa-scroll-by=400 >/dev/null || return 1
    pause 2.4
    CHECK=ok
}

# clip <name> <style> <theme 0|1> <backdrop> <seconds> <cursor> <shot> [settings surface] [look]
# A take is recorded in $WORK and moved to the press folder once it is accepted.
clip() {
    local name=$1 style=$2 theme=$3 backdrop=$4 seconds=$5 cursor=$6 shot=$7 surface=${8:-} look=${9:-}
    [ -z "$WANTED" ] || [[ " $WANTED " = *" $name "* ]] || return 0
    local level=top
    [ -n "$surface" ] && level=normal
    for attempt in 1 2 3; do
        burst_start "$backdrop" "$level" $(( ${seconds%.*} + 14 ))
        launch "$style" "$theme" || { burst_end; continue; }
        if [ -n "$surface" ]; then
            cli --qa-look="$look" >/dev/null
            cli --qa-open="$surface" >/dev/null
            shown_wid >/dev/null || { burst_end; continue; }
            pause 0.5
        fi
        still_idle || { burst_end; continue; }
        record_start "$WORK/$name.mov" "$seconds" "$cursor" || { burst_end; continue; }
        CHECK=""
        "shot_$shot"
        local idle_ok=1
        [ "$shot" = hover ] || still_idle || idle_ok=0
        record_wait
        local recorded=$?
        burst_end
        if [ $idle_ok = 1 ] && [ $recorded = 0 ] && [ "${CHECK%% *}" = ok ]; then
            log "$name: $CHECK"
            mv "$WORK/$name.mov" "$CLIPS/" || FAILED=1
            return 0
        fi
        log "$name: idle=$idle_ok recorded=$recorded check=$CHECK; redoing"
    done
    log "$name: FAILED"
    FAILED=1
}

all() {
    for take in 1 2; do
        clip "switcher-thumbnails-dark-take$take" thumbnails 1 dusk 7 0 cycle
        clip "switcher-thumbnails-light-take$take" thumbnails 0 dusk 7 0 cycle
        clip "switcher-app-icons-dark-take$take" appIcons 1 dusk 7 0 cycle
        clip "switcher-titles-dark-take$take" titles 1 dusk 7 0 cycle
        clip "search-thumbnails-dark-take$take" thumbnails 1 dusk 8 0 search
        clip "settings-style-light-take$take" thumbnails 2 dusk 6 0 style settings.appearance light
        clip "settings-controls-scroll-light-take$take" thumbnails 2 dusk 7 0 scroll settings.controls.shortcut.filtering light
    done
    clip "neutral-switcher-thumbnails-dark" thumbnails 1 dark 7 0 cycle
    clip "neutral-switcher-app-icons-dark" appIcons 1 dark 7 0 cycle
    clip "neutral-switcher-titles-dark" titles 1 dark 7 0 cycle
    clip "neutral-search-thumbnails-dark" thumbnails 1 dark 8 0 search
    for take in 1 2; do clip "hover-thumbnails-dark-take$take" thumbnails 1 dusk 7 1 hover; done
}

WANTED=$*
FAILED=0
clips=$(clip() { echo "$1"; }; all)
for name in "$@"; do grep -Fxq -- "$name" <<<"$clips" || { log "no clip is named $name; the clips:"; echo "$clips" >&2; exit 2; }; done
all
exit $FAILED
