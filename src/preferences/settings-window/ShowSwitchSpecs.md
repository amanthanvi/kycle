# ShowSwitch — Specs

## Summary

Customize has three switches worded positively: "Show status icons", "Show Space number labels" and
"Show colored circles on mouse hover". Their preferences are stored as `hideStatusIcons`,
`hideSpaceNumberLabels` and `hideColoredCircles`, with "true" meaning hidden, as they were when the
switches read "Hide …". `ShowSwitch` is the mapping between the two;
`LabelAndControl.makeInvertedSwitch` builds the switch on it.

## Behavior & edge cases

- The switch is on when the stored value is "false", and off when it is "true".
- Turning the switch on stores "false"; turning it off stores "true". Those are exactly the values the
  "Hide …" switch stored when it was turned off and on, so exported settings, settings imported from
  AltTab, and older versions of Kycle read every value the same way.
- The keys keep their `hide…` names; nothing is migrated.
- Defaults are unchanged: status icons and colored circles show, Space number labels are hidden.

## Test scenarios

Mirrors `ShowSwitchTests.swift` 1:1.

- **testTurningShowOffStoresWhatTurningHideOnStored** — off stores "true", as Hide-on did.
- **testTurningShowOnStoresWhatTurningHideOffStored** — on stores "false", as Hide-off did.
- **testExistingStoredValuesDisplayAsTheirOpposite** — a stored "true" shows the switch off, "false" on.
- **testRoundTripKeepsTheStoredValue** — reading a stored value into the switch and writing it back changes nothing.
- **testKeysKeepTheirHideNames** — the stored keys are the `hide…` ones.
