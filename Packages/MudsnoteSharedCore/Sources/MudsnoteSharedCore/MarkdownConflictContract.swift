import Foundation

/// Shared filename, conflict-copy detection, and title-derivation rules across macOS and iOS.
public enum MarkdownConflictContract: Sendable {
    public static let markdownExtensions: Set<String> = ["md", "markdown"]
    private static let leadingHeadingRegex = try! NSRegularExpression(pattern: #"^#{1,6}\s+"#)
    private static let slashCharset = CharacterSet(charactersIn: "/")

    public static func isMarkdownFilename(_ filename: String) -> Bool {
        let ext = (filename as NSString).pathExtension.lowercased()
        return markdownExtensions.contains(ext)
    }

    /// Derives a concise note title from a first line without splitting version numbers
    /// (`v1.2.3`), identifiers (`Node.js`), or URLs (`https://example.com/a.html`).
    public static func derivedTitle(fromFirstLine line: String, maxCharacters: Int = 60) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        // Strip leading markdown heading prefix if present.
        let strippedHeading: String
        let nsTrimmed = trimmed as NSString
        if let match = leadingHeadingRegex.firstMatch(
            in: trimmed,
            range: NSRange(location: 0, length: nsTrimmed.length)
        ) {
            strippedHeading = nsTrimmed.substring(from: NSMaxRange(match.range))
                .trimmingCharacters(in: .whitespaces)
        } else {
            strippedHeading = trimmed
        }
        guard !strippedHeading.isEmpty else { return "" }

        // If the entire line is a URL, keep its host + concise path rather than chopping at the first dot.
        if let url = URL(string: strippedHeading),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           let host = url.host, !host.isEmpty {
            let path = url.path == "/" ? "" : url.path
            let concise = (host + path).trimmingCharacters(in: slashCharset)
            return String(concise.prefix(maxCharacters))
        }

        // Split only on real sentence-ending punctuation: CJK sentence marks (`。！？`)
        // or ASCII `.` / `!` / `?` followed by whitespace (never mid-token like `v1.2.3` or `Node.js`).
        var sentenceEnd: String.Index?
        var idx = strippedHeading.startIndex
        while idx < strippedHeading.endIndex {
            let ch = strippedHeading[idx]
            if ch == "。" || ch == "！" || ch == "？" {
                sentenceEnd = idx
                break
            }
            if ch == "." || ch == "!" || ch == "?" {
                let next = strippedHeading.index(after: idx)
                if next == strippedHeading.endIndex || strippedHeading[next].isWhitespace {
                    sentenceEnd = idx
                    break
                }
            }
            idx = strippedHeading.index(after: idx)
        }

        let candidate = sentenceEnd.map { String(strippedHeading[..<$0]) } ?? strippedHeading
        let cleaned = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count > maxCharacters else { return cleaned }
        return String(cleaned.prefix(maxCharacters)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
