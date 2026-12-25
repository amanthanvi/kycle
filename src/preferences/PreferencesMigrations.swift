import Cocoa

class PreferencesMigrations {
    /// What the migrations read and write. A settings file import, and the first launch's look at AltTab's language, point it
    /// at a copy for the length of one call on the main thread, and tests at an isolated suite; otherwise it is `.standard`.
    static var defaults = UserDefaults.standard
    /// The name of `defaults`' persistent domain; a test injecting a suite injects its name with it.
    static var domainName = App.bundleIdentifier
    /// Whether this install started without saved preferences; it decides between onboarding and Settings
    /// on a first launch. Kept apart from `preferencesVersion`, which every launch overwrites, so a first
    /// launch left unfinished still resumes onboarding on the next one.
    static var isFreshInstall: Bool { defaults.bool(forKey: "isFreshInstall") }

    /// Bookkeeping to restore after wiping the domain (reset) or replacing its settings (settings file import). Without
    /// it the next launch could pass for a first one: import AltTab's settings again, or replay onboarding
    /// for someone who has been using the app. A declined AltTab notice is carried over too, so read this before
    /// the domain is replaced.
    static var afterReplacingTheDomain: [String: Bool] {
        let kept = [AltTabSettingsImport.doneKey: true, "isFreshInstall": false]
        guard defaults.bool(forKey: AltTabRunningNoticePolicy.declinedKey) else { return kept }
        return kept.merging([AltTabRunningNoticePolicy.declinedKey: true]) { $1 }
    }

    /// The domain once a settings file is imported. The file's settings replace every stored one, so a setting it lacks
    /// goes back to its default. What is not a setting stays: Kycle's version stamp, Sparkle's and AppKit's state, an
    /// alert the user silenced. The caller then applies the language and the update policy, also stored under other keys.
    /// nil for a file that holds no setting: it is not an export, and importing it would only reset everything.
    static func domain(importing file: [String: Any]) -> [String: Any]? {
        let settings = migrated(file).filter { Preferences.ownedKeys.contains($0.key) }
        guard !settings.isEmpty else { return nil }
        let kept = (defaults.persistentDomain(forName: domainName) ?? [:]).filter { !Preferences.ownedKeys.contains($0.key) }
        return kept.merging(settings) { $1 }.merging(afterReplacingTheDomain) { $1 }
    }

    /// On a copy, because the running app reads the live domain and deletes a value it can't read. AltTab before 11.0.0
    /// stamped the files it exported; later ones and Kycle's need no migration but the menubar icons'.
    private static func migrated(_ file: [String: Any]) -> [String: Any] {
        onCopy(of: file) {
            if let version = file["preferencesVersion"] as? String { migrateImported(version) }
            migrateLegacyMenubarIcons()
        }
    }

    /// The `AppleLanguages` an import of AltTab's domain will leave, for main.swift, which needs it before the import.
    static func appleLanguages(importedFrom altTab: [String: Any]) -> Any? {
        onCopy(of: altTab) {
            guard let version = altTab["preferencesVersion"] as? String, version != "#VERSION#", shouldRun(version, "10.12.0") else { return }
            migrateLanguagePreferenceIndex()
        }["AppleLanguages"]
    }

    private static func onCopy(of values: [String: Any], _ migrate: () -> Void) -> [String: Any] {
        let live = defaults, copy = SettingsFileDefaults()
        copy.values = values
        defaults = copy
        defer { defaults = live }
        migrate()
        return copy.values
    }

    static func removeCorruptedPreferences() {
        // from v5.1.0+, there are crash reports of users somehow having their hold shortcuts set to ""
        ["holdShortcut", "holdShortcut2", "holdShortcut3", "holdShortcut4", "holdShortcut5"].forEach {
            if let s = Self.defaults.string(forKey: $0), s == "" {
                Self.defaults.removeObject(forKey: $0)
            }
        }
    }

