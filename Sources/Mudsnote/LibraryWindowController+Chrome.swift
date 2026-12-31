import AppKit
import Carbon.HIToolbox
import Foundation
import ImageIO
import MudsnoteCore
import UniformTypeIdentifiers

extension LibraryWindowController {
    func buildUI() {
        let sourceList = buildSourceList()
        let sidebar = buildSidebar()
        let navigation = buildNavigationSidebar(tree: sourceList, list: sidebar)
        let editor = buildEditor()

        let sourceController = NSViewController()
        sourceController.view = navigation
        let editorController = NSViewController()
        editorController.view = buildOverviewHost(editor: editor)

        let sourceItem = NSSplitViewItem(viewController: sourceController)
        sourceItem.minimumThickness = LibraryNotesLayout.sourceColumnMinimumWidth
        sourceItem.maximumThickness = LibraryNotesLayout.sourceColumnMaximumWidth
        sourceItem.canCollapse = true
        sourceItem.allowsFullHeightLayout = false
        sourceItem.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
        sourceItem.isCollapsed = !noteStore.librarySourceListVisible

        let editorItem = NSSplitViewItem(viewController: editorController)
        editorItem.minimumThickness = LibraryNotesLayout.editorColumnMinimumWidth

        let splitController = NSSplitViewController()
        splitController.splitView = LibraryWorkspaceSplitView()
        splitController.addSplitViewItem(sourceItem)
        splitController.addSplitViewItem(editorItem)
        splitController.splitView.isVertical = true
        splitController.splitView.dividerStyle = .thin
        splitController.view.wantsLayer = true
        splitController.view.effectiveAppearance.performAsCurrentDrawingAppearance {
            splitController.view.layer?.backgroundColor = LibraryNotesPalette.windowBackground.cgColor
        }

        librarySplitViewController = splitController
        sourceSplitViewItem = sourceItem
        librarySplitView = splitController.splitView
        let shell = NSViewController()
        shell.addChild(splitController)
        shell.view = LibraryShellView(rail: buildOverviewRail(), content: splitController.view)
        window?.contentViewController = shell
        hostEditorSuggestionView(in: shell.view)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(librarySplitViewDidResize(_:)),
            name: NSSplitView.didResizeSubviewsNotification,
            object: splitController.splitView
        )

