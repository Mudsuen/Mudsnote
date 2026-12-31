import AppKit
import MudsnoteCore

@MainActor
final class LibraryWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        if let owner = windowController as? LibraryWindowController,
           let editor = owner.galleryEditor {
            if event.type == .keyDown, event.keyCode == 53,
               firstResponder === owner.editorTextView, !owner.editorTextView.hasMarkedText() {
                _ = owner.finishGalleryEdit()
                return
            }
            if event.type == .leftMouseDown, !editor.bounds.contains(editor.convert(event.locationInWindow, from: nil)) {
                // Collapsing a tall card moves the rows below it. Keep the originally hit note selected.
                let grid = owner.galleryCollectionView
                let point = grid.convert(event.locationInWindow, from: nil)
                let target = grid.visibleRect.contains(point) ? grid.indexPathForItem(at: point) : nil
                let url = target.flatMap { owner.galleryNote(at: $0)?.url }
                guard owner.finishGalleryEdit() else { return }
                if let url, let path = owner.galleryIndexPath(for: url.standardizedFileURL.path),
                   grid.indexPathForItem(at: grid.convert(event.locationInWindow, from: nil)) != path {
                    grid.selectionIndexPaths = [path]
                    owner.handleGallerySelectionChange()
                    return
                }
            }
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let owner = windowController as? LibraryWindowController,
           owner.isShowingOverview,
           owner.overviewView?.performKeyEquivalent(with: event) == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class OverviewContentHost: NSView {
    override var isFlipped: Bool { true }
    weak var owner: LibraryWindowController?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = LibraryNotesPalette.windowBackground.cgColor
        }
    }

    override func layout() {
        super.layout()
        guard let owner else { return }
        if owner.isShowingOverview {
            let inset = safeAreaInsets.top
            owner.overviewView?.frame = NSRect(x: 0, y: inset, width: bounds.width, height: max(0, bounds.height - inset))
        } else {
            owner.regularEditorView?.frame = bounds
        }
    }
}

@MainActor
final class OverviewMenuItem: NSMenuItem {
    var invoke: () -> Void

    init(_ title: String, invoke: @escaping () -> Void) {
        self.invoke = invoke
        super.init(title: title, action: #selector(pressed), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc func pressed() {
        let action = invoke
        DispatchQueue.main.async { action() }
    }
}

extension LibraryWindowController {
    func buildOverviewHost(editor: NSView) -> NSView {
        regularEditorView = editor
        let host = OverviewContentHost()
        host.owner = self
        host.wantsLayer = true
        host.layer?.backgroundColor = LibraryNotesPalette.windowBackground.cgColor
        overviewHost = host
        editor.translatesAutoresizingMaskIntoConstraints = true
        host.addSubview(editor)
        return host
    }

    func buildOverviewRail() -> NSView {
        let rail = LibraryNavigationRail()
        rail.identifier = NSUserInterfaceItemIdentifier("LibraryNavigationRail")
        navigationRail = rail
        let actions: [(String, String, () -> Void)] = [
            ("总览", "house", { [weak self] in self?.showOverview() }),
            ("笔记", "square.grid.2x2", { [weak self] in
                self?.showNotesStream()
            }),
            ("目录", "folder", { [weak self] in
                self?.showLibraryNavigationPage(.tree, scope: .all)
            }),
            ("标签", "number", { [weak self] in
                self?.showLibraryNavigationPage(.tags, scope: .all)
            })
        ]
        for item in actions {
            let button = LibraryRailButton(title: item.0, symbol: item.1, action: item.2)
            button.identifier = NSUserInterfaceItemIdentifier("OverviewRail-" + item.1)
            rail.buttons.append((item.0, button))
            rail.addSubview(button)
        }
        let settings = LibraryRailButton(title: "设置", symbol: "ellipsis") {
            if let item = NSApp.mainMenu?.items.first?.submenu?.items.first(where: { $0.title.hasPrefix("设置") }),
               let selector = item.action {
                NSApp.sendAction(selector, to: item.target, from: item)
            }
        }
        rail.settings = settings
        rail.addSubview(settings)
        return rail
    }