    static func migratePreferences() {
        let preferencesKey = "preferencesVersion"
        let existingVersion = Self.defaults.string(forKey: preferencesKey)
        let imported = existingVersion == nil && AltTabSettingsImport.importIfFirstLaunch(Self.defaults, Self.domainName, Preferences.ownedKeys, migrateImported)
        // Someone bringing their AltTab settings is not a new user: like an upgrade, they skip onboarding.
        markFreshInstallIfUnknown(existingVersion == nil && !imported)
        if let versionInPlist = existingVersion {
            if versionInPlist != "#VERSION#" && versionInPlist.compare(App.version, options: .numeric) != .orderedDescending {
                updateToNewPreferences(versionInPlist)
            }
        }
        // Kycle builds from before these icons were removed, and settings with no usable version stamp, take no
        // versioned migration; after the ones above, so an old "3" has already been read as "hidden".
        migrateLegacyMenubarIcons()
        Self.defaults.set(App.version, forKey: preferencesKey)
    }

    /// Imported values take the migrations an in-place AltTab upgrade from their version would have run. The
    /// thresholds are AltTab versions, which Kycle's own version stamp is not compared against here.
    static func migrateImported(_ altTabVersion: String) {
        guard altTabVersion != "#VERSION#" else { return }
        updateToNewPreferences(altTabVersion)
        // An AltTab newer than every threshold runs no migration, yet still stores the icons Kycle dropped.
        migrateLegacyMenubarIcons()
    }

    /// Only the first launch knows; later ones must not reclassify the user.
    static func markFreshInstallIfUnknown(_ isFresh: Bool) {
        guard defaults.object(forKey: "isFreshInstall") == nil else { return }
        defaults.set(isFresh, forKey: "isFreshInstall")
    }

    static func updateToNewPreferences(_ versionInPlist: String) {
        Logger.debug { "App-version:\(App.version), Plist-version:\(versionInPlist)" }
        // each version is the last AltTab release that stored the old form, or a later one where the migration would find
        // nothing left to change ("Thresholds" in PreferencesMigrationsSpecs.md)
        for (version, migration) in [
            // the crash-report policy setting was removed along with crash reporting
            ("11.10.2", removeCrashPolicy),
            ("10.13.0", migrateGroupingToPerShortcut),
            ("10.12.0", migrateExceptionsTitleArray),
            ("10.12.0", migrateLanguagePreferenceIndex),
            ("10.2.0", migrateBlacklistToExceptions),
            ("9.0.0", migrateShortcutIndexes),
            ("7.27.0", migrateCursorFollowFocus),
            // before the next one, which converts what it writes
            ("7.25.0", migrateHideWindowlessApps),
            ("7.26.0", migrateShowWindowlessApps),
            ("7.13.1", migrateGestures),
            // before the next one, which reads index 3 as hidden
            ("4.14.0", migrateMenubarIconHiddenAsTwo),
            ("7.9.0", migrateMenubarIconWithNewShownToggle),
            ("6.73.0", migratePreferencesIndexes),
            ("6.42.0", migrateExceptions),
            ("6.28.1", migrateMinMaxWindowsWidthInRow),
            // AltTab's 6.27.1 login item step is left out: "No login item step" in PreferencesMigrationsSpecs.md
            // nextWindowShortcut used to be able to have modifiers already present in holdShortcut; we remove these
            ("6.18.1", migrateNextWindowShortcuts),
            // dropdowns preferences used to store English text; now they store indexes
            ("6.18.1", migrateDropdownsFromTextToIndexes),
            // "Show windows from:" got the "Active Space" option removed; after the one above, which writes its index
            ("6.22.1", migrateShowWindowsFrom),
            // the "Hide menubar icon" checkbox was replaced with a dropdown of: icon1, icon2, hidden
            ("6.18.1", migrateMenubarIconFromCheckboxToDropdown),
            // "Show minimized/hidden/fullscreen windows" checkboxes were replaced with dropdowns
            ("6.18.1", migrateShowWindowsCheckboxToDropdown),
            // "Max size on screen" was split into max width and max height
            ("6.18.1", migrateMaxSizeOnScreenToWidthAndHeight),
            // shortcuts were stored as key equivalents ("⌘", "⇥"); after every migration but the legacy icons' below,
            // because migrations above read them as strings
            ("10.4.0", migrateShortcutsFromKeyEquivalents),
            // the legacy menubar icons 3, 4, 5 were removed; after the 7.9.0 migration, which reads index 3 as hidden
            ("11.10.2", migrateLegacyMenubarIcons),
        ] {
            if shouldRun(versionInPlist, version) {
                migration()
            }
        }
    }

