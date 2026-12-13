import Foundation

struct RecentMarkdownFile: Identifiable, Equatable {
    var id: String
    var relativePath: String
    var title: String
    var modifiedAt: Date
    var createdAt: Date = .distantPast
    var preview = ""
    var galleryImagePath: String?
    var galleryChecklistItems: [MarkdownGalleryChecklistItem] = []
    var hasAttachments = false
    var hasChecklist = false
    var hasUncheckedChecklist = false
    var isPinned = false
    var tags: [String] = []
    var isContentLoaded = true
}

struct MarkdownGalleryChecklistItem: Codable, Equatable {
    var text: String
    var isChecked: Bool
}

struct MarkdownListMetadata: Equatable {
    var title: String
    var preview: String
    var galleryImagePath: String?
    var galleryChecklistItems: [MarkdownGalleryChecklistItem]
    var hasAttachments: Bool
    var hasChecklist: Bool
    var hasUncheckedChecklist: Bool
    var tags: [String] = []
    var attachmentPaths: [String] = []

    private static let previewPrefixRegex = try! NSRegularExpression(
        pattern: #"^(?:[-*+]\s+\[[ xX]\]\s*|[-*+]\s+|>\s*|\d+[.)]\s+)"#
    )
    private static let previewTagRegex = try! NSRegularExpression(
        pattern: #"</?(?:u|mark)>"#
    )
    private static let previewMarkerRegex = try! NSRegularExpression(
        pattern: #"[*_`~]"#
    )
    private static let inlineFormattingRegex = try! NSRegularExpression(
        pattern: #"</?(?:u|mark)>|[*_`~]"#
    )
    private static let checklistRegex = try! NSRegularExpression(
        pattern: #"^\s*[-*+]\s+\[[ xX]\]\s+"#
    )