    func showNotesStream() {
        let expectsSidebar = noteListViewMode != .gallery
        if !isShowingOverview, sidebarPresentation == .list, selectedScope == .all,
           isSourceListVisibleForLibrary == expectsSidebar,
           searchField.stringValue.isEmpty,
           (noteListViewMode == .list || !isViewingNoteFromWaterfall) {
            if noteListViewMode == .gallery {
                selectedSmartCategory = .all
                reloadGalleryData()
                _ = setSourceListVisibleForLibrary(false, persists: false)
                window?.makeFirstResponder(galleryCollectionView)
            } else {
                resumeSelectedNoteLoadIfNeeded()
            }
            updateDocumentTabBar()
            return
        }
        guard beginLibraryPageNavigation(), leaveOverview() else { return }
        let wasRestoring = isRestoringLibraryPage
        isRestoringLibraryPage = true
        defer { isRestoringLibraryPage = wasRestoring }
        _ = clearSearchFromKeyboard(reload: false)
        setSidebarSearchPresented(false)
        selectedSmartCategory = .all
        isViewingNoteFromWaterfall = false
        selectedTreeNoteURL = nil
        guard activateSourceScope(.all, presentation: .list) else { return }
        if noteListViewMode == .gallery {
            // Full-bleed AI-native Waterfall stream: hide redundant left list sidebar without overwriting user preference.
            _ = setSourceListVisibleForLibrary(false, persists: false)
            applyNoteListViewModeChrome(animated: false)
        } else {
            _ = setSourceListVisibleForLibrary(true, persists: false)
            applyNoteListViewModeChrome(animated: false)
        }
        updateSidebarScopeButton()
        revealSelectedNoteInBrowser()
    }

    func showLibraryNavigationPage(_ presentation: LibrarySidebarPresentation, scope: LibraryScope) {
        let expectsSidebar = !(presentation == .list && noteListViewMode == .gallery)
        let targetViewingNoteFromWaterfall = (presentation == .tree && scope == .all)
        if !isShowingOverview, sidebarPresentation == presentation, selectedScope == scope,
           isSourceListVisibleForLibrary == expectsSidebar, searchField.stringValue.isEmpty,
           !(presentation == .tags && sourceTagsSectionCollapsed),
           isViewingNoteFromWaterfall == targetViewingNoteFromWaterfall {
            if presentation == .tree && scope == .all, selectedTreeNoteURL != selectedURL {
                selectedTreeNoteURL = selectedURL
                expandAncestorsForTreeNoteIfNeeded(selectedURL)
                refreshSourceSelection()
            }
            resumeSelectedNoteLoadIfNeeded()
            updateDocumentTabBar()
            return
        }
        guard beginLibraryPageNavigation(), leaveOverview() else { return }
        let wasRestoring = isRestoringLibraryPage
        isRestoringLibraryPage = true
        defer { isRestoringLibraryPage = wasRestoring }
        _ = clearSearchFromKeyboard(reload: false)
        setSidebarSearchPresented(false)
        selectedSmartCategory = .all
        isViewingNoteFromWaterfall = targetViewingNoteFromWaterfall
        if presentation == .tags {
            sourceTagsSectionCollapsed = false
            noteStore.libraryTagsSectionCollapsed = false
        }
        if presentation == .tree && scope == .all {
            selectedTreeNoteURL = selectedURL
        } else {
            selectedTreeNoteURL = nil
        }
        guard activateSourceScope(scope, presentation: presentation) else { return }
        let shouldShowSidebar = !(presentation == .list && noteListViewMode == .gallery)
        _ = setSourceListVisibleForLibrary(shouldShowSidebar, persists: false)
        if presentation == .tags {
            if let tags = sourceOutlineItemsByIdentifier["group:tags"] {
                sourceOutlineView.expandItem(tags)
            }
            scheduleDeferredSourceTagLoad()
        } else if presentation == .tree && scope == .all {
            if selectedURL == nil, let firstNote = notes.first {
                load(note: firstNote)
            }
            selectedTreeNoteURL = selectedURL
            expandAncestorsForTreeNoteIfNeeded(selectedURL)
            refreshSourceSelection()
        }
        applyNoteListViewModeChrome(animated: false, preservesFirstResponder: presentation != .list)
        updateSidebarScopeButton()
        revealSelectedNoteInBrowser()
    }