    static func shouldRun(_ versionInPlist: String, _ versionThreshold: String) -> Bool {
        // x.compare(y) is .orderedDescending if x > y
        versionInPlist.compare(versionThreshold, options: .numeric) != .orderedDescending
    }

    // Shortcut 1 reads the base keys. Keep them while filling unset indexed keys, and convert
    // Bool strings to GroupTabsPreference indexes: "true" → "1", "false" → "0".
    static func migrateGroupingToPerShortcut() {
        if let old = Self.defaults.string(forKey: "showAppsOrWindows") {
            for i in 0...Preferences.maxShortcutCount {
                let key = Preferences.indexToName("showAppsOrWindows", i)
                if Self.defaults.string(forKey: key) == nil {
                    Self.defaults.set(old, forKey: key)
                }
            }
        }
        let oldGlobal = Self.defaults.string(forKey: "showTabsAsWindows")
        let convertedGlobal = oldGlobal.map { $0 == "true" ? "1" : ($0 == "false" ? "0" : $0) }
        for i in 0...Preferences.maxShortcutCount {
            let key = Preferences.indexToName("showTabsAsWindows", i)
            if let existing = Self.defaults.string(forKey: key) {
                if existing == "true" || existing == "false" {
                    Self.defaults.set(existing == "true" ? "1" : "0", forKey: key)
                }
            } else if let convertedGlobal {
                Self.defaults.set(convertedGlobal, forKey: key)
            }
        }
    }

    /// `CachedUserDefaults.shortcut` deletes a value it can't decode, so an unconverted string resets that
    /// shortcut to its default on first read. An empty string meant "no shortcut", and stays so.
    static func migrateShortcutsFromKeyEquivalents() {
        let perShortcutKeys = (0..<Preferences.maxShortcutCount).flatMap { [Preferences.indexToName("holdShortcut", $0), Preferences.indexToName("nextWindowShortcut", $0)] }
        for key in Preferences.staticShortcutKeys + perShortcutKeys {
            guard let keyEquivalent = Self.defaults.object(forKey: key) as? String else { continue }
            Self.defaults.set(Preferences.shortcutStorage(Preferences.shortcutFromKeyEquivalent(keyEquivalent), keyEquivalent), forKey: key)
        }
    }

    static func migrateBlacklistToExceptions() {
        let oldKey = "blacklist"
        let newKey = "exceptions"
        guard let oldValue = Self.defaults.string(forKey: oldKey) else { return }
        if Self.defaults.string(forKey: newKey) == nil {
            Self.defaults.set(oldValue, forKey: newKey)
        }
        Self.defaults.removeObject(forKey: oldKey)
    }

    // LanguagePreference enum dropped from 59 to 21 cases; stored indexes need remapping.
    // Removed languages map to systemDefault (0). Map below uses the pre-trim enum order.
    // That order is 10.4.0's: until then AltTab added languages in the middle of the enum and left stored indexes as they
    // were. Its dropdown also stored the language's code, alone in `AppleLanguages`, which tells what was chosen in any
    // version. The dropdown never wrote a list of several, so one of those is left alone.
    static func migrateLanguagePreferenceIndex() {
        let oldToNew: [Int: Int] = [
            0: 0, 1: 1, 5: 2, 7: 3, 8: 4, 9: 5, 13: 6, 19: 7, 23: 8, 25: 9,
            30: 10, 31: 11, 32: 12, 38: 13, 42: 14, 44: 15, 52: 16, 54: 17,
            55: 18, 56: 19, 57: 20, 58: 21,
        ]
        // `LanguagePreference`'s codes, copied: main.swift runs this, and reading the enum would fix the process's language
        let codes = ["id", "de", "en", "es", "fr", "it", "nl", "pl", "pt-BR", "sv", "vi", "tr", "ru", "he", "ar", "th", "ja", "zh-CN", "zh-TW", "zh-HK", "ko"]
        guard let stored = Self.defaults.string(forKey: "language"), let oldIndex = Int(stored), oldIndex != 0 else { return }
        // from the domain: `stringArray(forKey:)` would answer with the system's languages when it has none
        let chosen = Self.defaults.persistentDomain(forName: Self.domainName)?["AppleLanguages"] as? [String]
        guard let chosen, chosen.count == 1 else { return Self.defaults.set(String(oldToNew[oldIndex] ?? 0), forKey: "language") }
        let newIndex = codes.firstIndex(of: chosen[0]).map { $0 + 1 } ?? 0
        Self.defaults.set(String(newIndex), forKey: "language")
        if newIndex == 0 { Self.defaults.removeObject(forKey: "AppleLanguages") }
    }

