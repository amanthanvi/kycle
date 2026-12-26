# LoginItemPolicy — Specs

## Summary

`LoginItem` owns "Start at login", which it implements as a launch agent (`~/Library/LaunchAgents/<bundle id>.plist`). At each launch it also takes over a legacy login item (the `LSSharedFileList` Login Items list) that opens this app: it removes the item and turns "Start at login" on, so the user still starts at login, through the launch agent. When the user changes "Start at login" while Kycle runs, such an item is removed too, but the choice just made stands: turning it off must not turn it back on. `LoginItemPolicy` decides which items are this app's, and whether a build manages login items at all.

## Behavior & edge cases

- **This app's item** is one whose bookmark resolves to this app's own bundle path. Another copy named `Kycle.app` (an older download, a development build) is not this app, and its item is left alone.
- **Paths only.** Items are resolved without mounting their volume (#5773), and the match compares paths without touching the disk: resolving symlinks or reading the item's bundle would stat a path that may sit on a dead network share.
- **Development builds** (DEBUG) leave login items alone altogether, whatever "Start at login" says: they write no launch agent, remove none, and take over no legacy login item. Writing one would start the build at every login. Removing one could remove the installed app's: the plist is named after the bundle identifier, and a development build may carry the release one. Taking over a legacy item would turn on a "Start at login" the build never applies. A launch agent named after the development identifier that something else left is not removed either.

## Test scenarios

Mirrors `LoginItemPolicyTests.swift` 1:1.

- **testAnItemResolvingToThisBundleIsThisApps** — an item resolving to the bundle's path, with or without a trailing slash, is this app's.
- **testAnotherCopyWithTheSameNameIsNot** — the installed app's item is not a development build's, and an item for another `Kycle.app` is not the installed app's.
- **testADevelopmentBuildLeavesLoginItemsAlone** — a development build manages no login item; a release build does.
- **testAnItemThatDoesNotResolveIsNot** — no resolved URL, or a URL that is not a file URL even with the app's own path, is never this app's.
