# Dock badges

Read the Dock on the accessibility scheduler and index running app items by bundle URL.
A read with no identifiable running app cannot say whether a badge disappeared.
A valid read can clear badges even when every label is absent. The first item for a
URL wins. Accessory apps and apps without a bundle URL never inherit another app's badge.

Apply the result once per tracked app. A search, close or reorder can move windows while
the read is pending. Update each tile from the app it currently displays, including its
VoiceOver help. Create a badge view only when a label is present. Reuse it when the size
matches and anchor it to the top right of the current icon after laying out the text.

## Test scenarios

- **testRequiresAnIdentifiableDockItem** treats an empty read or a list of missing URLs as inconclusive.
- **testOnlyRegularAppsWithAMatchingURLGetTheirBadge** checks lookup by bundle URL and the first of two labels.
- **testAnUnbadgedFirstItemClearsTheBadge** keeps the first result even when a duplicate has a label.