    // gesture index moved from 3 (suffix "4") to 9 (suffix "10"); set shortcutCount for users who had a 3rd shortcut
    static func migrateShortcutIndexes() {
        let gesturePrefs = [
            "nextWindowGesture", "appsToShow", "spacesToShow", "screensToShow",
            "showMinimizedWindows", "showHiddenWindows", "showFullscreenWindows",
            "showWindowlessApps", "windowOrder", "shortcutStyle",
        ]
        for baseName in gesturePrefs {
            if let old = Self.defaults.string(forKey: baseName + "4") {
                Self.defaults.set(old, forKey: baseName + "10")
                Self.defaults.removeObject(forKey: baseName + "4")
            }
        }
        let allPerShortcutPrefs = gesturePrefs + ["holdShortcut", "nextWindowShortcut"]
        let hasThirdShortcut = allPerShortcutPrefs.contains {
            Self.defaults.string(forKey: $0 + "3") != nil
        }
        if hasThirdShortcut {
            Self.defaults.set("3", forKey: "shortcutCount")
        }
    }

    // cursorFollowFocus was a toggle. It's now a dropdown
    // before: cursorFollowFocusEnabled: true/false
    // after: cursorFollowFocus: 0 (never), 1 (always), 2 (differentScreen)
    static func migrateCursorFollowFocus() {
        if let old = Self.defaults.string(forKey: "cursorFollowFocusEnabled") {
            Self.defaults.set(old == "true" ? 1 : 0, forKey: "cursorFollowFocus")
        }
    }

    // allow showWindowlessApps to have the third value `show`, in addition to `hide` and `showAtTheEnd`
    // before: showAtTheEnd: 0, hide: 1
    // after: show: 0, hide: 1, showAtTheEnd: 2
    // the gesture's slot, "4" in these versions, is at "10" by now (`migrateShortcutIndexes`), here and in the next one
    static func migrateShowWindowlessApps() {
        for index in ["", "2", "3", "10"] {
            if let old = Self.defaults.string(forKey: "showWindowlessApps" + index) {
                Self.defaults.set(old == "0" ? 2 : 1, forKey: "showWindowlessApps" + index)
            }
        }
    }

    // we moved from global to per-shortcut
    static func migrateHideWindowlessApps() {
        if let old = Self.defaults.string(forKey: "hideWindowlessApps") {
            for index in ["", "2", "3", "10"] {
                Self.defaults.set(old == "true" ? 1 : 0, forKey: "showWindowlessApps" + index)
            }
        }
    }

    // we split gestures from disabled, 3-finger, 4-finger to: disabled, 3-finger-horizontal, 3-finger-vertical, 4-finger-horizontal, 4-finger-vertical
    // no need to map 0 -> 0 (disabled -> disabled)
    // no need to map 1 -> 1 (3-finger -> 3-finger-horizontal)
    // we need to map 2 -> 3 (4-finger -> 4-finger-horizontal)
    static func migrateGestures() {
        if let old = Self.defaults.string(forKey: "nextWindowGesture") {
            if old == "2" { // 2 (4-finger) -> 3 (4-finger-horizontal)
                Self.defaults.set("3", forKey: "nextWindowGesture")
            }
        }
    }

    /// "Hidden" was the third choice in AltTab 4.14.0 alone. 4.15.0 put the coloured icon there and made it the fourth.
    static func migrateMenubarIconHiddenAsTwo() {
        if Self.defaults.string(forKey: "menubarIcon") == "2" { Self.defaults.set("3", forKey: "menubarIcon") }
    }

    /// Up to 7.9.0, index 3 hid the icon. From 11.9.0 it was a legacy icon instead, and the
    /// version gate keeps this migration from interpreting that icon as hidden.
    static func migrateMenubarIconWithNewShownToggle() {
        if let old = Self.defaults.string(forKey: "menubarIcon") {
            if old == "3" {
                Self.defaults.set("0", forKey: "menubarIcon")
                Self.defaults.set("false", forKey: "menubarIconShown")
            }
        }
    }

