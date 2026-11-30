import AppKit
import Foundation
import MudsnoteCore

extension EditorWindowController {

    // MARK: - Tag state

    func refreshTrackedTags() {
        editorTextView.setMetadataTags(activeTags) { [weak self] tag in
            self?.removeMetadataTag(tag)
        }
    }

    func mergedDocumentTags(from markdown: String) -> [String] {
        activeTags
    }

    // MARK: - Inline suggestion visibility

    var isSuggestionVisible: Bool {
        !suggestionController.view.isHidden
    }

    func dismissInlineSuggestions() {
        inlineSuggestionContext = nil
        suggestionController.view.isHidden = true
        slashCommandInputSourceSession.end()
    }

    // MARK: - Tag token matching

    private static let inlineTagTokenRegex = try! NSRegularExpression(pattern: #"(?:^|\s)(#([^\s#]*))$"#)
    private static let inlineMentionTokenRegex = try! NSRegularExpression(pattern: #"(?:^|\s)(@([^@\n]*))$"#)
    private static let inlineSlashTokenRegex = try! NSRegularExpression(pattern: #"(?:^|\s)(/([^\s/]*))$"#)

    private func inlineLinePrefixContext() -> (paragraphLocation: Int, linePrefix: String)? {
        let selection = editorTextView.selectedRange()
        guard selection.length == 0 else { return nil }

        let string = (editorTextView.textStorage?.mutableString as NSString?) ?? (editorTextView.string as NSString)
        let caret = min(selection.location, string.length)
        let paragraphRange = string.paragraphRange(for: NSRange(location: caret, length: 0))
        let prefixLength = max(caret - paragraphRange.location, 0)
        guard prefixLength > 0 else { return nil }
        let linePrefix = string.substring(with: NSRange(location: paragraphRange.location, length: prefixLength))
        return (paragraphRange.location, linePrefix)
    }

    private func matchInlineToken(
        regex: NSRegularExpression,
        markerByte: UInt8,
        in linePrefix: String,
        paragraphLocation: Int
    ) -> (query: String, replacementRange: NSRange)? {
        guard linePrefix.utf8.contains(markerByte) else { return nil }
        let nsPrefix = linePrefix as NSString
        let fullRange = NSRange(location: 0, length: nsPrefix.length)
        guard let match = regex.firstMatch(in: linePrefix, range: fullRange),
              match.numberOfRanges >= 3 else {
            return nil
        }
        let tokenRange = match.range(at: 1)
        let queryRange = match.range(at: 2)
        guard tokenRange.location != NSNotFound, queryRange.location != NSNotFound else { return nil }
        let query = nsPrefix.substring(with: queryRange)
        return (
            query,
            NSRange(location: paragraphLocation + tokenRange.location, length: tokenRange.length)
        )
    }

    func currentTagToken() -> (query: String, replacementRange: NSRange)? {
        guard let context = inlineLinePrefixContext() else { return nil }
        return matchInlineToken(
            regex: Self.inlineTagTokenRegex,
            markerByte: 35, // '#'
            in: context.linePrefix,
            paragraphLocation: context.paragraphLocation
        )
    }

    func currentNoteMentionToken() -> (query: String, replacementRange: NSRange)? {
        guard let context = inlineLinePrefixContext() else { return nil }
        return matchInlineToken(
            regex: Self.inlineMentionTokenRegex,
            markerByte: 64, // '@'
            in: context.linePrefix,
            paragraphLocation: context.paragraphLocation
        )
    }

    func rankedMatchingTags(for query: String) -> [String] {
        let known = (knownTagsForSuggestions ?? [])
            .filter { candidate in
                !activeTags.contains { $0.caseInsensitiveCompare(candidate) == .orderedSame }
            }

        guard !query.isEmpty else { return known }

        let loweredQuery = query.lowercased()
        let ranked = known
            .compactMap { tag -> (tag: String, score: Int)? in
                let loweredTag = tag.lowercased()
                if loweredTag == loweredQuery { return (tag, 1000) }
                if loweredTag.hasPrefix(loweredQuery) { return (tag, 850 - max(loweredTag.count - loweredQuery.count, 0)) }
                if let range = loweredTag.range(of: loweredQuery) {
                    let offset = loweredTag.distance(from: loweredTag.startIndex, to: range.lowerBound)
                    return (tag, 650 - offset)
                }
                if isSubsequence(loweredQuery, of: loweredTag) { return (tag, 420 - max(loweredTag.count - loweredQuery.count, 0)) }
                if let distance = levenshteinDistance(between: loweredQuery, and: loweredTag), distance <= 2 { return (tag, 240 - (distance * 40)) }
                return nil
            }
            .sorted { lhs, rhs in
                if lhs.score == rhs.score { return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending }
                return lhs.score > rhs.score
            }
            .map(\.tag)
        let normalizedQuery = query.trimmingCharacters(in: CharacterSet(
            charactersIn: "# \t\r\n"
        ))
        guard !normalizedQuery.isEmpty,
              !known.contains(where: {
                  $0.localizedCaseInsensitiveCompare(normalizedQuery) == .orderedSame
              }),
              !activeTags.contains(where: {
                  $0.localizedCaseInsensitiveCompare(normalizedQuery) == .orderedSame
              })
        else { return ranked }
        return [normalizedQuery] + ranked
    }

    // MARK: - Inline suggestion lifecycle

    func updateInlineSuggestions() {
        guard editorTextView.window != nil else { return }
        if editorTextView.hasMarkedText() {
            dismissInlineSuggestions()
            return
        }
        guard let lineContext = inlineLinePrefixContext() else {
            dismissInlineSuggestions()
            return
        }
        let tagToken = matchInlineToken(
            regex: Self.inlineTagTokenRegex,
            markerByte: 35,
            in: lineContext.linePrefix,
            paragraphLocation: lineContext.paragraphLocation
        )
        if tagToken != nil, knownTagsForSuggestions == nil {
            scheduleKnownTagsSuggestionLoad()
        }
        let noteToken = tagToken == nil ? matchInlineToken(
            regex: Self.inlineMentionTokenRegex,
            markerByte: 64,
            in: lineContext.linePrefix,
            paragraphLocation: lineContext.paragraphLocation
        ) : nil
        if let noteToken,
           noteSuggestionQuery != noteToken.query {
            scheduleNoteSuggestionLoad(for: noteToken.query)
        }
        guard let context = currentInlineSuggestionContext(
            lineContext: lineContext,
            tagToken: tagToken,
            noteToken: noteToken
        ) else {
            dismissInlineSuggestions()
            return
        }

        inlineSuggestionContext = context
        let items: [SuggestionItem]
        switch context {
        case .tags(_, _, let tags):
            items = tags.isEmpty
                ? [
                    SuggestionItem(
                        title: "输入标签名称",
                        subtitle: "继续输入，空格或回车确认",
                        symbolName: "number",
                        isSelectable: false
                    )
                ]
                : tags.map { tag in
                    let exists = knownTagsForSuggestions?.contains(where: {
                        $0.localizedCaseInsensitiveCompare(tag) == .orderedSame
                    }) == true
                    return SuggestionItem(
                        title: "#\(tag)",
                        subtitle: exists ? "标签" : "新建标签",
                        symbolName: "number"
                    )
                }
        case .notes(_, _, let notes):
            items = notes.isEmpty
                ? [
                    SuggestionItem(
                        title: "输入笔记标题",
                        subtitle: "相关笔记会随输入更新",
                        symbolName: "note.text",
                        isSelectable: false
                    )
                ]
                : notes.map {
                    SuggestionItem(
                        title: $0.title,
                        subtitle: $0.url.deletingLastPathComponent().lastPathComponent,
                        symbolName: "note.text"
                    )
                }
        case .slash(_, _, let commands):
            items = commands.isEmpty
                ? [
                    SuggestionItem(
                        title: "无匹配命令",
                        subtitle: nil,
                        symbolName: nil,
                        isSelectable: false
                    )
                ]
                : commands.map { SuggestionItem(title: $0.title, subtitle: nil, symbolName: nil) }
        }

        guard !items.isEmpty else {
            dismissInlineSuggestions()
            return
        }

        suggestionController.updateItems(items)
        positionSuggestionView(for: context)
        if case .slash = context {
            scheduleSlashCommandInputSourceSwitch()
        } else {
            slashCommandInputSourceSession.end()
        }
    }

    private func scheduleSlashCommandInputSourceSwitch() {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  isSuggestionVisible,
                  let context = inlineSuggestionContext,
                  case .slash = context else { return }
            slashCommandInputSourceSession.beginIfAllowed(
                hasMarkedText: editorTextView.hasMarkedText(),
                editorIsFirstResponder: window?.firstResponder === editorTextView
            )
        }
    }

    func currentInlineSuggestionContext() -> InlineSuggestionContext? {
        guard let lineContext = inlineLinePrefixContext() else { return nil }
        let tagToken = matchInlineToken(
            regex: Self.inlineTagTokenRegex,
            markerByte: 35,
            in: lineContext.linePrefix,
            paragraphLocation: lineContext.paragraphLocation
        )
        let noteToken = tagToken == nil ? matchInlineToken(
            regex: Self.inlineMentionTokenRegex,
            markerByte: 64,
            in: lineContext.linePrefix,
            paragraphLocation: lineContext.paragraphLocation
        ) : nil
        return currentInlineSuggestionContext(
            lineContext: lineContext,
            tagToken: tagToken,
            noteToken: noteToken
        )
    }

    private func currentInlineSuggestionContext(
        lineContext: (paragraphLocation: Int, linePrefix: String),
        tagToken: (query: String, replacementRange: NSRange)?,
        noteToken: (query: String, replacementRange: NSRange)?
    ) -> InlineSuggestionContext? {
        if let tagToken {
            let items = rankedMatchingTags(for: tagToken.query)
            return .tags(
                query: tagToken.query,
                replacementRange: tagToken.replacementRange,
                items: items
            )
        }

        if let noteToken,
           noteSuggestionQuery == noteToken.query {
            return .notes(
                query: noteToken.query,
                replacementRange: noteToken.replacementRange,
                items: noteSuggestions
            )
        }

        if let slashToken = matchInlineToken(
            regex: Self.inlineSlashTokenRegex,
            markerByte: 47, // '/'
            in: lineContext.linePrefix,
            paragraphLocation: lineContext.paragraphLocation
        ) {
            let query = slashToken.query.lowercased()
            let commands = SlashCommand.matching(query, includesAI: true)
            return .slash(query: query, replacementRange: slashToken.replacementRange, items: commands)
        }

        return nil
    }

    func acceptInlineSuggestion(at index: Int) {
        guard let context = inlineSuggestionContext else { return }

        switch context {
        case .tags(_, let replacementRange, let items):
            guard items.indices.contains(index) else { return }
            applyTag(items[index], replacementRange: replacementRange)
        case .notes(_, let replacementRange, let items):
            guard items.indices.contains(index) else { return }
            applyNoteMention(items[index], replacementRange: replacementRange)
        case .slash(_, let replacementRange, let items):
            guard items.indices.contains(index) else { return }
            applySlashCommand(items[index], replacementRange: replacementRange)
        }
        dismissInlineSuggestions()
    }

    func positionSuggestionView(for context: InlineSuggestionContext) {
        guard let host = window?.contentView else { return }

        let anchorRect = editorTextView.convert(caretRectInWindow(for: editorTextView), to: host)
        let size = suggestionController.preferredContentSize
        let suggestionView = suggestionController.view
        if suggestionView.superview !== host {
            host.addSubview(suggestionView, positioned: .above, relativeTo: nil)
        }
        var origin = NSPoint(x: anchorRect.maxX + 4, y: anchorRect.maxY - size.height + 14)

        switch context {
        case .tags, .notes:
            origin.x = anchorRect.maxX + 4
            origin.y = anchorRect.maxY - size.height + 12
        case .slash(_, let replacementRange, _):
            let tokenStartRect = editorTextView.convert(
                caretRectInWindow(for: editorTextView, at: replacementRange.location),
                to: host
            )
            origin.x = tokenStartRect.minX
            origin.y = anchorRect.minY - size.height - 6
        }

        origin.x = min(max(origin.x, 4), max(host.bounds.width - size.width - 4, 4))
        origin.y = min(max(origin.y, 4), max(host.bounds.height - size.height - 4, 4))

        suggestionView.frame = NSRect(origin: origin, size: size)
        suggestionView.isHidden = false
    }

    private func scheduleKnownTagsSuggestionLoad() {
        guard tagSuggestionTask == nil else { return }

        let noteStore = self.noteStore
        tagSuggestionTask = Task { [weak self] in
            let tags = await Task.detached(priority: .utility) {
                noteStore.knownTags()
            }.value

            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.knownTagsForSuggestions = tags
            self.tagSuggestionTask = nil
            self.updateInlineSuggestions()
        }
    }

    private func scheduleNoteSuggestionLoad(for query: String) {
        noteSuggestionTask?.cancel()
        noteSuggestionQuery = query
        noteSuggestions = []
        let noteStore = self.noteStore
        let sourceURL = fileURL
            ?? activeFloatingNoteURL
            ?? selectedDirectoryURL.appendingPathComponent("Untitled.md")
        noteSuggestionTask = Task { [weak self] in
            let suggestions = await Task.detached(priority: .userInitiated) {
                noteStore.noteMentionSuggestions(
                    query: query,
                    sourceURL: sourceURL
                )
            }.value
            guard !Task.isCancelled, let self, noteSuggestionQuery == query else { return }
            noteSuggestions = suggestions
            noteSuggestionTask = nil
            updateInlineSuggestions()
        }
    }

    // MARK: - Tag / slash application

    func applyTag(_ tag: String, replacementRange: NSRange) {
        let normalized = tag.trimmingCharacters(in: CharacterSet(
            charactersIn: "# \t\r\n"
        ))
        guard !normalized.isEmpty else { return }
        replaceText(in: replacementRange, with: "")
        activeTags = MarkdownEditorDocument.normalizedTags(activeTags + [normalized])
        refreshChrome()
        userDidEdit()
    }

    private func removeMetadataTag(_ tag: String) {
        activeTags.removeAll {
            $0.localizedCaseInsensitiveCompare(tag) == .orderedSame
        }
        refreshChrome()
        userDidEdit()
    }

    func applyNoteMention(_ note: NoteLinkItem, replacementRange: NSRange) {
        let sourceURL = fileURL
            ?? activeFloatingNoteURL
            ?? selectedDirectoryURL.appendingPathComponent("Untitled.md")
        let link = noteStore.markdownNoteLink(
            from: sourceURL,
            to: note.url,
            title: note.title
        )
        replaceText(in: replacementRange, with: link)
        refreshChrome()
        userDidEdit()
    }

    func applySlashCommand(_ command: SlashCommand, replacementRange: NSRange) {
        replaceText(in: replacementRange, with: "")
        switch command {
        case .heading1: toggleParagraphKind(.heading(level: 1))
        case .heading2: toggleParagraphKind(.heading(level: 2))
        case .heading3: toggleParagraphKind(.heading(level: 3))
        case .checklist: toggleParagraphKind(.checklist(checked: false))
        case .bulletList: toggleParagraphKind(.bullet)
        case .orderedList: toggleParagraphKind(.ordered(index: 1))
        case .divider:
            insertTextAtSelection("---")
            userDidEdit()
        case .gridTable:
            let tableMarkdown = "| 列 1 | 列 2 |\n| --- | --- |\n|  |  |"
            let rendered = MarkdownRichTextCodec.render(markdown: tableMarkdown, theme: theme, baseURL: fileURLForRendering)
            replaceText(in: editorTextView.selectedRange(), withAttributed: rendered)
            userDidEdit()
        case .codeBlock:
            insertTextAtSelection("```\n\n```")
            let caret = max(editorTextView.selectedRange().location - 4, 0)
            editorTextView.setSelectedRange(NSRange(location: caret, length: 0))
            userDidEdit()
        case .blockquote:
            insertTextAtSelection("> ")
            userDidEdit()
        case .insertLink:
            let selection = editorTextView.selectedRange()
            presentLinkEditor(title: "添加链接", destination: "", name: "") { [weak self] destination, name in
                guard let self else { return }
                let label = name.isEmpty ? destination : name
                let rendered = MarkdownRichTextCodec.render(
                    markdown: "[\(label)](\(destination))",
                    theme: self.theme,
                    baseURL: self.fileURLForRendering
                )
                self.replaceText(in: selection, withAttributed: rendered)
                self.userDidEdit()
            }
        case .insertAttachment:
            chooseAndInsertAttachment()
        case .dailyTemplate:
            let rendered = MarkdownRichTextCodec.render(
                markdown: SlashCommand.dailyNoteTemplateMarkdown(),
                theme: theme,
                baseURL: fileURLForRendering
            )
            replaceText(in: editorTextView.selectedRange(), withAttributed: rendered)
            userDidEdit()
        case .aiSummarize, .aiFix, .aiTodos:
            guard let actionID = command.aiActionID else { return }
            runAIAction(actionID)
        }
    }

    func commitPendingTagIfNeeded() -> Bool {
        guard !editorTextView.hasMarkedText(), let token = currentTagToken() else { return false }
        let normalized = token.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return false }
        applyTag(normalized, replacementRange: token.replacementRange)
        return true
    }

    // MARK: - String algorithms

    private func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        guard !needle.isEmpty else { return true }
        var needleIndex = needle.startIndex
        for character in haystack where needleIndex < needle.endIndex {
            if character == needle[needleIndex] { needle.formIndex(after: &needleIndex) }
        }
        return needleIndex == needle.endIndex
    }

    private func levenshteinDistance(between lhs: String, and rhs: String) -> Int? {
        guard !lhs.isEmpty, !rhs.isEmpty else { return nil }
        let left = Array(lhs)
        let right = Array(rhs)
        var previous = Array(0...right.count)

        for (leftIndex, leftChar) in left.enumerated() {
            var current = [leftIndex + 1]
            current.reserveCapacity(right.count + 1)
            for (rightIndex, rightChar) in right.enumerated() {
                current.append(min(current[rightIndex] + 1, previous[rightIndex + 1] + 1, previous[rightIndex] + (leftChar == rightChar ? 0 : 1)))
            }
            previous = current
        }

        return previous.last
    }
}
