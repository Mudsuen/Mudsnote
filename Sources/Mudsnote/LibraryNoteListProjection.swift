import Foundation
import MudsnoteCore

enum LibraryNoteListRow {
    case group(title: String)
    case note(NoteSearchResult)

    var note: NoteSearchResult? {
        guard case .note(let note) = self else { return nil }
        return note
    }
}

enum LibraryNoteSortOrder: Int {
    case dateEdited = 0
    case title = 1
    case dateCreated = 2
}

enum LibraryNoteViewMode: Int {
    case list = 0
    case gallery = 1
}

enum LibraryNoteMutationAnimation {
    case insertion
    case deletion
}

struct LibraryNoteListMutationPlan: Equatable {
    let removedRows: IndexSet
    let insertedRows: IndexSet

    init?(
        previousRows: [LibraryNoteListRow],
        currentRows: [LibraryNoteListRow],
        animation: LibraryNoteMutationAnimation
    ) {
        let previousIdentifiers = Self.identifiers(for: previousRows)
        let currentIdentifiers = Self.identifiers(for: currentRows)
        guard Set(previousIdentifiers).count == previousIdentifiers.count,
              Set(currentIdentifiers).count == currentIdentifiers.count else {
            return nil
        }

        let previousSet = Set(previousIdentifiers)
        let currentSet = Set(currentIdentifiers)
        let removedRows = IndexSet(previousIdentifiers.indices.filter {
            !currentSet.contains(previousIdentifiers[$0])
        })
        let insertedRows = IndexSet(currentIdentifiers.indices.filter {
            !previousSet.contains(currentIdentifiers[$0])
        })
        let retainedPrevious = previousIdentifiers.filter(currentSet.contains)
        let retainedCurrent = currentIdentifiers.filter(previousSet.contains)

        guard retainedPrevious == retainedCurrent else { return nil }
        switch animation {
        case .insertion:
            guard removedRows.isEmpty, !insertedRows.isEmpty else { return nil }
        case .deletion:
            guard insertedRows.isEmpty, !removedRows.isEmpty else { return nil }
        }

        self.removedRows = removedRows
        self.insertedRows = insertedRows
    }

    init?(
        previousRows: [LibraryNoteListRow],
        currentRows: [LibraryNoteListRow],
        refreshingNotePaths: Set<String>
    ) {
        guard !refreshingNotePaths.isEmpty else { return nil }
        let previousIdentifiers = Self.identifiers(for: previousRows)
        let currentIdentifiers = Self.identifiers(for: currentRows)
        guard Set(previousIdentifiers).count == previousIdentifiers.count,
              Set(currentIdentifiers).count == currentIdentifiers.count else {
            return nil
        }

        let isRefreshedNote: (RowIdentifier) -> Bool = { identifier in
            guard case .note(let path) = identifier else { return false }
            return refreshingNotePaths.contains(path)
        }
        let previousSet = Set(previousIdentifiers)
        let currentSet = Set(currentIdentifiers)
        let removedRows = IndexSet(previousIdentifiers.indices.filter {
            isRefreshedNote(previousIdentifiers[$0])
                || !currentSet.contains(previousIdentifiers[$0])
        })
        let insertedRows = IndexSet(currentIdentifiers.indices.filter {
            isRefreshedNote(currentIdentifiers[$0])
                || !previousSet.contains(currentIdentifiers[$0])
        })
        let retainedPrevious = previousIdentifiers.enumerated().compactMap {
            removedRows.contains($0.offset) ? nil : $0.element
        }
        let retainedCurrent = currentIdentifiers.enumerated().compactMap {
            insertedRows.contains($0.offset) ? nil : $0.element
        }

        guard retainedPrevious == retainedCurrent,
              !removedRows.isEmpty || !insertedRows.isEmpty else {
            return nil
        }
        self.removedRows = removedRows
        self.insertedRows = insertedRows
    }

    private enum RowIdentifier: Hashable {
        case group(title: String, occurrence: Int)
        case note(path: String)
    }

    private static func identifiers(for rows: [LibraryNoteListRow]) -> [RowIdentifier] {
        var groupOccurrences: [String: Int] = [:]
        return rows.map { row in
            switch row {
            case .group(let title):
                let occurrence = groupOccurrences[title, default: 0]
                groupOccurrences[title] = occurrence + 1
                return .group(title: title, occurrence: occurrence)
            case .note(let note):
                return .note(path: note.url.standardizedFileURL.path)
            }
        }
    }
}

enum LibraryNoteListProjection {
    static func prefix<Notes: Sequence>(
        _ notes: Notes,
        limit: Int,
        where predicate: (Notes.Element) -> Bool
    ) -> [Notes.Element] {
        guard limit > 0 else { return [] }

        var matches: [Notes.Element] = []
        matches.reserveCapacity(min(limit, 256))
        for note in notes where predicate(note) {
            matches.append(note)
            if matches.count == limit {
                break
            }
        }
        return matches
    }