    // we want to rely on preferences numbers to match the enum indexes. This migration realigns existing desyncs
    static func migratePreferencesIndexes() {
        // spacesToShow is already an index: `testUpgradeFromAnyVersionKeepsVisibleSpacesVisible`
        // migrate titleTruncation from 0 to 2 and 2 to 0. 0 used to be end, 2 used to be start; they got switch for the UI order
        ["", "2", "3", "4", "5"].forEach { suffix in
            if let spacesToShow = Self.defaults.string(forKey: "titleTruncation" + suffix) {
                if spacesToShow == "0" {
                    Self.defaults.set("2", forKey: "titleTruncation" + suffix)
                }
                if spacesToShow == "2" {
                    Self.defaults.set("0", forKey: "titleTruncation" + suffix)
                }
            }
        }
    }

    static func migrateExceptions() {
        let keys = ["dontShowBlacklist", "disableShortcutsBlacklist", "disableShortcutsBlacklistOnlyFullscreen"]
        guard keys.contains(where: { Self.defaults.object(forKey: $0) != nil }) else { return }
        // AltTab stored each of the three only once it was changed: a missing one stands for its default, as in 6.42.0
        let dontShow = Self.defaults.string(forKey: "dontShowBlacklist") ?? "com.McAfee.McAfeeSafariHost"
        let disableShortcuts = Self.defaults.string(forKey: "disableShortcutsBlacklist") ?? """
            com.realvnc.vncviewer
            com.microsoft.rdc.macos
            com.teamviewer.TeamViewer
            org.virtualbox.app.VirtualBoxVM
            com.parallels.
            com.citrix.XenAppViewer
            com.citrix.receiver.icaviewer.mac
            com.nicesoftware.dcvviewer
            com.vmware.fusion
            com.apple.ScreenSharing
            """
        let onlyFullscreen = Self.defaults.object(forKey: "disableShortcutsBlacklistOnlyFullscreen") == nil
            || Self.defaults.bool(forKey: "disableShortcutsBlacklistOnlyFullscreen")
        let entries = oldExceptionEntriesToNewOnes(dontShow, .always, .none)
            + oldExceptionEntriesToNewOnes(disableShortcuts, .none, onlyFullscreen ? .whenFullscreen : .always)
        Self.defaults.set(Preferences.jsonEncode(entries), forKey: "exceptions")
        keys.forEach { Self.defaults.removeObject(forKey: $0) }
    }

