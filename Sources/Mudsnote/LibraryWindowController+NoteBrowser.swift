import AppKit
import Carbon.HIToolbox
import Foundation
import ImageIO
import MudsnoteCore
import UniformTypeIdentifiers

extension LibraryWindowController {
    /// Reveal selection only after deliberate navigation, never on a background
    /// refresh: users must be able to browse away from the currently open note.
    func revealSelectedNoteInBrowser() {
        guard !isShowingSidebarTree, tableView.selectedRow >= 0 else { return }
        window?.contentView?.layoutSubtreeIfNeeded()
        if isShowingWaterfallCanvas {
            let paths = galleryCollectionView.selectionIndexPaths
            if !paths.isEmpty { galleryCollectionView.scrollToItems(at: paths, scrollPosition: .nearestVerticalEdge) }
        } else {
            tableView.scrollRowToVisible(tableView.selectedRow)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        listRows.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch listRows[row] {
        case .group(let title):
            let identifier = NSUserInterfaceItemIdentifier("LibraryGroupHeaderCell")
            let cell: LibraryGroupHeaderCellView
            if let reused = tableView.makeView(withIdentifier: identifier, owner: nil) as? LibraryGroupHeaderCellView {
                cell = reused
            } else {
                cell = LibraryGroupHeaderCellView()
                cell.identifier = identifier
            }
            cell.titleLabel.stringValue = title
            cell.isFirstGroup = row == 0
            return cell
        case .note(let note):
            return noteCell(for: note, tableView: tableView)
        }
    }

    func noteCell(for note: NoteSearchResult, tableView: NSTableView) -> NSView {
        let identifier = NSUserInterfaceItemIdentifier("LibraryNoteCell")
        let cell: LibraryNoteCellView
        if let reused = tableView.makeView(withIdentifier: identifier, owner: nil) as? LibraryNoteCellView {
            cell = reused
        } else {
            cell = LibraryNoteCellView()
            cell.identifier = identifier
        }

        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedQuery = query.isEmpty ? nil : cachedNoteListSearchQuery(for: query)
        let displayTitle = noteListDisplayTitle(for: note)
        let snippetText = noteListSnippetText(for: note)
        let folderText = noteListFolderText(for: note)
        cell.titleLabel.attributedStringValue = highlightedSearchString(
            displayTitle,
            font: cell.titleLabel.font ?? .systemFont(ofSize: LibraryNotesLayout.noteTitleFontSize, weight: .medium),
            baseColor: panelPrimaryTextColor(),
            parsedQuery: parsedQuery
        )
        cell.snippetLabel.attributedStringValue = highlightedSearchString(
            snippetText,
            font: cell.snippetLabel.font ?? .systemFont(ofSize: LibraryNotesLayout.noteSnippetFontSize),
            baseColor: panelSecondaryTextColor(),
            parsedQuery: parsedQuery
        )
        let thumbnail = thumbnailImage(for: note)
        cell.thumbnailImageView.image = thumbnail
        cell.thumbnailImageView.isHidden = thumbnail == nil
        cell.attachmentImageView.isHidden = !note.hasAttachments || thumbnail != nil
        cell.metaLabel.stringValue = folderText
        cell.toolTip = displayTitle + "\n" + snippetText + "\n" + folderText
        cell.setAccessibilityHelp(cell.toolTip)
        return cell
    }

    func noteListDisplayTitle(for note: NoteSearchResult) -> String {
        let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.isEmpty else { return title }
        let fallback = note.url.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? LibraryCopy.newNote : fallback
    }

    func thumbnailImage(for note: NoteSearchResult, forGallery: Bool = false) -> NSImage? {
        guard let thumbnailURL = note.thumbnailURL else {
            return nil
        }
        let key = thumbnailURL.standardizedFileURL.path
        let cache = forGallery ? galleryThumbnailImageCache : thumbnailImageCache
        if let cached = cache.object(forKey: key as NSString) {
            return cached.image
        }

        guard hasRequestedWindowPresentation else {
            return decodeThumbnailImageSynchronously(at: thumbnailURL, key: key, forGallery: forGallery)
        }

        scheduleThumbnailImageLoad(at: thumbnailURL, key: key, forGallery: forGallery)
        return nil
    }

    func decodeThumbnailImageSynchronously(at url: URL, key: String, forGallery: Bool = false) -> NSImage? {
        thumbnailImageDecodeCountForLibrary += 1
        let decoder = forGallery ? galleryThumbnailDecoder : thumbnailDecoder
        let image = decoder(url).map { cgImage in
            let size = forGallery
                ? NSSize(width: max(CGFloat(cgImage.width) / 2, 1), height: max(CGFloat(cgImage.height) / 2, 1))
                : NSSize(width: 44, height: 44)
            return NSImage(cgImage: cgImage, size: size)
        }
        cacheThumbnailImage(image, key: key, forGallery: forGallery)
        return image
    }

    func scheduleThumbnailImageLoad(at url: URL, key: String, forGallery: Bool = false) {
        let taskKey = forGallery ? "gallery:\(key)" : key
        guard thumbnailImageLoadTasks[taskKey] == nil else { return }

        thumbnailImageDecodeCountForLibrary += 1
        let decoder = forGallery ? galleryThumbnailDecoder : thumbnailDecoder
        let task = Task.detached(priority: .utility) { [weak self] in
            let decoded = LibraryThumbnailDecodeResult(image: decoder(url))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard !Task.isCancelled, let self else { return }
                self.thumbnailImageLoadTasks[taskKey] = nil

                let image = decoded.image.map { cgImage in
                    let size = forGallery
                        ? NSSize(width: max(CGFloat(cgImage.width) / 2, 1), height: max(CGFloat(cgImage.height) / 2, 1))
                        : NSSize(width: 44, height: 44)
                    return NSImage(cgImage: cgImage, size: size)
                }
                self.cacheThumbnailImage(image, key: key, forGallery: forGallery)
                guard self.window?.isVisible == true else { return }
                self.scheduleThumbnailReload(for: key)
            }
        }
        thumbnailImageLoadTasks[taskKey] = task
    }