    static func rankedPrefix<Notes: Sequence>(
        _ notes: Notes,
        limit: Int,
        sortOrder: LibraryNoteSortOrder,
        groupsByDate: Bool,
        includesPinnedGroup: Bool,
        pinnedPaths: Set<String>,
        floatingPaths: Set<String> = [],
        now: Date = Date(),
        calendar: Calendar = .current,
        where predicate: (NoteSearchResult) -> Bool
    ) -> [NoteSearchResult] where Notes.Element == NoteSearchResult {
        guard limit > 0 else { return [] }

        let batchLimit = limit > Int.max / 2 ? Int.max : limit * 2
        var candidates: [RankedNote] = []
        candidates.reserveCapacity(min(batchLimit, 256))

        let orderedBefore: (RankedNote, RankedNote) -> Bool = { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }

            if let lhsGroup = lhs.dateGroup,
               let rhsGroup = rhs.dateGroup,
               lhsGroup != rhsGroup {
                if lhs.prepared.note.modifiedAt != rhs.prepared.note.modifiedAt {
                    return lhs.prepared.note.modifiedAt > rhs.prepared.note.modifiedAt
                }
                return lhs.prepared.standardizedPath < rhs.prepared.standardizedPath
            }

            return isOrderedBefore(lhs.prepared, rhs.prepared, by: sortOrder)
        }

        let dateGrouping = groupsByDate && sortOrder == .title
            ? DateGrouping(now: now, calendar: calendar)
            : nil
        for note in notes where predicate(note) {
            let prepared = PreparedNote(note)
            let priority = !includesPinnedGroup ? 0
                : floatingPaths.contains(prepared.standardizedPath) ? 2
                : pinnedPaths.contains(prepared.standardizedPath) ? 1 : 0
            let dateGroup = priority == 0
                ? dateGrouping?.group(for: note.modifiedAt)
                : nil
            candidates.append(RankedNote(
                prepared: prepared,
                priority: priority,
                dateGroup: dateGroup
            ))
            if candidates.count == batchLimit {
                candidates.sort(by: orderedBefore)
                candidates.removeLast(candidates.count - limit)
            }
        }

