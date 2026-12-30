import Foundation
import MudsnoteSharedCore

/// `NoteStore` is the single public facade for all on-disk state that Mudsnote
/// persists: settings, migration, drafts, notes, tags, links, recent files, and search.
/// Behavior is split across focused extensions (Settings, Migration, Drafts, Notes,
/// Search, Tags, Links, LinkRelocation, LaunchCache, FloatingNote) so each responsibility
/// lives in its own file.
public final class NoteStore: @unchecked Sendable {
    public static let minimumPanelOpacity = 0.62
    public static let maximumPanelOpacity = 0.96
    public static let defaultPanelOpacity = 0.78
    public static let attachmentDirectoryName = "Attachments"
    static let searchIndexSchemaVersion = 13
    static let maximumSearchIndexedFileSize: UInt64 = 8 * 1_024 * 1_024
    static let maximumSearchIndexDiskCacheSize: UInt64 = 64 * 1_024 * 1_024

    let defaults: UserDefaults
    let fileManager: FileManager
    // Relocations update multiple notes; serialize mutations before acquiring file coordinators.
    let noteMutationLock = NSRecursiveLock()
    let overviewPersistenceLock = NSLock()
    let overviewSaveQueue = DispatchQueue(
        label: "local.codex.mudsnote.overview-persistence",
        qos: .utility
    )
    let overviewPendingLock = NSLock()
    var pendingOverviewImport: (local: NoteOverview, next: NoteOverview, snapshot: OverviewSnapshot)?
    var pendingOverviewSave: NoteOverview?
    var overviewSaveScheduled = false
    let appSupportDirectory: URL
    let searchIndexLock = NSLock()
    let searchIndexBuildLock = NSLock()
    let noteLinkIndexLock = NSLock()
    var cachedNoteLinkIndex: NoteLinkIndex?
    var cachedNoteLinkIndexRevision: UInt64 = 0
    let settingsCacheLock = NSLock()
    var cachedPinnedSnapshot: PinnedNotePathsCacheSnapshot?
    var hasPerformedPinnedNoteMigration = false
    var cachedFolderIconNames: [String: String]?
    var cachedLibraryImageDisplayWidths: [String: Double]?
    var searchIndexSnapshot: NoteSearchIndexSnapshot?
    var lastDiskLoadedSearchIndexSnapshot: NoteSearchIndexSnapshot?
    var dirtySearchIndexPaths = Set<String>()
    var searchIndexRequiresFullRefresh = false
    var searchIndexRevision: UInt64 = 0
    var sqliteIndexedRevision: UInt64?
    var searchIndexEntryReadCountForTesting = 0
    var searchIndexSignatureReadCountForTesting = 0
    var searchIndexBuildWillReadForTesting: (() -> Void)?
    var searchIndexEntryWillReadForTesting: (() -> Void)?
    var searchIndexEntryWillMatchForTesting: (() -> Void)?
    var searchIndexEntryContentAvailabilityForTesting: ((URL) -> Bool)?
    var updateNoteCommitHook: ((NoteUpdateCommitCheckpoint) throws -> Void)?
    let searchIndexSQLite: SQLiteFTSNoteIndex
    var searchIndexCacheURL: URL {
        appSupportDirectory
            .appendingPathComponent("SearchIndex", isDirectory: true)
            .appendingPathComponent("index-v2.sqlite", isDirectory: false)
    }

    public init(
        defaults: UserDefaults = .standard,
        legacyDefaults: UserDefaults? = UserDefaults(suiteName: "local.codex.quickmarkdown"),
        fileManager: FileManager = .default,
        appSupportDirectory: URL? = nil
    ) {
        self.defaults = defaults
        self.fileManager = fileManager
        Self.migrateLegacyDefaultsIfNeeded(defaults: defaults, legacyDefaults: legacyDefaults)
        let resolvedAppSupport = appSupportDirectory ?? Self.defaultAppSupportDirectory(fileManager: fileManager)
        self.appSupportDirectory = resolvedAppSupport
        self.searchIndexSQLite = SQLiteFTSNoteIndex(
            databaseURL: resolvedAppSupport
                .appendingPathComponent("SearchIndex", isDirectory: true)
                .appendingPathComponent("index-v2.sqlite", isDirectory: false)
        )
    }

    public func prepareNotesDirectoryForLaunch() async throws {
        try await Task.detached(priority: .userInitiated) { [self] in
            Self.recoverMigratedHomeDirectories(defaults: defaults, fileManager: fileManager)
            try ensureNotesDirectory()
        }.value
    }

    public static func defaultNotesDirectory(fileManager: FileManager = .default) -> URL {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents", isDirectory: true)
        return documents.appendingPathComponent("Mudsnote", isDirectory: true)
    }

    public static func defaultAppSupportDirectory(fileManager: FileManager = .default) -> URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("Mudsnote", isDirectory: true)
    }

    @_spi(Testing)
    public func setSearchIndexEntryWillMatchForTesting(
        _ hook: (@Sendable () -> Void)?
    ) {
        searchIndexEntryWillMatchForTesting = hook
    }

    func deduplicatedDirectories(_ directories: [URL]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []

        for directory in directories {
            let standardized = directory.standardizedFileURL
            if seen.insert(standardized.path).inserted {
                result.append(standardized)
            }
        }

        return result
    }
}

enum NoteUpdateCommitCheckpoint {
    case afterStaging
    case afterDestinationCommit
    case afterReferenceWrite
}

struct PinnedNoteFileStamp: Equatable {
    let exists: Bool
    let modifiedAt: Date?
    let fileSize: UInt64?
}

