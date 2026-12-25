# FeedbackIssueUrl — Specs

## Summary

The feedback window never sends anything itself. On confirmation it opens the user's browser on this fork's GitHub new-issue page (`Endpoints.newIssueUrl`) with the title and body prefilled; the user reviews the issue and submits it there. Prefilling means the title and body are in the link's query string, so GitHub receives them as soon as the page opens; the issue is published only when the user submits it. `FeedbackIssueUrl.make` builds that link. The debug profile is not in the link: it is copied to the clipboard for the user to paste if they choose to.

## Behavior & edge cases

- **Format**: `<newIssueUrl>?title=<encoded title>&body=<encoded body>`. Both values are percent-encoded by hand with only `A-Z a-z 0-9 - . _ ~` left as is, because `URLComponents` leaves `+` and `&` unescaped in query values, and GitHub reads `+` as a space.
- **No label or issue type**: GitHub supports `labels`, but its documentation says a URL using a parameter the user has no permission for returns a 404, and ordinary reporters can't label issues. A 404 would break the feature for exactly the people it is for, so the report kind is not in the link. (GitHub's `type` parameter for issue types is not documented at all.)
- **Length**: GitHub answers HTTP 500 for new-issue URLs from ~6500 characters and 414 from ~8300 (measured, logged-out, because the sign-in redirect repeats the URL). `maxLength` is 5000. A body whose encoded form doesn't fit is cut on a character boundary (never inside an emoji, accent sequence or surrogate pair) and ends with `…`; `bodyWasCut` is then true. A title is cut the same way only if it alone exceeds the limit, which the window's 256-unit title cap prevents.
- **Confirmation**: before opening the browser, the window says that the draft goes to GitHub when the page opens and is published only when the user submits it there. It never says nothing is sent before submitting: the link itself carries the draft.
- **Clipboard**: the window copies the debug profile (`DebugProfile.make`) once the user confirms, just before it opens the browser. Its CPU figure takes `top` over a second to measure, off the main thread, starting when the confirmation opens; Kycle keeps working meanwhile, and the form's button stays off from the confirmation until the browser opens. When `bodyWasCut`, the full body is placed in front of the profile, and the confirmation says so.
- **Draft**: the window keeps the draft after opening the browser (a closed tab would otherwise lose the text) and closes itself, unless the user has started another report in it.

## Test scenarios

Mirrors `FeedbackIssueUrlTests.swift` 1:1.

- **testPlainTextBecomesTitleAndBodyQuery** — exact URL for a simple title and body; not cut.
- **testDefaultBaseIsTheForkNewIssuePage** — `Endpoints.newIssueUrl` is `https://github.com/amanthanvi/kycle/issues/new` and is the default base.
- **testReservedCharactersAreEscapedAndRoundTrip** — `& = + # % ? /`, newlines, backticks, quotes: only `title` and `body` parameters, no fragment, no literal `+`, values decode back unchanged.
- **testUnicodeRoundTrips** — CJK, accents, combining sequence, ZWJ emoji decode back unchanged; the URL is pure ASCII.
- **testEmptyBodyIsNotCut** — empty body gives `&body=` and `bodyWasCut == false`.
- **testLongBodyIsCutWithEllipsisWithinLimit** — a 25 000-character body is cut, ends with `…`, a prefix of the original, URL within `maxLength`.
- **testBodyExactlyAtTheLimitIsKept** — exactly at the limit is kept, one character more is cut.
- **testCutNeverSplitsCharacters** — repeated ZWJ emoji at 100 different limits: only whole characters survive.
- **testWindowCapsAlwaysFitTheLimit** — a 256-unit CJK title and a 64K-unit CJK body (the window's caps) fit, title intact, body cut.
- **testOversizedTitleIsCutAndBodyDropped** — a 10 000-character title is cut with `…`, body empty, URL within the limit.
