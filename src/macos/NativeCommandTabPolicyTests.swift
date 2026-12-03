import XCTest

final class NativeCommandTabPolicyTests: XCTestCase {
    private let kycle = NativeCommandTabPolicy.releaseBundleIdentifier

    /// AltTab's quit gives ⌘⇥ back to macOS, so Kycle writes its own state again; other apps quitting change nothing.
    func testAltTabQuittingMakesKycleReapplyItsState() {
        XCTAssertTrue(NativeCommandTabPolicy.reappliesAfterQuitOf(["com.apple.Safari", AltTabSettingsImport.bundleIdentifier], ownBundleIdentifier: kycle))
        XCTAssertFalse(NativeCommandTabPolicy.reappliesAfterQuitOf(["com.apple.Safari", nil], ownBundleIdentifier: kycle))
        XCTAssertFalse(NativeCommandTabPolicy.reappliesAfterQuitOf([], ownBundleIdentifier: kycle))
        XCTAssertFalse(NativeCommandTabPolicy.reappliesAfterQuitOf([AltTabSettingsImport.bundleIdentifier], ownBundleIdentifier: AltTabSettingsImport.bundleIdentifier),
                       "a build still carrying AltTab's identifier saw itself quit")
    }

    /// A development build leaves ⌘⇥ to the installed Kycle while that one runs.
    func testADevelopmentBuildLeavesCommandTabToTheInstalledKycle() {
        XCTAssertFalse(NativeCommandTabPolicy.developmentBuildRestoresOnExit(ownProcessIdentifier: 200, releaseProcessIdentifiers: [100]))
        XCTAssertTrue(NativeCommandTabPolicy.developmentBuildRestoresOnExit(ownProcessIdentifier: 200, releaseProcessIdentifiers: []))
        XCTAssertTrue(NativeCommandTabPolicy.developmentBuildRestoresOnExit(ownProcessIdentifier: 200, releaseProcessIdentifiers: [200]),
                      "a development build carrying the release identifier finds only itself")
    }
}