struct PinnedNotePathsCacheSnapshot {
    let rootPaths: [String]
    let localPaths: [String]
    let fileStamps: [String: PinnedNoteFileStamp]
    let resolvedPaths: [String]
    let resolvedPathSet: Set<String>
}

struct NoteSearchIndexSnapshot {
    let rootsKey: [String]
    let fileSignatures: [String: NoteSearchFileSignature]
    let entries: [NoteSearchIndexEntry]
}

struct NoteSearchFileSignature: Equatable {
    let modifiedAt: Date
    let createdAt: Date
    let fileSize: UInt64
}

struct NoteSearchIndexEntry {
    let url: URL
    let title: String
    let titleLower: String
    let body: String
    let bodyLower: String
    let snippet: String
    let modifiedAt: Date
    let createdAt: Date
    let tags: [String]
    let tagsLower: [String]
    let linkTargets: [NoteLinkTarget]
    let hasAttachments: Bool
    let thumbnailURL: URL?
    let isContentIndexed: Bool

    var result: NoteSearchResult {
        NoteSearchResult(
            url: url,
            title: title,
            snippet: snippet,
            modifiedAt: modifiedAt,
            createdAt: createdAt,
            tags: tags,
            hasAttachments: hasAttachments,
            thumbnailURL: thumbnailURL
        )
    }
}

enum NoteStoreDefaultsKey {
    static let hotKey = "mudsnote.hotkey"
    static let floatingHotKey = "mudsnote.floatingHotKey"
    static let saveShortcut = "mudsnote.saveShortcut"
    static let notesDirectory = "mudsnote.notesDirectory"
    static let extraDirectories = "mudsnote.extraDirectories"
    static let panelOpacity = "mudsnote.panelOpacity"
    static let revealSavedNoteInFinder = "mudsnote.revealSavedNoteInFinder"
    static let floatingNoteStaysOnTop = "mudsnote.floatingNoteStaysOnTop"
    static let showMenuBarIcon = "mudsnote.showMenuBarIcon"
    static let spellCheckingEnabled = "mudsnote.spellCheckingEnabled"
    static let themeColorIdentifier = "mudsnote.themeColorIdentifier"
    static let searchDefaultScope = "mudsnote.search.defaultScope"
    static let includesArchivedNotesInSearch = "mudsnote.search.includesArchivedNotes"
    static let aiMemoryDailySyncEnabled = "mudsnote.aiMemory.dailySyncEnabled"
    static let aiMemoryLastSyncDate = "mudsnote.aiMemory.lastSyncDate"
    static let editorContextMenuItems = "mudsnote.editor.contextMenuItems"
    static let selectionToolbarItems = "mudsnote.editor.selectionToolbarItems"
    static let libraryNoteSortOrder = "mudsnote.library.noteSortOrder"
    static let libraryGroupsNotesByDate = "mudsnote.library.groupsNotesByDate"
    static let libraryNoteViewMode = "mudsnote.library.noteViewMode"
    static let libraryOverviewMode = "mudsnote.library.overviewMode"
    static let libraryOverviewMapStructure = "mudsnote.library.overviewMapStructure"
    static let libraryOverviewCollapsedNodes = "mudsnote.library.overviewCollapsedNodes"
    static let libraryIncludesSubfolderNotes = "mudsnote.library.includesSubfolderNotes"
    static let libraryImageDisplayWidths = "mudsnote.library.imageDisplayWidths"
    static let libraryPinnedNotePaths = "mudsnote.library.pinnedNotePaths"
    static let libraryCollapsedFolderPaths = "mudsnote.library.collapsedFolderPaths"
    static let libraryExpandedFolderPaths = "mudsnote.library.expandedFolderPaths"
    static let libraryFolderOrderPaths = "mudsnote.library.folderOrderPaths"
    static let libraryFolderIconNames = "mudsnote.library.folderIconNames"
    static let libraryFoldersSectionCollapsed = "mudsnote.library.foldersSectionCollapsed"
    static let libraryTagsSectionCollapsed = "mudsnote.library.tagsSectionCollapsed"
    static let librarySourceColumnWidth = "mudsnote.library.sourceColumnWidth"
    static let libraryNoteColumnWidth = "mudsnote.library.noteColumnWidth"
    static let librarySourceListVisible = "mudsnote.library.sourceListVisible"
    static let librarySidebarPresentation = "mudsnote.library.sidebarPresentation"
    static let libraryLayoutScaleVersion = "mudsnote.library.layoutScaleVersion"
    static let libraryFrameX = "mudsnote.library.frameX"
    static let libraryFrameY = "mudsnote.library.frameY"
    static let libraryFrameWidth = "mudsnote.library.frameWidth"
    static let libraryFrameHeight = "mudsnote.library.frameHeight"
    static let aiEnabled = "mudsnote.ai.enabled"
    static let aiCodexExecutablePath = "mudsnote.ai.codexExecutablePath"
    static let recentFiles = "mudsnote.recentFiles"
    static let recentFileMetadata = "mudsnote.recentFileMetadata"
    static let trashedNotesMetadata = "mudsnote.trashedNotesMetadata"
    static let quickCaptureFrameX = "mudsnote.quickCaptureFrameX"
    static let quickCaptureFrameY = "mudsnote.quickCaptureFrameY"
    static let quickCaptureFrameWidth = "mudsnote.quickCaptureFrameWidth"
    static let quickCaptureFrameHeight = "mudsnote.quickCaptureFrameHeight"
    static let floatingFrameX = "mudsnote.floatingFrameX"
    static let floatingFrameY = "mudsnote.floatingFrameY"
    static let floatingFrameWidth = "mudsnote.floatingFrameWidth"
    static let floatingFrameHeight = "mudsnote.floatingFrameHeight"
}