    func rebuildThumbnailRowIndex() {
        var rowsByPath: [String: IndexSet] = [:]
        for (row, listRow) in listRows.enumerated() {
            guard let path = listRow.note?.thumbnailURL?.standardizedFileURL.path else { continue }
            rowsByPath[path, default: []].insert(row)
        }
        thumbnailRowsByPath = rowsByPath
    }

    func rebuildGalleryIndexes() {
        var itemsByPath: [String: Set<IndexPath>] = [:]
        var noteIndexPaths: [String: IndexPath] = [:]
        noteIndexPaths.reserveCapacity(notes.count)
        for (section, gallerySection) in gallerySections.enumerated() {
            for (item, note) in gallerySection.notes.enumerated() {
                let indexPath = IndexPath(item: item, section: section)
                let notePath = LibrarySmartClassifier.fastPath(note.url)
                if noteIndexPaths[notePath] == nil { noteIndexPaths[notePath] = indexPath }
                guard let thumbURL = note.thumbnailURL else { continue }
                itemsByPath[LibrarySmartClassifier.fastPath(thumbURL), default: []].insert(indexPath)
            }
        }
        galleryIndexPathsByNotePath = noteIndexPaths
        thumbnailItemsByPath = itemsByPath
    }

    func scheduleThumbnailReload(for path: String) {
        pendingThumbnailReloadPaths.insert(path)
        guard !thumbnailReloadScheduled else { return }
        thumbnailReloadScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.flushPendingThumbnailReloads()
        }
    }

    func flushPendingThumbnailReloads() {
        guard thumbnailReloadScheduled else { return }
        thumbnailReloadScheduled = false
        let paths = pendingThumbnailReloadPaths
        pendingThumbnailReloadPaths.removeAll()
        guard window?.isVisible == true else { return }

        var matchingRows = IndexSet()
        var matchingItems = Set<IndexPath>()
        for path in paths {
            if let rows = thumbnailRowsByPath[path] {
                matchingRows.formUnion(rows)
            }
            if let items = thumbnailItemsByPath[path] {
                matchingItems.formUnion(items)
            }
        }

        guard !matchingRows.isEmpty || !matchingItems.isEmpty else { return }
        thumbnailReloadBatchCountForLibrary += 1
        if !matchingRows.isEmpty {
            tableView.reloadData(
                forRowIndexes: matchingRows,
                columnIndexes: IndexSet(integer: 0)
            )
        }
        if (noteListViewMode == .gallery || isShowingWaterfallCanvas),
           hasRequestedWindowPresentation,
           !matchingItems.isEmpty {
            // Thumbnail completion changes pixels, not the collection's items.
            // Reloading a selected item recreates its view without its highlight.
            for indexPath in matchingItems {
                guard let item = galleryCollectionView.item(at: indexPath) as? LibraryGalleryItem,
                      let note = galleryNote(at: indexPath) else { continue }
                item.updateThumbnail(thumbnailImage(for: note, forGallery: true), hasImageSlot: note.thumbnailURL != nil)
            }
        }
    }

    func cacheThumbnailImage(_ image: NSImage?, key: String, forGallery: Bool = false) {
        let pixelCost = image == nil ? 1 : (forGallery ? 320 * 224 * 4 : 88 * 88 * 4)
        let cache = forGallery ? galleryThumbnailImageCache : thumbnailImageCache
        cache.setObject(
            LibraryThumbnailCacheEntry(image: image),
            forKey: key as NSString,
            cost: pixelCost
        )
    }

    nonisolated static func makeListThumbnailCGImage(at url: URL) -> CGImage? {
        makeThumbnailCGImage(at: url, maxPixelSize: 88)
    }

    nonisolated static func makeGalleryThumbnailCGImage(at url: URL) -> CGImage? {
        makeThumbnailCGImage(at: url, maxPixelSize: 320)
    }

    private nonisolated static func makeThumbnailCGImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    func waitForThumbnailLoadsForLibrary() async {
        let tasks = Array(thumbnailImageLoadTasks.values)
        for task in tasks {
            await task.value
        }
        flushPendingThumbnailReloads()
    }

    private static var lastParsedNoteListSearchQuery: (raw: String, query: NoteSearchQuery)?

    private func cachedNoteListSearchQuery(for trimmedQuery: String) -> NoteSearchQuery {
        if let cached = Self.lastParsedNoteListSearchQuery, cached.raw == trimmedQuery {
            return cached.query
        }
        let parsed = NoteSearchQuery(trimmedQuery)
        Self.lastParsedNoteListSearchQuery = (trimmedQuery, parsed)
        return parsed
    }

    func highlightedSearchString(
        _ text: String,
        font: NSFont,
        baseColor: NSColor,
        query: String
    ) -> NSAttributedString {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedQuery = trimmedQuery.isEmpty ? nil : cachedNoteListSearchQuery(for: trimmedQuery)
        return highlightedSearchString(text, font: font, baseColor: baseColor, parsedQuery: parsedQuery)
    }

    func highlightedSearchString(
        _ text: String,
        font: NSFont,
        baseColor: NSColor,
        parsedQuery: NoteSearchQuery?
    ) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byTruncatingTail
        let attributed = NSMutableAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: baseColor,
            .paragraphStyle: paragraphStyle
        ])
        guard let parsedQuery, !text.isEmpty else { return attributed }

        for match in parsedQuery.matchRanges(in: text) {
            attributed.addAttributes([
                .backgroundColor: NSColor.systemYellow.withAlphaComponent(0.34),
                .foregroundColor: panelPrimaryTextColor()
            ], range: match)
        }
        return attributed
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        guard listRows.indices.contains(row) else { return false }
        if case .group = listRows[row] {
            return true
        }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        note(at: row) != nil
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard let note = note(at: row) else { return nil }
        return note.url as NSURL
    }

    func tableView(
        _ tableView: NSTableView,
        draggingImageForRowsWith rowIndexes: IndexSet,
        tableColumns: [NSTableColumn],
        event: NSEvent,
        offset dragImageOffset: UnsafeMutablePointer<NSPoint>
    ) -> NSImage {
        if let image = noteDragPreviewImageForLibrary(rowIndexes: rowIndexes) {
            dragImageOffset.pointee = NSPoint(x: -18, y: 18)
            return image
        }

        return tableView.dragImageForRows(with: rowIndexes, tableColumns: tableColumns, event: event, offset: dragImageOffset)
    }

    func tableView(
        _ tableView: NSTableView,
        draggingSession session: NSDraggingSession,
        willBeginAt screenPoint: NSPoint,
        forRowIndexes rowIndexes: IndexSet
    ) {
        session.draggingFormation = noteDragPreviewCountForLibrary(rowIndexes: rowIndexes) > 1 ? .pile : .default
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if note(at: row) == nil {
            return LibraryNotesLayout.noteGroupRowHeight
        }
        return LibraryNotesLayout.noteRowHeight
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = LibraryNoteRowView()
        rowView.isGroupRow = note(at: row) == nil
        return rowView
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard notification.object as? NSTableView === tableView,
              !suppressSelectionChanges else { return }
        synchronizeGallerySelectionFromTable()
        handleNoteBrowserSelectionChange()
    }

    func handleNoteBrowserSelectionChange() {
        let previousURL = selectedURL
        do {
            try saveCurrentNoteIfNeeded(allowBackgroundHandoff: true)
            if preservesCurrentLoadedNoteForMultiSelection() {
                updateToolbarActionState()
            } else {
                loadSelectedRow()
            }
        } catch {
            restoreNoteBrowserSelection(to: previousURL)
            presentErrorAlert(message: "无法保存当前笔记", details: error.localizedDescription)
        }
    }

    func restoreNoteBrowserSelection(to url: URL?) {
        suppressSelectionChanges = true
        if let url,
           let row = rowIndex(for: url.standardizedFileURL.path) {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        } else {
            tableView.deselectAll(nil)
        }
        suppressSelectionChanges = false
        synchronizeGallerySelectionFromTable()
    }

    func numberOfSections(in collectionView: NSCollectionView) -> Int {
        guard collectionView === galleryCollectionView else { return 0 }
        return gallerySections.count
    }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        guard collectionView === galleryCollectionView,
              gallerySections.indices.contains(section) else { return 0 }
        return gallerySections[section].notes.count
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        itemForRepresentedObjectAt indexPath: IndexPath
    ) -> NSCollectionViewItem {
        let item = collectionView.makeItem(
            withIdentifier: LibraryGalleryItem.identifier,
            for: indexPath
        )
        guard let galleryItem = item as? LibraryGalleryItem,
              let note = galleryNote(at: indexPath) else {
            return item
        }
        let displayTitle = noteListDisplayTitle(for: note)
        let rawPreview = MarkdownEditorDocument.nonRedundantPreview(title: displayTitle, snippet: note.snippet)
        let isPinned = noteStore.libraryPinnedNotePathSet.contains(note.url.standardizedFileURL.path)
            || floatingNotePaths.contains(note.url.standardizedFileURL.path)
        let formattedTags = note.tags.prefix(3)
            .map { libraryBareTag($0) }
            .filter { !$0.isEmpty }
            .map { "#\($0)" }
            .joined(separator: " ")
        let metadataText: String
        switch sidebarPresentation {
        case .tags:
            metadataText = formattedTags.isEmpty ? noteListFolderText(for: note) : formattedTags
        case .tree:
            metadataText = noteListFolderText(for: note)
        case .list:
            let folderOrCategory = smartClassification.category(for: note)?.title ?? noteListFolderText(for: note)
            if !formattedTags.isEmpty {
                metadataText = folderOrCategory.isEmpty ? formattedTags : "\(folderOrCategory) · \(formattedTags)"
            } else {
                metadataText = folderOrCategory
            }
        }
        galleryItem.configure(
            title: displayTitle,
            preview: rawPreview,
            date: LibrarySmartClassifier.relativeDateText(for: noteListDisplayDateForLibrary(note)),
            metadata: metadataText,
            isPinned: isPinned,
            hasImageSlot: note.thumbnailURL != nil,
            thumbnail: thumbnailImage(for: note, forGallery: true)
        )
        let capturedURL = note.url
        galleryItem.onQuickOpen = { [weak self] in
            self?.openWaterfallNoteInEditor(at: capturedURL)
        }
        return galleryItem
    }

    func waterfallLayout(_ layout: LibraryWaterfallLayout, heightForItemAt indexPath: IndexPath, columnWidth: CGFloat) -> CGFloat {
        guard let note = galleryNote(at: indexPath) else { return 96 }
        let displayTitle = noteListDisplayTitle(for: note)
        return LibraryGalleryItem.preferredHeight(
            title: displayTitle,
            snippet: MarkdownEditorDocument.nonRedundantPreview(title: displayTitle, snippet: note.snippet),
            hasImage: note.thumbnailURL != nil,
            columnWidth: columnWidth
        )
    }

    func waterfallLayout(_ layout: LibraryWaterfallLayout, headerHeightForSection section: Int) -> CGFloat {
        guard gallerySections.indices.contains(section), gallerySections[section].title != nil else {
            return 0
        }
        return 26
    }

    func selectSmartCategory(_ category: LibrarySmartCategoryID) {
        guard selectedSmartCategory != category else { return }
        selectedSmartCategory = category
        reloadGalleryData()
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
        at indexPath: IndexPath
    ) -> NSView {
        guard kind == NSCollectionView.elementKindSectionHeader,
              gallerySections.indices.contains(indexPath.section) else {
            return NSView()
        }
        let view = collectionView.makeSupplementaryView(
            ofKind: kind,
            withIdentifier: LibraryGallerySectionHeaderView.identifier,
            for: indexPath
        )
        if let header = view as? LibraryGallerySectionHeaderView {
            header.titleLabel.stringValue = gallerySections[indexPath.section].title ?? ""
        }
        return view
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        layout collectionViewLayout: NSCollectionViewLayout,
        referenceSizeForHeaderInSection section: Int
    ) -> NSSize {
        guard gallerySections.indices.contains(section), gallerySections[section].title != nil else {
            return .zero
        }
        return NSSize(width: 1, height: LibraryNotesLayout.gallerySectionHeaderHeight)
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        handleGallerySelectionChange()
    }

    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        handleGallerySelectionChange()
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        pasteboardWriterForItemAt indexPath: IndexPath
    ) -> NSPasteboardWriting? {
        galleryNote(at: indexPath)?.url as NSURL?
    }

    func galleryNote(at indexPath: IndexPath) -> NoteSearchResult? {
        guard gallerySections.indices.contains(indexPath.section),
              gallerySections[indexPath.section].notes.indices.contains(indexPath.item) else {
            return nil
        }
        return gallerySections[indexPath.section].notes[indexPath.item]
    }

    func galleryIndexPath(for standardizedPath: String) -> IndexPath? {
        galleryIndexPathsByNotePath[standardizedPath]
    }

    private func computeGalleryReloadSignature(query: String) -> Int {
        var hasher = Hasher()
        hasher.combine(notes.count)
        hasher.combine(selectedSmartCategory)
        hasher.combine(groupsNoteListByDate)
        hasher.combine(sidebarPresentation)
        hasher.combine(sourceOutlineIdentifier(for: selectedScope))
        hasher.combine(query)
        hasher.combine(noteListSortOrder)
        hasher.combine(hasRequestedWindowPresentation)
        if let overview = overviewState {
            hasher.combine(overview.areas.count)
            hasher.combine(overview.cards.count)
        }
        for note in notes {
            hasher.combine(note.url.path)
            hasher.combine(note.title)
            hasher.combine(note.modifiedAt.timeIntervalSinceReferenceDate)
            hasher.combine(note.thumbnailURL?.path)
        }
        return hasher.finalize()
    }

    func reloadGalleryData(force: Bool = false) {
        guard noteListViewMode == .gallery || isShowingWaterfallCanvas else { return }
        guard !isShowingOverview else {
            lastGalleryReloadSignature = nil
            return
        }
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let showsSmartCategories = (sidebarPresentation == .list && selectedScope == .all)
        if !showsSmartCategories {
            selectedSmartCategory = .all
        }
        let signature = computeGalleryReloadSignature(query: query)
        if !force, lastGalleryReloadSignature == signature {
            galleryEmptyLabel.isHidden = !gallerySections.isEmpty || !isShowingWaterfallCanvas
            return
        }
        lastGalleryReloadSignature = signature

        // Instant AI-native smart classification over current scope notes (<1ms, zero disk I/O).
        if showsSmartCategories {
            smartClassification = LibrarySmartClassifier.classify(
                notes: notes,
                overview: overviewState
            )
            if selectedSmartCategory != .all,
               !smartClassification.categories.contains(where: { $0.id == selectedSmartCategory }) {
                selectedSmartCategory = .all
            }
        } else {
            smartClassification = .empty
            selectedSmartCategory = .all
        }

        let filteredNotes = (showsSmartCategories && selectedSmartCategory != .all)
            ? smartClassification.filter(notes, by: selectedSmartCategory)
            : notes

        if sidebarPresentation == .tree && groupsNoteListByDate {
            gallerySections = LibraryGalleryProjection.sections(from: listRows)
        } else {
            // Fluid continuous masonry stream for 笔记 and 标签 views.
            gallerySections = filteredNotes.isEmpty
                ? []
                : [LibraryGallerySection(title: nil, notes: filteredNotes)]
        }

        let headerTitle: String
        if sidebarPresentation == .list && selectedScope == .all {
            headerTitle = "笔记"
        } else if sidebarPresentation == .tags && selectedScope == .all {
            headerTitle = "全部标签"
        } else {
            headerTitle = noteListTitle(for: selectedScope)
        }
        waterfallContainerView?.updateHeader(
            title: headerTitle,
            count: filteredNotes.count,
            searchQuery: query
        )
        waterfallContainerView?.updateCategories(
            showsSmartCategories ? smartClassification.categories : [],
            selected: showsSmartCategories ? selectedSmartCategory : .all
        )
        galleryEmptyLabel.isHidden = !filteredNotes.isEmpty || !isShowingWaterfallCanvas

        guard hasRequestedWindowPresentation else { return }
        // reloadData() already triggers layout preparation once; avoid a redundant invalidateLayout() double-pass.
        galleryCollectionView.reloadData()
    }

    func reloadNoteBrowserData(
        animation: LibraryNoteMutationAnimation? = nil,
        previousRows: [LibraryNoteListRow] = [],
        refreshedNotePaths: Set<String> = []
    ) {
        let canAnimate = animation != nil
            && hasRequestedWindowPresentation
            && window?.isVisible == true
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let refreshPlan = LibraryNoteListMutationPlan(
            previousRows: previousRows,
            currentRows: listRows,
            refreshingNotePaths: refreshedNotePaths
        ) {
            tableView.beginUpdates()
            if !refreshPlan.removedRows.isEmpty {
                tableView.removeRows(at: refreshPlan.removedRows, withAnimation: [])
            }
            if !refreshPlan.insertedRows.isEmpty {
                tableView.insertRows(at: refreshPlan.insertedRows, withAnimation: [])
            }
            tableView.endUpdates()
        } else if canAnimate,
           let animation,
           let plan = LibraryNoteListMutationPlan(
               previousRows: previousRows,
               currentRows: listRows,
               animation: animation
           ) {
            tableView.beginUpdates()
            if !plan.removedRows.isEmpty {
                tableView.removeRows(at: plan.removedRows, withAnimation: [.effectFade, .slideUp])
            }
            if !plan.insertedRows.isEmpty {
                tableView.insertRows(at: plan.insertedRows, withAnimation: [.effectGap, .slideDown])
            }
            tableView.endUpdates()
        } else {
            tableView.reloadData()
        }

        reloadGalleryData()
        if canAnimate, isShowingWaterfallCanvas {
            galleryCollectionView.alphaValue = 0.72
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                galleryCollectionView.animator().alphaValue = 1
            }
        }
    }

    func synchronizeGallerySelectionFromTable() {
        guard (noteListViewMode == .gallery || isShowingWaterfallCanvas), hasRequestedWindowPresentation else { return }
        let selectedPaths = Set(tableView.selectedRowIndexes.compactMap { row in
            note(at: row)?.url.standardizedFileURL.path
        })
        let indexPaths = Set(selectedPaths.compactMap(galleryIndexPath(for:)))
        suppressGallerySelectionChanges = true
        galleryCollectionView.selectionIndexPaths = indexPaths
        suppressGallerySelectionChanges = false
    }

    func synchronizeTableSelectionFromGallery() {
        let selectedPaths = Set(galleryCollectionView.selectionIndexPaths.compactMap { indexPath in
            galleryNote(at: indexPath)?.url.standardizedFileURL.path
        })
        let rows = IndexSet(listRows.indices.filter { row in
            guard let note = listRows[row].note else { return false }
            return selectedPaths.contains(note.url.standardizedFileURL.path)
        })
        suppressSelectionChanges = true
        tableView.selectRowIndexes(rows, byExtendingSelection: false)
        suppressSelectionChanges = false
    }

    func handleGallerySelectionChange() {
        guard !suppressGallerySelectionChanges else { return }
        synchronizeTableSelectionFromGallery()
        handleNoteBrowserSelectionChange()
    }

    func galleryContextMenuForLibrary(at indexPath: IndexPath) -> NSMenu? {
        synchronizeTableSelectionFromGallery()
        guard let row = rowIndex(for: galleryNote(at: indexPath)?.url.standardizedFileURL.path ?? "") else {
            return nil
        }
        return noteContextMenuForLibrary(row: row)
    }

    @objc
    func galleryDoubleClicked(_ sender: NSClickGestureRecognizer) {
        let location = sender.location(in: galleryCollectionView)
        guard let indexPath = galleryCollectionView.indexPathForItem(at: location) else { return }
        galleryCollectionView.selectionIndexPaths = [indexPath]
        synchronizeTableSelectionFromGallery()
        openSelectedGalleryNoteInList()
    }

    func handleGalleryKeyCommand(_ command: LibraryNoteKeyCommand) -> Bool {
        switch command {
        case .open:
            if galleryCollectionView.selectionIndexPaths.isEmpty {
                return selectGalleryIndexPath(step: 1)
            }
            openSelectedGalleryNoteInList()
            return true
        case .delete:
            return handleNoteListKeyCommand(.delete)
        case .moveDown:
            return selectGalleryIndexPath(step: 1)
        case .moveUp:
            return selectGalleryIndexPath(step: -1)
        }
    }

    @discardableResult
    private func selectGalleryIndexPath(step: Int) -> Bool {
        var allPaths: [IndexPath] = []
        for (sectionIdx, section) in gallerySections.enumerated() {
            for itemIdx in section.notes.indices {
                allPaths.append(IndexPath(item: itemIdx, section: sectionIdx))
            }
        }
        guard !allPaths.isEmpty else { return false }

        let target: IndexPath
        if let current = galleryCollectionView.selectionIndexPaths.sorted().first,
           let currentIdx = allPaths.firstIndex(of: current) {
            let nextIdx = min(allPaths.count - 1, max(0, currentIdx + step))
            target = allPaths[nextIdx]
        } else {
            target = step >= 0 ? allPaths[0] : allPaths[allPaths.count - 1]
        }
        galleryCollectionView.selectionIndexPaths = [target]
        synchronizeTableSelectionFromGallery()
        handleNoteBrowserSelectionChange()
        galleryCollectionView.scrollToItems(at: [target], scrollPosition: .nearestVerticalEdge)
        return true
    }

    func openWaterfallNoteInEditor(at url: URL) {
        let path = url.standardizedFileURL.path
        if let indexPath = galleryIndexPath(for: path) {
            galleryCollectionView.selectionIndexPaths = [indexPath]
            synchronizeTableSelectionFromGallery()
        }
        openSelectedGalleryNoteInList()
    }

    func openSelectedGalleryNoteInList() {
        guard beginLibraryPageNavigation() else { return }
        let wasRestoring = isRestoringLibraryPage
        isRestoringLibraryPage = true
        defer { isRestoringLibraryPage = wasRestoring }
        isViewingNoteFromWaterfall = true
        applyNoteListViewModeChrome(animated: false)
        loadSelectedRow()
        if sidebarPresentation == .tree {
            selectedTreeNoteURL = selectedURL
            expandAncestorsForTreeNoteIfNeeded(selectedURL)
            refreshSourceSelection()
        }
        editorTextView.window?.makeFirstResponder(editorTextView)
    }
}