        splitController.view.layoutSubtreeIfNeeded()
        applyStoredLibrarySplitLayoutForLibrary()
        applySidebarPresentation(animated: false)
        applyNoteListViewModeChrome(animated: false)
    }

    func buildNavigationSidebar(tree: NSView, list: NSView) -> NSView {
        let container = NSView()
        container.identifier = NSUserInterfaceItemIdentifier("LibraryNavigationSidebar")
        container.setAccessibilityLabel("笔记导航")
        container.translatesAutoresizingMaskIntoConstraints = false
        sourceListView = container
        sidebarTreeView = tree
        sidebarNoteListView = list

        let surface = LibraryAdaptiveSurfaceView(color: LibraryNotesPalette.sidebarBackground)
        // The native sidebar host already supplies the rounded outer boundary.
        surface.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(surface)

        let modeContainer = NSView()
        modeContainer.identifier = NSUserInterfaceItemIdentifier("LibrarySidebarModeContent")

        modeContainer.translatesAutoresizingMaskIntoConstraints = false
        tree.translatesAutoresizingMaskIntoConstraints = false
        list.translatesAutoresizingMaskIntoConstraints = false
        sidebarLibraryTitle.font = .systemFont(ofSize: 18, weight: .semibold)
        sidebarLibraryTitle.alignment = .left
        sidebarLibraryTitle.lineBreakMode = .byTruncatingTail
        sidebarLibraryTitle.setContentHuggingPriority(.defaultLow, for: .horizontal)
        sidebarLibraryTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let searchButton = OverviewActionButton("", symbol: "magnifyingglass", action: {})
        sidebarSearchButton = searchButton
        searchButton.invoke = { [weak self] in self?.focusSearchForLibrary(prefersSidebarField: true) }
        searchButton.identifier = NSUserInterfaceItemIdentifier("LibrarySidebarSearch")
        searchButton.isBordered = false
        searchButton.toolTip = "搜索笔记"
        searchButton.setAccessibilityLabel("搜索笔记")
        searchButton.image = searchButton.image?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        searchButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
        searchButton.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let newNote = SidebarNewNoteButton { [weak self] in self?.createNewNoteForLibrary() }
        newNote.identifier = NSUserInterfaceItemIdentifier("OverviewRail-square.and.pencil")
        newNote.widthAnchor.constraint(equalToConstant: 28).isActive = true
        newNote.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let heading = NSStackView(views: [sidebarLibraryTitle, searchField, searchButton, newNote])
        searchField.isHidden = true
        heading.orientation = .horizontal; heading.spacing = 4
        heading.distribution = .fill
        heading.detachesHiddenViews = true
        heading.alignment = .centerY
        heading.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 12)
        heading.setHuggingPriority(.defaultLow, for: .horizontal)
        heading.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let searchStatus = NSStackView(views: [noteListCountLabel, NSView(), searchScopeControl])
        searchStatus.orientation = .horizontal; searchStatus.alignment = .centerY
        searchStatus.spacing = 4
        searchStatus.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 4, right: 12)
        searchStatus.setHuggingPriority(.defaultLow, for: .horizontal)
        searchStatus.isHidden = true
        sidebarSearchStatusView = searchStatus
        noteListCountLabel.textColor = panelSecondaryTextColor()
        searchScopeControl.setContentHuggingPriority(.required, for: .horizontal)
        searchScopeControl.setContentCompressionResistancePriority(.required, for: .horizontal)
        let sidebarChrome = NSStackView(views: [heading, searchStatus])
        sidebarChrome.orientation = .vertical; sidebarChrome.alignment = .width; sidebarChrome.spacing = 4
        container.addSubview(sidebarChrome)
        sidebarChrome.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(modeContainer)
        modeContainer.addSubview(tree)
        modeContainer.addSubview(list)


        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            surface.topAnchor.constraint(equalTo: container.topAnchor),
            surface.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            modeContainer.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            modeContainer.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            sidebarChrome.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            sidebarChrome.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            sidebarChrome.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: 4),
            heading.widthAnchor.constraint(equalTo: sidebarChrome.widthAnchor),
            searchStatus.widthAnchor.constraint(equalTo: sidebarChrome.widthAnchor),
            modeContainer.topAnchor.constraint(equalTo: sidebarChrome.bottomAnchor),
            modeContainer.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            tree.leadingAnchor.constraint(equalTo: modeContainer.leadingAnchor),
            tree.trailingAnchor.constraint(equalTo: modeContainer.trailingAnchor),
            tree.topAnchor.constraint(equalTo: modeContainer.topAnchor),
            tree.bottomAnchor.constraint(equalTo: modeContainer.bottomAnchor),
            list.leadingAnchor.constraint(equalTo: modeContainer.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: modeContainer.trailingAnchor),
            list.topAnchor.constraint(equalTo: modeContainer.topAnchor),
            list.bottomAnchor.constraint(equalTo: modeContainer.bottomAnchor)
        ])
        return container
    }

    func setSidebarPresentation(
        _ presentation: LibrarySidebarPresentation,
        animated: Bool,
        persists: Bool = true
    ) {
        guard presentation != sidebarPresentation else { return }
        sidebarPresentation = presentation
        if persists {
            noteStore.librarySidebarPresentationRawValue = presentation.rawValue
        }
        applySidebarPresentation(animated: animated)
    }

    var isShowingSidebarTree: Bool {
        sidebarPresentation != .list
            && (searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || isUsingWaterfallInlineSearch)
    }

    func applySidebarPresentation(animated: Bool) {
        guard let tree = sidebarTreeView, let list = sidebarNoteListView else { return }
        let showsTree = isShowingSidebarTree
        let incoming = showsTree ? tree : list
        let changed = incoming.isHidden
        // Keep the shared header and editor stationary; only reveal the new content.
        tree.layer?.removeAllAnimations()
        list.layer?.removeAllAnimations()
        tree.isHidden = !showsTree
        list.isHidden = showsTree
        tree.alphaValue = 1
        list.alphaValue = 1
        if showsTree {
            if sidebarPresentation == .tree, sourceTreeProjectionScope != sourceTreeScopeForCurrentSelection {
                sourceTreeNeedsScopeRebuild = true
            }
            if sourceTreeNeedsScopeRebuild {
                rebuildSourceRows(includeTags: sourceTagsLoaded)
            } else {
                applySourceOutlineRootPresentation()
            }
            refreshSourceSelection()
        }
        updateSidebarScopeButton()
        updateDocumentTabBar()
        if changed, animated, window?.isVisible == true,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            incoming.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                incoming.animator().alphaValue = 1
            }
        }
    }

    func buildSourceList() -> NSView {
        let sourceList = NSView()
        sourceList.translatesAutoresizingMaskIntoConstraints = false
        sourceList.identifier = NSUserInterfaceItemIdentifier("LibrarySourceSurface")
        sourceList.setAccessibilityLabel("资料库")
        sourceFolderTreeRows = rootFolderRowsForSourceList()
        sourceFolderRows = sourceFolderTreeRows

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("LibrarySourceColumn"))
        column.resizingMask = .autoresizingMask
        sourceOutlineView.addTableColumn(column)
        sourceOutlineView.outlineTableColumn = column
        sourceOutlineView.identifier = NSUserInterfaceItemIdentifier("LibrarySourceOutline")
        sourceOutlineView.setAccessibilityLabel("资料库")
        sourceOutlineView.headerView = nil
        sourceOutlineView.style = .sourceList
        // An opaque background prevents a separate vibrant backdrop below the heading.
        sourceOutlineView.backgroundColor = LibraryNotesPalette.sidebarBackground
        sourceOutlineView.selectionHighlightStyle = .regular
        sourceOutlineView.allowsEmptySelection = true
        sourceOutlineView.allowsMultipleSelection = false
        sourceOutlineView.indentationPerLevel = LibraryNotesLayout.sourceFolderIndentStep
        sourceOutlineView.rowSizeStyle = .custom
        sourceOutlineView.intercellSpacing = .zero
        sourceOutlineView.floatsGroupRows = false
        sourceOutlineView.delegate = self
        sourceOutlineView.dataSource = self
        sourceOutlineView.target = self
        sourceOutlineView.action = #selector(sourceOutlineViewClicked(_:))
        sourceOutlineView.registerForDraggedTypes([.fileURL])
        sourceOutlineView.setDraggingSourceOperationMask(.move, forLocal: true)
        sourceOutlineView.setDraggingSourceOperationMask(.copy, forLocal: false)
        sourceOutlineView.onNoteKeyCommand = { [weak self] command in
            self?.handleNoteListKeyCommand(command) ?? false
        }
        sourceOutlineView.contextMenuProvider = { [weak self] row in
            self?.sourceContextMenuForLibrary(row: row)
        }
        sourceOutlineView.onPrimaryMouseSelectionCommitted = { [weak self] in
            self?.commitCurrentSourceOutlineSelection()
        }
        sourceOutlineView.onPrimaryMouseSelectionPreviewChanged = { [weak self] in
            guard let self else { return }
            self.refreshVisibleSourceOutlinePresentation()
            self.sourceOutlineView.window?.displayIfNeeded()
        }
        sourceOutlineView.onAppearanceChanged = { [weak self] in
            self?.refreshVisibleSourceOutlinePresentation()
        }

        let scrollView = LibrarySourceScrollView()
        scrollView.identifier = NSUserInterfaceItemIdentifier("LibrarySourceScroll")
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.verticalScroller?.controlSize = .small
        scrollView.autohidesScrollers = true
        scrollView.documentView = sourceOutlineView
        scrollView.contentInsets = NSEdgeInsets(
            top: LibraryNotesLayout.sourceListTopInset,
            left: LibraryNotesLayout.sourceListLeadingInset,
            bottom: LibraryNotesLayout.sourceListBottomInset,
            right: LibraryNotesLayout.sourceListTrailingInset
        )
        scrollView.scrollerInsets = NSEdgeInsets()
        sourceList.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: sourceList.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: sourceList.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: sourceList.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: sourceList.bottomAnchor)
        ])
        rebuildSourceRows(includeTags: sourceTagsLoaded)

        return sourceList
    }

    func buildSidebar() -> NSView {
        let sidebar = NSView()
        sidebar.translatesAutoresizingMaskIntoConstraints = false

        configureNoteListHeaderLabels()
        configureSearchScopeControl()

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("library-note"))
        column.width = LibraryNotesLayout.noteTableInitialWidth
        column.minWidth = LibraryNotesLayout.noteTableMinimumWidth
        column.resizingMask = .userResizingMask
        tableView.addTableColumn(column)
        tableView.identifier = NSUserInterfaceItemIdentifier("LibraryNoteTable")
        tableView.setAccessibilityLabel("笔记列表")
        tableView.headerView = nil
        tableView.rowHeight = LibraryNotesLayout.noteRowHeight
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.backgroundColor = .clear
        tableView.style = .plain
        tableView.floatsGroupRows = false
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = true
        tableView.delegate = self
        tableView.dataSource = self
        tableView.target = self
        tableView.doubleAction = #selector(openSelectedInSeparateWindow)
        tableView.setDraggingSourceOperationMask(.copy, forLocal: false)
        tableView.onKeyCommand = { [weak self] command in
            self?.handleNoteListKeyCommand(command) ?? false
        }
        tableView.onContextMenu = { [weak self] row in
            self?.noteContextMenuForLibrary(row: row)
        }

        let scrollView = LibraryNoteScrollView()
        let clipView = LibraryNoteClipView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.verticalScroller?.controlSize = .small
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.usesPredominantAxisScrolling = true
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false
        clipView.drawsBackground = false
        clipView.backgroundColor = .clear
        scrollView.contentView = clipView
        scrollView.documentView = tableView

        noteListEmptyLabel.identifier = NSUserInterfaceItemIdentifier("LibraryNoteListEmptyLabel")
        noteListEmptyLabel.font = .systemFont(ofSize: 13, weight: .medium)
        noteListEmptyLabel.textColor = panelSecondaryTextColor()
        noteListEmptyLabel.alignment = .center
        noteListEmptyLabel.lineBreakMode = .byWordWrapping
        noteListEmptyLabel.maximumNumberOfLines = 2
        noteListEmptyLabel.isHidden = true

        let listContainer = NSView()
        listContainer.identifier = NSUserInterfaceItemIdentifier("LibraryNoteListContainer")
        listContainer.addSubview(scrollView)
        listContainer.addSubview(noteListEmptyLabel)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        noteListEmptyLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: listContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: listContainer.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: listContainer.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: listContainer.bottomAnchor),
            noteListEmptyLabel.leadingAnchor.constraint(
                equalTo: listContainer.leadingAnchor,
                constant: LibraryNotesLayout.noteListLeadingInset
            ),
            noteListEmptyLabel.trailingAnchor.constraint(
                equalTo: listContainer.trailingAnchor,
                constant: -LibraryNotesLayout.noteListLeadingInset
            ),
            noteListEmptyLabel.centerYAnchor.constraint(equalTo: listContainer.centerYAnchor, constant: -20)
        ])

        let stack = NSStackView(views: [listContainer])
        stack.identifier = NSUserInterfaceItemIdentifier("LibraryNoteListStack")
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 0
        stack.edgeInsets = NSEdgeInsets(
            top: LibraryNotesLayout.noteListTopInset,
            left: LibraryNotesLayout.noteListLeadingInset,
            bottom: LibraryNotesLayout.noteListBottomInset,
            right: LibraryNotesLayout.noteListTrailingInset
        )
        sidebar.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            stack.topAnchor.constraint(
                equalTo: sidebar.safeAreaLayoutGuide.topAnchor,
                constant: LibraryNotesLayout.noteListStackTopOffset
            ),
            stack.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor)
        ])
        let stackHorizontalInsets = stack.edgeInsets.left + stack.edgeInsets.right
        [listContainer].forEach {
            $0.widthAnchor.constraint(
                equalTo: stack.widthAnchor,
                constant: -stackHorizontalInsets
            ).isActive = true
        }
        return sidebar
    }

    func updateSidebarScopeButton() {
        let page: String
        if isShowingOverview { page = "总览" }
        else if sidebarPresentation == .tags { page = "标签" }
        else if sidebarPresentation == .tree { page = "目录" }
        else if case .tag = selectedScope { page = "标签" }
        else { page = "笔记" }
        navigationRail?.select(page)
        let title: String
        if !isShowingOverview && sidebarPresentation == .tags {
            title = "标签"
        } else if !isShowingOverview && sidebarPresentation == .list && selectedScope != .all && selectedScope != .recent {
            title = noteListTitle(for: selectedScope)
        } else if !isShowingOverview && selectedScope == .recent {
            title = "最近笔记"
        } else {
            title = page
        }
        if sidebarLibraryTitle.stringValue != title { sidebarLibraryTitle.stringValue = title }
    }

    func configureGalleryCollectionView() {
        let layout = LibraryWaterfallLayout()
        layout.delegate = self
        waterfallLayout = layout

        galleryCollectionView.identifier = NSUserInterfaceItemIdentifier("LibraryGalleryCollection")
        galleryCollectionView.setAccessibilityLabel("笔记瀑布流")
        galleryCollectionView.collectionViewLayout = layout
        galleryCollectionView.backgroundColors = [.clear]
        galleryCollectionView.isSelectable = true
        galleryCollectionView.allowsMultipleSelection = true
        galleryCollectionView.dataSource = self
        galleryCollectionView.delegate = self
        galleryCollectionView.register(
            LibraryGalleryItem.self,
            forItemWithIdentifier: LibraryGalleryItem.identifier
        )
        galleryCollectionView.register(
            LibraryGallerySectionHeaderView.self,
            forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
            withIdentifier: LibraryGallerySectionHeaderView.identifier
        )
        galleryCollectionView.onKeyCommand = { [weak self] command in
            self?.handleGalleryKeyCommand(command) ?? false
        }
        galleryCollectionView.onContextMenu = { [weak self] indexPath in
            self?.galleryContextMenuForLibrary(at: indexPath)
        }
        galleryCollectionView.onEscape = { [weak self] in
            guard let self else { return false }
            if !self.searchField.stringValue.isEmpty {
                return self.clearSearchFromKeyboard()
            }
            if self.selectedSmartCategory != .all {
                self.selectSmartCategory(.all)
                return true
            }
            return false
        }
        galleryCollectionView.onEdit = { [weak self] path, body in
            self?.beginGalleryEdit(at: path, body: body)
        }
    }

    func buildEditor() -> NSView {
        let editor = LibraryAdaptiveSurfaceView(color: LibraryNotesPalette.editorBackground)
        editor.translatesAutoresizingMaskIntoConstraints = false

        titleField.identifier = NSUserInterfaceItemIdentifier("LibraryNoteTitleField")
        titleField.setAccessibilityLabel("笔记标题")
        titleField.placeholderString = ""
        titleField.font = .systemFont(ofSize: LibraryNotesLayout.editorTitleFontSize, weight: .bold)
        titleField.textColor = panelPrimaryTextColor()
        titleField.alignment = .left
        titleField.lineBreakMode = .byTruncatingTail
        titleField.isBordered = false
        titleField.drawsBackground = false
        titleField.focusRingType = .none
        titleField.delegate = self
        titleField.isHidden = true
        titleField.setAccessibilityElement(false)

        statusLabel.identifier = NSUserInterfaceItemIdentifier("LibraryEditorStatusLabel")
        statusLabel.setAccessibilityLabel("编辑时间或保存状态")
        statusLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        statusLabel.textColor = OverviewMetrics.tertiaryText
        statusLabel.alignment = .right
        statusLabel.lineBreakMode = .byTruncatingTail
        wordCountLabel.identifier = NSUserInterfaceItemIdentifier("LibraryEditorWordCount")
        wordCountLabel.setAccessibilityLabel("字数")
        wordCountLabel.font = .monospacedDigitSystemFont(
            ofSize: 11,
            weight: .regular
        )
        wordCountLabel.textColor = OverviewMetrics.tertiaryText
        wordCountLabel.alignment = .right

        configureEditorTextView()
        createdDateLabel.identifier = NSUserInterfaceItemIdentifier("LibraryEditorCreatedDateLabel")
        createdDateLabel.setAccessibilityLabel("创建时间")
        createdDateLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        createdDateLabel.textColor = OverviewMetrics.tertiaryText
        createdDateLabel.alignment = .right
        createdDateLabel.lineBreakMode = .byTruncatingTail
        createdDateLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        wordCountLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        let scrollView = LibraryEditorScrollView()
        let clipView = EditorClipView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.verticalScroller?.controlSize = .small
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false
        clipView.drawsBackground = true
        clipView.backgroundColor = LibraryNotesPalette.editorBackground
        scrollView.contentView = clipView
        scrollView.documentView = editorTextView
        scrollView.onReadingMeasureChanged = { [weak self] in
            self?.layoutEditorStatusLabel()
        }
        scrollView.contentInsets = NSEdgeInsets(
            top: 0,
            left: 0,
            bottom: 0,
            right: LibraryNotesLayout.editorHorizontalInset
        )
        scrollView.scrollerInsets = NSEdgeInsets()

        let bodyContainer = NSView()
        bodyContainer.identifier = NSUserInterfaceItemIdentifier("LibraryEditorBodyContainer")
        bodyContainer.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        let footerInset = scrollView.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor, constant: -32)
        editorFooterInsetConstraint = footerInset
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: bodyContainer.topAnchor),
            footerInset
        ])

        let dates = NSStackView(views: [createdDateLabel, statusLabel])
        dates.orientation = .horizontal
        dates.alignment = .firstBaseline
        dates.spacing = 16
        bodyContainer.addSubview(dates)
        bodyContainer.addSubview(wordCountLabel)
        dates.translatesAutoresizingMaskIntoConstraints = false
        wordCountLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dates.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor, constant: -20),
            dates.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor, constant: -8),
            dates.leadingAnchor.constraint(greaterThanOrEqualTo: wordCountLabel.trailingAnchor, constant: 12),
            wordCountLabel.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 20),
            wordCountLabel.firstBaselineAnchor.constraint(equalTo: statusLabel.firstBaselineAnchor)
        ])

        noteLinksView.onOpen = { [weak self] url in
            self?.openLinkedNote(at: url)
        }

        let stack = NSStackView(views: [bodyContainer])
        stack.identifier = NSUserInterfaceItemIdentifier("LibraryEditorStack")
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.distribution = .fill
        stack.spacing = 0
        stack.setCustomSpacing(8, after: bodyContainer)
        stack.edgeInsets = NSEdgeInsets(
            top: 0,
            left: LibraryNotesLayout.editorHorizontalInset,
            bottom: LibraryNotesLayout.editorBottomInset,
            right: LibraryNotesLayout.editorHorizontalInset
        )

        configureGalleryCollectionView()
        let galleryScrollView = NSScrollView()
        galleryScrollView.identifier = NSUserInterfaceItemIdentifier("LibraryGalleryScroll")
        galleryScrollView.drawsBackground = false
        galleryScrollView.borderType = .noBorder
        galleryScrollView.hasVerticalScroller = true
        galleryScrollView.hasHorizontalScroller = false
        galleryScrollView.scrollerStyle = .overlay
        galleryScrollView.autohidesScrollers = true
        galleryScrollView.contentView.drawsBackground = false
        galleryScrollView.documentView = galleryCollectionView

        galleryEmptyLabel.identifier = NSUserInterfaceItemIdentifier("LibraryGalleryEmptyLabel")
        galleryEmptyLabel.font = .systemFont(ofSize: 13, weight: .medium)
        galleryEmptyLabel.textColor = panelTertiaryTextColor()
        galleryEmptyLabel.alignment = .center
        galleryEmptyLabel.lineBreakMode = .byWordWrapping
        galleryEmptyLabel.maximumNumberOfLines = 2
        galleryEmptyLabel.isHidden = true

        let waterfallContainer = LibraryWaterfallContainerView(
            galleryScrollView: galleryScrollView,
            emptyLabel: galleryEmptyLabel
        )
        waterfallContainer.translatesAutoresizingMaskIntoConstraints = false
        waterfallContainer.onSearchTextChanged = { [weak self] query in
            guard let self else { return }
            self.isUsingWaterfallInlineSearch = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            self.searchField.stringValue = query
            self.scheduleSearchReloadFromTyping(fromWaterfallInlineSearch: true)
        }
        waterfallContainer.onSearchKeyCommand = { [weak self] command in
            guard let self else { return false }
            self.flushPendingSearchReload()
            switch command {
            case .open:
                return self.loadFocusedNoteListResultFromSearch()
            case .moveDown:
                guard self.stepSearchResult(.next) else { return false }
                self.synchronizeGallerySelectionFromTable()
                self.window?.makeFirstResponder(self.galleryCollectionView)
                return true
            default:
                return false
            }
        }
        waterfallContainer.onSelectCategory = { [weak self] category in
            self?.selectSmartCategory(category)
        }
        waterfallContainer.onCreateNewNote = { [weak self] in
            self?.createNewNoteForLibrary()
        }
        waterfallContainerView = waterfallContainer

        editor.addSubview(stack)
        editor.addSubview(waterfallContainer)
        stack.translatesAutoresizingMaskIntoConstraints = false
        editorHomeConstraints = [
            stack.leadingAnchor.constraint(equalTo: editor.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: editor.trailingAnchor),
            stack.topAnchor.constraint(equalTo: editor.safeAreaLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: editor.bottomAnchor)
        ]
        NSLayoutConstraint.activate(editorHomeConstraints)
        NSLayoutConstraint.activate([
            waterfallContainer.leadingAnchor.constraint(equalTo: editor.leadingAnchor),
            waterfallContainer.trailingAnchor.constraint(equalTo: editor.trailingAnchor),
            waterfallContainer.topAnchor.constraint(equalTo: editor.safeAreaLayoutGuide.topAnchor),
            waterfallContainer.bottomAnchor.constraint(equalTo: editor.bottomAnchor)
        ])
        NSLayoutConstraint.activate([
            bodyContainer.widthAnchor.constraint(
                equalTo: stack.widthAnchor,
                constant: -LibraryNotesLayout.editorHorizontalInset
            )
        ])
        bodyContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true

        editorStackView = stack
        pinnedRelationsWidthConstraint = noteLinksView.widthAnchor.constraint(
            equalTo: stack.widthAnchor, constant: -(LibraryNotesLayout.editorHorizontalInset * 2)
        )
        editorTextView.addSubview(noteLinksView)
        noteLinksView.onPinChanged = { [weak self] pinned in
            guard let self, let stack = self.editorStackView else { return }
            self.pinnedRelationsWidthConstraint?.isActive = false
            if stack.arrangedSubviews.contains(self.noteLinksView) {
                stack.removeArrangedSubview(self.noteLinksView)
            }
            self.noteLinksView.removeFromSuperview()
            if pinned {
                self.noteLinksView.translatesAutoresizingMaskIntoConstraints = false
                stack.addArrangedSubview(self.noteLinksView)
                self.pinnedRelationsWidthConstraint?.isActive = true
            } else {
                self.noteLinksView.translatesAutoresizingMaskIntoConstraints = true
                self.editorTextView.addSubview(self.noteLinksView)
            }
            self.layoutEditorStatusLabel()
        }
        noteLinksView.onLayoutChanged = { [weak self] in self?.layoutEditorStatusLabel() }
        self.galleryScrollView = galleryScrollView
        let showsWaterfall = isShowingWaterfallCanvas
        stack.isHidden = showsWaterfall
        waterfallContainer.isHidden = !showsWaterfall
        galleryScrollView.isHidden = !showsWaterfall

        return editor
    }

    func buildDocumentTabHeader() -> NSView {
        documentTabsStack.orientation = .horizontal
        documentTabsStack.alignment = .centerY
        documentTabsStack.spacing = 1

        let scrollView = NSScrollView()
        scrollView.identifier = NSUserInterfaceItemIdentifier("LibraryDocumentTabs")
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = documentTabsStack
        documentTabsStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            documentTabsStack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            documentTabsStack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            documentTabsStack.heightAnchor.constraint(equalTo: scrollView.heightAnchor)
        ])
        let preferredWidth = scrollView.widthAnchor.constraint(equalToConstant: 96)
        preferredWidth.priority = .defaultHigh
        preferredWidth.isActive = true
        documentTabsWidthConstraint = preferredWidth

        let addButton = OverviewActionButton("", symbol: "plus") { [weak self] in
            self?.newDocumentTabPressed()
        }
        addButton.identifier = NSUserInterfaceItemIdentifier("LibraryNewDocumentTab")
        addButton.isBordered = false
        addButton.image = addButton.image?.withSymbolConfiguration(.init(pointSize: 13.5, weight: .medium))
        addButton.toolTip = "新标签页"
        addButton.setAccessibilityLabel("新标签页")
        addButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            addButton.widthAnchor.constraint(equalToConstant: 28),
            addButton.heightAnchor.constraint(equalToConstant: 28)
        ])

        let header = NSStackView(views: [scrollView, addButton])
        header.identifier = NSUserInterfaceItemIdentifier("LibraryDocumentTabHeader")
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 2
        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: 30)
        ])
        updateDocumentTabBar()
        return header
    }

    func updateDocumentTabBar() {
        guard !documentTabs.isEmpty else { return }
        let activeID = activeDocumentTab.id
        let home = isShowingOverview
        let hidesTabs = home || isShowingWaterfallCanvas
        let showsViewModeSwitcher = !home && sidebarPresentation == .list
        toolbarViewModeSwitcher.selection = noteListViewMode
        for item in window?.toolbar?.items ?? [] {
            if item.itemIdentifier == Self.pageTitleToolbarItemIdentifier { item.isHidden = !home }
            if item.itemIdentifier == Self.documentTabsToolbarItemIdentifier { item.isHidden = hidesTabs }
            if item.itemIdentifier == Self.viewModeSwitcherToolbarItemIdentifier { item.isHidden = !showsViewModeSwitcher }
        }
        let showsActiveDocument = !hidesTabs
        let signature = documentTabs.map {
            "\($0.id):\($0.url?.path ?? ""):\($0.title):\($0.isDirty):\($0.id == activeID && showsActiveDocument)"
        }.joined(separator: "|")
        guard signature != documentTabBarSignature else { return }
        documentTabBarSignature = signature
        let tabWidths = documentTabs.map {
            LibraryDocumentTabView.preferredWidth(title: $0.title, isDirty: $0.isDirty)
        }
        documentTabsWidthConstraint?.constant = min(
            tabWidths.reduce(0, +) + CGFloat(max(0, documentTabs.count - 1)) * documentTabsStack.spacing,
            380
        )
        documentTabsStack.arrangedSubviews.forEach {
            documentTabsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for tab in documentTabs {
            let tabView = LibraryDocumentTabView(tab: tab, selected: tab.id == activeID && showsActiveDocument)
            tabView.onSelect = { [weak self] in self?.activateDocumentTab(tab.id) }
            tabView.onClose = { [weak self] in self?.closeDocumentTab(tab.id) }
            documentTabsStack.addArrangedSubview(tabView)
        }
        documentTabsStack.layoutSubtreeIfNeeded()
        if let selectedView = documentTabsStack.arrangedSubviews.first(where: {
            ($0 as? LibraryDocumentTabView)?.tabID == activeID
        }) {
            selectedView.scrollToVisible(selectedView.bounds)
        }
    }

    @objc func newDocumentTabPressed() {
        guard beginLibraryPageNavigation(), leaveOverview() else { return }
        do {
            drainBackgroundAutosaves()
            try saveCurrentNoteIfNeeded()
            activeDocumentTab.url = selectedURL
            activeDocumentTab.isDirty = false
            let tab = LibraryDocumentTab()
            documentTabs.append(tab)
            activateDocumentTab(tab.id)
        } catch {
            presentErrorAlert(message: "无法新建标签页", details: error.localizedDescription)
        }
    }

    func activateDocumentTab(_ id: UUID, capturesCurrentDocument: Bool = true) {
        if galleryEditor != nil, !finishGalleryEdit() { return }
        guard let tab = documentTabs.first(where: { $0.id == id }) else { return }
        if isShowingOverview {
            guard leaveOverview() else { return }
            if activeDocumentTabID == tab.id {
                isViewingNoteFromWaterfall = true
                applyNoteListViewModeChrome(animated: false)
                updateDocumentTabBar()
                window?.makeFirstResponder(editorTextView)
                return
            }
        }
        if isShowingWaterfallCanvas && pendingGalleryEdit == nil {
            isViewingNoteFromWaterfall = true
            applyNoteListViewModeChrome(animated: false)
        }
        guard activeDocumentTabID != tab.id else { return }
        if capturesCurrentDocument {
            do {
                drainBackgroundAutosaves()
                try saveCurrentNoteIfNeeded()
            } catch {
                presentErrorAlert(message: "无法切换标签页", details: error.localizedDescription)
                return
            }
            activeDocumentTab.url = selectedURL
            activeDocumentTab.isDirty = false
        }
        activeDocumentTabID = tab.id
        cancelActiveNoteLoad()
        if let url = tab.url {
            let note = sourceCountSnapshot.first {
                $0.url.standardizedFileURL == url.standardizedFileURL
            } ?? NoteSearchResult(
                url: url,
                title: tab.title,
                snippet: "",
                modifiedAt: Date()
            )
            isActivatingDocumentTab = true
            load(note: note)
            isActivatingDocumentTab = false
        } else {
            isCreatingNewNote = true
            setSelectedURLForLibrary(nil)
            selectedSourceContents = nil
            selectedTags = []
            noteLinksView.update(.empty)
            setEditorEditable(true)
            applyDocument(title: "", body: "", tags: [])
            isDirty = false
            updateEditorStatus("")
        }
        updateDocumentTabBar()
        window?.makeFirstResponder(editorTextView)
    }

    func prepareDocumentTab(for note: NoteSearchResult) -> Bool {
        guard !isActivatingDocumentTab else { return false }
        if let existing = documentTabs.first(where: {
            $0.url?.standardizedFileURL == note.url.standardizedFileURL
        }), existing.id != activeDocumentTab.id {
            activateDocumentTab(existing.id)
            return true
        }
        // Commit tab identity together with the successfully loaded document.
        return false
    }

    func closeDocumentTab(_ id: UUID) {
        guard let index = documentTabs.firstIndex(where: { $0.id == id }) else { return }
        if documentTabs[index].id == activeDocumentTab.id {
            do {
                drainBackgroundAutosaves()
                try saveCurrentNoteIfNeeded()
            } catch {
                presentErrorAlert(message: "无法关闭标签页", details: error.localizedDescription)
                return
            }
        }
        do {
            drainBackgroundAutosaves()
            if let url = documentTabs[index].url {
                try retryFailedBackgroundAutosaves(documentIdentifier: url.standardizedFileURL.path)
            }
        } catch {
            presentErrorAlert(message: "无法关闭标签页", details: error.localizedDescription)
            return
        }
        let wasActive = documentTabs[index].id == activeDocumentTab.id
        if documentTabs.count == 1 {
            documentTabs.append(LibraryDocumentTab())
        }
        let nextID = wasActive
            ? documentTabs[index + 1 < documentTabs.count ? index + 1 : index - 1].id
            : nil
        documentTabs.remove(at: index)
        if let nextID {
            activateDocumentTab(nextID, capturesCurrentDocument: false)
        } else {
            updateDocumentTabBar()
        }
    }

    func configureEditorTextView() {
        editorTextView.setAccessibilityLabel("笔记内容")
        editorTextView.onAddMetadataTag = { [weak self] in self?.addSelectedNoteTagPressed() }
        editorTextView.commandDelegate = self
        editorTextView.delegate = self
        editorTextView.markdownPasteTheme = theme
        editorTextView.configureContextMenu = { [weak self] menu, event in
            guard let self else { return }
            self.configureEditorInsertContextMenu(menu)
            if let characterIndex = self.editorTextView.characterIndex(at: event) {
                if let link = self.editorTextView.linkReference(atCharacterIndex: characterIndex) {
                    _ = self.configureLinkContextMenuForLibrary(menu, for: link)
                } else if let attachment = self.editorTextView.fileAttachmentReference(atCharacterIndex: characterIndex) {
                    _ = self.configureAttachmentContextMenu(menu, forAttachment: attachment)
                } else {
                    _ = self.configureMarkdownTableContextMenuForLibrary(menu, atCharacterIndex: characterIndex)
                }
            }
        }
        editorTextView.contextMenuOptionsProvider = { [weak self] in
            self?.noteStore.enabledEditorContextMenuOptions ?? Set(EditorContextMenuOption.allCases)
        }
        editorTextView.onImageDisplayWidthChanged = { [weak self] fileURL, width in
            self?.noteStore.setLibraryImageDisplayWidth(width, for: fileURL)
        }
        editorTextView.imageDisplayWidthProvider = { [weak self] fileURL in
            self?.noteStore.libraryImageDisplayWidth(for: fileURL)
        }
        editorTextView.selectionMenuProvider = { [weak self] in
            self?.makeSelectionFormattingMenuForLibrary()
        }
        editorTextView.onTextInputStateChanged = { [weak self] in
            self?.updateEditorSlashSuggestions()
        }
        editorTextView.isRichText = true
        editorTextView.importsGraphics = false
        editorTextView.usesFontPanel = false
        editorTextView.isAutomaticDataDetectionEnabled = false
        editorTextView.isAutomaticQuoteSubstitutionEnabled = false
        editorTextView.isAutomaticDashSubstitutionEnabled = false
        editorTextView.isAutomaticTextReplacementEnabled = false
        editorTextView.isContinuousSpellCheckingEnabled = noteStore.spellCheckingEnabled
        editorTextView.allowsUndo = true
        editorTextView.font = theme.bodyFont
        editorTextView.backgroundColor = .clear
        editorTextView.drawsBackground = false
        editorTextView.textColor = theme.textColor
        editorTextView.insertionPointColor = theme.accentColor
        editorTextView.selectedTextAttributes = [
            .backgroundColor: theme.accentColor.withAlphaComponent(0.24)
        ]
        editorTextView.isVerticallyResizable = true
        editorTextView.isHorizontallyResizable = false
        editorTextView.textContainerInset = NSSize(
            width: LibraryNotesLayout.editorTextContainerHorizontalInset,
            height: 14
        )
        editorTextView.textContainer?.lineFragmentPadding = 0
        editorTextView.typingAttributes = theme.baseAttributes(for: .paragraph)
        editorSuggestionController.view.identifier = NSUserInterfaceItemIdentifier(
            "LibraryEditorSlashSuggestionPopover"
        )
        editorSuggestionController.view.isHidden = true
        editorSuggestionController.view.translatesAutoresizingMaskIntoConstraints = true
        editorSuggestionController.onSelect = { [weak self] index in
            self?.acceptEditorSlashSuggestion(at: index)
        }
    }

    func hostEditorSuggestionView(in host: NSView) {
        let suggestionView = editorSuggestionController.view
        guard suggestionView.superview !== host else { return }
        suggestionView.removeFromSuperview()
        host.addSubview(suggestionView, positioned: .above, relativeTo: nil)
    }
}
