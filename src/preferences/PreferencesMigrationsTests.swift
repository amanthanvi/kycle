import Cocoa
import ShortcutRecorder
import XCTest

/// Pins the `UserDefaults` transforms in `PreferencesMigrations`. These run on every app upgrade,
/// so a regression here silently corrupts real users' settings — the highest-value safety net in
/// the suite. Each test seeds the "old" keys in an isolated `UserDefaults` suite (injected via
/// `PreferencesMigrations.defaults`), runs ONE migration, and asserts the resulting keys + removals; the
/// `testUpgradeFrom…` tests run the list (`updateToNewPreferences`) from the versions they name.
/// `AltTabSettingsImportTests` runs `migratePreferences()`.
///
/// Groups: A version gating · B grouping→per-shortcut · C language remap · D/E/F exceptions ·
/// G/H show-windows dropdowns · I gestures · J cursor · K menubar · L/M sizes · N shortcuts ·
/// O shortcut strings → archived storage · P dropdowns · Q crash policy · R legacy menubar icons ·
/// S visible Spaces · T settings file import · U title truncation · V apps with no window · W language.
final class PreferencesMigrationsTests: XCTestCase {
    var defaults: UserDefaults!
    var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "com.amanthanvi.kycle.tests.migrations"
        defaults = TestDefaults.make(suiteName)
        PreferencesMigrations.defaults = defaults
        PreferencesMigrations.domainName = suiteName
    }

    override func tearDown() {
        PreferencesMigrations.defaults = .standard
        PreferencesMigrations.domainName = App.bundleIdentifier
        TestDefaults.tearDown(defaults, suiteName)
        super.tearDown()
    }

    // MARK: - A. Version gating (shouldRun)

    func testFreshInstallIsRecordedOnceAndNeverReclassified() {
        XCTAssertFalse(PreferencesMigrations.isFreshInstall)
        PreferencesMigrations.markFreshInstallIfUnknown(true)
        XCTAssertTrue(PreferencesMigrations.isFreshInstall)
        PreferencesMigrations.markFreshInstallIfUnknown(false)
        XCTAssertTrue(PreferencesMigrations.isFreshInstall, "a later launch must not reclassify a fresh install")
    }

    func testAnUpgradingUserIsNotAFreshInstall() {
        PreferencesMigrations.markFreshInstallIfUnknown(false)
        PreferencesMigrations.markFreshInstallIfUnknown(true)
        XCTAssertFalse(PreferencesMigrations.isFreshInstall)
    }

    func testVersionGatingRunsForOlderStoredVersion() {
        XCTAssertTrue(PreferencesMigrations.shouldRun("6.0.0", "10.13.0"))
    }

    func testVersionGatingRunsForEqualVersion() {
        XCTAssertTrue(PreferencesMigrations.shouldRun("10.13.0", "10.13.0"))
    }

    func testVersionGatingSkipsForNewerStoredVersion() {
        XCTAssertFalse(PreferencesMigrations.shouldRun("11.0.0", "10.13.0"))
    }

    func testVersionGatingUsesNumericCompareNotLexical() {
        // Lexical would say "9" > "10"; numeric must say 9 < 10 so the migration still runs.
        XCTAssertTrue(PreferencesMigrations.shouldRun("9.0.0", "10.0.0"))
    }

    // MARK: - B. Grouping moved global -> per-shortcut

    func testGroupingCopiesGlobalShowAppsOrWindowsToPerShortcutKeysAndPreservesBase() {
        defaults.set("1", forKey: "showAppsOrWindows")
        PreferencesMigrations.migrateGroupingToPerShortcut()
        XCTAssertEqual(defaults.string(forKey: "showAppsOrWindows"), "1")
        XCTAssertEqual(defaults.string(forKey: "showAppsOrWindows2"), "1")
        XCTAssertEqual(defaults.string(forKey: "showAppsOrWindows10"), "1")
    }

    func testGroupingDoesNotOverwriteExistingPerShortcutValue() {
        defaults.set("1", forKey: "showAppsOrWindows")
        defaults.set("2", forKey: "showAppsOrWindows2")
        PreferencesMigrations.migrateGroupingToPerShortcut()
        XCTAssertEqual(defaults.string(forKey: "showAppsOrWindows2"), "2")
    }

    func testGroupingConvertsShowTabsAsWindowsBoolGlobalToEnumIndex() {
        defaults.set("false", forKey: "showTabsAsWindows")
        PreferencesMigrations.migrateGroupingToPerShortcut()
        XCTAssertEqual(defaults.string(forKey: "showTabsAsWindows"), "0")
        XCTAssertEqual(defaults.string(forKey: "showTabsAsWindows2"), "0")
        XCTAssertEqual(defaults.string(forKey: "showTabsAsWindows10"), "0")
    }

    func testGroupingConvertsPreExistingPerShortcutBoolString() {
        defaults.set("true", forKey: "showTabsAsWindows3")
        PreferencesMigrations.migrateGroupingToPerShortcut()
        XCTAssertEqual(defaults.string(forKey: "showTabsAsWindows3"), "1")
    }

    // MARK: - C. Language index remap (59 cases -> 21)

    func testLanguageRemapsKnownIndex() {
        defaults.set("5", forKey: "language") // 5 -> 2 in the remap table
        PreferencesMigrations.migrateLanguagePreferenceIndex()
        XCTAssertEqual(defaults.string(forKey: "language"), "2")
    }

    func testLanguageRemapsLastKnownIndex() {
        defaults.set("58", forKey: "language") // 58 -> 21
        PreferencesMigrations.migrateLanguagePreferenceIndex()
        XCTAssertEqual(defaults.string(forKey: "language"), "21")
    }

    func testLanguageRemovedLanguageFallsBackToSystemDefault() {
        defaults.set("3", forKey: "language") // not in the table -> 0 (systemDefault)
        PreferencesMigrations.migrateLanguagePreferenceIndex()
        XCTAssertEqual(defaults.string(forKey: "language"), "0")
    }

    func testLanguageNoStoredValueIsNoOp() {
        PreferencesMigrations.migrateLanguagePreferenceIndex()
        XCTAssertNil(defaults.string(forKey: "language"))
    }

    // MARK: - D. Blacklist -> exceptions (rename)

    func testBlacklistCopiedToExceptionsAndRemoved() {
        defaults.set("com.foo", forKey: "blacklist")
        PreferencesMigrations.migrateBlacklistToExceptions()
        XCTAssertEqual(defaults.string(forKey: "exceptions"), "com.foo")
        XCTAssertNil(defaults.string(forKey: "blacklist"))
    }

    func testBlacklistDoesNotOverwriteExistingExceptions() {
        defaults.set("com.foo", forKey: "blacklist")
        defaults.set("com.bar", forKey: "exceptions")
        PreferencesMigrations.migrateBlacklistToExceptions()
        XCTAssertEqual(defaults.string(forKey: "exceptions"), "com.bar")
        XCTAssertNil(defaults.string(forKey: "blacklist"))
    }

    // MARK: - E. Legacy blacklists -> structured exceptions

    func testExceptionsFromDontShowBlacklistBecomesHideAlways() throws {
        defaults.set("com.foo", forKey: "dontShowBlacklist")
        defaults.set("", forKey: "disableShortcutsBlacklist")
        PreferencesMigrations.migrateExceptions()
        XCTAssertEqual(try decodeExceptions(), [ExceptionEntry(bundleIdentifier: "com.foo", hide: .always, ignore: .none)])
        XCTAssertNil(defaults.string(forKey: "dontShowBlacklist"))
    }

    /// "Only if the window is fullscreen" was on by default, and AltTab stored it only once changed.
    func testExceptionsFromDisableShortcutsOnlyFullscreenBecomesIgnoreWhenFullscreen() throws {
        for (stored, expected) in [(nil, .whenFullscreen), (true, .whenFullscreen), (false, .always)] as [(Bool?, ExceptionIgnorePreference)] {
            defaults.set("", forKey: "dontShowBlacklist")
            defaults.set("com.bar", forKey: "disableShortcutsBlacklist")
            defaults.set(stored, forKey: "disableShortcutsBlacklistOnlyFullscreen")
            PreferencesMigrations.migrateExceptions()
            XCTAssertEqual(try decodeExceptions(), [ExceptionEntry(bundleIdentifier: "com.bar", hide: .none, ignore: expected)], "\(stored as Any)")
            XCTAssertNil(defaults.string(forKey: "disableShortcutsBlacklist"))
        }
    }

    /// AltTab stored each list only once it was edited. The user saw the default of the other one.
    func testAnExceptionListNeverEditedKeepsItsDefault() throws {
        defaults.set("com.foo", forKey: "dontShowBlacklist")
        PreferencesMigrations.migrateExceptions()
        var entries = try decodeExceptions()
        XCTAssertEqual(entries.filter { $0.hide == .always }.map(\.bundleIdentifier), ["com.foo"])
        XCTAssertEqual(entries.filter { $0.ignore == .whenFullscreen }.count, 10)
        XCTAssertTrue(entries.contains(ExceptionEntry(bundleIdentifier: "com.apple.ScreenSharing", hide: .none, ignore: .whenFullscreen)))
        defaults.set("false", forKey: "disableShortcutsBlacklistOnlyFullscreen")
        PreferencesMigrations.migrateExceptions()
        entries = try decodeExceptions()
        XCTAssertEqual(entries.filter { $0.hide == .always }.map(\.bundleIdentifier), ["com.McAfee.McAfeeSafariHost"])
        XCTAssertEqual(entries.filter { $0.ignore == .always }.count, 10)
    }

    /// Emptied on purpose, both lists stay empty. With none of the three stored, Kycle's defaults apply.
    func testEmptiedExceptionListsStayEmpty() throws {
        PreferencesMigrations.migrateExceptions()
        XCTAssertNil(defaults.string(forKey: "exceptions"))
        defaults.set("", forKey: "dontShowBlacklist")
        defaults.set("", forKey: "disableShortcutsBlacklist")
        PreferencesMigrations.migrateExceptions()
        XCTAssertEqual(try decodeExceptions(), [])
    }

    /// AltTab 6.43.0 stored one list, but left the old fullscreen key behind when it was the only one stored.
    func testUpgradeFrom6_43KeepsTheEditedExceptions() throws {
        defaults.set("false", forKey: "disableShortcutsBlacklistOnlyFullscreen")
        defaults.set(#"[{"bundleIdentifier":"com.edited","hide":"0","ignore":"1"}]"#, forKey: "blacklist")
        PreferencesMigrations.updateToNewPreferences("6.43.0")
        XCTAssertEqual(try decodeExceptions().map(\.bundleIdentifier), ["com.edited"])
    }

    // MARK: - F. windowTitleContains String -> [String]

    func testTitleArrayWrapsLegacyStringIntoArray() throws {
        defaults.set(#"[{"bundleIdentifier":"com.x","hide":"1","ignore":"0","windowTitleContains":"abc"}]"#, forKey: "exceptions")
        PreferencesMigrations.migrateExceptionsTitleArray()
        let entries = try decodeExceptions()
        XCTAssertEqual(entries[0].windowTitleContains, ["abc"])
    }

    func testTitleArrayEmptyLegacyStringBecomesNil() throws {
        defaults.set(#"[{"bundleIdentifier":"com.x","hide":"1","ignore":"0","windowTitleContains":""}]"#, forKey: "exceptions")
        PreferencesMigrations.migrateExceptionsTitleArray()
        let entries = try decodeExceptions()
        XCTAssertNil(entries[0].windowTitleContains)
    }

    func testTitleArrayIsIdempotentOnAlreadyMigratedData() throws {
        // Already array form: decoding into the legacy (String?) shape fails -> early return, unchanged.
        defaults.set(#"[{"bundleIdentifier":"com.x","hide":"1","ignore":"0","windowTitleContains":["keep"]}]"#, forKey: "exceptions")
        PreferencesMigrations.migrateExceptionsTitleArray()
        let entries = try decodeExceptions()
        XCTAssertEqual(entries[0].windowTitleContains, ["keep"])
    }

    // MARK: - G. showWindowlessApps value remap

    func testShowWindowlessAppsOldShowAtEndBecomesTwo() {
        defaults.set("0", forKey: "showWindowlessApps") // old showAtTheEnd (0) -> 2
        PreferencesMigrations.migrateShowWindowlessApps()
        XCTAssertEqual(defaults.string(forKey: "showWindowlessApps"), "2")
    }

    func testShowWindowlessAppsOtherValueBecomesOne() {
        defaults.set("1", forKey: "showWindowlessApps2")
        PreferencesMigrations.migrateShowWindowlessApps()
        XCTAssertEqual(defaults.string(forKey: "showWindowlessApps2"), "1")
    }

    // MARK: - H. Show-windows checkbox -> dropdown

    func testShowWindowsCheckboxTrueBecomesShow() {
        defaults.set("true", forKey: "showMinimizedWindows")
        PreferencesMigrations.migrateShowWindowsCheckboxToDropdown()
        XCTAssertEqual(defaults.string(forKey: "showMinimizedWindows"), "0") // .show
    }

    func testShowWindowsCheckboxFalseBecomesHide() {
        defaults.set("false", forKey: "showHiddenWindows")
        PreferencesMigrations.migrateShowWindowsCheckboxToDropdown()
        XCTAssertEqual(defaults.string(forKey: "showHiddenWindows"), "1") // .hide
    }

    // MARK: - I. Gestures split

    func testGesturesFourFingerRemapsToHorizontal() {
        defaults.set("2", forKey: "nextWindowGesture") // 2 (4-finger) -> 3 (4-finger-horizontal)
        PreferencesMigrations.migrateGestures()
        XCTAssertEqual(defaults.string(forKey: "nextWindowGesture"), "3")
    }

    func testGesturesOtherValueUnchanged() {
        defaults.set("1", forKey: "nextWindowGesture")
        PreferencesMigrations.migrateGestures()
        XCTAssertEqual(defaults.string(forKey: "nextWindowGesture"), "1")
    }

    // MARK: - J. cursorFollowFocus toggle -> dropdown

    func testCursorFollowFocusTrueBecomesAlways() {
        defaults.set("true", forKey: "cursorFollowFocusEnabled")
        PreferencesMigrations.migrateCursorFollowFocus()
        XCTAssertEqual(defaults.integer(forKey: "cursorFollowFocus"), 1)
    }

    func testCursorFollowFocusFalseBecomesNever() {
        defaults.set("false", forKey: "cursorFollowFocusEnabled")
        PreferencesMigrations.migrateCursorFollowFocus()
        XCTAssertEqual(defaults.integer(forKey: "cursorFollowFocus"), 0)
    }

    // MARK: - K. Menubar icon hidden-value -> shown toggle

    func testMenubarIconHiddenValueSplitsIntoShownToggle() {
        defaults.set("3", forKey: "menubarIcon") // 3 meant "hidden"
        PreferencesMigrations.migrateMenubarIconWithNewShownToggle()
        XCTAssertEqual(defaults.string(forKey: "menubarIcon"), "0")
        XCTAssertEqual(defaults.string(forKey: "menubarIconShown"), "false")
    }

    /// The checkbox's own version never had `menubarIcon`. AltTab 6.3.0 to 6.18.1 left the checkbox's key behind, so an
    /// icon stored next to it is a later choice.
    func testUpgradeFromTheHideCheckboxKeepsTheIconHidden() {
        for (version, hide, icon, expectedIcon, expectedShown) in [
            ("4.12.0", "true", nil, nil, "false"),
            ("4.12.0", "false", nil, nil, nil),
            ("6.18.1", "true", "3", "0", "false"),
            ("6.18.1", "true", "1", "1", nil),
            ("6.24.0", "true", "0", "0", nil),
        ] as [(String, String, String?, String?, String?)] {
            defaults.setPersistentDomain(["hideMenubarIcon": hide, "menubarIcon": icon].compactMapValues { $0 }, forName: suiteName)
            PreferencesMigrations.updateToNewPreferences(version)
            XCTAssertEqual(defaults.string(forKey: "menubarIcon"), expectedIcon, "\(version), checkbox \(hide), icon \(icon ?? "unset")")
            XCTAssertEqual(defaults.string(forKey: "menubarIconShown"), expectedShown, "\(version), checkbox \(hide), icon \(icon ?? "unset")")
        }
    }

    // MARK: - L/M. Width / size splits

    func testMinMaxWidthZeroBecomesOne() {
        defaults.set("0", forKey: "windowMinWidthInRow")
        PreferencesMigrations.migrateMinMaxWindowsWidthInRow()
        XCTAssertEqual(defaults.string(forKey: "windowMinWidthInRow"), "1")
    }

    func testMaxSizeOnScreenSplitsIntoWidthAndHeight() {
        defaults.set("80", forKey: "maxScreenUsage")
        PreferencesMigrations.migrateMaxSizeOnScreenToWidthAndHeight()
        XCTAssertEqual(defaults.string(forKey: "maxWidthOnScreen"), "80")
        XCTAssertEqual(defaults.string(forKey: "maxHeightOnScreen"), "80")
    }

    // MARK: - N. nextWindowShortcut hold-modifier cleanup + index move

    func testNextWindowShortcutStripsHoldModifierChars() {
        defaults.set("⌥", forKey: "holdShortcut")
        defaults.set("⌥⇥", forKey: "nextWindowShortcut")
        PreferencesMigrations.migrateNextWindowShortcuts()
        XCTAssertEqual(defaults.string(forKey: "nextWindowShortcut"), "⇥")
    }

    func testShortcutIndexesMoveSuffix4To10AndSetCount() {
        defaults.set("X", forKey: "nextWindowGesture4")
        defaults.set("dummy", forKey: "holdShortcut3") // a 3rd shortcut exists
        PreferencesMigrations.migrateShortcutIndexes()
        XCTAssertEqual(defaults.string(forKey: "nextWindowGesture10"), "X")
        XCTAssertNil(defaults.string(forKey: "nextWindowGesture4"))
        XCTAssertEqual(defaults.string(forKey: "shortcutCount"), "3")
    }

    // MARK: - O. Shortcuts: key-equivalent strings -> archived storage

    func testShortcutKeyEquivalentsBecomeArchivedStorage() {
        defaults.set("⌘", forKey: "holdShortcut")
        defaults.set("⇥", forKey: "nextWindowShortcut")
        defaults.set("Q", forKey: "quitAppShortcut")
        PreferencesMigrations.migrateShortcutsFromKeyEquivalents()
        XCTAssertEqual(storage("holdShortcut"), Preferences.shortcutStorage(Shortcut(keyEquivalent: "⌘"), "⌘"))
        XCTAssertEqual(storage("nextWindowShortcut"), Preferences.shortcutStorage(Shortcut(keyEquivalent: "⇥"), "⇥"))
        XCTAssertEqual(storage("quitAppShortcut"), Preferences.shortcutStorage(Shortcut(keyEquivalent: "Q"), "Q"))
    }

    func testShortcutEmptyKeyEquivalentStaysNoShortcut() {
        defaults.set("", forKey: "nextWindowShortcut2")
        PreferencesMigrations.migrateShortcutsFromKeyEquivalents()
        XCTAssertEqual(storage("nextWindowShortcut2"), Preferences.shortcutStorage(nil, ""))
    }

    func testShortcutAlreadyArchivedStorageIsLeftUntouched() {
        let archived: [String: Any] = ["string": "⌃", "secureData": Data([1, 2, 3])]
        defaults.set(archived, forKey: "holdShortcut")
        PreferencesMigrations.migrateShortcutsFromKeyEquivalents()
        XCTAssertEqual(storage("holdShortcut"), archived as NSDictionary)
    }

    func testUpgradeFromBefore9KeepsThirdShortcutAndConvertsIt() {
        defaults.set("⌘", forKey: "holdShortcut3")
        defaults.set("`", forKey: "nextWindowShortcut3")
        PreferencesMigrations.updateToNewPreferences("8.0.0")
        XCTAssertEqual(defaults.string(forKey: "shortcutCount"), "3")
        XCTAssertEqual(storage("holdShortcut3"), Preferences.shortcutStorage(Shortcut(keyEquivalent: "⌘"), "⌘"))
    }

    // MARK: - P. Dropdowns: English text -> indexes

    func testDropdownTextValuesBecomeIndexes() {
        defaults.set("Active app", forKey: "appsToShow")
        defaults.set("Screen showing AltTab", forKey: "screensToShow")
        PreferencesMigrations.migrateDropdownsFromTextToIndexes()
        XCTAssertEqual(defaults.string(forKey: "appsToShow"), "1")
        XCTAssertEqual(defaults.string(forKey: "screensToShow"), "1")
    }

    // MARK: - Q. Crash-report policy removed

    func testCrashPolicyIsRemoved() {
        defaults.set("2", forKey: "crashPolicy")
        PreferencesMigrations.removeCrashPolicy()
        XCTAssertNil(defaults.object(forKey: "crashPolicy"))
    }

    // MARK: - R. Legacy menubar icons removed

    func testLegacyMenubarIconsMapToTheirCurrentCounterparts() {
        for (old, new) in [("3", "0"), ("4", "1"), ("5", "2")] {
            defaults.set(old, forKey: "menubarIcon")
            PreferencesMigrations.migrateLegacyMenubarIcons()
            XCTAssertEqual(defaults.string(forKey: "menubarIcon"), new, "legacy icon \(old)")
        }
    }

    func testCurrentMenubarIconsAreLeftUntouched() {
        for current in ["0", "1", "2"] {
            defaults.set(current, forKey: "menubarIcon")
            PreferencesMigrations.migrateLegacyMenubarIcons()
            XCTAssertEqual(defaults.string(forKey: "menubarIcon"), current)
        }
    }

    /// 3 meant "hidden" from 4.15.0 to 7.9.0, and a legacy icon from 11.9.0. In 4.14.0 alone, 2 did.
    func testUpgradeFromAnyVersionKeepsAHiddenIconHidden() {
        for (version, stored, expected, expectedShown) in [
            ("4.14.0", "2", "0", "false"), ("4.15.0", "2", "2", nil), ("7.0.0", "3", "0", "false"), ("7.8.0", "3", "0", "false"),
            ("7.9.0", "3", "0", "false"), ("11.9.0", "3", "0", nil),
        ] as [(String, String, String, String?)] {
            defaults.setPersistentDomain(["menubarIcon": stored], forName: suiteName)
            PreferencesMigrations.updateToNewPreferences(version)
            XCTAssertEqual(defaults.string(forKey: "menubarIcon"), expected, version)
            XCTAssertEqual(defaults.string(forKey: "menubarIconShown"), expectedShown, version)
        }
    }

    // MARK: - S. Visible Spaces

    /// The dropdown stores a position, whatever the enum's raw value: "Visible Spaces" was 2 until 6.23.0 removed "Active Space", and is 1 since.
    func testUpgradeFromAnyVersionKeepsVisibleSpacesVisible() {
        for (version, stored, expected, expectedScreens) in [
            ("6.22.1", "1", "1", "1"), ("6.22.1", "2", "1", nil), ("6.22.1", "0", "0", nil), ("6.23.0", "1", "1", nil),
            ("6.24.0", "1", "1", nil), ("6.72.0", "1", "1", nil), ("7.0.0", "1", "1", nil), ("7.1.0", "1", "1", nil),
            ("6.72.0", "0", "0", nil), ("10.0.0", "1", "1", nil), ("10.0.0", "2", "2", nil),
        ] as [(String, String, String, String?)] {
            defaults.setPersistentDomain(["spacesToShow": stored, "spacesToShow2": stored], forName: suiteName)
            PreferencesMigrations.updateToNewPreferences(version)
            XCTAssertEqual(defaults.string(forKey: "spacesToShow"), expected, "\(version), stored \(stored)")
            XCTAssertEqual(defaults.string(forKey: "spacesToShow2"), expected, "\(version), stored \(stored), shortcut 2")
            XCTAssertEqual(defaults.string(forKey: "screensToShow"), expectedScreens, "\(version), stored \(stored)")
        }
    }

    func testUpgradeFromTheTextActiveSpaceShowsOnlyItsScreen() {
        defaults.set("Active space", forKey: "spacesToShow")
        PreferencesMigrations.updateToNewPreferences("6.4.0")
        XCTAssertEqual(defaults.string(forKey: "spacesToShow"), "1")
        XCTAssertEqual(defaults.string(forKey: "screensToShow"), "1", "like the index the text stands for")
    }

    // MARK: - T. Settings file import

    func testImportingAFileReplacesTheSettingsAndKeepsEverythingElse() {
        defaults.setPersistentDomain([
            "appearanceStyle": "2", "startAtLogin": "false", "preferencesVersion": App.version, "isFreshInstall": true,
            "moveToApplicationsFolderAlertSuppress": true, "SUSkippedVersion": "12.0.9",
        ], forName: suiteName)
        let imported = PreferencesMigrations.domain(importing: ["appearanceStyle": "1", "SUSkippedVersion": "11.0.0", "NSWindow Frame SettingsWindow": "0 0 1 1"])
        XCTAssertEqual(imported as NSDictionary?, [
            "appearanceStyle": "1", "preferencesVersion": App.version, "isFreshInstall": false, AltTabSettingsImport.doneKey: true,
            "moveToApplicationsFolderAlertSuppress": true, "SUSkippedVersion": "12.0.9",
        ] as NSDictionary)
    }

    /// Importing one would replace every setting with nothing. An export always holds one: each launch stores the update policy.
    func testAFileWithoutASettingIsRefused() {
        for file in [[:], ["CFBundleName": "Unrelated"], ["preferencesVersion": "10.3.0", "crashPolicy": "2"]] {
            XCTAssertNil(PreferencesMigrations.domain(importing: file), "\(file)")
        }
        XCTAssertNotNil(PreferencesMigrations.domain(importing: ["preferencesVersion": "10.1.0", "blacklist": "[]"]), "a setting only once migrated")
    }

    /// The running app reads the imported domain before it restarts, and deletes an index it cannot read.
    func testAnImportedFilesLegacyMenubarIconIsMappedAtOnce() {
        XCTAssertEqual(PreferencesMigrations.domain(importing: ["menubarIcon": "4"])?["menubarIcon"] as? String, "1")
    }

    /// AltTab stored the checkbox as "true", which `UserDefaults` reads as a true Bool.
    func testAnOldFilesExceptionsKeepOnlyWhenFullscreen() throws {
        let imported = PreferencesMigrations.domain(importing: ["preferencesVersion": "6.42.0", "dontShowBlacklist": "", "disableShortcutsBlacklist": "com.a.b", "disableShortcutsBlacklistOnlyFullscreen": "true"])
        let entries = try JSONDecoder().decode([ExceptionEntry].self, from: Data(XCTUnwrap(imported?["exceptions"] as? String).utf8))
        XCTAssertEqual(entries, [ExceptionEntry(bundleIdentifier: "com.a.b", hide: .none, ignore: .whenFullscreen)])
    }

    /// AltTab before 11.0.0 exported its whole domain, version stamp included. The running app has registered its
    /// defaults, which every suite answers with; they are not the file's, so they must not be migrated with it.
    func testAnOldFileTakesTheMigrationsAnUpgradeWouldHaveRun() throws {
        let domain = UserDefaults.registrationDomain
        let registered = UserDefaults.standard.volatileDomain(forName: domain)
        defer {
            UserDefaults.standard.removeVolatileDomain(forName: domain)
            UserDefaults.standard.setVolatileDomain(registered, forName: domain)
        }
        UserDefaults.standard.register(defaults: ["menubarIcon": "5", "showAppsOrWindows": "0"])
        let live = ["appearanceStyle": "2"]
        defaults.setPersistentDomain(live, forName: suiteName)
        let imported = try XCTUnwrap(PreferencesMigrations.domain(importing: ["preferencesVersion": "10.3.0", "language": "5", "holdShortcut": "⌘"]))
        XCTAssertEqual(imported["language"] as? String, "2", "10.12.0 remaps the language index")
        XCTAssertEqual(PreferencesMigrations.domain(importing: ["preferencesVersion": "10.1.0", "language": "54", "AppleLanguages": ["ko"]])?["language"] as? String, "21", "Korean, from the code")
        XCTAssertEqual((imported["holdShortcut"] as? [String: Any])?["string"] as? String, "⌘", "10.4.0 turns a key-equivalent string into storage")
        XCTAssertNil(imported["menubarIcon"], "a registered default is not in the file")
        XCTAssertNil(imported["showAppsOrWindows2"], "a registered default is not in the file")
        XCTAssertNil(imported["preferencesVersion"], "the file's stamp is not Kycle's")
        XCTAssertEqual(defaults.persistentDomain(forName: suiteName) as? [String: String], live, "the live domain is not touched")
        XCTAssertTrue(PreferencesMigrations.defaults === defaults)
    }

    // MARK: - U. Title truncation

    /// 7.0.0 reversed the dropdown: "End" was 0 up to 6.73.0 and is 2 since.
    func testUpgradeFromAnyVersionKeepsTheTitleTruncation() {
        for (version, stored, expected) in [
            ("6.72.0", "0", "2"), ("6.73.0", "0", "2"), ("6.73.0", "1", "1"), ("6.73.0", "2", "0"),
            ("7.0.0", "0", "0"), ("7.0.0", "2", "2"), ("7.0.1", "2", "2"),
        ] {
            defaults.setPersistentDomain(["titleTruncation": stored], forName: suiteName)
            PreferencesMigrations.updateToNewPreferences(version)
            XCTAssertEqual(defaults.string(forKey: "titleTruncation"), expected, "\(version), stored \(stored)")
        }
    }

    // MARK: - V. Apps with no window

    /// "Hide apps with no open window" became a dropdown in 7.26.0 (0 at the end, 1 hide), which 7.27.0 extended (0 show,
    /// 1 hide, 2 at the end). The gesture's own setting was in slot 4 until 10.0.0 moved it to 10.
    func testUpgradeFromAnyVersionKeepsAppsWithNoWindowWhereTheyWere() {
        for (version, stored, expected) in [
            ("7.25.0", ["hideWindowlessApps": "false"], ["": "2", "2": "2", "3": "2", "10": "2"]),
            ("7.25.0", ["hideWindowlessApps": "true"], ["": "1", "2": "1", "3": "1", "10": "1"]),
            ("7.26.0", ["showWindowlessApps": "0", "showWindowlessApps2": "1", "showWindowlessApps4": "0"], ["": "2", "2": "1", "10": "2"]),
            ("7.27.0", ["showWindowlessApps": "0", "showWindowlessApps2": "2", "showWindowlessApps4": "0"], ["": "0", "2": "2", "10": "0"]),
        ] {
            defaults.setPersistentDomain(stored, forName: suiteName)
            PreferencesMigrations.updateToNewPreferences(version)
            for suffix in ["", "2", "3", "10"] {
                XCTAssertEqual(defaults.string(forKey: "showWindowlessApps" + suffix), expected[suffix], "\(version), \(stored), slot \(suffix)")
            }
            if version == "7.25.0" { XCTAssertNil(defaults.string(forKey: "shortcutCount"), "no third shortcut was stored") }
        }
    }

    // MARK: - W. Language

    /// AltTab added languages in the middle of its list until 10.4.0, so an index means another language in each version.
    /// The code its dropdown stored next to the index does not move.
    func testUpgradeFromAnyVersionKeepsTheLanguage() {
        for (version, index, codes, expected, expectedCodes) in [
            ("7.1.0", "8", ["fr"], "5", ["fr"]), ("10.1.0", "54", ["ko"], "21", ["ko"]), ("10.3.0", "43", ["ar"], "15", ["ar"]),
            ("10.12.0", "25", ["pt-BR"], "9", ["pt-BR"]), ("10.12.0", "24", ["pt"], "0", nil), ("7.1.0", "32", ["cs"], "0", nil),
            ("10.12.0", "0", ["de-DE", "en-US"], "0", ["de-DE", "en-US"]), ("10.12.0", "58", nil, "21", nil), ("11.0.0", "21", ["ko"], "21", ["ko"]),
        ] as [(String, String, [String]?, String, [String]?)] {
            defaults.setPersistentDomain(["language": index, "AppleLanguages": codes as Any?].compactMapValues { $0 }, forName: suiteName)
            PreferencesMigrations.updateToNewPreferences(version)
            XCTAssertEqual(defaults.string(forKey: "language"), expected, "\(version), \(index) \(codes ?? [])")
            XCTAssertEqual(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] as? [String], expectedCodes, "\(version), \(index) \(codes ?? [])")
        }
    }

    // MARK: - Helpers

    private func storage(_ key: String) -> NSDictionary? {
        defaults.dictionary(forKey: key) as NSDictionary?
    }

    private func decodeExceptions() throws -> [ExceptionEntry] {
        let raw = try XCTUnwrap(defaults.string(forKey: "exceptions"), "expected an 'exceptions' JSON string")
        return try JSONDecoder().decode([ExceptionEntry].self, from: Data(raw.utf8))
    }
}

// MARK: - Test-target stand-ins for app-only symbols
//
// `PreferencesMigrations.swift` is compiled into the test target so we can pin its UserDefaults
// transforms; the regular `Preferences.swift` / `MacroPreferences.swift` aren't (they drag in the
// whole prefs/AppKit graph). The declarations below stand in for the symbols those files supply.
//
// FAITHFUL stubs (behavior matches production, so the migrations that use them are tested for real):
//   - ExceptionEntry + ExceptionHide/IgnorePreference: same fields + same String rawValues, so the
//     JSON produced by `jsonEncode` is byte-identical to production.
//   - ShowHowPreference.indexAsString: same case order / index values.
//   - Preferences.jsonEncode: the real JSONEncoder round-trip.
//   - Preferences.staticShortcutKeys and shortcutFromKeyEquivalent: same keys and parse as production.
// RECORDING stub: Preferences.shortcutStorage can't archive here (ShortcutRecorder's encoder needs its
// resource bundle, which the test target doesn't ship), so it records the parsed shortcut's fields instead.

// Faithful: exceptions model (matches src/preferences/Preferences.swift + MacroPreferences.swift)

enum ExceptionHidePreference: String, Codable, CaseIterable {
    case none = "0"
    case always = "1"
    case whenNoOpenWindow = "2"
    case windowTitleContains = "3"
}

enum ExceptionIgnorePreference: String, Codable, CaseIterable {
    case none = "0"
    case always = "1"
    case whenFullscreen = "2"
}

struct ExceptionEntry: Codable, Equatable {
    var bundleIdentifier: String
    var hide: ExceptionHidePreference
    var ignore: ExceptionIgnorePreference
    var windowTitleContains: [String]?

    init(bundleIdentifier: String, hide: ExceptionHidePreference, ignore: ExceptionIgnorePreference, windowTitleContains: [String]? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.hide = hide
        self.ignore = ignore
        self.windowTitleContains = windowTitleContains
    }
}

// Faithful: ShowHowPreference index mapping (show=0, hide=1, showAtTheEnd=2)

enum ShowHowPreference {
    case show
    case hide
    case showAtTheEnd

    var indexAsString: String {
        switch self {
            case .show: return "0"
            case .hide: return "1"
            case .showAtTheEnd: return "2"
        }
    }
}

// App-only singletons referenced by `migratePreferences()` (not exercised by the per-migration tests)

extension App {
    static let version = "99.99.99"
}

// Preferences encoding surface used by the migrations

extension Preferences {
    /// Faithful: same JSONEncoder default behavior as production, so exceptions migrations are tested for real.
    static func jsonEncode<T>(_ value: T) -> String where T: Encodable {
        let data = try! JSONEncoder().encode(value)
        return String(data: data, encoding: .utf8)!
    }
    static let staticShortcutKeys = [
        "focusWindowShortcut", "previousWindowShortcut", "cancelShortcut", "closeWindowShortcut",
        "minDeminWindowShortcut", "toggleFullscreenWindowShortcut", "quitAppShortcut", "hideShowAppShortcut", "searchShortcut",
    ]

    static func shortcutStorage(_ shortcut: Shortcut?, _ stringRepresentation: String?) -> NSDictionary {
        ["string": stringRepresentation ?? "", "keyCode": shortcut?.keyCode.rawValue ?? 0, "modifierFlags": shortcut?.modifierFlags.rawValue ?? 0]
    }

    static func shortcutFromKeyEquivalent(_ keyEquivalent: String) -> Shortcut? {
        keyEquivalent.isEmpty ? nil : Shortcut(keyEquivalent: keyEquivalent)
    }
}
