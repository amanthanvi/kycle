# SegmentSymbol — Specs

## Summary

Segmented controls in Settings draw an SF Symbol beside each segment's label
(`LabelAndControl.segmentImage`). `SegmentSymbol` holds that glyph's size and the spacing around it.

## Behavior & edge cases

- Icons get a margin for anti-aliasing and a wider gap before the label (`SegmentSymbol.spacing`).
- The spacing only comes out of slack: AppKit truncates a segment's label as soon as image + gap + label
  exceed the segment width, so a label that fit beside the bare glyph never starts truncating because of it.

## Test scenarios

Mirrors `SegmentSymbolTests.swift` 1:1.

- **testSymbolSpacingWithRoomToSpare** — with slack, the glyph gets its full margins and extra gap.
- **testSymbolSpacingNeverExceedsSlack** — the spacing never pushes a label that fit into truncation.
- **testSymbolSpacingIsZeroForLabelsThatAlreadyTruncate** — no slack, no spacing.
