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

struct HomeActiveTagFilterBar: View {
    var tags: [String]
    var removeTag: (String) -> Void
    var clearAll: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tags, id: \.self) { tag in
                    Button {
                        removeTag(tag)
                    } label: {
                        HStack(spacing: 5) {
                            Text(tag.hasPrefix("#") ? tag : "#\(tag)")
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MudsnoteColors.primaryForeground)
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(MudsnoteColors.primary, in: Capsule())
                    }
                    .buttonStyle(.mudsnotePlain)
                    .accessibilityLabel("Remove \(tag) filter")
                    .accessibilityIdentifier("active-home-tag-\(tag)")
                }

                if tags.count > 1 {
                    Button("Clear", action: clearAll)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MudsnoteColors.muted)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(MudsnoteColors.noteCard, in: Capsule())
                        .overlay {
                            Capsule().stroke(MudsnoteColors.line, lineWidth: 1)
                        }
                        .buttonStyle(.mudsnotePlain)
                        .accessibilityIdentifier("clear-home-tag-filters")
                }
            }
        }
        .accessibilityIdentifier("home-active-tag-bar")
    }
}

struct HomeDailyReviewCard: View {
    var pick: DailyReviewSelector.Pick
    var open: () -> Void
    var shuffle: () -> Void
    var dismiss: () -> Void

    private var ageLabel: String {
        if pick.isOnThisDay {
            return String(localized: "On This Day")
        }
        return String(
            format: String(localized: "review.days_ago.format"),
            locale: .current,
            pick.daysAgo
        )
    }

    private var preview: String {
        NoteCardDisplayText.deduplicatedPreview(
            title: pick.file.title,
            preview: pick.file.preview
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(MudsnoteColors.meta)
                Text("Daily Review")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(MudsnoteColors.muted)
                Text("·")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(MudsnoteColors.meta.opacity(0.6))
                Text(ageLabel)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(MudsnoteColors.meta)

                Spacer(minLength: 8)

                Button(action: shuffle) {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MudsnoteColors.meta)
                        .frame(minWidth: MudsnoteSpacing.tapTargetMin, minHeight: MudsnoteSpacing.tapTargetMin)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.mudsnotePlain)
                .accessibilityLabel("Another note")
                .accessibilityIdentifier("daily-review-shuffle")

                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MudsnoteColors.meta)
                        .frame(minWidth: MudsnoteSpacing.tapTargetMin, minHeight: MudsnoteSpacing.tapTargetMin)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.mudsnotePlain)
                .accessibilityLabel("Hide Daily Review")
                .accessibilityIdentifier("daily-review-dismiss")
            }

            Button(action: open) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(pick.file.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(MudsnoteColors.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !preview.isEmpty {
                        Text(preview)
                            .font(.subheadline)
                            .foregroundStyle(MudsnoteColors.muted)
                            .lineSpacing(2.5)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }

                    if !pick.file.tags.isEmpty {
                        NoteCardTagsStrip(tags: pick.file.tags, maxVisibleCount: 3)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.mudsnotePlain)
            .accessibilityIdentifier("daily-review-open")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            MudsnoteColors.noteCard,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(MudsnoteColors.line, lineWidth: 1)
        }
        .accessibilityIdentifier("daily-review-card")
    }
}

struct HomeTimelineCardSection: View {
    @EnvironmentObject private var appModel: AppModel
    var section: HomeTimelineSection
    var dateBasis: NoteDateBasis = .modified
    var isSelecting: Bool
    var selectedIDs: Set<String>
    var activeTagKeys: Set<String> = []
    var toggleSelection: (HomeTimelineEntry) -> Void
    var onTagTap: ((String) -> Void)? = nil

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
                        activeTagKeys: activeTagKeys,
                        toggleSelection: { toggleSelection(entry) },
                        onTagTap: onTagTap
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
    var activeTagKeys: Set<String> = []
    var toggleSelection: () -> Void
    var onTagTap: ((String) -> Void)? = nil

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
                NoteGalleryFileButton(
                    file: file,
                    dateBasis: dateBasis,
                    galleryImage: galleryImage,
                    activeTagKeys: activeTagKeys,
                    onTagTap: onTagTap
                )
            case .memo(let memo):
                HomeMemoCardButton(
                    memo: memo,
                    activeTagKeys: activeTagKeys,
                    onTagTap: onTagTap
                )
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

struct HomeMemoActionMenuItems: View {
    @EnvironmentObject private var appModel: AppModel
    var memo: MemoBlock
    var onTag: () -> Void

