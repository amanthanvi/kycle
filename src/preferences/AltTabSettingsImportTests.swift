import Cocoa
import XCTest

/// Runs the whole first-launch path (`PreferencesMigrations.migratePreferences()`) against an isolated suite,
/// with AltTab's domains supplied as fixtures through `AltTabSettingsImport.readDomain`.
final class AltTabSettingsImportTests: XCTestCase {
    var defaults: UserDefaults!
    var suiteName: String!
    var altTab: [String: [String: Any]] = [:]
    private var originalReadDomain: ((String) -> [String: Any]?)!

    override func setUp() {
        super.setUp()
        suiteName = "com.amanthanvi.kycle.tests.alttab-import"
        defaults = TestDefaults.make(suiteName)
        PreferencesMigrations.defaults = defaults
        PreferencesMigrations.domainName = suiteName
        originalReadDomain = AltTabSettingsImport.readDomain
        altTab = [:]
        AltTabSettingsImport.readDomain = { [unowned self] in self.altTab[$0] }
    }

    override func tearDown() {
        AltTabSettingsImport.readDomain = originalReadDomain
        PreferencesMigrations.defaults = .standard
        PreferencesMigrations.domainName = App.bundleIdentifier
        TestDefaults.tearDown(defaults, suiteName)
        super.tearDown()
    }

    func testWithoutAltTabKycleStartsAsAFreshInstall() {
        PreferencesMigrations.migratePreferences()
        XCTAssertTrue(PreferencesMigrations.isFreshInstall)
        XCTAssertEqual(Set(kycle.keys), ["preferencesVersion", "isFreshInstall"])
    }

