# Native illustrations

The SVG files are the editable artwork. Each opens independently with English text and embedded JPEG pictures. Window frames, app-icon silhouettes, switchers and lettering remain vector. No build step or raster conversion is needed to edit them.

The visual reference was upstream AltTab's separate website repository, which Kycle does not have and which does not appear to be public, so the following paths and commits cannot be resolved here: its `docs/design/vector-assets/scenes.mjs` and `reference-shapes.json` at commit `41bd90f3d0f11fbedbaa5485734269265f6e0f90`, including the compact App Icons spacing from `fab3b2880413b4f5a894144adf360bde1cec53a8`. Compositions are adapted to native card sizes and omit that website's menu bar. Repeated paths, icon groups and images use local `<defs>` / `<use>` references. These preserve native placement without the symbol viewports that differ between native and browser renderers.

- `settings-*`: all three style cards and the matching Customize examples. Used by Settings.
- `permission-*`: Device Control and Screen Recording explanations.

Text carries stable `data-i18n` identifiers with English defaults. Text that reads the same in every language (digits, key glyphs, key names) has no `data-i18n`, so it is drawn as written and never sent to translators. Keep `font-family`, `font-size`, `data-max-width`, `data-min-font-size`, anchors and clip bounds on each text item. The shared native drawer supplies existing translations, measures the resolved text, shrinks to the declared minimum, and truncates by complete characters if necessary. Keep clips inside any RTL positioning wrapper. `data-dark-fill` supplies theme-dependent labels; `data-rtl-transform` repositions before/after panels without mirroring their contents.

The app targets macOS 12.0 and draws illustrations using public Core Graphics and Core Text. Run `python3 scripts/assets/compile_illustrations.py` after editing the SVGs. It generates `resources/native-illustrations/scenes.plist` plus shared, separate JPEGs; only that directory ships in the app. The SVGs remain independently editable source files. Run the compiler with `--check` to verify generated files are current. The compiler intentionally supports only the primitives used here and rejects unsupported features rather than losing them.

The drawer reuses shared paths, gradients, JPEGs and prepared text. Localization, theme and RTL remain runtime choices, with no per-locale artwork files. The native renderer was verified on macOS 12.7.6, 13.7.4 and 27.0.1; no 12.0 or Intel runtime test is implied.

The existing `scripts/l10n/extract_l10n_strings.sh` workflow also extracts SVG defaults
through `svg_strings.py`. It feeds temporary source into genstrings; no duplicate English catalog or locale-specific SVG is shipped.

## Optimization

Run `npx --yes svgo@4.1.0 --config scripts/assets/svgo.config.mjs -f resources/svg-illustrations` after editing. The configuration preserves the text attributes and grouping used by localization, dark appearance and RTL positioning. Do not replace it with the default preset: inherited fonts or transformed clipping groups can change native rendering. Stable localization IDs live in `data-i18n`; internal SVG reference IDs may be shortened.

## App icons and names

The apps in the scenes are fictional: "Browser" is a ringed planet on a teal tile and "Lists" is three ticked rows on a coral tile, both drawn as plain geometry in each SVG. Do not draw real apps' icons or use their names; the label of an app is translated like any other text. The backdrop is a dusk in the app icon's violet.

## Embedded pictures

The pictures inside the mock windows (a mountain lake with a blossoming branch, and a bowl of noodle soup) are original to this project: `scripts/assets/generate_illustration_images.py` draws them in code, with no photographs or third-party images. Each `<image>` names its picture with `data-artwork`. To regenerate them, or after changing an image's size, run `pip install -r scripts/assets/requirements.txt` once (the output depends on the pinned Pillow version), then `python3 scripts/assets/generate_illustration_images.py` and `python3 scripts/assets/compile_illustrations.py`. To add a picture, add a drawing function to the script's `ARTWORK` table and reference it with `data-artwork` on an `<image>` whose `xlink:href` is `data:image/jpeg;base64,`.

Embed each distinct JPEG once per SVG and reference it locally. The script encodes optimized JPEG quality 82 with 4:2:0 chroma subsampling, sized for the largest native view at 2× Retina density: Settings previews are 496 points wide and permission scenes 378. The root's `data-raster-width` records that whole-scene pixel budget; the script sizes each picture from its own `width` and `height`, so never place one, or a `<use>` of one, under a `scale()` or a scaling `matrix()`. Smaller cards reuse the same standalone SVG, so some downsampling at smaller view sizes is intentional.

Compare native renders at the largest view size after changing paths, references or pictures. Include light/dark appearance and long/RTL substitutions; browser output alone does not establish native compatibility. Keep SVG text editable and never convert lettering or complete scenes to bitmap images.
