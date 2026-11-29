import Cocoa

class Markdown {
    private static let titleAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.boldSystemFont(ofSize: 15)
    ]
    private static let listItemParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = 20
        return style
    }()
    private static let listItemAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13),
        .paragraphStyle: listItemParagraphStyle
    ]
    private static let boldAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.boldSystemFont(ofSize: 13)
    ]
    private static let linkAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13),
        .foregroundColor: NSColor.blue,
        .underlineStyle: NSUnderlineStyle.single.rawValue
    ]
    private static let baseAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13),
        .foregroundColor: NSColor.labelColor,
    ]
    /// Indexed by quote depth minus one. Quotes hold long legal text (the licences in acknowledgments.md),
    /// so they are set smaller, and nesting indents instead of drawing quote bars.
    private static let quoteAttributes: [[NSAttributedString.Key: Any]] = (0..<4).map { level in
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = CGFloat(level) * 14
        style.headIndent = style.firstLineHeadIndent
        style.paragraphSpacing = 5
        return [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
    }
    private static let linkRegex = try! NSRegularExpression(pattern: "\\[(.*?)\\]\\((.*?)\\)")
    private static let boldRegex = try! NSRegularExpression(pattern: "\\*\\*(.*?)\\*\\*")

    static func toAttributedString(_ markdown: String) -> NSAttributedString {
        let attributedString = NSMutableAttributedString()
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix(">") {
                appendQuote(line, attributedString)
                continue
            }
            let processedLine = NSMutableAttributedString(string: String(line) + "\n", attributes: baseAttributes)
            // links
            let linkMatches = linkRegex.matches(in: processedLine.string, range: NSRange(location: 0, length: processedLine.string.utf16.count))
            for match in linkMatches.reversed() {
                let linkTextRange = match.range(at: 1)
                let linkURLRange = match.range(at: 2)
                let linkText = processedLine.attributedSubstring(from: linkTextRange).string
                let linkURL = processedLine.attributedSubstring(from: linkURLRange).string
                processedLine.replaceCharacters(in: match.range, with: linkText)
                processedLine.addAttributes(linkAttributes, range: NSRange(location: match.range.location, length: linkText.utf16.count))
                processedLine.addAttribute(.link, value: linkURL, range: NSRange(location: match.range.location, length: linkText.utf16.count))
            }
            // titles
            let titlePattern = "## "
            if processedLine.string.starts(with: titlePattern) {
                processedLine.replaceCharacters(in: NSRange(location: 0, length: titlePattern.count), with: "")
                processedLine.addAttributes(titleAttributes, range: NSRange(location: 0, length: processedLine.length - 1)) // Exclude the newline
                attributedString.append(processedLine)
                continue
            }
            // bold
            let boldMatches = boldRegex.matches(in: processedLine.string, range: NSRange(location: 0, length: processedLine.string.utf16.count))
            for match in boldMatches.reversed() {
                let boldTextRange = match.range(at: 1)
                let boldText = processedLine.attributedSubstring(from: boldTextRange).string
                processedLine.replaceCharacters(in: match.range, with: boldText)
                processedLine.addAttributes(boldAttributes, range: NSRange(location: match.range.location, length: boldText.utf16.count))
            }
            // list items
            let listPattern = "*"
            if processedLine.string.trimmingCharacters(in: .whitespaces).starts(with: listPattern) {
                processedLine.replaceCharacters(in: NSRange(location: 0, length: listPattern.count), with: "•")
                processedLine.addAttributes(listItemAttributes, range: NSRange(location: 0, length: processedLine.length - 1))
            }
            attributedString.append(processedLine)
        }
        return attributedString
    }

    /// `> text`, with one `>` per nesting level. Quote lines are rendered verbatim, without inline
    /// markup. A bare `>` only separates paragraphs (so the file also renders as separate paragraphs
    /// on GitHub); `paragraphSpacing` already spaces them here.
    private static func appendQuote(_ line: Substring, _ attributedString: NSMutableAttributedString) {
        let depth = line.prefix { $0 == ">" }.count
        let text = line.dropFirst(depth).drop { $0 == " " }
        guard !text.isEmpty else { return }
        attributedString.append(NSAttributedString(string: String(text) + "\n", attributes: quoteAttributes[min(depth, quoteAttributes.count) - 1]))
    }
}