    private static func replacing(_ regex: NSRegularExpression, in text: String, with template: String = "") -> String {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    static func extract(from markdown: String, fallbackTitle: String) -> MarkdownListMetadata {
        let lines = visibleMarkdownLines(from: markdown)
        let headingTitle = lines.enumerated().lazy.compactMap { index, line -> (Int, String)? in
            let value = line.trimmingCharacters(in: .whitespaces)
            guard value.hasPrefix("# ") else { return nil }
            let heading = String(value.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            return heading.isEmpty ? nil : (index, heading)
        }.first
        let titleMatch = headingTitle
        let title = titleMatch?.1 ?? fallbackTitle

        var previewParts: [String] = []
        var previewCharacterCount = 0
        for (index, line) in lines.enumerated() {
            if index == titleMatch?.0 { continue }
            var value = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty,
                  !value.hasPrefix("#"),
                  !value.hasPrefix("<!--"),
                  !value.hasPrefix("!["),
                  !(value.hasPrefix("[") && value.contains("](Attachments/")),
                  !value.hasPrefix("---") else { continue }
            value = replacing(previewPrefixRegex, in: value)
            if value.utf8.contains(60) { // '<'
                value = replacing(previewTagRegex, in: value)
            }
            value = replacing(previewMarkerRegex, in: value)
            guard !value.isEmpty, !value.hasPrefix("#") else { continue }
            if !previewParts.isEmpty { previewCharacterCount += 1 }
            previewParts.append(value)
            previewCharacterCount += value.count
            if previewCharacterCount >= 280 { break }
        }
        let joinedPreview = previewParts.joined(separator: "\n")
        let preview = String(joinedPreview.prefix(280))
        let attachmentPaths = MarkdownAttachmentSearch.relativePaths(in: markdown)
        let galleryImagePath = attachmentPaths.first {
            LibraryAttachment.Kind(fileExtension: ($0 as NSString).pathExtension) == .image
        }
        var galleryChecklistItems: [MarkdownGalleryChecklistItem] = []
        galleryChecklistItems.reserveCapacity(4)
        var hasChecklist = false
        var hasUncheckedChecklist = false
        for line in lines {
            if let item = galleryChecklistItem(from: line) {
                hasChecklist = true
                if !item.isChecked { hasUncheckedChecklist = true }
                if galleryChecklistItems.count < 4 {
                    galleryChecklistItems.append(item)
                }
            } else if !hasChecklist || !hasUncheckedChecklist {
                let nsLine = line as NSString
                if let match = checklistRegex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) {
                    hasChecklist = true
                    if !hasUncheckedChecklist, nsLine.substring(with: match.range).contains("[ ]") {
                        hasUncheckedChecklist = true
                    }
                }
            }
        }
        return MarkdownListMetadata(
            title: title,
            preview: preview,
            galleryImagePath: galleryImagePath,
            galleryChecklistItems: galleryChecklistItems,
            hasAttachments: !attachmentPaths.isEmpty || markdown.contains("!["),
            hasChecklist: hasChecklist,
            hasUncheckedChecklist: hasUncheckedChecklist,
            tags: MarkdownTagSyntax.tags(in: markdown),
            attachmentPaths: attachmentPaths
        )
    }

    private static func galleryChecklistItem(from line: String) -> MarkdownGalleryChecklistItem? {
        let value = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let markers: [(String, Bool)] = [
            ("- [ ] ", false), ("* [ ] ", false), ("+ [ ] ", false),
            ("- [x] ", true), ("* [x] ", true), ("+ [x] ", true),
            ("- [X] ", true), ("* [X] ", true), ("+ [X] ", true),
        ]
        guard let marker = markers.first(where: { value.hasPrefix($0.0) }) else { return nil }
        var text = value.dropFirst(marker.0.count).trimmingCharacters(in: .whitespaces)
        text = replacing(inlineFormattingRegex, in: text)
        guard !text.isEmpty else { return nil }
        return MarkdownGalleryChecklistItem(text: text, isChecked: marker.1)
    }

    private static func visibleMarkdownLines(from markdown: String) -> [String] {
        var sourceLines = markdown
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        if sourceLines.first?.trimmingCharacters(in: .whitespacesAndNewlines) == "---",
           let closingIndex = sourceLines.indices.dropFirst().first(where: {
               let marker = sourceLines[$0]
                   .trimmingCharacters(in: .whitespacesAndNewlines)
               return marker == "---" || marker == "..."
           }) {
            sourceLines.removeFirst(closingIndex + 1)
        }
        var visible: [String] = []
        var activeFence: Character?
        for line in sourceLines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let marker = trimmed.first,
               (marker == "`" || marker == "~"),
               trimmed.prefix(3).allSatisfy({ $0 == marker }) {
                if activeFence == nil {
                    activeFence = marker
                } else if activeFence == marker {
                    activeFence = nil
                }
                continue
            }
            if activeFence == nil {
                visible.append(line)
            }
        }
        return visible
    }
}

enum MarkdownChecklistToggle {
    private static let markers: [(token: String, replacement: String)] = [
        ("- [ ] ", "- [x] "),
        ("* [ ] ", "* [x] "),
        ("+ [ ] ", "+ [x] "),
        ("- [x] ", "- [ ] "),
        ("* [x] ", "* [ ] "),
        ("+ [x] ", "+ [ ] "),
        ("- [X] ", "- [ ] "),
        ("* [X] ", "* [ ] "),
        ("+ [X] ", "+ [ ] "),
    ]

    private static let inlineFormattingRegex = try! NSRegularExpression(
        pattern: #"</?(?:u|mark)>|[*_`~]"#
    )

    static func toggling(itemAt targetIndex: Int, in markdown: String) -> String? {
        guard targetIndex >= 0 else { return nil }
        var lines = markdown
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var startIndex = 0
        if lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) == "---",
           let closingIndex = lines.indices.dropFirst().first(where: {
               let marker = lines[$0].trimmingCharacters(in: .whitespacesAndNewlines)
               return marker == "---" || marker == "..."
           }) {
            startIndex = closingIndex + 1
        }

        var activeFence: Character?
        var seenChecklistIndex = 0

