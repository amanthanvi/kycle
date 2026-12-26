import Cocoa

class SystemAppearanceEvents {
    private static var observation: NSKeyValueObservation?

    /// `Appearance` reads this property, so observe the property itself. Nothing documents that it has already
    /// changed when `AppleInterfaceThemeChangedNotification` arrives.
    static func observe() {
        observation = NSApplication.shared.observe(\.effectiveAppearance) { app, _ in
            Logger.info { app.effectiveAppearance.name.rawValue }
            // fix layout issues by resetting components
            App.resetPreferencesDependentComponents()
        }
    }
}
