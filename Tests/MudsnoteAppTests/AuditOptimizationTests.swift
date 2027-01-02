import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import Mudsnote
@testable import MudsnoteCore

@MainActor
@Suite(.serialized)
struct AuditOptimizationTests {
    private func makeStore() throws -> (NoteStore, URL, String, UserDefaults) {
        let suiteName = "mudsnote.audit-optimization.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mudsnote-audit-opt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = NoteStore(
            defaults: defaults,
            legacyDefaults: nil,
            appSupportDirectory: root.appendingPathComponent("AppSupport", isDirectory: true)
        )
        store.notesDirectory = root.appendingPathComponent("Notes", isDirectory: true)
        try store.ensureNotesDirectory()
        return (store, root, suiteName, defaults)
    }

    private func cleanup(root: URL, suiteName: String, defaults: UserDefaults) {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }

    private func makeTheme() -> MarkdownEditorTheme {
        MarkdownEditorTheme(
            textColor: .labelColor,
            mutedTextColor: .secondaryLabelColor,
            accentColor: .controlAccentColor,
            bodyFont: .systemFont(ofSize: 14, weight: .regular),
            boldFont: .systemFont(ofSize: 14, weight: .bold),
            italicFont: NSFontManager.shared.convert(.systemFont(ofSize: 14, weight: .regular), toHaveTrait: .italicFontMask),
            codeFont: .monospacedSystemFont(ofSize: 13, weight: .medium)
        )
    }

    @Test
    func sanitizedTypingAttributesStripsStickyLinkCodeAndAttachmentMetadata() {
        let theme = makeTheme()
        let attachment = NSTextAttachment()
        var sticky = theme.baseAttributes(for: .paragraph)
        sticky[.attachment] = attachment
        sticky[.qmAttachmentFilePath] = "/tmp/image.png"
        sticky[.qmAttachmentMarkdown] = "![img](image.png)"
        sticky[.qmLinkURL] = "https://example.com"
        sticky[.qmAutomaticLink] = true
        sticky[.qmCode] = true
        sticky[.qmTag] = "#work"
        sticky[.qmSearchHighlight] = true
        sticky[MarkdownRichTextCodec.literalMarkdownKey] = true
        sticky[NSAttributedString.Key("MudsnoteOriginalMarkdown")] = "raw"
        sticky[.qmTablePlaceholder] = true
        sticky[.underlineStyle] = NSUnderlineStyle.single.rawValue
        sticky[.foregroundColor] = theme.accentColor
        sticky[.backgroundColor] = NSColor.systemYellow.withAlphaComponent(0.30)

        let clean = MarkdownRichTextCodec.sanitizedTypingAttributes(
            from: sticky,
            paragraphKind: .paragraph,
            theme: theme
        )
        #expect(clean[.attachment] == nil)
        #expect(clean[.qmAttachmentFilePath] == nil)
        #expect(clean[.qmAttachmentMarkdown] == nil)
        #expect(clean[.qmLinkURL] == nil)
        #expect(clean[.qmAutomaticLink] == nil)
        #expect(clean[.qmCode] == nil)
        #expect(clean[.qmTag] == nil)
        #expect(clean[.qmSearchHighlight] == nil)
        #expect(clean[MarkdownRichTextCodec.literalMarkdownKey] == nil)
        #expect(clean[NSAttributedString.Key("MudsnoteOriginalMarkdown")] == nil)
        #expect(clean[.qmTablePlaceholder] == nil)
        #expect(clean[.underlineStyle] == nil)
        #expect(clean[.backgroundColor] == nil)
    }

    @Test
    func markdownCodecPreservesDecimalsDatesBoldItalicAndEscapedTableBackslash() {
        let theme = makeTheme()

        let decimalLine = MarkdownRichTextCodec.renderLine("3.14 is pi", theme: theme)
        #expect(MarkdownRichTextCodec.serialize(decimalLine, theme: theme) == "3.14 is pi")
        #expect(MarkdownRichTextCodec.paragraphKind(at: NSRange(location: 0, length: decimalLine.length), in: decimalLine) == .paragraph)

        let dateLine = MarkdownRichTextCodec.renderLine("2026.11.22 release notes", theme: theme)
        #expect(MarkdownRichTextCodec.serialize(dateLine, theme: theme) == "2026.11.22 release notes")
        #expect(MarkdownRichTextCodec.paragraphKind(at: NSRange(location: 0, length: dateLine.length), in: dateLine) == .paragraph)

        let boldItalic = MarkdownRichTextCodec.renderLine("***Important*** text", theme: theme)
        #expect(boldItalic.string == "Important text")
        let serializedBoldItalic = MarkdownRichTextCodec.serialize(boldItalic, theme: theme)
        #expect(serializedBoldItalic.contains("Important"))
        #expect(serializedBoldItalic.contains("**") && serializedBoldItalic.contains("*"))

        let tableMarkdown = "| A | B |\n| --- | --- |\n| path\\\\ | line 1<br>line 2 |"
        let renderedTable = MarkdownRichTextCodec.render(markdown: tableMarkdown, theme: theme)
        let serializedTable = MarkdownRichTextCodec.serialize(renderedTable, theme: theme)
        #expect(serializedTable.contains("| path\\\\ | line 1<br>line 2 |"))
    }

    @Test
    func hotKeyParseEnforcesRequiredModifier() {
        #expect(HotKeySpec.parse("a") == nil)
        #expect(HotKeySpec.parse("shift+a") == nil)
        #expect(HotKeySpec.parse("option+shift+n") != nil)
        #expect(HotKeySpec.parse("command+return") != nil)
    }

    @Test
    func floatingNoteSwitchPreservesTargetTagsAndSavesOnce() throws {
        let (store, root, suiteName, defaults) = try makeStore()
        defer { cleanup(root: root, suiteName: suiteName, defaults: defaults) }

        let firstURL = try store.saveNewNote(title: "First", body: "First body", tags: ["alpha"])
        let secondURL = try store.saveNewNote(title: "Second", body: "Second body", tags: ["beta", "gamma"])

        var saveCallbackCount = 0
        let controller = EditorWindowController(
            noteStore: store,
            panelOpacity: NoteStore.defaultPanelOpacity,
            fileURL: firstURL,
            draftIDOverride: "floating-note",
            showsSaveButton: false,
            onSave: { _ in saveCallbackCount += 1 },
            onClose: {},
            onRequestSearch: {},
            onRequestPreferences: {}
        )
        defer { controller.close() }

        #expect(controller.activeTags == ["alpha"])
        controller.loadFloatingNote(at: secondURL)
        #expect(controller.activeTags == ["beta", "gamma"])

        saveCallbackCount = 0
        controller.savePressed()
        #expect(saveCallbackCount == 1)
        let savedSecond = try store.loadNoteDocument(at: secondURL)
        #expect(savedSecond.tags == ["beta", "gamma"])
    }

    @Test
    func libraryDateScopeOverviewPersistenceAndWindowClosedStateWorkReliably() throws {
        let (store, root, suiteName, defaults) = try makeStore()
        defer { cleanup(root: root, suiteName: suiteName, defaults: defaults) }

        let subFolder = store.notesDirectory.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: subFolder, withIntermediateDirectories: true)
        _ = try store.saveNewNote(title: "Spec", body: "Body", in: subFolder)

        store.librarySidebarPresentationRawValue = LibrarySidebarPresentation.tree.rawValue
        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }

        // 1. showOverview should not overwrite persisted sidebar presentation preference.
        controller.showOverview()
        #expect(store.librarySidebarPresentationRawValue == LibrarySidebarPresentation.tree.rawValue)

        // 2. showFolderInListMenuItemPressed updates selectedScope to the chosen folder.
        let item = NSMenuItem(title: "以列表显示", action: nil, keyEquivalent: "")
        item.representedObject = subFolder
        controller.showFolderInListMenuItemPressed(item)
        #expect(controller.selectedScope == .folder(subFolder.standardizedFileURL))

        // 3. noteListDateText respects the injected `now` parameter.
        var components = DateComponents()
        components.year = 2024
        components.month = 6
        components.day = 15
        components.hour = 14
        components.minute = 30
        let fixedNow = try #require(Calendar.current.date(from: components))
        let fixedYesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: fixedNow))
        #expect(controller.noteListDateText(for: fixedYesterday, now: fixedNow) == LibraryCopy.yesterday)

        // 4. Window close state distinguishes hidden/minimized from genuinely closed.
        #expect(controller.isWindowClosed == false)
        controller.window?.orderOut(nil)
        #expect(controller.isWindowClosed == false)
        controller.close()
        #expect(controller.isWindowClosed == true)
    }

    @Test
    func overviewIgnoresFunctionKeysInsteadOfOverwritingTopicTitle() throws {
        let (store, root, suiteName, defaults) = try makeStore()
        defer { cleanup(root: root, suiteName: suiteName, defaults: defaults) }

        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        controller.showOverview()
        let overview = try #require(controller.overviewView)
        var areaID: UUID?
        _ = controller.changeOverview { state in
            let area = NoteOverview.Area(title: "Architecture", parentID: nil)
            areaID = area.id
            state.areas.append(area)
        }
        let targetID = try #require(areaID)
        _ = overview.select(.area(targetID))

        let f1String = String(UnicodeScalar(NSF1FunctionKey)!)
        let f1Event = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: controller.window?.windowNumber ?? 0,
            context: nil,
            characters: f1String,
            charactersIgnoringModifiers: f1String,
            isARepeat: false,
            keyCode: 122
        ))
        #expect(overview.handleKey(f1Event) == false)
        #expect(overview.topicEdit == nil)
        #expect(overview.topicEditor.isHidden == true)
        #expect(controller.overviewState?.areas.first(where: { $0.id == targetID })?.title == "Architecture")
    }

    @Test
    func libraryPaletteAdaptsToLightAndDarkAppearancesAndCapsWideReadingMeasure() throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))

        func srgb(_ color: NSColor, under appearance: NSAppearance) -> (r: Int, g: Int, b: Int) {
            var resolved = color
            appearance.performAsCurrentDrawingAppearance {
                resolved = color.usingColorSpace(.sRGB) ?? color
            }
            return (
                Int((resolved.redComponent * 255).rounded()),
                Int((resolved.greenComponent * 255).rounded()),
                Int((resolved.blueComponent * 255).rounded())
            )
        }

        let lightWindow = srgb(LibraryNotesPalette.windowBackground, under: light)
        let darkWindow = srgb(LibraryNotesPalette.windowBackground, under: dark)
        #expect(lightWindow == (0xF7, 0xF7, 0xF6))
        #expect(darkWindow == (0x0A, 0x0A, 0x0A))

        let lightSidebar = srgb(LibraryNotesPalette.sidebarBackground, under: light)
        let darkSidebar = srgb(LibraryNotesPalette.sidebarBackground, under: dark)
        #expect(lightSidebar == (0xF1, 0xF1, 0xF0))
        #expect(darkSidebar == (0x11, 0x11, 0x11))

        let lightCard = srgb(LibraryNotesPalette.cardBackground, under: light)
        let darkCard = srgb(LibraryNotesPalette.cardBackground, under: dark)
        #expect(lightCard == (0xFF, 0xFF, 0xFF))
        #expect(darkCard == (0x16, 0x16, 0x16))

        // Single-source 4-level surface alignment between OverviewMetrics and LibraryNotesPalette
        #expect(srgb(OverviewMetrics.surface2, under: light) == lightSidebar)
        #expect(srgb(OverviewMetrics.surface2, under: dark) == darkSidebar)
        #expect(srgb(OverviewMetrics.raisedSurface, under: light) == (0xFF, 0xFF, 0xFF))
        #expect(srgb(OverviewMetrics.raisedSurface, under: dark) == (0x26, 0x26, 0x26))

        let ghostButton = FocusAwareGhostButton(frame: NSRect(x: 0, y: 0, width: 64, height: 28))
        ghostButton.usesSubtlePressFeedback = true
        ghostButton.highlight(true)
        #expect(ghostButton.alphaValue == 1)
        ghostButton.highlight(false)

        let (store, root, suiteName, defaults) = try makeStore()
        defer { cleanup(root: root, suiteName: suiteName, defaults: defaults) }
        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        let window = try #require(controller.window)
        window.setContentSize(NSSize(width: 1_500, height: 800))
        window.contentView?.layoutSubtreeIfNeeded()
        let scrollView = try #require(controller.editorTextView.enclosingScrollView)
        scrollView.tile()
        #expect(controller.editorTextView.textContainerInset.width > LibraryNotesLayout.editorTextContainerHorizontalInset)
        let effectiveColumnWidth = controller.editorTextView.bounds.width
            - (controller.editorTextView.textContainerInset.width * 2)
        #expect(abs(effectiveColumnWidth - LibraryNotesLayout.editorMaxReadingWidth) <= 8)
    }

    @Test
    func minimalistMacOSChromeUsesFlatSwitchersInkSlabPrimaryAndBorderlessRestingInputs() async throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))

        // A5 & A6: OverviewModeSwitcher and LibraryViewModeSwitcher omit borders & non-floating thumb shadows
        let overviewSwitcher = OverviewModeSwitcher(frame: NSRect(x: 0, y: 0, width: 120, height: 28))
        let overviewSublayers = overviewSwitcher.layer?.sublayers ?? []
        #expect(overviewSublayers.count >= 2)
        for sublayer in overviewSublayers.prefix(2) {
            #expect(sublayer.borderWidth == 0)
            #expect(sublayer.shadowOpacity == 0)
        }

        let viewSwitcher = LibraryViewModeSwitcher(frame: NSRect(x: 0, y: 0, width: 64, height: 28))
        let viewSublayers = viewSwitcher.layer?.sublayers ?? []
        #expect(viewSublayers.count >= 2)
        for sublayer in viewSublayers.prefix(2) {
            #expect(sublayer.borderWidth == 0)
            #expect(sublayer.shadowOpacity == 0)
        }

        // A7 & B2: FocusAwareAccentButton uses inverted ink slab without drop shadow
        let accentButton = FocusAwareAccentButton(frame: NSRect(x: 0, y: 0, width: 72, height: 28))
        accentButton.title = "保存"
        accentButton.appearance = light
        accentButton.updateAppearance()
        #expect(accentButton.layer?.shadowOpacity == 0)
        #expect(accentButton.layer?.borderWidth == 0)
        let lightFill = try #require(accentButton.layer?.backgroundColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) })
        #expect(Int((lightFill.redComponent * 255).rounded()) == 0x17)

        accentButton.appearance = dark
        accentButton.updateAppearance()
        #expect(accentButton.layer?.shadowOpacity == 0)
        let darkFill = try #require(accentButton.layer?.backgroundColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) })
        #expect(Int((darkFill.redComponent * 255).rounded()) == 0xEA)

        // A8: LinkEditorSheetController inner inputs are borderless at rest with surface2 fill
        let linkSheet = LinkEditorSheetController(
            title: "添加链接",
            destination: "",
            name: "",
            onSubmit: { _, _ in },
            onDismiss: {}
        )
        #expect(linkSheet.destinationField.layer?.borderWidth == 0)
        #expect(linkSheet.nameField.layer?.borderWidth == 0)
        #expect(linkSheet.destinationField.focusRingType == .none)
        #expect(linkSheet.nameField.focusRingType == .none)

        // A4: FloatingNoteBrowserController keeps default empty state blank and shows "无匹配笔记" only on unmatched search
        let (store, root, suiteName, defaults) = try makeStore()
        defer { cleanup(root: root, suiteName: suiteName, defaults: defaults) }
        let browser = FloatingNoteBrowserController(
            noteStore: store,
            openWindows: { [] },
            onOpen: { _ in },
            onActivate: { _ in },
            onClose: { _ in },
            onCreate: {}
        )
        defer { browser.close() }
        browser.show(relativeTo: nil, parentWindow: nil)
        let labels = browser.window?.contentView?.allSubviews.compactMap { $0 as? NSTextField } ?? []
        #expect(!labels.contains { !$0.isHidden && $0.stringValue == "搜索笔记并添加悬浮窗口" })

        browser.searchField.stringValue = "nonexistent-minimalist-query-xyz"
        browser.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: browser.searchField))
        await browser.waitForSearchForTesting()
        let labelsAfterSearch = browser.window?.contentView?.allSubviews.compactMap { $0 as? NSTextField } ?? []
        #expect(labelsAfterSearch.contains { !$0.isHidden && $0.stringValue == "无匹配笔记" })

        // B4: EditorWindowController stays quiet instead of static "Markdown" / "编辑中"
        let savedURL = try store.saveNewNote(title: "Quiet Status", body: "Body")
        let editor = EditorWindowController(
            noteStore: store,
            panelOpacity: NoteStore.defaultPanelOpacity,
            fileURL: nil,
            draftIDOverride: "minimalist-quiet-status",
            showsSaveButton: false,
            onSave: { _ in },
            onClose: {},
            onRequestSearch: {},
            onRequestPreferences: {}
        )
        defer { editor.close() }
        #expect(editor.statusLabel.stringValue.isEmpty)
        editor.loadFloatingNote(at: savedURL)
        #expect(editor.statusLabel.stringValue.isEmpty)

        // A2, A3, B1: PreferencesWindowController omits removed help lines and keeps concise help + tooltips
        let prefs = PreferencesWindowController(
            currentDirectory: store.notesDirectory,
            availableDirectories: [store.notesDirectory],
            currentOpacity: NoteStore.defaultPanelOpacity,
            currentQuickCaptureHotKey: "option+shift+n",
            currentFloatingHotKey: "option+r",
            currentSaveShortcut: "command+return",
            floatingNoteStaysOnTop: true,
            spellCheckingEnabled: true,
            aiEnabled: false,
            aiCodexExecutablePath: "",
            onPreviewOpacity: { _ in },
            onResetWindowFrames: {},
            onSave: { _ in }
        )
        defer { prefs.close() }
        let tabView = try #require(prefs.window?.contentView?.allSubviews.compactMap { $0 as? NSTabView }.first)
        let allPrefTexts = tabView.tabViewItems
            .compactMap(\.view)
            .flatMap(\.allSubviews)
            .compactMap { $0 as? NSTextField }
            .map(\.stringValue)
        #expect(!allPrefTexts.contains("用于侧边栏选中项与笔记列表高亮。"))
        #expect(!allPrefTexts.contains("也可按住 ⌘ 将图标拖出菜单栏隐藏。"))
        #expect(allPrefTexts.contains("仅索引，不移动文件"))
        #expect(allPrefTexts.contains("仅显式调用时只读处理"))
    }
}
