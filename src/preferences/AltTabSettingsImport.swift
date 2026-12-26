import Foundation

/// Adopts the settings of an AltTab installation on Kycle's first launch, so someone switching keeps their
/// shortcuts and appearance. AltTab's domains are only read, never written.
enum AltTabSettingsImport {
    static let bundleIdentifier = "com.lwouis.alt-tab-macos"
    /// AltTab's licence suite, where its Pro gate kept the choices it downgraded when a trial or licence ended.
    static let licenceSuiteName = "\(bundleIdentifier).license"
    /// `true` once the import ran, and after "Reset settings": a reset must leave Kycle on its defaults rather than
    /// import AltTab's again on the next launch, which, like a first launch, has no `preferencesVersion`. `false`
    /// while AltTab's raw values are staged, so a launch that died mid-import imports again instead of keeping them.
    static let doneKey = "altTabImportDone"
    /// Injectable so tests supply AltTab's domains as fixtures. A build that still carries AltTab's own
    /// identifier would be reading itself, so it reads nothing.
    static var readDomain: (String) -> [String: Any]? = { name in
        App.bundleIdentifier == bundleIdentifier ? nil : UserDefaults.standard.persistentDomain(forName: name)
    }
    /// Owned keys that record what happened to AltTab's install rather than a choice. Without
    /// `settingsWindowShownOnFirstLaunch` Kycle opens its Settings once, showing the imported values. Without
    /// `screenRecordingPermissionSkipped` Kycle asks for Screen Recording itself: macOS grants it per app, so
    /// AltTab's answer says nothing about Kycle, and nothing clears that flag once AltTab was granted later.
    private static let excludedOwnedKeys: Set<String> = ["settingsWindowShownOnFirstLaunch", "screenRecordingPermissionSkipped"]
    /// Not an owned preference, but the user's choice: `LanguagePreference` writes the app language here.
    private static let extraKeys: Set<String> = ["AppleLanguages"]
    /// Bookkeeping the importing launch writes for itself.
    private static let bookkeepingKeys: Set<String> = ["preferencesVersion", "isFreshInstall", doneKey]

    /// A choice AltTab's Pro gate replaced with `freeIndex`, keeping the original under `rememberedKey` (as an
    /// Int in the licence suite, prefixed `proTransition.`) until a purchase restored it.
    private struct Downgrade {
        let key: String
        let rememberedKey: String
        let freeIndex: String
        let caseCount: Int
    }

    /// AltTab 11.x `ProGatedPreferences`: style → thumbnails, size auto → medium, search-on-release → do nothing,
    /// globally and on shortcut 1's overrides.
    private static let downgrades = [
        Downgrade(key: "appearanceStyle", rememberedKey: "rememberedAppearanceStyle", freeIndex: "0", caseCount: 3),
        Downgrade(key: "appearanceSize", rememberedKey: "rememberedAppearanceSize", freeIndex: "1", caseCount: 4),
        Downgrade(key: "shortcutStyle", rememberedKey: "rememberedShortcutStyle", freeIndex: "1", caseCount: 3),
        Downgrade(key: "appearanceStyleOverride", rememberedKey: "rememberedAppearanceStyleOverride", freeIndex: "0", caseCount: 3),
        Downgrade(key: "appearanceSizeOverride", rememberedKey: "rememberedAppearanceSizeOverride", freeIndex: "1", caseCount: 4),
        Downgrade(key: "shortcutStyleOverride", rememberedKey: "rememberedShortcutStyleOverride", freeIndex: "1", caseCount: 3),
    ]

