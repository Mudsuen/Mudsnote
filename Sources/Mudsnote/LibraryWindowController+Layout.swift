import AppKit
import Carbon.HIToolbox
import Foundation
import ImageIO
import MudsnoteCore
import UniformTypeIdentifiers

extension LibraryWindowController {
    var isSourceListVisibleForLibrary: Bool {
        if let sourceSplitViewItem {
            return !sourceSplitViewItem.isCollapsed
        }
        return sourceListView?.isHidden == false
    }

    var storedSourceColumnWidthForLibrary: CGFloat {
        LibraryNotesLayout.clampedSourceColumnWidth(
            CGFloat(noteStore.librarySourceColumnWidth ?? Double(LibraryNotesLayout.sourceColumnWidth))
        )
    }

    func applyStoredLibrarySplitLayoutForLibrary() {
        guard let splitView = librarySplitView,
              splitView.arrangedSubviews.count == 2,
              splitView.bounds.width > 0 else {
            return
        }

        isApplyingStoredSplitLayout = true
        defer { isApplyingStoredSplitLayout = false }

        let sourceList = splitView.arrangedSubviews[0]
        let shouldShowSidebar = !isShowingOverview && !isShowingFullBleedWaterfall && noteStore.librarySourceListVisible
        sourceSplitViewItem?.isCollapsed = !shouldShowSidebar
        applySourceVisibilityChrome(shouldShowSidebar)
        splitView.adjustSubviews()

        if !sourceList.isHidden {
            splitView.setPosition(storedSourceColumnWidthForLibrary, ofDividerAt: 0)
            splitView.layoutSubtreeIfNeeded()
        }
    }

    func persistLibrarySplitLayoutForLibrary() {
        guard !isApplyingStoredSplitLayout,
              let splitView = librarySplitView,
              splitView.arrangedSubviews.count == 2 else {
            return
        }

        let sourceList = splitView.arrangedSubviews[0]
        if !sourceList.isHidden, sourceList.frame.width > 0 {
            noteStore.librarySourceColumnWidth = Double(
                LibraryNotesLayout.clampedSourceColumnWidth(sourceList.frame.width)
            )
        }
    }

