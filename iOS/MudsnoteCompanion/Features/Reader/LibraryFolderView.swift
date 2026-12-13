import SwiftUI
import UIKit

enum LibraryFileScope {
    case all
    case pathPrefix(String)

    func files(from inventory: [RecentMarkdownFile]) -> [RecentMarkdownFile] {
        switch self {
        case .all:
            inventory
        case .pathPrefix(let prefix):
            inventory.filter { $0.relativePath.hasPrefix(prefix) }
        }
    }

    func contains(_ result: MarkdownSearchResult) -> Bool {
        switch (self, result.destination) {
        case (.all, _):
            true
        case (.pathPrefix(let prefix), .file(let file)):
            file.relativePath.hasPrefix(prefix)
        case (.pathPrefix, .memo):
            false
        }
    }

    var newNoteFolder: String? {
        switch self {
        case .all:
            nil
        case .pathPrefix(let prefix):
            prefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
    }
}

struct LibraryFolderView: View {
    @EnvironmentObject private var appModel: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var isSearchFocused = false
    var folder: LibraryFolderNode
    @State private var isCreatingFolder = false
    @State private var isRenamingFolder = false
    @State private var isConfirmingDelete = false
    @State private var folderName = ""
    @State private var isSelecting = false
    @State private var selectedPaths = Set<String>()
    @State private var searchQuery = ""
    @AppStorage("mudsnote.ios.noteViewStyle") private var viewStyleRawValue = NoteViewStyle.list.rawValue
    @AppStorage("mudsnote.ios.noteSortOrder") private var sortOrderRawValue = NoteSortOrder.modified.rawValue
    @AppStorage("mudsnote.ios.noteSortDirection") private var sortDirectionRawValue = NoteSortDirection.standard.rawValue
    @AppStorage("mudsnote.ios.groupNotesByDate") private var groupByDate = true

    private var currentFolder: LibraryFolderNode {
        appModel.allFolders.first { $0.id == folder.id } ?? folder
    }

    private var directFiles: [RecentMarkdownFile] {
        appModel.libraryFiles.filter {
            ($0.relativePath as NSString).deletingLastPathComponent == folder.relativePath
        }
    }

    private var sortOrder: NoteSortOrder {
        NoteSortOrder(rawValue: sortOrderRawValue) ?? .modified
    }
    private var sortDirection: NoteSortDirection {
        NoteSortDirection(rawValue: sortDirectionRawValue) ?? .standard
    }
    private var viewStyle: NoteViewStyle {
        NoteViewStyle(rawValue: viewStyleRawValue) ?? .list
    }
    private var pinnedFiles: [RecentMarkdownFile] {
        NoteListPresentation.sorted(
            directFiles.filter(\.isPinned),
            by: sortOrder,
            direction: sortDirection
        )
    }
    private var otherSections: [NoteDateSection] {
        NoteListPresentation.sections(
            for: directFiles.filter { !$0.isPinned },
            sortedBy: sortOrder,
            direction: sortDirection,
            groupByDate: groupByDate
        )
    }
    private var moveDestinations: [LibraryFolderNode] {
        appModel.allFolders.filter {
            $0.relativePath != currentFolder.relativePath
                && !$0.relativePath.hasPrefix(currentFolder.relativePath + "/")
        }
    }
    private var selectedFiles: [RecentMarkdownFile] {
        directFiles.filter { selectedPaths.contains($0.relativePath) }
    }
    private var normalizedSearchQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var scopedSearchResults: [MarkdownSearchResult] {
        let directPaths = Set(directFiles.map(\.relativePath))
        return appModel.searchResults.filter { result in
            guard case .file(let file) = result.destination else { return false }
            return directPaths.contains(file.relativePath)
        }
    }
    private var searchIsPending: Bool {
        appModel.isSearching || appModel.completedSearchQuery != normalizedSearchQuery
    }

    private func buildFolderSnapshot() -> (
        folder: LibraryFolderNode,
        direct: [RecentMarkdownFile],
        pinned: [RecentMarkdownFile],
        sections: [NoteDateSection]
    ) {
        let folder = currentFolder
        let direct = directFiles
        let order = sortOrder
        let dir = sortDirection
        let pinned = NoteListPresentation.sorted(direct.filter(\.isPinned), by: order, direction: dir)
        let sections = NoteListPresentation.sections(
            for: direct.filter { !$0.isPinned },
            sortedBy: order,
            direction: dir,
            groupByDate: groupByDate
        )
        return (folder, direct, pinned, sections)
    }

