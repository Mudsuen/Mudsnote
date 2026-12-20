import AppKit
import Foundation
import Testing
@testable import Mudsnote
@testable import MudsnoteCore

@MainActor
struct MacOSAppFeatureRegressionTests {
    private func makeController() throws -> (EditorWindowController, URL, UserDefaults) {
        let suiteName = "mudsnote.macos-app-feature-regressions.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mudsnote-macos-app-feature-regressions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = NoteStore(
            defaults: defaults,
            legacyDefaults: nil,
            appSupportDirectory: root.appendingPathComponent("AppSupport", isDirectory: true)
        )
        store.notesDirectory = root.appendingPathComponent("Notes", isDirectory: true)
        let controller = EditorWindowController(
            noteStore: store,
            panelOpacity: NoteStore.defaultPanelOpacity,
            fileURL: nil,
            draftIDOverride: "feature-regression",
            showsSaveButton: false,
            onSave: { _ in },
            onClose: {},
            onRequestSearch: {},
            onRequestPreferences: {}
        )
        return (controller, root, defaults)
    }

    @Test
    func mixedBoldSelectionBecomesEntirelyBoldOnFirstCommand() throws {
        let (controller, root, defaults) = try makeController()
        defer {
            controller.close()
            try? FileManager.default.removeItem(at: root)
            _ = defaults
        }
        let regular = controller.theme.baseAttributes(for: .paragraph)
        var bold = regular
        bold[.font] = controller.theme.boldFont
        let content = NSMutableAttributedString(string: "A", attributes: bold)
        content.append(NSAttributedString(string: "B", attributes: regular))
        controller.editorTextView.textStorage?.setAttributedString(content)
        controller.editorTextView.setSelectedRange(NSRange(location: 0, length: 2))

        controller.toggleInlineFontTrait(.boldFontMask)

        let storage = try #require(controller.editorTextView.textStorage)
        for location in 0..<2 {
            let font = try #require(storage.attribute(.font, at: location, effectiveRange: nil) as? NSFont)
            #expect(NSFontManager.shared.traits(of: font).contains(.boldFontMask))
        }
    }

    @Test
    func mixedSpecialFormatSelectionsBecomeUniformlyFormattedOnFirstCommand() throws {
        let (controller, root, defaults) = try makeController()
        defer {
            controller.close()
            try? FileManager.default.removeItem(at: root)
            _ = defaults
        }
        let regular = controller.theme.baseAttributes(for: .paragraph)
        let storage = try #require(controller.editorTextView.textStorage)

        var italic = regular
        italic[.font] = NSFontManager.shared.convert(
            controller.theme.bodyFont,
            toHaveTrait: .italicFontMask
        )
        storage.setAttributedString(NSAttributedString(string: "AB", attributes: regular))
        storage.addAttributes(italic, range: NSRange(location: 0, length: 1))
        controller.editorTextView.setSelectedRange(NSRange(location: 0, length: 2))
        controller.toggleInlineFontTrait(.italicFontMask)
        for location in 0..<2 {
            let attributes = storage.attributes(at: location, effectiveRange: nil)
            let font = try #require(attributes[.font] as? NSFont)
            #expect(
                NSFontManager.shared.traits(of: font).contains(.italicFontMask)
                    || (attributes[.obliqueness] as? Double ?? 0) != 0
            )
        }

        storage.setAttributedString(NSAttributedString(string: "AB", attributes: regular))
        storage.addAttribute(
            .underlineStyle,
            value: NSUnderlineStyle.single.rawValue,
            range: NSRange(location: 0, length: 1)
        )
        controller.editorTextView.setSelectedRange(NSRange(location: 0, length: 2))
        controller.applyUnderline()
        for location in 0..<2 {
            #expect((storage.attribute(.underlineStyle, at: location, effectiveRange: nil) as? Int) == NSUnderlineStyle.single.rawValue)
        }

        storage.setAttributedString(NSAttributedString(string: "AB", attributes: regular))
        storage.addAttribute(
            .qmHighlight,
            value: true,
            range: NSRange(location: 0, length: 1)
        )
        controller.editorTextView.setSelectedRange(NSRange(location: 0, length: 2))
        controller.toggleHighlightFormatting()
        for location in 0..<2 {
            #expect((storage.attribute(.qmHighlight, at: location, effectiveRange: nil) as? Bool) == true)
        }
    }

    @Test
    func deletingFormattedSelectionClearsInlineTypingFormats() throws {
        let editor = MarkdownTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let theme = MarkdownEditorTheme(
            textColor: .textColor,
            mutedTextColor: .secondaryLabelColor,
            accentColor: .controlAccentColor,
            bodyFont: .systemFont(ofSize: 14),
            boldFont: .boldSystemFont(ofSize: 14),
            italicFont: NSFontManager.shared.convert(.systemFont(ofSize: 14), toHaveTrait: .italicFontMask),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular)
        )
        editor.markdownPasteTheme = theme
        editor.textStorage?.setAttributedString(NSAttributedString(
            string: "formatted",
            attributes: [
                .font: theme.boldFont,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .qmHighlight: true,
                .backgroundColor: NSColor.systemYellow
            ]
        ))
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))

        editor.deleteBackward(nil)

        let font = try #require(editor.typingAttributes[.font] as? NSFont)
        #expect(!NSFontManager.shared.traits(of: font).contains(.boldFontMask))
        #expect(editor.typingAttributes[.underlineStyle] == nil)
        #expect(editor.typingAttributes[.qmHighlight] == nil)
        #expect(editor.typingAttributes[.backgroundColor] == nil)
    }

    @Test
    func richPasteInsideParagraphDoesNotCreateThreeLines() throws {
        let editor = MarkdownTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let theme = MarkdownEditorTheme(
            textColor: .textColor,
            mutedTextColor: .secondaryLabelColor,
            accentColor: .controlAccentColor,
            bodyFont: .systemFont(ofSize: 14),
            boldFont: .boldSystemFont(ofSize: 14),
            italicFont: NSFontManager.shared.convert(.systemFont(ofSize: 14), toHaveTrait: .italicFontMask),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .regular)
        )
        editor.markdownPasteTheme = theme
        editor.string = "beforeafter"
        editor.setSelectedRange(NSRange(location: 6, length: 0))
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        let rtf = try NSAttributedString(
            string: "middle",
            attributes: [.font: NSFont.boldSystemFont(ofSize: 14)]
        ).data(
            from: NSRange(location: 0, length: 6),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        pasteboard.setData(rtf, forType: .rtf)

        #expect(editor.pasteContents(from: pasteboard))
        #expect(editor.string == "beforemiddleafter")
    }

    @Test
    func grayAndBlackThemesProvideDistinctSelectionTints() {
        #expect(MudsnoteThemeColor.allCases.contains(.gray))
        #expect(MudsnoteThemeColor.allCases.contains(.black))
        #expect(MudsnoteThemeColor.gray.noteSelectionColor != MudsnoteThemeColor.black.noteSelectionColor)
    }

    @Test
    func themeColorsAdaptAcrossLightAndDarkAppearances() throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))

        var lightLuminance: CGFloat = 0
        var darkLuminance: CGFloat = 0
        light.performAsCurrentDrawingAppearance {
            if let srgb = MudsnoteThemeColor.black.foregroundColor.usingColorSpace(.sRGB) {
                lightLuminance = 0.2126 * srgb.redComponent + 0.7152 * srgb.greenComponent + 0.0722 * srgb.blueComponent
            }
        }
        dark.performAsCurrentDrawingAppearance {
            if let srgb = MudsnoteThemeColor.black.foregroundColor.usingColorSpace(.sRGB) {
                darkLuminance = 0.2126 * srgb.redComponent + 0.7152 * srgb.greenComponent + 0.0722 * srgb.blueComponent
            }
        }
        #expect(lightLuminance < 0.2)
        #expect(darkLuminance > 0.75)
        #expect(MudsnoteThemeColor.ocean.foregroundColor == MudsnoteThemeColor.ocean.foregroundColor)
    }

    @Test
    func selectionFormattingPanelFlipsAboveWhenNearBottomEdge() {
        let visibleFrame = NSRect(x: 0, y: 40, width: 1200, height: 800)
        let panelSize = NSSize(width: 220, height: 40)

        let flipped = MarkdownTextView.selectionFormattingPanelOrigin(
            centeredAtPointerX: 500,
            verticalOrigin: 12,
            panelSize: panelSize,
            visibleFrame: visibleFrame,
            fallbackTopY: 92
        )
        #expect(flipped == NSPoint(x: 390, y: 92))

        let clampedTop = MarkdownTextView.selectionFormattingPanelOrigin(
            centeredAtPointerX: 500,
            verticalOrigin: 12,
            panelSize: panelSize,
            visibleFrame: visibleFrame,
            fallbackTopY: 900
        )
        #expect(clampedTop == NSPoint(x: 390, y: 800))
    }

    @Test
    func chromeMicroAndModeButtonsDisablePressedDarkening() {
        let micro = OverviewMicroIconButton(symbol: "plus", label: "添加")
        #expect((micro.cell as? NSButtonCell)?.highlightsBy == [])
        #expect(micro.alignmentRectInsets.top == 0 && micro.alignmentRectInsets.left == 0)

        let switcher = OverviewModeSwitcher(frame: NSRect(x: 0, y: 0, width: 120, height: 28))
        let buttons = switcher.subviews.compactMap { $0 as? NSButton }
        #expect(buttons.count == 2)
        for button in buttons {
            #expect((button.cell as? NSButtonCell)?.highlightsBy == [])
        }
    }

    @Test
    func libraryTagDeleteAndRenameSyncOpenDocumentWithoutConflictCopy() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mudsnote-tag-sync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suiteName = "mudsnote.tag-sync.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }

        let store = NoteStore(
            defaults: defaults,
            legacyDefaults: nil,
            appSupportDirectory: root.appendingPathComponent("AppSupport", isDirectory: true)
        )
        let notesDir = root.appendingPathComponent("Notes", isDirectory: true)
        store.notesDirectory = notesDir
        try store.ensureNotesDirectory()
        let savedURL = try store.saveNewNote(title: "Tagged Note", body: "Initial body", tags: ["work", "keep"], in: notesDir)

        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        _ = try #require(controller.window)
        try controller.openMarkdownDocumentForLibrary(at: savedURL)
        #expect(controller.selectedTags.contains("work"))
        #expect(!controller.currentNoteHasUnsavedChangesForLibrary)

        let renamedURLs = try store.renameTagReturningURLs("work", to: "projects", roots: [notesDir])
        controller.syncOpenDocumentAfterLibraryTagMutation(changedURLs: renamedURLs) { tags in
            tags.map { $0.localizedCaseInsensitiveCompare("work") == .orderedSame ? "projects" : $0 }
        }
        #expect(!controller.currentNoteHasUnsavedChangesForLibrary)
        #expect(controller.selectedTags.contains("projects"))

        let deletedURLs = try store.deleteTagReturningURLs("projects", roots: [notesDir])
        controller.syncOpenDocumentAfterLibraryTagMutation(changedURLs: deletedURLs) { tags in
            tags.filter { $0.localizedCaseInsensitiveCompare("projects") != .orderedSame }
        }
        #expect(!controller.currentNoteHasUnsavedChangesForLibrary)
        #expect(!controller.selectedTags.contains("projects"))

        // Editing and saving after tag delete must update in place with zero conflict copies.
        controller.editorTextView.string += "\nFollow-up edit"
        controller.markDirty()
        let finalURL = try controller.saveCurrentNoteForLibrary()
        #expect(finalURL?.standardizedFileURL == savedURL.standardizedFileURL)
        let files = try FileManager.default.contentsOfDirectory(at: notesDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
        #expect(files.count == 1)
    }

    @Test
    func searchWindowReportsAccurateEmptyQueryAttachmentsSummary() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mudsnote-search-attach-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suiteName = "mudsnote.search-attach.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }

        let store = NoteStore(
            defaults: defaults,
            legacyDefaults: nil,
            appSupportDirectory: root.appendingPathComponent("AppSupport", isDirectory: true)
        )
        let notesDir = root.appendingPathComponent("Notes", isDirectory: true)
        store.notesDirectory = notesDir
        try store.ensureNotesDirectory()
        _ = try store.saveNewNote(title: "Plain Note", body: "Just text", in: notesDir)
        _ = try store.saveNewNote(title: "Media Note", body: "![shot](Attachments/shot.png)", in: notesDir)

        let controller = SearchWindowController(noteStore: store, onOpen: { _ in }, onClose: {})
        defer { controller.close() }
        await controller.waitForSearchForTesting()
        let attachIdx = try #require(controller.filterPopUp.itemArray.firstIndex {
            ($0.representedObject as? String) == NoteSearchFilter.attachments.rawValue
        })
        controller.filterPopUp.selectItem(at: attachIdx)
        _ = controller.filterPopUp.sendAction(controller.filterPopUp.action, to: controller.filterPopUp.target)
        await controller.waitForSearchForTesting()

        #expect(controller.resultTitlesForTesting == ["Media Note"])
        #expect(controller.searchInfoForTesting == "1 篇含附件笔记")
    }
}