    func testCurrentAltTabSettingsAreAdoptedWithoutItsMachineState() {
        altTab[AltTabSettingsImport.bundleIdentifier] = [
            "preferencesVersion": "11.10.2", "isFreshInstall": true,
            "appearanceStyle": "1", "startAtLogin": "false", "AppleLanguages": ["fr"],
            "settingsWindowShownOnFirstLaunch": "true", "crashPolicy": "2", "theme": "1",
            "NSWindow Frame SettingsWindow": "0 0 700 500", "NSStatusItem VisibleCC Item-0": true,
            "SUEnableAutomaticChecks": false, "SULastCheckTime": Date(), "SUHasLaunchedBefore": true,
            "MSAppCenterInstallId": "id", "searchDiscovery.exposures": 3,
        ]
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(defaults.string(forKey: "appearanceStyle"), "1")
        XCTAssertEqual(defaults.string(forKey: "startAtLogin"), "false")
        XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), ["fr"])
        XCTAssertEqual(Set(kycle.keys), ["appearanceStyle", "startAtLogin", "AppleLanguages", "preferencesVersion", "isFreshInstall", AltTabSettingsImport.doneKey])
        XCTAssertEqual(defaults.string(forKey: "preferencesVersion"), App.version)
        XCTAssertFalse(PreferencesMigrations.isFreshInstall, "an AltTab user skips onboarding, like an upgrade")
        XCTAssertTrue(defaults.bool(forKey: AltTabSettingsImport.doneKey))
    }

    func testAltTabsScreenRecordingAnswerIsNotAdopted() {
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceStyle": "1", "screenRecordingPermissionSkipped": "true"]
        PreferencesMigrations.migratePreferences()
        XCTAssertNil(defaults.object(forKey: "screenRecordingPermissionSkipped"), "macOS grants Screen Recording per app, so Kycle asks for itself")
        XCTAssertEqual(defaults.string(forKey: "appearanceStyle"), "1")
    }

    func testANewerAltTabStillHasItsDroppedMenubarIconMapped() {
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.12.0", "menubarIcon": "4"]
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(defaults.string(forKey: "menubarIcon"), "1", "legacy filled becomes filled, though no migration threshold is above 11.10.2")
    }

    func testAKycleInstallFromBeforeTheIconsWereDroppedHasItsIconMapped() {
        defaults.set(App.version, forKey: "preferencesVersion")
        defaults.set("5", forKey: "menubarIcon")
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(defaults.string(forKey: "menubarIcon"), "2", "no versioned migration runs for Kycle's own version")
    }

    func testOldAltTabSettingsTakeTheMigrationsAnUpgradeWouldHaveRun() throws {
        altTab[AltTabSettingsImport.bundleIdentifier] = [
            "preferencesVersion": "10.3.0", "holdShortcut": "⌘", "language": "5", "showAppsOrWindows": "1", "crashPolicy": "0",
        ]
        PreferencesMigrations.migratePreferences()
        let hold = try XCTUnwrap(defaults.dictionary(forKey: "holdShortcut"), "10.4.0 turns a key-equivalent string into storage")
        XCTAssertEqual(hold["string"] as? String, "⌘")
        XCTAssertEqual(defaults.string(forKey: "language"), "2", "10.12.0 remaps the language index")
        XCTAssertEqual(defaults.string(forKey: "showAppsOrWindows2"), "1", "10.13.0 makes grouping per-shortcut")
        XCTAssertNil(defaults.object(forKey: "crashPolicy"))
        XCTAssertEqual(defaults.string(forKey: "preferencesVersion"), App.version)
    }

    func testChoicesDowngradedByAnEndedTrialAreRestored() {
        altTab[AltTabSettingsImport.bundleIdentifier] = [
            "preferencesVersion": "11.10.2", "appearanceStyle": "0", "appearanceSize": "1", "shortcutStyle": "1",
            "appearanceStyleOverride": "0", "shortcutStyleOverride": "1",
        ]
        altTab[AltTabSettingsImport.licenceSuiteName] = [
            "proTransition.rememberedAppearanceStyle": 2, "proTransition.rememberedAppearanceSize": 3,
            "proTransition.rememberedShortcutStyle": 2, "proTransition.rememberedAppearanceStyleOverride": 1,
            "proTransition.rememberedShortcutStyleOverride": 9, "trialStartDate": 1,
        ]
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(defaults.string(forKey: "appearanceStyle"), "2")
        XCTAssertEqual(defaults.string(forKey: "appearanceSize"), "3")
        XCTAssertEqual(defaults.string(forKey: "shortcutStyle"), "2")
        XCTAssertEqual(defaults.string(forKey: "appearanceStyleOverride"), "1")
        XCTAssertEqual(defaults.string(forKey: "shortcutStyleOverride"), "1", "an out-of-range remembered index is ignored")
        XCTAssertNil(defaults.object(forKey: "trialStartDate"))
        XCTAssertNil(defaults.object(forKey: "proTransition.rememberedAppearanceStyle"))
    }

    /// main.swift copies the language before the import, so it must do so exactly when the import is sure to follow.
    func testTheLanguageIsAdoptedAheadOfTheImportOnlyWhenTheImportWillRun() {
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceStyle": "1", "AppleLanguages": ["fr"]]
        for (domain, expected) in [
            ([:], ["fr"]),
            (["appearanceStyle": "2", AltTabSettingsImport.doneKey: false], ["fr"]),
            (["appearanceStyle": "2"], nil),
            ([AltTabSettingsImport.doneKey: true], nil),
            (["preferencesVersion": App.version], nil),
        ] as [([String: Any], [String]?)] {
            defaults.setPersistentDomain(domain, forName: suiteName)
            AltTabSettingsImport.adoptLanguageBeforeItIsFixed(defaults, suiteName)
            XCTAssertEqual(kycle["AppleLanguages"] as? [String], expected, "\(domain)")
            PreferencesMigrations.migratePreferences()
            XCTAssertEqual(kycle["AppleLanguages"] as? [String], expected, "\(domain), after the launch")
            XCTAssertEqual(defaults.string(forKey: "appearanceStyle") == "1", expected != nil, "\(domain): imported")
        }
    }

    func testALanguageAnInterruptedImportStagedIsNotAdoptedOnceAltTabHasNone() {
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceStyle": "1"]
        defaults.setPersistentDomain(["AppleLanguages": ["fr"], AltTabSettingsImport.doneKey: false], forName: suiteName)
        AltTabSettingsImport.adoptLanguageBeforeItIsFixed(defaults, suiteName)
        XCTAssertNil(kycle["AppleLanguages"])
    }

    /// AltTab 10.12.0's Portuguese, which Kycle lacks, becomes "System Default": macOS must not pick Brazilian for it.
    func testALanguageKycleLacksIsNotAdopted() {
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "10.12.0", "language": "24", "AppleLanguages": ["pt"]]
        AltTabSettingsImport.adoptLanguageBeforeItIsFixed(defaults, suiteName)
        XCTAssertNil(kycle["AppleLanguages"], "ahead of the import")
        PreferencesMigrations.migratePreferences()
        XCTAssertNil(kycle["AppleLanguages"], "after the import")
        XCTAssertEqual(defaults.string(forKey: "language"), "0")
    }

    func testAChoiceMadeAfterTheDowngradeIsKept() {
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceSize": "2"]
        altTab[AltTabSettingsImport.licenceSuiteName] = ["proTransition.rememberedAppearanceSize": 3]
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(defaults.string(forKey: "appearanceSize"), "2")
    }

    func testTheUpdatePolicyIsMirroredToSparkle() {
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "updatePolicy": "0", "SUEnableAutomaticChecks": true]
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(defaults.string(forKey: "updatePolicy"), "0")
        XCTAssertEqual(defaults.object(forKey: "SUEnableAutomaticChecks") as? Bool, false)
        XCTAssertEqual(defaults.object(forKey: "SUAutomaticallyUpdate") as? Bool, false)
    }

    func testExistingKyclePreferencesAreNeverReplaced() {
        defaults.set("1.0.0", forKey: "preferencesVersion")
        defaults.set("2", forKey: "appearanceStyle")
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceStyle": "1", "startAtLogin": "false"]
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(defaults.string(forKey: "appearanceStyle"), "2")
        XCTAssertNil(defaults.object(forKey: "startAtLogin"))
        XCTAssertNil(defaults.object(forKey: AltTabSettingsImport.doneKey))
    }

    func testSettingsImportedFromAFileAreNotReplaced() {
        defaults.set("2", forKey: "appearanceStyle")
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceStyle": "1"]
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(defaults.string(forKey: "appearanceStyle"), "2")
    }

    func testResetSettingsDoesNotImportAgain() {
        defaults.set(true, forKey: AltTabSettingsImport.doneKey)
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceStyle": "1"]
        PreferencesMigrations.migratePreferences()
        XCTAssertNil(defaults.object(forKey: "appearanceStyle"))
    }

    func testAfterAResetTheNextLaunchIsNotAFirstLaunch() {
        PreferencesMigrations.afterReplacingTheDomain.forEach { defaults.set($0.value, forKey: $0.key) }
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceStyle": "1"]
        PreferencesMigrations.migratePreferences()
        XCTAssertNil(defaults.object(forKey: "appearanceStyle"), "AltTab's settings are not imported again")
        XCTAssertFalse(PreferencesMigrations.isFreshInstall, "onboarding is not replayed for someone who reset or loaded a settings file")
    }

    func testTheImportHappensOnce() {
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceStyle": "1"]
        PreferencesMigrations.migratePreferences()
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceStyle": "2", "startAtLogin": "false"]
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(defaults.string(forKey: "appearanceStyle"), "1")
        XCTAssertNil(defaults.object(forKey: "startAtLogin"))
    }

    func testALaunchThatDiedMidImportImportsAgain() {
        defaults.setPersistentDomain(["appearanceStyle": "2", "theme": "1", AltTabSettingsImport.doneKey: false], forName: suiteName)
        altTab[AltTabSettingsImport.bundleIdentifier] = ["preferencesVersion": "11.10.2", "appearanceStyle": "1"]
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(defaults.string(forKey: "appearanceStyle"), "1")
        XCTAssertNil(defaults.object(forKey: "theme"))
        XCTAssertTrue(defaults.bool(forKey: AltTabSettingsImport.doneKey))
    }

    /// The staged values are AltTab's, unmigrated and unfiltered: stamping them with Kycle's version would make them
    /// current Kycle settings for good.
    func testAnInterruptedImportWhoseSourceIsGoneIsDiscarded() {
        let staged: [String: Any] = ["appearanceStyle": "2", "holdShortcut": "⌘", "screenRecordingPermissionSkipped": "true",
                                     "theme": "1", AltTabSettingsImport.doneKey: false]
        defaults.setPersistentDomain(staged, forName: suiteName)
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(Set(kycle.keys), ["preferencesVersion", "isFreshInstall"], "AltTab's domain is gone: nothing staged survives")
        XCTAssertTrue(PreferencesMigrations.isFreshInstall)
        defaults.setPersistentDomain(staged, forName: suiteName)
        altTab[AltTabSettingsImport.bundleIdentifier] = [:]
        PreferencesMigrations.migratePreferences()
        XCTAssertEqual(Set(kycle.keys), ["preferencesVersion", "isFreshInstall"], "an emptied AltTab domain is no source either")
    }

    /// Only a domain an import staged is discarded: a first launch's machine state, with no staging marker, stays.
    func testAFirstLaunchWithNothingToImportKeepsWhatItsDomainHolds() {
        defaults.setPersistentDomain(["SUHasLaunchedBefore": true, "NSWindow Frame SettingsWindow": "0 0 1 1"], forName: suiteName)
        PreferencesMigrations.migratePreferences()
        XCTAssertTrue(PreferencesMigrations.isFreshInstall)
        XCTAssertEqual(Set(kycle.keys), ["SUHasLaunchedBefore", "NSWindow Frame SettingsWindow", "preferencesVersion", "isFreshInstall"])
    }

    func testAnAltTabDomainWithNothingToKeepIsAFreshInstall() {
        altTab[AltTabSettingsImport.bundleIdentifier] = ["SUHasLaunchedBefore": true, "NSWindow Frame SettingsWindow": "0 0 1 1"]
        PreferencesMigrations.migratePreferences()
        XCTAssertTrue(PreferencesMigrations.isFreshInstall)
        XCTAssertEqual(Set(kycle.keys), ["preferencesVersion", "isFreshInstall"])
    }

    private var kycle: [String: Any] { defaults.persistentDomain(forName: suiteName) ?? [:] }
}

// Test-target stand-in: the owned preferences this file's fixtures use (production: `Preferences.defaultValues`' keys).
extension Preferences {
    static let ownedKeys: Set<String> = [
        "appearanceStyle", "appearanceSize", "shortcutStyle", "appearanceStyleOverride", "appearanceSizeOverride",
        "shortcutStyleOverride", "holdShortcut", "language", "showAppsOrWindows2", "startAtLogin", "updatePolicy",
        "exceptions", "settingsWindowShownOnFirstLaunch", "screenRecordingPermissionSkipped", "menubarIcon",
    ]
}
