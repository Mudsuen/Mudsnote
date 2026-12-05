import Foundation
import Testing
@testable import MudsnoteCore

struct CoreAuditRegressionTests {
    private func makeStore() throws -> (store: NoteStore, root: URL, cleanup: () -> Void) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mudsnote-core-audit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suiteName = "mudsnote.core-audit.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let notesDir = root.appendingPathComponent("Notes", isDirectory: true)
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
        let store = NoteStore(
            defaults: defaults,
            legacyDefaults: nil,
            appSupportDirectory: root.appendingPathComponent("Support", isDirectory: true)
        )
        store.notesDirectory = notesDir
        return (store, root, {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        })
    }

    @Test func renameAndDeleteTagPreserveTrailingSharpInTagNames() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        let noteURL = try env.store.saveNewNote(title: "Sharp", body: "Body", tags: ["C#", "C"])

        let renamedCount = try env.store.renameTag("C#", to: "F#")
        #expect(renamedCount == 1)
        #expect(try env.store.loadNote(at: noteURL).tags == ["F#", "C"])

        let deletedCount = try env.store.deleteTag("F#")
        #expect(deletedCount == 1)
        #expect(try env.store.loadNote(at: noteURL).tags == ["C"])
    }

    @Test func sameDirectoryRenamePreservesUnchangedOutgoingWikiLinks() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        _ = try env.store.saveNewNote(title: "Other Note", body: "Target body")
        let sourceURL = env.store.notesDirectory.appendingPathComponent("Source.md")
        try "# Source\n\nSee [[Other Note]] for details.\n".write(to: sourceURL, atomically: true, encoding: .utf8)

        let renamed = try env.store.updateNote(at: sourceURL, title: "Renamed Source", body: "See [[Other Note]] for details.")
        let contents = try String(contentsOf: renamed, encoding: .utf8)
        #expect(contents.contains("[[Other Note]]"))
        #expect(!contents.contains("%20"))
    }

    @Test func moveFolderIntoSelfIsSafeNoOp() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        let folder = try env.store.createFolder(named: "SelfMove", in: env.store.notesDirectory)
        let noteURL = try env.store.saveNewNote(title: "Inside", body: "Keep", in: folder)

        let moved = try env.store.moveFolder(at: folder, to: folder)
        #expect(moved == folder.standardizedFileURL)
        #expect(FileManager.default.fileExists(atPath: noteURL.path))
    }

    @Test func isArchivedNoteIgnoresAncestorArchiveDirectoriesAboveLibraryRoot() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        let archivedRoot = env.root.appendingPathComponent("Archive/LibraryNotes", isDirectory: true)
        try FileManager.default.createDirectory(at: archivedRoot, withIntermediateDirectories: true)
        env.store.configurePreferredDirectories([archivedRoot], defaultDirectory: archivedRoot)

        let activeNote = archivedRoot.appendingPathComponent("Work/active.md")
        let nestedArchiveNote = archivedRoot.appendingPathComponent("Archive/old.md")
        #expect(!env.store.isArchivedNote(at: activeNote))
        #expect(env.store.isArchivedNote(at: nestedArchiveNote))
    }

    @Test func cjkAdjacentPunctuationDoesNotCreateMandatoryLiteralTerms() {
        let query = NoteSearchQuery("苹果，香蕉(测试)")
        #expect(query.terms == ["苹果", "香蕉", "测试"])
        #expect(query.matches(title: "测试清单", body: "苹果和香蕉都在这里", tags: []))
    }

    @Test func menuBarIconDefaultsOffAndPersistsToggle() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        #expect(env.store.showMenuBarIcon == false)
        env.store.showMenuBarIcon = true
        #expect(env.store.showMenuBarIcon == true)
        env.store.showMenuBarIcon = false
        #expect(env.store.showMenuBarIcon == false)
    }

    @Test func aiMemorySyncIgnoresTimestampOnlyDiffAndFencedCodeHeadings() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        let memoryDir = env.root.appendingPathComponent("Memory", isDirectory: true)
        try FileManager.default.createDirectory(at: memoryDir, withIntermediateDirectories: true)
        let memory = """
        ## Mudsnote Architecture

        ```bash
        # shell comment that is not a heading
        echo hello
        ```

        Keep local Markdown files.

        ## Unrelated Project

        Should not appear.
        """
        try memory.write(to: memoryDir.appendingPathComponent("MEMORY.md"), atomically: true, encoding: .utf8)

        let service = AIMemorySyncService(memoryDirectory: memoryDir, destinationRoot: env.store.notesDirectory)
        let day1 = Date(timeIntervalSince1970: 1_800_000_000)
        let day2 = day1.addingTimeInterval(86_400)

        let first = try service.sync(lastSyncDate: nil, now: day1, force: false)
        let second = try service.sync(lastSyncDate: day1, now: day2, force: true)
        let contents = try String(contentsOf: first.destinationURL, encoding: .utf8)

        #expect(first.didWrite)
        #expect(!second.didWrite)
        #expect(contents.contains("Keep local Markdown files."))
        #expect(!contents.contains("Should not appear."))
    }

    @Test func codexRuntimeLocatorRejectsDirectoryNamedCodex() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        let fakeDir = env.root.appendingPathComponent("codex", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeDir, withIntermediateDirectories: true)

        #expect(CodexRuntimeLocator.resolve(configuredPath: fakeDir.path, environmentPath: nil, homeDirectory: env.root.path) == nil)
    }

    @Test func noteOverviewRemapStandardizesAndDeduplicatesCards() {
        let oldURL = URL(fileURLWithPath: "/tmp/Notes/Old.md")
        let newURL = URL(fileURLWithPath: "/tmp/Notes/New.md")
        var overview = NoteOverview()
        let oldID = overview.add(oldURL)
        let newID = overview.add(newURL)
        let peerID = overview.add(URL(fileURLWithPath: "/tmp/Notes/Peer.md"))
        overview.connect(oldID, peerID)

        overview.remap(oldURL, to: newURL)
        #expect(overview.cards.filter { $0.url.standardizedFileURL == newURL.standardizedFileURL }.count == 1)
        #expect(overview.connections == [NoteOverview.Connection(from: newID, to: peerID)])
    }

    @Test func inlineTagExtractionIgnoresHexColorsAndNumericReferences() {
        let migration = MarkdownEditorDocument.extractingInlineTags(
            from: "Color #ff00aa issue #123 real #swift/ios"
        )
        #expect(migration.tags == ["swift/ios"])
        #expect(migration.occurrenceCount == 1)
        #expect(migration.body.contains("#ff00aa"))
        #expect(migration.body.contains("#123"))
    }

    @Test func sqliteIncrementalSearchCachePersistsUpdatesWithoutRebuildingAllNotes() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        let aURL = try env.store.saveNewNote(title: "Alpha", body: "SQLite 增量索引基准测试", tags: ["sqlite"])
        let bURL = try env.store.saveNewNote(title: "Beta", body: "知识图谱缓存验证", tags: ["graph"])

        #expect(env.store.prewarmSearchIndex() == 2)
        #expect(env.store.searchIndexCacheURL.pathExtension == "sqlite")
        #expect(FileManager.default.fileExists(atPath: env.store.searchIndexCacheURL.path))

        env.store.searchIndexEntryReadCountForTesting = 0
        _ = try env.store.updateNote(at: bURL, title: "Beta", body: "更新后的全文搜索内容", tags: ["graph", "updated"])
        #expect(env.store.prewarmSearchIndex() == 2)
        #expect(env.store.searchIndexEntryReadCountForTesting == 1)
        #expect(env.store.searchNotes(query: "更新后的全文", limit: 5).first?.url.standardizedFileURL == bURL.standardizedFileURL)
        #expect(env.store.searchNotes(query: "增量索引", limit: 5).first?.url.standardizedFileURL == aURL.standardizedFileURL)
    }

    @Test func cachedNoteLinkIndexReturnsConsistentBacklinks() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        let targetURL = try env.store.saveNewNote(
            title: "Architecture",
            body: "SQLite FTS5 indexing architecture design",
            tags: ["architecture", "storage"]
        )
        let targetStem = targetURL.deletingPathExtension().lastPathComponent
        let linkerURL = try env.store.saveNewNote(
            title: "Caller",
            body: "See [[\(targetStem)]] for details.",
            tags: ["work"]
        )

        let first = env.store.linkRelations(for: targetURL)
        let second = env.store.linkRelations(for: targetURL)
        #expect(first == second)
        #expect(first.incoming.map(\.url) == [linkerURL.standardizedFileURL])
    }

    @Test func pinnedNotePathsCacheServesRepeatedReadsAndDetectsExternalDiskChanges() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        let firstURL = try env.store.saveNewNote(title: "Pinned One", body: "One")
        let secondURL = try env.store.saveNewNote(title: "Pinned Two", body: "Two")

        env.store.setLibraryNotePinned(true, at: firstURL)
        #expect(env.store.libraryPinnedNotePaths == [firstURL.standardizedFileURL.path])
        #expect(env.store.libraryPinnedNotePaths == [firstURL.standardizedFileURL.path])

        // External write to .mudsnote/pins.json must invalidate the stat-backed cache.
        let pinsFile = env.store.notesDirectory.appendingPathComponent(".mudsnote/pins.json")
        let updatedData = try JSONEncoder().encode([firstURL.lastPathComponent, secondURL.lastPathComponent].sorted())
        try updatedData.write(to: pinsFile, options: .atomic)
        let bumpedDate = Date().addingTimeInterval(5)
        try FileManager.default.setAttributes([.modificationDate: bumpedDate], ofItemAtPath: pinsFile.path)

        let reloaded = Set(env.store.libraryPinnedNotePaths)
        #expect(reloaded == Set([firstURL.standardizedFileURL.path, secondURL.standardizedFileURL.path]))
    }

    @Test func cachedNotesSeedsDiskSnapshotSoValidationAvoidsSecondDecode() throws {
        let env = try makeStore()
        defer { env.cleanup() }
        let notesDirectory = env.store.notesDirectory
        _ = try env.store.saveNewNote(title: "Launch Alpha", body: "Alpha body")
        _ = try env.store.saveNewNote(title: "Launch Beta", body: "Beta body")
        #expect(env.store.prewarmSearchIndex(roots: [notesDirectory]) == 2)

        let relaunched = NoteStore(
            defaults: env.store.defaults,
            legacyDefaults: nil,
            appSupportDirectory: env.store.appSupportDirectory
        )
        relaunched.configurePreferredDirectories([notesDirectory], defaultDirectory: notesDirectory)
        let cached = relaunched.cachedNotes(limit: 50, roots: [notesDirectory])
        #expect(cached?.count == 2)
        #expect(relaunched.lastDiskLoadedSearchIndexSnapshot != nil)
        #expect(relaunched.searchIndexSnapshot == nil)

        let validated = relaunched.listNotesRefreshingIndex(limit: 50, roots: [notesDirectory])
        #expect(validated.count == 2)
        #expect(relaunched.searchIndexEntryReadCountForTesting == 0)
        #expect(relaunched.lastDiskLoadedSearchIndexSnapshot == nil)
        #expect(relaunched.searchIndexSnapshot != nil)
    }

    @Test func codexProcessExecutionEnforcesTimeoutAndTerminatesHungChild() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mudsnote-timeout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            _ = try await CodexProcessExecution.runPrepared(
                process,
                prompt: "test",
                workingDirectory: tempDir,
                terminationGrace: .milliseconds(100),
                timeout: .milliseconds(150)
            )
            Issue.record("Expected timeout error")
        } catch let error as AIError {
            #expect(error.localizedDescription.contains("超时"))
        }
    }
}
