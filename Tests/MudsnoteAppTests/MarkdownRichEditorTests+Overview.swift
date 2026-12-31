import AppKit
import Foundation
import Testing
@testable import Mudsnote
@testable import MudsnoteCore

extension MarkdownRichEditorTests {
    @Test func sidebarNavigationKeepsCachedContentResponsive() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.sidebar-performance." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        for index in 0..<80 {
            _ = try store.saveNewNote(title: "Note \(index)", body: "Cached navigation fixture", tags: ["Tag \(index % 8)"],
                in: store.notesDirectory.appendingPathComponent("Folder \(index % 8)"))
        }
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus()
        controller.loadSourceFoldersForLibrary()
        for _ in 0..<200 where !controller.sourceTagsLoaded || controller.isLoadingInitialNote { try await Task.sleep(for: .milliseconds(10)) }
        var results: [LibrarySidebarPresentation: [Double]] = [:]
        for _ in 0..<3 {
            for (mode, scope) in [(LibrarySidebarPresentation.tree, LibraryScope.all), (.tags, .all), (.list, .recent)] {
                let selected = controller.selectedURL
                let started = ProcessInfo.processInfo.systemUptime
                controller.showLibraryNavigationPage(mode, scope: scope)
                controller.window?.contentView?.layoutSubtreeIfNeeded()
                results[mode, default: []].append((ProcessInfo.processInfo.systemUptime - started) * 1000)
                #expect(controller.selectedURL == selected)
                let historyCount = controller.pageBackStack.count
                controller.showLibraryNavigationPage(mode, scope: scope)
                #expect(controller.pageBackStack.count == historyCount)
                await Task.yield()
            }
        }
        for (mode, values) in results {
            print("sidebar-navigation \(mode) notes=80 median_ms=\(values.sorted()[values.count / 2]) max_ms=\(values.max()!)")
            #expect(values.sorted()[values.count / 2] < 60)
        }
        let selected = try #require(controller.sourceCountSnapshot.first { $0.url == controller.selectedURL })
        controller.showInitialNoteLoadingShell(for: selected)
        controller.showLibraryNavigationPage(.tree, scope: .all)
        for _ in 0..<100 where controller.isLoadingInitialNote { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!controller.isLoadingInitialNote)
        #expect(controller.editorTextView.string.contains("Cached navigation fixture"))
        controller.setNoteListViewModeForLibrary(.gallery)
        #expect(controller.activateSourceScope(.folder(store.notesDirectory.appendingPathComponent("Folder 0"))))
        #expect(controller.notes.count == 10)
        controller.showLibraryNavigationPage(.tree, scope: .all)
        #expect(controller.notes.count == 80)
        controller.setNoteListViewModeForLibrary(.list)
        let discarded = try store.saveNewNote(title: "Discarded", body: "Keep in Trash")
        let trashedURL = try store.trashNote(at: discarded)
        let trashed = NoteSearchResult(url: trashedURL, title: "Discarded", snippet: "Keep in Trash", modifiedAt: Date())
        controller.selectedScope = .trash
        controller.loadNoteSynchronously(trashed)
        #expect(!controller.editorTextView.isEditable)
        controller.showLibraryNavigationPage(.tags, scope: .all)
        for _ in 0..<100 where controller.isLoadingInitialNote { try await Task.sleep(for: .milliseconds(10)) }
        #expect(controller.selectedURL != trashedURL && controller.editorTextView.isEditable)
        #expect(try store.loadNote(at: trashedURL).body == "Keep in Trash")
    }

    @Test func overviewNavigationDestinationsFilterTagsAndRestoreSidebar() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.sidebar-destinations." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        let work = try store.saveNewNote(title: "Work", body: "Original", tags: ["work"])
        _ = try store.saveNewNote(title: "Life", body: "Other", tags: ["life"])
        store.libraryTagsSectionCollapsed = true
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(); controller.showOverview()
        #expect(!controller.isSourceListVisibleForLibrary)
        let rail = try #require(controller.navigationRail)
        #expect(rail.buttons.map(\.0) == ["总览", "笔记", "目录", "标签"])
        try #require(rail.buttons.first { $0.0 == "笔记" }?.1).performClick(nil)
        #expect(controller.selectedScope == .all && !controller.isShowingSidebarTree)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(!controller.isSourceListVisibleForLibrary)
        try #require(rail.buttons.first { $0.0 == "目录" }?.1).performClick(nil)
        #expect(controller.isShowingSidebarTree && controller.sidebarLibraryTitle.stringValue == "目录")
        #expect(!controller.isShowingWaterfallCanvas)
        #expect(controller.isViewingNoteFromWaterfall)
        #expect(controller.visibleSourceTitlesForLibrary().contains("收藏"))
        #expect(!controller.sourceOutlineRootItems.map(\.identifier).contains("group:tags"))
        try #require(rail.buttons.first { $0.0 == "标签" }?.1).performClick(nil)
        for _ in 0..<100 where !controller.sourceTagNames.contains("work") { try await Task.sleep(for: .milliseconds(10)) }
        #expect(controller.sidebarLibraryTitle.stringValue == "标签")
        #expect(controller.sourceOutlineRootItems.map(\.identifier) == ["group:tags"])
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.waterfallContainerView?.titleLabel.stringValue == "全部标签")
        let tag = try #require(controller.sourceOutlineItemsByScopeIdentifier[controller.sourceOutlineIdentifier(for: .tag("work"))])
        let row = controller.sourceOutlineView.row(forItem: tag)
        try #require(row >= 0)
        controller.isSynchronizingSourceOutlineSelection = true
        controller.sourceOutlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        controller.isSynchronizingSourceOutlineSelection = false
        controller.commitCurrentSourceOutlineSelection()
        #expect(controller.selectedScope == .tag("work"))
        #expect(controller.sidebarPresentation == .tags)
        #expect(controller.isShowingSidebarTree)
        #expect(controller.sidebarLibraryTitle.stringValue == "标签")
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.waterfallContainerView?.titleLabel.stringValue == "#work")
        #expect(controller.notes.map(\.url) == [work])
        for _ in 0..<100 where controller.isLoadingInitialNote { try await Task.sleep(for: .milliseconds(10)) }
        controller.navigateLibraryBack()
        #expect(controller.sidebarPresentation == .tags && controller.isShowingSidebarTree)
        #expect(controller.selectedScope == .all)
        #expect(controller.isShowingWaterfallCanvas)
        controller.navigateLibraryForward()
        #expect(controller.selectedScope == .tag("work") && controller.sidebarPresentation == .tags && controller.isShowingSidebarTree)
        #expect(controller.isShowingWaterfallCanvas)
        try #require(rail.buttons.first { $0.0 == "总览" }?.1).performClick(nil)
        #expect(controller.isShowingOverview && !controller.isSourceListVisibleForLibrary)
        controller.navigateLibraryBack()
        #expect(controller.isSourceListVisibleForLibrary && controller.selectedScope == .tag("work") && controller.sidebarPresentation == .tags && controller.isShowingSidebarTree)
    }

    @Test func overviewPersistsConnectionsAndKeepsOriginalNotes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root)
        var model = NoteOverview()
        let first = model.add(root.appendingPathComponent("a.md"), areaID: model.areas[0].id)
        let second = model.add(root.appendingPathComponent("b.md"))
        #expect(model.add(root.appendingPathComponent("a.md")) == first)
        model.connect(first, second); model.connect(second, first); model.connect(first, first)
        #expect(model.connections.count == 1)
        try store.saveOverview(model)
        #expect(try store.loadOverview() == model)
        model.remap(root.appendingPathComponent("a.md"), to: root.appendingPathComponent("renamed.md"))
        #expect(model.cards.first?.id == first)
        model.removeCard(second)
        #expect(model.connections.isEmpty)
        // Malformed metadata is reported rather than silently replaced.
        try Data("broken".utf8).write(to: root.appendingPathComponent("Overview-v1.json"))
        #expect(throws: (any Error).self) { try store.loadOverview() }
        #expect(try String(contentsOf: root.appendingPathComponent("Overview-v1.json"), encoding: .utf8) == "broken")
    }

    @Test func overviewOpensNoteInMainEditorAndPreservesOverviewStateOnReturn() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-open-main." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        let first = try store.saveNewNote(title: "First", body: "Original body")
        let second = try store.saveNewNote(title: "Second", body: "Second body")
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus()
        controller.showOverview()
        #expect(controller.isShowingOverview)
        let overview = try #require(controller.overviewView)
        let firstAreaID = try #require(controller.overviewState?.areas.first?.id)
        overview.focus(.area(firstAreaID))
        let firstID = try #require(controller.overviewState?.cards.first { $0.url == first }?.id)

        // Opening a card navigates cleanly into the full main editor without reparenting it into a card.
        controller.openOverviewCard(firstID)
        for _ in 0..<100 where controller.selectedURL != first || controller.isLoadingInitialNote {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!controller.isShowingOverview)
        #expect(controller.regularEditorView?.superview === controller.overviewHost)
        #expect(controller.regularEditorView?.isHidden == false)
        #expect(controller.selectedURL == first)

        controller.applyDocument(title: "First", body: "Edited in main editor 中文", tags: [])
        controller.markDirty()
        _ = try controller.saveCurrentNoteForLibrary()
        #expect(try store.loadNote(at: first).body == "Edited in main editor 中文")

        // Back button returns directly to Overview and restores the focused topic.
        controller.navigateLibraryBack()
        #expect(controller.isShowingOverview)
        #expect(overview.focusedRoot == .area(firstAreaID))

        // Forward returns to the edited note.
        controller.navigateLibraryForward()
        #expect(!controller.isShowingOverview)
        #expect(controller.selectedURL == first)

        // Opening a second card also keeps the editor hosted cleanly in OverviewContentHost.
        controller.showOverview()
        let secondID = try #require(controller.overviewState?.cards.first { $0.url == second }?.id)
        controller.openOverviewCard(secondID)
        for _ in 0..<100 where controller.selectedURL != second || controller.isLoadingInitialNote {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!controller.isShowingOverview)
        #expect(controller.selectedURL == second)
        #expect(controller.regularEditorView?.superview === controller.overviewHost)
        #expect(try store.loadOverview().cards.contains(where: { $0.id == firstID }))
    }

    @Test(arguments: ["rail", "toolbar", "command", "tab"])
    func ordinaryNewNoteLeavesOverviewWithoutAddingCard(entry: String) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.creation-routing." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        let original = try store.saveNewNote(title: "Original", body: "Before")
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus()
        controller.showOverview()
        let before = try store.loadOverview()
        switch entry {
        case "rail":
            let button = try #require(controller.window?.contentView?.allSubviews.compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "OverviewRail-square.and.pencil" })
            button.performClick(nil)
        case "toolbar": controller.newNotePressed()
        case "tab": controller.newDocumentTabPressed()
        default: controller.createNewNoteForLibrary()
        }
        #expect(!controller.isShowingOverview)
        #expect(controller.regularEditorView?.superview === controller.overviewHost)
        #expect(controller.regularEditorView?.isHidden == false)
        #expect(controller.editorTextView.string.isEmpty)
        #expect(try store.loadOverview() == before)
        controller.applyDocument(title: "Ordinary", body: "Full editor body", tags: [])
        controller.markDirty()
        let saved = try #require(try controller.saveCurrentNoteForLibrary())
        #expect(saved != original)
        #expect(try store.loadNote(at: saved).body == "Full editor body")
        #expect(try store.loadOverview() == before)
    }

    @Test func overviewNewNoteButtonCreatesLinkedNoteAndOpensMainEditor() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-new." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        _ = try store.saveNewNote(title: "Seed", body: "Unchanged")
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus()
        controller.showOverview()
        let overview = try #require(controller.overviewView)
        let targetAreaID = try #require(overview.state.areas.first?.id)
        _ = overview.select(.area(targetAreaID))
        let before = try store.loadOverview().cards.count

        overview.newNote.performClick(nil)
        for _ in 0..<100 where controller.isShowingOverview || controller.isLoadingInitialNote {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!controller.isShowingOverview)
        #expect(controller.regularEditorView?.superview === controller.overviewHost)
        let savedOverview = try store.loadOverview()
        #expect(savedOverview.cards.count == before + 1)
        let createdCard = try #require(savedOverview.cards.last)
        #expect(createdCard.areaID == targetAreaID)
        #expect(controller.selectedURL?.standardizedFileURL == createdCard.url.standardizedFileURL)
        #expect(controller.editorTextView.isEditable)

        // Navigating back returns cleanly to Overview where the new card is linked under the chosen area.
        controller.navigateLibraryBack()
        #expect(controller.isShowingOverview)
        #expect(overview.state.cards.contains { $0.id == createdCard.id })
    }

    @Test(arguments: [false, true]) func overviewPointerFeedbackDrawsAndClearsInAWindow(bordered: Bool) throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 250), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let button = OverviewActionButton("", symbol: "house", action: {})
        button.isBordered = bordered
        button.frame = NSRect(x: 10, y: 10, width: 36, height: 36)
        window.contentView?.addSubview(button)
        window.makeKeyAndOrderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        button.updateTrackingAreas()
        let enter = try #require(NSEvent.enterExitEvent(
            with: .mouseEntered,
            location: button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            trackingNumber: 0,
            userData: nil
        ))
        let outsideEnter = try #require(NSEvent.enterExitEvent(
            with: .mouseEntered,
            location: NSPoint(x: 200, y: 200),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 2,
            trackingNumber: 0,
            userData: nil
        ))
        let exit = try #require(NSEvent.enterExitEvent(
            with: .mouseExited,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            trackingNumber: 0,
            userData: nil
        ))
        func pixels() throws -> Data {
            window.displayIfNeeded()
            let bitmap = try #require(button.bitmapImageRepForCachingDisplay(in: button.bounds))
            button.cacheDisplay(in: button.bounds, to: bitmap)
            return try #require(bitmap.representation(using: .png, properties: [:]))
        }
        button.mouseExited(with: exit)
        let normal = try pixels()
        button.mouseEntered(with: enter)
        #expect(button.isPointerHovered)
        #expect(try pixels() != normal)
        button.mouseEntered(with: outsideEnter)
        #expect(!button.isPointerHovered)
        #expect(try pixels() == normal)
        button.mouseExited(with: exit)
        #expect(!button.isPointerHovered)
        #expect(try pixels() == normal)
    }

    @Test func codexShellNavigationKeepsOrdinaryPagesAndRestoresOverview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.codex-shell." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        _ = try store.saveNewNote(title: "Plan", body: "Original")
        let second = try store.saveNewNote(title: "Second", body: "Read me")
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(); controller.showOverview()
        controller.pageBackStack.removeAll(); controller.pageForwardStack.removeAll()
        let before = try store.loadOverview()
        let note = try #require(controller.sourceCountSnapshot.first(where: { $0.url == second }))
        controller.load(note: note)
        for _ in 0..<100 where controller.isLoadingInitialNote || controller.selectedURL != second { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!controller.isShowingOverview)
        #expect(try store.loadOverview() == before)
        controller.navigateLibraryBack()
        #expect(controller.isShowingOverview)
        controller.navigateLibraryForward()
        #expect(!controller.isShowingOverview)
        #expect(controller.selectedURL == second)
        #expect(controller.pageForwardStack.isEmpty)
        controller.showOverview()
        let overview = try #require(controller.overviewView)
        overview.setPresentation(.mindMap)
        for size in [NSSize(width: 896, height: 580), NSSize(width: 979, height: 728), NSSize(width: 1200, height: 800)] {
            controller.window?.setFrame(NSRect(origin: .zero, size: size), display: true)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            overview.layoutSubtreeIfNeeded()
            #expect(overview.mindMapView.scrollView.allowsMagnification)
            #expect(overview.mindMapView.canvas.bounds.width >= overview.mindMapView.scrollView.contentView.frame.width)
        }
        _ = controller.setSourceListVisibleForLibrary(false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        #expect(controller.navigationRail?.isHiddenOrHasHiddenAncestor == false)
        #expect(controller.sourceListView?.isHiddenOrHasHiddenAncestor == true)
        _ = controller.setSourceListVisibleForLibrary(true)
        let cell = try #require(controller.noteCell(for: note, tableView: controller.tableView) as? LibraryNoteCellView)
        #expect(cell.toolTip?.contains("Read me") == true)
        #expect(!cell.titleLabel.isHidden && !cell.snippetLabel.isHidden && !cell.metaLabel.isHidden)
    }

    @Test func codexShellComposeIconSharesHeadingAndStaysUnbordered() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.shell-controls." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        _ = try store.saveNewNote(title: "Fixture", body: "Synthetic only")
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(); controller.showOverview()
        let window = try #require(controller.window)
        let button = try #require(window.contentView?.allSubviews.compactMap { $0 as? SidebarNewNoteButton }.first)
        for size in [NSSize(width: 896, height: 580), NSSize(width: 979, height: 728)] {
            window.setFrame(NSRect(origin: .zero, size: size), display: true)
            window.contentView?.layoutSubtreeIfNeeded()
            button.layoutSubtreeIfNeeded()
            #expect(button.bounds.width == 28)
            #expect(button.title.isEmpty)
            #expect(button.subviews.count == 1)
            let heading = try #require(button.superview as? NSStackView)
            #expect(heading.arrangedSubviews.contains(controller.sidebarLibraryTitle))
            let point = button.convert(NSPoint(x: button.glyph.frame.midX, y: button.glyph.frame.midY), to: button.superview)
            #expect(button.hitTest(point) === button)
        }
        #expect(button.accessibilityLabel() == "新建笔记")
        let titleItem = try #require(window.toolbar?.items.first { $0.itemIdentifier == LibraryWindowController.pageTitleToolbarItemIdentifier })
        #expect(!titleItem.isBordered && titleItem.isEnabled && !titleItem.autovalidates)
        #expect(titleItem.view === controller.toolbarPageTitle)
        #expect(controller.toolbarPageTitle.bounds.width <= 160)
        #expect(controller.toolbarPageTitle.accessibilityRole() == .staticText)
        #expect(controller.toolbarPageTitle.accessibilityLabel() == "总览")
        let sidebar = try #require(controller.sourceListView)
        _ = controller.setSourceListVisibleForLibrary(true)
        let widthBeforeSearch = sidebar.frame.width
        let search = try #require(window.contentView?.allSubviews.compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "LibrarySidebarSearch" })
        search.performClick(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(abs(sidebar.frame.width - widthBeforeSearch) < 1)
        #expect(!controller.searchField.isHidden && !button.isHidden)
        #expect(!controller.isShowingOverview)
    }

    @Test func codexShellSidebarActionKeepsHoverAndActivation() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 238, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        var count = 0
        let button = SidebarNewNoteButton { count += 1 }
        button.frame = NSRect(x: 12, y: 30, width: 214, height: 32)
        window.contentView?.addSubview(button)
        window.makeKeyAndOrderFront(nil); window.contentView?.layoutSubtreeIfNeeded()
        button.performClick(nil)
        #expect(count == 1)
        let enter = try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        let exit = try #require(NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, trackingNumber: 0, userData: nil))
        func pixels() throws -> Data {
            window.displayIfNeeded()
            let bitmap = try #require(button.bitmapImageRepForCachingDisplay(in: button.bounds))
            button.cacheDisplay(in: button.bounds, to: bitmap)
            return try #require(bitmap.representation(using: .png, properties: [:]))
        }
        button.mouseExited(with: exit)
        let normal = try pixels()
        button.mouseEntered(with: enter)
        #expect(button.isPointerHovered)
        #expect(try pixels() != normal)
        button.mouseExited(with: exit)
        #expect(!button.isPointerHovered)
        #expect(try pixels() == normal)
    }

    @Test func overviewMapAndOutlineShareHierarchyAndCollapseWholeBranches() throws {
        var state = NoteOverview()
        let parent = state.areas[0].id
        var child = NoteOverview.Area(title: "项目", parentID: parent)
        child.details = "描述"
        state.areas.append(child)
        let assigned = state.add(URL(fileURLWithPath: "/fixture/Assigned.md"), areaID: child.id)
        let unassigned = state.add(URL(fileURLWithPath: "/fixture/Unassigned.md"))
        let index = OverviewContentIndex(state)
        #expect(index.outlineMarkdown(for: .area(child.id)) == "- 项目\n  描述\n  - Assigned")
        let tree = index.tree
        #expect(tree.ancestors(of: .card(assigned)) == [.area(child.id), .area(parent), .root])
        #expect(tree.ancestors(of: .card(unassigned)) == [.unassigned, .root])

        let map = OverviewMapLayout.make(index: index, structure: .right)
        let parentFrame = try #require(map.frames[.area(parent)])
        let childFrame = try #require(map.frames[.area(child.id)])
        let noteFrame = try #require(map.frames[.card(assigned)])
        #expect(parentFrame.maxX <= childFrame.minX && childFrame.maxX <= noteFrame.minX)

        let incoming = try #require(map.edges.first { $0.childID == .area(child.id) })
        let outgoing = try #require(map.edges.first { $0.childID == .card(assigned) })
        let topic = try #require(map.nodes.first { $0.id == .area(child.id) })
        #expect(incoming.start.y == parentFrame.midY)
        #expect(incoming.end.y == childFrame.maxY - 2)
        #expect(incoming.end.y == outgoing.start.y)
        #expect(topic.foldBadgeRect.midY == outgoing.start.y)
        #expect(outgoing.end.y == noteFrame.maxY - 2)

        let folded = OverviewMapLayout.make(index: index, collapsed: [.area(parent)], structure: .right)
        #expect(folded.frames[.area(parent)] != nil)
        #expect(folded.frames[.area(child.id)] == nil && folded.frames[.card(assigned)] == nil)
        #expect(folded.frames[.card(unassigned)] != nil)
        let frames = Array(folded.frames.values)
        for i in frames.indices {
            #expect(frames[i].minX >= 0 && frames[i].minY >= 0)
            #expect(frames[i].maxX <= folded.canvasSize.width && frames[i].maxY <= folded.canvasSize.height)
            for j in frames.indices where j > i { #expect(!frames[i].intersects(frames[j])) }
        }

        // Imported cycles and missing parents remain visible without mutating persisted metadata.
        state.areas[0].parentID = child.id
        state.areas[1].parentID = UUID()
        let recovered = OverviewMapLayout.make(index: OverviewContentIndex(state), structure: .right)
        #expect(recovered.nodes.filter { $0.id.isArea }.count == state.areas.count)
        #expect(recovered.nodes.filter { $0.id.isCard }.count == state.cards.count)
    }

    @Test func overviewSwitchAndFoldPreserveStateAndSidebarPreferences() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-modes." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        store.librarySourceListVisible = true
        store.librarySidebarPresentationRawValue = LibrarySidebarPresentation.tree.rawValue
        let url = try store.saveNewNote(title: "Plan", body: "Original")
        var model = NoteOverview()
        let area = model.areas[0].id
        let id = model.add(url, areaID: area)
        model.seeded = true
        try store.saveOverview(model)
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(); controller.showOverview()
        let overview = try #require(controller.overviewView)

        // Entering Overview must NOT overwrite persisted sidebar preferences.
        #expect(store.librarySourceListVisible == true)
        #expect(store.librarySidebarPresentationRawValue == LibrarySidebarPresentation.tree.rawValue)

        overview.setPresentation(.outline)
        #expect(overview.presentation == .outline && overview.presentationButton.accessibilityLabel() == "切换为思维导图")
        #expect(store.libraryOverviewModeRawValue == OverviewPresentation.outline.rawValue)
        #expect(!overview.outlineView.isHidden && overview.mindMapView.isHidden)

        overview.toggleBranch(.area(area))
        #expect(overview.collapsed.contains(.area(area)))
        #expect(store.libraryOverviewCollapsedNodes.contains(OverviewNodeID.area(area).dragString))
        #expect(!overview.outlineView.visibleNodeOrder().contains(.card(id)))

        let table = overview.outlineView.outlineView
        table.layoutSubtreeIfNeeded()
        let row = try #require(overview.outlineView.visibleNodeOrder().firstIndex(of: .area(area)))
        let cell = try #require(table.view(atColumn: 0, row: row, makeIfNecessary: true))
        let arrow = try #require(cell.subviews.first { $0.toolTip == "展开主题" })
        table.updateHoveredRow(-1)
        #expect(arrow.isHidden == !NSWorkspace.shared.isVoiceOverEnabled)
        let more = try #require(cell.subviews.first { $0.toolTip == "更多操作" })
        let marker = try #require(cell.subviews.first { $0.toolTip?.hasPrefix("进入「") == true })
        let before = overview.outlineView.editorFrame(for: .area(area), details: false)
        table.updateHoveredRow(row)
        cell.layoutSubtreeIfNeeded()
        #expect(!arrow.isHidden && !more.isHidden)
        #expect(more.frame.minX >= 0 && more.frame.maxX <= arrow.frame.minX)
        #expect(arrow.frame.maxX <= marker.frame.minX)
        #expect(overview.outlineView.editorFrame(for: .area(area), details: false) == before)
        let menu = overview.makeContextMenu(for: .area(area))
        #expect(menu.item(withTitle: "添加子主题") != nil)
        #expect(menu.item(withTitle: "复制主题大纲") != nil)
        table.updateHoveredRow(-1)
        #expect(more.isHidden == !NSWorkspace.shared.isVoiceOverEnabled)
        #expect(arrow.isHidden == !NSWorkspace.shared.isVoiceOverEnabled)

        overview.setPresentation(.mindMap)
        #expect(overview.presentation == .mindMap)
        #expect(store.libraryOverviewModeRawValue == OverviewPresentation.mindMap.rawValue)
        #expect(overview.plan?.frames[.card(id)] == nil)

        overview.toggleBranch(.area(area))
        #expect(!overview.collapsed.contains(.area(area)))
        #expect(overview.plan?.frames[.card(id)] != nil)
        #expect(try store.loadOverview() == model)
    }

    @Test func overviewSafeRemovalAndTrashDeletion() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-direct-delete." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        let safeRemoveURL = try store.saveNewNote(title: "Safe Remove", body: "Keep file on disk")
        let trashDeleteURL = try store.saveNewNote(title: "Direct Trash", body: "Move to trash")
        let keptNoteURL = try store.saveNewNote(title: "Keep Note", body: "Keep on disk")
        let topicDeleteNoteURL = try store.saveNewNote(title: "Topic Note", body: "Trash with topic")

        var model = NoteOverview(); model.areas = []; model.seeded = true
        let emptyArea = NoteOverview.Area(title: "空主题")
        let keepArea = NoteOverview.Area(title: "仅删主题")
        let trashArea = NoteOverview.Area(title: "连笔记删除")
        let trashChildArea = NoteOverview.Area(title: "子主题", parentID: trashArea.id)
        model.areas = [emptyArea, keepArea, trashArea, trashChildArea]
        let safeCardID = model.add(safeRemoveURL)
        let trashCardID = model.add(trashDeleteURL)
        let keptCardID = model.add(keptNoteURL, areaID: keepArea.id)
        let topicCardID = model.add(topicDeleteNoteURL, areaID: trashChildArea.id)
        try store.saveOverview(model)

        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(startsInOverview: true)
        let overview = try #require(controller.overviewView)

        // 1. Default removal removes ONLY from Overview, preserves file on disk, and supports Cmd+Z undo.
        overview.removeFromOverview(.card(safeCardID))
        #expect(FileManager.default.fileExists(atPath: safeRemoveURL.path))
        #expect(!overview.state.cards.contains { $0.id == safeCardID })
        overview.structuralUndo.undo()
        #expect(overview.state.cards.contains { $0.id == safeCardID })

        // 2. Explicit trash action moves file to Mudsnote Trash and removes card from Overview.
        #expect(controller.deleteOverviewCard(trashCardID))
        #expect(!FileManager.default.fileExists(atPath: trashDeleteURL.path))
        #expect(!overview.state.cards.contains { $0.id == trashCardID })
        #expect(store.listTrashedNotes(limit: 10).contains { $0.title == "Direct Trash" })

        // 3. Empty topic deletes immediately without alert and supports Cmd+Z undo.
        controller.confirmDeleteOverviewTopic(.area(emptyArea.id))
        #expect(!overview.state.areas.contains { $0.id == emptyArea.id })
        overview.structuralUndo.undo()
        #expect(overview.state.areas.contains { $0.id == emptyArea.id })

        // 4. Topic deletion keeping notes removes topic branch but preserves note file.
        #expect(controller.deleteOverviewTopic(.area(keepArea.id), deleteContainedNotes: false))
        #expect(!overview.state.areas.contains { $0.id == keepArea.id })
        #expect(!overview.state.cards.contains { $0.id == keptCardID })
        #expect(FileManager.default.fileExists(atPath: keptNoteURL.path))

        // 5. Topic deletion with notes moves descendant notes to Trash and removes entire branch.
        #expect(controller.deleteOverviewTopic(.area(trashArea.id), deleteContainedNotes: true))
        #expect(!overview.state.areas.contains { $0.id == trashArea.id || $0.id == trashChildArea.id })
        #expect(!overview.state.cards.contains { $0.id == topicCardID })
        #expect(!FileManager.default.fileExists(atPath: topicDeleteNoteURL.path))
        #expect(store.listTrashedNotes(limit: 10).contains { $0.title == "Topic Note" })
    }

    @Test func overviewSyncsFolderRenamesAndNoteMoves() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-vault-sync." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        let folderA = try store.createFolder(named: "FolderA")
        let folderB = try store.createFolder(named: "FolderB")
        let noteURL = try store.saveNewNote(title: "Tracked", body: "Content", in: folderA)

        var model = NoteOverview(); model.seeded = true
        let cardID = model.add(noteURL, areaID: model.areas[0].id)
        try store.saveOverview(model)

        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus()
        controller.loadSourceFoldersForLibrary()

        // Rename folder containing the linked note.
        let renamedFolder = try controller.renameLibraryFolder(at: folderA, to: "FolderRenamed")
        let expectedAfterRename = renamedFolder.appendingPathComponent(noteURL.lastPathComponent).standardizedFileURL
        #expect(try store.loadOverview().cards.first { $0.id == cardID }?.url.standardizedFileURL == expectedAfterRename)

        // Move the note into FolderB.
        let movedURLs = try controller.moveDraggedNotesForLibrary(at: [expectedAfterRename], to: folderB)
        let expectedAfterMove = try #require(movedURLs.first).standardizedFileURL
        #expect(try store.loadOverview().cards.first { $0.id == cardID }?.url.standardizedFileURL == expectedAfterMove)
    }

    @Test func overviewHidesDeletedNotesAcrossMindMapOutlineQuickFindAndRestoresFromTrash() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-hide-deleted." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")

        let liveURL = try store.saveNewNote(title: "Live Note", body: "Still on disk")
        let trashLaterURL = try store.saveNewNote(title: "Trash Later", body: "Will be deleted from library")
        let alreadyGoneAreaURL = store.notesDirectory.appendingPathComponent("2026-11-08-note-20261108-170221.md")
        let alreadyGoneUnassignedURL = store.notesDirectory.appendingPathComponent("2026-11-02-note-20261102-164121.md")

        var model = NoteOverview(); model.areas = []; model.seeded = true
        let activeArea = NoteOverview.Area(title: "工作")
        let ghostOnlyArea = NoteOverview.Area(title: "仅剩已删")
        model.areas = [activeArea, ghostOnlyArea]
        let liveCardID = model.add(liveURL, areaID: activeArea.id)
        let trashLaterCardID = model.add(trashLaterURL, areaID: activeArea.id)
        let goneAreaCardID = model.add(alreadyGoneAreaURL, areaID: ghostOnlyArea.id)
        let goneUnassignedCardID = model.add(alreadyGoneUnassignedURL)
        try store.saveOverview(model)

        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(startsInOverview: true)
        let overview = try #require(controller.overviewView)

        // 1. Pre-existing deleted cards are hidden in MindMap, Outline, stats, Quick Find, and empty `.unassigned` disappears.
        overview.setPresentation(.mindMap)
        #expect(overview.contentIndex.missingCardIDs == Set([goneAreaCardID, goneUnassignedCardID]))
        #expect(overview.plan?.frames[.card(liveCardID)] != nil)
        #expect(overview.plan?.frames[.card(trashLaterCardID)] != nil)
        #expect(overview.plan?.frames[.card(goneAreaCardID)] == nil)
        #expect(overview.plan?.frames[.card(goneUnassignedCardID)] == nil)
        #expect(overview.plan?.frames[.unassigned] == nil)
        #expect(overview.headerStatsLabel.stringValue == "2 主题 · 已关联 2 篇笔记")

        overview.presentQuickFind()
        overview.quickFindBar.field.stringValue = "170221"
        overview.quickFindBar.onQueryChanged?("170221")
        #expect(overview.quickFindBar.countLabel.stringValue == "0/0")
        #expect(overview.mindMapView.canvas.highlightedNodes.isEmpty)
        overview.dismissQuickFind()

        overview.setPresentation(.outline)
        let outlineNodes = overview.outlineView.visibleNodeOrder()
        #expect(outlineNodes.contains(.card(liveCardID)))
        #expect(outlineNodes.contains(.card(trashLaterCardID)))
        #expect(!outlineNodes.contains(.card(goneAreaCardID)))
        #expect(!outlineNodes.contains(.card(goneUnassignedCardID)))
        #expect(!outlineNodes.contains(.unassigned))

        // Viewing Overview must not silently mutate persisted metadata.
        #expect(try store.loadOverview() == model)

        // 2. Deleting a topic containing ONLY hidden missing cards succeeds without modal prompt and cleans up dangling cards.
        controller.confirmDeleteOverviewTopic(.area(ghostOnlyArea.id))
        #expect(!overview.state.areas.contains { $0.id == ghostOnlyArea.id })
        #expect(!overview.state.cards.contains { $0.id == goneAreaCardID })

        // 3. Trashing a live linked note from the Library hides it immediately in Overview (no stale existence cache).
        controller.showLibraryNavigationPage(.list, scope: .all)
        controller.setNoteListViewModeForLibrary(.list)
        let trashRow = try #require(controller.rowIndex(for: trashLaterURL.standardizedFileURL.path))
        controller.tableView.selectRowIndexes(IndexSet(integer: trashRow), byExtendingSelection: false)
        try controller.deleteSelectedNotesForLibrary()

        controller.showOverview()
        overview.setPresentation(.mindMap)
        #expect(overview.plan?.frames[.card(trashLaterCardID)] == nil)
        #expect(overview.plan?.frames[.card(liveCardID)] != nil)
        #expect(overview.headerStatsLabel.stringValue == "1 主题 · 已关联 1 篇笔记")

        // 4. Restoring the trashed note brings it back into Overview under its original topic.
        controller.showLibraryNavigationPage(.list, scope: .trash)
        controller.setNoteListViewModeForLibrary(.list)
        let trashedRow = try #require(controller.listRows.firstIndex(where: { $0.note != nil }))
        controller.tableView.selectRowIndexes(IndexSet(integer: trashedRow), byExtendingSelection: false)
        _ = try controller.restoreSelectedNoteForLibrary()

        controller.showOverview()
        #expect(overview.plan?.frames[.card(trashLaterCardID)] != nil)
        #expect(overview.headerStatsLabel.stringValue == "1 主题 · 已关联 2 篇笔记")

        // 5. Deleting ALL remaining notes via background deletion hides them even when sourceCountSnapshot becomes empty.
        controller.showLibraryNavigationPage(.list, scope: .all)
        controller.setNoteListViewModeForLibrary(.list)
        let allNoteRows = IndexSet(controller.listRows.indices.filter { controller.listRows[$0].note != nil })
        #expect(allNoteRows.count == 2)
        controller.tableView.selectRowIndexes(allNoteRows, byExtendingSelection: false)
        #expect(controller.selectedMarkdownFileURLsForLibrary().count == 2)
        try controller.deleteSelectedNotesInBackgroundForLibrary()
        await controller.waitForBackgroundDeletionsForLibrary()

        #expect(!FileManager.default.fileExists(atPath: liveURL.path))
        #expect(!FileManager.default.fileExists(atPath: trashLaterURL.path))
        #expect(controller.sourceCountSnapshot.isEmpty)
        controller.showOverview()
        #expect(overview.plan?.frames[.card(liveCardID)] == nil)
        #expect(overview.plan?.frames[.card(trashLaterCardID)] == nil)
        #expect(overview.headerStatsLabel.stringValue == "1 主题")
    }
}
