# LoginItemPolicy — Specs

## Summary

`LoginItem` owns "Start at login", which it implements as a launch agent (`~/Library/LaunchAgents/<bundle id>.plist`). At each launch it also takes over a legacy login item (the `LSSharedFileList` Login Items list) that opens this app: it removes the item and turns "Start at login" on, so the user still starts at login, through the launch agent. `LoginItemPolicy` decides which items are this app's.

## Behavior & edge cases

- **This app's item** is one whose bookmark resolves to this app's own bundle path. Another copy named `Kycle.app` (an older download, a development build) is not this app, and its item is left alone.
- **Paths only.** Items are resolved without mounting their volume (#5773), and the match compares paths without touching the disk: resolving symlinks or reading the item's bundle would stat a path that may sit on a dead network share.
- **Development builds** (DEBUG) never look at the login items: both products are named `Kycle.app`, and the item a development build would find is the installed app's. They never write their own launch agent either, whatever the setting says.

## Test scenarios

Mirrors `LoginItemPolicyTests.swift` 1:1.

- **testAnItemResolvingToThisBundleIsThisApps** — an item resolving to the bundle's path, with or without a trailing slash, is this app's.
- **testAnotherCopyWithTheSameNameIsNot** — the installed app's item is not a development build's, and an item for another `Kycle.app` is not the installed app's.
- **testAnItemThatDoesNotResolveIsNot** — no resolved URL, or a URL that is not a file URL, is never this app's.
