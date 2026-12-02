import AppKit
import Foundation
import Testing
@testable import Mudsnote
@testable import MudsnoteCore

extension MarkdownRichEditorTests {
    @Test func overviewRecoveryRetainsNewMetadataWithoutReplacingLegacyOrMalformedState() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-recovery." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root)
        var model = NoteOverview(); model.title = "新标题"; model.areas[0].details = "新增描述"
        try store.saveOverview(model)
        var legacy = model; legacy.title = nil; legacy.areas[0].details = nil
        let canonical = root.appendingPathComponent("Overview-v1.json")
        try JSONEncoder().encode(legacy).write(to: canonical, options: .atomic)
        #expect(try store.loadOverview() == legacy)
        let recovery = root.appendingPathComponent("Overview-recovery.json")
        #expect(try JSONDecoder().decode(NoteOverview.self, from: Data(contentsOf: recovery)) == model)
        try Data("malformed".utf8).write(to: canonical)
        #expect(throws: (any Error).self) { try store.loadOverview() }
        #expect(try String(contentsOf: canonical, encoding: .utf8) == "malformed")
        #expect(try JSONDecoder().decode(NoteOverview.self, from: Data(contentsOf: recovery)) == model)
    }

    @Test func overviewFiveLevelMovesFocusAndUndoPreserveLinkedFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-five-levels." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        let first = try store.saveNewNote(title: "Linked", body: "Canonical 中文")
        let second = try store.saveNewNote(title: "Other", body: "Other body")
        var model = NoteOverview(); model.areas = []; model.seeded = true; model.title = "层级验证"
        var ids: [UUID] = []
        for name in ["工作", "项目", "阶段", "任务", "执行"] {
            let area = NoteOverview.Area(title: name, parentID: ids.last)
            model.areas.append(area); ids.append(area.id)
        }
        model.areas[2].details = "分阶段验证，多层描述。"
        let other = NoteOverview.Area(title: "生活")
        model.areas.append(other)
        let card = model.add(first, areaID: ids[4]), otherCard = model.add(second, areaID: other.id)
        model.connect(card, otherCard)
        try store.saveOverview(model)
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(); controller.showOverview()
        let overview = try #require(controller.overviewView)

        overview.setPresentation(.outline)
        #expect(overview.outlineView.visibleNodeOrder().contains(.area(ids[4])))
        #expect(!overview.canMove(.area(ids[0]), to: .area(ids[4])))
        #expect(try store.loadOverview() == model)

        #expect(overview.move(.area(ids[4]), to: .root))
        #expect(try store.loadOverview().areas.first { $0.id == ids[4] }?.parentID == nil)
        #expect(OverviewTree(overview.state).parents[.card(card)] == .area(ids[4]))

        overview.structuralUndo.undo()
        #expect(try store.loadOverview() == model)
        overview.structuralUndo.redo()
        #expect(overview.state.areas.first { $0.id == ids[4] }?.parentID == nil)
        overview.structuralUndo.undo()

        overview.collapsed.insert(.area(ids[2]))
        overview.focus(.area(ids[2]))
        #expect(overview.focusedRoot == .area(ids[2]))
        #expect(overview.collapsed.contains(.area(ids[2])))
        #expect(!overview.outlineView.visibleNodeOrder().contains(.area(ids[0])))
        #expect(overview.outlineView.visibleNodeOrder().contains(.area(ids[3])))

        overview.focus(.root)
        overview.toggleBranch(.area(ids[2]))
        overview.toggleBranch(.area(ids[1]))
        #expect(!overview.outlineView.visibleNodeOrder().contains(.card(card)))
        #expect(store.libraryOverviewCollapsedNodes.contains(OverviewNodeID.area(ids[1]).dragString))
        overview.toggleBranch(.area(ids[1]))
        #expect(overview.outlineView.visibleNodeOrder().contains(.card(card)))

        overview.structuralUndo.removeAllActions()
        overview.removeFromOverview(.area(ids[0]))
        #expect(overview.state.areas.count == 1 && overview.state.cards.count == 1)
        #expect(overview.state.connections.isEmpty)
        #expect(try store.loadNote(at: first).body == "Canonical 中文")
        #expect(try store.loadNote(at: second).body == "Other body")
        overview.structuralUndo.undo()
        #expect(try store.loadOverview() == model)

        overview.setPresentation(.mindMap)
        overview.setStructure(.balanced)
        #expect(overview.plan?.sides[.area(ids[0])] == 1)
        #expect(overview.plan?.sides[.area(other.id)] == -1)

        let longText = String(repeating: "多层主题长标题", count: 12)
        _ = controller.changeOverview { state in state.areas[4].title = longText }
        let longNode = try #require(overview.plan?.frames[.area(ids[4])])
        #expect(longNode.height > 44)
        let all = Array(try #require(overview.plan).frames.values)
        for i in all.indices {
            for j in all.indices where j > i { #expect(!all[i].intersects(all[j])) }
        }
    }

    @Test func overviewInlineEditingIMECleanCommitAndKeyboardShortcuts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-inline-modes." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        var model = NoteOverview(); model.areas = []; model.seeded = true
        try store.saveOverview(model)
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(); controller.showOverview()
        let overview = try #require(controller.overviewView)

        overview.createTopic(parent: .root)
        let first = try #require(overview.topicEdit?.node)
        overview.topicEditor.string = "一级"
        #expect(overview.commitTopicEditing())

        // IME marked text must survive while editing and commit cleanly in a single undo step.
        overview.structuralUndo.removeAllActions()
        overview.beginTopicEdit(first)
        overview.topicEditor.setMarkedText("输入", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(overview.topicEditor.hasMarkedText())
        let markedRange = overview.topicEditor.markedRange()
        overview.needsLayout = true; overview.layoutSubtreeIfNeeded()
        #expect(overview.topicEditor.hasMarkedText() && overview.topicEditor.markedRange() == markedRange)
        #expect(overview.commitTopicEditing())
        #expect(overview.nodeTitle(first).contains("输入"))
        #expect(overview.structuralUndo.canUndo)
        overview.structuralUndo.undo()
        #expect(overview.nodeTitle(first) == "一级")
        overview.structuralUndo.redo()
        #expect(overview.nodeTitle(first).contains("输入"))

        // Tab indents in Outline (no-op for first item), creates child in MindMap.
        overview.setPresentation(.outline)
        overview.activeNode = first
        let tab = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: controller.window?.windowNumber ?? 0, context: nil,
            characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48
        ))
        #expect(overview.handleKey(tab))
        #expect(overview.state.areas.count == 1)

        overview.setPresentation(.mindMap)
        #expect(overview.handleKey(tab))
        #expect(overview.state.areas.count == 2)
        let child = try #require(overview.topicEdit?.node)
        #expect(OverviewTree(overview.state).parents[child] == first)
        overview.topicEditor.string = "二级"
        #expect(overview.commitTopicEditing())

        overview.beginTopicEdit(child, details: true)
        overview.topicEditor.string = "多行描述\n第二行"
        #expect(overview.commitTopicEditing())

        // Settings menu keeps structure in MindMap and omits appearance/zoom clutter.
        let settings = overview.makeSettingsMenu()
        #expect(!settings.items.contains { $0.title == "外观" || $0.title.hasPrefix("缩放") })
        let structure = try #require(settings.items.first { $0.title == "导图结构" }?.submenu)
        let right = try #require(structure.items.last as? OverviewMenuItem)
        right.invoke()
        #expect(overview.mapStructure == .right)
        #expect(store.libraryOverviewMapStructureRawValue == OverviewMapStructure.right.rawValue)

        // Outline settings menu hides structure.
        overview.setPresentation(.outline)
        #expect(!overview.makeSettingsMenu().items.contains { $0.title == "导图结构" })
        #expect(try store.loadOverview() == overview.state)

        // Shift-Tab outdent preserves details.
        #expect(overview.changeIndent(child, outward: true))
        #expect(OverviewTree(overview.state).parents[child] == .root)
        #expect(overview.nodeDetails(child) == "多行描述\n第二行")

        // Root description editing.
        overview.beginTopicEdit(.root, details: true)
        overview.topicEditor.string = "宗旨第一行\n宗旨第二行"
        #expect(overview.commitTopicEditing())
        #expect(overview.nodeDetails(.root) == "宗旨第一行\n宗旨第二行")
    }
}
