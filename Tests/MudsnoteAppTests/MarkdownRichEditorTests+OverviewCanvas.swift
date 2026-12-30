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

        let branch = OverviewNodeID.area(parent.id)
        let original = try #require(view.plan?.node(for: branch))
        view.beginTopicEdit(branch)
        #expect(view.topicEditor.frame == original.textRect)
        #expect(!view.topicEditor.drawsBackground)
        #expect(view.topicEditor.layer?.borderWidth == 0)
        view.topicEditor.insertText(String(repeating: "延长标题", count: 8), replacementRange: view.topicEditor.selectedRange())
        let expanded = try #require(view.plan?.node(for: branch))
        #expect(expanded.frame.width > original.frame.width)
        #expect(expanded.frame.contains(view.topicEditor.frame))
        #expect(view.topicEditor.frame == expanded.textRect)
        view.topicEditor.insertText(parent.title, replacementRange: NSRange(location: 0, length: view.topicEditor.string.utf16.count))
        #expect(view.commitTopicEditing())
        #expect(view.plan?.node(for: branch)?.frame == original.frame)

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

    @Test func overviewQuickFindNavigatesMatchesAndExpandsCollapsedAncestors() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-quick-find." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")

        var model = NoteOverview(); model.seeded = true; model.areas = []
        let work = NoteOverview.Area(title: "工作体系")
        var hiddenChild = NoteOverview.Area(title: "性能优化清单", parentID: work.id)
        hiddenChild.details = "关键指标 60fps"
        let health = NoteOverview.Area(title: "健康与性能")
        model.areas = [work, hiddenChild, health]
        try store.saveOverview(model)

        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(startsInOverview: true)
        let overview = try #require(controller.overviewView)
        overview.setPresentation(.mindMap)
        overview.toggleBranch(.area(work.id))
        #expect(overview.collapsed.contains(.area(work.id)))
        #expect(overview.plan?.frames[.area(hiddenChild.id)] == nil)

        overview.presentQuickFind()
        #expect(!overview.quickFindBar.isHidden)
        overview.quickFindBar.field.stringValue = "性能"
        overview.quickFindBar.onQueryChanged?("性能")

        // First match is hidden inside collapsed `work`: Quick Find must auto-expand `work` and reveal it!
        #expect(!overview.collapsed.contains(.area(work.id)))
        #expect(overview.activeNode == .area(hiddenChild.id))
        #expect(overview.mindMapView.canvas.highlightedNodes == Set([.area(hiddenChild.id), .area(health.id)]))
        #expect(overview.quickFindBar.countLabel.stringValue == "1/2")

        // Step forward to second match and wrap around.
        overview.quickFindBar.onStep?(1)
        #expect(overview.activeNode == .area(health.id))
        #expect(overview.quickFindBar.countLabel.stringValue == "2/2")
        overview.quickFindBar.onStep?(1)
        #expect(overview.activeNode == .area(hiddenChild.id))

        // Dismiss clears highlights and hides bar.
        overview.dismissQuickFind()
        #expect(overview.quickFindBar.isHidden)
        #expect(overview.mindMapView.canvas.highlightedNodes.isEmpty)
        #expect(overview.outlineView.highlightedNodes.isEmpty)
    }

    @Test func overviewBalancedMindMapSpatialNavigationAndColdLaunchSidebar() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.overview-spatial-cold." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")
        // Simulate persisted user sidebar visible preference before cold launch into Overview.
        store.librarySourceListVisible = true

        var model = NoteOverview(); model.seeded = true; model.areas = []
        let rightBranch = NoteOverview.Area(title: "右侧分支")
        let rightChild = NoteOverview.Area(title: "右侧子节点", parentID: rightBranch.id)
        let leftBranch = NoteOverview.Area(title: "左侧分支")
        let leftChild = NoteOverview.Area(title: "左侧子节点", parentID: leftBranch.id)
        model.areas = [rightBranch, rightChild, leftBranch, leftChild]
        try store.saveOverview(model)

        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus(startsInOverview: true)
        let window = try #require(controller.window)
        window.contentView?.layoutSubtreeIfNeeded()

        // Cold launch into Overview MUST keep sidebar collapsed without overwriting user preference.
        #expect(controller.isShowingOverview)
        #expect(!controller.isSourceListVisibleForLibrary)
        #expect(store.librarySourceListVisible)

        let overview = try #require(controller.overviewView)
        overview.setPresentation(.mindMap)
        overview.setStructure(.balanced)
        let plan = try #require(overview.plan)
        let rootFrame = try #require(plan.frames[.root])
        let leftFrame = try #require(plan.frames[.area(leftBranch.id)])
        let rightFrame = try #require(plan.frames[.area(rightBranch.id)])
        #expect(leftFrame.midX < rootFrame.midX)
        #expect(rightFrame.midX > rootFrame.midX)

        // From root: Right arrow enters right-side branch; Left arrow returns to root; Left arrow enters left-side branch!
        let rightArrow = try keyEvent(keyCode: 124, modifiers: [], characters: "\u{F703}")
        let leftArrow = try keyEvent(keyCode: 123, modifiers: [], characters: "\u{F702}")
        _ = overview.select(.root)
        #expect(overview.handleKey(rightArrow)) // Right
        #expect(overview.activeNode == .area(rightBranch.id))
        #expect(overview.handleKey(rightArrow)) // Right -> right child
        #expect(overview.activeNode == .area(rightChild.id))
        #expect(overview.handleKey(leftArrow)) // Left -> back to right branch
        #expect(overview.activeNode == .area(rightBranch.id))
        #expect(overview.handleKey(leftArrow)) // Left -> back to root
        #expect(overview.activeNode == .root)
        #expect(overview.handleKey(leftArrow)) // Left -> enter left branch
        #expect(overview.activeNode == .area(leftBranch.id))
        #expect(overview.handleKey(leftArrow)) // Left -> outward to left child
        #expect(overview.activeNode == .area(leftChild.id))
        #expect(overview.handleKey(rightArrow)) // Right -> inward back to left branch
        #expect(overview.activeNode == .area(leftBranch.id))
    }

    @Test func aiNativeWaterfallSmartClassificationFilteringAndNonDestructiveOpen() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mudsnote.waterfall-ai-native." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = NoteStore(defaults: defaults, legacyDefaults: nil, appSupportDirectory: root.appendingPathComponent("Support"))
        store.notesDirectory = root.appendingPathComponent("Notes")

        let workURL = try store.saveNewNote(title: "产品架构评审方案", body: "核心模块性能优化与排期规划", tags: ["work"])
        let studyURL = try store.saveNewNote(title: "分布式系统论文阅读笔记", body: "算法原理摘录与研究总结", tags: ["reading"])
        _ = try store.saveNewNote(title: "本周跑步与睡眠健康记录", body: "饮食习惯和健身训练计划")
        _ = try store.saveNewNote(title: "午后随想", body: "一段随手记录的文字")

        var overviewModel = NoteOverview(); overviewModel.seeded = true
        let customWorkArea = NoteOverview.Area(title: "工作与产品")
        overviewModel.areas = [customWorkArea]
        try store.saveOverview(overviewModel)

        // 1. Smart classifier merges overlapping built-in `.work` rule into user Overview area "工作与产品" (no duplicates!).
        let syntheticNotes = (0..<1_200).map { i in
            NoteSearchResult(
                url: store.notesDirectory.appendingPathComponent("bench-\(i).md"),
                title: i % 3 == 0 ? "项目架构迭代 \(i)" : (i % 3 == 1 ? "论文阅读笔记 \(i)" : "随手记录 \(i)"),
                snippet: i % 2 == 0 ? "系统性能与方案设计" : "日常摘要内容",
                modifiedAt: Date()
            )
        }
        let classifyElapsed = ContinuousClock().measure {
            let result = LibrarySmartClassifier.classify(notes: syntheticNotes, overview: overviewModel)
            let workTitles = result.categories.filter { $0.title.contains("工作") }.map(\.title)
            #expect(workTitles == ["工作与产品"])
            #expect(result.categories.first?.id == .all)
            #expect(result.categories.first?.count == 1_200)
        }
        print("smart-classifier 1200 notes elapsed=\(classifyElapsed)")
        #expect(classifyElapsed < .milliseconds(50))

        // 2. Live LibraryWindowController defaults to Waterfall, removes rail "搜索", hides Tags in Directory,
        //    filters by smart category chip, and preserves .gallery preference when opening a note.
        let controller = LibraryWindowController(noteStore: store, onOpenInSeparateWindow: { _ in }, onSave: { _ in }, onClose: {})
        defer { controller.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        controller.showWindowAndFocus()
        controller.loadSourceTagsForLibrary()

        #expect(controller.noteListViewMode == .gallery)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.navigationRail?.buttons.map(\.0) == ["总览", "笔记", "目录", "标签"])
        #expect(!controller.sourceOutlineRootItems.map(\.identifier).contains("group:tags"))

        // Switch to full-bleed "笔记" Waterfall stream and filter by "学习与阅读".
        controller.showNotesStream()
        #expect(!controller.isSourceListVisibleForLibrary)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(controller.smartClassification.categories.contains { $0.id == .learning })
        controller.selectSmartCategory(.learning)
        let displayedURLs = controller.gallerySections.flatMap(\.notes).map { $0.url.standardizedFileURL }
        #expect(displayedURLs == [studyURL.standardizedFileURL])

        // Reset to all and open a card: enters Editor without mutating persisted .gallery preference; Back restores Waterfall.
        controller.selectSmartCategory(.all)
        controller.openWaterfallNoteInEditor(at: workURL)
        #expect(controller.isViewingNoteFromWaterfall)
        #expect(!controller.isShowingWaterfallCanvas)
        #expect(controller.noteListViewMode == .gallery)
        #expect(store.libraryNoteViewModeRawValue == LibraryNoteViewMode.gallery.rawValue)
        #expect(controller.selectedMarkdownFileURLForLibrary()?.standardizedFileURL == workURL.standardizedFileURL)

        controller.navigateLibraryBack()
        #expect(!controller.isViewingNoteFromWaterfall)
        #expect(controller.isShowingWaterfallCanvas)
        #expect(!controller.isSourceListVisibleForLibrary)
    }
}
