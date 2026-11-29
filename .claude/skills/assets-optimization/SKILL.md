---
name: assets-optimization
description: Audit and optimize every image asset shipped with Kycle. Apply the right format per asset class (PDF for the menubar vectors, SVG compiled to a native scene file plus JPEGs for the illustrations, system symbols drawn at runtime) and the right post-processing (strip Figma cruft from PDFs, svgo for the SVG sources). Use whenever new assets are added, when the bundle size needs shrinking, or whenever you want a full assets audit.
---

# /assets-optimization — Kycle asset audit and optimization

## Goal

Every byte that ships in `Kycle.app/Contents/Resources/` should justify itself. Vectors stay vector, and nothing carries metadata, color profiles, accessibility tags, or producer signatures that AppKit doesn't use.

This skill applies a known-good pipeline to each asset class. It is opinionated about the right format and the right tool for each kind of content.

## When to use

- A designer drops new exports into `~/Desktop/` or `resources/`.
- Someone asks "why is the bundle so big?".
- After adding or editing a menubar icon variant or an illustration.
- Periodic audit when nothing else is broken.

## Step 1: Inventory

Run a one-shot enumeration so you know what you're working with:

```sh
find resources -type f \( -iname '*.pdf' -o -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.svg' -o -iname '*.plist' \) \
  -exec ls -la {} \; | awk '{printf "%8d  %s\n", $5, $9}' | sort -k2
```

Group what you see by directory. The buckets are:

- `resources/icons/menubar/` — `menubar-0.pdf` to `menubar-5.pdf`, the template and color icons shown in the macOS menubar. Their numbering is persisted in preferences; don't renumber.
- `resources/icons/app/app.png` — the app icon (`CFBundleIconFile` in `Info.plist` is `app.png`, and `App.appIcon` loads it). **Don't touch** unless the icon itself is being redesigned.
- `resources/svg-illustrations/` — the editable SVG sources of the Settings and permission illustrations. They do not ship.
- `resources/native-illustrations/` — `scenes.plist` plus the shared JPEGs, generated from the SVGs by `scripts/assets/compile_illustrations.py`. This is what ships. Never edit by hand.
- `resources/l10n/` — strings, not images; out of scope here.
- `assets/` (repo root, not under `resources/`, so the command above doesn't list it) — the editable SVG sources of the app icon (`icon.svg`) and of `menubar-0` to `menubar-2`. They do not ship, and no script converts them: when one changes, re-export its PNG or PDF by hand and commit both.

For each asset, decide what category it falls into:

| Source content | Right format | Why |
|---|---|---|
| Custom vector design (Figma/Sketch/Illustrator) used as an image | **PDF** | PDF is the vector container AppKit reads natively (used for the menubar icons). |
| Illustration with text and mock windows | **SVG source, compiled** | Edit `resources/svg-illustrations/*.svg`, then compile; see Step 4 and `resources/svg-illustrations/README.md`. |
| SF Symbol (Apple system glyph) | **Nothing in the bundle** | Draw it at runtime from the system: add a case to the `Symbols` enum in `src/kit/SymbolImages.swift` and use `NSImage.fromSymbol(.foo, pointSize:)`. See Step 3. |
| Tiny pixel-precise UI sprite | **PNG @2x** | Below ~40×40px the PDF overhead exceeds the bitmap savings. PNG wins. |

If an asset is in the wrong format, flag it. If it's in the right format but unoptimized, run the matching pipeline below.

## Step 2: Vector PDFs — Figma exports

Figma's "Export → PDF" output is bloated. For each menubar or icon vector PDF that came from Figma, you can strip ~50–75% of the bytes without losing a single rendered pixel. The script then rounds path coordinates to 3 decimals and shrinks sampled gradients to 13x13, which halves the menubar icons again for at most 3/255 of difference at @2x/@3x (see the constants atop the script).

What Figma adds that AppKit doesn't need:

1. **Embedded ICC color profile** (`/ICCBased ...`, ~3.2 KB compressed). Replace every `[/ICCBased N R]` reference with `/DeviceRGB` (or `/DeviceGray` for monochrome). Patches needed in:
   - the page `Resources/ColorSpace` dict
   - every Form XObject's `Resources/ColorSpace` dict (these are streams, not plain dicts — pikepdf's `pdf.objects` will only catch them if you accept both `Dictionary` and `Stream`)
   - every Image XObject's direct `/ColorSpace` key
   - every Shading dict inside `Pattern` entries (Figma's color icons use 8+ patterns, each with its own `/ColorSpace N R` reference)
2. **`/Metadata`** XMP packet (~830 B) — Figma's XML manifest.
3. **`/StructTreeRoot`, `/ParentTree`, `/StructElem`** — accessibility tags ("Document" / "Part" structural roles). AppKit's PDF renderer ignores them.
4. **`/Info` dict** — `Producer="Figma"`, `Title="Menubar 22x22@1x white"`. In Figma's exports the Info dict sometimes lives **inline inside the Catalog** rather than at the trailer level, so deleting `pdf.docinfo` isn't enough — also `del root[Name('/Info')]`.
5. **`/Lang`, `/MarkInfo`, `/Annots`, `/StructParents`, `/Tabs`** — empty or trivial page-level entries.
6. **`/ProcSet [/PDF]`** — deprecated since PDF 1.4.

Use the script:

```sh
python3 scripts/assets/optimize_figma_pdf.py resources/icons/menubar/*.pdf
```

It edits in place and prints the savings per file. The script needs `pikepdf` (`pip3 install --user --break-system-packages pikepdf`). For the final 1–2% squeeze, optionally follow with `mutool clean -ggg -z` and `qpdf --object-streams=generate --recompress-flate --compression-level=9` (both from Homebrew: `mupdf-tools`, `qpdf`).

Verify each file still renders by sips'ing it back to PNG and eyeballing:

```sh
for f in resources/icons/menubar/*.pdf; do
  sips -s format png "$f" --out "/tmp/$(basename $f .pdf).png" -Z 300 >/dev/null 2>&1
done
```

Open the PNGs in Preview to confirm nothing visual changed. To compare before and after at device resolution, `python3 scripts/assets/pdf_visual_diff.py` renders the changed PDFs side by side (needs `mutool`); `git diff` shows PDFs as decompressed text once `git config diff.pdf.textconv scripts/assets/pdf_textconv.sh` is set in your clone (needs `qpdf`).

## Step 3: SF Symbols

Never bundle an Apple font or SF Symbol artwork (no font subset, PDF, PNG or copied path data): Apple's licence for the SF fonts and symbols forbids redistributing them, which a GPL-3.0 app shipped to the public would do, so symbols are only ever drawn at runtime through `NSImage(systemSymbolName:)`.

## Step 4: Illustrations (SVG → native scenes)

The illustrations are authored as SVG in `resources/svg-illustrations/` and compiled; the app never reads the SVGs. `resources/svg-illustrations/README.md` is the authority on the details. The short version:

```sh
npx --yes svgo@4.1.0 --config scripts/assets/svgo.config.mjs -f resources/svg-illustrations   # after editing SVGs; never use the default preset
pip install -r scripts/assets/requirements.txt                                                  # once; output depends on the pinned Pillow
python3 scripts/assets/generate_illustration_images.py                                          # only to regenerate the embedded pictures
python3 scripts/assets/compile_illustrations.py                                                 # regenerates resources/native-illustrations/
python3 scripts/assets/compile_illustrations.py --check                                         # verifies they are current (also run by ai/build.sh and ai/test.sh)
```

The embedded pictures are drawn in code by `generate_illustration_images.py` and encoded as JPEG quality 82; there are no photographs or third-party images, and none should be added. Keep text as SVG text, and never convert lettering or complete scenes to bitmaps.

## Step 5: pbxproj registration

Whenever you add, remove, or rename a resource (e.g. `menubar-N.pdf`), update [alt-tab-macos.xcodeproj/project.pbxproj](alt-tab-macos.xcodeproj/project.pbxproj). The places that need patching:

1. **PBXBuildFile section** — comment + the comment inside `fileRef = ... /* name.ext */`.
2. **PBXFileReference section** — comment, `lastKnownFileType` (e.g. `image.pdf`, `image.png`), and `path = "name.ext"`.
3. **PBXGroup section** — the file's entry inside its parent group's `children`.
4. **PBXResourcesBuildPhase section** — the entry in the main app target's `files`.

For new files, generate new 24-char uppercase-hex object IDs (`python3 -c "import secrets; print(secrets.token_hex(12).upper())"`) and insert in all four places.

If you removed an asset entirely (file deleted from disk), delete its entries from pbxproj — otherwise the build fails with "missing file" or ships dangling references. `resources/native-illustrations/` is picked up as a folder, so regenerating its JPEGs needs no pbxproj edit (check `git status` to confirm the project file is unchanged).

## Step 6: Verify

```sh
bash ai/build.sh        # must show ** BUILD SUCCEEDED **
bash ai/run.sh          # launch the app and visually inspect every asset
```

Walk through every UI surface that loads an asset:

- Menubar icon (each choice under Settings → General → Menubar icon)
- Settings sidebar — tab icons (system SF Symbols drawn at runtime)
- Permissions window — open by revoking a permission
- Settings → Appearance — illustration thumbnails change per show/hide row

Compare `git diff --stat` before committing. Asset replacements should net negative on bundle size.

## Reporting

After the run, report:

- File-by-file before/after sizes for everything that changed.
- Total bundle delta in KB.
- Any files left untouched and why (e.g., `app.png` — the app icon).
- The tool settings used.
- Anything the visual review revealed.
