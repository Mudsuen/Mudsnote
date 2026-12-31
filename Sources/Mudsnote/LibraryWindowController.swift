import AppKit
import Carbon.HIToolbox
import Foundation
import ImageIO
import MudsnoteCore
import UniformTypeIdentifiers

@MainActor
final class LibraryWindowController: NSWindowController,
    NSWindowDelegate,
    NSSplitViewDelegate,
    NSToolbarDelegate,
    NSToolbarItemValidation,
    NSTableViewDataSource,
    NSTableViewDelegate,
    NSCollectionViewDataSource,
    NSCollectionViewDelegate,
    LibraryWaterfallLayoutDelegate,
    NSOutlineViewDataSource,
    NSOutlineViewDelegate,
    NSSearchFieldDelegate,
    NSTextFieldDelegate,
    NSTextViewDelegate,
    MarkdownTextViewCommands,
    WindowOpacityAdjusting
{
    var documentIdentity = UUID()
    let noteStore: NoteStore
    let sidebarLibraryTitle = NSTextField(labelWithString: "目录")
    weak var sidebarSearchButton: NSButton?
    weak var sidebarSearchStatusView: NSStackView?
    var navigationRail: LibraryNavigationRail?
    weak var pageBackButton: NSButton?
    weak var pageForwardButton: NSButton?
    weak var sidebarToggleButton: NSButton?
    var pageBackStack: [LibraryPageState] = []
    var pageForwardStack: [LibraryPageState] = []
    var isRestoringLibraryPage = false
    var overviewSyncTask: Task<Void, Never>?
    var overviewState: NoteOverview? {
        didSet { if oldValue != overviewState { invalidateGalleryInputs() } }
    }
    var overviewView: LibraryOverviewView?
    var overviewHost: OverviewContentHost?
    var regularEditorView: NSView?
    var isShowingOverview = false
    var presentationCachePersistWorkItem: DispatchWorkItem?


    var floatingNotePaths: Set<String> = []

    let sourceOutlineView = LibrarySourceOutlineView()

    let tableView = LibraryNoteTableView()

    let galleryCollectionView = LibraryGalleryCollectionView()

    let searchField = LibrarySearchField(frame: .zero)

    let searchScopeControl = NSSegmentedControl(
        labels: ["当前", "所有"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )

    let noteListTitleLabel = NSTextField(labelWithString: "")

    let noteListCountLabel = NSTextField(labelWithString: "")

    let noteListEmptyLabel = NSTextField(labelWithString: "")

    let galleryEmptyLabel = NSTextField(labelWithString: "")

    let titleField = NSTextField(string: "")

    let editorTextView = MarkdownTextView(frame: .zero)

    let noteLinksView = NoteLinksView(frame: .zero)

    let attachmentQuickLookController = AttachmentQuickLookController()

    let createdDateLabel = NSTextField(labelWithString: "")

    let statusLabel = NSTextField(labelWithString: "")

    let wordCountLabel = NSTextField(labelWithString: "")

    var attachmentManagerWindowController: LibraryAttachmentManagerWindowController?

    static let navigationGroupToolbarItemIdentifier = NSToolbarItem.Identifier("mudsnote.library.toolbar.navigation")
    static let pageTitleToolbarItemIdentifier = NSToolbarItem.Identifier("mudsnote.library.toolbar.page-title")
    let toolbarPageTitle = ToolbarPageTitleView(text: "总览")

    static let toolbarIdentifier = NSToolbar.Identifier("mudsnote.library.toolbar")

    static let sourceTrackingSeparatorToolbarItemIdentifier = NSToolbarItem.Identifier("mudsnote.library.toolbar.source-separator")

    static let documentTabsToolbarItemIdentifier = NSToolbarItem.Identifier("mudsnote.library.toolbar.document-tabs")

    static let viewModeSwitcherToolbarItemIdentifier = NSToolbarItem.Identifier("mudsnote.library.toolbar.view-mode-switcher")
    let toolbarViewModeSwitcher = LibraryViewModeSwitcher()


    enum EditorStatusKind {
        case normal
        case failure
    }

    let onOpenInSeparateWindow: (URL) -> Void

    let onSave: (URL) -> Void

    let onClose: () -> Void

    let noteLoader: @Sendable (URL) throws -> LoadedLibraryNote

    let fileModificationDateLoader: @Sendable (URL) -> Date?

    let thumbnailDecoder: @Sendable (URL) -> CGImage?
    let galleryThumbnailDecoder: @Sendable (URL) -> CGImage?

    let backgroundAutosaveWillPersist: @Sendable () -> Void

    let persistenceErrorHandler: ((Error) -> Void)?

    let backgroundSourceCountWillLoad: @Sendable () -> Void

    let backgroundDeletionWillPersist: @Sendable () -> Void

    let fixtureWindowSize: NSSize?
    let usesCanonicalWindowSize: Bool

    let prefersExternalScreen: Bool

    var notes: [NoteSearchResult] = [] {
        didSet { if oldValue != notes { invalidateGalleryInputs() } }
    }

    private func invalidateGalleryInputs() {
        lastGalleryReloadSignature = nil
        galleryClassificationIsCurrent = false
    }

    var galleryClassificationIsCurrent = false
    var galleryPinnedPaths: Set<String> = []
    var galleryHeights = LibraryGalleryHeightCache()

    var listRows: [LibraryNoteListRow] = [] {
        didSet { rebuildThumbnailRowIndex() }
    }

    var gallerySections: [LibraryGallerySection] = [] {
        didSet {
            waterfallLayout?.resetPreparedGeometry()
            rebuildGalleryIndexes()
        }
    }

    var listRowByNotePath: [String: Int] = [:]
    var galleryIndexPathsByNotePath: [String: IndexPath] = [:]

    var visualQASelectedURL: URL?

    var noteListSortOrder: LibraryNoteSortOrder = .dateEdited

    var groupsNoteListByDate = true

    var noteListViewMode: LibraryNoteViewMode = .gallery

    var isViewingNoteFromWaterfall = false

    var isUsingWaterfallInlineSearch = false

    var waterfallContainerView: LibraryWaterfallContainerView?

    var waterfallLayout: LibraryWaterfallLayout?

    var smartClassification: LibrarySmartClassification = .empty

    var selectedSmartCategory: LibrarySmartCategoryID = .all

    var lastGalleryReloadSignature: Int?

    var isShowingWaterfallCanvas: Bool {
        guard !isShowingOverview else { return false }
        switch sidebarPresentation {
        case .list:
            return noteListViewMode == .gallery && !isViewingNoteFromWaterfall
        case .tags:
            return !isViewingNoteFromWaterfall
        case .tree:
            return !isViewingNoteFromWaterfall
        }
    }

    var isShowingFullBleedWaterfall: Bool {
        isShowingWaterfallCanvas && sidebarPresentation == .list
    }

    var sourceCountSnapshot: [NoteSearchResult] = [] {
        didSet {
            noteRelationsCache.removeAll()
            overviewView?.invalidateFileExistenceCache()
            refreshOverview()
        }
    }

    var trashedNotesSnapshot: [NoteSearchResult] = []

    var externallyOpenedDocumentsByPath: [String: NoteSearchResult] = [:]

    var selectedURL: URL?

    var unsavedDocumentID = UUID()

    var selectedSourceContents: String?

    var selectedTags: [String] = []

    var isDirty = false

    var isWindowClosed = false

    var autosaveTask: Task<Void, Never>?

    let autosavePersistenceQueue = DispatchQueue(
        label: "local.codex.mudsnote.library-autosave",
        qos: .utility
    )

    let libraryMutationQueue = DispatchQueue(
        label: "local.codex.mudsnote.library-mutations",
        qos: .userInitiated
    )

    let launchNoteCacheQueue = DispatchQueue(
        label: "local.codex.mudsnote.library-launch-note-cache",
        qos: .utility
    )

    let backgroundAutosaveResultStore = LibraryBackgroundSaveResultStore()

    var backgroundAutosaveGeneration = 0

    var backgroundAutosaveIsActive = false

    var failedBackgroundAutosaveSnapshots: [Int: LibraryBackgroundSaveSnapshot] = [:]

    var backgroundAutosaveNeedsLatest = false

    var backgroundAutosaveActiveEditorRevision: Int?

    var backgroundAutosaveActivePreviousURL: URL?

    var deferredFileSystemChangesDuringAutosave = Set<LibraryFileSystemChange>()

    var noteLoadTask: Task<Void, Never>?

    var noteLoadGeneration = 0

    var noteLoadFallbackURL: URL?

    var persistedLaunchFallbackURL: URL?

    var notePrefetchTask: Task<Void, Never>?

    var searchReloadWorkItem: DispatchWorkItem?

    var searchResultsTask: Task<Void, Never>?

    var editorMetricsRefreshTask: Task<Void, Never>?

    var editorSearchHighlightRefreshTask: Task<Void, Never>?

    var noteLinksRefreshTask: Task<Void, Never>?

    var noteLinksRefreshGeneration = 0

    var noteRelationsCache: [URL: (body: String, relations: NoteLinkRelations)] = [:]

    var searchResultsGeneration = 0

    var activeSearchSession: NoteSearchSession?

    var sourceSnapshotValidationTask: Task<Void, Never>?

    var sourceSnapshotValidationGeneration = 0

    var sourceCountRefreshTask: Task<Void, Never>?

    var sourceCountRefreshGeneration = 0

    var hasLoadedSourceCounts = false

    var pendingDeletionPaths = Set<String>()

    var pendingDeletionBatchCount = 0

    var deletionBatchGeneration = 0

    let deletionResultStore = LibraryDeletionResultStore()

    var pendingDeletionWaiters: [CheckedContinuation<Void, Never>] = []

    var sourceInboxDirectory: URL?

    var hasPendingSearchReload = false

    var isSearchResultReloading = false

    var isLoadingInitialNote = false

    var suppressEditorChanges = false

    var hasEditorSearchHighlights = false

    var editorSearchHighlightRemovalScanCount = 0

    var editorContentRevision = 0

    var isEditorShowingMarkdownSource = false

    var suppressSelectionChanges = false

    var suppressGallerySelectionChanges = false

    var isCreatingNewNote = false

    var hasCenteredWindow = false

    var hasRequestedWindowPresentation = false

    var hasHydratedInitialNoteList = false

    var hasReleasedDeferredLaunchWork = false

    var selectedScope: LibraryScope = .all

    var sidebarPresentation: LibrarySidebarPresentation = .tree

    var selectedTreeNoteURL: URL?

    var documentTabs = [LibraryDocumentTab()]

    var activeDocumentTabID: UUID?

    let documentTabsStack = NSStackView()

    var documentTabsWidthConstraint: NSLayoutConstraint?

    var documentTabBarSignature = ""

    var isActivatingDocumentTab = false

    var activeDocumentTab: LibraryDocumentTab {
        documentTabs.first { $0.id == activeDocumentTabID } ?? documentTabs[0]
    }

    var sourceOutlineRootItems: [LibrarySourceOutlineItem] = []
    var sourceDirectoryRootItems: [LibrarySourceOutlineItem] = []
    var sourceTreeProjectionScope: LibraryScope = .all

    var sourceTreeNeedsScopeRebuild = false

    var sourceOutlineItemsByIdentifier: [String: LibrarySourceOutlineItem] = [:]

    var sourceOutlineItemsByScopeIdentifier: [String: LibrarySourceOutlineItem] = [:]

    var isSynchronizingSourceOutlineSelection = false

    var isRestoringSourceOutlineExpansion = false

    var sourceFolderRows: [LibraryFolderRow] = []

    var sourceFolderTreeRows: [LibraryFolderRow] = []

    var sourceTagNames: [String] = []

    var collapsedFolderPaths = Set<String>()

    var expandedFolderPaths = Set<String>()

    let loadedNoteCache = LoadedLibraryNoteCache(countLimit: 32)

    let thumbnailImageCache: NSCache<NSString, LibraryThumbnailCacheEntry> = {
        let cache = NSCache<NSString, LibraryThumbnailCacheEntry>()
        cache.countLimit = 96
        cache.totalCostLimit = 96 * 88 * 88 * 4
        return cache
    }()

    let galleryThumbnailImageCache: NSCache<NSString, LibraryThumbnailCacheEntry> = {
        let cache = NSCache<NSString, LibraryThumbnailCacheEntry>()
        cache.countLimit = 96
        cache.totalCostLimit = 96 * 320 * 224 * 4
        return cache
    }()

    var thumbnailImageLoadTasks: [String: Task<Void, Never>] = [:]

    var thumbnailRowsByPath: [String: IndexSet] = [:]

    var thumbnailItemsByPath: [String: Set<IndexPath>] = [:]

    var pendingThumbnailReloadPaths = Set<String>()

    var thumbnailReloadScheduled = false

    var thumbnailImageDecodeCountForLibrary = 0

    var thumbnailReloadBatchCountForLibrary = 0

    var sourceFoldersLoaded = false

    var sourceFoldersLoading = false

    var sourceFolderLoadGeneration = 0

    var tagMutationInProgress = false

    var sourceTagsLoaded = false

    var sourceTagsLoading = false

    var sourceTagLoadGeneration = 0

    var fullLibrarySnapshotReloadScheduled = false

    var isFullLibrarySnapshotLoading = false

    var fullLibrarySnapshotReloadGeneration = 0

    var librarySnapshotMutationGeneration = 0

    var fileSystemMonitor: LibraryFileSystemMonitor?

    var internallyMutatedPaths: [String: Date] = [:]

    var internallyMutatedDirectoryPaths: [String: Date] = [:]

    var sourceFoldersSectionCollapsed = false

    var sourceTagsSectionCollapsed = false

    var inlineFolderEditOperation: InlineFolderEditOperation?

    var inlineFolderEditField: NSTextField?

    var isCommittingInlineFolderEdit = false

    var inlineFolderEditHasReceivedFocus = false

    var linkEditorSheetController: LinkEditorSheetController?

    let editorSuggestionController = SuggestionPopoverController()

    var editorSlashSuggestion: (replacementRange: NSRange, commands: [SlashCommand])?

    var editorTagSuggestion: (replacementRange: NSRange, items: [String])?

    var editorNoteSuggestion: (replacementRange: NSRange, items: [NoteLinkItem])?

    var editorNoteSuggestionQuery: String?

    var editorNoteSuggestions: [NoteLinkItem] = []

    var editorNoteSuggestionTask: Task<Void, Never>?

    var editorSlashSuggestionLastInput: (caret: Int, prefixStart: Int, prefix: String)?

    var slashCommandInputSourceSession: any SlashCommandInputSourceSessioning = SlashCommandInputSourceSession()

    var editorSlashSuggestionInspectionLengthForLibrary = 0

    var isApplyingStoredSplitLayout = false

    var splitLayoutPersistenceWorkItem: DispatchWorkItem?

    var windowFramePersistenceWorkItem: DispatchWorkItem?

    weak var librarySplitView: NSSplitView?

    var librarySplitViewController: NSSplitViewController?

    weak var sourceSplitViewItem: NSSplitViewItem?

    weak var sourceListView: NSView?

    weak var sidebarTreeView: NSView?

    weak var sidebarNoteListView: NSView?

    weak var editorStackView: NSStackView?
    var editorHomeConstraints: [NSLayoutConstraint] = []
    var pendingGalleryEdit: (url: URL, body: Bool)?
    var galleryEditor: GalleryInlineEditor?
    var editorFooterInsetConstraint: NSLayoutConstraint?

    var pinnedRelationsWidthConstraint: NSLayoutConstraint?

    weak var galleryScrollView: NSScrollView?

    static let sourceCountSnapshotLimit = Int.max

    nonisolated static let noteListResultLimit = Int.max

    let theme = MarkdownEditorTheme(
        textColor: OverviewMetrics.primaryText,
        mutedTextColor: OverviewMetrics.secondaryText,
        accentColor: panelAccentColor(),
        bodyFont: .systemFont(ofSize: LibraryNotesLayout.editorBodyFontSize, weight: .regular),
        boldFont: .systemFont(ofSize: LibraryNotesLayout.editorBodyFontSize, weight: .bold),
        italicFont: NSFontManager.shared.convert(
            .systemFont(ofSize: LibraryNotesLayout.editorBodyFontSize, weight: .regular),
            toHaveTrait: .italicFontMask
        ),
        codeFont: .monospacedSystemFont(ofSize: LibraryNotesLayout.editorCodeFontSize, weight: .medium),
        lineSpacing: LibraryNotesLayout.editorLineSpacing,
        paragraphSpacing: LibraryNotesLayout.editorParagraphSpacing
    )

    init(
        noteStore: NoteStore,
        defersInitialNoteHydration: Bool = false,
        fixtureWindowSize: NSSize? = nil,
        usesCanonicalWindowSize: Bool = false,
        prefersExternalScreen: Bool = false,
        noteLoader: (@Sendable (URL) throws -> (title: String, body: String, tags: [String]))? = nil,
        fileModificationDateLoader: (@Sendable (URL) -> Date?)? = nil,
        thumbnailDecoder: (@Sendable (URL) -> CGImage?)? = nil,
        backgroundAutosaveWillPersist: @escaping @Sendable () -> Void = {},
        persistenceErrorHandler: ((Error) -> Void)? = nil,
        backgroundSourceCountWillLoad: @escaping @Sendable () -> Void = {},
        backgroundDeletionWillPersist: @escaping @Sendable () -> Void = {},
        onOpenInSeparateWindow: @escaping (URL) -> Void,
        onSave: @escaping (URL) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.noteStore = noteStore
        let migratedLayout = noteStore.migrateLibraryLayoutScaleIfNeeded(
            to: LibraryNotesLayout.storedLayoutScaleVersion,
            replacingDefaultPaneWidths: (source: 205, note: 200)
        )
        if migratedLayout {
            noteStore.libraryWindowFrame = LibraryNotesLayout.migratedDefaultWindowFrame(noteStore.libraryWindowFrame)
        }
        if let noteLoader {
            self.noteLoader = { url in
                let loaded = try noteLoader(url)
                return LoadedNoteDocument(
                    title: loaded.title,
                    body: loaded.body,
                    tags: loaded.tags,
                    sourceContents: try String(contentsOf: url, encoding: .utf8)
                )
            }
        } else {
            self.noteLoader = { try noteStore.loadNoteDocument(at: $0) }
        }
        self.fileModificationDateLoader = fileModificationDateLoader ?? Self.fileModificationDate(at:)
        self.thumbnailDecoder = thumbnailDecoder ?? Self.makeListThumbnailCGImage(at:)
        self.galleryThumbnailDecoder = thumbnailDecoder ?? Self.makeGalleryThumbnailCGImage(at:)
        self.backgroundAutosaveWillPersist = backgroundAutosaveWillPersist
        self.persistenceErrorHandler = persistenceErrorHandler
        self.backgroundSourceCountWillLoad = backgroundSourceCountWillLoad
        self.backgroundDeletionWillPersist = backgroundDeletionWillPersist
        self.fixtureWindowSize = fixtureWindowSize
        self.usesCanonicalWindowSize = usesCanonicalWindowSize
        self.prefersExternalScreen = prefersExternalScreen
        self.onOpenInSeparateWindow = onOpenInSeparateWindow
        self.onSave = onSave
        self.onClose = onClose
        self.noteListSortOrder = LibraryNoteSortOrder(rawValue: noteStore.libraryNoteSortOrderRawValue) ?? .dateEdited
        self.groupsNoteListByDate = noteStore.libraryGroupsNotesByDate
        self.noteListViewMode = LibraryNoteViewMode(rawValue: noteStore.libraryNoteViewModeRawValue) ?? .gallery
        self.isViewingNoteFromWaterfall = (self.noteListViewMode == .list)
        self.sidebarPresentation = LibrarySidebarPresentation(
            rawValue: noteStore.librarySidebarPresentationRawValue
        ) ?? .tree
        self.collapsedFolderPaths = noteStore.libraryCollapsedFolderPaths
        self.expandedFolderPaths = noteStore.libraryExpandedFolderPaths
        self.sourceFoldersSectionCollapsed = noteStore.libraryFoldersSectionCollapsed
        self.sourceTagsSectionCollapsed = noteStore.libraryTagsSectionCollapsed

        let window = LibraryWindow(
            contentRect: NSRect(origin: .zero, size: LibraryNotesLayout.initialWindowSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "\(MudsnoteBrand.appName) 笔记"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = LibraryNotesPalette.shellBackground
        window.titlebarSeparatorStyle = .none
        window.styleMask.insert(.fullSizeContentView)
        window.minSize = LibraryNotesLayout.minimumWindowSize
        window.toolbarStyle = .unifiedCompact
        window.isReleasedWhenClosed = false

        super.init(window: window)
        LibraryNoteRowView.selectionFillColor = NSColor.labelColor.withAlphaComponent(0.14)
        window.delegate = self
        buildUI()
        configureToolbar()
        if defersInitialNoteHydration {
            let preferredRootPaths = noteStore.preferredDirectories.map {
                $0.standardizedFileURL.path
            }
            let cachedPresentation = noteStore.cachedLibraryPresentationSnapshot(
                limit: Self.sourceCountSnapshotLimit
            ).filter { note in
                let notePath = note.url.standardizedFileURL.path
                return preferredRootPaths.contains {
                    notePath == $0 || notePath.hasPrefix($0 + "/")
                }
            }
            applyCachedSourceTags(from: cachedPresentation)
            reloadNotes(
                loadFirstIfNeeded: false,
                allNotesSnapshot: cachedPresentation.isEmpty
                    ? recentShellNoteResults(limit: Self.noteListResultLimit)
                    : cachedPresentation,
                refreshCounts: true
            )
        } else {
            hasHydratedInitialNoteList = true
            trashedNotesSnapshot = noteStore.listTrashedNotes(limit: Self.sourceCountSnapshotLimit)
            reloadNotes(
                loadFirstIfNeeded: true,
                allNotesSnapshot: allNoteResults(limit: Self.sourceCountSnapshotLimit)
            )
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter
    }()

    let noteListTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    let noteListWeekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "EEEE"
        return formatter
    }()

    let noteListShortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "yyyy/M/d"
        return formatter
    }()
}
