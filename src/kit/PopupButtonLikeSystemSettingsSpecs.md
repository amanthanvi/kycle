# PopupButtonLikeSystemSettings

## Summary

A pop-up button as wide as the item it shows, like those of System Settings. AppKit's own is as wide
as its widest item. The size comes from measuring a second button that holds only the shown item.

## Behavior & edge cases

- Selecting another item changes the size to that item's.
- Buttons that show the same text in the same style share one measurement, which is kept while the
  app runs. A different title, bezel, arrow or image position has its own.
- An item with an image is measured by every button: the title does not say how large the image is.
- The size is the same in light, dark and Increase Contrast, so none of them empties the shared sizes.

## Test scenarios

Mirrors `PopupButtonLikeSystemSettingsTests.swift` 1:1.

- **testEveryButtonIsAsWideAsItsSelectedItemAlone** — 60 random titles in several scripts, three buttons each, against a stock pop-up holding only that title.
- **testButtonsThatLookTheSameShareOneMeasurement** — a second button with the same title adds no measurement.
- **testAButtonFollowsItsSelection** — picking a wider item widens the button; picking the first one again restores its size.
- **testAButtonStyledDifferentlyIsMeasuredForItself** — the same title with another bezel and arrow has a size of its own.
- **testAnItemWithAnImageIsNotShared** — the same title with a small and a large image gives two sizes and stores neither.
- **testTheSizeIsTheSameInEveryAppearance** — light, dark and both Increase Contrast appearances give one size.
