import AppKit
import Foundation
import Testing
@testable import Mudsnote
@testable import MudsnoteCore

@Suite(.serialized)
@MainActor
struct LibraryNavigationAndUXRegressionTests {
    private func makeFixture(prefix: String) throws -> (root: URL, suite: String, defaults: UserDefaults, store: NoteStore) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        let suite = "mudsnote.\(prefix).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let store = NoteStore(
            defaults: defaults,
            legacyDefaults: nil,
            appSupportDirectory: root.appendingPathComponent("Support", isDirectory: true)
        )
        store.notesDirectory = root.appendingPathComponent("Notes", isDirectory: true)
        return (root, suite, defaults, store)
    }

    private func isMonochrome(_ cgColor: CGColor?) -> Bool {
        guard let cgColor,
              let color = NSColor(cgColor: cgColor)?.usingColorSpace(.sRGB) else { return false }
        let maxDelta = max(
            abs(color.redComponent - color.greenComponent),
            abs(color.greenComponent - color.blueComponent),
            abs(color.redComponent - color.blueComponent)
        )
        return maxDelta <= 0.04
    }

    private func isMonochrome(_ nsColor: NSColor?) -> Bool {
        guard let color = nsColor?.usingColorSpace(.sRGB) else { return false }
        let maxDelta = max(
            abs(color.redComponent - color.greenComponent),
            abs(color.greenComponent - color.blueComponent),
            abs(color.redComponent - color.blueComponent)
        )
        return maxDelta <= 0.04
    }

    // MARK: - Req #1: Persistent Tag Filter Sidebar

    @Test func tagsSidebarStaysOnTagListAcrossTagFilteringToggleAndCardOpen() async throws {
        let (root, suite, defaults, store) = try makeFixture(prefix: "req1-tags-filter")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }

        let workURL = try store.saveNewNote(title: "Work Spec", body: "Architecture plan", tags: ["work"])
        let designURL = try store.saveNewNote(title: "Design Notes", body: "MudsUI tokens", tags: ["design", "work"])
        let lifeURL = try store.saveNewNote(title: "Running Log", body: "Morning 5K", tags: ["life"])
        let untaggedURL = try store.saveNewNote(title: "Untagged Scratch", body: "No tags here")

        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        controller.showWindowAndFocus()
        for _ in 0..<200 where !controller.sourceTagNames.contains("work") || !controller.sourceTagNames.contains("life") {
            try await Task.sleep(for: .milliseconds(10))
        }

        let rail = try #require(controller.navigationRail)
        let tagsRailButton = try #require(rail.buttons.first { $0.0 == "标签" }?.1)

        // Even when user's preferred mode in 笔记 is .list, Tags view still presents Tag-Filtered Cards Grid.
        controller.setNoteListViewModeForLibrary(.list)
        tagsRailButton.performClick(nil)
        controller.window?.contentView?.layoutSubtreeIfNeeded()

        #expect(controller.sidebarPresentation == .tags)
        #expect(controller.isSourceListVisibleForLibrary)
        #expect(controller.isShowingSidebarTree)
        #expect(controller.sidebarLibraryTitle.stringValue == "标签")
        #expect(controller.sourceOutlineRootItems.map(\.identifier) == ["group:tags"])
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.waterfallContainerView?.titleLabel.stringValue == "全部标签")
        #expect(controller.waterfallContainerView?.visibleCategoryChips.isEmpty == true)

        // All-tags row excludes untagged notes.
        let allTaggedPaths = Set(controller.notes.map { $0.url.standardizedFileURL })
        #expect(allTaggedPaths == Set([workURL, designURL, lifeURL].map(\.standardizedFileURL)))
        #expect(!allTaggedPaths.contains(untaggedURL.standardizedFileURL))

        // First child of group:tags renders as "全部标签" with count 3.
        let allTagsItem = try #require(controller.sourceOutlineItemsByScopeIdentifier[controller.sourceOutlineIdentifier(for: .all)])
        let allTagsRow = controller.sourceOutlineView.row(forItem: allTagsItem)
        try #require(allTagsRow >= 0)
        let allTagsCell = try #require(
            controller.outlineView(controller.sourceOutlineView, viewFor: nil, item: allTagsItem) as? LibrarySourceOutlineCellView
        )
        #expect(allTagsCell.textField?.stringValue == "全部标签")
        #expect(allTagsCell.countLabel.stringValue == "3")

        // Click #work -> sidebar stays on Tags list; right pane filters to work + design.
        let workTagItem = try #require(controller.sourceOutlineItemsByScopeIdentifier[controller.sourceOutlineIdentifier(for: .tag("work"))])
        let workRow = controller.sourceOutlineView.row(forItem: workTagItem)
        try #require(workRow >= 0)
        controller.sourceOutlineView.selectRowIndexes(IndexSet(integer: workRow), byExtendingSelection: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()

        #expect(controller.selectedScope == .tag("work"))
        #expect(controller.sidebarPresentation == .tags)
        #expect(controller.isShowingSidebarTree)
        #expect(controller.sidebarLibraryTitle.stringValue == "标签")
        #expect(controller.sourceOutlineRootItems.map(\.identifier) == ["group:tags"])
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.waterfallContainerView?.titleLabel.stringValue == "#work")
        #expect(Set(controller.notes.map(\.url.standardizedFileURL)) == Set([workURL, designURL].map(\.standardizedFileURL)))

        // Click #life -> sidebar stays on Tags list; right pane filters to life only.
        let lifeTagItem = try #require(controller.sourceOutlineItemsByScopeIdentifier[controller.sourceOutlineIdentifier(for: .tag("life"))])
        let lifeRow = controller.sourceOutlineView.row(forItem: lifeTagItem)
        try #require(lifeRow >= 0)
        controller.sourceOutlineView.selectRowIndexes(IndexSet(integer: lifeRow), byExtendingSelection: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()

        #expect(controller.selectedScope == .tag("life"))
        #expect(controller.sidebarPresentation == .tags)
        #expect(controller.isShowingSidebarTree)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.waterfallContainerView?.titleLabel.stringValue == "#life")
        #expect(controller.notes.map(\.url.standardizedFileURL) == [lifeURL.standardizedFileURL])

        // Re-clicking active #life resets to 全部标签 (all tagged notes).
        controller.handleSourceOutlineRowClick(at: lifeRow)
        #expect(controller.selectedScope == .all)
        #expect(controller.sidebarPresentation == .tags)
        #expect(controller.isShowingSidebarTree)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.waterfallContainerView?.titleLabel.stringValue == "全部标签")
        #expect(Set(controller.notes.map(\.url.standardizedFileURL)) == Set([workURL, designURL, lifeURL].map(\.standardizedFileURL)))

        // Select #work, open a card -> Editor opens while Tag sidebar stays intact; clicking #life returns to filtered cards.
        controller.sourceOutlineView.selectRowIndexes(IndexSet(integer: workRow), byExtendingSelection: false)
        controller.openWaterfallNoteInEditor(at: workURL)
        #expect(controller.isViewingNoteFromWaterfall)
        #expect(!controller.isShowingWaterfallCanvas)
        #expect(controller.sidebarPresentation == .tags)
        #expect(controller.isShowingSidebarTree)
        #expect(controller.sourceOutlineRootItems.map(\.identifier) == ["group:tags"])

        // Re-clicking active #work from editor returns to #work cards.
        controller.handleSourceOutlineRowClick(at: workRow)
        #expect(!controller.isViewingNoteFromWaterfall)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.selectedScope == .tag("work"))

        // Open card again, then select #life -> returns directly to #life cards.
        controller.openWaterfallNoteInEditor(at: workURL)
        #expect(!controller.isShowingWaterfallCanvas)
        controller.sourceOutlineView.selectRowIndexes(IndexSet(integer: lifeRow), byExtendingSelection: false)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.selectedScope == .tag("life"))
        #expect(controller.sidebarPresentation == .tags)

        // Clicking 全部标签 row explicitly resets to all tagged notes.
        controller.sourceOutlineView.selectRowIndexes(IndexSet(integer: allTagsRow), byExtendingSelection: false)
        #expect(controller.selectedScope == .all)
        #expect(controller.waterfallContainerView?.titleLabel.stringValue == "全部标签")

        // Inline Waterfall search + opening a card keeps Tag sidebar tree intact.
        controller.waterfallContainerView?.onSearchTextChanged?("Work")
        controller.openWaterfallNoteInEditor(at: workURL)
        #expect(controller.isUsingWaterfallInlineSearch)
        #expect(!controller.isShowingWaterfallCanvas)
        #expect(controller.sidebarPresentation == .tags)
        #expect(controller.isShowingSidebarTree)
        #expect(controller.clearSearchFromKeyboard())
    }

    // MARK: - Req #2: Pure Monochrome Waterfall & Smart Category Chips

    @Test func waterfallCardsAndCategoryChipsAreStrictlyMonochromeWithZeroColoredDots() async throws {
        let (root, suite, defaults, store) = try makeFixture(prefix: "req2-monochrome-waterfall")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }

        let workURL = try store.saveNewNote(title: "产品架构评审", body: "系统接口与性能优化方案")
        _ = try store.saveNewNote(title: "深度阅读笔记", body: "论文精读与知识方法论总结")
        _ = try store.saveNewNote(title: "跑步训练计划", body: "健康睡眠习惯与本周运动记录")
        store.setLibraryNotePinned(true, at: workURL)

        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        controller.showWindowAndFocus()
        controller.showNotesStream()
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.window?.displayIfNeeded()

        let container = try #require(controller.waterfallContainerView)
        #expect(container.visibleCategoryChips.count > 1)
        for chip in container.visibleCategoryChips {
            #expect(!chip.attributedTitle.string.contains("●"))
        }

        let gallery = controller.galleryCollectionView
        let workIndexPath = try #require(controller.galleryIndexPath(for: workURL.standardizedFileURL.path))
        let previousEditor = controller.selectedURL
        let previousHistoryCount = controller.pageBackStack.count
        gallery.selectionIndexPaths = [workIndexPath]
        controller.collectionView(gallery, didSelectItemsAt: [workIndexPath])
        controller.window?.contentView?.layoutSubtreeIfNeeded()

        #expect(controller.selectedURL == previousEditor)
        #expect(controller.pageBackStack.count == previousHistoryCount)
        #expect(controller.currentLibraryPage.url?.standardizedFileURL == workURL.standardizedFileURL)
        let item = try #require(gallery.item(at: workIndexPath) as? LibraryGalleryItem)
        // Zero 6x6 colored dot subviews inside card.
        let dotCandidates = item.previewSurface.allSubviews.filter { subview in
            let isSmallCircle = subview.layer?.cornerRadius == 3
                && subview.bounds.width <= 8 && subview.bounds.height <= 8
                && !(subview is NSImageView) && !(subview is NSTextField)
            return isSmallCircle
        }
        #expect(dotCandidates.isEmpty)
        #expect(item.isSelected)
        #expect(item.previewSurface.layer?.borderWidth == 0)
        let titlePoint = item.titleLabel.convert(NSPoint(x: 2, y: 2), to: item.view.superview)
        let titleHit = try #require(item.view.hitTest(titlePoint))
        #expect(titleHit.acceptsFirstMouse(for: nil))
        item.openHoverButton.isHidden = false
        let buttonPoint = item.openHoverButton.convert(NSPoint(x: 8, y: 8), to: item.view.superview)
        #expect(item.view.hitTest(buttonPoint) === item.openHoverButton)
        item.openHoverButton.isHidden = true
        let selectedFill = try #require(item.previewSurface.layer?.backgroundColor)
        #expect(isMonochrome(selectedFill))
        item.isSelected = false
        let idleFill = item.previewSurface.layer?.backgroundColor
        #expect(idleFill != selectedFill)
        item.isPointerDown = true
        #expect(item.previewSurface.layer?.backgroundColor == selectedFill)
        #expect(item.previewSurface.layer?.animation(forKey: "backgroundColor") == nil)
        item.isPointerDown = false
        #expect(item.previewSurface.layer?.backgroundColor == idleFill)
        item.isSelected = true
        #expect(isMonochrome(item.pinBadgeView.contentTintColor))
    }

    @Test func galleryDoubleClickEditsInPlaceAndRestoresTheList() async throws {
        let (root, suite, defaults, store) = try makeFixture(prefix: "gallery-inline")
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        for index in 0..<12 {
            _ = try store.saveNewNote(title: "项目记录 \(index)", body: "本周进展与**后续计划**。", tags: ["工作"])
        }
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close() }
        controller.showWindowAndFocus()
        controller.showNotesStream()
        await controller.waitForActiveNoteLoadForLibrary()
        let window = try #require(controller.window)
        window.contentView?.layoutSubtreeIfNeeded()
        let grid = controller.galleryCollectionView
        let path = IndexPath(item: 1, section: 0)
        let note = try #require(controller.galleryNote(at: path))
        let frame = try #require(grid.collectionViewLayout?.layoutAttributesForItem(at: path)?.frame)
        let preview = try #require((grid.item(at: path) as? LibraryGalleryItem)?.previewTextLabel)
        let history = controller.pageBackStack.count
        let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
            location: preview.convert(NSPoint(x: 4, y: preview.bounds.midY), to: nil),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 2, pressure: 1))
        window.sendEvent(event)
        await controller.waitForActiveNoteLoadForLibrary()
        window.contentView?.layoutSubtreeIfNeeded()
        let host = try #require(controller.galleryEditor)
        #expect(controller.isShowingWaterfallCanvas && controller.pageBackStack.count == history)
        #expect(controller.editorTextView.isDescendant(of: host))
        #expect(window.firstResponder === controller.editorTextView)
        #expect(host.frame.height > frame.height)
        #expect(controller.editorTextView.string.contains(note.title))
        #expect(controller.editorTextView.selectedRange().location == controller.editorTextView.string.utf16.count)
        controller.editorTextView.insertText(" 已完成", replacementRange: controller.editorTextView.selectedRange())
        #expect(controller.isDirty)
        controller.autosaveCurrentNote()
        controller.drainBackgroundAutosaves()
        #expect(controller.galleryEditor === host)
        host.doneButton.performClick(nil)
        #expect(controller.galleryEditor == nil && controller.isShowingWaterfallCanvas)
        #expect(controller.editorStackView?.superview === controller.regularEditorView)
        #expect(controller.pageBackStack.count == history)
        let saved = try store.loadNote(at: note.url)
        #expect(saved.body.contains("已完成") && saved.body.contains("**后续计划**"))
        #expect(saved.tags.contains("工作"))
        #expect(controller.gallerySections.flatMap(\.notes).contains { $0.url == note.url && $0.snippet.contains("已完成") })
        let anotherPath = IndexPath(item: 4, section: 0)
        grid.scrollToItems(at: [anotherPath], scrollPosition: .centeredVertically)
        let origin = grid.visibleRect.origin
        controller.beginGalleryEdit(at: anotherPath)
        await controller.waitForActiveNoteLoadForLibrary()
        #expect(controller.galleryEditor != nil)
        let oldTitle = try #require(controller.galleryNote(at: anotherPath)?.title)
        #expect(controller.editorTextView.selectedRange().location == oldTitle.utf16.count)
        controller.editorTextView.insertText(" 更新", replacementRange: controller.editorTextView.selectedRange())
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        window.sendEvent(escape)
        #expect(controller.galleryEditor == nil && controller.isShowingWaterfallCanvas)
        #expect(abs(grid.visibleRect.origin.y - origin.y) <= 1)
        let renamed = try #require(controller.selectedURL)
        #expect(try store.loadNote(at: renamed).title == oldTitle + " 更新")
        grid.scroll(.zero)
        controller.beginGalleryEdit(at: IndexPath(item: 0, section: 0))
        await controller.waitForActiveNoteLoadForLibrary()
        #expect(controller.galleryEditor != nil)
        let next = try #require(grid.collectionViewLayout?.layoutAttributesForItem(at: path)?.frame)
        let outside = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
            location: grid.convert(NSPoint(x: next.midX, y: next.midY), to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        window.sendEvent(outside)
        #expect(controller.galleryEditor == nil && grid.selectionIndexPaths == [path])
        controller.openWaterfallNoteInEditor(at: note.url)
        #expect(!controller.isShowingWaterfallCanvas && controller.editorStackView?.isHidden == false)
    }

    @Test func galleryHeightCacheTracksWidthContentAndImageSlotAcrossFilters() throws {
        let root = URL(fileURLWithPath: "/fixture")
        let date = Date()
        var cache = LibraryGalleryHeightCache()
        var notes = (0..<150).map { i in
            NoteSearchResult(url: root.appendingPathComponent("\(i).md"), title: "标题 \(i)",
                snippet: String(repeating: "中文正文内容", count: i % 12), modifiedAt: date)
        }
        let initial = cache.heights(for: notes, width: 680)
        #expect(cache.heights(for: [notes[10], notes[0]], width: 680) == [initial[10], initial[0]])
        let narrow = cache.heights(for: notes, width: 240)
        #expect(narrow[10] > initial[10])
        notes[0] = NoteSearchResult(url: notes[0].url, title: notes[0].title, snippet: "新增摘要", modifiedAt: date)
        notes[1] = NoteSearchResult(url: notes[1].url, title: notes[1].title, snippet: notes[1].snippet,
            modifiedAt: date, thumbnailURL: root.appendingPathComponent("image.png"))
        let edited = cache.heights(for: notes, width: 240)
        #expect(edited[0] > narrow[0] && edited[1] > narrow[1])
        #expect(edited.dropFirst(2) == narrow.dropFirst(2))
    }

    // MARK: - Req #3: Distinct Workspace Transitions Across Left Rail

    @Test func railSectionsProduceDistinctWorkspaceLayoutsAndDirectoryInteractions() async throws {
        let (root, suite, defaults, store) = try makeFixture(prefix: "req3-rail-transitions")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }

        let projectsFolder = try store.createFolder(named: "Projects")
        let projNoteURL = try store.saveNewNote(title: "Project Alpha", body: "Folder note", in: projectsFolder)
        let taggedNoteURL = try store.saveNewNote(title: "Tagged Root", body: "Root body", tags: ["work"])
        _ = try store.saveNewNote(title: "Untagged Root", body: "Scratchpad")

        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        controller.showWindowAndFocus()
        controller.loadSourceFoldersForLibrary()
        for _ in 0..<200 where !controller.sourceTagNames.contains("work") {
            try await Task.sleep(for: .milliseconds(10))
        }

        let rail = try #require(controller.navigationRail)
        let toolbar = try #require(controller.window?.toolbar)
        let switcherItem = try #require(toolbar.items.first {
            $0.itemIdentifier == LibraryWindowController.viewModeSwitcherToolbarItemIdentifier
        })
        let tabsItem = try #require(toolbar.items.first {
            $0.itemIdentifier == LibraryWindowController.documentTabsToolbarItemIdentifier
        })

        // 1. 总览: Overview MindMap/Outline, sidebar collapsed, switcher hidden.
        try #require(rail.buttons.first { $0.0 == "总览" }?.1).performClick(nil)
        #expect(controller.isShowingOverview)
        #expect(!controller.isSourceListVisibleForLibrary)
        #expect(switcherItem.isHidden)

        // 2. 笔记: Full-bleed Waterfall stream with Smart Category Chips, switcher visible.
        try #require(rail.buttons.first { $0.0 == "笔记" }?.1).performClick(nil)
        #expect(!controller.isShowingOverview)
        #expect(controller.sidebarPresentation == .list)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(!controller.isSourceListVisibleForLibrary)
        #expect(!switcherItem.isHidden)
        #expect(tabsItem.isHidden)
        #expect(controller.waterfallContainerView?.titleLabel.stringValue == "笔记")

        // 3. 目录: Visible Folder Tree + Markdown Editor + Document Tabs, switcher hidden.
        try #require(rail.buttons.first { $0.0 == "目录" }?.1).performClick(nil)
        #expect(!controller.isShowingOverview)
        #expect(controller.sidebarPresentation == .tree)
        #expect(controller.isSourceListVisibleForLibrary)
        #expect(controller.isShowingSidebarTree)
        #expect(!controller.isShowingWaterfallCanvas)
        #expect(controller.isViewingNoteFromWaterfall)
        #expect(!tabsItem.isHidden)
        #expect(switcherItem.isHidden)

        // Clicking a folder in 目录 shows Folder-Scoped Monochrome Cards Grid without smart category chips.
        let folderItem = try #require(controller.sourceOutlineItemsByScopeIdentifier[
            controller.sourceOutlineIdentifier(for: .folder(projectsFolder))
        ])
        controller.sourceOutlineView.expandItem(folderItem.parent)
        let folderRow = controller.sourceOutlineView.row(forItem: folderItem)
        try #require(folderRow >= 0)
        controller.sourceOutlineView.selectRowIndexes(IndexSet(integer: folderRow), byExtendingSelection: false)
        #expect(controller.selectedScope == .folder(projectsFolder))
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.notes.map(\.url.standardizedFileURL) == [projNoteURL.standardizedFileURL])
        #expect(controller.waterfallContainerView?.titleLabel.stringValue == "Projects")
        #expect(controller.waterfallContainerView?.visibleCategoryChips.isEmpty == true)

        // Clicking a note in 目录 tree opens Markdown Editor immediately.
        controller.sourceOutlineView.expandItem(folderItem)
        let noteItem = try #require(controller.sourceOutlineItemsByIdentifier["note:\(projNoteURL.standardizedFileURL.path)"])
        let noteRow = controller.sourceOutlineView.row(forItem: noteItem)
        try #require(noteRow >= 0)
        controller.sourceOutlineView.selectRowIndexes(IndexSet(integer: noteRow), byExtendingSelection: false)
        #expect(!controller.isShowingWaterfallCanvas)
        #expect(controller.isViewingNoteFromWaterfall)
        #expect(controller.selectedMarkdownFileURLForLibrary()?.standardizedFileURL == projNoteURL.standardizedFileURL)

        // Clicking the same folder from Editor pushes Editor to Back stack (not Waterfall) and returns to Folder Grid.
        controller.handleSourceOutlineRowClick(at: folderRow)
        #expect(!controller.isShowingWaterfallCanvas)
        controller.sourceOutlineView.selectRowIndexes(IndexSet(integer: folderRow), byExtendingSelection: false)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.pageBackStack.last?.showingWaterfallCanvas == false)
        controller.navigateLibraryBack()
        #expect(!controller.isShowingWaterfallCanvas)
        #expect(controller.selectedMarkdownFileURLForLibrary()?.standardizedFileURL == projNoteURL.standardizedFileURL)

        // 4. 标签: Persistent Tag sidebar + Tag-Filtered Monochrome Cards Grid, switcher hidden.
        try #require(rail.buttons.first { $0.0 == "标签" }?.1).performClick(nil)
        #expect(controller.sidebarPresentation == .tags)
        #expect(controller.isSourceListVisibleForLibrary)
        #expect(controller.isShowingSidebarTree)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(switcherItem.isHidden)
        #expect(controller.waterfallContainerView?.titleLabel.stringValue == "全部标签")
        #expect(controller.waterfallContainerView?.visibleCategoryChips.isEmpty == true)
        #expect(controller.notes.map(\.url.standardizedFileURL) == [taggedNoteURL.standardizedFileURL])
    }

    // MARK: - Req #4: MudsUI Icon & Chrome Harmony

    @Test func chromeControlsFollowUniformMudsUISizingWithoutTeleportingToggle() async throws {
        let (root, suite, defaults, store) = try makeFixture(prefix: "req4-mudsui-chrome")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        _ = try store.saveNewNote(title: "Chrome Seed", body: "Check uniform heights")

        let controller = LibraryWindowController(
            noteStore: store,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        controller.showWindowAndFocus()
        controller.showNotesStream()
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()

        let allViews = (window.contentView?.superview ?? window.contentView)?.allSubviews ?? []
        #expect(!allViews.contains { $0.identifier?.rawValue == "LibrarySidebarWaterfallToggle" })

        let waterfall = try #require(controller.waterfallContainerView)
        #expect(!waterfall.allSubviews.contains { $0 is LibraryViewModeSwitcher })
        #expect(waterfall.searchContainer.frame.height == 28)
        #expect(waterfall.newNoteButton.frame.height == 28)
        // Repeated hover / color refreshes must never accumulate extra leading spaces on WaterfallPrimaryButton.
        waterfall.newNoteButton.setPointerHovered(true)
        waterfall.newNoteButton.setPointerHovered(false)
        waterfall.updateColors()
        waterfall.newNoteButton.setPointerHovered(true)
        waterfall.updateColors()
        waterfall.newNoteButton.setPointerHovered(false)
        #expect(waterfall.newNoteButton.attributedTitle.string == " 新建")

        let back = try #require(controller.pageBackButton)
        let forward = try #require(controller.pageForwardButton)
        let sidebarToggle = try #require(controller.sidebarToggleButton)
        for navButton in [back, forward, sidebarToggle] {
            #expect(navButton.frame.width == 28)
            #expect(navButton.frame.height == 28)
        }
        #expect(controller.toolbarViewModeSwitcher.frame.width == 64)
        #expect(controller.toolbarViewModeSwitcher.frame.height == 28)

        // Reveal sidebar in List mode to measure sidebar header controls.
        controller.setNoteListViewModeForLibrary(.list)
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        let sidebarSearch = try #require(controller.sidebarSearchButton)
        let sidebarNewNote = try #require(window.contentView?.allSubviews.compactMap { $0 as? SidebarNewNoteButton }.first)
        #expect(sidebarSearch.frame.width == 28)
        #expect(sidebarSearch.frame.height == 28)
        #expect(sidebarNewNote.frame.width == 28)
        #expect(sidebarNewNote.frame.height == 28)

        controller.focusSearchForLibrary(prefersSidebarField: true)
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(controller.searchField.frame.height == 28)

        let rail = try #require(controller.navigationRail)
        for (_, button) in rail.buttons {
            #expect(button.frame.width == 34)
            #expect(button.frame.height == 34)
        }
    }

    // MARK: - Req #5: Stationary [瀑布流 | 列表] View Mode Switcher Coordinates

    @Test(arguments: [NSSize(width: 921, height: 613), NSSize(width: 1100, height: 700)])
    func notesViewModeSwitcherStaysAtExactSameWindowCoordinatesAcrossToggles(windowSize: NSSize) async throws {
        let (root, suite, defaults, store) = try makeFixture(prefix: "req5-fixed-switcher")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let firstURL = try store.saveNewNote(title: "Alpha Note", body: "First note body")
        _ = try store.saveNewNote(title: "Beta Note", body: "Second note body")

        let controller = LibraryWindowController(
            noteStore: store,
            fixtureWindowSize: windowSize,
            onOpenInSeparateWindow: { _ in },
            onSave: { _ in },
            onClose: {}
        )
        defer { controller.close() }
        controller.showWindowAndFocus()
        let window = try #require(controller.window)
        window.setContentSize(windowSize)
        controller.showNotesStream()
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()

        let switcher = controller.toolbarViewModeSwitcher
        try #require(switcher.window === window)
        let waterfallFrame = switcher.convert(switcher.bounds, to: nil)
        #expect(waterfallFrame.width == 64)
        #expect(waterfallFrame.height == 28)

        func expectStationary(_ frame: NSRect, label: String) {
            #expect(abs(frame.minX - waterfallFrame.minX) < 1.0, "\(label) minX drifted: \(frame.minX) vs \(waterfallFrame.minX)")
            #expect(abs(frame.minY - waterfallFrame.minY) < 1.0, "\(label) minY drifted: \(frame.minY) vs \(waterfallFrame.minY)")
            #expect(abs(frame.width - waterfallFrame.width) < 1.0, "\(label) width drifted: \(frame.width) vs \(waterfallFrame.width)")
            #expect(abs(frame.height - waterfallFrame.height) < 1.0, "\(label) height drifted: \(frame.height) vs \(waterfallFrame.height)")
        }

        // 1. Waterfall -> List
        switcher.listButton.performClick(nil)
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(controller.noteListViewMode == .list)
        #expect(!controller.isShowingWaterfallCanvas)
        #expect(controller.isSourceListVisibleForLibrary)
        expectStationary(switcher.convert(switcher.bounds, to: nil), label: "list-mode")

        // 2. List -> Waterfall
        switcher.waterfallButton.performClick(nil)
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(controller.noteListViewMode == .gallery)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(!controller.isSourceListVisibleForLibrary)
        expectStationary(switcher.convert(switcher.bounds, to: nil), label: "waterfall-return")

        // 3. Open note from Waterfall -> Editor (isViewingNoteFromWaterfall == true)
        controller.openWaterfallNoteInEditor(at: firstURL)
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(controller.isViewingNoteFromWaterfall)
        #expect(!controller.isShowingWaterfallCanvas)
        expectStationary(switcher.convert(switcher.bounds, to: nil), label: "waterfall-opened-note")

        // 4. Click 瀑布流 button while viewing opened note -> returns to Waterfall at exact same coordinates
        switcher.waterfallButton.performClick(nil)
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(!controller.isViewingNoteFromWaterfall)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(!controller.isSourceListVisibleForLibrary)
        expectStationary(switcher.convert(switcher.bounds, to: nil), label: "waterfall-from-opened-note")
    }
}
