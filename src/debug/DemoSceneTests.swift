#if DEBUG
import XCTest

final class DemoSceneTests: XCTestCase {
    private let launchTitles: Set = ["#launch — Harbor team", "Launch checklist – Team wiki", "Launch budget 2027", "Launch day"]

    private func matches(_ query: String) -> [DemoScene.Window] {
        DemoScene.windows.filter {
            SearchTestable.tierMatch(query: query, text: $0.title) != nil
                || SearchTestable.tierMatch(query: query, text: DemoScene.apps[$0.app].name) != nil
        }
    }

    func testWindowCount() {
        XCTAssertTrue((9...14).contains(DemoScene.windows.count))
    }

    func testAppsInRangeAllUsed() {
        XCTAssertTrue(DemoScene.windows.allSatisfy { DemoScene.apps.indices.contains($0.app) })
        XCTAssertEqual(Set(DemoScene.windows.map(\.app)), Set(DemoScene.apps.indices))
    }

    func testOwnIconPerApp() {
        XCTAssertEqual(Set(DemoScene.apps.map(\.icon)).count, DemoScene.apps.count)
    }

    func testEveryPictureOnce() {
        XCTAssertEqual(DemoScene.windows.map(\.art).sorted { "\($0)" < "\($1)" }, DemoScene.Art.allCases.sorted { "\($0)" < "\($1)" })
    }

    func testTitlesDistinct() {
        XCTAssertEqual(Set(DemoScene.windows.map(\.title)).count, DemoScene.windows.count)
    }

    func testProportionsVary() {
        XCTAssertTrue(DemoScene.windows.contains { $0.height > $0.width })
        XCTAssertTrue(DemoScene.windows.contains { $0.width / $0.height >= 1.6 })
    }

    /// Under `SearchTestable.tierMatch`, the matcher `Search.matches` runs on titles and app names.
    func testSearchNarrows() {
        XCTAssertEqual(Set(matches(DemoScene.searchWord).map(\.title)), launchTitles)
    }

    func testSearchNarrowsKeyByKey() {
        let counts = (1...DemoScene.searchWord.count).map { matches(String(DemoScene.searchWord.prefix($0))).count }
        XCTAssertEqual(counts, counts.sorted(by: >))
        XCTAssertLessThan(counts.last!, DemoScene.windows.count)
    }

    func testPlanMirrorsTheScene() {
        let plan = DemoScene.plan
        XCTAssertEqual(plan.appNames, DemoScene.apps.map(\.name))
        XCTAssertEqual(plan.windows.map(\.title), DemoScene.windows.map(\.title))
        XCTAssertEqual(plan.windows.map(\.appIndex), DemoScene.windows.map(\.app))
        XCTAssertEqual(plan.windows.map(\.width), DemoScene.windows.map(\.width))
    }
}
#endif
