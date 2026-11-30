#!/bin/bash
# Stills of the demo scene and of Settings, for the press kit. See README.md.
# usage: PRESS_OUT=<folder> scripts/press/stills.sh [switcher] [search] [settings] [hero] [hover]
source "$(dirname "$0")/lib.sh"
STILLS="$OUT/stills"
RAW="$WORK/raw"
mkdir -p "$STILLS" "$RAW"
build_tools || exit 1
parts=${*:-switcher search settings hero hover}
theme_name() { [ "$1" = 0 ] && echo light || echo dark; }
style_name() { case $1 in thumbnails) echo thumbnails ;; appIcons) echo app-icons ;; titles) echo titles ;; esac; }

# A window with its shadow, transparent around it, from the window's own backing store.
grab_window() { screencapture -x -l"$1" "$2"; }

# The panel as it looks over the backdrop (for App Icons, the only faithful picture of its clear glass): the screen under the panel's frame, with the window's own
# alpha (from `screencapture -l`, which leaves out what the glass shows through) as its mask, so the outside
# is still transparent.
grab_glass() {
    local wid=$1 out=$2 x y w h
    read -r x y w h <<<"$("$BIN/pointer" bounds "$wid")"
    screencapture -x -o -l"$wid" "$RAW/mask.png"
    screencapture -x -R"$x,$y,$w,$h" "$RAW/under.png"
    magick "$RAW/under.png" -resize "$(magick identify -format '%wx%h!' "$RAW/mask.png")" \
        \( "$RAW/mask.png" -alpha extract \) -compose CopyOpacity -composite "$out"
}

# One launch per style and theme; a middle tile selected (the first summon selects the second tile).
switcher_still() {
    local style=$1 theme=$2 name
    name="switcher-$(style_name "$style")-$(theme_name "$theme")"
    for attempt in 1 2 3; do
        burst_start dusk top 25
        launch "$style" "$theme" || { burst_end; continue; }
        local wid
        wid=$(open_switcher) || { log "$name: no switcher"; burst_end; continue; }
        for _ in 1 2 3 4; do cli --qa-step=leading >/dev/null; done
        pause 0.8
        local check
        check=$(scene_check 12)
        still_idle || { log "$name: input during the burst; redoing"; burst_end; continue; }
        [ "${check%% *}" = ok ] || { log "$name: $check; redoing"; burst_end; continue; }
        grab_glass "$wid" "$STILLS/$name-on-dusk.png"
        [ "$style" = appIcons ] || grab_window "$wid" "$STILLS/$name.png"
        if [ "$style" = thumbnails ]; then
            screencapture -x "$RAW/hero-$(theme_name "$theme").png"
            "$BIN/pointer" bounds "$wid" >"$RAW/hero-$(theme_name "$theme").bounds"
        fi
        burst_end
        log "$name: $check"
        return 0
    done
    log "$name: FAILED"
}

search_still() {
    local theme=$1 name
    name="search-thumbnails-$(theme_name "$theme")"
    for attempt in 1 2 3; do
        burst_start dusk top 25
        launch thumbnails "$theme" || { burst_end; continue; }
        open_switcher >/dev/null || { burst_end; continue; }
        pause 0.5
        cli --qa-search >/dev/null
        pause 0.3
        cli --qa-type=launch >/dev/null
        pause 0.8
        local check wid
        check=$(scene_check 4)
        wid=$(shown_wid)
        still_idle || { burst_end; continue; }
        [ "${check%% *}" = ok ] || { log "$name: $check; redoing"; burst_end; continue; }
        grab_window "$wid" "$STILLS/$name.png"
        grab_glass "$wid" "$STILLS/$name-on-dusk.png"
        burst_end
        log "$name: $check"
        return 0
    done
    log "$name: FAILED"
}

# All Settings pages of one look in one launch, with the switcher's theme left at its default (System). `permissions.missing` is the window as a first launch shows it.
settings_stills() {
    local look=$1
    burst_start dusk normal 28
    launch thumbnails 2 || { burst_end; return 1; }
    cli --qa-look="$look" >/dev/null
    for surface in settings.appearance settings.controls.shortcut.filtering settings.general settings.exceptions about permissions.missing; do
        cli --qa-open="$surface" >/dev/null
        local wid
        wid=$(shown_wid) || { log "$surface: nothing shown"; continue; }
        pause 0.3
        still_idle || { log "settings: input during the burst"; burst_end; return 1; }
        local name=${surface%%.shortcut.filtering}
        name=${name%%.missing}
        grab_window "$wid" "$STILLS/${name//./-}-$look.png"
    done
    burst_end
    log "settings $look: done"
}

# Selection on the sixth tile, the pointer resting on the eighth. Moves the pointer, so it goes last.
hover_still() {
    burst_start dusk top 25
    launch thumbnails 1 || { burst_end; return 1; }
    local wid x y w h
    wid=$(open_switcher) || { burst_end; return 1; }
    for _ in 1 2 3 4; do cli --qa-step=leading >/dev/null; done
    pause 0.5
    read -r x y w h <<<"$("$BIN/pointer" bounds "$wid")"
    still_idle || { burst_end; return 1; }
    "$BIN/pointer" glide $((x + w / 2)) $((y + h / 2)) $((x + w * ${HOVER_FX:-69} / 100)) $((y + h * ${HOVER_FY:-50} / 100)) 0.4
    pause 0.6
    grab_window "$wid" "$STILLS/hover-and-selection-thumbnails-dark.png"
    log "hover: $(scene_check 12)"
    burst_end
}

for part in $parts; do
    case $part in
        switcher) for style in thumbnails appIcons titles; do for theme in 1 0; do switcher_still $style $theme; done; done ;;
        search) for theme in 1 0; do search_still $theme; done ;;
        settings) settings_stills dark; settings_stills light ;;
        hero) "$(dirname "$0")/hero.sh" ;;
        hover) hover_still ;;
    esac
done
