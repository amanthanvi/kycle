# Text layout for search matches

The switcher and Settings highlight UTF-16 ranges in the text currently on screen.
A logical match can cross a line or span two different writing directions. Paint
each of its visible pieces separately. In Arabic, a prefix starts at the right
edge. No piece can extend into text omitted by a line limit.

Each drawing path reuses its own TextKit objects on the main thread.

## Test scenarios

- **testArabicPrefixEndsAtTheRightEdgeOfTheWord** locates the first letters on the right of an Arabic word.
- **testMixedDirectionsLeaveTheUnmatchedMiddleUnpainted** preserves a gap between the two parts of a bidirectional match.
- **testReusedLayoutHonorsTheNextLineLimitAndText** checks a shorter line limit, new text and invalid ranges on one layout.
