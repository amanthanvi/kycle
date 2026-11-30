#!/bin/bash
# The hero images, no text in either:
# - 2880x1800: the whole screen, saved by stills.sh while the dark Thumbnails switcher was open over the dusk
#   backdrop, cropped to 16:10.
# - 1280x640 (the GitHub social preview): a 2:1 frame cannot hold the whole panel from that screen, so the
#   panel as it looked over the dusk (stills/…-on-dusk.png) is set on the same dusk rendered at that size.
set -u
WORK=${PRESS_WORK:-/tmp/kycle-press}
OUT=${PRESS_OUT:?set PRESS_OUT to the press-kit folder}
THEME=${HERO_THEME:-dark}
SOURCE="$WORK/raw/hero-$THEME.png"
PANEL="$OUT/stills/switcher-thumbnails-$THEME-on-dusk.png"
mkdir -p "$OUT/hero"
read -r W _ <<<"$(magick identify -format '%w %h' "$SOURCE")"
magick "$SOURCE" -gravity center -crop "${W}x$((W * 10 / 16))+0+0" +repage -resize 2880x1800! "$OUT/hero/hero-2880x1800.png"
"$WORK/bin/backdrop" png dusk 1280 640 "$WORK/raw/dusk-1280x640.png"
magick "$WORK/raw/dusk-1280x640.png" \( "$PANEL" -resize 1120x560 \) -gravity center -composite "$OUT/hero/hero-1280x640.png"
echo "hero: 2880x1800 and 1280x640 from the $THEME switcher"
