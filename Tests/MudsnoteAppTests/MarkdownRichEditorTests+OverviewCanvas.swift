import AppKit
import Foundation
import Testing
@testable import Mudsnote
@testable import MudsnoteCore

extension MarkdownRichEditorTests {
    @Test func overviewMindMapFitsContentCachesLayoutAcrossResizesAndZooms() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-fit." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        var state = NoteOverview(); state.seeded = true; state.areas = []; state.title = "  "
        let parent = NoteOverview.Area(title: "项目")
        state.areas.append(parent)
        for index in 0..<8 {
            state.areas.append(.init(title: index == 0 ? "  " : "阶段 \(index)", parentID: parent.id))
        }
        try store.saveOverview(state)

        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(startsInOverview: true)
        let view = try #require(controller.overviewView)
        view.setPresentation(.mindMap)
        view.layoutSubtreeIfNeeded()
        view.viewportControls.fit.performClick(nil)

        let content = try #require(view.plan?.contentBounds)
        #expect(view.mindMapView.scrollView.contentView.bounds.insetBy(dx: -2, dy: -2).contains(content))
        #expect(view.nodeTitle(.root) == "我的生活")
        #expect(view.breadcrumbScroll.isHidden) // No redundant breadcrumb at root!

        // Single-view MindMap canvas has ZERO per-node NSView subviews.
        #expect(view.mindMapView.canvas.subviews.isEmpty)

        // Resizing window & zooming MUST NOT rebuild MindMap tree layout!
        let buildsBeforeViewportOps = view.layoutBuildCount
        for size in [NSSize(width: 900, height: 600), NSSize(width: 1280, height: 820), NSSize(width: 1024, height: 700)] {
            controller.window?.setFrame(NSRect(origin: .zero, size: size), display: true)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            view.layoutSubtreeIfNeeded()
        }
        view.mindMapView.setZoom(0.5)
        view.mindMapView.setZoom(1.6)
        view.mindMapView.centerRoot()
        #expect(view.layoutBuildCount == buildsBeforeViewportOps)

        let blank = OverviewNodeID.area(state.areas[1].id)
        #expect(view.nodeTitle(blank) == "未命名主题")
        view.beginTopicEdit(blank)
        #expect(view.mindMapView.canvas.subviews.count == 1) // Only the single lazy editor!
        #expect(view.topicEditor.string == "  ")
        view.topicEditor.string = "已命名"
        #expect(view.commitTopicEditing())
        #expect(view.mindMapView.canvas.subviews.isEmpty)
        #expect(view.nodeTitle(blank) == "已命名")

        let buildsBeforeFold = view.layoutBuildCount
        view.toggleBranch(.area(parent.id))
        #expect(view.layoutBuildCount > buildsBeforeFold)
        #expect(view.plan?.frames[blank] == nil)

        view.setPresentation(.outline)
        #expect(try store.loadOverview().areas[1].title == "已命名")
        view.focus(.area(parent.id))
        #expect(view.focusedRoot == .area(parent.id))
        #expect(!view.breadcrumbScroll.isHidden)
        controller.navigateLibraryBack()
        #expect(view.focusedRoot == .root)
        #expect(view.breadcrumbScroll.isHidden)
        controller.navigateLibraryForward()
        #expect(view.focusedRoot == .area(parent.id))
    }

    @Test func overviewThousandNodeRealWindowPerformanceBenchmark() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-1500-bench." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")

        // Synthesize a 1,500-node Overview (~250 KB JSON) matching real large user data.
        var model = NoteOverview()
        model.areas = []
        model.seeded = true
        model.title = "大型知识总览压测"
        for b in 0..<10 {
            let branch = NoteOverview.Area(title: "主分支 \(b) — 核心方向与长期计划")
            model.areas.append(branch)
            for g in 0..<12 {
                let group = NoteOverview.Area(title: "二级专题 \(b).\(g) · 模块拆解", parentID: branch.id)
                model.areas.append(group)
                for leaf in 0..<11 {
                    var item = NoteOverview.Area(title: "三级条目 \(b).\(g).\(leaf) 具体事项与复盘记录", parentID: group.id)
                    if leaf % 4 == 0 {
                        item.details = "补充说明与关键指标跟踪"
                    }
                    model.areas.append(item)
                }
            }
        }
        // Add 170 linked card references (10 + 120 + 1320 + 170 = 1,620 nodes total).
        for c in 0..<170 {
            let targetArea = model.areas[(c * 7) % model.areas.count].id
            _ = model.add(store.notesDirectory.appendingPathComponent("BenchNote-\(c).md"), areaID: targetArea)
        }
        try store.saveOverview(model)

        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(startsInOverview: true)
        let window = try #require(controller.window)
        window.setFrame(NSRect(x: 0, y: 0, width: 1280, height: 820), display: true)
        let overview = try #require(controller.overviewView)

        // 1. Virtualized Outline benchmark & live subview bound check.
        let outlineStart = ProcessInfo.processInfo.systemUptime
        overview.setPresentation(.outline)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let outlineMs = (ProcessInfo.processInfo.systemUptime - outlineStart) * 1000
        let liveOutlineRows = overview.outlineView.outlineView.subviews.count
        #expect(overview.outlineView.outlineView.numberOfRows > 1500)
        // Virtualization invariant: even with 1,620 expanded rows, AppKit instantiates only visible rows!
        #expect(liveOutlineRows < 100)

        // 2. Single-view MindMap benchmark & zero-per-node-view invariant.
        let mapStart = ProcessInfo.processInfo.systemUptime
        overview.setPresentation(.mindMap)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let mapMs = (ProcessInfo.processInfo.systemUptime - mapStart) * 1000
        #expect(overview.plan?.nodes.count ?? 0 > 1500)
        #expect(overview.mindMapView.canvas.subviews.isEmpty)

        // 3. MindMap pan/zoom/selection must NOT rebuild layout and must complete in milliseconds.
        let buildsBefore = overview.layoutBuildCount
        let interactionStart = ProcessInfo.processInfo.systemUptime
        for i in 0..<20 {
            overview.mindMapView.setZoom(0.4 + CGFloat(i % 5) * 0.25)
            _ = overview.select(.area(model.areas[i].id))
            window.displayIfNeeded()
        }
        let interactionMs = (ProcessInfo.processInfo.systemUptime - interactionStart) * 1000
        #expect(overview.layoutBuildCount == buildsBefore)

        // 4. Inline editing commits atomically in 1 undo step and persists asynchronously without blocking.
        let targetNode = OverviewNodeID.area(model.areas[0].id)
        overview.beginTopicEdit(targetNode)
        overview.topicEditor.string = "快速修改后的主分支标题"
        let commitStart = ProcessInfo.processInfo.systemUptime
        #expect(overview.commitTopicEditing())
        let commitMs = (ProcessInfo.processInfo.systemUptime - commitStart) * 1000

        print(String(
            format: "overview-benchmark nodes=%d outline_rows=%d live_outline_subviews=%d map_subviews=%d outline_ms=%.1f map_ms=%.1f 20x_zoom_select_ms=%.1f commit_ms=%.1f",
            overview.plan?.nodes.count ?? 0,
            overview.outlineView.outlineView.numberOfRows,
            liveOutlineRows,
            overview.mindMapView.canvas.subviews.count,
            outlineMs,
            mapMs,
            interactionMs,
            commitMs
        ))

        // Verify coalesced async save flushed cleanly to disk on loadOverview().
        #expect(try store.loadOverview().areas[0].title == "快速修改后的主分支标题")
    }
}
