import XCTest

final class LoginItemPolicyTests: XCTestCase {
    private let installed = URL(fileURLWithPath: "/Applications/Kycle.app", isDirectory: true)
    private let development = URL(fileURLWithPath: "/Users/dev/kycle/DerivedData/Build/Products/Debug/Kycle.app", isDirectory: true)

    /// The item the installed app takes over is the one resolving to its own bundle, with or without the trailing slash.
    func testAnItemResolvingToThisBundleIsThisApps() {
        XCTAssertTrue(LoginItemPolicy.isThisApp(URL(string: "file:///Applications/Kycle.app/"), appUrl: installed))
        XCTAssertTrue(LoginItemPolicy.isThisApp(URL(fileURLWithPath: "/Applications/Kycle.app", isDirectory: false), appUrl: installed))
    }

    /// Both products are named `Kycle.app`: a development build must not take the installed app's item, nor the
    /// installed app an item for another copy.
    func testAnotherCopyWithTheSameNameIsNot() {
        XCTAssertFalse(LoginItemPolicy.isThisApp(URL(string: "file:///Applications/Kycle.app/"), appUrl: development))
        XCTAssertFalse(LoginItemPolicy.isThisApp(URL(fileURLWithPath: "/Users/dev/Downloads/Kycle.app", isDirectory: true), appUrl: installed))
    }

    /// The launch agent's file is named after the bundle identifier, which a development build may share with the
    /// installed app.
    func testADevelopmentBuildLeavesLoginItemsAlone() {
        XCTAssertFalse(LoginItemPolicy.managesLoginItems(isDevelopmentBuild: true))
        XCTAssertTrue(LoginItemPolicy.managesLoginItems(isDevelopmentBuild: false))
    }

    func testAnItemThatDoesNotResolveIsNot() {
        XCTAssertFalse(LoginItemPolicy.isThisApp(nil, appUrl: installed))
        XCTAssertFalse(LoginItemPolicy.isThisApp(URL(string: "smb://server/Applications/Kycle.app"), appUrl: installed),
                       "a network URL whose path is the installed app's")
    }
}
