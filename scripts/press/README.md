# Press-kit captures

Screenshots and recordings of the real app for the README, the website and the launch video, taken over a
fictional scene so nothing from the Mac they are taken on can appear.

## The scene

A Debug build started with `--benchmark suite --bench-scene=demo --bench-hold` fills the switcher with
`DemoScene` (`src/debug/DemoScene.swift`): twelve windows of eight fictional apps, with icons and window
pictures drawn in code (`DemoSceneArt.swift`). No real process is admitted to the model in that mode, and the
switcher is opened and driven over the command-line port (`--qa-open=switcher`, `--qa-step=leading`,
`--qa-search`, `--qa-type=…`; `src/debug/QaSwitcherDrive.swift`), never with posted key events, which would
also reach the owner's own switcher and the frontmost app. Release builds and ordinary Debug runs never see
any of it.

```sh
DerivedData/Build/Products/Debug/Kycle.app/Contents/MacOS/Kycle --qa-pristine-prefs --qa-no-menu \
  --benchmark suite --bench-scene=demo --bench-style=thumbnails --bench-hold -appearanceTheme 1 -AppleAccentColor 4
```

## Scripts

Build first (`bash ai/build.sh`), then, with `PRESS_OUT` set to the output folder:

- `stills.sh [switcher] [search] [settings] [hero] [hover]`: PNGs into `$PRESS_OUT/stills`, hero images into
  `$PRESS_OUT/hero`.
- `clips.sh [clip …]`: `.mov` recordings into `$PRESS_OUT/clips`, 60 frames per second. An unknown name lists the clips.
- `review.sh <clip.mov> …`: contact sheets of each clip's first, last, every 10th and every changed frame, for checking.

`stills.sh` and `review.sh` need ImageMagick (`magick`), and `review.sh` also `ffmpeg`. Both capture scripts exit
nonzero if a picture or clip failed.

Both use `lib.sh`. Each burst on screen waits until the keyboard and mouse have been idle for 120 seconds,
stays under about 30 seconds, and is redone if the idle time shows someone touched the Mac during it, if the
model holds anything but the twelve synthetic windows, or if the tile count is wrong. It always ends with the
switcher closed, the Debug build and the backdrop stopped by their exact PIDs, the pointer back where it was
and the previously frontmost app in front. Only the hover shots move the pointer, so they run last.

Tools (`tools/`, compiled into `$PRESS_WORK/bin`, default `/tmp/kycle-press/bin`):

- `backdrop`: a full-screen dusk or dark backdrop that closes itself; `top` sits just under the switcher,
  `normal` lets Settings come in front of it.
- `record`: ScreenCaptureKit recording of the main display showing only the backdrop's and the Debug
  build's windows (no menu bar, Dock, notifications or other apps), written at a constant 60 frames per
  second as HEVC.
- `qacli`: one command to the Debug build's port (`com.amanthanvi.kycle.dev.cli` only).
- `pointer`, `front`: pointer moves (never clicks) and the frontmost app.

## How each picture is taken

- Thumbnails and Titles, Settings, About, Permissions: `screencapture -l`, the window alone with its shadow,
  transparent around it.
- App Icons is clear glass, and `screencapture -l` leaves out what shows through it: it is taken from the
  screen over the dusk backdrop and masked with the window's own outline, so the outside stays transparent.
- Hero images: the whole screen with the dark Thumbnails switcher over the dusk, cropped.

Not recorded: the quick double tap that switches to the previous window. The demo windows are synthetic, so
switching between them changes nothing on screen.
