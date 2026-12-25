#if DEBUG
import XCTest

final class DemoSceneTests: XCTestCase {
    private let searchWord = "launch"
    private let launchTitles: Set = ["#launch — Harbor team", "Launch checklist – Team wiki", "Launch budget 2027", "Launch day"]

    private func matches(_ query: String) -> [DemoScene.Window] {
        let search = Search()
        search.update(query)
        return DemoScene.windows.filter {
            search.result(appName: DemoScene.apps[$0.app].name, title: $0.title).relevance > 0
        }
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

    func testSearchNarrows() {
        XCTAssertEqual(Set(matches(searchWord).map(\.title)), launchTitles)
    }

    func testSearchNarrowsKeyByKey() {
        let counts = (1...searchWord.count).map { matches(String(searchWord.prefix($0))).count }
        XCTAssertEqual(counts, counts.sorted(by: >))
    }

    func testPlanMirrorsTheScene() {
        let plan = DemoScene.plan
        XCTAssertEqual(plan.appNames, DemoScene.apps.map(\.name))
        XCTAssertEqual(plan.windows.map(\.title), DemoScene.windows.map(\.title))
        XCTAssertEqual(plan.windows.map(\.appIndex), DemoScene.windows.map(\.app))
        XCTAssertEqual(plan.windows.map { [$0.width, $0.height] }, DemoScene.windows.map { [$0.width, $0.height] })
    }
}
#endif
