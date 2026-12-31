import AppKit
import MudsnoteCore

struct LibraryPageState: Equatable {
    var overview: Bool
    var url: URL?
    var scope: LibraryScope
    var query: String
    var sidebar: LibrarySidebarPresentation
    var sourceListVisible: Bool
    var searchesAllNotes: Bool
    var overviewRoot: OverviewNodeID
    var showingWaterfallCanvas: Bool = false
}

extension LibraryWindowController {
    var currentLibraryPage: LibraryPageState {
        LibraryPageState(
            overview: isShowingOverview,
            url: isShowingOverview ? nil : (isShowingWaterfallCanvas ? note(at: tableView.selectedRow)?.url : selectedURL),
            scope: selectedScope,
            query: searchField.stringValue,
            sidebar: sidebarPresentation,
            sourceListVisible: isSourceListVisibleForLibrary,
            searchesAllNotes: searchScopeControl.selectedSegment == 1,
            overviewRoot: isShowingOverview ? (overviewView?.focusedRoot ?? .root) : .root,
            showingWaterfallCanvas: isShowingWaterfallCanvas
        )
    }

    @discardableResult
    func beginLibraryPageNavigation() -> Bool {
        guard finishGalleryEdit() else { return false }
        if isShowingOverview, !commitOverviewEditor() { return false }
        guard !isRestoringLibraryPage, hasRequestedWindowPresentation else { return true }
        let page = currentLibraryPage
        if pageBackStack.last != page { pageBackStack.append(page) }
        if pageBackStack.count > 100 { pageBackStack.removeFirst() }
        pageForwardStack.removeAll()
        pageBackButton?.isEnabled = !pageBackStack.isEmpty
        pageForwardButton?.isEnabled = !pageForwardStack.isEmpty
        window?.toolbar?.validateVisibleItems()
        return true
    }

    @objc func navigateLibraryBack() { restoreLibraryPage(back: true) }
    @objc func navigateLibraryForward() { restoreLibraryPage(back: false) }

    private func restoreLibraryPage(back: Bool) {
        guard let target = back ? pageBackStack.last : pageForwardStack.last, finishGalleryEdit(),
              commitOverviewEditor() else { return }

        let current = currentLibraryPage
        isRestoringLibraryPage = true
        defer { isRestoringLibraryPage = false }
        cancelActiveNoteLoad()
        cancelPendingSearchReload()

        if target.overview {
            showOverview()
            guard isShowingOverview else { return }
            if overviewView?.focusedRoot != target.overviewRoot {
                overviewView?.focus(target.overviewRoot)
            }
        } else {
            guard leaveOverview() else { return }
            selectedScope = target.scope
            searchField.stringValue = target.query
            searchScopeControl.selectedSegment = target.searchesAllNotes ? 1 : 0
            setSidebarPresentation(target.sidebar, animated: false)
            isUsingWaterfallInlineSearch = false
            isViewingNoteFromWaterfall = !target.showingWaterfallCanvas
                && (target.sidebar != .list || noteListViewMode == .gallery)
            reloadNotes(selecting: target.url, loadFirstIfNeeded: false, refreshCounts: false)
            if target.showingWaterfallCanvas && isShowingWaterfallCanvas {
                applyNoteListViewModeChrome(animated: false)
            } else if let url = target.url {
                let note = sourceCountSnapshot.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL })
                    ?? NoteSearchResult(
                        url: url,
                        title: url.deletingPathExtension().lastPathComponent,
                        snippet: "",
                        modifiedAt: Date()
                    )
                load(note: note)
                applyNoteListViewModeChrome(animated: false)
            } else {
                setSelectedURLForLibrary(nil)
                selectedSourceContents = nil
                isCreatingNewNote = true
                setEditorEditable(true)
                applyDocument(title: "", body: "", tags: [])
                isDirty = false
                applyNoteListViewModeChrome(animated: false)
            }
            if target.sidebar == .tree && !target.showingWaterfallCanvas {
                selectedTreeNoteURL = target.url
                expandAncestorsForTreeNoteIfNeeded(target.url)
            } else {
                selectedTreeNoteURL = nil
            }
            refreshSourceSelection()
            _ = setSourceListVisibleForLibrary(target.sourceListVisible, persists: false)
            setSidebarSearchPresented(!target.query.isEmpty && !target.showingWaterfallCanvas)
        }

        updateSidebarScopeButton()
        revealSelectedNoteInBrowser()
        if back {
            pageBackStack.removeLast()
            pageForwardStack.append(current)
        } else {
            pageForwardStack.removeLast()
            pageBackStack.append(current)
        }
        updateToolbarActionState()
    }

    func remapLibraryPageHistory(from old: URL?, to new: URL) {
        guard let old, old != new else { return }
        for index in pageBackStack.indices where pageBackStack[index].url == old {
            pageBackStack[index].url = new
        }
        for index in pageForwardStack.indices where pageForwardStack[index].url == old {
            pageForwardStack[index].url = new
        }
    }
}
