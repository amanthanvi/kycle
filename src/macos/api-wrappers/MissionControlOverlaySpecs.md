# MissionControlOverlay — Specs

## Summary

`MissionControlOverlay.gesture` works out which gesture is on screen from the window manager's surfaces.
`MissionControl.overlayState` reads the on-screen window list once and supplies display sizes on demand. The result is
the only gesture signal on macOS 27, where the Dock no longer posts the `AXExpose*` notifications.
`Windows.updatesBeforeShowing` aborts a summon while Mission Control or App Exposé is reported, so a false
positive here stops the switcher from appearing at all.

## Behavior & edge cases

- Only surfaces owned by the `WindowManager` process count. Only level-19 surfaces from that process
  need their bounds decoded.
- A shield (level 19) counts only when it is at least as large as one of the screens. On some machines
  with macOS 27, a Stage Manager stage icon (66×82, off-screen while the strip is hidden) sits at that
  level while an app window is focused, one per stage. Counting it made every summon abort.
- The first level-19 candidate with bounds triggers one display-size read. All candidates in that
  evaluation share the result, even if it is empty. The next evaluation starts without a snapshot.
- A shield plus the Spaces bar (level 14) in either order is Mission Control. A shield without the
  bar is App Exposé. Both take precedence over Show Desktop.
- With no shield, the Show Desktop overlay (level 18) is Show Desktop.
- A candidate with missing bounds or no available display sizes cannot count as a shield.
- AltTab's own surface events do not invalidate the overlay cache. Its panel IDs cover events before
  the inventory knows their owner; other known AltTab surfaces use the inventory. Unknown owners still
  invalidate it, and destroyed surfaces are checked before their ownership is removed. This avoids a
  window-list round trip between releasing the switcher shortcut and handing back the keyboard.

## Test scenarios

Mirrors `MissionControlOverlayTests.swift` 1:1.

- **testNothingUpIsNoGesture** — an empty list or a level-0 surface and a Spaces bar yield no gesture
  and require no bounds or display sizes.
- **testFullScreenShieldIsAppExpose** — a screen-sized shield: App Exposé.
- **testShieldWithSpacesBarIsMissionControl** — either order yields Mission Control, even with a
  Show Desktop overlay. Only the shield needs bounds.
- **testShowDesktopOverlayIsShowDesktop** — Show Desktop needs no bounds or display sizes.
- **testSmallSurfaceAtShieldLevelIsNotAGesture** — the observed 66×82 off-screen surface at level 19: no gesture.
- **testStageIconsAndShieldShareOneScreenRead** — three stage icons followed by a full-screen shield
  yield App Exposé with one display-size read.
- **testEmptyScreenSizesAreReusedOnlyWithinOneGesture** — two candidates share one empty result.
  A fresh read on the next evaluation detects App Exposé.
- **testShieldMatchesAnyScreenSize** — a shield the size of the second, smaller screen: App Exposé.
- **testOtherOwnersAtShieldLevelAreIgnored** — another app's level-19 window yields no gesture
  and requires no bounds or display sizes.
- **testShieldWithoutBoundsIsNotAGesture** — a failed bounds read yields no gesture and skips display sizes.
