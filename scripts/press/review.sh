#!/bin/bash
# Contact sheets for reviewing recordings: for each clip, its first and last frames, every 10th frame, and
# every frame where the picture changes noticeably (where a half-drawn or torn frame would show).
# usage: scripts/press/review.sh <clip.mov> [...]   sheets go to $PRESS_WORK/review/<clip>-*.jpg
set -u
WORK=${PRESS_WORK:-/tmp/kycle-press}
for clip in "$@"; do
    name=$(basename "$clip" .mov)
    dir="$WORK/review/$name"
    rm -rf "$dir" && mkdir -p "$dir/every" "$dir/change"
    ffmpeg -v error -i "$clip" -vf "select='not(mod(n\,10))+eq(n\,0)',scale=480:-1" -fps_mode vfr "$dir/every/%03d.png"
    ffmpeg -v error -sseof -0.02 -i "$clip" -frames:v 1 -vf scale=480:-1 "$dir/every/zzz-last.png" -y
    ffmpeg -v error -i "$clip" -vf "select='gt(scene\,0.004)',scale=1000:-1" -fps_mode vfr -frame_pts 1 "$dir/change/%05d.png"
    magick montage "$dir"/every/*.png -tile 7x -geometry +2+2 -background '#333' "$WORK/review/$name-every.jpg"
    ls "$dir"/change/*.png >/dev/null 2>&1 && magick montage "$dir"/change/*.png -tile 4x -geometry +2+2 -background '#333' "$WORK/review/$name-change.jpg"
    echo "$name: $(ls "$dir/every" | wc -l | tr -d ' ') sampled, $(ls "$dir/change" | wc -l | tr -d ' ') changes"
done
