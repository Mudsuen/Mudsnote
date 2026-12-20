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

    @Test
    func flomoSingleColumnSecondScreenLayoutCentersCardsAndNavigatesByKeyboard() async throws {
        // 1. Always 1 column per row across narrow, default, and wide desktop viewports.
        for width: CGFloat in [360, 680, 960, 1440] {
            #expect(LibraryWaterfallLayout.columnCount(for: width) == 1)
        }
        let centered = LibraryWaterfallLayout.cardColumnFrame(in: 1200)
        #expect(centered.width == LibraryWaterfallLayout.maxCardWidth)
        #expect(centered.x == floor((1200 - LibraryWaterfallLayout.maxCardWidth) / 2))

        // 2. Real second-screen stream renders 1 centered card per row and supports Up/Down/Return navigation.
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mudsnote-flomo-feed-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suiteName = "mudsnote.flomo-feed.\(UUID().uuidString)"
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
        _ = try store.saveNewNote(title: "第一条随记", body: "单列阅读更聚焦", tags: ["flomo"], in: notesDir)
        _ = try store.saveNewNote(title: "第二条随记", body: "第二条正文内容", in: notesDir)
        _ = try store.saveNewNote(title: "第三条随记", body: "第三条正文内容", in: notesDir)

        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        controller.showWindowAndFocus()
        controller.window?.setFrame(NSRect(x: 0, y: 0, width: 1200, height: 800), display: true)
        controller.showNotesStream()
        controller.window?.contentView?.layoutSubtreeIfNeeded()

        let layout = try #require(controller.galleryCollectionView.collectionViewLayout as? LibraryWaterfallLayout)
        let item0 = try #require(layout.layoutAttributesForItem(at: IndexPath(item: 0, section: 0)))
        let item1 = try #require(layout.layoutAttributesForItem(at: IndexPath(item: 1, section: 0)))
        let item2 = try #require(layout.layoutAttributesForItem(at: IndexPath(item: 2, section: 0)))
        #expect(item0.frame.width == LibraryWaterfallLayout.maxCardWidth)
        #expect(item0.frame.minX == item1.frame.minX && item1.frame.minX == item2.frame.minX)
        #expect(item0.frame.maxY < item1.frame.minY)
        #expect(item1.frame.maxY < item2.frame.minY)

        // Keyboard navigation: Down moves to next card, Up moves back, Return opens in editor.
        controller.galleryCollectionView.selectionIndexPaths = []
        #expect(controller.handleGalleryKeyCommand(.moveDown))
        #expect(controller.galleryCollectionView.selectionIndexPaths == [IndexPath(item: 0, section: 0)])
        #expect(controller.handleGalleryKeyCommand(.moveDown))
        #expect(controller.galleryCollectionView.selectionIndexPaths == [IndexPath(item: 1, section: 0)])
        #expect(controller.handleGalleryKeyCommand(.moveUp))
        #expect(controller.galleryCollectionView.selectionIndexPaths == [IndexPath(item: 0, section: 0)])
        #expect(controller.handleGalleryKeyCommand(.open))
        #expect(!controller.isShowingWaterfallCanvas)
    }

    @Test
    func titleMatchingBodyDoesNotSynthesizeDuplicateBodyOrDuplicateCardPreview() throws {
        // 1. Single-phrase QuickCapture omits duplicate body, while multi-sentence input keeps full body.
        let singlePhrase = QuickCaptureDocumentState(title: "", bodyMarkdown: "明天买咖啡")
        #expect(singlePhrase.document.title == "明天买咖啡")
        #expect(singlePhrase.document.body.isEmpty)

        let multiSentence = QuickCaptureDocumentState(title: "", bodyMarkdown: "第一句。第二句补充")
        #expect(multiSentence.document.title == "第一句。")
        #expect(multiSentence.document.body == "第一句。第二句补充")

        // 2. NoteStore does not write or load redundant duplicate body when title == body.
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mudsnote-dedup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suiteName = "mudsnote.dedup.\(UUID().uuidString)"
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

        let savedURL = try store.saveNewNote(title: "灵感碎片", body: "灵感碎片", in: notesDir)
        let rawOnDisk = try String(contentsOf: savedURL, encoding: .utf8)
        #expect(rawOnDisk == "# 灵感碎片\n")
        let loaded = try store.loadNote(at: savedURL)
        #expect(loaded.title == "灵感碎片")
        #expect(loaded.body.isEmpty)

        // 3. Headingless note matching filename loads without synthesizing duplicate body.
        let headinglessURL = notesDir.appendingPathComponent("短记.md")
        try "短记\n".write(to: headinglessURL, atomically: true, encoding: .utf8)
        let headinglessLoaded = try store.loadNote(at: headinglessURL)
        #expect(headinglessLoaded.title == "短记")
        #expect(headinglessLoaded.body.isEmpty)

        // 4. Existing legacy `# Title\n\nTitle` files suppress duplicate preview on cards and lists.
        let legacyDupURL = notesDir.appendingPathComponent("重复标题.md")
        try "# 重复标题\n\n重复标题\n".write(to: legacyDupURL, atomically: true, encoding: .utf8)
        let legacyWithMoreURL = notesDir.appendingPathComponent("重复带正文.md")
        try "# 重复带正文\n\n重复带正文\n真正正文\n".write(to: legacyWithMoreURL, atomically: true, encoding: .utf8)

        let indexed = store.listNotesRefreshingIndex(limit: 20, roots: [notesDir])
        let dupResult = try #require(indexed.first { $0.url.standardizedFileURL == legacyDupURL.standardizedFileURL })
        let moreResult = try #require(indexed.first { $0.url.standardizedFileURL == legacyWithMoreURL.standardizedFileURL })
        #expect(dupResult.snippet.isEmpty)
        #expect(moreResult.snippet == "真正正文")

        let item = LibraryGalleryItem()
        item.loadView()
        item.configure(
            title: "重复标题",
            preview: "重复标题",
            date: "刚刚",
            metadata: "#灵感",
            thumbnail: nil
        )
        #expect(item.previewTextLabel.isHidden)
        let titleOnlyH = LibraryGalleryItem.preferredHeight(title: "重复标题", snippet: "重复标题", hasImage: false, columnWidth: 680)
        let withBodyH = LibraryGalleryItem.preferredHeight(title: "重复标题", snippet: "这是完全不同的正文内容", hasImage: false, columnWidth: 680)
        #expect(titleOnlyH < withBodyH)
    }

    @Test
    func mindMapAndOutlineXMindMubuKeyboardDragReorderCollapseAndUndo() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mudsnote-xmind-mubu-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suiteName = "mudsnote.xmind-mubu.\(UUID().uuidString)"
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
        store.notesDirectory = root.appendingPathComponent("Notes", isDirectory: true)

        var model = NoteOverview()
        model.seeded = true
        model.title = "中心主题"
        let first = NoteOverview.Area(title: "分支一")
        let childA = NoteOverview.Area(title: "子项 A", parentID: first.id)
        let childB = NoteOverview.Area(title: "子项 B", parentID: first.id)
        let second = NoteOverview.Area(title: "分支二")
        let third = NoteOverview.Area(title: "分支三")
        model.areas = [first, childA, childB, second, third]
        try store.saveOverview(model)

        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        controller.showWindowAndFocus(startsInOverview: true)
        controller.window?.setFrame(NSRect(x: 0, y: 0, width: 1200, height: 800), display: true)
        let overview = try #require(controller.overviewView)
        overview.setPresentation(.mindMap)
        overview.setStructure(.balanced)
        overview.layoutSubtreeIfNeeded()

        func keyEvent(keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], chars: String = "") throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: modifiers,
                timestamp: 0,
                windowNumber: controller.window?.windowNumber ?? 0,
                context: nil,
                characters: chars,
                charactersIgnoringModifiers: chars,
                isARepeat: false,
                keyCode: keyCode
            ))
        }

        // 1. Space / F2 enters inline edit WITHOUT wiping node title; Return in MindMap commits keeping selection.
        _ = overview.select(.area(first.id))
        #expect(overview.handleKey(try keyEvent(keyCode: 49, chars: " ")))
        #expect(overview.topicEdit?.node == .area(first.id))
        #expect(overview.topicEditor.string == "分支一")
        let countBeforeCommit = overview.state.areas.count
        #expect(overview.textView(overview.topicEditor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        #expect(overview.topicEdit == nil)
        #expect(overview.activeNode == .area(first.id))
        #expect(overview.state.areas.count == countBeforeCommit)

        // 2. '/' and Cmd+'.' fold/expand branch without overwriting text.
        #expect(!overview.collapsed.contains(.area(first.id)))
        #expect(overview.handleKey(try keyEvent(keyCode: 44, chars: "/")))
        #expect(overview.collapsed.contains(.area(first.id)))
        #expect(overview.nodeTitle(.area(first.id)) == "分支一")
        #expect(overview.handleKey(try keyEvent(keyCode: 47, modifiers: [.command], chars: ".")))
        #expect(!overview.collapsed.contains(.area(first.id)))

        // 3. Cmd+Down / Opt+Up reorder siblings atomically with Undo/Redo.
        _ = overview.select(.area(childA.id))
        #expect(overview.handleKey(try keyEvent(keyCode: 125, modifiers: [.command])))
        let reordered = overview.contentIndex.tree.children[.area(first.id)]
        #expect(reordered == [.area(childB.id), .area(childA.id)])

        overview.structuralUndo.undo()
        #expect(overview.contentIndex.tree.children[.area(first.id)] == [.area(childA.id), .area(childB.id)])

        _ = overview.select(.area(childB.id))
        #expect(overview.handleKey(try keyEvent(keyCode: 126, modifiers: [.option])))
        #expect(overview.contentIndex.tree.children[.area(first.id)] == [.area(childB.id), .area(childA.id)])
        overview.structuralUndo.undo()
        #expect(overview.contentIndex.tree.children[.area(first.id)] == [.area(childA.id), .area(childB.id)])

        // 4. Spatial Down/Up stays on the same side in balanced MindMap (never teleports across root).
        let plan = try #require(overview.plan)
        let firstSide = try #require(plan.sides[.area(first.id)])
        let sameSideTopBranches = [first, second, third].filter { plan.sides[.area($0.id)] == firstSide }
        #expect(sameSideTopBranches.count >= 2)
        _ = overview.select(.area(sameSideTopBranches[0].id))
        #expect(overview.handleKey(try keyEvent(keyCode: 125)))
        #expect(overview.activeNode == .area(sameSideTopBranches[1].id))
        // Pressing Down past bottom of same side must NOT jump to opposite side.
        #expect(overview.handleKey(try keyEvent(keyCode: 125)))
        if let active = overview.activeNode, let activeSide = overview.plan?.sides[active] {
            #expect(activeSide == firstSide)
        }

        // 5. Drag-and-drop placement detects .before / .after / .onto and reorders siblings cleanly.
        let childBFrame = try #require(overview.plan?.frames[.area(childB.id)])
        let topEdgePoint = NSPoint(x: childBFrame.midX, y: childBFrame.minY + 2)
        let centerPoint = NSPoint(x: childBFrame.midX, y: childBFrame.midY)
        let bottomEdgePoint = NSPoint(x: childBFrame.midX, y: childBFrame.maxY - 2)

        #expect(
            overview.mindMapView.canvas.validDropPlacement(for: .area(childA.id), at: topEdgePoint)
                == .before(.area(childB.id), parent: .area(first.id))
        )
        #expect(
            overview.mindMapView.canvas.validDropPlacement(for: .area(childA.id), at: centerPoint)
                == .onto(.area(childB.id))
        )
        #expect(
            overview.mindMapView.canvas.validDropPlacement(for: .area(childA.id), at: bottomEdgePoint)
                == .after(.area(childB.id), parent: .area(first.id))
        )

        #expect(overview.mindMapMoveNode(.area(childA.id), placement: .after(.area(childB.id), parent: .area(first.id))))
        #expect(overview.contentIndex.tree.children[.area(first.id)] == [.area(childB.id), .area(childA.id)])

        // 6. Deleting a sibling selects the remaining sibling and protects .root.
        overview.removeFromOverview(.area(childB.id))
        #expect(overview.activeNode == .area(childA.id))
        let countBeforeRootDelete = overview.state.areas.count
        overview.removeFromOverview(.root)
        #expect(overview.state.areas.count == countBeforeRootDelete)
    }

    @Test
    func renderVisualSnapshots() async throws {
        guard let outputDirPath = ProcessInfo.processInfo.environment["MNOTE_RENDER_SNAPSHOTS"],
              !outputDirPath.isEmpty else {
            return
        }
        let outDir = URL(fileURLWithPath: outputDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        func saveSnapshot(window: NSWindow, appearanceName: NSAppearance.Name, filename: String) throws {
            let appearance = try #require(NSAppearance(named: appearanceName))
            window.appearance = appearance
            guard let contentView = window.contentView else {
                Issue.record("Missing window contentView")
                return
            }
            contentView.appearance = appearance
            contentView.needsLayout = true
            contentView.needsDisplay = true
            contentView.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.12))
            contentView.layoutSubtreeIfNeeded()
            contentView.displayIfNeeded()

            let bounds = contentView.bounds
            let scale = 2
            let rep = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(bounds.width) * scale,
                pixelsHigh: Int(bounds.height) * scale,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ))
            rep.size = bounds.size
            appearance.performAsCurrentDrawingAppearance {
                contentView.cacheDisplay(in: bounds, to: rep)
            }
            let data = try #require(rep.representation(using: .png, properties: [:]))
            try data.write(to: outDir.appendingPathComponent(filename))
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mudsnote-visual-snap-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suiteName = "mudsnote.visual-snap.\(UUID().uuidString)"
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
        let workDir = notesDir.appendingPathComponent("产品思考", isDirectory: true)
        store.notesDirectory = notesDir
        try store.ensureNotesDirectory()
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

        let pinnedURL = try store.saveNewNote(
            title: "Mnote 第二屏单列流重构复盘",
            body: "切换为 680pt 居中单列卡片流之后，阅读节奏更接近 flomo：首行仅保留时间戳、置顶标记与分类标签，标题与正文层次分明。\n同时支持方向键浏览、回车直达正文与 Esc 快速退出筛选。",
            tags: ["产品", "MudsUI"],
            in: workDir
        )
        store.setLibraryNotePinned(true, at: pinnedURL)
        _ = try store.saveNewNote(
            title: "下午顺路买一袋埃塞俄比亚水洗豆",
            body: "下午顺路买一袋埃塞俄比亚水洗豆",
            tags: ["日常"],
            in: notesDir
        )
        _ = try store.saveNewNote(
            title: "XMind 与幕布键盘肌肉记忆对齐",
            body: "导图模式支持 Space / F2 原地编辑、Space 拖拽平移画布、Return 确认不误建节点，大纲模式保持 Return 新建同级与 Tab 缩进，两者统一用 Cmd+↑/↓ 调整同级顺序并接入完整撤销栈。",
            tags: ["效率", "交互"],
            in: workDir
        )
        _ = try store.saveNewNote(
            title: "本周书单摘录：《设计的法则》",
            body: "留白不是未使用的空间，而是让界面元素建立秩序与呼吸感的显性结构。减少多余边框与装饰渐变，内容自然成为主角。",
            tags: ["阅读"],
            in: notesDir
        )

        var model = NoteOverview()
        model.seeded = true
        model.title = "Mnote 知识体系"
        let b1 = NoteOverview.Area(title: "日常随记")
        let b1a = NoteOverview.Area(title: "闪念卡片流", parentID: b1.id)
        let b1b = NoteOverview.Area(title: "标题正文去重", parentID: b1.id)
        let b2 = NoteOverview.Area(title: "产品思考")
        let b2a = NoteOverview.Area(title: "单列阅读节奏", parentID: b2.id)
        let b2b = NoteOverview.Area(title: "MudsUI 极简克制", parentID: b2.id)
        let b2c = NoteOverview.Area(title: "浅深双色一致性", parentID: b2.id)
        let b3 = NoteOverview.Area(title: "导图与大纲")
        let b3a = NoteOverview.Area(title: "XMind 快捷键对齐", parentID: b3.id)
        let b3b = NoteOverview.Area(title: "同级拖拽排序与撤销", parentID: b3.id)
        let b4 = NoteOverview.Area(title: "阅读摘录")
        let b4a = NoteOverview.Area(title: "设计原则笔记", parentID: b4.id)
        let b4b = NoteOverview.Area(title: "工程实践复盘", parentID: b4.id)
        model.areas = [b1, b1a, b1b, b2, b2a, b2b, b2c, b3, b3a, b3b, b4, b4a, b4b]
        try store.saveOverview(model)

        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        controller.showWindowAndFocus()
        let window = try #require(controller.window)
        window.setFrame(NSRect(x: 0, y: 0, width: 1200, height: 800), display: true)

        // 1. Flomo second screen (Light + Dark)
        controller.showNotesStream()
        controller.galleryCollectionView.selectionIndexPaths = [IndexPath(item: 1, section: 0)]
        try saveSnapshot(window: window, appearanceName: .aqua, filename: "mnote-flomo-light.png")
        try saveSnapshot(window: window, appearanceName: .darkAqua, filename: "mnote-flomo-dark.png")

        // 2. Overview MindMap (Light + Dark)
        controller.showOverview()
        let overview = try #require(controller.overviewView)
        overview.setPresentation(.mindMap)
        overview.setStructure(.balanced)
        overview.toggleBranch(.area(b4.id))
        _ = overview.select(.area(b2.id))
        overview.mindMapView.fitToWindow()
        try saveSnapshot(window: window, appearanceName: .aqua, filename: "mnote-mindmap-light.png")
        try saveSnapshot(window: window, appearanceName: .darkAqua, filename: "mnote-mindmap-dark.png")

        // 3. Overview Outline (Light + Dark)
        overview.setPresentation(.outline)
        overview.toggleBranch(.area(b4.id))
        _ = overview.select(.area(b2a.id))
        try saveSnapshot(window: window, appearanceName: .aqua, filename: "mnote-outline-light.png")
        try saveSnapshot(window: window, appearanceName: .darkAqua, filename: "mnote-outline-dark.png")
    }
}