    @objc func showOverview() {
        if !isShowingOverview {
            guard beginLibraryPageNavigation() else { return }
            do {
                try saveCurrentNoteIfNeeded(allowBackgroundHandoff: true)
            } catch {
                presentErrorAlert(message: "无法保存当前笔记", details: error.localizedDescription)
                return
            }
        }
        guard commitOverviewEditor() else { return }
        if overviewState == nil {
            do { overviewState = try noteStore.loadOverview() }
            catch {
                presentErrorAlert(message: "无法读取总览", details: error.localizedDescription)
                return
            }
        }
        if overviewView == nil, let host = overviewHost {
            let overview = LibraryOverviewView(owner: self)
            overviewView = overview
            host.addSubview(overview)
        }

        cancelActiveNoteLoad()
        isLoadingInitialNote = false
        releaseDeferredLaunchWorkIfReady()

        isShowingOverview = true
        if noteStore.overviewSyncEnabled, overviewSyncTask == nil {
            overviewSyncTask = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.checkOverviewSync()
                    try? await Task.sleep(for: .seconds(10))
                    if self == nil { break }
                }
            }
        }
        updateDocumentTabBar()
        _ = clearSearchFromKeyboard(reload: false)
        setSidebarSearchPresented(false)
        // Collapse sidebar visually for Overview without overwriting the user's persisted sidebar preference.
        _ = setSourceListVisibleForLibrary(false, persists: false)

        regularEditorView?.isHidden = true
        overviewView?.isHidden = false

        if overviewState?.seeded != true, !sourceCountSnapshot.isEmpty {
            _ = changeOverview(recordUndo: false) { state in
                if state.cards.isEmpty {
                    for note in sourceCountSnapshot.sorted(by: { $0.modifiedAt > $1.modifiedAt }).prefix(4) {
                        let matchedArea = state.areas.first {
                            note.tags.contains($0.title) || note.url.deletingLastPathComponent().lastPathComponent == $0.title
                        }?.id
                        _ = state.add(note.url, areaID: matchedArea)
                    }
                }
                state.seeded = true
            }
        }