        candidates.sort(by: orderedBefore)
        if candidates.count > limit {
            candidates.removeLast(candidates.count - limit)
        }
        return candidates.map(\.prepared.note)
    }

    static func upsertByModifiedDate(
        _ note: NoteSearchResult,
        into snapshot: inout [NoteSearchResult],
        replacingPaths: Set<String>,
        limit: Int
    ) {
        guard limit > 0 else {
            snapshot.removeAll(keepingCapacity: true)
            return
        }

        snapshot.removeAll { existing in
            replacingPaths.contains(existing.url.path)
        }

        var lowerBound = 0
        var upperBound = snapshot.count
        while lowerBound < upperBound {
            let middle = lowerBound + (upperBound - lowerBound) / 2
            if snapshot[middle].modifiedAt > note.modifiedAt {
                lowerBound = middle + 1
            } else {
                upperBound = middle
            }
        }
        snapshot.insert(note, at: lowerBound)

        if snapshot.count > limit {
            snapshot.removeLast(snapshot.count - limit)
        }
    }

    static func rows(
        for notes: [NoteSearchResult],
        sortOrder: LibraryNoteSortOrder,
        groupsByDate: Bool,
        includesPinnedGroup: Bool,
        pinnedPaths: Set<String>,
        floatingPaths: Set<String> = [],
        now: Date = Date(),
        preservesInputOrder: Bool = false,
        calendar: Calendar = .current
    ) -> [LibraryNoteListRow] {
        let preparedNotes = notes.map(PreparedNote.init)
        let usesDateBucketedTitleSort = !preservesInputOrder && groupsByDate && sortOrder == .title
        let orderedNotes = (preservesInputOrder || usesDateBucketedTitleSort)
            ? preparedNotes
            : sorted(preparedNotes, by: sortOrder)
        let canShowPinnedGroup = !preservesInputOrder && includesPinnedGroup

        var floatingNotes: [PreparedNote] = []
        var pinnedNotes: [PreparedNote] = []
        var unpinnedNotes: [PreparedNote] = []
        pinnedNotes.reserveCapacity(min(orderedNotes.count, pinnedPaths.count))
        unpinnedNotes.reserveCapacity(orderedNotes.count)
        for note in orderedNotes {
            if canShowPinnedGroup, floatingPaths.contains(note.standardizedPath) {
                floatingNotes.append(note)
            } else if canShowPinnedGroup, pinnedPaths.contains(note.standardizedPath) {
                pinnedNotes.append(note)
            } else {
                unpinnedNotes.append(note)
            }
        }
        if usesDateBucketedTitleSort {
            if floatingNotes.count > 1 { floatingNotes = sorted(floatingNotes, by: .title) }
            if pinnedNotes.count > 1 { pinnedNotes = sorted(pinnedNotes, by: .title) }
        }

        var rows: [LibraryNoteListRow] = []
        rows.reserveCapacity(notes.count + 6)
        if !floatingNotes.isEmpty {
            rows.append(.group(title: LibraryCopy.floating))
            rows.append(contentsOf: floatingNotes.map { .note($0.note) })
        }
        if !pinnedNotes.isEmpty {
            rows.append(.group(title: LibraryCopy.pinned))
            rows.append(contentsOf: pinnedNotes.map { .note($0.note) })
        }

        guard groupsByDate else {
            rows.append(contentsOf: unpinnedNotes.map { .note($0.note) })
            return rows
        }

        var groupOrder: [String] = []
        var groupedNotes: [String: [PreparedNote]] = [:]
        var groupNewestDate: [String: Date] = [:]
        let dateGrouping = DateGrouping(now: now, calendar: calendar)
        for note in unpinnedNotes {
            let groupDate = sortOrder == .dateCreated ? note.note.createdAt : note.note.modifiedAt
            let group = dateGrouping.title(for: groupDate)
            if groupedNotes[group] == nil {
                groupOrder.append(group)
                groupNewestDate[group] = note.note.modifiedAt
            } else if let existing = groupNewestDate[group], note.note.modifiedAt > existing {
                groupNewestDate[group] = note.note.modifiedAt
            }
            groupedNotes[group, default: []].append(note)
        }
        if usesDateBucketedTitleSort, groupOrder.count > 1 {
            groupOrder.sort {
                (groupNewestDate[$0] ?? .distantPast) > (groupNewestDate[$1] ?? .distantPast)
            }
        }

        for group in groupOrder {
            rows.append(.group(title: group))
            var notesInGroup = groupedNotes[group] ?? []
            if usesDateBucketedTitleSort, notesInGroup.count > 1 {
                notesInGroup = sorted(notesInGroup, by: sortOrder)
            }
            rows.append(contentsOf: notesInGroup.map { .note($0.note) })
        }
        return rows
    }

    private struct PreparedNote {
        let note: NoteSearchResult
        let standardizedPath: String

        init(_ note: NoteSearchResult) {
            self.note = note
            standardizedPath = LibrarySmartClassifier.fastPath(note.url)
        }
    }

    private struct RankedNote {
        let prepared: PreparedNote
        let priority: Int
        let dateGroup: DateGroup?
    }

    private enum DateGroup: Equatable {
        case today
        case yesterday
        case previousSevenDays
        case previousThirtyDays
        case year(Int)
    }

    private struct DateGrouping {
        let startOfTomorrow: Date
        let startOfToday: Date
        let startOfYesterday: Date
        let startOfPreviousSevenDays: Date
        let startOfPreviousThirtyDays: Date
        let calendar: Calendar

        init(now: Date, calendar: Calendar) {
            let startOfToday = calendar.startOfDay(for: now)
            self.startOfToday = startOfToday
            self.startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday
            self.startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday
            self.startOfPreviousSevenDays = calendar.date(byAdding: .day, value: -7, to: startOfToday) ?? startOfToday
            self.startOfPreviousThirtyDays = calendar.date(byAdding: .day, value: -30, to: startOfToday) ?? startOfToday
            self.calendar = calendar
        }

        func group(for date: Date) -> DateGroup {
            if date >= startOfToday, date < startOfTomorrow {
                return .today
            }
            if date >= startOfYesterday, date < startOfToday {
                return .yesterday
            }
            if date >= startOfPreviousSevenDays, date < startOfYesterday {
                return .previousSevenDays
            }
            if date >= startOfPreviousThirtyDays, date < startOfPreviousSevenDays {
                return .previousThirtyDays
            }
            return .year(calendar.component(.year, from: date))
        }

        func title(for date: Date) -> String {
            switch group(for: date) {
            case .today: LibraryCopy.today
            case .yesterday: LibraryCopy.yesterday
            case .previousSevenDays: LibraryCopy.previousSevenDays
            case .previousThirtyDays: LibraryCopy.previousThirtyDays
            case .year(let year): String(year)
            }
        }
    }

    private static func sorted(
        _ notes: [PreparedNote],
        by sortOrder: LibraryNoteSortOrder
    ) -> [PreparedNote] {
        notes.sorted { isOrderedBefore($0, $1, by: sortOrder) }
    }

    private static func isOrderedBefore(
        _ lhs: PreparedNote,
        _ rhs: PreparedNote,
        by sortOrder: LibraryNoteSortOrder
    ) -> Bool {
        switch sortOrder {
        case .dateEdited:
            if lhs.note.modifiedAt != rhs.note.modifiedAt {
                return lhs.note.modifiedAt > rhs.note.modifiedAt
            }
        case .dateCreated:
            if lhs.note.createdAt != rhs.note.createdAt {
                return lhs.note.createdAt > rhs.note.createdAt
            }
        case .title:
            let titleComparison = lhs.note.title.localizedCaseInsensitiveCompare(rhs.note.title)
            if titleComparison != .orderedSame {
                return titleComparison == .orderedAscending
            }
            if lhs.note.modifiedAt != rhs.note.modifiedAt {
                return lhs.note.modifiedAt > rhs.note.modifiedAt
            }
        }
        return lhs.standardizedPath < rhs.standardizedPath
    }

}
