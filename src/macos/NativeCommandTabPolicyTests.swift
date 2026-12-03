import XCTest

final class NativeCommandTabPolicyTests: XCTestCase {
    private let kycle = NativeCommandTabPolicy.releaseBundleIdentifier
    private let development = NativeCommandTabPolicy.developmentBundleIdentifier

    /// AltTab's quit gives ⌘⇥ back to macOS, so Kycle writes its own state again; other apps quitting change nothing.
    func testAltTabQuittingMakesKycleReapplyItsState() {
        XCTAssertTrue(NativeCommandTabPolicy.reappliesAfterQuitOf(["com.apple.Safari", AltTabSettingsImport.bundleIdentifier], ownBundleIdentifier: kycle))
        XCTAssertFalse(NativeCommandTabPolicy.reappliesAfterQuitOf(["com.apple.Safari", nil], ownBundleIdentifier: kycle))
        XCTAssertFalse(NativeCommandTabPolicy.reappliesAfterQuitOf([], ownBundleIdentifier: kycle))
        XCTAssertFalse(NativeCommandTabPolicy.reappliesAfterQuitOf([AltTabSettingsImport.bundleIdentifier], ownBundleIdentifier: AltTabSettingsImport.bundleIdentifier),
                       "a build still carrying AltTab's identifier saw itself quit")
    }

    /// Another Kycle quitting, in either order, makes the one left write its own state again: the one that quit
    /// wrote the setting for shortcuts this one cannot see.
    func testAnotherKycleQuittingMakesTheOneLeftReapplyItsState() {
        XCTAssertTrue(NativeCommandTabPolicy.reappliesAfterQuitOf([development], ownBundleIdentifier: kycle), "a development build quit")
        XCTAssertTrue(NativeCommandTabPolicy.reappliesAfterQuitOf([kycle], ownBundleIdentifier: development), "the installed app quit")
        XCTAssertTrue(NativeCommandTabPolicy.reappliesAfterQuitOf([development], ownBundleIdentifier: development), "another development build quit")
        XCTAssertFalse(NativeCommandTabPolicy.reappliesAfterQuitOf(["\(development).perf"], ownBundleIdentifier: kycle),
                       "a benchmark build never writes the setting")
    }

    /// A development build leaves ⌘⇥ to the installed Kycle while that one runs.
    func testADevelopmentBuildLeavesCommandTabToTheInstalledKycle() {
        XCTAssertFalse(NativeCommandTabPolicy.developmentBuildRestoresOnExit(isCrashing: false, ownProcessIdentifier: 200, releaseProcessIdentifiers: { [100] }))
        XCTAssertTrue(NativeCommandTabPolicy.developmentBuildRestoresOnExit(isCrashing: false, ownProcessIdentifier: 200, releaseProcessIdentifiers: { [] }))
        XCTAssertTrue(NativeCommandTabPolicy.developmentBuildRestoresOnExit(isCrashing: false, ownProcessIdentifier: 200, releaseProcessIdentifiers: { [200] }),
                      "a development build carrying the release identifier finds only itself")
    }

    /// A crash turns ⌘⇥ back on without asking LaunchServices who else runs.
    func testACrashRestoresWithoutLookingForTheInstalledKycle() {
        var asked = false
        XCTAssertTrue(NativeCommandTabPolicy.developmentBuildRestoresOnExit(isCrashing: true, ownProcessIdentifier: 200, releaseProcessIdentifiers: {
            asked = true
            return [100]
        }))
        XCTAssertFalse(asked)
    }

    /// The identifiers are copies of the build settings; this fails if the two drift apart.
    func testTheIdentifiersMatchTheBuildConfigurations() throws {
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("config")
        XCTAssertEqual(try bundleIdentifier(config.appendingPathComponent("base.xcconfig")), NativeCommandTabPolicy.releaseBundleIdentifier)
        XCTAssertEqual(try bundleIdentifier(config.appendingPathComponent("debug.xcconfig")), NativeCommandTabPolicy.developmentBundleIdentifier)
    }

    private func bundleIdentifier(_ xcconfig: URL) throws -> String? {
        try String(contentsOf: xcconfig, encoding: .utf8).components(separatedBy: .newlines)
            .map { $0.components(separatedBy: "//")[0].trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("PRODUCT_BUNDLE_IDENTIFIER ") || $0.hasPrefix("PRODUCT_BUNDLE_IDENTIFIER=") }?
            .components(separatedBy: "=").last?.trimmingCharacters(in: .whitespaces)
    }
}
