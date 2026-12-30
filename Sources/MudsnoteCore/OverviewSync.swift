import Foundation

// Each enrolled Mac owns one snapshot. iCloud never has to reconcile two writers
// to the same file. Order concurrent edits by revision, then by device UUID.
struct OverviewSnapshot: Codable, Sendable {
    let revision: Int64
    let device: UUID
    var overview: NoteOverview

    func precedes(_ other: Self) -> Bool {
        (revision, device.uuidString) < (other.revision, other.device.uuidString)
    }

    static let portableRoot = URL(fileURLWithPath: "/vault", isDirectory: true)

    static func translate(_ source: NoteOverview, from: URL, to: URL, exporting: Bool) throws -> NoteOverview {
        var result = source
        let prefix = from.standardizedFileURL.path + "/"
        result.cards = try source.cards.compactMap { card in
            guard card.url.isFileURL, card.url.standardizedFileURL.path.hasPrefix(prefix) else {
                if exporting { return nil }
                throw CocoaError(.fileReadCorruptFile)
            }
            var translated = card
            translated.url = to.appendingPathComponent(String(card.url.standardizedFileURL.path.dropFirst(prefix.count)), isDirectory: false)
            return translated
        }
        let ids = Set(result.cards.map(\.id))
        guard ids.count == result.cards.count, Set(result.areas.map(\.id)).count == result.areas.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        result.connections.removeAll { !ids.contains($0.from) || !ids.contains($0.to) }
        return result
    }
}

extension NoteStore {
    // Explicit, device-local enrollment keeps unrelated libraries out of the shared vault.
    private var overviewEndpoint: (root: URL, device: UUID)? {
        guard let path = defaults.string(forKey: "mudsnote.overview.syncRoot"),
              let device = defaults.string(forKey: "mudsnote.overview.device").flatMap(UUID.init(uuidString:)),
              let root = preferredDirectories.first(where: { $0.path == path }) else { return nil }
        return (root, device)
    }

    public var overviewSyncEnabled: Bool { overviewEndpoint != nil }

    private func checkpoint(_ device: UUID) -> URL {
        appSupportDirectory.appendingPathComponent("Overview-sync-\(device).json")
    }

    private func sharedDirectory(_ root: URL) -> URL {
        root.appendingPathComponent(".mudsnote/overview-v1", isDirectory: true)
    }

    private func publish(_ snapshot: OverviewSnapshot, root: URL) throws {
        let directory = sharedDirectory(root)
        guard fileManager.fileExists(atPath: root.path) else { throw CocoaError(.fileNoSuchFile) }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("\(snapshot.device).json")
        try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
    }

    // Called under overviewPersistenceLock. Keep the local checkpoint even offline.
    func stageOverview(_ overview: NoteOverview) throws {
        guard let (root, device) = overviewEndpoint else { return }
        let url = checkpoint(device)
        let last = try readSnapshot(url)
        let portable = try OverviewSnapshot.translate(overview, from: root, to: OverviewSnapshot.portableRoot, exporting: true)
        guard last?.overview != portable else { return }
        let revision = max((last?.revision ?? 0) + 1, Int64(Date().timeIntervalSince1970 * 1_000_000))
        let snapshot = OverviewSnapshot(revision: revision, device: device, overview: portable)
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
        try publish(snapshot, root: root)
    }

    private func readSnapshot(_ url: URL) throws -> OverviewSnapshot? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let value = try JSONDecoder().decode(OverviewSnapshot.self, from: Data(contentsOf: url))
        guard value.revision > 0, value.revision < Int64.max else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    // Poll off the main thread. Never import over an uncommitted local change.
    public func incomingOverview(for local: NoteOverview) throws -> NoteOverview? {
        guard let (root, device) = overviewEndpoint else { return nil }
        overviewPersistenceLock.lock()
        defer { overviewPersistenceLock.unlock() }
        let last = try readSnapshot(checkpoint(device))
        let directory = sharedDirectory(root)
        if let last {
            let portable = try OverviewSnapshot.translate(local, from: root, to: OverviewSnapshot.portableRoot, exporting: true)
            guard portable == last.overview else { return nil }
            if last.device == device {
                let file = directory.appendingPathComponent("\(device).json")
                if (try readSnapshot(file)?.revision ?? 0) < last.revision { try publish(last, root: root) }
            }
        }
        guard fileManager.fileExists(atPath: directory.path) else { return nil }
        var newest = last
        for file in try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            guard file.pathExtension == "json", let writer = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                  let snapshot = try readSnapshot(file), snapshot.device == writer,
                  newest?.precedes(snapshot) ?? true else { continue }
            newest = snapshot
        }
        guard let newest, newest.revision != last?.revision || newest.device != last?.device else { return nil }
        var next = try OverviewSnapshot.translate(newest.overview, from: OverviewSnapshot.portableRoot, to: root, exporting: false)
        let privateCards = local.cards.filter { !$0.url.standardizedFileURL.path.hasPrefix(root.path + "/") }
        let privateIDs = Set(privateCards.map(\.id))
        guard privateIDs.isDisjoint(with: next.cards.map(\.id)) else { throw CocoaError(.fileReadCorruptFile) }
        next.cards += privateCards
        let ids = Set(next.cards.map(\.id))
        next.connections += local.connections.filter {
            (privateIDs.contains($0.from) || privateIDs.contains($0.to)) && ids.contains($0.from) && ids.contains($0.to)
        }
        pendingOverviewImport = (local, next, newest)
        return next
    }

    public func acceptOverview(_ next: NoteOverview, replacing local: NoteOverview) throws -> Bool {
        guard let (_, device) = overviewEndpoint else { return false }
        overviewPersistenceLock.lock()
        defer { overviewPersistenceLock.unlock() }
        guard let pending = pendingOverviewImport, pending.local == local, pending.next == next else { return false }
        try fileManager.createDirectory(at: appSupportDirectory, withIntermediateDirectories: true)
        let backup = appSupportDirectory.appendingPathComponent("Overview-before-sync.json")
        try JSONEncoder().encode(local).write(to: backup, options: .atomic)
        try persistOverview(next)
        try JSONEncoder().encode(pending.snapshot).write(to: checkpoint(device), options: .atomic)
        pendingOverviewImport = nil
        return true
    }
}
