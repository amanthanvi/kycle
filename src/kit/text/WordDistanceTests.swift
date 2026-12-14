import XCTest

final class WordDistanceTests: XCTestCase {
    func testWholeWordEditsIncludeEmptyAndUnrelatedWords() {
        for (lhs, rhs, expected) in [("", "", 0), ("", "Tokyo", 5), ("abcd", "efgh", 4),
                                     ("abc", "xyzuvw", 6), ("京都", "東京", 2), ("✈️🚗", "🚗✈️", 1),
                                     ("Shinkasen", "Shinkansen", 1), ("GitHbu", "GitHub", 1)] {
            XCTAssertEqual(WordDistance.distance(Array(lhs), Array(rhs)), expected)
            XCTAssertEqual(WordDistance.distance(Array(rhs), Array(lhs)), expected)
        }
    }

    func testBoundedDistance() {
        func distance(_ a: String, _ b: String, _ limit: Int) -> Int? {
            let word = Array(b)
            let row = WordDistance.prefixDistances(Array(a), word[...], limit: limit)
            guard row.indices.contains(word.count), row[word.count] <= limit else { return nil }
            return row[word.count]
        }
        XCTAssertEqual(distance("kitten", "kitten", 2), 0)
        XCTAssertEqual(distance("tokio", "tokyo", 1), 1)
        XCTAssertEqual(distance("tkyo", "tokyo", 1), 1)
        XCTAssertNil(distance("abcd", "efgh", 1))
        XCTAssertEqual(distance("", "", 1), 0)
        XCTAssertEqual(distance("", "a", 1), 1)
        XCTAssertEqual(distance("a", "", 1), 1)
    }

    func testPrefixDistancesKeepWordOffsetsAndScoreEveryEligibleLength() {
        let text = Array("skip abcdXYZ")
        let row = WordDistance.prefixDistances(Array("abcd"), text[5...], limit: 2)
        XCTAssertEqual(row.indices, 2..<7)
        XCTAssertEqual(Array(row), [2, 1, 0, 1, 2])
    }
}