    var body: some View {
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
        Button(action: onTag) {
            Label("Tag", systemImage: "number")
        }
        Button {
            Task { _ = await appModel.convertMemoToMarkdownFile(memo) }
        } label: {
            Label("Convert to Note", systemImage: "doc.badge.plus")
        }
        Button(role: .destructive) {
            appModel.deleteMemo(memo)
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}

struct HomeMemoMoreMenu: View {
    @EnvironmentObject private var appModel: AppModel
    @State private var isTagPickerPresented = false
    var memo: MemoBlock

    var body: some View {
        Menu {
            HomeMemoActionMenuItems(
                memo: memo,
                onTag: { isTagPickerPresented = true }
            )
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(MudsnoteColors.meta)
                .frame(width: 44, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.mudsnotePlain)
        .accessibilityLabel("Note Actions")
        .accessibilityIdentifier("card-more-memo-\(memo.id)")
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

struct HomeMemoLifecycleActions: ViewModifier {
    @EnvironmentObject private var appModel: AppModel
    @State private var isTagPickerPresented = false
    var memo: MemoBlock

    func body(content: Content) -> some View {
        content
            .contextMenu {
                HomeMemoActionMenuItems(
                    memo: memo,
                    onTag: { isTagPickerPresented = true }
                )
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
    var activeTagKeys: Set<String> = []
    var onTagTap: ((String) -> Void)? = nil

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
        VStack(alignment: .leading, spacing: 0) {
            Button {
                appModel.selectedMemo = memo
            } label: {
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
                    }
                    .padding(.trailing, 28)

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
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, memo.tags.isEmpty ? 14 : 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.mudsnotePlain)
            .accessibilityIdentifier("home-memo-card-\(memo.id)")
            .modifier(HomeMemoLifecycleActions(memo: memo))

            if !memo.tags.isEmpty {
                NoteCardTagsStrip(
                    tags: memo.tags,
                    activeTagKeys: activeTagKeys,
                    onTagTap: onTagTap
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            MudsnoteColors.noteCard,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(MudsnoteColors.line, lineWidth: 1)
        }
        .overlay(alignment: .topTrailing) {
            HomeMemoMoreMenu(memo: memo)
                .padding(.top, 2)
                .padding(.trailing, 2)
        }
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
    var activeTagKeys: Set<String> = []
    var onTagTap: ((String) -> Void)? = nil

    private var visibleTags: [String] {
        Array(tags.prefix(maxVisibleCount))
    }

    private var overflowCount: Int {
        max(0, tags.count - maxVisibleCount)
    }

    var body: some View {
        FlowLayout(spacing: 6, rowSpacing: 6) {
            ForEach(visibleTags, id: \.self) { tag in
                let displayTag = tag.hasPrefix("#") ? tag : "#\(tag)"
                let isActive = activeTagKeys.contains(MarkdownTagSyntax.key(tag))
                if let onTagTap {
                    Button {
                        onTagTap(tag)
                    } label: {
                        tagLabel(displayTag, isActive: isActive)
                    }
                    .buttonStyle(.mudsnotePlain)
                    .accessibilityLabel(displayTag)
                    .accessibilityAddTraits(isActive ? .isSelected : [])
                    .accessibilityIdentifier("card-tag-\(displayTag)")
                } else {
                    tagLabel(displayTag, isActive: isActive)
                }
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

    private func tagLabel(_ text: String, isActive: Bool) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(isActive ? MudsnoteColors.primaryForeground : MudsnoteColors.muted)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                isActive ? MudsnoteColors.primary : MudsnoteColors.tagBackground,
                in: Capsule()
            )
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

struct HomeSelectedNotesActionBar: View {
    @EnvironmentObject private var appModel: AppModel
    var selectedFiles: [RecentMarkdownFile]
    var selectedMemos: [MemoBlock]
    var destinations: [LibraryFolderNode]
    var delete: () -> Void
    var finish: () -> Void
    @State private var isTagPickerPresented = false

    private var totalCount: Int {
        selectedFiles.count + selectedMemos.count
    }

    private var canMoveFiles: Bool {
        !selectedFiles.isEmpty
            && selectedMemos.isEmpty
            && selectedFiles.allSatisfy(appModel.canReorganize)
    }

    private var canPinFiles: Bool {
        !selectedFiles.isEmpty && selectedMemos.isEmpty
    }

    private var shouldPin: Bool {
        !selectedFiles.allSatisfy(\.isPinned)
    }

    private var canMoveToTopLevel: Bool {
        selectedFiles.contains {
            !(($0.relativePath as NSString).deletingLastPathComponent).isEmpty
        }
    }

    private var availableDestinations: [LibraryFolderNode] {
        destinations.filter { destination in
            selectedFiles.contains {
                ($0.relativePath as NSString).deletingLastPathComponent
                    != destination.relativePath
            }
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            Text(
                String(
                    format: String(localized: "notes.selected.format"),
                    locale: .current,
                    totalCount
                )
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(MudsnoteColors.muted)
            .lineLimit(1)

            Spacer(minLength: 0)

            Menu {
                if canMoveToTopLevel {
                    Button {
                        let files = selectedFiles
                        Task {
                            if await appModel.moveNotes(files, toFolder: nil) {
                                finish()
                            }
                        }
                    } label: {
                        Label("Top Level", systemImage: "tray")
                    }
                }
                ForEach(availableDestinations) { destination in
                    Button(destination.relativePath) {
                        let files = selectedFiles
                        Task {
                            if await appModel.moveNotes(
                                files,
                                toFolder: destination.relativePath
                            ) {
                                finish()
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "folder")
                    .frame(width: 44, height: 44)
            }
            .disabled(
                !canMoveFiles
                    || (!canMoveToTopLevel && availableDestinations.isEmpty)
            )
            .accessibilityLabel("Move Selected Notes")
            .accessibilityIdentifier("move-selected-home-notes")

            Button {
                let files = selectedFiles
                let pin = shouldPin
                Task {
                    if await appModel.setPinned(files, isPinned: pin) {
                        finish()
                    }
                }
            } label: {
                Image(systemName: shouldPin ? "pin" : "pin.slash")
                    .frame(width: 44, height: 44)
            }
            .disabled(!canPinFiles)
            .accessibilityLabel(shouldPin ? "Pin Selected Notes" : "Unpin Selected Notes")
            .accessibilityIdentifier("pin-selected-home-notes")

            Button {
                isTagPickerPresented = true
            } label: {
                Image(systemName: "number")
                    .frame(width: 44, height: 44)
            }
            .disabled(totalCount == 0)
            .accessibilityLabel("Tag Selected Notes")
            .accessibilityIdentifier("tag-selected-home-notes")

            Button(role: .destructive, action: delete) {
                Image(systemName: "trash")
                    .frame(width: 44, height: 44)
            }
            .disabled(totalCount == 0)
            .accessibilityLabel("Delete Selected Notes")
            .accessibilityIdentifier("delete-selected-home-notes")
        }
        .font(.title3)
        .foregroundStyle(MudsnoteColors.text)
        .padding(.horizontal, 18)
        .frame(height: 58)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(MudsnoteColors.line).frame(height: 1)
        }
        .sheet(isPresented: $isTagPickerPresented) {
            NoteTagPickerView(
                noteText: selectedFiles.map(\.title).joined(separator: "\n"),
                existingTags: [],
                addTag: { tag in
                    let succeeded = await appModel.addTag(
                        tag,
                        toFiles: selectedFiles,
                        memos: selectedMemos
                    )
                    if succeeded { finish() }
                    return succeeded
                }
            )
            .environmentObject(appModel)
        }
    }
}

struct NoteGalleryFileButton: View {
    @EnvironmentObject private var appModel: AppModel
    var file: RecentMarkdownFile
    var dateBasis: NoteDateBasis = .modified
    var galleryImage: LibraryAttachment? = nil
    var activeTagKeys: Set<String> = []
    var onTagTap: ((String) -> Void)? = nil

    private var resolvedGalleryImage: LibraryAttachment? {
        galleryImage ?? file.galleryImagePath.flatMap { appModel.imageAttachmentsByPath[$0] }
    }

    private var displayedDate: Date { dateBasis.date(for: file) }

    private var dateText: String {
        NoteGalleryCard.formattedDate(displayedDate)
    }

    private var folderName: String? {
        let parent = (file.relativePath as NSString).deletingLastPathComponent
        return parent.isEmpty ? nil : (parent as NSString).lastPathComponent
    }

    private var displayedPreview: String {
        NoteCardDisplayText.deduplicatedPreview(title: file.title, preview: file.preview)
    }

    private var hasChecklist: Bool {
        !file.galleryChecklistItems.isEmpty
    }

    private var hasBottomSections: Bool {
        hasChecklist || resolvedGalleryImage != nil || !file.tags.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                appModel.openFile(file)
            } label: {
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

                        if file.hasAttachments, resolvedGalleryImage == nil {
                            Image(systemName: "paperclip")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(MudsnoteColors.meta)
                        }
                    }
                    .padding(.trailing, 28)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(file.title)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(MudsnoteColors.text)
                            .lineSpacing(1.5)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if !hasChecklist, !displayedPreview.isEmpty {
                            Text(displayedPreview)
                                .font(.subheadline)
                                .foregroundStyle(MudsnoteColors.muted)
                                .lineSpacing(3)
                                .lineLimit(resolvedGalleryImage == nil ? 5 : 3)
                                .multilineTextAlignment(.leading)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, hasBottomSections ? 8 : 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.mudsnotePlain)
            .accessibilityIdentifier("markdown-file-row-\(file.id)")
            .accessibilityHint("Open Markdown file")
            .modifier(NoteLifecycleActions(file: file))

            if hasChecklist {
                interactiveChecklist(maximumItems: resolvedGalleryImage == nil ? 4 : 3)
                    .padding(.horizontal, 10)
                    .padding(.bottom, (resolvedGalleryImage != nil || !file.tags.isEmpty) ? 8 : 10)
            }

            if let image = resolvedGalleryImage {
                Button {
                    appModel.openFile(file)
                } label: {
                    AttachmentImageThumbnail(attachment: image)
                        .frame(maxWidth: .infinity)
                        .frame(height: (hasChecklist || !displayedPreview.isEmpty) ? 148 : 176)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(MudsnoteColors.line, lineWidth: 1)
                        }
                }
                .buttonStyle(.mudsnotePlain)
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, !file.tags.isEmpty ? 10 : 14)
            }

            if !file.tags.isEmpty {
                NoteCardTagsStrip(
                    tags: file.tags,
                    activeTagKeys: activeTagKeys,
                    onTagTap: onTagTap
                )
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            MudsnoteColors.noteCard,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(MudsnoteColors.line, lineWidth: 1)
        }
        .overlay(alignment: .topTrailing) {
            NoteCardMoreMenu(file: file)
                .padding(.top, 2)
                .padding(.trailing, 2)
        }
    }

    private func interactiveChecklist(maximumItems: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(file.galleryChecklistItems.prefix(maximumItems).enumerated()), id: \.offset) { index, item in
                HStack(alignment: .center, spacing: 2) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        appModel.toggleChecklistItem(at: index, in: file)
                    } label: {
                        Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(
                                item.isChecked ? NotesCloneColors.folderYellow : MudsnoteColors.meta
                            )
                            .frame(minWidth: MudsnoteSpacing.tapTargetMin, minHeight: MudsnoteSpacing.tapTargetMin)
                            .contentShape(Rectangle())
                    }
                    .padding(.leading, -10)
                    .buttonStyle(.mudsnotePlain)
                    .accessibilityLabel(item.isChecked ? "Completed \(item.text)" : "Incomplete \(item.text)")
                    .accessibilityIdentifier("card-checklist-\(file.id)-\(index)")

                    Button {
                        appModel.openFile(file)
                    } label: {
                        Text(item.text)
                            .font(.subheadline)
                            .foregroundStyle(item.isChecked ? MudsnoteColors.meta : MudsnoteColors.muted)
                            .strikethrough(item.isChecked)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.mudsnotePlain)
                }
            }
        }
    }
}

struct NoteGalleryCard: View {
    var file: RecentMarkdownFile
    var dateBasis: NoteDateBasis
    var galleryImage: LibraryAttachment? = nil
    var isSelecting = false
    var isSelected = false

    private var displayedDate: Date { dateBasis.date(for: file) }

    static func formattedDate(_ date: Date) -> String {
        let calendar = Calendar.autoupdatingCurrent
        if calendar.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: Date()) {
            return date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        }
        return date.formatted(.dateTime.year().month(.abbreviated).day())
    }

    private var dateText: String {
        Self.formattedDate(displayedDate)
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
