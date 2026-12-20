import CryptoKit
import Foundation
import MudsnoteSharedCore

enum DirectoryWriteCoordinationMode: Equatable {
    case coordinated
    case uncoordinatedForTesting
}

actor MarkdownFileStore {
    private struct PendingWriteReceipt: Codable {
        var version: Int
        var pendingID: UUID
        var libraryID: String
        var targetRelativePath: String
        var noteDigest: String
    }

    private struct PendingWriteClaim: Codable {
        var version: Int
        var pendingID: UUID
        var targetRelativePath: String
    }

    private struct SearchCacheEntry {
        var modifiedAt: Date
        var byteCount: Int
        var fileIdentity: String
        var markdown: String
    }

    private struct ListMetadataCacheEntry {
        var modifiedAt: Date
        var byteCount: Int
        var fileIdentity: String
        var metadata: MarkdownListMetadata
    }

    private struct PendingListMetadata {
        var fileIndex: Int
        var url: URL
        var relativePath: String
        var modifiedAt: Date
        var byteCount: Int
        var fileIdentity: String
    }

    private final class LibraryInventoryState {
        let enumerator: FileManager.DirectoryEnumerator?
        var markdownFiles: [RecentMarkdownFile] = []
        var folderPaths = Set<String>()
        var attachments: [LibraryAttachment] = []
        var attachmentCount = 0
        var conflictWarnings: [String] = []
        var pendingListMetadata: [PendingListMetadata] = []
        var didOrderPendingListMetadata = false
        var isComplete = false
        var pinnedPaths: Set<String>?
        var trashedFiles: [TrashedMarkdownFile]?
        var smartFolders: [SmartFolderDefinition]?

        init(
            enumerator: FileManager.DirectoryEnumerator?,
            folderPaths: Set<String>
        ) {
            self.enumerator = enumerator
            self.folderPaths = folderPaths
            isComplete = enumerator == nil
        }
    }

    private struct MarkdownLinkRewriteBackup {
        var url: URL
        var relativePath: String
        var data: Data
    }

    private struct MarkdownTagRewriteBackup {
        var url: URL
        var relativePath: String
        var original: Data
        var updated: Data
    }

    private struct SmartFolderConfiguration: Codable {
        var version: Int
        var folders: [SmartFolderDefinition]
    }

    private struct SQLiteListMetadataPayload: Codable {
        var fileIdentity: String
        var galleryImagePath: String?
        var galleryChecklistItems: [MarkdownGalleryChecklistItem]
        var hasAttachments: Bool
        var hasChecklist: Bool
        var hasUncheckedChecklist: Bool
        var attachmentPaths: [String]
    }

    private var root: URL?
    private var cachedLibrarySnapshot: MarkdownLibrarySnapshot?
    private var libraryInventoryState: LibraryInventoryState?
    private var searchCache: [String: SearchCacheEntry] = [:]
    private var listMetadataCache: [String: ListMetadataCacheEntry] = [:]
    private var sqliteMetadataIndex: SQLiteFTSNoteIndex?
    private var sqliteIndexedPaths = Set<String>()
    private var didHydrateSQLiteMetadataCache = false
    private var reservedPendingTargets = Set<String>()
    private let fileManager = FileManager.default
    private let attachmentTextIndex: AttachmentTextIndex
    private let directoryWriteCoordinationMode: DirectoryWriteCoordinationMode

    init(
        attachmentTextIndex: AttachmentTextIndex = AttachmentTextIndex(),
        directoryWriteCoordinationMode: DirectoryWriteCoordinationMode = .coordinated
    ) {
        self.attachmentTextIndex = attachmentTextIndex
        self.directoryWriteCoordinationMode = directoryWriteCoordinationMode
    }

    func configure(root: URL) {
        self.root = root
        cachedLibrarySnapshot = nil
        libraryInventoryState = nil
        searchCache = [:]
        listMetadataCache = [:]
        sqliteIndexedPaths = []
        didHydrateSQLiteMetadataCache = false
        sqliteMetadataIndex?.close()
        sqliteMetadataIndex = Self.makeSQLiteMetadataIndex(for: root)
        reservedPendingTargets = []
    }

    private static func makeSQLiteMetadataIndex(for root: URL) -> SQLiteFTSNoteIndex? {
        guard let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let digest = SHA256.hash(data: Data(root.standardizedFileURL.path.utf8))
            .prefix(12)
            .map { String(format: "%02x", $0) }
            .joined()
        let dbURL = cachesDir
            .appendingPathComponent("MudsnoteIndex", isDirectory: true)
            .appendingPathComponent("ios-library-\(digest).sqlite")
        return SQLiteFTSNoteIndex(databaseURL: dbURL)
    }

    private func hydrateListMetadataFromSQLiteIfNeeded(root: URL) {
        guard !didHydrateSQLiteMetadataCache else { return }
        didHydrateSQLiteMetadataCache = true
        guard let sqliteMetadataIndex else { return }
        guard let records = sqliteMetadataIndex.loadAll(expectedRootsKey: [root.standardizedFileURL.path]) else {
            sqliteMetadataIndex.removeDatabaseFiles()
            sqliteIndexedPaths = []
            return
        }
        let decoder = JSONDecoder()
        for record in records {
            guard let extraData = record.extraJSON,
                  let payload = try? decoder.decode(SQLiteListMetadataPayload.self, from: extraData) else {
                continue
            }
            let metadata = MarkdownListMetadata(
                title: record.title,
                preview: record.snippet,
                galleryImagePath: payload.galleryImagePath,
                galleryChecklistItems: payload.galleryChecklistItems,
                hasAttachments: payload.hasAttachments,
                hasChecklist: payload.hasChecklist,
                hasUncheckedChecklist: payload.hasUncheckedChecklist,
                tags: record.tags,
                attachmentPaths: payload.attachmentPaths
            )
            listMetadataCache[record.path] = ListMetadataCacheEntry(
                modifiedAt: Date(timeIntervalSinceReferenceDate: record.modifiedAt),
                byteCount: Int(record.fileSize),
                fileIdentity: payload.fileIdentity,
                metadata: metadata
            )
            sqliteIndexedPaths.insert(record.path)
        }
    }

    func configureAndInitialize(root: URL) throws {
        configure(root: root)
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }
        try coordinatedDirectoryWrite(at: root) { coordinatedRoot in
            try FolderInitializer.initialize(coordinatedRoot)
        }
    }

    private static let libraryResourceKeys: Set<URLResourceKey> = [
        .contentModificationDateKey,
        .creationDateKey,
        .fileSizeKey,
        .fileResourceIdentifierKey,
        .isDirectoryKey,
        .isRegularFileKey,
        .isSymbolicLinkKey,
    ]

    func loadLibrarySnapshot() throws -> MarkdownLibrarySnapshot {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }

        libraryInventoryState = LibraryInventoryState(
            enumerator: fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: Array(Self.libraryResourceKeys),
                options: [.skipsHiddenFiles]
            ),
            folderPaths: []
        )
        return try loadNextLibraryPageWithinAccess(root: root, resourceKeys: Self.libraryResourceKeys)
    }

    func loadNextLibraryPage() throws -> MarkdownLibrarySnapshot {
        guard let root else { throw FolderAccessError.missingFolder }
        guard libraryInventoryState != nil else {
            return try loadLibrarySnapshot()
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }
        return try loadNextLibraryPageWithinAccess(root: root, resourceKeys: Self.libraryResourceKeys)
    }

    func loadLibraryContentPage(
        containing relativePath: String
    ) throws -> MarkdownLibrarySnapshot? {
        guard let root else { throw FolderAccessError.missingFolder }
        guard let state = libraryInventoryState else {
            return try loadLibrarySnapshot()
        }
        guard state.pendingListMetadata.contains(where: {
            $0.relativePath == relativePath
        }) else {
            return nil
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }
        return try loadNextLibraryPageWithinAccess(
            root: root,
            resourceKeys: Self.libraryResourceKeys,
            contentTargetPath: relativePath
        )
    }

    private func loadNextLibraryPageWithinAccess(
        root: URL,
        resourceKeys: Set<URLResourceKey>,
        contentTargetPath: String? = nil
    ) throws -> MarkdownLibrarySnapshot {
        guard let state = libraryInventoryState else {
            throw FolderAccessError.missingFolder
        }
        while !state.isComplete {
            guard let url = state.enumerator?.nextObject() as? URL else {
                state.isComplete = true
                break
            }
            let relativePath = Self.relativePath(for: url, root: root)
            guard let values = try? url.resourceValues(forKeys: resourceKeys) else {
                continue
            }
            if values.isSymbolicLink == true {
                state.enumerator?.skipDescendants()
                continue
            }
            if values.isDirectory == true {
                if url.lastPathComponent == "Attachments" {
                    if relativePath != "Attachments" {
                        state.enumerator?.skipDescendants()
                    }
                    continue
                }
                state.folderPaths.insert(relativePath)
                continue
            }
            guard values.isRegularFile == true else { continue }
            if relativePath.hasPrefix("Attachments/") {
                state.attachmentCount += 1
                state.attachments.append(LibraryAttachment(
                    id: relativePath,
                    relativePath: relativePath,
                    fileName: url.lastPathComponent,
                    modifiedAt: values.contentModificationDate ?? .distantPast,
                    byteCount: Int64(values.fileSize ?? 0),
                    kind: LibraryAttachment.Kind(fileExtension: url.pathExtension)
                ))
                continue
            }
            guard Self.isMarkdownURL(url) else { continue }
            if Self.isConflictCopyPath(relativePath) {
                state.conflictWarnings.append(relativePath)
            }
            let modifiedAt = values.contentModificationDate ?? .distantPast
            let byteCount = values.fileSize ?? 0
            let fileIdentity = Self.fileIdentity(values.fileResourceIdentifier)
            let fileIndex = state.markdownFiles.endIndex
            state.markdownFiles.append(RecentMarkdownFile(
                id: relativePath,
                relativePath: relativePath,
                title: url.deletingPathExtension().lastPathComponent,
                modifiedAt: modifiedAt,
                createdAt: values.creationDate ?? modifiedAt,
                isContentLoaded: false
            ))
            state.pendingListMetadata.append(PendingListMetadata(
                fileIndex: fileIndex,
                url: url,
                relativePath: relativePath,
                modifiedAt: modifiedAt,
                byteCount: byteCount,
                fileIdentity: fileIdentity
            ))
        }

        if !state.didOrderPendingListMetadata {
            state.pendingListMetadata.sort {
                if $0.modifiedAt != $1.modifiedAt {
                    return $0.modifiedAt > $1.modifiedAt
                }
                return $0.relativePath.localizedStandardCompare($1.relativePath)
                    == .orderedAscending
            }
            state.didOrderPendingListMetadata = true
        }

        let contentStartIndex: Int
        if let contentTargetPath,
           let targetIndex = state.pendingListMetadata.firstIndex(where: {
               $0.relativePath == contentTargetPath
           }) {
            contentStartIndex = targetIndex
        } else {
            contentStartIndex = 0
        }
        let contentEndIndex = min(
            state.pendingListMetadata.count,
            contentStartIndex + 40
        )
        if contentStartIndex < contentEndIndex {
            let page = Array(
                state.pendingListMetadata[contentStartIndex..<contentEndIndex]
            )
            var pendingSQLiteRecords: [SQLiteNoteIndexRecord] = []
            pendingSQLiteRecords.reserveCapacity(page.count)
            let payloadEncoder = JSONEncoder()
            for pending in page {
                let listMetadata = try metadataForList(
                    relativePath: pending.relativePath,
                    url: pending.url,
                    modifiedAt: pending.modifiedAt,
                    byteCount: pending.byteCount,
                    fileIdentity: pending.fileIdentity,
                    sqliteRecordsBatch: &pendingSQLiteRecords,
                    payloadEncoder: payloadEncoder
                )
                state.markdownFiles[pending.fileIndex].title = listMetadata.title
                state.markdownFiles[pending.fileIndex].preview = listMetadata.preview
                state.markdownFiles[pending.fileIndex].galleryImagePath =
                    listMetadata.galleryImagePath
                state.markdownFiles[pending.fileIndex].galleryChecklistItems =
                    listMetadata.galleryChecklistItems
                state.markdownFiles[pending.fileIndex].hasAttachments =
                    listMetadata.hasAttachments
                state.markdownFiles[pending.fileIndex].hasChecklist =
                    listMetadata.hasChecklist
                state.markdownFiles[pending.fileIndex].hasUncheckedChecklist =
                    listMetadata.hasUncheckedChecklist
                state.markdownFiles[pending.fileIndex].tags = listMetadata.tags
                state.markdownFiles[pending.fileIndex].isContentLoaded = true
            }
            if !pendingSQLiteRecords.isEmpty, let sqliteMetadataIndex {
                let wrote = sqliteMetadataIndex.applyIncrementalChanges(
                    rootsKey: [root.standardizedFileURL.path],
                    upserts: pendingSQLiteRecords,
                    deletes: []
                )
                if wrote {
                    for record in pendingSQLiteRecords {
                        sqliteIndexedPaths.insert(record.path)
                    }
                }
            }
            state.pendingListMetadata.removeSubrange(contentStartIndex..<contentEndIndex)
        }

        var attachmentOwners: [String: [LibraryAttachment.Owner]] = [:]
        for file in state.markdownFiles {
            guard let metadata = listMetadataCache[file.relativePath] else { continue }
            let owner = LibraryAttachment.Owner(
                id: "file:\(file.relativePath)",
                title: file.title,
                destination: .file(file.relativePath)
            )
            for attachmentPath in metadata.metadata.attachmentPaths {
                attachmentOwners[attachmentPath, default: []].append(owner)
            }
        }
        var attachments = state.attachments
        for index in attachments.indices {
            attachments[index].owners = attachmentOwners[attachments[index].relativePath] ?? []
        }

        let storedPinnedPaths: Set<String>
        if let cachedPinned = state.pinnedPaths {
            storedPinnedPaths = cachedPinned
        } else {
            let loaded = try loadPinnedPaths(root: root)
            state.pinnedPaths = loaded
            storedPinnedPaths = loaded
        }
        let activePaths = Set(state.markdownFiles.map(\.relativePath))
        if state.isComplete {
            listMetadataCache = listMetadataCache.filter { activePaths.contains($0.key) }
            let staleIndexedPaths = Array(sqliteIndexedPaths.subtracting(activePaths))
            if !staleIndexedPaths.isEmpty, let sqliteMetadataIndex {
                _ = sqliteMetadataIndex.applyIncrementalChanges(
                    rootsKey: [root.standardizedFileURL.path],
                    upserts: [],
                    deletes: staleIndexedPaths
                )
            }
            sqliteIndexedPaths.formIntersection(activePaths)
        }
        let pinnedPaths = storedPinnedPaths.intersection(activePaths)
        for index in state.markdownFiles.indices {
            state.markdownFiles[index].isPinned = pinnedPaths.contains(
                state.markdownFiles[index].relativePath
            )
        }
        let allFiles = state.markdownFiles.sorted(by: Self.notesOrder)
        let recentFiles = Array(allFiles.prefix(24))
        let trashedFiles: [TrashedMarkdownFile]
        if let cachedTrashed = state.trashedFiles {
            trashedFiles = cachedTrashed
        } else {
            let loaded = try loadTrashedFiles(root: root)
            state.trashedFiles = loaded
            trashedFiles = loaded
        }
        // Smart Folders are optional metadata. A damaged configuration must not
        // make the Markdown library unavailable; mutations still use the strict
        // loader below and preserve the unreadable file until the user repairs it.
        let smartFolders: [SmartFolderDefinition]
        if let cachedSmartFolders = state.smartFolders {
            smartFolders = cachedSmartFolders
        } else {
            let loaded = (try? loadSmartFolders(root: root)) ?? []
            state.smartFolders = loaded
            smartFolders = loaded
        }
        let snapshot = MarkdownLibrarySnapshot(
            inboxItems: [],
            allFiles: allFiles,
            recentFiles: recentFiles,
            hasMoreFiles: !state.pendingListMetadata.isEmpty,
            folders: LibraryFolderNode.makeTree(
                directoryPaths: state.folderPaths,
                files: state.markdownFiles
            ),
            trashedFiles: trashedFiles,
            attachments: attachments.sorted { $0.modifiedAt > $1.modifiedAt },
            smartFolders: smartFolders,
            summary: LibrarySummary(
                allNotesCount: state.markdownFiles.count,
                inboxCount: 0,
                attachmentCount: state.attachmentCount,
                recentlyDeletedCount: trashedFiles.count
            ),
            conflictWarnings: state.conflictWarnings.sorted()
        )
        cachedLibrarySnapshot = snapshot
        return snapshot
    }

    func loadInboxDeltaSnapshot() throws -> MarkdownLibrarySnapshot {
        try loadLibrarySnapshot()
    }

    func setPinned(_ isPinned: Bool, relativePath: String) throws {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        guard Self.isPinnableNotePath(relativePath),
              let url = AuthorizedLibraryPath.resolve(relativePath, within: root),
              Self.isMarkdownURL(url),
              fileManager.fileExists(atPath: url.path) else {
            throw MarkdownLifecycleError.noteNotFound
        }
        var pins = try loadPinnedPaths(root: root)
        if isPinned {
            pins.insert(relativePath)
        } else {
            pins.remove(relativePath)
        }
        try savePinnedPaths(pins, root: root)
        cachedLibrarySnapshot = nil
    }

    func createSmartFolder(_ definition: SmartFolderDefinition) throws -> SmartFolderDefinition {
        guard let root else { throw FolderAccessError.missingFolder }
        guard let normalized = definition.normalized else {
            throw SmartFolderStoreError.invalidDefinition
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        var folders = try loadSmartFolders(root: root)
        guard !folders.contains(where: { Self.sameSmartFolderName($0.name, normalized.name) }) else {
            throw SmartFolderStoreError.duplicateName
        }
        folders.append(normalized)
        folders.sort(by: Self.smartFolderOrder)
        try saveSmartFolders(folders, root: root)
        cachedLibrarySnapshot?.smartFolders = folders
        return normalized
    }

    func updateSmartFolder(_ definition: SmartFolderDefinition) throws -> SmartFolderDefinition {
        guard let root else { throw FolderAccessError.missingFolder }
        guard let normalized = definition.normalized else {
            throw SmartFolderStoreError.invalidDefinition
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        var folders = try loadSmartFolders(root: root)
        guard let index = folders.firstIndex(where: { $0.id == normalized.id }) else {
            throw SmartFolderStoreError.notFound
        }
        guard !folders.contains(where: {
            $0.id != normalized.id && Self.sameSmartFolderName($0.name, normalized.name)
        }) else { throw SmartFolderStoreError.duplicateName }
        folders[index] = normalized
        folders.sort(by: Self.smartFolderOrder)
        try saveSmartFolders(folders, root: root)
        cachedLibrarySnapshot?.smartFolders = folders
        return normalized
    }

    func deleteSmartFolder(id: UUID) throws {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        var folders = try loadSmartFolders(root: root)
        let originalCount = folders.count
        folders.removeAll(where: { $0.id == id })
        guard folders.count != originalCount else {
            throw SmartFolderStoreError.notFound
        }
        try saveSmartFolders(folders, root: root)
        cachedLibrarySnapshot?.smartFolders = folders
    }

    func setPinned(_ isPinned: Bool, relativePaths: [String]) throws {
        guard let root else { throw FolderAccessError.missingFolder }
        let paths = Array(Set(relativePaths)).sorted()
        guard !paths.isEmpty else { return }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        for relativePath in paths {
            guard Self.isPinnableNotePath(relativePath),
                  let url = AuthorizedLibraryPath.resolve(relativePath, within: root),
                  Self.isMarkdownURL(url),
                  fileManager.fileExists(atPath: url.path) else {
                throw MarkdownLifecycleError.noteNotFound
            }
        }
        var pins = try loadPinnedPaths(root: root)
        if isPinned {
            pins.formUnion(paths)
        } else {
            pins.subtract(paths)
        }
        try savePinnedPaths(pins, root: root)
        cachedLibrarySnapshot = nil
    }

    func createMarkdownDocument(inFolder relativeFolderPath: String? = nil) throws -> MarkdownDocument {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let directory = try userFolderURL(
            relativePath: relativeFolderPath,
            root: root,
            allowRoot: true
        )
        let destination = uniqueMarkdownURL(
            for: directory.appendingPathComponent("Untitled Note.md")
        )
        try Data().write(to: destination, options: .withoutOverwriting)
        let relativePath = Self.relativePath(for: destination, root: root)
        invalidateAfterMutation(relativePaths: [relativePath])
        return MarkdownDocument(
            id: relativePath,
            title: destination.deletingPathExtension().lastPathComponent,
            relativePath: relativePath,
            markdown: "",
            modifiedAt: modificationDate(for: destination),
            isNew: true
        )
    }

    func finalizeNewMarkdownDocument(
        relativePath: String,
        markdown: String,
        expectedMarkdown: String
    ) throws -> MarkdownDocument {
        let saved = try saveMarkdownDocument(
            relativePath: relativePath,
            markdown: markdown,
            expectedMarkdown: expectedMarkdown
        )
        guard let root,
              Self.isGeneratedUntitledNotePath(relativePath),
              let source = AuthorizedLibraryPath.resolve(relativePath, within: root) else {
            return saved
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let preferredStem = Self.portableNoteFilenameStem(from: markdown)
        guard preferredStem != source.deletingPathExtension().lastPathComponent else {
            return saved
        }
        let destination = uniqueMarkdownURL(
            for: source.deletingLastPathComponent().appendingPathComponent("\(preferredStem).md")
        )
        do {
            try coordinatedMove(from: source, to: destination)
            let renamedPath = Self.relativePath(for: destination, root: root)
            invalidateAfterMutation(relativePaths: [relativePath, renamedPath])
            return MarkdownDocument(
                id: renamedPath,
                title: preferredStem,
                relativePath: renamedPath,
                markdown: markdown,
                modifiedAt: modificationDate(for: destination) ?? saved.modifiedAt
            )
        } catch {
            return saved
        }
    }

    func discardEmptyNewMarkdownDocument(relativePath: String) throws {
        guard let root,
              Self.isGeneratedUntitledNotePath(relativePath),
              let url = AuthorizedLibraryPath.resolve(relativePath, within: root) else { return }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        guard fileManager.fileExists(atPath: url.path),
              try Data(contentsOf: url).isEmpty else { return }
        try fileManager.removeItem(at: url)
        invalidateAfterMutation(relativePaths: [relativePath])
    }

    func loadMarkdownDocument(relativePath: String) throws -> MarkdownDocument {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }
        guard let fileURL = AuthorizedLibraryPath.resolve(relativePath, within: root),
              Self.isMarkdownURL(fileURL) else {
            throw MarkdownDocumentError.invalidPath
        }

        return MarkdownDocument(
            id: relativePath,
            title: fileURL.deletingPathExtension().lastPathComponent,
            relativePath: relativePath,
            markdown: try String(contentsOf: fileURL, encoding: .utf8),
            modifiedAt: modificationDate(for: fileURL)
        )
    }

    func backlinks(to targetPath: String) throws -> [RecentMarkdownFile] {
        guard let root else { throw FolderAccessError.missingFolder }
        let snapshot = try cachedLibrarySnapshot ?? loadLibrarySnapshot()
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        var matches: [RecentMarkdownFile] = []
        for file in snapshot.allFiles where file.relativePath != targetPath {
            try Task.checkCancellation()
            guard let url = AuthorizedLibraryPath.resolve(file.relativePath, within: root) else { continue }
            let values = try url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .fileResourceIdentifierKey])
            let modifiedAt = values.contentModificationDate ?? file.modifiedAt
            let byteCount = values.fileSize ?? 0
            let identity = Self.fileIdentity(values.fileResourceIdentifier)
            let markdown: String
            if let cached = searchCache[file.relativePath], cached.modifiedAt == modifiedAt,
               cached.byteCount == byteCount, cached.fileIdentity == identity {
                markdown = cached.markdown
            } else {
                markdown = try String(contentsOf: url, encoding: .utf8)
                if byteCount <= 256 * 1_024 {
                    searchCache[file.relativePath] = SearchCacheEntry(modifiedAt: modifiedAt, byteCount: byteCount, fileIdentity: identity, markdown: markdown)
                    trimSearchCacheIfNeeded()
                }
            }
            if MarkdownNoteLink.destinations(in: markdown, from: file.relativePath).contains(targetPath) {
                matches.append(file)
            }
        }
        return matches.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func outgoingLinks(from sourcePath: String, markdown: String) throws -> [RecentMarkdownFile] {
        let snapshot = try cachedLibrarySnapshot ?? loadLibrarySnapshot()
        let destinations = Set(MarkdownNoteLink.destinations(in: markdown, from: sourcePath))
        guard !destinations.isEmpty else { return [] }
        return snapshot.allFiles
            .filter { $0.relativePath != sourcePath && destinations.contains($0.relativePath) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func relatedNotes(
        for targetPath: String,
        tags: [String],
        excluding excludedPaths: Set<String>,
        limit: Int = 5
    ) throws -> [RecentMarkdownFile] {
        guard limit > 0 else { return [] }
        let snapshot = try cachedLibrarySnapshot ?? loadLibrarySnapshot()
        let targetTagKeys = Set(tags.map(MarkdownTagSyntax.key))
        guard !targetTagKeys.isEmpty else { return [] }
        let scored: [(RecentMarkdownFile, Int)] = snapshot.allFiles.compactMap { file in
            guard file.relativePath != targetPath,
                  !excludedPaths.contains(file.relativePath),
                  !file.tags.isEmpty else { return nil }
            let overlap = Set(file.tags.map(MarkdownTagSyntax.key)).intersection(targetTagKeys).count
            guard overlap > 0 else { return nil }
            return (file, overlap)
        }
        return scored
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.modifiedAt > rhs.0.modifiedAt
            }
            .prefix(limit)
            .map(\.0)
    }

    func search(
        query: String,
        scope: MarkdownSearchScope = .all,
        filter: MarkdownSearchFilter = MarkdownSearchFilter(),
        limit: Int = 80
    ) async throws -> [MarkdownSearchResult] {
        guard let root else { throw FolderAccessError.missingFolder }
        let terms = MarkdownSearch.normalizedTerms(query)
        guard !terms.isEmpty else { return [] }
        var searchSnapshot: MarkdownLibrarySnapshot
        if let cachedLibrarySnapshot {
            searchSnapshot = cachedLibrarySnapshot
        } else {
            searchSnapshot = try loadLibrarySnapshot()
        }
        while searchSnapshot.hasMoreFiles {
            try Task.checkCancellation()
            searchSnapshot = try loadNextLibraryPage()
        }
        let files = searchSnapshot.allFiles
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }

        let ftsHitPaths: Set<String>?
        if let sqliteMetadataIndex,
           !sqliteIndexedPaths.isEmpty,
           let hits = sqliteMetadataIndex.search(query: query, limit: .max) {
            ftsHitPaths = Set(hits.map(\.path))
        } else {
            ftsHitPaths = nil
        }

        var matches: [MarkdownSearchResult] = []
        var activePaths = Set<String>()
        for file in files {
            try Task.checkCancellation()
            activePaths.insert(file.relativePath)
            guard filter.matches(file) else { continue }
            guard let url = AuthorizedLibraryPath.resolve(file.relativePath, within: root) else { continue }
            let values = try? url.resourceValues(
                forKeys: [.contentModificationDateKey, .fileSizeKey, .fileResourceIdentifierKey]
            )
            let modifiedAt = values?.contentModificationDate ?? file.modifiedAt
            let byteCount = values?.fileSize ?? 0
            let fileIdentity = Self.fileIdentity(values?.fileResourceIdentifier)
            if let ftsHitPaths,
               !ftsHitPaths.contains(file.relativePath),
               sqliteIndexedPaths.contains(file.relativePath),
               let cachedMeta = listMetadataCache[file.relativePath],
               cachedMeta.byteCount <= 64 * 1_024,
               !cachedMeta.metadata.hasAttachments,
               cachedMeta.modifiedAt == modifiedAt,
               cachedMeta.byteCount == byteCount,
               cachedMeta.fileIdentity == fileIdentity {
                let normalizedPath = NoteSearchTokenizer.normalized(file.relativePath)
                if !terms.contains(where: { normalizedPath.contains($0) }) {
                    continue
                }
            }
            let markdown: String
            if let cached = searchCache[file.relativePath],
               cached.modifiedAt == modifiedAt,
               cached.byteCount == byteCount,
               cached.fileIdentity == fileIdentity {
                markdown = cached.markdown
            } else {
                markdown = try boundedSearchText(from: url)
                if byteCount <= 256 * 1_024 {
                    searchCache[file.relativePath] = SearchCacheEntry(
                        modifiedAt: modifiedAt,
                        byteCount: byteCount,
                        fileIdentity: fileIdentity,
                        markdown: markdown
                    )
                    trimSearchCacheIfNeeded()
                } else {
                    searchCache.removeValue(forKey: file.relativePath)
                }
            }

            if let result = MarkdownSearch.match(
                file: file,
                markdown: markdown,
                terms: terms
            ) {
                matches.append(result)
            } else {
                let attachments = try await searchableAttachmentDocuments(
                    in: markdown,
                    root: root
                )
                if let result = MarkdownSearch.match(
                    file: file,
                    markdown: markdown,
                    terms: terms,
                    attachmentDocuments: attachments
                ) {
                    matches.append(result)
                }
            }
        }
        await attachmentTextIndex.flushCacheIfNeeded()
        searchCache = searchCache.filter { activePaths.contains($0.key) }

        return matches
            .sorted {
                if $0.score == $1.score { return $0.modifiedAt > $1.modifiedAt }
                return $0.score > $1.score
            }
            .prefix(limit)
            .map { $0 }
    }

    private func searchableAttachmentDocuments(
        in markdown: String,
        root: URL
    ) async throws -> [AttachmentSearchDocument] {
        var documents: [AttachmentSearchDocument] = []
        for relativePath in MarkdownAttachmentSearch.relativePaths(in: markdown) {
            try Task.checkCancellation()
            do {
                if let text = try await attachmentTextIndex.text(
                    relativePath: relativePath,
                    root: root
                ) {
                    documents.append(AttachmentSearchDocument(
                        relativePath: relativePath,
                        text: text
                    ))
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A damaged or unsupported attachment must not make note search fail.
                continue
            }
        }
        return documents
    }

    func attachmentSearchDocuments(in markdown: String) async throws -> [AttachmentSearchDocument] {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let documents = try await searchableAttachmentDocuments(in: markdown, root: root)
        await attachmentTextIndex.flushCacheIfNeeded()
        return documents
    }

    func prepareAttachmentPreview(relativePath: String) throws -> PreparedAttachmentPreview {
        guard let root else { throw FolderAccessError.missingFolder }
        var normalizedRelativePath = relativePath.removingPercentEncoding ?? relativePath
        while normalizedRelativePath.hasPrefix("./") {
            normalizedRelativePath = String(normalizedRelativePath.dropFirst(2))
        }
        while normalizedRelativePath.hasPrefix("../") {
            normalizedRelativePath = String(normalizedRelativePath.dropFirst(3))
        }
        guard let fileURL = AuthorizedLibraryPath.resolve(
            normalizedRelativePath,
            within: root,
            constrainedTo: "Attachments"
        ) else {
            throw AttachmentPreviewError.invalidPath
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }
        let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        let maximumBytes = CaptureAttachmentPolicy.maximumPreviewBytes(
            forPathExtension: fileURL.pathExtension
        )
        guard values.isRegularFile == true,
              let byteCount = values.fileSize,
              byteCount > 0,
              byteCount <= maximumBytes else {
            throw AttachmentPreviewError.invalidPath
        }

        let originalData = try coordinatedRead(at: fileURL)

        let previewDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("MudsnoteAttachmentPreview", isDirectory: true)
        try? fileManager.removeItem(at: previewDirectory)
        try fileManager.createDirectory(at: previewDirectory, withIntermediateDirectories: true)
        let previewURL = previewDirectory.appendingPathComponent(fileURL.lastPathComponent)
        try originalData.write(to: previewURL, options: .atomic)
        return PreparedAttachmentPreview(
            url: previewURL,
            relativePath: normalizedRelativePath,
            originalDigest: Data(SHA256.hash(data: originalData))
        )
    }

    func prepareCaptureAttachmentPreview(
        _ attachment: CaptureAttachment,
        index: Int
    ) throws -> PreparedAttachmentPreview {
        try CaptureAttachmentPolicy.validate([attachment])
        let previewDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("MudsnoteCaptureAttachmentPreview", isDirectory: true)
        try? fileManager.removeItem(at: previewDirectory)
        try fileManager.createDirectory(
            at: previewDirectory,
            withIntermediateDirectories: true
        )
        let previewURL = previewDirectory.appendingPathComponent(
            "attachment-\(index + 1).\(attachment.preferredExtension)"
        )
        try attachment.data.write(to: previewURL, options: .atomic)
        return PreparedAttachmentPreview(
            url: previewURL,
            relativePath: "draft/attachment-\(index + 1)",
            originalDigest: Data(SHA256.hash(data: attachment.data))
        )
    }

    func commitEditedAttachmentPreview(
        _ preview: PreparedAttachmentPreview,
        editedURL: URL
    ) throws -> Bool {
        guard let root else { throw FolderAccessError.missingFolder }
        guard preview.isPDF,
              editedURL.pathExtension.lowercased() == "pdf",
              let targetURL = AuthorizedLibraryPath.resolve(
                preview.relativePath,
                within: root,
                constrainedTo: "Attachments"
              ),
              targetURL.pathExtension.lowercased() == "pdf" else {
            throw AttachmentPreviewError.unsupportedEditing
        }

        let editedValues = try editedURL.resourceValues(
            forKeys: [.isRegularFileKey, .fileSizeKey]
        )
        guard editedValues.isRegularFile == true,
              let editedByteCount = editedValues.fileSize,
              editedByteCount > 0,
              editedByteCount <= CaptureAttachmentPolicy.maximumFileBytes else {
            throw AttachmentPreviewError.invalidPath
        }
        let editedData = try Data(contentsOf: editedURL, options: .mappedIfSafe)
        guard Data(SHA256.hash(data: editedData)) != preview.originalDigest else {
            return false
        }

        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var updateError: Error?
        coordinator.coordinate(
            writingItemAt: targetURL,
            options: .forReplacing,
            error: &coordinationError
        ) { coordinatedURL in
            do {
                let currentData = try Data(contentsOf: coordinatedURL, options: .mappedIfSafe)
                guard Data(SHA256.hash(data: currentData)) == preview.originalDigest else {
                    throw AttachmentPreviewError.changedExternally
                }
                try editedData.write(to: coordinatedURL, options: .atomic)
            } catch {
                updateError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let updateError { throw updateError }

        cachedLibrarySnapshot = nil
        searchCache.removeAll(keepingCapacity: true)
        return true
    }

    func loadAttachmentThumbnailData(relativePath: String) throws -> Data {
        guard let root else { throw FolderAccessError.missingFolder }
        guard let fileURL = AuthorizedLibraryPath.resolve(
            relativePath,
            within: root,
            constrainedTo: "Attachments"
        ) else {
            throw AttachmentPreviewError.invalidPath
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true,
              (values.fileSize ?? 0) <= CaptureAttachmentPolicy.maximumImageBytes else {
            throw AttachmentPreviewError.invalidPath
        }
        return try Data(contentsOf: fileURL, options: .mappedIfSafe)
    }

    func applyInboxMutation(_ mutation: InboxMutation) throws {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }

        let inboxURL = root.appendingPathComponent("Inbox.md")
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var mutationError: Error?
        coordinator.coordinate(writingItemAt: inboxURL, options: .forMerging, error: &coordinationError) { coordinatedURL in
            do {
                let markdown = try String(contentsOf: coordinatedURL, encoding: .utf8)
                var items = InboxParser.parse(markdown)
                guard let index = items.firstIndex(where: { $0.id == mutation.memoID }) else {
                    throw InboxMutationError.memoNotFound
                }

                switch mutation {
                case .delete:
                    items.remove(at: index)
                case .pin:
                    let item = items.remove(at: index)
                    items.insert(item, at: 0)
                case .addTag(_, let tag):
                    if let normalizedTag = MarkdownTagSyntax.normalizedTag(tag),
                       !items[index].tags.contains(where: {
                           MarkdownTagSyntax.key($0) == MarkdownTagSyntax.key(normalizedTag)
                       }) {
                        items[index].tags.append(normalizedTag)
                    }
                case .replaceBody(_, let expectedBody, let newBody):
                    guard items[index].body == expectedBody else {
                        throw InboxMutationError.memoChanged
                    }
                    items[index].body = newBody.trimmingCharacters(in: .whitespacesAndNewlines)
                case .replaceBodyAndTags(_, let expectedBody, let newBody, let tags):
                    guard items[index].body == expectedBody else {
                        throw InboxMutationError.memoChanged
                    }
                    items[index].body = newBody.trimmingCharacters(in: .whitespacesAndNewlines)
                    var seen = Set<String>()
                    items[index].tags = tags.compactMap(MarkdownTagSyntax.normalizedTag)
                        .filter { seen.insert(MarkdownTagSyntax.key($0)).inserted }
                }

                let updatedMarkdown = InboxParser.markdown(forDisplayItems: items)
                try updatedMarkdown.write(to: coordinatedURL, atomically: true, encoding: .utf8)
            } catch {
                mutationError = error
            }
        }

        if let coordinationError { throw coordinationError }
        if let mutationError { throw mutationError }
    }

    func mutateTag(
        _ sourceTagInput: String,
        mutation: MarkdownTagMutation
    ) throws -> MarkdownTagMutationResult {
        guard let sourceTag = MarkdownTagSyntax.normalizedTag(sourceTagInput) else {
            throw MarkdownTagMutationError.invalidTag
        }
        let replacementTag: String?
        switch mutation {
        case .rename(let input):
            guard let normalized = MarkdownTagSyntax.normalizedTag(input) else {
                throw MarkdownTagMutationError.invalidTag
            }
            replacementTag = normalized
        case .delete:
            replacementTag = nil
        }
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }

        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isRegularFileKey,
            .isSymbolicLinkKey,
        ]
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { throw MarkdownTagMutationError.notFound }

        var occurrenceCount = 0
        var updates: [MarkdownTagRewriteBackup] = []
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if values.isDirectory == true {
                if url.lastPathComponent == "Attachments" {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard values.isRegularFile == true,
                  Self.isMarkdownURL(url) else { continue }
            let original = try Data(contentsOf: url, options: .mappedIfSafe)
            guard let markdown = String(data: original, encoding: .utf8),
                  let rewrite = MarkdownTagSyntax.rewriting(
                    markdown,
                    tag: sourceTag,
                    mutation: mutation
                  ) else { continue }
            occurrenceCount += rewrite.occurrenceCount
            guard rewrite.markdown != markdown,
                  let updated = rewrite.markdown.data(using: .utf8) else { continue }
            updates.append(MarkdownTagRewriteBackup(
                url: url,
                relativePath: Self.relativePath(for: url, root: root),
                original: original,
                updated: updated
            ))
        }
        guard occurrenceCount > 0 else { throw MarkdownTagMutationError.notFound }

        var written: [MarkdownTagRewriteBackup] = []
        do {
            for update in updates {
                try coordinatedReplaceTagData(
                    at: update.url,
                    relativePath: update.relativePath,
                    expected: update.original,
                    replacement: update.updated
                )
                written.append(update)
            }
        } catch {
            var rollbackFailed = false
            for update in written.reversed() {
                do {
                    try coordinatedReplaceTagData(
                        at: update.url,
                        relativePath: update.relativePath,
                        expected: update.updated,
                        replacement: update.original
                    )
                } catch {
                    rollbackFailed = true
                }
            }
            if rollbackFailed { throw MarkdownTagMutationError.rollbackFailed }
            throw error
        }

        let changedPaths = updates.map(\.relativePath)
        cachedLibrarySnapshot = nil
        for path in changedPaths {
            searchCache.removeValue(forKey: path)
            listMetadataCache.removeValue(forKey: path)
            sqliteIndexedPaths.remove(path)
        }
        return MarkdownTagMutationResult(
            sourceTag: sourceTag,
            replacementTag: replacementTag,
            changedPaths: changedPaths,
            occurrenceCount: occurrenceCount
        )
    }

    func preparePendingWrite(for draft: CaptureDraft, root: URL, now: Date = Date()) async throws -> PendingWrite {
        guard draft.canSend else { throw CaptureDraftError.empty }
        try CaptureAttachmentPolicy.validate(draft.attachments)
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                root.stopAccessingSecurityScopedResource()
            }
        }
        let pendingID = UUID()
        let attachmentWrites = try attachmentWrites(
            for: draft.attachments,
            root: root,
            now: now,
            operationID: pendingID
        )
        let preferredStem = Self.captureNoteFilenameStem(for: draft)
        let directory = try userFolderURL(
            relativePath: draft.target.relativeFolderPath,
            root: root,
            allowRoot: true
        )
        let target = uniquePendingNoteURL(
            for: directory.appendingPathComponent("\(preferredStem).md")
        )
        let targetRelativePath = Self.relativePath(for: target, root: root)
        let markdown = Self.buildCapturedMarkdownBlock(
            for: draft,
            preferredStem: preferredStem,
            noteRelativePath: targetRelativePath,
            attachmentWrites: attachmentWrites,
            now: now
        )
        reservedPendingTargets.insert(target.standardizedFileURL.path)

        return PendingWrite(
            id: pendingID,
            createdAt: now,
            libraryID: LibraryIdentity.identifier(for: root),
            targetRelativePath: targetRelativePath,
            markdownBlock: markdown,
            attachments: attachmentWrites.map {
                PendingAttachment(relativePath: $0.relativePath, base64Data: $0.data.base64EncodedString())
            }
        )
    }

    func createCapturedMarkdown(
        from draft: CaptureDraft,
        root: URL,
        now: Date = Date()
    ) throws -> RecentMarkdownFile {
        guard draft.canSend else { throw CaptureDraftError.empty }
        try CaptureAttachmentPolicy.validate(draft.attachments)

        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }

        return try coordinatedDirectoryWrite(at: root) { coordinatedRoot in
            try createCapturedMarkdownWithinAccess(
                from: draft,
                root: coordinatedRoot,
                now: now
            )
        }
    }

    func releasePendingReservation(_ pending: PendingWrite, root: URL) {
        guard let target = AuthorizedLibraryPath.resolve(
            pending.targetRelativePath,
            within: root
        ) else { return }
        reservedPendingTargets.remove(target.standardizedFileURL.path)
    }

    func saveMarkdownDocument(
        relativePath: String,
        markdown: String,
        expectedMarkdown: String
    ) throws -> MarkdownDocument {
        guard let root else { throw FolderAccessError.missingFolder }
        guard let fileURL = AuthorizedLibraryPath.resolve(relativePath, within: root),
              Self.isMarkdownURL(fileURL) else {
            throw MarkdownDocumentError.invalidPath
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }

        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var saveError: Error?
        coordinator.coordinate(writingItemAt: fileURL, options: .forMerging, error: &coordinationError) { coordinatedURL in
            do {
                let current = try String(contentsOf: coordinatedURL, encoding: .utf8)
                guard current == expectedMarkdown else {
                    throw MarkdownDocumentError.changedExternally
                }
                try markdown.write(to: coordinatedURL, atomically: true, encoding: .utf8)
            } catch {
                saveError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let saveError { throw saveError }
        cachedLibrarySnapshot = nil
        searchCache.removeValue(forKey: relativePath)
        listMetadataCache.removeValue(forKey: relativePath)
        sqliteIndexedPaths.remove(relativePath)
        return MarkdownDocument(
            id: relativePath,
            title: fileURL.deletingPathExtension().lastPathComponent,
            relativePath: relativePath,
            markdown: markdown,
            modifiedAt: modificationDate(for: fileURL) ?? Date()
        )
    }

    func saveMarkdownDocumentCopy(
        relativePath: String,
        markdown: String
    ) throws -> MarkdownDocument {
        guard let root else { throw FolderAccessError.missingFolder }
        guard let source = AuthorizedLibraryPath.resolve(relativePath, within: root),
              Self.isMarkdownURL(source) else {
            throw MarkdownDocumentError.invalidPath
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let stem = relativePath == "Inbox.md"
            ? Self.portableNoteFilenameStem(from: markdown)
            : source.deletingPathExtension().lastPathComponent
        // Keep the directory so relative note and attachment links retain their meaning.
        let destination = uniqueMarkdownURL(
            for: source.deletingLastPathComponent().appendingPathComponent("\(stem) Copy.md")
        )
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var saveError: Error?
        coordinator.coordinate(writingItemAt: destination, options: [], error: &coordinationError) { coordinatedURL in
            do {
                // Another process can create the candidate after the name was selected.
                try Data(markdown.utf8).write(to: coordinatedURL, options: .withoutOverwriting)
            } catch {
                saveError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let saveError { throw saveError }
        let copiedPath = Self.relativePath(for: destination, root: root)
        invalidateAfterMutation(relativePaths: [copiedPath])
        return MarkdownDocument(
            id: copiedPath,
            title: destination.deletingPathExtension().lastPathComponent,
            relativePath: copiedPath,
            markdown: markdown,
            modifiedAt: modificationDate(for: destination) ?? Date()
        )
    }

    func attachToMarkdownDocument(
        relativePath: String,
        markdown: String,
        expectedMarkdown: String,
        attachment: CaptureAttachment,
        preservingNewState isNew: Bool = false,
        now: Date = Date()
    ) throws -> MarkdownDocument {
        guard let root else { throw FolderAccessError.missingFolder }
        try CaptureAttachmentPolicy.validate([attachment])
        let month = Self.monthFormatter.string(from: now)
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let timestamp = Self.attachmentFormatter.string(from: now)
        let requestedWrite = (
            relativePath: "Attachments/\(month)/\(attachment.filePrefix)-\(timestamp).\(attachment.preferredExtension)",
            data: attachment.data
        )
        guard let requestedURL = AuthorizedLibraryPath.resolve(
            requestedWrite.relativePath,
            within: root,
            constrainedTo: "Attachments"
        ) else {
            throw PendingWriteValidationError.invalidAttachmentPath
        }
        let destination = uniqueAttachmentDestination(for: requestedURL, root: root)
        let destinationPath = Self.relativePath(for: destination, root: root)
        let markdownDestinationPath = MarkdownAttachmentContract.relativeMarkdownDestination(
            attachmentRelativeToRoot: destinationPath,
            noteRelativeToRoot: relativePath
        )
        let reference = MarkdownAttachmentReference(
            relativePath: markdownDestinationPath,
            kind: attachment.referenceKind
        )
        let separator = markdown.isEmpty || markdown.hasSuffix("\n") ? "" : "\n"
        let updatedMarkdown = markdown + separator + reference.markdownLine + "\n"

        try fileManager.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try coordinatedWrite(requestedWrite.data, to: destination, options: .withoutOverwriting)
        do {
            let saved = try saveMarkdownDocument(
                relativePath: relativePath,
                markdown: updatedMarkdown,
                expectedMarkdown: expectedMarkdown
            )
            return MarkdownDocument(
                id: saved.id,
                title: saved.title,
                relativePath: saved.relativePath,
                markdown: saved.markdown,
                modifiedAt: saved.modifiedAt,
                isNew: isNew
            )
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    func removeAttachmentFromMarkdownDocument(
        relativePath: String,
        markdown: String,
        expectedMarkdown: String,
        attachmentLine: String
    ) throws -> MarkdownDocument {
        var lines = markdown.components(separatedBy: .newlines)
        guard let index = lines.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespaces) == attachmentLine.trimmingCharacters(in: .whitespaces)
        }) else {
            throw MarkdownDocumentError.attachmentReferenceNotFound
        }
        lines.remove(at: index)
        return try saveMarkdownDocument(
            relativePath: relativePath,
            markdown: lines.joined(separator: "\n"),
            expectedMarkdown: expectedMarkdown
        )
    }

    func renameAttachmentInMarkdownDocument(
        relativePath: String,
        markdown: String,
        expectedMarkdown: String,
        attachmentLine: String,
        attachmentRelativePath: String,
        to name: String
    ) throws -> MarkdownDocument {
        guard let root else { throw FolderAccessError.missingFolder }
        let normalizedVaultAttachmentPath = MarkdownAttachmentContract.normalizeVaultRelativePath(
            from: attachmentRelativePath,
            noteRelativeToRoot: relativePath
        ) ?? attachmentRelativePath
        let encodedVaultAttachmentPath = MarkdownAttachmentContract.encodePathForMarkdown(
            normalizedVaultAttachmentPath
        )
        guard markdown.components(separatedBy: .newlines).contains(where: {
            $0.trimmingCharacters(in: .whitespaces)
                == attachmentLine.trimmingCharacters(in: .whitespaces)
        }), (attachmentLine.contains(attachmentRelativePath)
            || attachmentLine.contains(normalizedVaultAttachmentPath)
            || attachmentLine.contains(encodedVaultAttachmentPath)) else {
            throw MarkdownDocumentError.attachmentReferenceNotFound
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        guard let source = AuthorizedLibraryPath.resolve(
            normalizedVaultAttachmentPath,
            within: root,
            constrainedTo: "Attachments"
        ), fileManager.fileExists(atPath: source.path) else {
            throw MarkdownDocumentError.attachmentReferenceNotFound
        }
        let baseName = try Self.validatedAttachmentBaseName(
            name,
            preservingExtension: source.pathExtension
        )
        let requested = source.deletingLastPathComponent()
            .appendingPathComponent(baseName)
            .appendingPathExtension(source.pathExtension)
        if requested.standardizedFileURL == source.standardizedFileURL {
            let documentURL = AuthorizedLibraryPath.resolve(relativePath, within: root)
            return MarkdownDocument(
                id: relativePath,
                title: ((relativePath as NSString).lastPathComponent as NSString).deletingPathExtension,
                relativePath: relativePath,
                markdown: markdown,
                modifiedAt: documentURL.flatMap(modificationDate(for:))
            )
        }

        if try attachmentIsReferencedOutsideDocument(
            normalizedVaultAttachmentPath,
            documentRelativePath: relativePath,
            root: root
        ) {
            throw MarkdownDocumentError.attachmentReferencedElsewhere
        }
        let destination = uniqueAttachmentDestination(for: requested, root: root)
        let destinationVaultPath = Self.relativePath(for: destination, root: root)
        let expectedRelativeToken = MarkdownAttachmentContract.relativeMarkdownDestination(
            attachmentRelativeToRoot: normalizedVaultAttachmentPath,
            noteRelativeToRoot: relativePath
        )
        let rawRelativeToken = MarkdownAttachmentContract.relativeMarkdownDestination(
            attachmentRelativeToRoot: normalizedVaultAttachmentPath,
            noteRelativeToRoot: relativePath,
            percentEncode: false
        )
        let usesRelativeToken = attachmentLine.contains(expectedRelativeToken)
            || attachmentLine.contains(rawRelativeToken)
        let oldToken: String
        if attachmentLine.contains(expectedRelativeToken) {
            oldToken = expectedRelativeToken
        } else if attachmentLine.contains(rawRelativeToken) {
            oldToken = rawRelativeToken
        } else if attachmentLine.contains(encodedVaultAttachmentPath) {
            oldToken = encodedVaultAttachmentPath
        } else {
            oldToken = normalizedVaultAttachmentPath
        }
        let destinationMarkdownPath = usesRelativeToken
            ? MarkdownAttachmentContract.relativeMarkdownDestination(
                attachmentRelativeToRoot: destinationVaultPath,
                noteRelativeToRoot: relativePath
            )
            : MarkdownAttachmentContract.encodePathForMarkdown(destinationVaultPath)
        let renamedLine = Self.renamedAttachmentLine(
            attachmentLine,
            oldPath: oldToken,
            newPath: destinationMarkdownPath
        )
        let updatedMarkdown = markdown.components(separatedBy: .newlines).map { line in
            if line.trimmingCharacters(in: .whitespaces)
                == attachmentLine.trimmingCharacters(in: .whitespaces) {
                return renamedLine
            }
            return line
                .replacingOccurrences(of: expectedRelativeToken, with: destinationMarkdownPath)
                .replacingOccurrences(of: rawRelativeToken, with: destinationMarkdownPath)
                .replacingOccurrences(of: encodedVaultAttachmentPath, with: destinationMarkdownPath)
                .replacingOccurrences(of: normalizedVaultAttachmentPath, with: destinationMarkdownPath)
        }.joined(separator: "\n")

        try coordinatedMove(from: source, to: destination)
        do {
            return try saveMarkdownDocument(
                relativePath: relativePath,
                markdown: updatedMarkdown,
                expectedMarkdown: expectedMarkdown
            )
        } catch {
            try? coordinatedMove(from: destination, to: source)
            throw error
        }
    }

    func duplicateMarkdownDocument(
        relativePath: String,
        now: Date = Date()
    ) throws -> RecentMarkdownFile {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        guard Self.isMutableNotePath(relativePath),
              let source = AuthorizedLibraryPath.resolve(relativePath, within: root),
              Self.isMarkdownURL(source),
              (try? source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            throw MarkdownLifecycleError.protectedNote
        }
        guard fileManager.fileExists(atPath: source.path) else {
            throw MarkdownLifecycleError.noteNotFound
        }
        let stem = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension.isEmpty ? "md" : source.pathExtension
        let requested = source.deletingLastPathComponent()
            .appendingPathComponent("\(stem) Copy.\(ext)")
        let destination = uniqueMarkdownURL(for: requested)
        try coordinatedCopy(from: source, to: destination)
        do {
            try fileManager.setAttributes(
                [.creationDate: now, .modificationDate: now],
                ofItemAtPath: destination.path
            )
            let duplicated = try recentFile(at: destination, root: root)
            invalidateAfterMutation(relativePaths: [duplicated.relativePath])
            return duplicated
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    func renameMarkdownDocument(
        relativePath: String,
        to name: String
    ) throws -> RecentMarkdownFile {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        guard Self.isMutableNotePath(relativePath),
              let source = AuthorizedLibraryPath.resolve(relativePath, within: root),
              Self.isMarkdownURL(source) else {
            throw MarkdownLifecycleError.protectedNote
        }
        guard fileManager.fileExists(atPath: source.path) else {
            throw MarkdownLifecycleError.noteNotFound
        }

        let stem = try Self.validatedNoteName(name)
        if source.deletingPathExtension().lastPathComponent == stem {
            return try recentFile(at: source, root: root)
        }
        let ext = source.pathExtension.isEmpty ? "md" : source.pathExtension
        let requested = source.deletingLastPathComponent()
            .appendingPathComponent("\(stem).\(ext)")
        let destination = uniqueMarkdownURL(for: requested)
        let destinationPath = Self.relativePath(for: destination, root: root)
        try coordinatedMove(from: source, to: destination)
        var linkBackups: [MarkdownLinkRewriteBackup] = []
        do {
            linkBackups = try rewriteNoteLinksAfterMove(
                from: relativePath,
                to: destinationPath,
                root: root
            )
            try replacePinnedPath(relativePath, with: destinationPath, root: root)
            let renamed = try recentFile(at: destination, root: root)
            invalidateAfterMutation(
                relativePaths: [relativePath, destinationPath] + linkBackups.map(\.relativePath)
            )
            return renamed
        } catch {
            restoreMarkdownLinkRewrites(linkBackups)
            try? coordinatedMove(from: destination, to: source)
            throw error
        }
    }

    func keepConflictCopy(relativePath: String) throws -> RecentMarkdownFile {
        guard let root else { throw FolderAccessError.missingFolder }
        guard Self.isMutableNotePath(relativePath),
              Self.isConflictCopyPath(relativePath),
              let source = AuthorizedLibraryPath.resolve(relativePath, within: root),
              Self.isMarkdownURL(source) else {
            throw MarkdownLifecycleError.invalidConflictCopy
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        guard fileManager.fileExists(atPath: source.path) else {
            throw MarkdownLifecycleError.noteNotFound
        }
        let recoveredStem = Self.recoveredConflictStem(
            source.deletingPathExtension().lastPathComponent
        )
        let ext = source.pathExtension.isEmpty ? "md" : source.pathExtension
        let requested = source.deletingLastPathComponent()
            .appendingPathComponent("\(recoveredStem).\(ext)")
        let destination = uniqueMarkdownURL(for: requested)
        let destinationPath = Self.relativePath(for: destination, root: root)
        try coordinatedMove(from: source, to: destination)
        do {
            try replacePinnedPath(relativePath, with: destinationPath, root: root)
            let recovered = try recentFile(at: destination, root: root)
            invalidateAfterMutation(relativePaths: [relativePath, destinationPath])
            return recovered
        } catch {
            try? coordinatedMove(from: destination, to: source)
            throw error
        }
    }

    @discardableResult
    func trashMarkdownDocument(
        relativePath: String,
        now: Date = Date()
    ) throws -> TrashedMarkdownFile {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        guard Self.isTrashableNotePath(relativePath),
              let source = AuthorizedLibraryPath.resolve(relativePath, within: root),
              Self.isMarkdownURL(source) else {
            throw MarkdownLifecycleError.protectedNote
        }
        guard fileManager.fileExists(atPath: source.path) else {
            throw MarkdownLifecycleError.noteNotFound
        }

        let trashID = UUID().uuidString.lowercased()
        let trashRoot = root.appendingPathComponent(".mudsnote/Trash", isDirectory: true)
        try fileManager.createDirectory(at: trashRoot, withIntermediateDirectories: true)
        let trashedFile = trashRoot.appendingPathComponent("\(trashID).md")
        let metadataURL = trashRoot.appendingPathComponent("\(trashID).json")
        let metadata = TrashedMarkdownMetadata(
            id: trashID,
            originalRelativePath: relativePath,
            title: source.deletingPathExtension().lastPathComponent,
            trashedAt: now,
            wasPinned: try loadPinnedPaths(root: root).contains(relativePath)
        )
        try JSONEncoder.mudsnote.encode(metadata).write(to: metadataURL, options: .atomic)
        do {
            try coordinatedMove(from: source, to: trashedFile)
            try removePinnedPath(relativePath, root: root)
        } catch {
            if fileManager.fileExists(atPath: trashedFile.path),
               !fileManager.fileExists(atPath: source.path) {
                try? coordinatedMove(from: trashedFile, to: source)
            }
            try? fileManager.removeItem(at: metadataURL)
            throw error
        }
        invalidateAfterMutation(relativePaths: [relativePath])
        return TrashedMarkdownFile(
            id: trashID,
            originalRelativePath: relativePath,
            title: metadata.title,
            trashedAt: now
        )
    }

    func trashMarkdownDocuments(
        relativePaths: [String],
        now: Date = Date()
    ) throws -> [TrashedMarkdownFile] {
        guard let root else { throw FolderAccessError.missingFolder }
        let paths = Array(Set(relativePaths)).sorted()
        guard !paths.isEmpty else { return [] }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        for relativePath in paths {
            guard Self.isTrashableNotePath(relativePath),
                  let source = AuthorizedLibraryPath.resolve(relativePath, within: root),
                  Self.isMarkdownURL(source),
                  fileManager.fileExists(atPath: source.path) else {
                throw MarkdownLifecycleError.protectedNote
            }
        }

        var trashed: [TrashedMarkdownFile] = []
        do {
            for path in paths {
                trashed.append(try trashMarkdownDocument(relativePath: path, now: now))
            }
            return trashed
        } catch {
            var rollbackFailed = false
            for item in trashed.reversed() {
                do {
                    _ = try restoreTrashedMarkdownDocument(id: item.id)
                } catch {
                    rollbackFailed = true
                }
            }
            if rollbackFailed { throw MarkdownLifecycleError.batchRollbackFailed }
            throw error
        }
    }

    func createFolder(named name: String, parentRelativePath: String? = nil) throws -> LibraryFolderNode {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let folderName = try Self.validatedFolderName(name)
        let parent = try userFolderURL(relativePath: parentRelativePath, root: root, allowRoot: true)
        let requested = parent.appendingPathComponent(folderName, isDirectory: true)
        let destination = uniqueFolderURL(for: requested)
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: false)
        cachedLibrarySnapshot = nil
        let relativePath = Self.relativePath(for: destination, root: root)
        return LibraryFolderNode(
            relativePath: relativePath,
            name: destination.lastPathComponent,
            directNoteCount: 0,
            totalNoteCount: 0,
            children: []
        )
    }

    func renameFolder(relativePath: String, to name: String) throws -> String {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let source = try userFolderURL(relativePath: relativePath, root: root)
        let folderName = try Self.validatedFolderName(name)
        if source.lastPathComponent == folderName { return relativePath }
        let notePaths = try markdownNotePaths(at: source, root: root)
        let requested = source.deletingLastPathComponent()
            .appendingPathComponent(folderName, isDirectory: true)
        let destination = uniqueFolderURL(for: requested)
        try coordinatedMove(from: source, to: destination)
        let newRelativePath = Self.relativePath(for: destination, root: root)
        let movedPaths = Dictionary(uniqueKeysWithValues: notePaths.map { path in
            (path, newRelativePath + path.dropFirst(relativePath.count))
        })
        var linkBackups: [MarkdownLinkRewriteBackup] = []
        do {
            linkBackups = try rewriteNoteLinksAfterMoves(movedPaths, root: root)
            try rewriteTrashedOriginalPathPrefix(
                from: relativePath,
                to: newRelativePath,
                root: root
            )
            try rewritePinnedPathPrefix(from: relativePath, to: newRelativePath, root: root)
        } catch {
            restoreMarkdownLinkRewrites(linkBackups)
            try? rewritePinnedPathPrefix(from: newRelativePath, to: relativePath, root: root)
            try? rewriteTrashedOriginalPathPrefix(
                from: newRelativePath,
                to: relativePath,
                root: root
            )
            try? coordinatedMove(from: destination, to: source)
            throw error
        }
        invalidatePathPrefix(relativePath)
        invalidateAfterMutation(relativePaths: linkBackups.map(\.relativePath))
        return newRelativePath
    }

    func moveFolder(relativePath: String, toParent targetParent: String?) throws -> String {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let source = try userFolderURL(relativePath: relativePath, root: root)
        if let targetParent,
           targetParent == relativePath || targetParent.hasPrefix(relativePath + "/") {
            throw MarkdownLifecycleError.invalidFolder
        }
        let targetDirectory = try userFolderURL(
            relativePath: targetParent,
            root: root,
            allowRoot: true
        )
        if source.deletingLastPathComponent().standardizedFileURL == targetDirectory.standardizedFileURL {
            return relativePath
        }
        let notePaths = try markdownNotePaths(at: source, root: root)
        let requested = targetDirectory.appendingPathComponent(
            source.lastPathComponent,
            isDirectory: true
        )
        let destination = uniqueFolderURL(for: requested)
        try coordinatedMove(from: source, to: destination)
        let newRelativePath = Self.relativePath(for: destination, root: root)
        let movedPaths = Dictionary(uniqueKeysWithValues: notePaths.map { path in
            (path, newRelativePath + path.dropFirst(relativePath.count))
        })
        var linkBackups: [MarkdownLinkRewriteBackup] = []
        do {
            linkBackups = try rewriteNoteLinksAfterMoves(movedPaths, root: root)
            try rewriteTrashedOriginalPathPrefix(
                from: relativePath,
                to: newRelativePath,
                root: root
            )
            try rewritePinnedPathPrefix(from: relativePath, to: newRelativePath, root: root)
        } catch {
            restoreMarkdownLinkRewrites(linkBackups)
            try? rewriteTrashedOriginalPathPrefix(
                from: newRelativePath,
                to: relativePath,
                root: root
            )
            try? rewritePinnedPathPrefix(from: newRelativePath, to: relativePath, root: root)
            try? coordinatedMove(from: destination, to: source)
            throw error
        }
        invalidatePathPrefix(relativePath)
        invalidatePathPrefix(newRelativePath)
        invalidateAfterMutation(relativePaths: linkBackups.map(\.relativePath))
        return newRelativePath
    }

    func moveMarkdownDocument(
        relativePath: String,
        toFolder targetFolder: String?
    ) throws -> RecentMarkdownFile {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        guard Self.isMutableNotePath(relativePath),
              let source = AuthorizedLibraryPath.resolve(relativePath, within: root),
              Self.isMarkdownURL(source) else {
            throw MarkdownLifecycleError.protectedNote
        }
        guard fileManager.fileExists(atPath: source.path) else {
            throw MarkdownLifecycleError.noteNotFound
        }
        let targetDirectory = try userFolderURL(
            relativePath: targetFolder,
            root: root,
            allowRoot: true
        )
        if source.deletingLastPathComponent().standardizedFileURL == targetDirectory.standardizedFileURL {
            return try recentFile(at: source, root: root)
        }
        let destination = uniqueMarkdownURL(
            for: targetDirectory.appendingPathComponent(source.lastPathComponent)
        )
        try coordinatedMove(from: source, to: destination)
        var linkBackups: [MarkdownLinkRewriteBackup] = []
        do {
            let moved = try recentFile(at: destination, root: root)
            linkBackups = try rewriteNoteLinksAfterMove(
                from: relativePath,
                to: moved.relativePath,
                root: root
            )
            try replacePinnedPath(relativePath, with: moved.relativePath, root: root)
            invalidateAfterMutation(
                relativePaths: [relativePath, moved.relativePath] + linkBackups.map(\.relativePath)
            )
            return moved
        } catch {
            restoreMarkdownLinkRewrites(linkBackups)
            try? coordinatedMove(from: destination, to: source)
            throw error
        }
    }

    func moveMarkdownDocuments(
        relativePaths: [String],
        toFolder targetFolder: String?
    ) throws -> [RecentMarkdownFile] {
        guard let root else { throw FolderAccessError.missingFolder }
        let paths = Array(Set(relativePaths)).sorted()
        guard !paths.isEmpty else { return [] }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let targetDirectory = try userFolderURL(
            relativePath: targetFolder,
            root: root,
            allowRoot: true
        )
        let sources: [(path: String, url: URL)] = try paths.map { path in
            guard Self.isMutableNotePath(path),
                  let source = AuthorizedLibraryPath.resolve(path, within: root),
                  Self.isMarkdownURL(source) else {
                throw MarkdownLifecycleError.protectedNote
            }
            guard fileManager.fileExists(atPath: source.path) else {
                throw MarkdownLifecycleError.noteNotFound
            }
            return (path, source)
        }
        let originalPins = try loadPinnedPaths(root: root)
        var moves: [(source: URL, destination: URL, oldPath: String, newPath: String)] = []
        var destinations: [URL] = []
        var linkBackups: [MarkdownLinkRewriteBackup] = []

        do {
            for item in sources {
                if item.url.deletingLastPathComponent().standardizedFileURL
                    == targetDirectory.standardizedFileURL {
                    destinations.append(item.url)
                    continue
                }
                let destination = uniqueMarkdownURL(
                    for: targetDirectory.appendingPathComponent(item.url.lastPathComponent)
                )
                try coordinatedMove(from: item.url, to: destination)
                let newPath = Self.relativePath(for: destination, root: root)
                moves.append((item.url, destination, item.path, newPath))
                destinations.append(destination)
            }
            linkBackups = try rewriteNoteLinksAfterMoves(
                Dictionary(uniqueKeysWithValues: moves.map { ($0.oldPath, $0.newPath) }),
                root: root
            )
            var updatedPins = originalPins
            for move in moves where updatedPins.remove(move.oldPath) != nil {
                updatedPins.insert(move.newPath)
            }
            if updatedPins != originalPins {
                try savePinnedPaths(updatedPins, root: root)
            }
            let moved = try destinations.map { try recentFile(at: $0, root: root) }
            invalidateAfterMutation(
                relativePaths: moves.flatMap { [$0.oldPath, $0.newPath] }
                    + linkBackups.map(\.relativePath)
            )
            return moved
        } catch {
            var rollbackFailed = false
            restoreMarkdownLinkRewrites(linkBackups)
            for move in moves.reversed() {
                do {
                    try coordinatedMove(from: move.destination, to: move.source)
                } catch {
                    rollbackFailed = true
                }
            }
            do {
                try savePinnedPaths(originalPins, root: root)
            } catch {
                rollbackFailed = true
            }
            invalidateAfterMutation(
                relativePaths: moves.flatMap { [$0.oldPath, $0.newPath] }
                    + linkBackups.map(\.relativePath)
            )
            if rollbackFailed { throw MarkdownLifecycleError.batchRollbackFailed }
            throw error
        }
    }

    func trashFolder(relativePath: String, now: Date = Date()) throws {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let folder = try userFolderURL(relativePath: relativePath, root: root)
        let inventory = try folderDeletionInventory(at: folder, root: root)
        var trashed: [TrashedMarkdownFile] = []
        do {
            for notePath in inventory.notePaths {
                trashed.append(try trashMarkdownDocument(relativePath: notePath, now: now))
            }
            for directory in inventory.directoriesDeepestFirst {
                let remaining = try fileManager.contentsOfDirectory(atPath: directory.path)
                guard remaining.isEmpty else {
                    throw MarkdownLifecycleError.folderContainsUnsupportedItems
                }
                try fileManager.removeItem(at: directory)
            }
        } catch {
            for item in trashed.reversed() {
                _ = try? restoreTrashedMarkdownDocument(id: item.id)
            }
            throw error
        }
        invalidatePathPrefix(relativePath)
    }

    func restoreTrashedMarkdownDocument(id: String) throws -> RecentMarkdownFile {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let item = try trashItem(id: id, root: root)
        guard Self.isTrashableNotePath(item.originalRelativePath),
              let requestedDestination = AuthorizedLibraryPath.resolve(item.originalRelativePath, within: root) else {
            throw MarkdownLifecycleError.invalidTrashMetadata
        }
        let destination = uniqueMarkdownURL(for: requestedDestination)
        try fileManager.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try coordinatedMove(from: item.fileURL, to: destination)
        let relativePath = Self.relativePath(for: destination, root: root)
        do {
            if item.wasPinned {
                try addPinnedPath(relativePath, root: root)
            }
            try fileManager.removeItem(at: item.metadataURL)
        } catch {
            if item.wasPinned {
                try? removePinnedPath(relativePath, root: root)
            }
            try? coordinatedMove(from: destination, to: item.fileURL)
            throw error
        }
        invalidateAfterMutation(relativePaths: [relativePath])
        let modifiedAt = try destination.resourceValues(
            forKeys: [.contentModificationDateKey]
        ).contentModificationDate ?? .distantPast
        return RecentMarkdownFile(
            id: relativePath,
            relativePath: relativePath,
            title: destination.deletingPathExtension().lastPathComponent,
            modifiedAt: modifiedAt
        )
    }

    func restoreTrashedMarkdownDocuments(ids: [String]) throws -> [RecentMarkdownFile] {
        guard let root else { throw FolderAccessError.missingFolder }
        let normalizedIDs = Array(Set(ids.map { $0.lowercased() })).sorted()
        guard !normalizedIDs.isEmpty else { return [] }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }

        let items = try normalizedIDs.map { id in
            let item = try trashItem(id: id, root: root)
            guard Self.isTrashableNotePath(item.originalRelativePath),
                  let requestedDestination = AuthorizedLibraryPath.resolve(
                    item.originalRelativePath,
                    within: root
                  ) else {
                throw MarkdownLifecycleError.invalidTrashMetadata
            }
            return (
                item: item,
                requestedDestination: requestedDestination,
                metadata: try Data(contentsOf: item.metadataURL)
            )
        }
        let originalPins = try loadPinnedPaths(root: root)
        var moves: [(source: URL, destination: URL, relativePath: String)] = []
        var removedMetadata: [(url: URL, data: Data)] = []

        do {
            for entry in items {
                let destination = uniqueMarkdownURL(for: entry.requestedDestination)
                try fileManager.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try coordinatedMove(from: entry.item.fileURL, to: destination)
                moves.append((
                    entry.item.fileURL,
                    destination,
                    Self.relativePath(for: destination, root: root)
                ))
            }

            var updatedPins = originalPins
            for (index, move) in moves.enumerated() where items[index].item.wasPinned {
                updatedPins.insert(move.relativePath)
            }
            if updatedPins != originalPins {
                try savePinnedPaths(updatedPins, root: root)
            }

            for entry in items {
                try fileManager.removeItem(at: entry.item.metadataURL)
                removedMetadata.append((entry.item.metadataURL, entry.metadata))
            }

            let restored = try moves.map { try recentFile(at: $0.destination, root: root) }
            invalidateAfterMutation(relativePaths: moves.map { $0.relativePath })
            return restored
        } catch {
            var rollbackFailed = false
            for metadata in removedMetadata.reversed() {
                do {
                    try metadata.data.write(to: metadata.url, options: .atomic)
                } catch {
                    rollbackFailed = true
                }
            }
            for move in moves.reversed() {
                do {
                    try coordinatedMove(from: move.destination, to: move.source)
                } catch {
                    rollbackFailed = true
                }
            }
            do {
                try savePinnedPaths(originalPins, root: root)
            } catch {
                rollbackFailed = true
            }
            if rollbackFailed { throw MarkdownLifecycleError.batchRollbackFailed }
            throw error
        }
    }

    func permanentlyDeleteTrashedMarkdownDocument(id: String) throws {
        guard let root else { throw FolderAccessError.missingFolder }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let item = try trashItem(id: id, root: root)
        try fileManager.removeItem(at: item.fileURL)
        do {
            try fileManager.removeItem(at: item.metadataURL)
        } catch {
            // A missing payload is ignored by inventory and can be cleaned on refresh.
            throw error
        }
        cachedLibrarySnapshot = nil
    }

    func permanentlyDeleteTrashedMarkdownDocuments(ids: [String]) throws {
        guard let root else { throw FolderAccessError.missingFolder }
        let normalizedIDs = Array(Set(ids.map { $0.lowercased() })).sorted()
        guard !normalizedIDs.isEmpty else { return }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }

        let items = try normalizedIDs.map { try trashItem(id: $0, root: root) }
        let trashRoot = root.appendingPathComponent(".mudsnote/Trash", isDirectory: true)
        let staging = trashRoot.appendingPathComponent(
            ".delete-\(UUID().uuidString.lowercased())",
            isDirectory: true
        )
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
        var moves: [(source: URL, destination: URL)] = []

        do {
            for item in items {
                for source in [item.fileURL, item.metadataURL] {
                    let destination = staging.appendingPathComponent(source.lastPathComponent)
                    try coordinatedMove(from: source, to: destination)
                    moves.append((source, destination))
                }
            }
            try fileManager.removeItem(at: staging)
            cachedLibrarySnapshot = nil
        } catch {
            var rollbackFailed = false
            for move in moves.reversed() where fileManager.fileExists(atPath: move.destination.path) {
                do {
                    try coordinatedMove(from: move.destination, to: move.source)
                } catch {
                    rollbackFailed = true
                }
            }
            if fileManager.fileExists(atPath: staging.path) {
                do {
                    try fileManager.removeItem(at: staging)
                } catch {
                    rollbackFailed = true
                }
            }
            if rollbackFailed { throw MarkdownLifecycleError.batchRollbackFailed }
            throw error
        }
    }

    private func loadTrashedFiles(root: URL) throws -> [TrashedMarkdownFile] {
        let trashRoot = root.appendingPathComponent(".mudsnote/Trash", isDirectory: true)
        guard fileManager.fileExists(atPath: trashRoot.path) else { return [] }
        try recoverInterruptedPermanentDeletes(in: trashRoot)
        let urls = try fileManager.contentsOfDirectory(
            at: trashRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        let decoder = JSONDecoder.mudsnote
        return urls
            .filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { metadataURL -> TrashedMarkdownFile? in
                guard let data = try? Data(contentsOf: metadataURL),
                      let metadata = try? decoder.decode(
                        TrashedMarkdownMetadata.self,
                        from: data
                      ),
                      UUID(uuidString: metadata.id) != nil,
                      metadata.id == metadataURL.deletingPathExtension().lastPathComponent.lowercased()
                else { return nil }
                let fileURL = trashRoot.appendingPathComponent("\(metadata.id).md")
                guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
                return TrashedMarkdownFile(
                    id: metadata.id,
                    originalRelativePath: metadata.originalRelativePath,
                    title: metadata.title,
                    trashedAt: metadata.trashedAt
                )
            }
            .sorted { $0.trashedAt > $1.trashedAt }
    }

    private func recoverInterruptedPermanentDeletes(in trashRoot: URL) throws {
        let contents = try fileManager.contentsOfDirectory(
            at: trashRoot,
            includingPropertiesForKeys: [.isDirectoryKey]
        )
        for staging in contents where staging.lastPathComponent.hasPrefix(".delete-") {
            guard (try staging.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true else {
                continue
            }
            let stagedFiles = try fileManager.contentsOfDirectory(
                at: staging,
                includingPropertiesForKeys: nil
            )
            for source in stagedFiles {
                let destination = trashRoot.appendingPathComponent(source.lastPathComponent)
                if fileManager.fileExists(atPath: destination.path) {
                    let stagedData = try Data(contentsOf: source)
                    let destinationData = try Data(contentsOf: destination)
                    guard stagedData == destinationData else {
                        throw MarkdownLifecycleError.invalidTrashMetadata
                    }
                    try fileManager.removeItem(at: source)
                    continue
                }
                try coordinatedMove(from: source, to: destination)
            }
            guard try fileManager.contentsOfDirectory(atPath: staging.path).isEmpty else {
                throw MarkdownLifecycleError.invalidTrashMetadata
            }
            try fileManager.removeItem(at: staging)
        }
    }

    private func trashItem(id: String, root: URL) throws -> (
        originalRelativePath: String,
        wasPinned: Bool,
        fileURL: URL,
        metadataURL: URL
    ) {
        guard UUID(uuidString: id) != nil else {
            throw MarkdownLifecycleError.invalidTrashMetadata
        }
        let trashRoot = root.appendingPathComponent(".mudsnote/Trash", isDirectory: true)
        let metadataURL = trashRoot.appendingPathComponent("\(id.lowercased()).json")
        let fileURL = trashRoot.appendingPathComponent("\(id.lowercased()).md")
        guard let metadataData = try? Data(contentsOf: metadataURL),
              let metadata = try? JSONDecoder.mudsnote.decode(
                TrashedMarkdownMetadata.self,
                from: metadataData
              ),
              metadata.id == id.lowercased(),
              fileManager.fileExists(atPath: fileURL.path) else {
            throw MarkdownLifecycleError.noteNotFound
        }
        return (metadata.originalRelativePath, metadata.wasPinned ?? false, fileURL, metadataURL)
    }

    private func coordinatedMove(from source: URL, to destination: URL) throws {
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var moveError: Error?
        coordinator.coordinate(
            writingItemAt: source,
            options: .forMoving,
            writingItemAt: destination,
            options: .forReplacing,
            error: &coordinationError
        ) { coordinatedSource, coordinatedDestination in
            do {
                coordinator.item(at: coordinatedSource, willMoveTo: coordinatedDestination)
                try fileManager.moveItem(at: coordinatedSource, to: coordinatedDestination)
                coordinator.item(at: coordinatedSource, didMoveTo: coordinatedDestination)
            } catch {
                moveError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let moveError { throw moveError }
    }

    private func coordinatedRead(at url: URL) throws -> Data {
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var readResult: Result<Data, Error>?
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            readResult = Result { try Data(contentsOf: coordinatedURL, options: .mappedIfSafe) }
        }
        if let coordinationError { throw coordinationError }
        guard let readResult else { throw CocoaError(.fileReadUnknown) }
        return try readResult.get()
    }

    private func coordinatedWrite(
        _ data: Data,
        to url: URL,
        options: Data.WritingOptions = .atomic
    ) throws {
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var writeError: Error?
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { coordinatedURL in
            do {
                try data.write(to: coordinatedURL, options: options)
            } catch {
                writeError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }

    private func coordinatedDirectoryWrite<T>(
        at directory: URL,
        _ operation: (URL) throws -> T
    ) throws -> T {
        if directoryWriteCoordinationMode == .uncoordinatedForTesting {
            return try operation(directory)
        }
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var operationResult: Result<T, Error>?
        coordinator.coordinate(
            writingItemAt: directory,
            options: .forMerging,
            error: &coordinationError
        ) { coordinatedDirectory in
            operationResult = Result {
                try operation(coordinatedDirectory)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let operationResult else {
            throw CocoaError(.fileWriteUnknown)
        }
        return try operationResult.get()
    }

    private func coordinatedReplaceTagData(
        at url: URL,
        relativePath: String,
        expected: Data,
        replacement: Data
    ) throws {
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var writeError: Error?
        coordinator.coordinate(
            writingItemAt: url,
            options: .forMerging,
            error: &coordinationError
        ) { coordinatedURL in
            do {
                let current = try Data(contentsOf: coordinatedURL, options: .mappedIfSafe)
                guard current == expected else {
                    throw MarkdownTagMutationError.changedExternally(relativePath)
                }
                try replacement.write(to: coordinatedURL, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }

    private func coordinatedCopy(from source: URL, to destination: URL) throws {
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var copyError: Error?
        coordinator.coordinate(
            readingItemAt: source,
            options: .withoutChanges,
            writingItemAt: destination,
            options: .forReplacing,
            error: &coordinationError
        ) { coordinatedSource, coordinatedDestination in
            do {
                try fileManager.copyItem(at: coordinatedSource, to: coordinatedDestination)
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
    }

    private func uniqueMarkdownURL(for requested: URL) -> URL {
        guard fileManager.fileExists(atPath: requested.path) else { return requested }
        let directory = requested.deletingLastPathComponent()
        let stem = requested.deletingPathExtension().lastPathComponent
        let ext = requested.pathExtension.isEmpty ? "md" : requested.pathExtension
        var suffix = 2
        while true {
            let candidate = directory.appendingPathComponent("\(stem) \(suffix).\(ext)")
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            suffix += 1
        }
    }

    private func uniquePendingNoteURL(for requested: URL) -> URL {
        let directory = requested.deletingLastPathComponent()
        let stem = requested.deletingPathExtension().lastPathComponent
        var suffix = 1
        while true {
            let candidate = suffix == 1
                ? requested
                : directory.appendingPathComponent("\(stem) \(suffix).md")
            let path = candidate.standardizedFileURL.path
            if !fileManager.fileExists(atPath: path),
               !reservedPendingTargets.contains(path) {
                return candidate
            }
            suffix += 1
        }
    }

    private func uniqueFolderURL(for requested: URL) -> URL {
        guard fileManager.fileExists(atPath: requested.path) else { return requested }
        let parent = requested.deletingLastPathComponent()
        let name = requested.lastPathComponent
        var suffix = 2
        while true {
            let candidate = parent.appendingPathComponent("\(name) \(suffix)", isDirectory: true)
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            suffix += 1
        }
    }

    private func userFolderURL(
        relativePath: String?,
        root: URL,
        allowRoot: Bool = false
    ) throws -> URL {
        guard let relativePath, !relativePath.isEmpty else {
            if allowRoot { return root }
            throw MarkdownLifecycleError.invalidFolder
        }
        guard Self.isUserFolderPath(relativePath),
              let url = AuthorizedLibraryPath.resolve(relativePath, within: root),
              (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            throw MarkdownLifecycleError.invalidFolder
        }
        return url
    }

    private static func validatedFolderName(_ name: String) throws -> String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              value != ".",
              value != "..",
              !value.hasPrefix("."),
              !value.contains("/"),
              !value.contains(":") else {
            throw MarkdownLifecycleError.invalidFolderName
        }
        return value
    }

    private static func validatedNoteName(_ name: String) throws -> String {
        var value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasSuffix(".markdown") {
            value = String(value.dropLast(9)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if value.lowercased().hasSuffix(".md") {
            value = String(value.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !value.isEmpty,
              value != ".",
              value != "..",
              !value.hasPrefix("."),
              !value.contains("/"),
              !value.contains(":"),
              !value.contains("\n"),
              !value.contains("\r") else {
            throw MarkdownLifecycleError.invalidNoteName
        }
        return value
    }

    private static func isUserFolderPath(_ relativePath: String) -> Bool {
        let components = relativePath.split(separator: "/")
        guard let first = components.first,
              first != "Attachments",
              !components.contains(where: { $0.hasPrefix(".") }) else { return false }
        return true
    }

    private func recentFile(at url: URL, root: URL) throws -> RecentMarkdownFile {
        let relativePath = Self.relativePath(for: url, root: root)
        let modifiedAt = try url.resourceValues(
            forKeys: [.contentModificationDateKey]
        ).contentModificationDate ?? .distantPast
        return RecentMarkdownFile(
            id: relativePath,
            relativePath: relativePath,
            title: url.deletingPathExtension().lastPathComponent,
            modifiedAt: modifiedAt
        )
    }

    private func modificationDate(for url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    private func folderDeletionInventory(
        at folder: URL,
        root: URL
    ) throws -> (notePaths: [String], directoriesDeepestFirst: [URL]) {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { throw MarkdownLifecycleError.invalidFolder }
        var notes: [String] = []
        var directories = [folder]
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                throw MarkdownLifecycleError.folderContainsUnsupportedItems
            }
            if values.isDirectory == true {
                directories.append(url)
            } else if values.isRegularFile == true, Self.isMarkdownURL(url) {
                notes.append(Self.relativePath(for: url, root: root))
            } else {
                throw MarkdownLifecycleError.folderContainsUnsupportedItems
            }
        }
        directories.sort { $0.pathComponents.count > $1.pathComponents.count }
        return (notes.sorted(), directories)
    }

    private func markdownNotePaths(at folder: URL, root: URL) throws -> [String] {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isRegularFileKey,
            .isSymbolicLinkKey,
        ]
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var paths: [String] = []
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if values.isRegularFile == true, Self.isMarkdownURL(url) {
                paths.append(Self.relativePath(for: url, root: root))
            }
        }
        return paths.sorted()
    }

    private func rewriteTrashedOriginalPathPrefix(
        from oldPrefix: String,
        to newPrefix: String,
        root: URL
    ) throws {
        let trashRoot = root.appendingPathComponent(".mudsnote/Trash", isDirectory: true)
        guard fileManager.fileExists(atPath: trashRoot.path) else { return }
        var updates: [(url: URL, original: Data, updated: Data)] = []
        for metadataURL in try fileManager.contentsOfDirectory(at: trashRoot, includingPropertiesForKeys: nil)
            where metadataURL.pathExtension.lowercased() == "json" {
            let data = try Data(contentsOf: metadataURL)
            var metadata = try JSONDecoder.mudsnote.decode(TrashedMarkdownMetadata.self, from: data)
            guard metadata.originalRelativePath.hasPrefix(oldPrefix + "/") else { continue }
            metadata.originalRelativePath = newPrefix + metadata.originalRelativePath.dropFirst(oldPrefix.count)
            updates.append((metadataURL, data, try JSONEncoder.mudsnote.encode(metadata)))
        }
        var written: [(url: URL, original: Data)] = []
        do {
            for update in updates {
                try update.updated.write(to: update.url, options: .atomic)
                written.append((update.url, update.original))
            }
        } catch {
            for update in written.reversed() {
                try? update.original.write(to: update.url, options: .atomic)
            }
            throw error
        }
    }

    private func rewriteNoteLinksAfterMove(
        from oldPath: String,
        to newPath: String,
        root: URL
    ) throws -> [MarkdownLinkRewriteBackup] {
        try rewriteNoteLinksAfterMoves([oldPath: newPath], root: root)
    }

    private func rewriteNoteLinksAfterMoves(
        _ movedPaths: [String: String],
        root: URL
    ) throws -> [MarkdownLinkRewriteBackup] {
        guard !movedPaths.isEmpty else { return [] }
        let originalPathByCurrentPath = Dictionary(
            uniqueKeysWithValues: movedPaths.map { ($0.value, $0.key) }
        )
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isRegularFileKey,
            .isSymbolicLinkKey,
        ]
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var updates: [(backup: MarkdownLinkRewriteBackup, updated: Data)] = []
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if values.isDirectory == true {
                if url.lastPathComponent == "Attachments" {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard values.isRegularFile == true,
                  Self.isMarkdownURL(url) else { continue }
            let currentPath = Self.relativePath(for: url, root: root)
            let sourceBefore = originalPathByCurrentPath[currentPath] ?? currentPath
            let originalData = try Data(contentsOf: url, options: .mappedIfSafe)
            guard let markdown = String(data: originalData, encoding: .utf8) else { continue }
            let rewritten = MarkdownNoteLink.rewritingLinks(
                in: markdown,
                sourceBefore: sourceBefore,
                sourceAfter: currentPath,
                movedPaths: movedPaths
            )
            guard rewritten != markdown,
                  let updatedData = rewritten.data(using: .utf8) else { continue }
            updates.append((
                MarkdownLinkRewriteBackup(
                    url: url,
                    relativePath: currentPath,
                    data: originalData
                ),
                updatedData
            ))
        }

        var written: [MarkdownLinkRewriteBackup] = []
        do {
            for update in updates {
                try update.updated.write(to: update.backup.url, options: .atomic)
                written.append(update.backup)
            }
            return written
        } catch {
            restoreMarkdownLinkRewrites(written)
            throw error
        }
    }

    private func restoreMarkdownLinkRewrites(_ backups: [MarkdownLinkRewriteBackup]) {
        for backup in backups.reversed() {
            try? backup.data.write(to: backup.url, options: .atomic)
        }
    }

    private func invalidatePathPrefix(_ prefix: String) {
        cachedLibrarySnapshot = nil
        searchCache = searchCache.filter { !$0.key.hasPrefix(prefix + "/") && $0.key != prefix }
        listMetadataCache = listMetadataCache.filter {
            !$0.key.hasPrefix(prefix + "/") && $0.key != prefix
        }
        sqliteIndexedPaths = sqliteIndexedPaths.filter {
            !$0.hasPrefix(prefix + "/") && $0 != prefix
        }
    }

    private func loadPinnedPaths(root: URL) throws -> Set<String> {
        let pinsURL = root.appendingPathComponent(".mudsnote/pins.json")
        let manifestURL = VaultMetadataManifest.manifestURL(in: root)
        let manifest = VaultMetadataManifest.load(in: root)

        let decodedPins: Set<String>?
        if fileManager.fileExists(atPath: pinsURL.path) {
            let size = try pinsURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            if size <= 1_048_576,
               let data = try? coordinatedRead(at: pinsURL),
               let paths = try? JSONDecoder().decode([String].self, from: data) {
                decodedPins = Set(paths.filter(Self.isPinnableNotePath))
            } else {
                decodedPins = nil
            }
        } else {
            decodedPins = nil
        }

        if let manifest {
            let manifestPins = Set(manifest.pinnedRelativePaths.filter(Self.isPinnableNotePath))
            guard let decodedPins else {
                return manifestPins
            }
            let pinsModifiedAt = (try? pinsURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let manifestModifiedAt = max(
                manifest.updatedAt,
                (try? manifestURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            )
            if manifestModifiedAt > pinsModifiedAt {
                return manifestPins
            }
            return decodedPins
        }

        return decodedPins ?? []
    }

    private func loadSmartFolders(root: URL) throws -> [SmartFolderDefinition] {
        let url = root.appendingPathComponent(".mudsnote/smart-folders.json")
        guard fileManager.fileExists(atPath: url.path) else { return [] }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 1_048_576 else {
            throw SmartFolderStoreError.damagedConfiguration
        }
        do {
            let configuration = try JSONDecoder.mudsnote.decode(
                SmartFolderConfiguration.self,
                from: Data(contentsOf: url)
            )
            guard configuration.version == 1 else {
                throw SmartFolderStoreError.damagedConfiguration
            }
            let normalized = configuration.folders.compactMap(\.normalized)
            let ids = Set(normalized.map(\.id))
            let names = Set(normalized.map { SmartFolderDefinition.tagKey($0.name) })
            guard normalized.count == configuration.folders.count,
                  ids.count == normalized.count,
                  names.count == normalized.count else {
                throw SmartFolderStoreError.damagedConfiguration
            }
            return normalized.sorted(by: Self.smartFolderOrder)
        } catch let error as SmartFolderStoreError {
            throw error
        } catch {
            throw SmartFolderStoreError.damagedConfiguration
        }
    }

    private func saveSmartFolders(
        _ folders: [SmartFolderDefinition],
        root: URL
    ) throws {
        let url = root.appendingPathComponent(".mudsnote/smart-folders.json")
        let configuration = SmartFolderConfiguration(version: 1, folders: folders)
        try coordinatedWrite(try JSONEncoder.mudsnote.encode(configuration), to: url, options: .atomic)
    }

    private static func sameSmartFolderName(_ lhs: String, _ rhs: String) -> Bool {
        SmartFolderDefinition.tagKey(lhs) == SmartFolderDefinition.tagKey(rhs)
    }

    private static func smartFolderOrder(
        _ lhs: SmartFolderDefinition,
        _ rhs: SmartFolderDefinition
    ) -> Bool {
        lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }

    private func savePinnedPaths(_ paths: Set<String>, root: URL) throws {
        let url = root.appendingPathComponent(".mudsnote/pins.json")
        let sorted = paths.sorted()
        let data = try JSONEncoder().encode(sorted)
        try coordinatedWrite(data, to: url, options: .atomic)
        let existing = VaultMetadataManifest.load(in: root)
        let localTimestamp = max(Date(), (existing?.updatedAt ?? .distantPast).addingTimeInterval(0.001))
        let localManifest = VaultMetadataManifest(
            updatedAt: localTimestamp,
            pinnedRelativePaths: sorted
        )
        let updatedManifest = existing.map { localManifest.merged(with: $0) } ?? localManifest
        try? VaultMetadataManifest.save(updatedManifest, in: root)
    }

    private func addPinnedPath(_ path: String, root: URL) throws {
        var pins = try loadPinnedPaths(root: root)
        pins.insert(path)
        try savePinnedPaths(pins, root: root)
    }

    private func removePinnedPath(_ path: String, root: URL) throws {
        var pins = try loadPinnedPaths(root: root)
        guard pins.remove(path) != nil else { return }
        try savePinnedPaths(pins, root: root)
    }

    private func replacePinnedPath(_ oldPath: String, with newPath: String, root: URL) throws {
        var pins = try loadPinnedPaths(root: root)
        guard pins.remove(oldPath) != nil else { return }
        pins.insert(newPath)
        try savePinnedPaths(pins, root: root)
    }

    private func rewritePinnedPathPrefix(from oldPrefix: String, to newPrefix: String, root: URL) throws {
        let pins = try loadPinnedPaths(root: root)
        let updated = Set(pins.map { path in
            path.hasPrefix(oldPrefix + "/")
                ? newPrefix + path.dropFirst(oldPrefix.count)
                : path
        })
        guard updated != pins else { return }
        try savePinnedPaths(updated, root: root)
    }

    private static func notesOrder(_ lhs: RecentMarkdownFile, _ rhs: RecentMarkdownFile) -> Bool {
        if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
        if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt > rhs.modifiedAt }
        return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
    }

    private func invalidateAfterMutation(relativePaths: [String]) {
        cachedLibrarySnapshot = nil
        libraryInventoryState = nil
        var deletedPaths: [String] = []
        for path in relativePaths {
            searchCache.removeValue(forKey: path)
            listMetadataCache.removeValue(forKey: path)
            sqliteIndexedPaths.remove(path)
            if let root,
               let url = AuthorizedLibraryPath.resolve(path, within: root),
               !fileManager.fileExists(atPath: url.path) {
                deletedPaths.append(path)
            }
        }
        if !deletedPaths.isEmpty, let root, let sqliteMetadataIndex {
            _ = sqliteMetadataIndex.applyIncrementalChanges(
                rootsKey: [root.standardizedFileURL.path],
                upserts: [],
                deletes: deletedPaths
            )
        }
    }

    private static func isMarkdownURL(_ url: URL) -> Bool {
        MarkdownConflictContract.isMarkdownFilename(url.lastPathComponent)
    }

    private static func isMutableNotePath(_ relativePath: String) -> Bool {
        guard !relativePath.hasPrefix("Attachments/"),
              !relativePath.hasPrefix(".mudsnote/") else { return false }
        return true
    }

    private static func isTrashableNotePath(_ relativePath: String) -> Bool {
        !relativePath.hasPrefix("Attachments/")
            && !relativePath.hasPrefix(".mudsnote/")
            && MarkdownConflictContract.isMarkdownFilename(relativePath)
    }

    static func isConflictCopyPath(_ relativePath: String) -> Bool {
        guard MarkdownConflictContract.isMarkdownFilename(relativePath) else { return false }
        let stem = ((relativePath as NSString).lastPathComponent as NSString)
            .deletingPathExtension
            .lowercased()
        return stem.contains("conflicted copy")
            || stem.contains("(mudsnote conflict")
            || stem.hasSuffix(" conflict")
            || stem.hasSuffix(" conflicted")
            || stem.hasSuffix("-conflict")
            || stem.hasSuffix("_conflict")
            || stem.hasSuffix(" (conflict)")
            || stem.hasSuffix(" (conflicted)")
    }

    static func recoveredConflictStem(_ filenameStem: String) -> String {
        var value = filenameStem
        if let marker = value.range(
            of: "conflicted copy",
            options: [.caseInsensitive, .diacriticInsensitive]
        ) {
            value = String(value[..<marker.lowerBound])
        } else if let marker = value.range(
            of: "(mudsnote conflict",
            options: [.caseInsensitive, .diacriticInsensitive]
        ) {
            value = String(value[..<marker.lowerBound])
        } else {
            value = value.replacingOccurrences(
                of: #"(?i)(?:[ _-]+|\s*\()(?:conflict|conflicted)\)?\s*$"#,
                with: "",
                options: .regularExpression
            )
        }
        value = value.trimmingCharacters(
            in: CharacterSet.whitespacesAndNewlines
                .union(CharacterSet(charactersIn: "-_(."))
        )
        return value.isEmpty ? "Recovered Note" : String(value.prefix(80))
    }

    private static func isGeneratedUntitledNotePath(_ relativePath: String) -> Bool {
        let stem = (relativePath as NSString).lastPathComponent
            .replacingOccurrences(of: ".md", with: "")
        return stem == "Untitled Note"
            || stem.range(of: #"^Untitled Note [0-9]+$"#, options: .regularExpression) != nil
    }

    private static func portableNoteFilenameStem(from markdown: String) -> String {
        let title = MarkdownListMetadata.extract(
            from: markdown,
            fallbackTitle: "Untitled Note"
        ).title
        var value = title.replacingOccurrences(
            of: #"[/\\:?*|\"<>]+"#,
            with: "-",
            options: .regularExpression
        )
        value = value.replacingOccurrences(
            of: #"\s+"#,
            with: " ",
            options: .regularExpression
        )
        value = value.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        if value.hasPrefix(".") { value.removeFirst() }
        let bounded = byteBoundedFilenameStem(value, maximumUTF8Bytes: 180)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return bounded.isEmpty ? "Untitled Note" : bounded
    }

    private static func byteBoundedFilenameStem(
        _ value: String,
        maximumUTF8Bytes: Int
    ) -> String {
        var result = ""
        var byteCount = 0
        for character in value {
            let characterBytes = String(character).utf8.count
            guard byteCount + characterBytes <= maximumUTF8Bytes else { break }
            result.append(character)
            byteCount += characterBytes
        }
        return result
    }

    private static func isPinnableNotePath(_ relativePath: String) -> Bool {
        !relativePath.hasPrefix("Attachments/")
            && !relativePath.hasPrefix(".mudsnote/")
            && MarkdownConflictContract.isMarkdownFilename(relativePath)
    }

    private func boundedSearchText(from url: URL) throws -> String {
        let maximumBytes = 32 * 1_024 * 1_024
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumBytes) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private func metadataForList(
        relativePath: String,
        url: URL,
        modifiedAt: Date,
        byteCount: Int,
        fileIdentity: String,
        sqliteRecordsBatch: UnsafeMutablePointer<[SQLiteNoteIndexRecord]>? = nil,
        payloadEncoder: JSONEncoder = JSONEncoder()
    ) throws -> MarkdownListMetadata {
        if let root {
            hydrateListMetadataFromSQLiteIfNeeded(root: root)
        }
        if let cached = listMetadataCache[relativePath],
           cached.modifiedAt == modifiedAt,
           cached.byteCount == byteCount,
           cached.fileIdentity == fileIdentity {
            return cached.metadata
        }

        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 64 * 1_024) ?? Data()
        let markdown = String(decoding: data, as: UTF8.self)
        let metadata = MarkdownListMetadata.extract(
            from: markdown,
            fallbackTitle: url.deletingPathExtension().lastPathComponent
        )
        listMetadataCache[relativePath] = ListMetadataCacheEntry(
            modifiedAt: modifiedAt,
            byteCount: byteCount,
            fileIdentity: fileIdentity,
            metadata: metadata
        )
        if let root, let sqliteMetadataIndex {
            let payload = SQLiteListMetadataPayload(
                fileIdentity: fileIdentity,
                galleryImagePath: metadata.galleryImagePath,
                galleryChecklistItems: metadata.galleryChecklistItems,
                hasAttachments: metadata.hasAttachments,
                hasChecklist: metadata.hasChecklist,
                hasUncheckedChecklist: metadata.hasUncheckedChecklist,
                attachmentPaths: metadata.attachmentPaths
            )
            let record = SQLiteNoteIndexRecord(
                path: relativePath,
                modifiedAt: modifiedAt.timeIntervalSinceReferenceDate,
                createdAt: modifiedAt.timeIntervalSinceReferenceDate,
                fileSize: UInt64(max(0, byteCount)),
                title: metadata.title,
                body: markdown,
                snippet: metadata.preview,
                tags: metadata.tags,
                extraJSON: try? payloadEncoder.encode(payload)
            )
            if let sqliteRecordsBatch {
                sqliteRecordsBatch.pointee.append(record)
            } else {
                let wrote = sqliteMetadataIndex.applyIncrementalChanges(
                    rootsKey: [root.standardizedFileURL.path],
                    upserts: [record],
                    deletes: []
                )
                if wrote {
                    sqliteIndexedPaths.insert(record.path)
                }
            }
        }
        trimListMetadataCacheIfNeeded()
        return metadata
    }

    private static func fileIdentity(_ resourceIdentifier: Any?) -> String {
        guard let resourceIdentifier else { return "" }
        return String(describing: resourceIdentifier)
    }

    private func trimListMetadataCacheIfNeeded() {
        let maximumEntries = 2_048
        guard listMetadataCache.count > maximumEntries else { return }
        let overflow = listMetadataCache.count - maximumEntries
        let oldestKeys = listMetadataCache
            .sorted { $0.value.modifiedAt < $1.value.modifiedAt }
            .prefix(overflow)
            .map(\.key)
        for key in oldestKeys {
            listMetadataCache.removeValue(forKey: key)
        }
    }

    private func trimSearchCacheIfNeeded() {
        let maximumEntries = 512
        guard searchCache.count > maximumEntries else { return }
        let overflow = searchCache.count - maximumEntries
        let oldestKeys = searchCache
            .sorted { $0.value.modifiedAt < $1.value.modifiedAt }
            .prefix(overflow)
            .map(\.key)
        for key in oldestKeys {
            searchCache.removeValue(forKey: key)
        }
    }

    @discardableResult
    func performPendingWrite(_ pending: PendingWrite) async throws -> RecentMarkdownFile {
        guard let root else { throw FolderAccessError.missingFolder }
        return try await performPendingWrite(pending, root: root)
    }

    @discardableResult
    func performPendingWrite(
        _ pending: PendingWrite,
        root expectedRoot: URL
    ) async throws -> RecentMarkdownFile {
        try await performWrite(pending, root: expectedRoot)
    }

    private func performWrite(
        _ pending: PendingWrite,
        root expectedRoot: URL
    ) async throws -> RecentMarkdownFile {
        let expectedLibraryID = LibraryIdentity.identifier(for: expectedRoot)
        guard pending.libraryID.isEmpty || pending.libraryID == expectedLibraryID else {
            throw PendingWriteValidationError.libraryMismatch
        }
        let root = expectedRoot
        let accessed = root.startAccessingSecurityScopedResource()
        defer {
            if accessed { root.stopAccessingSecurityScopedResource() }
        }
        guard let target = AuthorizedLibraryPath.resolve(pending.targetRelativePath, within: root),
              Self.isMarkdownURL(target) else {
            throw PendingWriteValidationError.invalidTargetPath
        }
        guard !pending.markdownBlock.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PendingWriteValidationError.invalidMarkdown
        }

        let validatedAttachments = try pending.attachments.map { attachment in
            guard let url = AuthorizedLibraryPath.resolve(
                attachment.relativePath,
                within: root,
                constrainedTo: "Attachments"
            ) else {
                throw PendingWriteValidationError.invalidAttachmentPath
            }
            guard let data = Data(base64Encoded: attachment.base64Data), !data.isEmpty else {
                throw PendingWriteValidationError.invalidAttachmentData
            }
            return (url: url, data: data)
        }

        for attachment in validatedAttachments {
            let attachmentURL = attachment.url
            try fileManager.createDirectory(
                at: attachmentURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if fileManager.fileExists(atPath: attachmentURL.path) {
                let existing = try coordinatedRead(at: attachmentURL)
                guard SHA256.hash(data: existing) == SHA256.hash(data: attachment.data) else {
                    throw PendingWriteValidationError.attachmentAlreadyExists
                }
            } else {
                try coordinatedWrite(attachment.data, to: attachmentURL, options: .withoutOverwriting)
            }
        }

        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let writtenTarget = try writePendingNoteIfNeeded(pending, to: target, root: root)
        let writtenRelativePath = Self.relativePath(for: writtenTarget, root: root)
        reservedPendingTargets.remove(target.standardizedFileURL.path)
        invalidateAfterMutation(relativePaths: [writtenRelativePath])
        return Self.projection(
            for: pending,
            relativePath: writtenRelativePath
        )
    }

    static func projection(
        for pending: PendingWrite,
        relativePath: String? = nil
    ) -> RecentMarkdownFile {
        let relativePath = relativePath ?? pending.targetRelativePath
        let fallbackTitle = URL(fileURLWithPath: relativePath)
            .deletingPathExtension()
            .lastPathComponent
        let markdown = capturedNoteMarkdown(
            title: fallbackTitle,
            body: pending.markdownBlock
        )
        let metadata = MarkdownListMetadata.extract(
            from: markdown,
            fallbackTitle: fallbackTitle
        )
        return RecentMarkdownFile(
            id: relativePath,
            relativePath: relativePath,
            title: metadata.title,
            modifiedAt: pending.createdAt,
            createdAt: pending.createdAt,
            preview: metadata.preview,
            galleryImagePath: metadata.galleryImagePath,
            galleryChecklistItems: metadata.galleryChecklistItems,
            hasAttachments: metadata.hasAttachments,
            hasChecklist: metadata.hasChecklist,
            hasUncheckedChecklist: metadata.hasUncheckedChecklist,
            tags: metadata.tags
        )
    }

    private func attachmentWrites(
        for attachments: [CaptureAttachment],
        root: URL,
        now: Date,
        operationID: UUID
    ) throws -> [(relativePath: String, data: Data)] {
        let month = Self.formattedMonth(now)
        let timestamp = Self.formattedAttachmentTimestamp(now)
        let operationSuffix = operationID.uuidString.lowercased()
        return attachments.enumerated().map { index, attachment in
            let suffix = attachments.count > 1 ? "-\(index + 1)" : ""
            let fileName = "\(attachment.filePrefix)-\(timestamp)-\(operationSuffix)\(suffix).\(attachment.preferredExtension)"
            return ("Attachments/\(month)/\(fileName)", attachment.data)
        }
    }

    private func uniqueAttachmentDestination(for requestedURL: URL, root: URL) -> URL {
        guard fileManager.fileExists(atPath: requestedURL.path) else { return requestedURL }
        let folder = requestedURL.deletingLastPathComponent()
        let base = requestedURL.deletingPathExtension().lastPathComponent
        let fileExtension = requestedURL.pathExtension
        var index = 2
        while true {
            let name = fileExtension.isEmpty
                ? "\(base)-\(index)"
                : "\(base)-\(index).\(fileExtension)"
            let candidate = folder.appendingPathComponent(name)
            if !fileManager.fileExists(atPath: candidate.path),
               candidate.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") {
                return candidate
            }
            index += 1
        }
    }

    private static func validatedAttachmentBaseName(
        _ name: String,
        preservingExtension fileExtension: String
    ) throws -> String {
        var value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = fileExtension.isEmpty ? "" : ".\(fileExtension)"
        if !suffix.isEmpty, value.lowercased().hasSuffix(suffix.lowercased()) {
            value.removeLast(suffix.count)
        }
        guard !value.isEmpty,
              value.count <= 120,
              value != ".",
              value != "..",
              !value.hasPrefix("."),
              !value.contains("/"),
              !value.contains(":"),
              value.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw MarkdownDocumentError.invalidAttachmentName
        }
        return value
    }

    private static func renamedAttachmentLine(
        _ line: String,
        oldPath: String,
        newPath: String
    ) -> String {
        if line.hasPrefix("![[") {
            return line.replacingOccurrences(of: oldPath, with: newPath)
        }
        guard line.range(of: "](") != nil else {
            return line.replacingOccurrences(of: oldPath, with: newPath)
        }
        let prefix = line.hasPrefix("![") ? "![" : "["
        let indentation = String(line.prefix { $0 == " " || $0 == "\t" })
        let rawDisplayName = (newPath as NSString).lastPathComponent
        let displayName = rawDisplayName.removingPercentEncoding ?? rawDisplayName
        return "\(indentation)\(prefix)\(displayName)](\(newPath))"
    }

    private func attachmentIsReferencedOutsideDocument(
        _ attachmentPath: String,
        documentRelativePath: String,
        root: URL
    ) throws -> Bool {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return false }
        let encodedAttachmentPath = MarkdownAttachmentContract.encodePathForMarkdown(attachmentPath)
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if values.isDirectory == true {
                if url.lastPathComponent == "Attachments" {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard values.isRegularFile == true,
                  Self.isMarkdownURL(url) else { continue }
            let relativePath = Self.relativePath(for: url, root: root)
            guard relativePath != documentRelativePath else { continue }
            if let cached = searchCache[relativePath] {
                if cached.markdown.contains(attachmentPath) || cached.markdown.contains(encodedAttachmentPath) {
                    return true
                }
                continue
            }
            let contents = try String(contentsOf: url, encoding: .utf8)
            if contents.contains(attachmentPath) || contents.contains(encodedAttachmentPath) {
                return true
            }
        }
        return false
    }

    private func writePendingNoteIfNeeded(
        _ pending: PendingWrite,
        to target: URL,
        root: URL
    ) throws -> URL {
        let title = target.deletingPathExtension().lastPathComponent
        let note = Self.capturedNoteMarkdown(
            title: title,
            body: pending.markdownBlock
        )
        let noteDigest = Self.sha256Hex(Data(note.utf8))

        if let receipt = try loadPendingWriteReceipt(pending.id, root: root) {
            guard receipt.pendingID == pending.id,
                  receipt.libraryID == LibraryIdentity.identifier(for: root),
                  receipt.noteDigest == noteDigest,
                  let ownedTarget = AuthorizedLibraryPath.resolve(
                      receipt.targetRelativePath,
                      within: root
                  ) else {
                throw PendingWriteValidationError.invalidReceipt
            }
            try writeOwnedPendingNote(note, pendingID: pending.id, to: ownedTarget)
            return ownedTarget
        }

        let ownedTarget = try reservePendingTarget(
            requested: target,
            pendingID: pending.id,
            root: root
        )
        let receipt = PendingWriteReceipt(
            version: 1,
            pendingID: pending.id,
            libraryID: LibraryIdentity.identifier(for: root),
            targetRelativePath: Self.relativePath(for: ownedTarget, root: root),
            noteDigest: noteDigest
        )
        try persistPendingWriteReceipt(receipt, root: root)
        try writeOwnedPendingNote(note, pendingID: pending.id, to: ownedTarget)
        return ownedTarget
    }

    private func writeOwnedPendingNote(
        _ note: String,
        pendingID: UUID,
        to target: URL
    ) throws {
        if fileManager.fileExists(atPath: target.path) {
            let existingData = try coordinatedRead(at: target)
            guard let existing = String(data: existingData, encoding: .utf8),
                  existing == note else {
                throw PendingWriteValidationError.targetAlreadyExists
            }
            return
        }

        guard let data = note.data(using: .utf8) else {
            throw PendingWriteValidationError.invalidMarkdown
        }
        do {
            try coordinatedWrite(data, to: target, options: .withoutOverwriting)
        } catch {
            guard fileManager.fileExists(atPath: target.path) else { throw error }
            let existingData = try coordinatedRead(at: target)
            guard let existing = String(data: existingData, encoding: .utf8),
                  existing == note else {
                throw PendingWriteValidationError.targetAlreadyExists
            }
        }
    }

    private func reservePendingTarget(
        requested: URL,
        pendingID: UUID,
        root: URL
    ) throws -> URL {
        let directory = requested.deletingLastPathComponent()
        let stem = requested.deletingPathExtension().lastPathComponent
        var candidate = requested
        var suffix = 0

        while true {
            if !fileManager.fileExists(atPath: candidate.path),
               try claimPendingTarget(candidate, pendingID: pendingID, root: root) {
                return candidate
            }
            suffix += 1
            let identity = pendingID.uuidString.lowercased()
            let disambiguator = suffix == 1 ? identity : "\(identity)-\(suffix)"
            candidate = directory.appendingPathComponent("\(stem) \(disambiguator).md")
        }
    }

    private func claimPendingTarget(
        _ target: URL,
        pendingID: UUID,
        root: URL
    ) throws -> Bool {
        let relativePath = Self.relativePath(for: target, root: root)
        let claimsDirectory = root.appendingPathComponent(".mudsnote/write-claims", isDirectory: true)
        try fileManager.createDirectory(at: claimsDirectory, withIntermediateDirectories: true)
        let claimURL = claimsDirectory.appendingPathComponent(
            "\(Self.sha256Hex(Data(relativePath.utf8))).json"
        )
        let claim = PendingWriteClaim(
            version: 1,
            pendingID: pendingID,
            targetRelativePath: relativePath
        )
        let data = try JSONEncoder.pretty.encode(claim)
        do {
            try data.write(to: claimURL, options: .withoutOverwriting)
            return true
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            let existing = try JSONDecoder.pendingWrites.decode(
                PendingWriteClaim.self,
                from: Data(contentsOf: claimURL)
            )
            return existing.pendingID == pendingID
                && existing.targetRelativePath == relativePath
        }
    }

    private func loadPendingWriteReceipt(
        _ pendingID: UUID,
        root: URL
    ) throws -> PendingWriteReceipt? {
        let url = pendingWriteReceiptURL(pendingID, root: root)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder.pendingWrites.decode(
            PendingWriteReceipt.self,
            from: Data(contentsOf: url)
        )
    }

    private func persistPendingWriteReceipt(
        _ receipt: PendingWriteReceipt,
        root: URL
    ) throws {
        let url = pendingWriteReceiptURL(receipt.pendingID, root: root)
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder.pretty.encode(receipt)
        try data.write(to: url, options: .atomic)
    }

    private func pendingWriteReceiptURL(_ pendingID: UUID, root: URL) -> URL {
        root.appendingPathComponent(".mudsnote/completed-writes", isDirectory: true)
            .appendingPathComponent("\(pendingID.uuidString.lowercased()).json")
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func relativePath(for url: URL, root: URL) -> String {
        let standardizedURL = url.standardizedFileURL.path
        let standardizedRoot = root.standardizedFileURL.path
        if standardizedURL.hasPrefix(standardizedRoot + "/") {
            return String(standardizedURL.dropFirst(standardizedRoot.count + 1))
        }
        let resolvedURL = url.resolvingSymlinksInPath().standardizedFileURL.path
        let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL.path
        if resolvedURL.hasPrefix(resolvedRoot + "/") {
            return String(resolvedURL.dropFirst(resolvedRoot.count + 1))
        }
        return url.lastPathComponent
    }

    private static func relativeNotePath(filename: String, targetFolder: String?) -> String {
        guard let targetFolder, !targetFolder.isEmpty else { return filename }
        return "\(targetFolder)/\(filename)"
    }

    private static func isFileAlreadyExists(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain
            && nsError.code == CocoaError.fileWriteFileExists.rawValue
    }

    private func createCapturedNoteExclusively(
        in directory: URL,
        preferredStem: String,
        body: String
    ) throws -> (url: URL, markdown: String) {
        var suffix = 1
        while true {
            let stem = suffix == 1 ? preferredStem : "\(preferredStem) \(suffix)"
            let candidate = directory.appendingPathComponent("\(stem).md")
            let markdown = Self.capturedNoteMarkdown(title: stem, body: body)
            guard let data = markdown.data(using: .utf8) else {
                throw MarkdownDocumentError.invalidPath
            }
            do {
                try data.write(to: candidate, options: .withoutOverwriting)
                return (candidate, markdown)
            } catch where Self.isFileAlreadyExists(error) {
                suffix += 1
            }
        }
    }

    private func createCapturedMarkdownWithinAccess(
        from draft: CaptureDraft,
        root: URL,
        now: Date
    ) throws -> RecentMarkdownFile {
        let directory = try userFolderURL(
            relativePath: draft.target.relativeFolderPath,
            root: root,
            allowRoot: true
        )
        let operationID = UUID()
        let attachmentWrites = try attachmentWrites(
            for: draft.attachments,
            root: root,
            now: now,
            operationID: operationID
        )
        let preferredStem = Self.captureNoteFilenameStem(for: draft)
        let simulatedRelativeNotePath = Self.relativeNotePath(
            filename: "\(preferredStem).md",
            targetFolder: draft.target.relativeFolderPath
        )
        let markdownBlock = Self.buildCapturedMarkdownBlock(
            for: draft,
            preferredStem: preferredStem,
            noteRelativePath: simulatedRelativeNotePath,
            attachmentWrites: attachmentWrites,
            now: now
        )
        var createdAttachmentURLs: [URL] = []

        do {
            for attachment in attachmentWrites {
                guard let attachmentURL = AuthorizedLibraryPath.resolve(
                    attachment.relativePath,
                    within: root,
                    constrainedTo: "Attachments"
                ) else {
                    throw MarkdownDocumentError.invalidPath
                }
                try fileManager.createDirectory(
                    at: attachmentURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try coordinatedWrite(
                    attachment.data,
                    to: attachmentURL,
                    options: .withoutOverwriting
                )
                createdAttachmentURLs.append(attachmentURL)
            }

            let body = markdownBlock.trimmingCharacters(in: .whitespacesAndNewlines)
            let (destination, note) = try createCapturedNoteExclusively(
                in: directory,
                preferredStem: preferredStem,
                body: body
            )
            let relativePath = Self.relativeNotePath(
                filename: destination.lastPathComponent,
                targetFolder: draft.target.relativeFolderPath
            )
            let metadata = MarkdownListMetadata.extract(
                from: note,
                fallbackTitle: destination.deletingPathExtension().lastPathComponent
            )
            invalidateAfterMutation(relativePaths: [relativePath])
            return RecentMarkdownFile(
                id: relativePath,
                relativePath: relativePath,
                title: metadata.title,
                modifiedAt: now,
                createdAt: now,
                preview: metadata.preview,
                galleryImagePath: metadata.galleryImagePath,
                galleryChecklistItems: metadata.galleryChecklistItems,
                hasAttachments: metadata.hasAttachments,
                hasChecklist: metadata.hasChecklist,
                hasUncheckedChecklist: metadata.hasUncheckedChecklist,
                tags: metadata.tags
            )
        } catch {
            for attachmentURL in createdAttachmentURLs.reversed() {
                try? fileManager.removeItem(at: attachmentURL)
            }
            throw error
        }
    }

    private static func captureNoteFilenameStem(for draft: CaptureDraft) -> String {
        let titleSource = draft.body
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
            ?? draft.attachments.first.map {
                switch $0 {
                case .audio: return "Audio Note"
                case .image: return "Image Note"
                case .video: return "Video Note"
                case .file: return "Attachment Note"
                }
            }
            ?? "Untitled Note"
        return portableNoteFilenameStem(from: "# \(titleSource)")
    }

    private static func buildCapturedMarkdownBlock(
        for draft: CaptureDraft,
        preferredStem: String,
        noteRelativePath: String,
        attachmentWrites: [(relativePath: String, data: Data)],
        now: Date
    ) -> String {
        let captureBody = captureBodyPreservingContent(from: draft.body, filenameStem: preferredStem)
        let rawCapturedTagTokens = ([draft.tags] + draft.attachments.map(\.markdownTag))
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .compactMap { MarkdownTagSyntax.normalizedTag($0) }
        let markdownBlockRaw = markdownBlock(
            body: captureBody,
            tags: "",
            attachmentReferences: zip(attachmentWrites, draft.attachments).map {
                let relativeAttachmentDest = MarkdownAttachmentContract.relativeMarkdownDestination(
                    attachmentRelativeToRoot: $0.0.relativePath,
                    noteRelativeToRoot: noteRelativePath
                )
                return MarkdownAttachmentReference(
                    relativePath: relativeAttachmentDest,
                    kind: $0.1.referenceKind
                )
            },
            attachmentTags: [],
            now: now,
            createdAt: draft.createdAt,
            locationStamp: draft.locationStamp,
            weatherStamp: draft.weatherStamp
        )
        return rawCapturedTagTokens.isEmpty
            ? markdownBlockRaw
            : MarkdownTagContract.replacingFrontMatterTags(
                in: markdownBlockRaw,
                with: rawCapturedTagTokens,
                strict: true
            )
    }

    static func markdownBlock(
        body: String,
        tags: String,
        attachmentReferences: [MarkdownAttachmentReference],
        attachmentTags: [String],
        now: Date,
        createdAt: Date? = nil,
        locationStamp: String = "",
        weatherStamp: String = ""
    ) -> String {
        var lines: [String] = []
        if let createdAt {
            lines.append("---")
            lines.append("captured_at: \(Self.formattedContextTimestamp(createdAt))")
            let location = locationStamp.trimmingCharacters(in: .whitespacesAndNewlines)
            if !location.isEmpty {
                lines.append("location: \(Self.yamlQuoted(location))")
            }
            let weather = weatherStamp.trimmingCharacters(in: .whitespacesAndNewlines)
            if !weather.isEmpty {
                lines.append("weather: \(Self.yamlQuoted(weather))")
            }
            lines.append("---")
            lines.append("")
        }
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBody.isEmpty {
            lines.append(trimmedBody)
            lines.append("")
        }
        for reference in attachmentReferences {
            lines.append(reference.markdownLine)
        }
        if !attachmentReferences.isEmpty {
            lines.append("")
        }

        let tagLine = ([tags, attachmentTags.joined(separator: " ")]
            .joined(separator: " ")
            .split(separator: " ")
            .map(String.init)
            .filter { !$0.isEmpty })
            .joined(separator: " ")
        if !tagLine.isEmpty {
            lines.append(tagLine)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Excludes the first line from the body ONLY when the sanitized filename stem
    /// faithfully preserves it (preventing silent loss of URLs or >180-byte first lines).
    static func captureBodyPreservingContent(from body: String, filenameStem: String) -> String {
        let lines = body.components(separatedBy: .newlines)
        guard let firstIndex = lines.firstIndex(where: {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else { return "" }
        let rawFirstLine = lines[firstIndex].trimmingCharacters(in: .whitespacesAndNewlines)
        let strippedHeading = rawFirstLine.hasPrefix("# ")
            ? String(rawFirstLine.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            : rawFirstLine
        if strippedHeading == filenameStem {
            return captureBodyExcludingTitle(from: body)
        }
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func captureBodyExcludingTitle(from body: String) -> String {
        var lines = body.components(separatedBy: .newlines)
        guard let titleIndex = lines.firstIndex(where: {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else { return "" }
        lines.remove(at: titleIndex)
        return lines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func capturedNoteMarkdown(title: String, body: String) -> String {
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = trimmedBody.components(separatedBy: .newlines)
        if lines.first == "---",
           let closingIndex = lines.indices.dropFirst().first(where: {
               lines[$0] == "---" || lines[$0] == "..."
           }) {
            let metadata = lines[...closingIndex].joined(separator: "\n")
            let content = lines.dropFirst(closingIndex + 1)
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return metadata + "\n# \(title)"
                + (content.isEmpty ? "\n" : "\n\n\(content)\n")
        }
        return "# \(title)" + (trimmedBody.isEmpty ? "\n" : "\n\n\(trimmedBody)\n")
    }

    private static func yamlQuoted(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }

    private static let formatterLock = NSLock()

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy/MM"
        return formatter
    }()

    private static let attachmentFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    private static let contextTimestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static func formattedMonth(_ date: Date) -> String {
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return monthFormatter.string(from: date)
    }

    private static func formattedAttachmentTimestamp(_ date: Date) -> String {
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return attachmentFormatter.string(from: date)
    }

    private static func formattedContextTimestamp(_ date: Date) -> String {
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return contextTimestampFormatter.string(from: date)
    }
}

struct TrashedMarkdownFile: Identifiable, Equatable {
    var id: String
    var originalRelativePath: String
    var title: String
    var trashedAt: Date
}

private struct TrashedMarkdownMetadata: Codable {
    var id: String
    var originalRelativePath: String
    var title: String
    var trashedAt: Date
    var wasPinned: Bool?
}

struct LibraryFolderNode: Identifiable, Equatable {
    var relativePath: String
    var name: String
    var directNoteCount: Int
    var totalNoteCount: Int
    var children: [LibraryFolderNode]

    var id: String { relativePath }

    static func makeTree(
        directoryPaths: some Sequence<String>,
        files: [RecentMarkdownFile]
    ) -> [LibraryFolderNode] {
        let excludedRoots: Set<String> = ["Attachments"]
        var paths = Set<String>()

        func includeAncestors(of rawPath: String) {
            let components = rawPath
                .split(separator: "/", omittingEmptySubsequences: true)
                .map(String.init)
            guard let root = components.first,
                  !excludedRoots.contains(root),
                  !components.contains(where: { excludedRoots.contains($0) || $0.hasPrefix(".") }) else { return }

            for depth in 1...components.count {
                let candidate = components.prefix(depth).joined(separator: "/")
                guard !candidate.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else {
                    break
                }
                paths.insert(candidate)
            }
        }

        for path in directoryPaths {
            includeAncestors(of: path)
        }
        for file in files {
            let parent = (file.relativePath as NSString).deletingLastPathComponent
            guard parent != ".", !parent.isEmpty else { continue }
            includeAncestors(of: parent)
        }

        let directCounts = files.reduce(into: [String: Int]()) { counts, file in
            let parent = (file.relativePath as NSString).deletingLastPathComponent
            guard paths.contains(parent) else { return }
            counts[parent, default: 0] += 1
        }

        let childrenByParent = paths.reduce(into: [String: [String]]()) { children, path in
            let rawParent = (path as NSString).deletingLastPathComponent
            let parent = rawParent == "." ? "" : rawParent
            children[parent, default: []].append(path)
        }

        func nodes(parent: String?) -> [LibraryFolderNode] {
            childrenByParent[parent ?? "", default: []]
                .map { path in
                    let children = nodes(parent: path)
                    let directCount = directCounts[path, default: 0]
                    return LibraryFolderNode(
                        relativePath: path,
                        name: (path as NSString).lastPathComponent,
                        directNoteCount: directCount,
                        totalNoteCount: directCount + children.reduce(0) { $0 + $1.totalNoteCount },
                        children: children
                    )
                }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }

        return nodes(parent: nil)
    }
}

struct LibraryAttachment: Identifiable, Equatable {
    var id: String
    var relativePath: String
    var fileName: String
    var modifiedAt: Date
    var byteCount: Int64
    var kind: Kind
    var owners: [Owner] = []

    struct Owner: Identifiable, Equatable {
        var id: String
        var title: String
        var destination: Destination
    }

    enum Destination: Equatable {
        case file(String)
        case memo(String)
    }

    enum Kind: Equatable {
        case image
        case video
        case audio
        case other

        init(fileExtension: String) {
            switch fileExtension.lowercased() {
            case "png", "jpg", "jpeg", "heic", "gif", "webp", "tif", "tiff":
                self = .image
            case "mov", "mp4", "m4v":
                self = .video
            case "m4a", "wav", "mp3", "aac", "caf", "aif", "aiff":
                self = .audio
            default:
                self = .other
            }
        }

        var systemImage: String {
            switch self {
            case .image: "photo"
            case .video: "video"
            case .audio: "waveform"
            case .other: "doc"
            }
        }
    }
}

struct MarkdownDocument: Identifiable, Equatable {
    var id: String
    var title: String
    var relativePath: String
    var markdown: String
    var modifiedAt: Date? = nil
    var isNew = false
}

enum MarkdownDocumentError: LocalizedError, Equatable {
    case invalidPath
    case changedExternally
    case attachmentReferenceNotFound
    case invalidAttachmentName
    case attachmentReferencedElsewhere

    var errorDescription: String? {
        switch self {
        case .invalidPath:
            String(localized: "This Markdown file is outside the authorized library.")
        case .changedExternally:
            String(localized: "This note changed elsewhere. Reopen it before editing again.")
        case .attachmentReferenceNotFound:
            String(localized: "This attachment is no longer referenced by the note.")
        case .invalidAttachmentName:
            String(localized: "Enter a valid attachment name.")
        case .attachmentReferencedElsewhere:
            String(localized: "This attachment is also used by another note and cannot be renamed safely.")
        }
    }
}

enum CaptureDraftError: LocalizedError, Equatable {
    case empty

    var errorDescription: String? {
        String(localized: "Add text or an attachment before saving.")
    }
}

enum PendingWriteValidationError: LocalizedError, Equatable {
    case invalidTargetPath
    case invalidAttachmentPath
    case invalidAttachmentData
    case invalidMarkdown
    case invalidReceipt
    case libraryMismatch
    case attachmentAlreadyExists
    case targetAlreadyExists

    var errorDescription: String? {
        switch self {
        case .targetAlreadyExists:
            String(localized: "A note with this name was created elsewhere. Try saving again.")
        case .libraryMismatch:
            String(localized: "This pending capture belongs to a different library.")
        default:
            String(localized: "A pending capture is damaged and was not written.")
        }
    }
}

extension PendingWriteValidationError: IrrecoverablePendingWriteError {
    var shouldPreserveOutsideActiveQueue: Bool {
        switch self {
        case .invalidTargetPath,
             .invalidMarkdown,
             .invalidAttachmentPath,
             .invalidAttachmentData,
             .invalidReceipt,
             .libraryMismatch,
             .attachmentAlreadyExists:
            return true
        case .targetAlreadyExists:
            return false
        }
    }
}

struct PreparedAttachmentPreview: Identifiable, Equatable, Sendable {
    var url: URL
    var relativePath: String
    var originalDigest: Data

    var id: String { "\(relativePath)|\(url.path)" }
    var isPDF: Bool { url.pathExtension.lowercased() == "pdf" }
}

enum AttachmentPreviewError: LocalizedError, Equatable {
    case invalidPath
    case unsupportedEditing
    case changedExternally

    var errorDescription: String? {
        switch self {
        case .invalidPath:
            String(localized: "This attachment is outside the authorized library.")
        case .unsupportedEditing:
            String(localized: "Only PDF attachments can be marked up here.")
        case .changedExternally:
            String(localized: "This attachment changed in another app. Reopen it before marking it up.")
        }
    }
}

struct LibrarySummary: Equatable {
    var allNotesCount = 0
    var inboxCount = 0
    var attachmentCount = 0
    var recentlyDeletedCount = 0
}

struct MarkdownTagMutationResult: Equatable {
    var sourceTag: String
    var replacementTag: String?
    var changedPaths: [String]
    var occurrenceCount: Int
}

enum MarkdownTagMutationError: LocalizedError, Equatable {
    case invalidTag
    case notFound
    case changedExternally(String)
    case rollbackFailed

    var errorDescription: String? {
        switch self {
        case .invalidTag:
            String(localized: "Enter a valid tag name.")
        case .notFound:
            String(localized: "This tag is no longer used by any active note.")
        case .changedExternally:
            String(localized: "A note changed elsewhere before the tag update completed.")
        case .rollbackFailed:
            String(localized: "Some tag changes could not be restored after the update failed.")
        }
    }
}

enum MarkdownLifecycleError: LocalizedError, Equatable {
    case protectedNote
    case noteNotFound
    case invalidTrashMetadata
    case invalidFolder
    case invalidFolderName
    case invalidNoteName
    case folderContainsUnsupportedItems
    case invalidConflictCopy
    case batchRollbackFailed

    var errorDescription: String? {
        switch self {
        case .protectedNote:
            String(localized: "Inbox cannot be deleted.")
        case .noteNotFound:
            String(localized: "This note is no longer available.")
        case .invalidTrashMetadata:
            String(localized: "This deleted note has invalid recovery information.")
        case .invalidFolder:
            String(localized: "This folder is no longer available.")
        case .invalidFolderName:
            String(localized: "Enter a valid folder name.")
        case .invalidNoteName:
            String(localized: "Enter a valid note name.")
        case .folderContainsUnsupportedItems:
            String(localized: "This folder contains files Mnote will not delete.")
        case .invalidConflictCopy:
            String(localized: "This file is not a recoverable conflict copy.")
        case .batchRollbackFailed:
            String(localized: "Some selected notes could not be restored after the operation failed.")
        }
    }
}

private extension JSONEncoder {
    static var mudsnote: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

private extension JSONDecoder {
    static var mudsnote: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

enum InboxMutation: Equatable {
    case delete(memoID: String)
    case pin(memoID: String)
    case addTag(memoID: String, tag: String)
    case replaceBody(memoID: String, expectedBody: String, newBody: String)
    case replaceBodyAndTags(
        memoID: String,
        expectedBody: String,
        newBody: String,
        tags: [String]
    )

    var memoID: String {
        switch self {
        case .delete(let memoID),
             .pin(let memoID),
             .addTag(let memoID, _),
             .replaceBody(let memoID, _, _),
             .replaceBodyAndTags(let memoID, _, _, _):
            memoID
        }
    }
}

enum InboxMutationError: LocalizedError, Equatable {
    case memoNotFound
    case memoChanged

    var errorDescription: String? {
        String(localized: "The memo changed before this action completed. Refresh and try again.")
    }
}

extension MarkdownAttachmentReference {
    var markdownLine: String {
        switch kind {
        case .image:
            return "![Image](\(relativePath))"
        case .video:
            return "[Video](\(relativePath))"
        case .audio:
            return "[Audio](\(relativePath))"
        case .file:
            let rawName = (relativePath as NSString).lastPathComponent
            let displayName = rawName.removingPercentEncoding ?? rawName
            return "[\(displayName)](\(relativePath))"
        }
    }
}
