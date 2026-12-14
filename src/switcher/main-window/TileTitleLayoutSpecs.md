# Search highlights in window titles

`TileTitle` records the full text and its matches together. A combined title joins the app
and window with ` - ` and skips duplicate names. Count the window's matches from the
end of the combined title, since a leading combining mark can join the separator.
A missing app name leaves just the window title.

`TileTitleLayout` measures one line of text at the tile's width. The truncation preference
chooses which end or middle to replace with an ellipsis. A tile can reuse that layout for
another query with the same title, font, width and truncation mode.

- Match ranges count characters in the full title. The label needs UTF-16 offsets in the
  displayed string. An emoji or decomposed accent can occupy several units.
- An acronym colors only the matching initials. A match inside the hidden portion colors
  the ellipsis. A match crossing the cut colors the visible part and the ellipsis.
- Empty text or zero available width produces no highlights. With room for only an
  ellipsis, any match colors it.
- A tile outside the viewport uses the title, ranges and width from its last layout when
  it scrolls into view, even if the model has already received a different title.

## Test scenarios

- **testCombinedTitleUsesCharacterOffsetsAndShowsBothMatches** matches both names, then each alone, with an emoji before the match.
- **testDuplicateNamesAppearOnceAndNoQueryNeedsNoHighlightLayout** distinguishes plain text from an active match.
- **testCombiningMarkJoiningTheSeparatorDoesNotShiftTheRestOfTheTitle** checks the UTF-16 position of "Inbox" after a combining accent.
- **testAcronymHighlightsOnlyMatchedInitials** maps "lctw" to four separate letters.
- **testOnlyHiddenHighlightsColorTheEllipsis** covers head, middle and tail truncation, including a match across the cut.
- **testUTF16OffsetsSurviveComposedCharactersAndTruncation** keeps an emoji and a decomposed accent intact.
- **testZeroWidthAndOnlyEllipsis** checks empty labels and a title reduced to one glyph.

The benchmark walk checks deferred labels during scrolling and retitling.
