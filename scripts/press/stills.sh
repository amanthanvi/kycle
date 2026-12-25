#!/bin/bash
# Stills of the demo scene and of Settings, for the press kit. See README.md.
# usage: PRESS_OUT=<folder> scripts/press/stills.sh [switcher] [search] [settings] [hero] [hover]
source "$(dirname "$0")/lib.sh"
STILLS="$OUT/stills"
RAW="$WORK/raw"
mkdir -p "$STILLS" "$RAW"
build_tools || exit 1
parts=${*:-switcher search settings hero hover}
for part in $parts; do case $part in switcher|search|settings|hero|hover) ;; *) log "no part is named $part; the parts: switcher search settings hero hover"; exit 2 ;; esac; done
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
    screencapture -x -o -l"$wid" "$RAW/mask.png" &&
        screencapture -x -R"$x,$y,$w,$h" "$RAW/under.png" &&
        magick "$RAW/under.png" -resize "$(magick identify -format '%wx%h!' "$RAW/mask.png")" \
            \( "$RAW/mask.png" -alpha extract \) -compose CopyOpacity -composite "$out"
}

# A middle tile selected; the first summon selects the second tile.
drive_switcher() {
    open_switcher || return 1
    for _ in 1 2 3 4; do cli --qa-step=leading >/dev/null; done
    pause 0.8
}

drive_search() {
    open_switcher || return 1
    pause 0.5
    cli --qa-search >/dev/null
    pause 0.3
    cli --qa-type=launch >/dev/null
    pause 0.8
}

# still <switcher|search> <style> <theme> <tiles>: one launch per picture.
still() {
    local shot=$1 style=$2 theme=$3 tiles=$4 name wid check
    name="$shot-$(style_name "$style")-$(theme_name "$theme")"
    for attempt in 1 2 3; do
        burst_start dusk top 25
        launch "$style" "$theme" || { burst_end; continue; }
        wid=$("drive_$shot") || { log "$name: no switcher"; burst_end; continue; }
        check=$(scene_check "$tiles")
        still_idle || { log "$name: input during the burst; redoing"; burst_end; continue; }
        [ "${check%% *}" = ok ] || { log "$name: $check; redoing"; burst_end; continue; }
        if grab_glass "$wid" "$STILLS/$name-on-dusk.png" &&
            { [ "$style" = appIcons ] || grab_window "$wid" "$STILLS/$name.png"; } &&
            { [ "$name" != switcher-thumbnails-dark ] || screencapture -x "$RAW/hero-dark.png"; }; then
            burst_end
            log "$name: $check"
            return 0
        fi
        burst_end
        log "$name: a capture failed; redoing"
    done
    log "$name: FAILED"
    return 1
}

# All Settings pages of one look in one launch, with the switcher's theme left at its default (System). `permissions.missing` is the window as a first launch shows it.
settings_stills() {
    local look=$1 status=0
    burst_start dusk normal 28
    launch thumbnails 2 || { burst_end; return 1; }
    cli --qa-look="$look" >/dev/null
    for surface in settings.appearance settings.controls.shortcut.filtering settings.general settings.exceptions about permissions.missing; do
        cli --qa-open="$surface" >/dev/null || { log "$surface: could not be opened"; status=1; continue; }
        local wid
        wid=$(shown_wid) || { log "$surface: nothing shown"; status=1; continue; }
        pause 0.3
        still_idle || { log "settings: input during the burst"; burst_end; return 1; }
        local name=${surface%%.shortcut.filtering}
        name=${name%%.missing}
        grab_window "$wid" "$STILLS/${name//./-}-$look.png" || { log "$surface: capture failed"; status=1; }
    done
    burst_end
    [ $status = 1 ] || log "settings $look: done"
    return $status
}

# Selection on the sixth tile, the pointer resting on the eighth. Moves the pointer, so it goes last.
hover_still() {
    burst_start dusk top 25
    launch thumbnails 1 || { burst_end; return 1; }
    local wid x y w h check
    wid=$(open_switcher) || { burst_end; return 1; }
    for _ in 1 2 3 4; do cli --qa-step=leading >/dev/null; done
    pause 0.5
    read -r x y w h <<<"$("$BIN/pointer" bounds "$wid")"
    still_idle || { burst_end; return 1; }
    "$BIN/pointer" glide $((x + w / 2)) $((y + h / 2)) $((x + w * 69 / 100)) $((y + h * 50 / 100)) 0.4
    pause 0.6
    check=$(scene_check 12)
    log "hover: $check"
    [ "${check%% *}" = ok ] && grab_window "$wid" "$STILLS/hover-and-selection-thumbnails-dark.png"
    local status=$?
    burst_end
    return $status
}

# The hero images, no text in either:
# - 2880x1800: the whole screen, saved while the dark Thumbnails switcher was open over the dusk backdrop,
#   cropped to 16:10.
# - 1280x640 (the GitHub social preview): a 2:1 frame cannot hold the whole panel from that screen, so the
#   panel as it looked over the dusk (stills/…-on-dusk.png) is set on the same dusk rendered at that size.
hero() {
    local w
    mkdir -p "$OUT/hero"
    w=$(magick identify -format %w "$RAW/hero-dark.png") || return 1
    magick "$RAW/hero-dark.png" -gravity center -crop "${w}x$((w * 10 / 16))+0+0" +repage -resize 2880x1800! "$OUT/hero/hero-2880x1800.png" || return 1
    "$BIN/backdrop" png dusk 1280 640 "$RAW/dusk-1280x640.png" || return 1
    magick "$RAW/dusk-1280x640.png" \( "$STILLS/switcher-thumbnails-dark-on-dusk.png" -resize 1120x560 \) -gravity center -composite "$OUT/hero/hero-1280x640.png" || return 1
    log "hero: 2880x1800 and 1280x640 from the dark switcher"
}

failed=0
for part in $parts; do
    case $part in
        switcher) for style in thumbnails appIcons titles; do for theme in 1 0; do still switcher $style $theme 12 || failed=1; done; done ;;
        search) for theme in 1 0; do still search thumbnails $theme 4 || failed=1; done ;;
        settings) for look in dark light; do settings_stills $look || failed=1; done ;;
        hero) hero || { log "hero: FAILED"; failed=1; } ;;
        hover) hover_still || { log "hover: FAILED"; failed=1; } ;;
    esac
done
exit $failed