    static func oldExceptionEntriesToNewOnes(_ old: String, _ hide: ExceptionHidePreference, _ ignore: ExceptionIgnorePreference) -> [ExceptionEntry] {
        old.split(separator: "\n").compactMap { (e) -> ExceptionEntry? in
            let line = e.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                return nil
            }
            return ExceptionEntry(bundleIdentifier: line, hide: hide, ignore: ignore)
        }
    }

    // windowTitleContains went from String? to [String]? to support multiple title patterns per app.
    // Idempotent: when the data is already in array form, decoding into LegacyExceptionEntry fails and we early-return.
    static func migrateExceptionsTitleArray() {
        struct LegacyExceptionEntry: Codable {
            var bundleIdentifier: String
            var hide: ExceptionHidePreference
            var ignore: ExceptionIgnorePreference
            var windowTitleContains: String?
        }
        guard let raw = Self.defaults.string(forKey: "exceptions"),
              let data = raw.data(using: .utf8),
              let legacy = try? JSONDecoder().decode([LegacyExceptionEntry].self, from: data) else {
            return
        }
        let migrated = legacy.map { old -> ExceptionEntry in
            let patterns: [String]?
            if let s = old.windowTitleContains, !s.isEmpty {
                patterns = [s]
            } else {
                patterns = nil
            }
            return ExceptionEntry(bundleIdentifier: old.bundleIdentifier, hide: old.hide, ignore: old.ignore, windowTitleContains: patterns)
        }
        Self.defaults.set(Preferences.jsonEncode(migrated), forKey: "exceptions")
    }

    static func migrateMinMaxWindowsWidthInRow() {
        ["windowMinWidthInRow", "windowMaxWidthInRow"].forEach {
            if let old = Self.defaults.string(forKey: $0) {
                if old == "0" {
                    Self.defaults.set("1", forKey: $0)
                }
            }
        }
    }

    static func migrateShowWindowsFrom() {
        ["", "2"].forEach { suffix in
            if let spacesToShow = Self.defaults.string(forKey: "spacesToShow" + suffix) {
                // "Visible Spaces" was the current Space of every screen, so only "Active Space" limits the screens
                if spacesToShow == "2" {
                    Self.defaults.set("1", forKey: "spacesToShow" + suffix)
                } else if spacesToShow == "1" {
                    Self.defaults.set("1", forKey: "screensToShow" + suffix)
                }
            }
        }
    }

    static func migrateNextWindowShortcuts() {
        ["", "2"].forEach { suffix in
            if let oldHoldShortcut = Self.defaults.string(forKey: "holdShortcut" + suffix),
               let oldNextWindowShortcut = Self.defaults.string(forKey: "nextWindowShortcut" + suffix) {
                let nextWindowShortcutCleanedUp = oldHoldShortcut.reduce(oldNextWindowShortcut, { $0.replacingOccurrences(of: String($1), with: "") })
                if oldNextWindowShortcut != nextWindowShortcutCleanedUp {
                    Self.defaults.set(nextWindowShortcutCleanedUp, forKey: "nextWindowShortcut" + suffix)
                }
            }
        }
    }

    static func migrateMaxSizeOnScreenToWidthAndHeight() {
        if let old = Self.defaults.string(forKey: "maxScreenUsage") {
            Self.defaults.set(old, forKey: "maxWidthOnScreen")
            Self.defaults.set(old, forKey: "maxHeightOnScreen")
        }
    }

    static func migrateShowWindowsCheckboxToDropdown() {
        ["showMinimizedWindows", "showHiddenWindows", "showFullscreenWindows"]
            .flatMap { [$0, $0 + "2"] }
            .forEach {
                if let old = Self.defaults.string(forKey: $0) {
                    if old == "true" {
                        Self.defaults.set(ShowHowPreference.show.indexAsString, forKey: $0)
                    } else if old == "false" {
                        Self.defaults.set(ShowHowPreference.hide.indexAsString, forKey: $0)
                    }
                }
            }
    }

    static func migrateDropdownsFromTextToIndexes() {
        // "Main screen" was renamed to "Active screen"
        migratePreferenceValue("showOnScreen", ["Main screen": "0", "Active screen": "0", "Screen including mouse": "1"])
        migratePreferenceValue("appsToShow", ["All apps": "0", "Active app": "1"])
        migratePreferenceValue("spacesToShow", ["All spaces": "0", "Active space": "1"])
        migratePreferenceValue("screensToShow", ["All screens": "0", "Screen showing AltTab": "1"])
    }

    /// AltTab wrote `menubarIcon` "3" here, for the 7.9.0 migration to read as hidden. That one has already run by now,
    /// so this writes what it would have. A stored `menubarIcon` is a later choice than the checkbox.
    static func migrateMenubarIconFromCheckboxToDropdown() {
        guard Self.defaults.string(forKey: "hideMenubarIcon") == "true", Self.defaults.string(forKey: "menubarIcon") == nil else { return }
        Self.defaults.set("false", forKey: "menubarIconShown")
    }

    static func removeCrashPolicy() {
        Self.defaults.removeObject(forKey: "crashPolicy")
    }

    static func migrateLegacyMenubarIcons() {
        migratePreferenceValue("menubarIcon", ["3": "0", "4": "1", "5": "2"])
    }

    static func migratePreferenceValue(_ preference: String, _ oldAndNew: [String: String]) {
        if let old = Self.defaults.string(forKey: preference),
           let new = oldAndNew[old] {
            Self.defaults.set(new, forKey: preference)
        }
    }
}

/// A settings file's values, for the migrations to read and write. A suite would also answer with the defaults the
/// running app has registered, and the migrations would convert those as if the file held them.
private final class SettingsFileDefaults: UserDefaults {
    var values = [String: Any]()

    // the inherited `string(forKey:)`, `set(_: Int…)` and the like go through these; `bool(forKey:)` would read "true" as false
    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
    override func persistentDomain(forName domainName: String) -> [String: Any]? { values }
    override func bool(forKey key: String) -> Bool {
        if let number = values[key] as? NSNumber { return number.boolValue }
        return ["true", "yes", "1"].contains((values[key] as? String)?.lowercased())
    }
}