        for lineIndex in startIndex..<lines.count {
            let line = lines[lineIndex]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let marker = trimmed.first,
               (marker == "`" || marker == "~"),
               trimmed.prefix(3).allSatisfy({ $0 == marker }) {
                if activeFence == nil {
                    activeFence = marker
                } else if activeFence == marker {
                    activeFence = nil
                }
                continue
            }
            guard activeFence == nil else { continue }

            guard let match = markers.first(where: { trimmed.hasPrefix($0.token) }) else {
                continue
            }
            let rawText = trimmed.dropFirst(match.token.count).trimmingCharacters(in: .whitespaces)
            let nsRaw = rawText as NSString
            let stripped = inlineFormattingRegex.stringByReplacingMatches(
                in: rawText,
                range: NSRange(location: 0, length: nsRaw.length),
                withTemplate: ""
            ).trimmingCharacters(in: .whitespaces)
            guard !stripped.isEmpty else { continue }

            if seenChecklistIndex == targetIndex {
                if let range = line.range(of: match.token) {
                    lines[lineIndex].replaceSubrange(range, with: match.replacement)
                    return lines.joined(separator: "\n")
                }
                return nil
            }
            seenChecklistIndex += 1
        }
        return nil
    }
}

enum DailyReviewSelector {
    struct Pick: Equatable {
        var file: RecentMarkdownFile
        var daysAgo: Int
        var isOnThisDay: Bool
    }

    static func pick(
        from files: [RecentMarkdownFile],
        now: Date = Date(),
        calendar: Calendar = .autoupdatingCurrent,
        shuffleOffset: Int = 0
    ) -> Pick? {
        let startOfToday = calendar.startOfDay(for: now)
        let nowComponents = calendar.dateComponents([.year, .month, .day], from: startOfToday)

        let pastFiles = files
            .filter { file in
                let refDate = reviewDate(for: file)
                return refDate < startOfToday
            }
            .sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
        guard !pastFiles.isEmpty else { return nil }

        let onThisDay = pastFiles.filter { file in
            let comp = calendar.dateComponents([.year, .month, .day], from: reviewDate(for: file))
            return comp.month == nowComponents.month
                && comp.day == nowComponents.day
                && comp.year != nowComponents.year
        }
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: startOfToday) ?? startOfToday
        let olderThanWeek = pastFiles.filter { reviewDate(for: $0) < sevenDaysAgo }

        let pool: [RecentMarkdownFile]
        let isOnThisDayPool: Bool
        if !onThisDay.isEmpty, shuffleOffset == 0 {
            pool = onThisDay
            isOnThisDayPool = true
        } else if !olderThanWeek.isEmpty {
            pool = olderThanWeek
            isOnThisDayPool = false
        } else {
            pool = pastFiles
            isOnThisDayPool = false
        }

        let daySeed = (nowComponents.year ?? 2026) * 372
            + (nowComponents.month ?? 1) * 31
            + (nowComponents.day ?? 1)
        let index = abs(daySeed &+ shuffleOffset) % pool.count
        let chosen = pool[index]
        let chosenDay = calendar.startOfDay(for: reviewDate(for: chosen))
        let daysAgo = max(1, calendar.dateComponents([.day], from: chosenDay, to: startOfToday).day ?? 1)
        let chosenComp = calendar.dateComponents([.year, .month, .day], from: chosenDay)
        let isOnThisDay = isOnThisDayPool
            || (chosenComp.month == nowComponents.month
                && chosenComp.day == nowComponents.day
                && chosenComp.year != nowComponents.year)
        return Pick(file: chosen, daysAgo: daysAgo, isOnThisDay: isOnThisDay)
    }

    static func randomFile(
        from files: [RecentMarkdownFile],
        excluding excludedPath: String? = nil
    ) -> RecentMarkdownFile? {
        guard !files.isEmpty else { return nil }
        let filtered = files.filter { $0.relativePath != excludedPath }
        return (filtered.isEmpty ? files : filtered).randomElement()
    }

    private static func reviewDate(for file: RecentMarkdownFile) -> Date {
        file.createdAt != .distantPast ? file.createdAt : file.modifiedAt
    }
}

struct MarkdownLibrarySnapshot: Equatable {
    var inboxItems: [MemoBlock]
    var allFiles: [RecentMarkdownFile]
    var recentFiles: [RecentMarkdownFile]
    var hasMoreFiles: Bool = false
    var folders: [LibraryFolderNode]
    var trashedFiles: [TrashedMarkdownFile]
    var attachments: [LibraryAttachment]
    var smartFolders: [SmartFolderDefinition]
    var summary: LibrarySummary
    var conflictWarnings: [String]
}
