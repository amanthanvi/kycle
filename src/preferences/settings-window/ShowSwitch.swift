import Foundation

/// The "Show …" switches in Customize sit on preferences stored as `hide…` booleans. The switch is
/// on when the item shows; the stored key keeps its name and its meaning ("true" means hidden), so
/// exported settings, settings imported from AltTab, and older versions of Kycle all read a value
/// the same way.
enum ShowSwitch {
    static let hidePreferenceKeys = ["hideStatusIcons", "hideSpaceNumberLabels", "hideColoredCircles"]

    static func isOn(storedHide: Bool) -> Bool {
        !storedHide
    }

    static func storedValue(isOn: Bool) -> String {
        String(!isOn)
    }
}
