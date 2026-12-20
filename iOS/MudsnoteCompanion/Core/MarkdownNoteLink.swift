import Foundation
import MudsnoteSharedCore

enum MarkdownNoteLink {
    private static let linkExpression = try! NSRegularExpression(
        pattern: #"(?<!!)\[[^\]\n]+\]\(([^)\n]+)\)"#
    )

    /// Explicit note links only; examples in code and front matter are not backlinks.
    static func destinations(in markdown: String, from sourcePath: String) -> Set<String> {
        var result = Set<String>()
        var fence: (Character, Int)?
        var inFrontMatter = false
        for (index, rawLine) in markdown.components(separatedBy: .newlines).enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if index == 0 && trimmed == "---" { inFrontMatter = true; continue }
            if inFrontMatter {
                if trimmed == "---" || trimmed == "..." { inFrontMatter = false }
                continue
            }
            if let marker = trimmed.first, marker == "`" || marker == "~" {
                let count = trimmed.prefix(while: { $0 == marker }).count
                if count >= 3 {
                    if let active = fence {
                        if marker == active.0 && count >= active.1 && trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty { fence = nil }
                    } else { fence = (marker, count) }
                    continue
                }
            }
            guard fence == nil, !rawLine.hasPrefix("    "), !rawLine.hasPrefix("\t") else { continue }
            // Remove matched inline code spans while preserving the rest of the line.
            let line = rawLine.utf8.contains(96)
                ? inlineCodeExpression.stringByReplacingMatches(
                    in: rawLine,
                    range: NSRange(location: 0, length: (rawLine as NSString).length),
                    withTemplate: ""
                )
                : rawLine
            let ns = line as NSString
            for match in linkExpression.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                var precedingSlashes = 0
                var cursor = match.range.location
                while cursor > 0 && ns.character(at: cursor - 1) == 92 { precedingSlashes += 1; cursor -= 1 }
                guard precedingSlashes % 2 == 0 else { continue }
                var destination = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
                if destination.hasPrefix("<"), let end = destination.firstIndex(of: ">") {
                    destination = String(destination[destination.index(after: destination.startIndex)..<end])
                } else if let titleRange = titleAttributeExpression.firstMatch(
                    in: destination,
                    range: NSRange(location: 0, length: (destination as NSString).length)
                ) {
                    destination = (destination as NSString).substring(to: titleRange.range.location)
                }
                if let path = resolvedRelativePath(for: destination, from: sourcePath) { result.insert(path) }
            }
        }
        return result
    }

    static func relativeDestination(
        from sourceRelativePath: String,
        to targetRelativePath: String
    ) -> String? {
        guard let source = validatedLibraryPath(sourceRelativePath),
              let target = validatedLibraryPath(targetRelativePath),
              source != target else { return nil }
        let sourceFolder = Array(source.dropLast())
        var commonCount = 0
        while commonCount < sourceFolder.count,
              commonCount < target.count,
              sourceFolder[commonCount] == target[commonCount] {
            commonCount += 1
        }
        let parents = Array(repeating: "..", count: sourceFolder.count - commonCount)
        let remainder = Array(target.dropFirst(commonCount))
        let destination = (parents + remainder)
            .map(encodePathSegment)
            .joined(separator: "/")
        return destination.hasPrefix("../") ? destination : "./\(destination)"
    }

    static func resolvedRelativePath(
        for destination: String,
        from sourceRelativePath: String
    ) -> String? {
        guard let source = validatedLibraryPath(sourceRelativePath) else { return nil }
        var rawDestination = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawDestination.isEmpty,
              !rawDestination.hasPrefix("/"),
              urlSchemeExpression.firstMatch(
                in: rawDestination,
                range: NSRange(location: 0, length: (rawDestination as NSString).length)
              ) == nil else { return nil }
        if let suffixStart = rawDestination.firstIndex(where: { $0 == "#" || $0 == "?" }) {
            rawDestination = String(rawDestination[..<suffixStart])
        }
        guard let decoded = rawDestination.removingPercentEncoding,
              !decoded.isEmpty else { return nil }

        var components = Array(source.dropLast())
        for component in decoded.split(separator: "/", omittingEmptySubsequences: false) {
            switch component {
            case "", ".":
                continue
            case "..":
                guard !components.isEmpty else { return nil }
                components.removeLast()
            default:
                guard component != "~" else { return nil }
                components.append(String(component))
            }
        }
        guard let last = components.last,
              MarkdownConflictContract.isMarkdownFilename(last) else { return nil }
        return components.joined(separator: "/")
    }

    static func rewritingLinks(
        in markdown: String,
        sourceBefore: String,
        sourceAfter: String,
        movedTargetBefore: String,
        movedTargetAfter: String
    ) -> String {
        rewritingLinks(
            in: markdown,
            sourceBefore: sourceBefore,
            sourceAfter: sourceAfter,
            movedPaths: [movedTargetBefore: movedTargetAfter]
        )
    }

    private static let linkOrAttachmentExpression = try! NSRegularExpression(
        pattern: #"!?\[[^\]\n]*\]\(([^)\n]+)\)"#
    )
    private static let inlineCodeExpression = try! NSRegularExpression(
        pattern: #"(`+)(?!`).*?(?<!`)\1(?!`)"#
    )
    private static let urlSchemeExpression = try! NSRegularExpression(
        pattern: #"^[A-Za-z][A-Za-z0-9+.-]*:"#
    )
    private static let titleAttributeExpression = try! NSRegularExpression(
        pattern: #"\s+["']"#
    )

    static func rewritingLinks(
        in markdown: String,
        sourceBefore: String,
        sourceAfter: String,
        movedPaths: [String: String]
    ) -> String {
        let source = markdown as NSString
        guard source.length > 0 else { return markdown }

        var replacements: [(range: NSRange, value: String)] = []
        var fence: (Character, Int)?
        var inFrontMatter = false
        var lineIndex = 0
        var offset = 0

        while offset < source.length {
            let lineRange = source.lineRange(for: NSRange(location: offset, length: 0))
            var contentEnd = NSMaxRange(lineRange)
            while contentEnd > lineRange.location {
                let codeUnit = source.character(at: contentEnd - 1)
                if codeUnit == 10 || codeUnit == 13 {
                    contentEnd -= 1
                } else {
                    break
                }
            }
            let contentRange = NSRange(location: lineRange.location, length: contentEnd - lineRange.location)
            let rawLine = source.substring(with: contentRange)
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            offset = NSMaxRange(lineRange)
            let currentLineIndex = lineIndex
            lineIndex += 1

            if currentLineIndex == 0 && trimmed == "---" {
                inFrontMatter = true
                continue
            }
            if inFrontMatter {
                if trimmed == "---" || trimmed == "..." { inFrontMatter = false }
                continue
            }
            if let marker = trimmed.first, marker == "`" || marker == "~" {
                let count = trimmed.prefix(while: { $0 == marker }).count
                if count >= 3 {
                    if let active = fence {
                        if marker == active.0
                            && count >= active.1
                            && trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty {
                            fence = nil
                        }
                    } else {
                        fence = (marker, count)
                    }
                    continue
                }
            }
            guard fence == nil, !rawLine.hasPrefix("    "), !rawLine.hasPrefix("\t") else {
                continue
            }

            let lineNS = rawLine as NSString
            let fullLineRange = NSRange(location: 0, length: lineNS.length)
            let codeRanges = inlineCodeExpression
                .matches(in: rawLine, range: fullLineRange)
                .map(\.range)

            for match in linkOrAttachmentExpression.matches(in: rawLine, range: fullLineRange) {
                if codeRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
                    continue
                }
                var precedingSlashes = 0
                var cursor = match.range.location
                while cursor > 0 && lineNS.character(at: cursor - 1) == 92 {
                    precedingSlashes += 1
                    cursor -= 1
                }
                guard precedingSlashes % 2 == 0 else { continue }

                let isImage = lineNS.character(at: match.range.location) == 33
                let localDestinationRange = match.range(at: 1)
                let rawDestination = lineNS.substring(with: localDestinationRange)
                let (destinationPath, destinationSubrange, wasAngleBracketed) = extractDestinationPath(
                    from: rawDestination
                )
                guard !destinationPath.isEmpty else { continue }

                if !isImage,
                   let resolved = resolvedRelativePath(
                       for: destinationPath,
                       from: sourceBefore
                   ) {
                    let targetAfter: String
                    if let movedTarget = movedPaths[resolved] {
                        targetAfter = movedTarget
                    } else if sourceBefore != sourceAfter {
                        targetAfter = resolved
                    } else {
                        continue
                    }
                    guard let replacement = relativeDestination(
                        from: sourceAfter,
                        to: targetAfter
                    ) else { continue }
                    let suffix = destinationPath.firstIndex(where: { $0 == "#" || $0 == "?" })
                        .map { String(destinationPath[$0...]) } ?? ""
                    let formatted = wasAngleBracketed ? "<\(replacement + suffix)>" : (replacement + suffix)
                    let globalRange = NSRange(
                        location: contentRange.location + localDestinationRange.location + destinationSubrange.location,
                        length: destinationSubrange.length
                    )
                    if lineNS.substring(with: NSRange(
                        location: localDestinationRange.location + destinationSubrange.location,
                        length: destinationSubrange.length
                    )) != formatted {
                        replacements.append((range: globalRange, value: formatted))
                    }
                    continue
                }

                guard sourceBefore != sourceAfter else { continue }
                let suffix = destinationPath.firstIndex(where: { $0 == "#" || $0 == "?" })
                    .map { String(destinationPath[$0...]) } ?? ""
                let baseDestination = suffix.isEmpty
                    ? destinationPath
                    : String(destinationPath.dropLast(suffix.count))
                guard let normalizedAttachment = MarkdownAttachmentContract.normalizeVaultRelativePath(
                    from: baseDestination,
                    noteRelativeToRoot: sourceBefore
                ), normalizedAttachment.hasPrefix("Attachments/") else { continue }
                let replacement = MarkdownAttachmentContract.relativeMarkdownDestination(
                    attachmentRelativeToRoot: normalizedAttachment,
                    noteRelativeToRoot: sourceAfter
                )
                let formatted = wasAngleBracketed ? "<\(replacement + suffix)>" : (replacement + suffix)
                let originalSlice = lineNS.substring(with: NSRange(
                    location: localDestinationRange.location + destinationSubrange.location,
                    length: destinationSubrange.length
                ))
                guard originalSlice != formatted else { continue }
                let globalRange = NSRange(
                    location: contentRange.location + localDestinationRange.location + destinationSubrange.location,
                    length: destinationSubrange.length
                )
                replacements.append((range: globalRange, value: formatted))
            }
        }

        guard !replacements.isEmpty else { return markdown }
        var rewritten = source
        for item in replacements.reversed() {
            rewritten = rewritten.replacingCharacters(in: item.range, with: item.value) as NSString
        }
        return rewritten as String
    }

    private static func extractDestinationPath(
        from rawDestination: String
    ) -> (path: String, range: NSRange, wasAngleBracketed: Bool) {
        let ns = rawDestination as NSString
        var start = 0
        var end = ns.length
        while start < end,
              let scalar = UnicodeScalar(ns.character(at: start)),
              CharacterSet.whitespaces.contains(scalar) {
            start += 1
        }
        while end > start,
              let scalar = UnicodeScalar(ns.character(at: end - 1)),
              CharacterSet.whitespaces.contains(scalar) {
            end -= 1
        }
        guard start < end else {
            return ("", NSRange(location: 0, length: 0), false)
        }
        let trimmedRange = NSRange(location: start, length: end - start)
        let trimmed = ns.substring(with: trimmedRange)
        if trimmed.hasPrefix("<") {
            let trimmedNS = trimmed as NSString
            let closing = trimmedNS.range(of: ">")
            if closing.location != NSNotFound {
                let inner = trimmedNS.substring(with: NSRange(location: 1, length: closing.location - 1))
                let tokenRange = NSRange(location: start, length: closing.location + 1)
                return (inner, tokenRange, true)
            }
        }
        if let titleMatch = titleAttributeExpression.firstMatch(
            in: trimmed,
            range: NSRange(location: 0, length: (trimmed as NSString).length)
        ) {
            let path = (trimmed as NSString).substring(to: titleMatch.range.location)
            return (path, NSRange(location: start, length: titleMatch.range.location), false)
        }
        return (trimmed, trimmedRange, false)
    }

    private static func validatedLibraryPath(_ value: String) -> [String]? {
        guard !value.hasPrefix("/") else { return nil }
        let components = value.split(separator: "/").map(String.init)
        guard !components.isEmpty,
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              let last = components.last,
              MarkdownConflictContract.isMarkdownFilename(last) else { return nil }
        return components
    }

    private static func encodePathSegment(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
