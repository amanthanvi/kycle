import Foundation

/// Builds the GitHub "new issue" link the feedback window opens. Kycle posts nothing itself, so the report travels in
/// the URL's query string: GitHub receives the title and body when the browser opens the page, and publishes the
/// issue only once the user submits it there. The debug profile is too long for that and goes to the clipboard.
enum FeedbackIssueUrl {
    /// Measured against github.com: a new-issue URL of up to ~6400 characters is served, ~6500 answers HTTP 500
    /// and ~8300 answers 414. Logged-out users are redirected to a sign-in page that carries the URL again, which
    /// is why it is far below the 8 KB a browser accepts.
    static let maxLength = 5000
    static let ellipsis = "…"
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// `bodyWasCut` tells the caller the user's text did not fit and ends with an ellipsis in the URL.
    static func make(title: String, body: String, base: String = Endpoints.newIssueUrl, maxLength: Int = maxLength) -> (url: URL, bodyWasCut: Bool) {
        let prefix = base + "?title="
        let separator = "&body="
        let titleBudget = maxLength - prefix.count - separator.count
        let (encodedTitle, titleWasCut) = clip(title, toEncodedLength: titleBudget)
        let (encodedBody, bodyWasCut) = clip(body, toEncodedLength: maxLength - prefix.count - encodedTitle.count - separator.count)
        return (URL(string: prefix + encodedTitle + separator + encodedBody)!, bodyWasCut || titleWasCut)
    }

    /// The percent-encoding is done here rather than by `URLComponents`, which leaves `+` and `&` unescaped in query values.
    static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    /// Cuts on character boundaries so an emoji or an accent sequence is never split.
    private static func clip(_ text: String, toEncodedLength budget: Int) -> (encoded: String, wasCut: Bool) {
        let encoded = encode(text)
        guard encoded.count > max(budget, 0) else { return (encoded, false) }
        let suffix = encode(ellipsis)
        guard budget >= suffix.count else { return ("", true) }
        var result = ""
        for character in text {
            let piece = encode(String(character))
            guard result.count + piece.count + suffix.count <= budget else { break }
            result += piece
        }
        return (result + suffix, true)
    }
}