    var body: some View {
        Group {
            if !normalizedSearchQuery.isEmpty {
                NoteListSearchResultsView(
                    query: normalizedSearchQuery,
                    results: scopedSearchResults,
                    isPending: searchIsPending
                ) { result in
                    isSearchFocused = false
                    appModel.openSearchResult(result)
                }
            } else {
                let snapshot = buildFolderSnapshot()
                VStack(alignment: .leading, spacing: 0) {
                    NotesListCountLabel(count: snapshot.direct.count)

                    if viewStyle == .gallery {
                        folderGallery(
                            folder: snapshot.folder,
                            direct: snapshot.direct,
                            pinned: snapshot.pinned,
                            sections: snapshot.sections
                        )
                    } else {
                        List {
                            if !isSelecting {
                                ForEach(snapshot.folder.children) { child in
                                    NavigationLink {
                                        LibraryFolderView(folder: child)
                                    } label: {
                                        LibraryFolderRow(
                                            title: child.name,
                                            subtitle: child.relativePath,
                                            systemImage: "folder.fill",
                                            count: child.totalNoteCount
                                        )
                                    }
                                    .accessibilityIdentifier("folder-row-\(child.relativePath)")
                                    .modifier(FolderLifecycleActions(folder: child))
                                }
                            }

                            if !snapshot.pinned.isEmpty {
                                Section {
                                    ForEach(snapshot.pinned) { file in
                                        noteRow(file)
                                    }
                                } header: {
                                    NotesListSectionHeader(title: String(localized: "Pinned"))
                                }
                            }
                            ForEach(snapshot.sections) { section in
                                Section {
                                    ForEach(section.files) { file in
                                        noteRow(file)
                                    }
                                } header: {
                                    if let title = section.title {
                                        NotesListSectionHeader(title: title)
                                    } else if !snapshot.pinned.isEmpty {
                                        NotesListSectionHeader(title: String(localized: "Notes"))
                                    }
                                }
                            }

                            if snapshot.folder.children.isEmpty, snapshot.direct.isEmpty {
                                ContentUnavailableView("No Notes", systemImage: "folder")
                                    .listRowBackground(Color.clear)
                            }
                        }
                        .listStyle(.insetGrouped)
                        .listSectionSpacing(22)
                        .scrollContentBackground(.hidden)
                    }
                }
            }
        }
        .background(MudsnoteColors.canvas)
        .refreshable {
            await appModel.refreshInbox()
        }
        .navigationTitle(
            isSelecting
                ? String(
                    format: String(localized: "notes.selected.format"),
                    locale: .current,
                    selectedPaths.count
                )
                : currentFolder.name
        )
        .toolbar {
            folderNavigationToolbar
        }
        .safeAreaInset(edge: .bottom) {
            if isSelecting {
                SelectedNotesActionBar(
                    files: selectedFiles,
                    destinations: moveDestinations,
                    finish: finishSelecting
                )
            }
        }
        .toolbar {
            folderBottomToolbar
        }
        .notesNativeToolbarSearch(
            text: $searchQuery,
            isPresented: $isSearchFocused
        )
        .notesGlassBottomToolbar()
        .alert("New Folder", isPresented: $isCreatingFolder) {
            TextField("Folder Name", text: $folderName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let name = folderName
                let parent = currentFolder.relativePath
                Task { _ = await appModel.createFolder(named: name, parent: parent) }
            }
            .disabled(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert("Rename Folder", isPresented: $isRenamingFolder) {
            TextField("Folder Name", text: $folderName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                let name = folderName
                let target = currentFolder
                Task {
                    if await appModel.renameFolder(target, to: name) {
                        dismiss()
                    }
                }
            }
            .disabled(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog(
            "Delete Folder?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Notes", role: .destructive) {
                let target = currentFolder
                Task {
                    if await appModel.deleteFolder(target) {
                        dismiss()
                    }
                }
            }
        } message: {
            Text("Notes in this folder will move to Recently Deleted. Other files will be preserved.")
        }
        .onChange(of: directFiles.map(\.relativePath)) { _, paths in
            selectedPaths.formIntersection(paths)
        }
        .task(id: NotesListSearchTaskID(
            query: normalizedSearchQuery,
            libraryRevision: appModel.libraryRevision
        )) {
            guard !normalizedSearchQuery.isEmpty else {
                appModel.clearSearch()
                return
            }
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            await appModel.searchLibrary(query: normalizedSearchQuery)
        }
        .onDisappear {
            isSearchFocused = false
            appModel.clearSearch()
        }
    }

    @ToolbarContentBuilder
    private var folderNavigationToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if isSelecting {
                Button(selectedPaths.count == directFiles.count ? "Deselect All" : "Select All") {
                    toggleAllFolderNotesSelection()
                }
                .accessibilityIdentifier("toggle-select-all-notes")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if isSelecting {
                Button("Done") { finishSelecting() }
                    .accessibilityIdentifier("finish-note-selection")
            } else {
                folderActionsMenu
            }
        }
    }

    private var folderActionsMenu: some View {
        Menu {
            Button {
                isSelecting = true
            } label: {
                Label("Select Notes", systemImage: "checkmark.circle")
            }
            Divider()
            Button {
                folderName = ""
                isCreatingFolder = true
            } label: {
                Label("New Folder", systemImage: "folder.badge.plus")
            }
            Button {
                folderName = currentFolder.name
                isRenamingFolder = true
            } label: {
                Label("Rename Folder", systemImage: "pencil")
            }
            folderMoveMenu
            Button {
                appModel.createNote(inFolder: currentFolder.relativePath)
            } label: {
                Label("New Note", systemImage: "square.and.pencil")
            }
            Button(role: .destructive) {
                isConfirmingDelete = true
            } label: {
                Label("Delete Folder", systemImage: "trash")
            }
            Divider()
            NoteViewStyleMenuContent(viewStyleRawValue: $viewStyleRawValue)
            Divider()
            NoteListSortMenuContent(
                sortOrderRawValue: $sortOrderRawValue,
                sortDirectionRawValue: $sortDirectionRawValue,
                groupByDate: $groupByDate
            )
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Folder Actions")
        .accessibilityIdentifier("folder-actions")
    }

    private var folderMoveMenu: some View {
        Menu {
            if currentFolder.relativePath.contains("/") {
                Button {
                    moveCurrentFolder(to: nil)
                } label: {
                    Label("Top Level", systemImage: "tray")
                }
            }
            ForEach(moveDestinations) { destination in
                Button {
                    moveCurrentFolder(to: destination)
                } label: {
                    Label(destination.relativePath, systemImage: "folder")
                }
            }
        } label: {
            Label("Move Folder", systemImage: "folder.badge.arrow.forward")
        }
    }

    private func toggleAllFolderNotesSelection() {
        if selectedPaths.count == directFiles.count {
            selectedPaths.removeAll()
        } else {
            selectedPaths = Set(directFiles.map(\.relativePath))
        }
    }

    private func moveCurrentFolder(to destination: LibraryFolderNode?) {
        let target = currentFolder
        Task {
            let moved = await appModel.moveFolder(target, to: destination)
            if moved { dismiss() }
        }
    }

    @ToolbarContentBuilder
    private var folderBottomToolbar: some ToolbarContent {
        if !isSelecting {
            NotesBottomCommandBar(
                searchText: $searchQuery,
                searchFocused: $isSearchFocused,
                voiceInput: {
                    isSearchFocused = false
                    appModel.showCapture(.audio, inFolder: currentFolder.relativePath)
                },
                newNote: {
                    isSearchFocused = false
                    appModel.showCapture(.text, inFolder: currentFolder.relativePath)
                }
            )
        }
    }

    private func folderGallery(
        folder: LibraryFolderNode,
        direct: [RecentMarkdownFile],
        pinned: [RecentMarkdownFile],
        sections: [NoteDateSection]
    ) -> some View {
        let imagesByPath = appModel.imageAttachmentsByPath
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if !isSelecting, !folder.children.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(folder.children) { child in
                            NavigationLink {
                                LibraryFolderView(folder: child)
                            } label: {
                                LibraryFolderRow(
                                    title: child.name,
                                    subtitle: child.relativePath,
                                    systemImage: "folder.fill",
                                    count: child.totalNoteCount
                                )
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.mudsnotePlain)
                            .accessibilityIdentifier("folder-row-\(child.relativePath)")
                            .modifier(FolderLifecycleActions(folder: child))
                        }
                    }
                    .background(MudsnoteColors.card, in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(MudsnoteColors.line, lineWidth: 1)
                    }
                }

                if !pinned.isEmpty {
                    NoteGallerySection(
                        title: String(localized: "Pinned"),
                        files: pinned,
                        dateBasis: sortOrder.dateBasis,
                        galleryImagesByPath: imagesByPath,
                        isSelecting: isSelecting,
                        selectedPaths: selectedPaths,
                        toggleSelection: toggleSelection
                    )
                }
                ForEach(sections) { section in
                    NoteGallerySection(
                        title: section.title ?? (!pinned.isEmpty ? String(localized: "Notes") : nil),
                        files: section.files,
                        dateBasis: sortOrder.dateBasis,
                        galleryImagesByPath: imagesByPath,
                        isSelecting: isSelecting,
                        selectedPaths: selectedPaths,
                        toggleSelection: toggleSelection
                    )
                }

                if folder.children.isEmpty, direct.isEmpty {
                    ContentUnavailableView("No Notes", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .accessibilityIdentifier("note-gallery")
    }

    @ViewBuilder
    private func noteRow(_ file: RecentMarkdownFile) -> some View {
        if isSelecting {
            SelectableNoteFileRow(
                file: file,
                dateBasis: sortOrder.dateBasis,
                showsFolder: false,
                isSelected: selectedPaths.contains(file.relativePath)
            ) {
                if !selectedPaths.insert(file.relativePath).inserted {
                    selectedPaths.remove(file.relativePath)
                }
            }
        } else {
            NoteFileButton(file: file, dateBasis: sortOrder.dateBasis, showsFolder: false)
        }
    }

    private func finishSelecting() {
        selectedPaths.removeAll()
        isSelecting = false
    }

    private func toggleSelection(_ file: RecentMarkdownFile) {
        if !selectedPaths.insert(file.relativePath).inserted {
            selectedPaths.remove(file.relativePath)
        }
    }
}

struct FolderLifecycleActions: ViewModifier {
    @EnvironmentObject private var appModel: AppModel
    var folder: LibraryFolderNode
    var isManagementMode = false
    @State private var folderName = ""
    @State private var isCreatingSubfolder = false
    @State private var isRenaming = false
    @State private var isConfirmingDelete = false
    @State private var isDropTargeted = false

    private var moveDestinations: [LibraryFolderNode] {
        appModel.allFolders.filter {
            $0.relativePath != folder.relativePath
                && !$0.relativePath.hasPrefix(folder.relativePath + "/")
        }
    }

    func body(content: Content) -> some View {
        dragAndDrop(content)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) {
                    isConfirmingDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            .contextMenu {
                lifecycleMenuItems
            }
            .overlay(alignment: .trailing) {
                if isManagementMode {
                    HStack(spacing: 0) {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(MudsnoteColors.muted)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                            .draggable(folder.relativePath)
                            .dropDestination(for: String.self) { sourcePaths, _ in
                                acceptDrop(sourcePaths)
                            } isTargeted: { targeted in
                                updateDropTarget(targeted)
                            }
                            .accessibilityIdentifier("folder-drag-handle-\(folder.relativePath)")

                        Menu {
                            lifecycleMenuItems
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(NotesCloneColors.folderYellow)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Folder Actions")
                        .accessibilityIdentifier("folder-management-\(folder.relativePath)")
                    }
                    .padding(.trailing, 10)
                }
            }
            .alert("New Subfolder", isPresented: $isCreatingSubfolder) {
                TextField("Folder Name", text: $folderName)
                Button("Cancel", role: .cancel) {}
                Button("Create") {
                    let name = folderName
                    let parent = folder.relativePath
                    Task { _ = await appModel.createFolder(named: name, parent: parent) }
                }
                .disabled(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .alert("Rename Folder", isPresented: $isRenaming) {
                TextField("Folder Name", text: $folderName)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    let name = folderName
                    let target = folder
                    Task { _ = await appModel.renameFolder(target, to: name) }
                }
                .disabled(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog(
                "Delete Folder?",
                isPresented: $isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button("Cancel", role: .cancel) {}
                Button("Delete Notes", role: .destructive) {
                    let target = folder
                    Task { _ = await appModel.deleteFolder(target) }
                }
            } message: {
                Text("Notes in this folder will move to Recently Deleted. Other files will be preserved.")
            }
    }

    @ViewBuilder
    private func dragAndDrop(_ content: Content) -> some View {
        if isManagementMode {
            content
                .dropDestination(for: String.self) { sourcePaths, _ in
                    acceptDrop(sourcePaths)
                } isTargeted: { targeted in
                    updateDropTarget(targeted)
                }
                .background(
                    NotesCloneColors.folderYellow.opacity(isDropTargeted ? 0.13 : 0),
                    in: RoundedRectangle(cornerRadius: MudsnoteRadius.card)
                )
                .overlay {
                    if isDropTargeted {
                        RoundedRectangle(cornerRadius: MudsnoteRadius.card)
                            .stroke(NotesCloneColors.folderYellow, lineWidth: 2)
                    }
                }
        } else {
            content
        }
    }

    private func acceptDrop(_ sourcePaths: [String]) -> Bool {
        guard let sourcePath = sourcePaths.first,
              sourcePath != folder.relativePath,
              !folder.relativePath.hasPrefix(sourcePath + "/"),
              let source = appModel.allFolders.first(where: {
                  $0.relativePath == sourcePath
              }) else { return false }
        let destination = folder
        Task { _ = await appModel.moveFolder(source, to: destination) }
        return true
    }

    private func updateDropTarget(_ targeted: Bool) {
        withAnimation(.easeInOut(duration: 0.16)) {
            isDropTargeted = targeted
        }
    }

    @ViewBuilder
    private var lifecycleMenuItems: some View {
        Button {
            folderName = ""
            isCreatingSubfolder = true
        } label: {
            Label("New Subfolder", systemImage: "folder.badge.plus")
        }
        Button {
            folderName = folder.name
            isRenaming = true
        } label: {
            Label("Rename Folder", systemImage: "pencil")
        }
        Menu {
            if folder.relativePath.contains("/") {
                Button {
                    let target = folder
                    Task { _ = await appModel.moveFolder(target, to: nil) }
                } label: {
                    Label("Top Level", systemImage: "tray")
                }
            }
            ForEach(moveDestinations) { destination in
                Button {
                    let target = folder
                    Task { _ = await appModel.moveFolder(target, to: destination) }
                } label: {
                    Label(destination.relativePath, systemImage: "folder")
                }
            }
        } label: {
            Label("Move Folder", systemImage: "folder.badge.arrow.forward")
        }
        Button(role: .destructive) {
            isConfirmingDelete = true
        } label: {
            Label("Delete Folder", systemImage: "trash")
        }
    }
}

struct SelectableNoteFileRow: View {
    var file: RecentMarkdownFile
    var dateBasis: NoteDateBasis
    var showsFolder = true
    var isSelected: Bool
    var toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? NotesCloneColors.folderYellow : MudsnoteColors.muted)
                RecentFileRow(
                    file: file,
                    dateBasis: dateBasis,
                    showsFolder: showsFolder
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.mudsnotePlain)
        .accessibilityIdentifier("selectable-note-row-\(file.id)")
    }
}

struct SelectedNotesActionBar: View {
    @EnvironmentObject private var appModel: AppModel
    @State private var isConfirmingDelete = false
    var files: [RecentMarkdownFile]
    var destinations: [LibraryFolderNode]
    var finish: () -> Void

    private var canMoveOrDelete: Bool {
        !files.isEmpty && files.allSatisfy(appModel.canReorganize)
    }

    private var canDelete: Bool {
        !files.isEmpty && files.allSatisfy(appModel.canMoveToRecentlyDeleted)
    }

    private var shouldPin: Bool {
        !files.allSatisfy(\.isPinned)
    }

    private var canMoveToTopLevel: Bool {
        files.contains {
            !(($0.relativePath as NSString).deletingLastPathComponent).isEmpty
        }
    }

    private var availableDestinations: [LibraryFolderNode] {
        destinations.filter { destination in
            files.contains {
                ($0.relativePath as NSString).deletingLastPathComponent
                    != destination.relativePath
            }
        }
    }

    var body: some View {
        HStack(spacing: 22) {
            Text(
                String(
                    format: String(localized: "notes.selected.format"),
                    locale: .current,
                    files.count
                )
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(MudsnoteColors.muted)
            .frame(minWidth: 68, alignment: .leading)

            Spacer(minLength: 0)

            Menu {
                if canMoveToTopLevel {
                    Button {
                        let selected = files
                        Task {
                            if await appModel.moveNotes(selected, toFolder: nil) {
                                finish()
                            }
                        }
                    } label: {
                        Label("Top Level", systemImage: "tray")
                    }
                }
                ForEach(availableDestinations) { destination in
                    Button(destination.relativePath) {
                        let selected = files
                        Task {
                            if await appModel.moveNotes(
                                selected,
                                toFolder: destination.relativePath
                            ) {
                                finish()
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "folder")
                    .frame(width: 34, height: 34)
            }
            .disabled(
                !canMoveOrDelete
                    || (!canMoveToTopLevel && availableDestinations.isEmpty)
            )
            .accessibilityLabel("Move Selected Notes")
            .accessibilityIdentifier("move-selected-notes")

            Button {
                let selected = files
                let pin = shouldPin
                Task {
                    if await appModel.setPinned(selected, isPinned: pin) {
                        finish()
                    }
                }
            } label: {
                Image(systemName: shouldPin ? "pin" : "pin.slash")
                    .frame(width: 34, height: 34)
            }
            .disabled(files.isEmpty)
            .accessibilityLabel(shouldPin ? "Pin Selected Notes" : "Unpin Selected Notes")
            .accessibilityIdentifier("pin-selected-notes")

            Button(role: .destructive) {
                isConfirmingDelete = true
            } label: {
                Image(systemName: "trash")
                    .frame(width: 34, height: 34)
            }
            .disabled(!canDelete)
            .accessibilityLabel("Delete Selected Notes")
            .accessibilityIdentifier("delete-selected-notes")
        }
        .font(.title3)
        .foregroundStyle(MudsnoteColors.text)
        .padding(.horizontal, 18)
        .frame(height: 58)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(MudsnoteColors.line).frame(height: 1)
        }
        .confirmationDialog(
            "Delete Selected Notes?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                let selected = files
                Task {
                    if await appModel.moveToRecentlyDeleted(selected) {
                        finish()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can restore these notes later from Recently Deleted.")
        }
    }
}

struct NoteGallerySection: View {
    var title: String?
    var files: [RecentMarkdownFile]
    var dateBasis: NoteDateBasis
    var galleryImagesByPath: [String: LibraryAttachment] = [:]
    var isSelecting: Bool
    var selectedPaths: Set<String>
    var toggleSelection: (RecentMarkdownFile) -> Void

    var body: some View {
        Section {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(files) { file in
                    let galleryImage = file.galleryImagePath.flatMap { galleryImagesByPath[$0] }
                    if isSelecting {
                        SelectableNoteGalleryCard(
                            file: file,
                            dateBasis: dateBasis,
                            galleryImage: galleryImage,
                            isSelected: selectedPaths.contains(file.relativePath)
                        ) {
                            toggleSelection(file)
                        }
                    } else {
                        NoteGalleryFileButton(file: file, dateBasis: dateBasis)
                    }
                }
            }
        } header: {
            if let title {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(MudsnoteColors.text)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct HomeTimelineCardSection: View {
    @EnvironmentObject private var appModel: AppModel
    var section: HomeTimelineSection
    var dateBasis: NoteDateBasis = .modified
    var isSelecting: Bool
    var selectedIDs: Set<String>
    var toggleSelection: (HomeTimelineEntry) -> Void

    var body: some View {
        Section {
            LazyVStack(alignment: .leading, spacing: 12) {
                let imagesByPath = appModel.imageAttachmentsByPath
                ForEach(section.entries) { entry in
                    let galleryImage: LibraryAttachment? = {
                        guard case .file(let file) = entry,
                              let path = file.galleryImagePath else { return nil }
                        return imagesByPath[path]
                    }()
                    HomeTimelineGalleryEntryButton(
                        entry: entry,
                        dateBasis: dateBasis,
                        galleryImage: galleryImage,
                        isSelecting: isSelecting,
                        isSelected: selectedIDs.contains(entry.id),
                        toggleSelection: { toggleSelection(entry) }
                    )
                    .task(id: entry.fileNeedingContent?.relativePath) {
                        guard let file = entry.fileNeedingContent else { return }
                        await appModel.loadLibraryContentIfNeeded(for: file)
                    }
                }
            }
        } header: {
            if let title = section.title {
                HStack(spacing: 0) {
                    Text(title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(MudsnoteColors.text)

                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("home-section-header-\(section.id)")
            }
        }
    }
}

struct HomeTimelineListSection: View {
    @EnvironmentObject private var appModel: AppModel
    var section: HomeTimelineSection
    var dateBasis: NoteDateBasis = .modified
    var isSelecting: Bool
    var selectedIDs: Set<String>
    var toggleSelection: (HomeTimelineEntry) -> Void

    var body: some View {
        Section {
            LazyVStack(spacing: 0) {
                ForEach(Array(section.entries.enumerated()), id: \.element.id) { index, entry in
                    HomeTimelineListEntryButton(
                        entry: entry,
                        dateBasis: dateBasis,
                        isSelecting: isSelecting,
                        isSelected: selectedIDs.contains(entry.id),
                        toggleSelection: { toggleSelection(entry) }
                    )
                    .padding(.horizontal, 16)
                    .background(
                        isSelecting && selectedIDs.contains(entry.id)
                            ? MudsnoteColors.primary.opacity(0.06)
                            : Color.clear
                    )
                    .overlay(alignment: .bottom) {
                        if index < section.entries.count - 1 {
                            Rectangle()
                                .fill(NotesCloneColors.separator)
                                .frame(height: 0.75)
                                .padding(.leading, isSelecting ? 48 : 16)
                        }
                    }
                    .task(id: entry.fileNeedingContent?.relativePath) {
                        guard let file = entry.fileNeedingContent else { return }
                        await appModel.loadLibraryContentIfNeeded(for: file)
                    }
                }
            }
            .background(
                MudsnoteColors.noteCard,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(MudsnoteColors.line, lineWidth: 1)
            }
        } header: {
            if let title = section.title {
                HStack(spacing: 0) {
                    Text(title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(MudsnoteColors.text)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("home-section-header-\(section.id)")
            }
        }
    }
}

struct HomeTimelineGalleryEntryButton: View {
    var entry: HomeTimelineEntry
    var dateBasis: NoteDateBasis = .modified
    var galleryImage: LibraryAttachment? = nil
    var isSelecting: Bool
    var isSelected: Bool
    var toggleSelection: () -> Void

    var body: some View {
        if isSelecting {
            Button(action: toggleSelection) {
                galleryContent
            }
            .buttonStyle(.mudsnotePlain)
            .accessibilityIdentifier("selectable-home-note-\(entry.id)")
        } else {
            switch entry {
            case .file(let file):
                NoteGalleryFileButton(file: file, dateBasis: dateBasis)
            case .memo(let memo):
                HomeMemoCardButton(memo: memo)
            }
        }
    }

    @ViewBuilder
    private var galleryContent: some View {
        switch entry {
        case .file(let file):
            NoteGalleryCard(
                file: file,
                dateBasis: dateBasis,
                galleryImage: galleryImage,
                isSelecting: isSelecting,
                isSelected: isSelected
            )
        case .memo(let memo):
            HomeMemoCard(
                memo: memo,
                isSelecting: isSelecting,
                isSelected: isSelected
            )
        }
    }
}

struct HomeTimelineListEntryButton: View {
    @EnvironmentObject private var appModel: AppModel
    var entry: HomeTimelineEntry
    var dateBasis: NoteDateBasis = .modified
    var isSelecting: Bool
    var isSelected: Bool
    var toggleSelection: () -> Void

    var body: some View {
        let baseButton = Button {
            if isSelecting {
                toggleSelection()
            } else {
                openEntry()
            }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(
                            isSelected ? MudsnoteColors.primary : MudsnoteColors.meta
                        )
                }
                listContent
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.mudsnotePlain)
        .accessibilityIdentifier(
            isSelecting ? "selectable-home-note-\(entry.id)" : "home-list-note-\(entry.id)"
        )

        if isSelecting {
            baseButton
        } else {
            switch entry {
            case .file(let file):
                baseButton.modifier(NoteLifecycleActions(file: file))
            case .memo(let memo):
                baseButton.modifier(HomeMemoLifecycleActions(memo: memo))
            }
        }
    }

    @ViewBuilder
    private var listContent: some View {
        switch entry {
        case .file(let file):
            HomeCompactFileListRow(file: file, dateBasis: dateBasis)
        case .memo(let memo):
            HomeCompactMemoListRow(memo: memo)
        }
    }

    private func openEntry() {
        switch entry {
        case .file(let file): appModel.openFile(file)
        case .memo(let memo): appModel.selectedMemo = memo
        }
    }
}

struct HomeMemoLifecycleActions: ViewModifier {
    @EnvironmentObject private var appModel: AppModel
    @State private var isTagPickerPresented = false
    var memo: MemoBlock

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button {
                    UIPasteboard.general.string = memo.body
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                Button {
                    appModel.pinMemo(memo)
                } label: {
                    Label("Pin", systemImage: "pin")
                }
                Button {
                    isTagPickerPresented = true
                } label: {
                    Label("Tag", systemImage: "number")
                }
                Button(role: .destructive) {
                    appModel.deleteMemo(memo)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            .sheet(isPresented: $isTagPickerPresented) {
                NoteTagPickerView(
                    noteText: memo.body,
                    existingTags: memo.tags,
                    addTag: { tag in
                        await appModel.addTag(tag, to: memo)
                    }
                )
                .environmentObject(appModel)
            }
    }
}

struct HomeMemoCardButton: View {
    @EnvironmentObject private var appModel: AppModel
    var memo: MemoBlock

    var body: some View {
        Button {
            appModel.selectedMemo = memo
        } label: {
            HomeMemoCard(memo: memo)
        }
        .buttonStyle(.mudsnotePlain)
        .accessibilityIdentifier("home-memo-card-\(memo.id)")
        .modifier(HomeMemoLifecycleActions(memo: memo))
    }
}

enum NoteCardDisplayText {
    static func deduplicatedPreview(title: String, preview: String) -> String {
        let trimmedPreview = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPreview.isEmpty else { return "" }
        let normalizedTitle = normalizeForComparison(title)
        guard !normalizedTitle.isEmpty else { return trimmedPreview }

        var lines = trimmedPreview
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        if let first = lines.first,
           normalizeForComparison(first) == normalizedTitle {
            lines.removeFirst()
            while let head = lines.first,
                  head.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.removeFirst()
            }
            return lines.joined(separator: "\n")
        }
        return trimmedPreview
    }

    private static func normalizeForComparison(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: .current
            )
    }
}

struct HomeCompactFileListRow: View {
    var file: RecentMarkdownFile
    var dateBasis: NoteDateBasis = .modified

    private var displayedDate: Date { dateBasis.date(for: file) }

    private var dateText: String {
        if Calendar.autoupdatingCurrent.isDateInToday(displayedDate) {
            return displayedDate.formatted(date: .omitted, time: .shortened)
        }
        return displayedDate.formatted(date: .abbreviated, time: .omitted)
    }

    private var folderName: String? {
        let parent = (file.relativePath as NSString).deletingLastPathComponent
        return parent.isEmpty ? nil : (parent as NSString).lastPathComponent
    }

    private var snippet: String {
        NoteCardDisplayText
            .deduplicatedPreview(title: file.title, preview: file.preview)
            .replacingOccurrences(of: "\n", with: " ")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(file.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(MudsnoteColors.text)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if file.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(NotesCloneColors.folderYellow)
                            .accessibilityLabel("Pinned")
                            .accessibilityIdentifier("pin-indicator-\(file.id)")
                    }
                    if file.hasAttachments {
                        Image(systemName: "paperclip")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(MudsnoteColors.meta)
                    }
                }

                HStack(spacing: 6) {
                    Text(dateText)
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(MudsnoteColors.meta)
                        .fixedSize()

                    if !snippet.isEmpty {
                        Text(snippet)
                            .font(.footnote)
                            .foregroundStyle(MudsnoteColors.muted)
                            .lineLimit(1)
                    } else if let folderName {
                        HStack(spacing: 3) {
                            Image(systemName: "folder")
                                .font(.caption2)
                            Text(folderName)
                                .lineLimit(1)
                        }
                        .font(.caption)
                        .foregroundStyle(MudsnoteColors.meta)
                    }

                    Spacer(minLength: 0)

                    if !snippet.isEmpty, let folderName {
                        Text(folderName)
                            .font(.caption2)
                            .foregroundStyle(MudsnoteColors.meta)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
        }
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Open Markdown file")
    }
}

struct HomeCompactMemoListRow: View {
    var memo: MemoBlock

    private var lines: [String] {
        memo.body
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var title: String {
        lines.first?.trimmingCharacters(in: CharacterSet(charactersIn: "#>*+- "))
            ?? String(localized: "Untitled memo")
    }

    private var snippet: String {
        lines.dropFirst().joined(separator: " ")
    }

    private var timeText: String {
        memo.dateText.split(separator: " ").last.map(String.init) ?? memo.dateText
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(MudsnoteColors.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if memo.hasAttachments {
                    Image(systemName: "paperclip")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(MudsnoteColors.meta)
                }
            }

            HStack(spacing: 6) {
                Text(timeText)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(MudsnoteColors.meta)
                    .fixedSize()

                if !snippet.isEmpty {
                    Text(snippet)
                        .font(.footnote)
                        .foregroundStyle(MudsnoteColors.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Text("Inbox")
                    .font(.caption2)
                    .foregroundStyle(MudsnoteColors.meta)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct NoteCardTagsStrip: View {
    var tags: [String]
    var maxVisibleCount = 5

    private var visibleTags: [String] {
        Array(tags.prefix(maxVisibleCount))
    }

    private var overflowCount: Int {
        max(0, tags.count - maxVisibleCount)
    }

    var body: some View {
        FlowLayout(spacing: 6, rowSpacing: 6) {
            ForEach(visibleTags, id: \.self) { tag in
                Text(tag.hasPrefix("#") ? tag : "#\(tag)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(MudsnoteColors.muted)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(MudsnoteColors.tagBackground, in: Capsule())
            }
            if overflowCount > 0 {
                Text("+\(overflowCount)")
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(MudsnoteColors.meta)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(MudsnoteColors.tagBackground, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HomeMemoCard: View {
    var memo: MemoBlock
    var isSelecting = false
    var isSelected = false

    private var contentLines: [String] {
        memo.body
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var title: String {
        contentLines.first?
            .trimmingCharacters(in: CharacterSet(charactersIn: "#>*+- "))
            ?? String(localized: "Untitled memo")
    }

    private var preview: String { contentLines.dropFirst().joined(separator: "\n") }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(memo.dateText)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(MudsnoteColors.meta)
                    .lineLimit(1)

                Text("·")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(MudsnoteColors.meta.opacity(0.6))

                HStack(spacing: 3.5) {
                    Image(systemName: "tray")
                        .font(.caption2.weight(.medium))
                    Text("Inbox")
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(MudsnoteColors.meta)

                Spacer(minLength: 8)

                if memo.hasUncheckedChecklist {
                    Image(systemName: "checklist")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(MudsnoteColors.meta)
                }
                if memo.hasAttachments {
                    Image(systemName: "paperclip")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(MudsnoteColors.meta)
                }
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? MudsnoteColors.primary : MudsnoteColors.meta)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(preview.isEmpty ? .subheadline : .callout.weight(.semibold))
                    .foregroundStyle(MudsnoteColors.text)
                    .lineSpacing(preview.isEmpty ? 3 : 1.5)
                    .lineLimit(preview.isEmpty ? 6 : 2)
                    .multilineTextAlignment(.leading)

                if !preview.isEmpty {
                    Text(preview)
                        .font(.subheadline)
                        .foregroundStyle(MudsnoteColors.muted)
                        .lineSpacing(3)
                        .lineLimit(5)
                        .multilineTextAlignment(.leading)
                }
            }

            if !memo.tags.isEmpty {
                NoteCardTagsStrip(tags: memo.tags)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            MudsnoteColors.noteCard,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    isSelected ? MudsnoteColors.primary : MudsnoteColors.line,
                    lineWidth: isSelected ? 1.5 : 1
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct HomeMemoListRow: View {
    var memo: MemoBlock

    private var lines: [String] {
        memo.body
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        NotesListRowContent(
            title: lines.first?.trimmingCharacters(in: CharacterSet(charactersIn: "#>*+- "))
                ?? String(localized: "Untitled memo"),
            dateText: memo.dateText.split(separator: " ").last.map(String.init) ?? memo.dateText,
            preview: lines.dropFirst().joined(separator: "\n"),
            folderName: String(localized: "Inbox"),
            hasAttachments: memo.hasAttachments,
            hasUncheckedChecklist: memo.hasUncheckedChecklist
        )
    }
}

struct HomeSelectedNotesActionBar: View {
    var count: Int
    var delete: () -> Void

    var body: some View {
        HStack {
            Text(
                String(
                    format: String(localized: "notes.selected.format"),
                    locale: .current,
                    count
                )
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(MudsnoteColors.muted)
            Spacer(minLength: 0)
            Button(role: .destructive, action: delete) {
                Image(systemName: "trash").frame(width: 44, height: 44)
            }
            .disabled(count == 0)
            .accessibilityLabel("Delete Selected Notes")
            .accessibilityIdentifier("delete-selected-home-notes")
        }
        .padding(.horizontal, 18)
        .frame(height: 58)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(MudsnoteColors.line).frame(height: 1)
        }
    }
}

struct NoteGalleryFileButton: View {
    @EnvironmentObject private var appModel: AppModel
    var file: RecentMarkdownFile
    var dateBasis: NoteDateBasis

    var body: some View {
        Button {
            appModel.openFile(file)
        } label: {
            NoteGalleryCard(
                file: file,
                dateBasis: dateBasis,
                galleryImage: file.galleryImagePath.flatMap { appModel.imageAttachmentsByPath[$0] }
            )
        }
        .buttonStyle(.mudsnotePlain)
        .accessibilityIdentifier("markdown-file-row-\(file.id)")
        .modifier(NoteLifecycleActions(file: file))
    }
}

struct SelectableNoteGalleryCard: View {
    var file: RecentMarkdownFile
    var dateBasis: NoteDateBasis
    var galleryImage: LibraryAttachment? = nil
    var isSelected: Bool
    var toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            NoteGalleryCard(
                file: file,
                dateBasis: dateBasis,
                galleryImage: galleryImage,
                isSelecting: true,
                isSelected: isSelected
            )
        }
        .buttonStyle(.mudsnotePlain)
        .accessibilityIdentifier("selectable-note-row-\(file.id)")
    }
}

struct NoteGalleryCard: View {
    var file: RecentMarkdownFile
    var dateBasis: NoteDateBasis
    var galleryImage: LibraryAttachment? = nil
    var isSelecting = false
    var isSelected = false

    private var displayedDate: Date { dateBasis.date(for: file) }

    private var dateText: String {
        let calendar = Calendar.autoupdatingCurrent
        if calendar.isDateInToday(displayedDate) {
            return displayedDate.formatted(date: .omitted, time: .shortened)
        }
        if calendar.component(.year, from: displayedDate) == calendar.component(.year, from: Date()) {
            return displayedDate.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        }
        return displayedDate.formatted(.dateTime.year().month(.abbreviated).day())
    }

    private var folderName: String? {
        let parent = (file.relativePath as NSString).deletingLastPathComponent
        return parent.isEmpty ? nil : (parent as NSString).lastPathComponent
    }

    private var displayedPreview: String {
        NoteCardDisplayText.deduplicatedPreview(title: file.title, preview: file.preview)
    }

    private var hasTextOrChecklistPreview: Bool {
        !file.galleryChecklistItems.isEmpty || !displayedPreview.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(dateText)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(MudsnoteColors.meta)
                    .lineLimit(1)

                if let folderName {
                    Text("·")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(MudsnoteColors.meta.opacity(0.6))

                    HStack(spacing: 3.5) {
                        Image(systemName: "folder")
                            .font(.caption2.weight(.medium))
                        Text(folderName)
                            .lineLimit(1)
                            .accessibilityIdentifier("gallery-folder-\(file.id)")
                    }
                    .font(.caption)
                    .foregroundStyle(MudsnoteColors.meta)
                }

                Spacer(minLength: 8)

                if file.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(NotesCloneColors.folderYellow)
                        .accessibilityLabel("Pinned")
                        .accessibilityIdentifier("pin-indicator-\(file.id)")
                }

                if file.hasAttachments, galleryImage == nil {
                    Image(systemName: "paperclip")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(MudsnoteColors.meta)
                }

                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? MudsnoteColors.primary : MudsnoteColors.meta)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(file.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(MudsnoteColors.text)
                    .lineSpacing(1.5)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                galleryPreview
            }

            if !file.tags.isEmpty {
                NoteCardTagsStrip(tags: file.tags)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            MudsnoteColors.noteCard,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    isSelected ? MudsnoteColors.primary : MudsnoteColors.line,
                    lineWidth: isSelected ? 1.5 : 1
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Open Markdown file")
    }

    @ViewBuilder
    private var galleryPreview: some View {
        if !file.galleryChecklistItems.isEmpty {
            galleryChecklist(maximumItems: galleryImage == nil ? 4 : 3)
        } else if !displayedPreview.isEmpty {
            Text(displayedPreview)
                .font(.subheadline)
                .foregroundStyle(MudsnoteColors.muted)
                .lineSpacing(3)
                .lineLimit(galleryImage == nil ? 5 : 3)
                .multilineTextAlignment(.leading)
        }

        if let galleryImage {
            AttachmentImageThumbnail(attachment: galleryImage)
                .frame(maxWidth: .infinity)
                .frame(height: hasTextOrChecklistPreview ? 148 : 176)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(MudsnoteColors.line, lineWidth: 1)
                }
                .padding(.top, hasTextOrChecklistPreview ? 4 : 2)
        }
    }

    private func galleryChecklist(maximumItems: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(file.galleryChecklistItems.prefix(maximumItems).enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            item.isChecked ? NotesCloneColors.folderYellow : MudsnoteColors.meta
                        )
                    Text(item.text)
                        .font(.subheadline)
                        .foregroundStyle(item.isChecked ? MudsnoteColors.meta : MudsnoteColors.muted)
                        .strikethrough(item.isChecked)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        }
    }
}