        overviewView?.invalidateFileExistenceCache()
        refreshOverview()
        updateSidebarScopeButton()
        overviewHost?.needsLayout = true
        overviewHost?.layoutSubtreeIfNeeded()
        overviewView?.restoreViewportStateIfNeeded()
        overviewView?.focusFirstResponder()
    }

    @discardableResult
    func commitOverviewEditor() -> Bool {
        overviewView?.commitTopicEditing() ?? true
    }

    @discardableResult
    func leaveOverview() -> Bool {
        guard isShowingOverview else { return true }
        guard commitOverviewEditor() else { return false }
        overviewView?.captureViewportState()
        cancelActiveNoteLoad()
        isLoadingInitialNote = false
        releaseDeferredLaunchWorkIfReady()
        isShowingOverview = false
        lastGalleryReloadSignature = nil
        overviewView?.isHidden = true
        regularEditorView?.isHidden = false
        updateSidebarScopeButton()
        updateDocumentTabBar()
        overviewHost?.needsLayout = true
        return true
    }

    private func checkOverviewSync() async {
        guard let local = overviewState, overviewView?.topicEdit == nil else { return }
        do {
            let incoming = try await Task.detached(priority: .utility) { [noteStore] in
                try noteStore.incomingOverview(for: local)
            }.value
            guard let incoming, !Task.isCancelled, overviewState == local, overviewView?.topicEdit == nil,
                  try noteStore.acceptOverview(incoming, replacing: local) else { return }
            overviewState = incoming
            overviewView?.structuralUndo.removeAllActions()
            overviewView?.invalidateFileExistenceCache()
            refreshOverview()
        } catch {
            NSLog("Overview sync deferred: %@", String(describing: error))
        }
    }

    func refreshOverview() {
        guard isShowingOverview, let state = overviewState else { return }
        overviewView?.update(state, notes: sourceCountSnapshot)
    }

    @discardableResult
    func changeOverview(
        recordUndo: Bool = true,
        _ change: (inout NoteOverview) -> Void
    ) -> Bool {
        guard var next = overviewState else { return false }
        let previous = next
        change(&next)
        guard next != previous else { return true }
        overviewState = next
        noteStore.enqueueOverviewSave(next) { [weak self] error in
            Task { @MainActor [weak self] in
                self?.presentErrorAlert(message: "无法保存总览", details: error.localizedDescription)
            }
        }
        if recordUndo { overviewView?.recordChange(from: previous) }
        refreshOverview()
        return true
    }

    /// Opens an Overview card directly in the main full-width editor (Option A).
    /// Pressing Back or clicking "总览" returns to Overview with focused root & scroll preserved.
    func openOverviewCard(_ id: UUID) {
        guard let card = overviewState?.cards.first(where: { $0.id == id }) else { return }
        let standardized = card.url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardized.path) else {
            presentErrorAlert(message: "无法打开笔记", details: "原笔记文件已被移动或删除：\(standardized.lastPathComponent)")
            return
        }
        let note = sourceCountSnapshot.first { $0.url.standardizedFileURL == standardized }
            ?? NoteSearchResult(
                url: standardized,
                title: standardized.deletingPathExtension().lastPathComponent,
                snippet: "",
                modifiedAt: Date()
            )
        isViewingNoteFromWaterfall = true
        load(note: note)
        if !isShowingOverview {
            applyNoteListViewModeChrome(animated: false)
            window?.makeFirstResponder(editorTextView)
        }
    }

    func createNoteInOverview(area: UUID? = nil) {
        guard isShowingOverview, commitOverviewEditor() else { return }
        do {
            let url = try noteStore.saveNewNote(title: "", body: "", in: noteStore.notesDirectory)
            guard changeOverview({ _ = $0.add(url, areaID: area) }) else { return }
            let note = NoteSearchResult(url: url, title: "未命名笔记", snippet: "", modifiedAt: Date())
            LibraryNoteListProjection.upsertByModifiedDate(
                note,
                into: &sourceCountSnapshot,
                replacingPaths: [url.standardizedFileURL.path],
                limit: Self.sourceCountSnapshotLimit
            )
            isViewingNoteFromWaterfall = true
            load(note: note)
            if !isShowingOverview {
                applyNoteListViewModeChrome(animated: false)
                window?.makeFirstResponder(editorTextView)
            }
        } catch {
            presentErrorAlert(message: "无法新建笔记", details: error.localizedDescription)
        }
    }

    func pickOverviewNote(area: UUID?) {
        guard let window else { return }
        let missingIDs = overviewView?.contentIndex.missingCardIDs ?? []
        let linkedPaths = Set((overviewState?.cards ?? []).compactMap { card -> String? in
            guard !missingIDs.contains(card.id) else { return nil }
            return card.url.standardizedFileURL.path
        })
        let picker = OverviewNotePickerController(notes: sourceCountSnapshot, linkedPaths: linkedPaths) { [weak self] selected in
            _ = self?.changeOverview { _ = $0.add(selected.url, areaID: area) }
        }
        let sheetWindow = NSWindow(contentViewController: picker)
        sheetWindow.styleMask = [.titled, .closable]
        sheetWindow.setContentSize(NSSize(width: 480, height: 390))
        window.beginSheet(sheetWindow)
    }

    func makeOverviewCardContextMenu(_ id: UUID) -> NSMenu {
        let menu = NSMenu()
        guard let state = overviewState else { return menu }
        menu.addItem(OverviewMenuItem("打开笔记") { [weak self] in self?.openOverviewCard(id) })

        let areaItem = NSMenuItem(title: "归属", action: nil, keyEquivalent: "")
        let areaMenu = NSMenu()
        let currentArea = state.cards.first { $0.id == id }?.areaID
        let unassigned = OverviewMenuItem("未归属") { [weak self] in
            _ = self?.changeOverview { state in
                if let index = state.cards.firstIndex(where: { $0.id == id }) {
                    state.cards[index].areaID = nil
                }
            }
        }
        unassigned.state = currentArea == nil ? .on : .off
        areaMenu.addItem(unassigned)

        let contentIndex = overviewView?.contentIndex ?? OverviewContentIndex(state)
        let tree = contentIndex.tree
        for area in state.areas {
            let path = tree.ancestors(of: .area(area.id)).reversed().compactMap { node -> String? in
                if case .area(let areaID) = node { return contentIndex.areas[areaID]?.title }
                return nil
            } + [area.title]
            let item = OverviewMenuItem(path.joined(separator: " / ")) { [weak self] in
                _ = self?.changeOverview { state in
                    if let index = state.cards.firstIndex(where: { $0.id == id }) {
                        state.cards[index].areaID = area.id
                    }
                }
            }
            item.state = currentArea == area.id ? .on : .off
            areaMenu.addItem(item)
        }
        areaItem.submenu = areaMenu
        menu.addItem(areaItem)

        menu.addItem(.separator())
        menu.addItem(OverviewMenuItem("从总览移出") { [weak self] in
            self?.overviewView?.removeFromOverview(.card(id))
        })
        menu.addItem(OverviewMenuItem("将笔记移到废纸篓…") { [weak self] in
            self?.confirmDeleteOverviewCard(id)
        })
        return menu
    }

    func confirmDeleteOverviewCard(_ id: UUID) {
        guard let card = overviewState?.cards.first(where: { $0.id == id }) else { return }
        let title = overviewView?.nodeTitle(.card(id)) ?? card.url.deletingPathExtension().lastPathComponent
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "将笔记“\(title)”移到废纸篓？"
        alert.informativeText = "该操作会将原 Markdown 笔记移入“最近删除”，并从总览中移除。"
        let trashButton = alert.addButton(withTitle: "移到废纸篓")
        trashButton.hasDestructiveAction = true
        alert.addButton(withTitle: "仅从总览移出")
        alert.addButton(withTitle: "取消")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            _ = deleteOverviewCard(id)
        case .alertSecondButtonReturn:
            overviewView?.removeFromOverview(.card(id))
        default:
            break
        }
    }

    @discardableResult
    func deleteOverviewCard(_ id: UUID) -> Bool {
        guard let card = overviewState?.cards.first(where: { $0.id == id }),
              commitOverviewEditor() else { return false }
        let parentNode = overviewView?.contentIndex.tree.parents[.card(id)] ?? .root
        guard trashOverviewNoteURLs([card.url]) else { return false }
        let changed = changeOverview(recordUndo: false) { $0.removeCard(id) }
        if changed {
            overviewView?.structuralUndo.removeAllActions()
            overviewView?.activeNode = parentNode
            overviewView?.reloadActivePresentation()
        }
        return changed
    }

    func confirmDeleteOverviewTopic(_ node: OverviewNodeID) {
        guard case .area = node, let state = overviewState else { return }
        let tree = overviewView?.contentIndex.tree ?? OverviewTree(state)
        let descendantCardCount = tree.descendants(of: node).reduce(into: 0) { count, child in
            if child.isCard { count += 1 }
        }
        if descendantCardCount == 0 {
            _ = deleteOverviewTopic(node, deleteContainedNotes: false)
            return
        }
        let topicTitle = overviewView?.nodeTitle(node) ?? "未命名主题"
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "删除主题“\(topicTitle)”？"
        alert.informativeText = "该主题下包含 \(descendantCardCount) 篇笔记。可选择仅删除主题（保留笔记文件），或将其中笔记一并移入“最近删除”。"
        alert.addButton(withTitle: "仅删除主题")
        let deleteAllButton = alert.addButton(withTitle: "删除主题和笔记")
        deleteAllButton.hasDestructiveAction = true
        alert.addButton(withTitle: "取消")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            _ = deleteOverviewTopic(node, deleteContainedNotes: false)
        case .alertSecondButtonReturn:
            _ = deleteOverviewTopic(node, deleteContainedNotes: true)
        default:
            break
        }
    }

    @discardableResult
    func deleteOverviewTopic(_ node: OverviewNodeID, deleteContainedNotes: Bool) -> Bool {
        guard case .area = node,
              let state = overviewState,
              commitOverviewEditor() else { return false }
        let tree = overviewView?.contentIndex.tree ?? OverviewTree(state)
        let removed = Set([node] + tree.descendants(of: node))
        let removedAreaIDs = Set(removed.compactMap(\.areaID))
        let visibleCardIDs = Set(removed.compactMap(\.cardID))
        let allRemovedCardIDs = visibleCardIDs.union(
            state.cards.compactMap { card in
                guard let areaID = card.areaID, removedAreaIDs.contains(areaID) else { return nil }
                return card.id
            }
        )
        let parentNode = tree.parents[node] ?? .root
        if deleteContainedNotes, !visibleCardIDs.isEmpty {
            let urls = state.cards.filter { visibleCardIDs.contains($0.id) }.map(\.url)
            guard trashOverviewNoteURLs(urls) else { return false }
        }
        let changed = changeOverview(recordUndo: !deleteContainedNotes) { overview in
            overview.areas.removeAll { removed.contains(.area($0.id)) }
            overview.cards.removeAll { allRemovedCardIDs.contains($0.id) }
            overview.connections.removeAll { allRemovedCardIDs.contains($0.from) || allRemovedCardIDs.contains($0.to) }
        }
        if changed {
            if deleteContainedNotes { overviewView?.structuralUndo.removeAllActions() }
            overviewView?.activeNode = parentNode
            overviewView?.reloadActivePresentation()
        }
        return changed
    }

    private func trashOverviewNoteURLs(_ urls: [URL]) -> Bool {
        let standardizedURLs = Array(Dictionary(
            urls.map { ($0.standardizedFileURL.path, $0.standardizedFileURL) },
            uniquingKeysWith: { first, _ in first }
        ).values)
        guard !standardizedURLs.isEmpty else { return true }

        let notesByPath = Dictionary(uniqueKeysWithValues: standardizedURLs.compactMap { url in
            let path = url.path
            return sourceCountSnapshot.first { $0.url.standardizedFileURL.path == path }.map { (path, $0) }
        })

        var trashedSourceURLs: [URL] = []
        var changedFSURLs: [URL] = []
        do {
            for url in standardizedURLs {
                if FileManager.default.fileExists(atPath: url.path) {
                    let trashedURL = try noteStore.trashNote(at: url)
                    changedFSURLs.append(url)
                    changedFSURLs.append(trashedURL)
                    if let note = notesByPath[url.path] {
                        trashedNotesSnapshot.append(note.replacingURL(trashedURL, modifiedAt: Date()))
                    } else {
                        trashedNotesSnapshot.append(NoteSearchResult(
                            url: trashedURL,
                            title: url.deletingPathExtension().lastPathComponent,
                            snippet: "",
                            modifiedAt: Date()
                        ))
                    }
                }
                trashedSourceURLs.append(url)
            }
        } catch {
            if !changedFSURLs.isEmpty {
                sortAndTrimTrashSnapshot()
                recordInternalFileSystemChanges(for: changedFSURLs)
                removeNotesFromSourceSnapshot(at: trashedSourceURLs)
                scheduleSourceCountRefresh(using: sourceCountSnapshot)
            }
            presentErrorAlert(message: "删除失败", details: error.localizedDescription)
            return false
        }

        sortAndTrimTrashSnapshot()
        if !changedFSURLs.isEmpty {
            recordInternalFileSystemChanges(for: changedFSURLs)
        }
        let removedPaths = Set(trashedSourceURLs.map(\.path))
        removeNotesFromSourceSnapshot(at: trashedSourceURLs)
        for path in removedPaths {
            externallyOpenedDocumentsByPath.removeValue(forKey: path)
            loadedNoteCache.removeEntry(forKey: path as NSString)
        }
        if let selectedURL, removedPaths.contains(selectedURL.standardizedFileURL.path) {
            clearCurrentDocumentAfterRemoval()
        }
        let matchingTabIDs = documentTabs.filter { tab in
            guard let url = tab.url else { return false }
            return removedPaths.contains(url.standardizedFileURL.path)
        }.map(\.id)
        for tabID in matchingTabIDs {
            documentTabs.removeAll { $0.id == tabID }
        }
        if documentTabs.isEmpty {
            let emptyTab = LibraryDocumentTab()
            documentTabs = [emptyTab]
            activeDocumentTabID = emptyTab.id
        } else if !documentTabs.contains(where: { $0.id == activeDocumentTabID }) {
            activeDocumentTabID = documentTabs[0].id
        }
        overviewView?.invalidateFileExistenceCache()
        activeSearchSession = nil
        updateDocumentTabBar()
        scheduleSourceCountRefresh(using: sourceCountSnapshot)
        return true
    }

    // MARK: - Vault -> Overview URL Synchronization

    private func ensureOverviewLoadedForSync() -> Bool {
        if overviewState != nil { return true }
        overviewState = try? noteStore.loadOverview()
        return overviewState != nil
    }

    func remapOverviewAfterSave(previousURL: URL?, savedURL: URL) {
        guard let previousURL,
              previousURL.standardizedFileURL != savedURL.standardizedFileURL,
              ensureOverviewLoadedForSync() else {
            refreshOverview()
            return
        }
        let oldPath = previousURL.standardizedFileURL.path
        guard overviewState?.cards.contains(where: { $0.url.standardizedFileURL.path == oldPath }) == true else {
            return
        }
        _ = changeOverview(recordUndo: false) { $0.remap(previousURL, to: savedURL) }
    }

    func remapOverviewAfterNotesMoved(from sourceURLs: [URL], to destinationURLs: [URL]) {
        guard !sourceURLs.isEmpty, ensureOverviewLoadedForSync() else { return }
        let sourcePaths = Set(sourceURLs.map { $0.standardizedFileURL.path })
        guard overviewState?.cards.contains(where: { sourcePaths.contains($0.url.standardizedFileURL.path) }) == true else {
            return
        }
        _ = changeOverview(recordUndo: false) { state in
            for (oldURL, newURL) in zip(sourceURLs, destinationURLs) {
                state.remap(oldURL, to: newURL)
            }
        }
    }

    func remapOverviewAfterFolderRename(from sourceURL: URL, to destinationURL: URL) {
        guard ensureOverviewLoadedForSync() else { return }
        let prefix = sourceURL.standardizedFileURL.path + "/"
        guard overviewState?.cards.contains(where: { $0.url.standardizedFileURL.path.hasPrefix(prefix) }) == true else {
            return
        }
        _ = changeOverview(recordUndo: false) { state in
            _ = state.remapFolder(sourceURL, to: destinationURL)
        }
    }
}