    @objc
    func librarySplitViewDidResize(_ notification: Notification) {
        guard let resizedSplitView = notification.object as? NSSplitView,
              resizedSplitView === librarySplitView,
              !isApplyingStoredSplitLayout,
              window?.isVisible == true else {
            return
        }
        splitLayoutPersistenceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.splitLayoutPersistenceWorkItem = nil
            self?.persistLibrarySplitLayoutForLibrary()
        }
        splitLayoutPersistenceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(160), execute: workItem)
    }

    func splitView(_ splitView: NSSplitView, shouldAdjustSizeOfSubview view: NSView) -> Bool {
        view === splitView.arrangedSubviews.last
    }

    func splitView(
        _ splitView: NSSplitView,
        constrainMinCoordinate proposedMinimumPosition: CGFloat,
        ofSubviewAt dividerIndex: Int
    ) -> CGFloat {
        switch dividerIndex {
        case 0:
            return LibraryNotesLayout.sourceColumnMinimumWidth
        default:
            return proposedMinimumPosition
        }
    }

    func splitView(
        _ splitView: NSSplitView,
        constrainMaxCoordinate proposedMaximumPosition: CGFloat,
        ofSubviewAt dividerIndex: Int
    ) -> CGFloat {
        let editorLimit = splitView.bounds.width
            - LibraryNotesLayout.editorColumnMinimumWidth
            - splitView.dividerThickness
        switch dividerIndex {
        case 0:
            return min(LibraryNotesLayout.sourceColumnMaximumWidth, editorLimit)
        default:
            return proposedMaximumPosition
        }
    }

    @discardableResult
    func toggleSourceListForLibrary() -> Bool {
        setSourceListVisibleForLibrary(!isSourceListVisibleForLibrary)
    }

    @discardableResult
    func setSourceListVisibleForLibrary(_ isVisible: Bool, persists: Bool = true) -> Bool {
        guard let sourceListView else { return false }
        guard isSourceListVisibleForLibrary != isVisible else { return isVisible }
        if persists {
            noteStore.librarySourceListVisible = isVisible
        }
        applySourceVisibilityChrome(isVisible)
        if let sourceSplitViewItem {
            sourceSplitViewItem.isCollapsed = !isVisible
            restoreStoredPaneWidthsAfterSourceVisibilityChange()
        } else {
            sourceListView.isHidden = !isVisible
        }
        updateToolbarActionState()
        return isSourceListVisibleForLibrary
    }

    func applySourceVisibilityChrome(_ isVisible: Bool) {
        for item in window?.toolbar?.items ?? []
        where item.itemIdentifier == Self.sourceTrackingSeparatorToolbarItemIdentifier {
            item.isHidden = !isVisible
        }
    }

    func restoreStoredPaneWidthsAfterSourceVisibilityChange() {
        guard let splitView = librarySplitView,
              splitView.arrangedSubviews.count == 2 else { return }
        isApplyingStoredSplitLayout = true
        defer { isApplyingStoredSplitLayout = false }
        splitView.adjustSubviews()
        if !splitView.arrangedSubviews[0].isHidden {
            splitView.setPosition(storedSourceColumnWidthForLibrary, ofDividerAt: 0)
            splitView.layoutSubtreeIfNeeded()
        }
    }

    func setNoteListViewModeForLibrary(_ mode: LibraryNoteViewMode) {
        guard finishGalleryEdit() else { return }
        let openingSelection = mode == .list && isShowingWaterfallCanvas && !galleryCollectionView.selectionIndexPaths.isEmpty
        defer {
            if openingSelection, !isShowingWaterfallCanvas,
               let selected = note(at: tableView.selectedRow), selectedURL?.standardizedFileURL != selected.url.standardizedFileURL {
                handleNoteBrowserSelectionChange()
            }
        }
        toolbarViewModeSwitcher.selection = mode
        if noteListViewMode == mode {
            if mode == .gallery {
                if isViewingNoteFromWaterfall {
                    isViewingNoteFromWaterfall = false
                    if sidebarPresentation == .list {
                        _ = setSourceListVisibleForLibrary(false, persists: false)
                    }
                    applyNoteListViewModeChrome(animated: window?.isVisible == true)
                } else if sidebarPresentation == .list {
                    _ = setSourceListVisibleForLibrary(false, persists: false)
                }
                window?.makeFirstResponder(galleryCollectionView)
            } else if mode == .list {
                if sidebarPresentation == .tree && !isViewingNoteFromWaterfall {
                    isViewingNoteFromWaterfall = true
                    applyNoteListViewModeChrome(animated: window?.isVisible == true)
                } else if sidebarPresentation == .list && !isShowingOverview {
                    _ = setSourceListVisibleForLibrary(true, persists: false)
                    applyNoteListViewModeChrome(animated: window?.isVisible == true)
                }
            }
            return
        }

        do {
            try saveCurrentNoteIfNeeded(allowBackgroundHandoff: true)
        } catch {
            presentErrorAlert(message: "无法保存当前笔记", details: error.localizedDescription)
            toolbarViewModeSwitcher.selection = noteListViewMode
            return
        }

        noteListViewMode = mode
        noteStore.libraryNoteViewModeRawValue = mode.rawValue
        toolbarViewModeSwitcher.selection = mode
        if mode == .gallery {
            isViewingNoteFromWaterfall = false
            if sidebarPresentation == .list {
                _ = setSourceListVisibleForLibrary(false, persists: false)
            }
        } else {
            isViewingNoteFromWaterfall = (sidebarPresentation == .tree)
            if sidebarPresentation == .list && !isShowingOverview {
                _ = setSourceListVisibleForLibrary(true, persists: false)
            }
        }
        applyNoteListViewModeChrome(animated: window?.isVisible == true)
    }

    func applyNoteListViewModeChrome(animated: Bool, preservesFirstResponder: Bool = false) {
        guard let editorStackView, let galleryScrollView else { return }
        let showsWaterfall = isShowingWaterfallCanvas
        toolbarViewModeSwitcher.selection = noteListViewMode

        if showsWaterfall {
            reloadGalleryData()
            synchronizeGallerySelectionFromTable()
            waterfallContainerView?.isHidden = false
            waterfallContainerView?.alphaValue = 1
            galleryScrollView.isHidden = false
            galleryScrollView.alphaValue = 1
            editorStackView.isHidden = galleryEditor == nil
        } else {
            editorStackView.isHidden = false
            editorStackView.alphaValue = 1
            waterfallContainerView?.isHidden = true
            galleryScrollView.isHidden = true
        }
        updateNoteListEmptyState(query: searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
        updateDocumentTabBar()

        completeNoteListViewModeTransition(showingGallery: showsWaterfall, preservesFirstResponder: preservesFirstResponder)
    }

    func completeNoteListViewModeTransition(showingGallery: Bool, preservesFirstResponder: Bool = false) {
        if !showingGallery && !isShowingOverview {
            if !isSourceListVisibleForLibrary {
                applyStoredLibrarySplitLayoutForLibrary()
            } else {
                restoreStoredPaneWidthsAfterSourceVisibilityChange()
            }
        }
        guard !preservesFirstResponder else { return }
        if showingGallery {
            window?.makeFirstResponder(galleryCollectionView)
        } else if selectedURL == nil {
            window?.makeFirstResponder(tableView)
        } else {
            editorTextView.window?.makeFirstResponder(editorTextView)
        }
    }

    static func externalScreen() -> NSScreen? {
        NSScreen.screens.first { screen in
            guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber else {
                return false
            }
            return CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) == 0
        }
    }
}
