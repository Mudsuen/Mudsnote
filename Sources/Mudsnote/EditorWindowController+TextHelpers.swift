import AppKit
import Foundation
import MudsnoteCore

extension EditorWindowController {

    func userDidEdit() {
        guard !suppressTextDidChange else { return }
        if !normalizeCurrentLineAfterListPrefixEdit() {
            interpretTypedMarkdownIfNeeded()
        }
        updateTypingAttributesFromInsertionPoint()
        scheduleWordCountUpdate()
        updateToolbarSelectionState()
        updateInlineSuggestions()
        refreshChrome()
        markDocumentDirty()
    }

    func scheduleWordCountUpdate() {
        wordCountWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.wordCountWorkItem = nil
            self?.updateWordCount()
        }
        wordCountWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120), execute: workItem)
    }

    func updateWordCount() {
        wordCountWorkItem?.cancel()
        wordCountWorkItem = nil
        let count = MarkdownEditorDocument.wordCount(in: editorTextView.string)
        wordCountLabel.stringValue = "\(count) 字"
        wordCountLabel.setAccessibilityValue(wordCountLabel.stringValue)
    }

    func interpretTypedMarkdownIfNeeded() {
        guard !editorTextView.hasMarkedText(), let storage = editorTextView.textStorage else { return }

        let currentLineRange = visibleLineRangeForSelection()
        let currentText = storage.mutableString.substring(with: currentLineRange)
        guard MarkdownRichTextCodec.shouldInterpretMarkdown(in: currentText) else { return }
        let trimmed = currentText.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("1. "),
           case .ordered = MarkdownRichTextCodec.storedParagraphKind(at: currentLineRange, in: storage),
           !trimmed.contains("**"),
           !trimmed.contains("~~"),
           !trimmed.contains("`"),
           !trimmed.contains("]("),
           !trimmed.contains("<u>") {
            return
        }

        let selection = editorTextView.selectedRange()
        let selectionStartOffset = max(selection.location - currentLineRange.location, 0)
        let selectionEndOffset = max(NSMaxRange(selection) - currentLineRange.location, 0)
        if currentLineRange.length > 0,
           storage.attribute(MarkdownRichTextCodec.literalMarkdownKey, at: currentLineRange.location, effectiveRange: nil) as? Bool == true { return }
        let markdown = MarkdownRichTextCodec.serialize(storage.attributedSubstring(from: currentLineRange), theme: theme)
        let rendered = MarkdownRichTextCodec.renderLine(markdown, theme: theme, baseURL: fileURLForRendering)
        guard !rendered.isEqual(to: storage.attributedSubstring(from: currentLineRange)) else { return }
        let clampedStart = min(selectionStartOffset, rendered.length)
        let clampedEnd = min(selectionEndOffset, rendered.length)
        let newSelection = NSRange(
            location: currentLineRange.location + clampedStart,
            length: max(clampedEnd - clampedStart, 0)
        )

        suppressTextDidChange = true
        storage.replaceCharacters(in: currentLineRange, with: rendered)
        suppressTextDidChange = false
        editorTextView.setSelectedRange(newSelection)
    }

    func normalizeCurrentLineAfterListPrefixEdit() -> Bool {
        guard !editorTextView.hasMarkedText(), let storage = editorTextView.textStorage else { return false }

        let lineRange = visibleLineRangeForSelection()
        guard MarkdownRichTextCodec.needsParagraphResetAfterListPrefixEdit(range: lineRange, in: storage) else {
            return false
        }
        let storedKind = MarkdownRichTextCodec.storedParagraphKind(at: lineRange, in: storage) ?? .paragraph
        let contentRange = MarkdownRichTextCodec.paragraphContentRangeAfterListPrefixEdit(
            for: lineRange,
            in: storage,
            storedKind: storedKind
        )
        let inlineMarkdown = MarkdownRichTextCodec.serializeVisibleContent(
            range: contentRange,
            in: storage,
            paragraphKind: .paragraph,
            theme: theme
        )
        let replacement = MarkdownRichTextCodec.renderLine(
            MarkdownRichTextCodec.markdownLine(for: .paragraph, inlineContent: inlineMarkdown),
            theme: theme,
            baseURL: fileURLForRendering
        )

        let selection = editorTextView.selectedRange()
        let removedPrefixLength = max(contentRange.location - lineRange.location, 0)
        let selectionStartOffset = max(selection.location - lineRange.location - removedPrefixLength, 0)
        let selectionEndOffset = max(NSMaxRange(selection) - lineRange.location - removedPrefixLength, 0)
        let newSelection = NSRange(
            location: lineRange.location + min(selectionStartOffset, replacement.length),
            length: max(min(selectionEndOffset, replacement.length) - min(selectionStartOffset, replacement.length), 0)
        )

        suppressTextDidChange = true
        storage.replaceCharacters(in: lineRange, with: replacement)
        suppressTextDidChange = false
        editorTextView.setSelectedRange(newSelection)
        return true
    }

    func updateTypingAttributesFromInsertionPoint() {
        guard let storage = editorTextView.textStorage else { return }
        let selection = editorTextView.selectedRange()
        let location = max(min(selection.location, storage.length), 0)

        if storage.length == 0 || location == 0 {
            editorTextView.typingAttributes = theme.baseAttributes(for: .paragraph)
            return
        }

        let lineRange = visibleLineRangeForSelection()
        let paragraphKind = MarkdownRichTextCodec.paragraphKind(at: lineRange, in: storage)
        let contentRange = MarkdownRichTextCodec.visibleContentRange(for: lineRange, in: storage, kind: paragraphKind)

        if location <= contentRange.location {
            editorTextView.typingAttributes = theme.baseAttributes(for: paragraphKind)
            return
        }

        let probeLocation = max(min(location - 1, storage.length - 1), contentRange.location)
        let attrs = storage.attributes(at: probeLocation, effectiveRange: nil)
        editorTextView.typingAttributes = MarkdownRichTextCodec.sanitizedTypingAttributes(
            from: attrs,
            paragraphKind: paragraphKind,
            theme: theme
        )
    }

    func visibleLineRangeForSelection() -> NSRange {
        let string = editorTextView.textStorage?.mutableString ?? (editorTextView.string as NSString)
        let selection = editorTextView.selectedRange()
        let paragraphRange = string.paragraphRange(for: NSRange(location: min(selection.location, string.length), length: 0))
        let hasTrailingNewline = paragraphRange.length > 0 && string.character(at: NSMaxRange(paragraphRange) - 1) == 10
        return NSRange(location: paragraphRange.location, length: max(paragraphRange.length - (hasTrailingNewline ? 1 : 0), 0))
    }

    func selectedLineRanges() -> [NSRange] {
        let string = editorTextView.textStorage?.mutableString ?? (editorTextView.string as NSString)
        let selection = editorTextView.selectedRange()
        let fullRange = string.lineRange(for: selection)
        var ranges: [NSRange] = []
        var location = fullRange.location

        while location < NSMaxRange(fullRange) {
            let paragraphRange = string.paragraphRange(for: NSRange(location: location, length: 0))
            let hasTrailingNewline = paragraphRange.length > 0 && string.character(at: NSMaxRange(paragraphRange) - 1) == 10
            let visibleRange = NSRange(location: paragraphRange.location, length: max(paragraphRange.length - (hasTrailingNewline ? 1 : 0), 0))
            ranges.append(visibleRange)
            location = NSMaxRange(paragraphRange)
        }

        if ranges.isEmpty { ranges.append(.init(location: 0, length: 0)) }
        return ranges
    }

    func replaceText(in range: NSRange, with replacement: String, attributes: [NSAttributedString.Key: Any]? = nil) {
        let attributed = NSAttributedString(
            string: replacement,
            attributes: attributes ?? editorTextView.typingAttributes
        )
        replaceText(in: range, withAttributed: attributed)
    }

    func replaceText(in range: NSRange, withAttributed replacement: NSAttributedString) {
        guard let storage = editorTextView.textStorage, range.location >= 0, range.length >= 0,
              range.location <= storage.length, range.length <= storage.length - range.location else { return }
        suppressTextDidChange = true
        let accepted = editorTextView.shouldChangeText(in: range, replacementString: replacement.string)
        if accepted {
            storage.beginEditing()
            storage.replaceCharacters(in: range, with: replacement)
            storage.endEditing()
            editorTextView.didChangeText()
        } else {
            storage.replaceCharacters(in: range, with: replacement)
        }
        suppressTextDidChange = false
        editorTextView.setSelectedRange(NSRange(location: range.location + replacement.length, length: 0))
        scrollSelectionToVisible()
        updateTypingAttributesFromInsertionPoint()
    }

    func insertTextAtSelection(_ text: String, attributes: [NSAttributedString.Key: Any]? = nil) {
        replaceText(in: editorTextView.selectedRange(), with: text, attributes: attributes)
    }

    func scrollSelectionToVisible() {
        let selection = editorTextView.selectedRange()
        if let layoutManager = editorTextView.layoutManager {
            let maxLength = editorTextView.string.utf16.count
            let location = min(max(selection.location, 0), maxLength)
            let length = min(max(selection.length, 0), maxLength - location)
            let targetRange = NSRange(location: location, length: length)
            if targetRange.length > 0 {
                layoutManager.ensureLayout(forCharacterRange: targetRange)
            } else if maxLength > 0 {
                layoutManager.ensureLayout(forCharacterRange: NSRange(location: min(location, maxLength - 1), length: 1))
            }
        }
        editorTextView.scrollRangeToVisible(selection)
    }

    func handleShortcutEvent(_ event: NSEvent) -> Bool {
        guard (window?.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if let saveShortcut, saveShortcut.matches(event) {
            savePressed()
            return true
        }

        if isSuggestionVisible {
            switch event.keyCode {
            case 125:
                suggestionController.moveSelection(delta: 1)
                return true
            case 126:
                suggestionController.moveSelection(delta: -1)
                return true
            case 36, 76:
                if suggestionController.acceptSelection() {
                    return true
                }
                if commitPendingTagIfNeeded() {
                    dismissInlineSuggestions()
                    return true
                }
                dismissInlineSuggestions()
                return false
            case 53:
                dismissInlineSuggestions()
                return true
            default:
                break
            }
        }

        if handleEditorShortcut(keyCode: event.keyCode, modifiers: modifiers) { return true }

        // Let standard macOS application/window menu shortcuts (Cmd+Q/W/H/M/N/S) reach the menu bar.
        if modifiers.contains(.command), !modifiers.contains(.control) {
            let char = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let systemMenuKeys: Set<String> = ["q", "w", "h", "m", "n"]
            if systemMenuKeys.contains(char) {
                return false
            }
        }

        if modifiers.intersection([.command, .option]).isEmpty == false {
            window?.makeFirstResponder(editorTextView)
            editorTextView.keyDown(with: event)
            return true
        }

        return false
    }

    func performStandardEditCommand(_ selector: Selector) -> Bool {
        let textResponder = (window?.firstResponder as? NSText) ?? editorTextView

        switch selector {
        case #selector(NSText.copy(_:)):
            textResponder.copy(self)
            return true
        case #selector(NSText.cut(_:)):
            textResponder.cut(self)
            return true
        case #selector(NSText.paste(_:)):
            textResponder.paste(self)
            return true
        case #selector(NSResponder.selectAll(_:)):
            textResponder.selectAll(self)
            return true
        case #selector(UndoManager.undo):
            textResponder.undoManager?.undo()
            return true
        case #selector(UndoManager.redo):
            textResponder.undoManager?.redo()
            return true
        default:
            break
        }

        return false
    }
}
