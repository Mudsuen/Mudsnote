import Foundation
import Testing
@testable import MudsnoteCore

struct OverviewSyncTests {
    @Test func overviewSyncRoundTripOfflineRetryAndConcurrentEdit() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let vault = base.appendingPathComponent("Vault")
        let alias = base.appendingPathComponent("Alias")
        let fm = FileManager.default
        try fm.createDirectory(at: vault, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: alias, withDestinationURL: vault)
        defer { try? fm.removeItem(at: base) }
        var suites = [String]()
        defer { for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) } }
        func store(_ root: URL) throws -> NoteStore {
            let name = UUID().uuidString
            let defaults = try #require(UserDefaults(suiteName: name))
            suites.append(name)
            defaults.setPersistentDomain(["mudsnote.notesDirectory": root.path,
                "mudsnote.overview.syncRoot": root.path, "mudsnote.overview.device": name], forName: name)
            return NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: base.appendingPathComponent(name))
        }
        let a = try store(vault)
        let b = try store(alias)
        var first = NoteOverview()
        _ = first.add(vault.appendingPathComponent("目录/笔记 #1.md"))
        _ = first.add(base.appendingPathComponent("private.md"))
        try a.saveOverview(first)
        let local = NoteOverview()
        var second = try #require(try b.incomingOverview(for: local))
        #expect(second.cards.map(\.url) == [alias.appendingPathComponent("目录/笔记 #1.md")])
        #expect(try b.acceptOverview(second, replacing: local))
        second.title = "新主题"
        try b.saveOverview(second)
        let incoming = try #require(try a.incomingOverview(for: first))
        #expect(incoming.cards == first.cards)
        #expect(incoming.title == second.title)
        first.title = "本机编辑"
        try a.saveOverview(first)
        #expect(try !a.acceptOverview(incoming, replacing: first))
        #expect(try a.loadOverview() == first)

        try fm.removeItem(at: alias)
        second.title = "离线更改"
        #expect(throws: CocoaError.self) { try b.saveOverview(second) }
        #expect(try b.loadOverview() == second)
        try fm.createSymbolicLink(at: alias, withDestinationURL: vault)
        _ = try b.incomingOverview(for: second)
        #expect(try a.incomingOverview(for: first)?.title == second.title)
    }

    @Test func overviewSyncRejectsPathsOutsideVault() throws {
        var payload = NoteOverview()
        _ = payload.add(URL(fileURLWithPath: "/vault/../private.md"))
        #expect(throws: CocoaError.self) {
            try OverviewSnapshot.translate(payload, from: OverviewSnapshot.portableRoot,
                to: FileManager.default.temporaryDirectory, exporting: false)
        }
    }
}