    /// Runs only while Kycle has no preferences of its own. AltTab's values are staged into `domainName`, migrated
    /// by `migrate` from AltTab's version stamp, then cut down to the keys Kycle keeps. Returns whether anything
    /// was imported.
    static func importIfFirstLaunch(_ defaults: UserDefaults, _ domainName: String, _ ownedKeys: Set<String>, _ migrate: (String) -> Void) -> Bool {
        let existing = defaults.persistentDomain(forName: domainName) ?? [:]
        guard domainName != bundleIdentifier, isFirstLaunch(existing, ownedKeys) else { return false }
        guard let source = readDomain(bundleIdentifier), !source.isEmpty else {
            discardStagedImport(defaults, domainName, existing)
            return false
        }
        defaults.setPersistentDomain(source.filter { !bookkeepingKeys.contains($0.key) }.merging([doneKey: false]) { $1 }, forName: domainName)
        if let version = source["preferencesVersion"] as? String { migrate(version) }
        let kept = keptKeys(ownedKeys)
        var imported = (defaults.persistentDomain(forName: domainName) ?? [:]).filter { kept.contains($0.key) }
        let restored = restoreDowngradedChoices(&imported)
        mirrorUpdatePolicyToSparkle(&imported)
        if !imported.isEmpty { imported[doneKey] = true }
        defaults.setPersistentDomain(imported, forName: domainName)
        Logger.info { "AltTab \(source["preferencesVersion"] ?? "nil"): imported \(imported.keys.sorted()), restored \(restored), skipped \(source.keys.filter { imported[$0] == nil }.sorted())" }
        return !imported.isEmpty
    }

    /// A process's language is fixed by its first localized string, bundled resource, `object(forInfoDictionaryKey:)` or
    /// `NSApplication.shared` (measured on macOS 27.2). The import comes after all of them, and can't come before:
    /// `Preferences.ownedKeys` loads ShortcutRecorder's resources. So main.swift first copies the language the import
    /// will bring, none included, and only into a domain the import is sure to take: an empty or a staged one.
    static func adoptLanguageBeforeItIsFixed(_ defaults: UserDefaults, _ domainName: String) {
        let existing = defaults.persistentDomain(forName: domainName) ?? [:]
        guard domainName != bundleIdentifier, existing.isEmpty || existing[doneKey] as? Bool == false else { return }
        defaults.set(readDomain(bundleIdentifier).flatMap(PreferencesMigrations.appleLanguages), forKey: "AppleLanguages")
    }

    /// A domain marked `doneKey = false` holds only what an interrupted import staged: AltTab's raw values, which the
    /// caller would otherwise stamp with Kycle's version. With no AltTab domain to import again, the launch starts
    /// from Kycle's defaults instead.
    private static func discardStagedImport(_ defaults: UserDefaults, _ domainName: String, _ existing: [String: Any]) {
        guard existing[doneKey] as? Bool == false else { return }
        defaults.setPersistentDomain([:], forName: domainName)
        Logger.info { "AltTab's domain is gone; discarded the values an interrupted import staged: \(existing.keys.sorted())" }
    }

    private static func isFirstLaunch(_ existing: [String: Any], _ ownedKeys: Set<String>) -> Bool {
        if existing[doneKey] as? Bool == false { return true }
        return existing[doneKey] == nil && existing["preferencesVersion"] == nil && !existing.keys.contains(where: ownedKeys.contains)
    }

    private static func keptKeys(_ ownedKeys: Set<String>) -> Set<String> {
        ownedKeys.subtracting(excludedOwnedKeys).union(extraKeys)
    }

    /// A remembered choice is restored only over the value the gate wrote: a different value is one the user
    /// picked after the downgrade.
    private static func restoreDowngradedChoices(_ imported: inout [String: Any]) -> [String] {
        let licence = readDomain(licenceSuiteName) ?? [:]
        return downgrades.compactMap { d in
            guard imported[d.key] as? String == d.freeIndex,
                  let remembered = licence["proTransition.\(d.rememberedKey)"] as? Int,
                  (0..<d.caseCount).contains(remembered) else { return nil }
            imported[d.key] = String(remembered)
            return d.key
        }
    }

    /// Sparkle's own keys are what `UserDefaultsEvents` reads back into `updatePolicy` at launch, so without them
    /// the imported policy would be replaced by Sparkle's defaults. Indexes are `UpdatePolicyPreference`'s.
    private static func mirrorUpdatePolicyToSparkle(_ imported: inout [String: Any]) {
        guard let policy = imported["updatePolicy"] as? String, ["0", "1", "2"].contains(policy) else { return }
        imported["SUEnableAutomaticChecks"] = policy != "0"
        imported["SUAutomaticallyUpdate"] = policy == "2"
    }
}
