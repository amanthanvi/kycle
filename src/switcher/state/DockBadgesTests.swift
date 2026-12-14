import XCTest

final class DockBadgesTests: XCTestCase {
    private let mail = URL(fileURLWithPath: "/Applications/Mail.app")
    private let browser = URL(fileURLWithPath: "/Applications/Browser.app")

    func testRequiresAnIdentifiableDockItem() {
        XCTAssertNil(DockBadges([]))
        XCTAssertNil(DockBadges([(nil, "42")]))
    }

    func testOnlyRegularAppsWithAMatchingURLGetTheirBadge() throws {
        let badges = try XCTUnwrap(DockBadges([(nil, "42"), (mail, "7"), (mail, "8")]))
        XCTAssertEqual(badges.label(for: mail, isRegular: true), "7")
        XCTAssertNil(badges.label(for: browser, isRegular: true))
        XCTAssertNil(badges.label(for: mail, isRegular: false))
        XCTAssertNil(badges.label(for: nil, isRegular: true))
    }

    func testAnUnbadgedFirstItemClearsTheBadge() throws {
        let badges = try XCTUnwrap(DockBadges([(mail, nil), (mail, "7")]))
        XCTAssertNil(badges.label(for: mail, isRegular: true))
    }
}
