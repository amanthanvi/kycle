import XCTest

final class FeedbackIssueUrlTests: XCTestCase {
    private func query(_ url: URL) -> [String: String] {
        Dictionary(uniqueKeysWithValues: URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value ?? "") })
    }

    /// Plain title and body land in `title` and `body` on this fork's new-issue page. The address is written out, so the
    /// test fails if reports would go anywhere else.
    func testPlainTextBecomesTitleAndBodyQuery() {
        let result = FeedbackIssueUrl.make(title: "Crash on start", body: "It closes.")
        XCTAssertEqual(result.url.absoluteString, "https://github.com/amanthanvi/kycle/issues/new?title=Crash%20on%20start&body=It%20closes.")
        XCTAssertFalse(result.bodyWasCut)
    }

    /// `& = + # % ? /` and newlines are escaped, so a value can't add a parameter or turn into a fragment, and a `+` stays a plus.
    func testReservedCharactersAreEscapedAndRoundTrip() {
        let title = "a&body=evil #1 100% c++ ?x=y/z"
        let body = "line1\nline2\r\n`code` <b>\"q\"</b>"
        let url = FeedbackIssueUrl.make(title: title, body: body).url
        XCTAssertNil(url.fragment)
        XCTAssertEqual(Set(query(url).keys), ["title", "body"])
        XCTAssertEqual(query(url)["title"], title)
        XCTAssertEqual(query(url)["body"], body)
        XCTAssertFalse(url.absoluteString.contains("+"))
    }

    /// Non-ASCII text, emoji and combining sequences survive as UTF-8 percent-escapes.
    func testUnicodeRoundTrips() {
        let body = "日本語 é e\u{301} 👨‍👩‍👦 🙂"
        let url = FeedbackIssueUrl.make(title: "ünï", body: body).url
        XCTAssertEqual(query(url)["title"], "ünï")
        XCTAssertEqual(query(url)["body"], body)
        XCTAssertTrue(url.absoluteString.allSatisfy { $0.isASCII })
    }

    /// A body whose encoded form would pass the limit is cut at a character boundary, ends with an ellipsis, and the URL stays within the limit.
    func testLongBodyIsCutWithEllipsisWithinLimit() {
        let body = String(repeating: "word\n", count: 5000)
        let result = FeedbackIssueUrl.make(title: "t", body: body)
        XCTAssertTrue(result.bodyWasCut)
        XCTAssertLessThanOrEqual(result.url.absoluteString.count, FeedbackIssueUrl.maxLength)
        XCTAssertGreaterThan(result.url.absoluteString.count, FeedbackIssueUrl.maxLength - 3, "a newline takes three characters: nothing more that fits was cut")
        let sent = query(result.url)["body"]!
        XCTAssertTrue(sent.hasSuffix(FeedbackIssueUrl.ellipsis))
        XCTAssertTrue(body.hasPrefix(String(sent.dropLast())))
    }

    /// A body that fits within a few characters of the limit is kept whole.
    func testBodyExactlyAtTheLimitIsKept() {
        let fixed = FeedbackIssueUrl.make(title: "t", body: "").url.absoluteString.count
        let limit = fixed + 50
        let fits = FeedbackIssueUrl.make(title: "t", body: String(repeating: "a", count: 50), maxLength: limit)
        XCTAssertFalse(fits.bodyWasCut)
        XCTAssertEqual(fits.url.absoluteString.count, limit)
        XCTAssertTrue(FeedbackIssueUrl.make(title: "t", body: String(repeating: "a", count: 51), maxLength: limit).bodyWasCut)
    }

    /// Cutting never splits an emoji, a combining sequence or a surrogate pair, whatever the limit.
    func testCutNeverSplitsCharacters() {
        let family = "👨‍👩‍👦"
        let body = String(repeating: family, count: 200)
        for limit in 120..<220 {
            let result = FeedbackIssueUrl.make(title: "t", body: body, maxLength: limit)
            XCTAssertLessThanOrEqual(result.url.absoluteString.count, limit)
            let sent = query(result.url)["body"]!
            XCTAssertTrue(sent.dropLast(sent.hasSuffix(FeedbackIssueUrl.ellipsis) ? 1 : 0).allSatisfy { String($0) == family })
        }
    }

    /// Worst case for the window's own caps (a 256-unit title and non-ASCII text) still produces a URL within the limit.
    func testWindowCapsAlwaysFitTheLimit() {
        let title = String(repeating: "日", count: 256)
        let result = FeedbackIssueUrl.make(title: title, body: String(repeating: "日", count: 64 * 1024))
        XCTAssertLessThanOrEqual(result.url.absoluteString.count, FeedbackIssueUrl.maxLength)
        XCTAssertEqual(query(result.url)["title"], title)
        XCTAssertTrue(result.bodyWasCut)
    }
}
