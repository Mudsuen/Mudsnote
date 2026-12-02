import AppKit
import MudsnoteCore

@MainActor
final class LibraryOverviewView: NSView,
    NSTextViewDelegate,
    NSMenuItemValidation,
    OverviewOutlineViewDelegate,
    OverviewMindMapViewDelegate
{
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var undoManager: UndoManager? {
        topicEdit != nil ? super.undoManager : structuralUndo
    }

    weak var owner: LibraryWindowController?

    let headerBar = NSView()
    let breadcrumbScroll = NSScrollView()
    let breadcrumbContent = NSView()
    let presentationButton = OverviewActionButton("", symbol: "list.bullet", action: {})
    let addArea = OverviewActionButton("", symbol: "plus", action: {})
    let add = OverviewActionButton("", symbol: "link", action: {})
    let newNote = OverviewActionButton("", symbol: "square.and.pencil", action: {})
    let moreButton = OverviewActionButton("", symbol: "ellipsis", action: {})

    let outlineView = OverviewOutlineView()
    let mindMapView = OverviewMindMapView()
    let topicEditor = NSTextView()
    let structuralUndo = UndoManager()

    var presentation: OverviewPresentation
    var mapStructure: OverviewMapStructure
    var focusedRoot: OverviewNodeID = .root
    var activeNode: OverviewNodeID?
    var collapsed: Set<OverviewNodeID> {
        didSet {
            guard oldValue != collapsed else { return }
            owner?.noteStore.libraryOverviewCollapsedNodes = collapsed.map(\.dragString).sorted()
        }
    }

    private(set) var state = NoteOverview()
    private(set) var contentIndex = OverviewContentIndex(NoteOverview())
    private(set) var contentRevision = 0
    private(set) var topicEdit: (node: OverviewNodeID, details: Bool)?

    private var lastCardSignature: Int = 0
    private var lastLoadedOverview: NoteOverview?
    private var lastBreadcrumbKey: (path: [OverviewNodeID], titles: [String], widthBucket: Int)?
    private var endingTopicEdit = false
    private var replayingHistory = false
    private var needsInitialMindMapFit = true
    private var lastOutlineScrollOrigin: NSPoint = .zero
    private var lastMindMapScrollOrigin: NSPoint?

    var plan: OverviewMapLayout? { mindMapView.mapLayout }
    var viewportControls: OverviewZoomBar { mindMapView.zoomBar }
    var layoutBuildCount: Int { mindMapView.layoutBuildCount }

    init(owner: LibraryWindowController) {
        self.owner = owner
        presentation = OverviewPresentation(rawValue: owner.noteStore.libraryOverviewModeRawValue) ?? .mindMap
        mapStructure = OverviewMapStructure(rawValue: owner.noteStore.libraryOverviewMapStructureRawValue) ?? .balanced
        collapsed = Set(owner.noteStore.libraryOverviewCollapsedNodes.compactMap(OverviewNodeID.init(dragString:)))
        super.init(frame: .zero)

        structuralUndo.groupsByEvent = false
        identifier = NSUserInterfaceItemIdentifier("LibraryHomeOverview")
        wantsLayer = true

        // Configure single lazy inline editor (mounted only while editing one node).
        topicEditor.isRichText = false
        topicEditor.drawsBackground = true
        topicEditor.backgroundColor = OverviewMetrics.background
        topicEditor.textContainerInset = NSSize(width: 2, height: 2)
        topicEditor.textContainer?.lineFragmentPadding = 0
        topicEditor.delegate = self
        topicEditor.isHidden = true
        topicEditor.wantsLayer = true
        topicEditor.layer?.cornerRadius = 5
        topicEditor.layer?.borderWidth = 1.5
        topicEditor.layer?.borderColor = OverviewMetrics.accentStroke.cgColor
        topicEditor.setAccessibilityLabel("主题内容")
        topicEditor.setAccessibilityIdentifier("OverviewTopicEditor")

        // Header bar.
        breadcrumbScroll.drawsBackground = false
        breadcrumbScroll.hasHorizontalScroller = false
        breadcrumbScroll.hasVerticalScroller = false
        breadcrumbScroll.documentView = breadcrumbContent
        headerBar.addSubview(breadcrumbScroll)

        presentationButton.identifier = NSUserInterfaceItemIdentifier("OverviewPresentation")
        presentationButton.invoke = { [weak self] in
            guard let self else { return }
            self.setPresentation(self.presentation == .mindMap ? .outline : .mindMap)
        }
        addArea.invoke = { [weak self] in
            guard let self else { return }
            self.createTopic(parent: self.insertionParent)
        }
        add.invoke = { [weak self, weak owner] in
            owner?.pickOverviewNote(area: self?.insertionArea)
        }
        newNote.identifier = NSUserInterfaceItemIdentifier("OverviewNewNote")
        newNote.invoke = { [weak self, weak owner] in
            owner?.createNoteInOverview(area: self?.insertionArea)
        }
        moreButton.invoke = { [weak self] in self?.showSettingsMenu() }

        for (button, label) in [
            (addArea, "添加主题"),
            (add, "关联笔记"),
            (newNote, "新建笔记到总览"),
            (moreButton, "总览设置与操作")
        ] {
            button.toolTip = label
            button.setAccessibilityLabel(label)
        }

        [presentationButton, addArea, add, newNote, moreButton].forEach(headerBar.addSubview)
        addSubview(headerBar)

        outlineView.delegate = self
        mindMapView.canvas.delegate = self
        addSubview(outlineView)
        addSubview(mindMapView)

        applyPresentationVisibility()
        updatePresentationChrome()
        applyAdaptiveColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAdaptiveColors()
    }

    private func applyAdaptiveColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = OverviewMetrics.background.cgColor
            topicEditor.backgroundColor = OverviewMetrics.background
            topicEditor.layer?.borderColor = OverviewMetrics.accentStroke.cgColor
        }
        for button in [presentationButton, addArea, add, newNote, moreButton] {
            button.contentTintColor = OverviewMetrics.secondaryText
        }
        mindMapView.zoomBar.updateColors()
        mindMapView.canvas.needsDisplay = true
        outlineView.outlineView.needsDisplay = true
        updateBreadcrumbs(force: true)
    }

    override func layout() {
        super.layout()
        let headerHeight: CGFloat = 44
        let width = max(1, bounds.width)
        headerBar.frame = NSRect(x: 0, y: 0, width: width, height: headerHeight)

        let buttonSize: CGFloat = 28
        let gap: CGFloat = 8
        let rightMargin: CGFloat = 16
        let buttons = [presentationButton, addArea, add, newNote, moreButton]
        var x = width - rightMargin
        for button in buttons.reversed() {
            x -= buttonSize
            button.frame = NSRect(x: x, y: (headerHeight - buttonSize) / 2, width: buttonSize, height: buttonSize)
            x -= gap
        }

        let crumbLeading: CGFloat = 20
        let crumbWidth = max(1, x - crumbLeading - 8)
        breadcrumbScroll.frame = NSRect(x: crumbLeading, y: (headerHeight - 20) / 2, width: crumbWidth, height: 20)
        updateBreadcrumbs()

        let contentFrame = NSRect(x: 0, y: headerHeight, width: width, height: max(1, bounds.height - headerHeight))
        outlineView.frame = contentFrame
        mindMapView.frame = contentFrame

        if presentation == .mindMap && needsInitialMindMapFit && contentFrame.width > 10 && contentFrame.height > 10 {
            needsInitialMindMapFit = false
            mindMapView.layoutSubtreeIfNeeded()
            if let savedOrigin = lastMindMapScrollOrigin {
                mindMapView.scrollView.contentView.scroll(to: savedOrigin)
                mindMapView.scrollView.reflectScrolledClipView(mindMapView.scrollView.contentView)
            } else {
                mindMapView.fitToWindow()
            }
        }
    }

    // MARK: - Data Updates

    func update(_ nextState: NoteOverview, notes: [NoteSearchResult]) {
        // Compute a lightweight signature over linked card titles & existence only so
        // unrelated vault snapshot reloads never trigger redundant tree/UI rebuilds.
        var notesByPath: [String: NoteSearchResult] = [:]
        if !nextState.cards.isEmpty && !notes.isEmpty {
            let neededPaths = Set(nextState.cards.map(\.url.path))
            notesByPath.reserveCapacity(neededPaths.count)
            for note in notes {
                let path = note.url.path
                if neededPaths.contains(path) {
                    notesByPath[path] = note
                }
            }
        }

        var hasher = Hasher()
        for card in nextState.cards {
            hasher.combine(card.id)
            let path = card.url.path
            hasher.combine(path)
            if let note = notesByPath[path] {
                hasher.combine(note.title)
                hasher.combine(true)
            } else {
                hasher.combine(false)
            }
        }
        let nextSignature = hasher.finalize()
        if lastLoadedOverview == nextState && lastCardSignature == nextSignature {
            return
        }

        lastLoadedOverview = nextState
        lastCardSignature = nextSignature
        state = nextState
        contentIndex = OverviewContentIndex(nextState, notesByPath: notesByPath)
        contentRevision &+= 1

        if focusedRoot != .root && contentIndex.tree.parents[focusedRoot] == nil {
            focusedRoot = .root
        }
        if let activeNode, activeNode != .root && contentIndex.tree.parents[activeNode] == nil {
            self.activeNode = nil
        }

        updateBreadcrumbs(force: true)
        reloadActivePresentation()
    }

    func reloadActivePresentation() {
        switch presentation {
        case .outline:
            outlineView.reload(
                index: contentIndex,
                focusedRoot: focusedRoot,
                collapsed: collapsed,
                activeNode: activeNode,
                editing: topicEdit
            )
        case .mindMap:
            mindMapView.reload(
                index: contentIndex,
                revision: contentRevision,
                focusedRoot: focusedRoot,
                collapsed: collapsed,
                structure: mapStructure,
                activeNode: activeNode,
                editingNode: topicEdit?.node
            )
        }
    }

    func captureViewportState() {
        switch presentation {
        case .outline:
            lastOutlineScrollOrigin = outlineView.scrollView.contentView.bounds.origin
        case .mindMap:
            lastMindMapScrollOrigin = mindMapView.scrollView.contentView.bounds.origin
        }
    }

    func restoreViewportStateIfNeeded() {
        switch presentation {
        case .outline:
            if lastOutlineScrollOrigin.y > 0 {
                let maxY = max(0, outlineView.outlineView.frame.height - outlineView.scrollView.contentView.bounds.height)
                outlineView.scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(lastOutlineScrollOrigin.y, maxY)))
                outlineView.scrollView.reflectScrolledClipView(outlineView.scrollView.contentView)
            }
        case .mindMap:
            if let origin = lastMindMapScrollOrigin {
                mindMapView.scrollView.contentView.scroll(to: origin)
                mindMapView.scrollView.reflectScrolledClipView(mindMapView.scrollView.contentView)
            }
        }
    }

    func cancelPendingWork() {
        _ = commitTopicEditing()
        structuralUndo.removeAllActions()
    }

    // MARK: - Presentation & Viewport Controls

    func setPresentation(_ next: OverviewPresentation) {
        guard presentation != next, commitTopicEditing() else { return }
        captureViewportState()
        presentation = next
        owner?.noteStore.libraryOverviewModeRawValue = next.rawValue
        applyPresentationVisibility()
        updatePresentationChrome()
        reloadActivePresentation()
        if next == .mindMap {
            needsInitialMindMapFit = false
            mindMapView.layoutSubtreeIfNeeded()
            if let activeNode {
                mindMapView.centerNode(activeNode)
            } else {
                mindMapView.fitToWindow()
            }
            window?.makeFirstResponder(mindMapView.canvas)
        } else {
            if let activeNode {
                outlineView.scrollToNode(activeNode)
            } else {
                outlineView.scrollToTop()
            }
            window?.makeFirstResponder(outlineView.outlineView)
        }
    }

    func setStructure(_ next: OverviewMapStructure) {
        guard mapStructure != next else { return }
        mapStructure = next
        owner?.noteStore.libraryOverviewMapStructureRawValue = next.rawValue
        if presentation == .mindMap {
            reloadActivePresentation()
            mindMapView.centerRoot()
        }
    }

    func resetViewport() {
        if presentation == .mindMap {
            mindMapView.layoutSubtreeIfNeeded()
            mindMapView.fitToWindow()
        } else {
            outlineView.scrollToTop()
        }
    }

    func focusFirstResponder() {
        if topicEdit != nil {
            window?.makeFirstResponder(topicEditor)
        } else if presentation == .outline {
            window?.makeFirstResponder(outlineView.outlineView)
        } else {
            window?.makeFirstResponder(mindMapView.canvas)
        }
    }

    private func applyPresentationVisibility() {
        outlineView.isHidden = presentation != .outline
        mindMapView.isHidden = presentation != .mindMap
    }

    private func updatePresentationChrome() {
        let label = presentation == .mindMap ? "切换为大纲笔记" : "切换为思维导图"
        let symbol = presentation == .mindMap ? "list.bullet" : "point.3.connected.trianglepath.dotted"
        presentationButton.image = OverviewMetrics.symbol(symbol, pointSize: 14, weight: .regular)
        presentationButton.setAccessibilityLabel(label)
        presentationButton.toolTip = label
    }

    // MARK: - Breadcrumbs (Hidden at Root to Avoid Redundancy)

    private func updateBreadcrumbs(force: Bool = false) {
        guard focusedRoot != .root else {
            if lastBreadcrumbKey != nil || !breadcrumbContent.subviews.isEmpty {
                lastBreadcrumbKey = nil
                breadcrumbContent.subviews.forEach { $0.removeFromSuperview() }
            }
            breadcrumbScroll.isHidden = true
            return
        }

        breadcrumbScroll.isHidden = false
        let path = contentIndex.tree.ancestors(of: focusedRoot).reversed() + [focusedRoot]
        let titles = path.map { contentIndex.displayTitle(for: $0) }
        let available = max(100, breadcrumbScroll.bounds.width)
        let widthBucket = Int((available / 40).rounded())
        if !force, let last = lastBreadcrumbKey,
           last.path == path && last.titles == titles && last.widthBucket == widthBucket {
            return
        }
        lastBreadcrumbKey = (path, titles, widthBucket)

        breadcrumbContent.subviews.forEach { $0.removeFromSuperview() }
        var x: CGFloat = 0

        func append(_ label: String, current: Bool, action: @escaping () -> Void) {
            let button = OverviewActionButton(label, action: action)
            button.font = .systemFont(ofSize: 13, weight: current ? .medium : .regular)
            button.alignment = .left
            button.lineBreakMode = .byTruncatingTail
            button.cell?.usesSingleLineMode = true
            button.cell?.wraps = false
            button.attributedTitle = NSAttributedString(
                string: label,
                attributes: [
                    .font: button.font!,
                    .foregroundColor: current ? OverviewMetrics.primaryText : OverviewMetrics.secondaryText
                ]
            )
            let natural = ceil((label as NSString).size(withAttributes: [.font: button.font!]).width) + 8
            button.frame = NSRect(x: x, y: 1, width: min(natural, max(84, available * 0.45)), height: 18)
            button.setAccessibilityLabel(current ? label : "返回 \(label)")
            button.toolTip = label
            breadcrumbContent.addSubview(button)
            x += button.frame.width
        }

        for (idx, node) in path.enumerated() {
            if idx > 0 {
                let arrow = NSImageView(image: OverviewMetrics.symbol("chevron.right", pointSize: 9, weight: .medium) ?? NSImage())
                arrow.contentTintColor = OverviewMetrics.tertiaryText
                arrow.setAccessibilityElement(false)
                arrow.frame = NSRect(x: x + 3, y: 5, width: 10, height: 10)
                breadcrumbContent.addSubview(arrow)
                x += 16
            }
            let title = node == .root ? "总览" : titles[idx]
            append(title, current: node == focusedRoot) { [weak self] in
                self?.focus(node)
            }
        }

        breadcrumbContent.frame = NSRect(x: 0, y: 0, width: max(1, x), height: 20)
        breadcrumbScroll.contentView.scroll(to: NSPoint(x: max(0, x - available), y: 0))
    }

    // MARK: - Selection, Focus & Branch Fold

    var insertionParent: OverviewNodeID {
        if let activeNode {
            if activeNode.isArea || activeNode == .root { return activeNode }
            if case .card = activeNode, let parent = contentIndex.tree.parents[activeNode], parent != .unassigned {
                return parent
            }
        }
        return focusedRoot == .unassigned ? .root : focusedRoot
    }

    var insertionArea: UUID? {
        insertionParent.areaID
    }

    @discardableResult
    func select(_ node: OverviewNodeID?) -> Bool {
        if topicEdit?.node != node, !commitTopicEditing() { return false }
        activeNode = node
        if presentation == .outline {
            outlineView.updateSelectionAndEditing(activeNode: activeNode, editing: topicEdit)
        } else {
            mindMapView.updateSelectionAndEditing(activeNode: activeNode, editingNode: topicEdit?.node)
        }
        return true
    }

    func focus(_ node: OverviewNodeID) {
        if case .card(let cardID) = node {
            owner?.openOverviewCard(cardID)
            return
        }
        guard node == focusedRoot || owner?.beginLibraryPageNavigation() != false,
              commitTopicEditing() else { return }
        focusedRoot = node
        activeNode = node
        lastMindMapScrollOrigin = nil
        lastOutlineScrollOrigin = .zero
        updateBreadcrumbs(force: true)
        reloadActivePresentation()
        resetViewport()
        focusFirstResponder()
    }

    func toggleBranch(_ node: OverviewNodeID) {
        guard node != focusedRoot, commitTopicEditing() else { return }
        if !collapsed.insert(node).inserted {
            collapsed.remove(node)
        }
        activeNode = node
        if presentation == .outline {
            outlineView.syncCollapseState(collapsed, toggledNode: node)
            outlineView.updateSelectionAndEditing(activeNode: activeNode, editing: nil)
        } else {
            reloadActivePresentation()
        }
    }

    func revealNode(_ node: OverviewNodeID) {
        let ancestors = contentIndex.tree.ancestors(of: node)
        if focusedRoot != .root && !ancestors.contains(focusedRoot) {
            focusedRoot = .root
            updateBreadcrumbs(force: true)
        }
        let nextCollapsed = collapsed.subtracting(ancestors)
        if nextCollapsed != collapsed {
            collapsed = nextCollapsed
        }
        activeNode = node
        reloadActivePresentation()
        if presentation == .outline {
            outlineView.scrollToNode(node)
        } else {
            mindMapView.centerNode(node)
        }
    }

    // MARK: - Structural Edits & Undo

    func createTopic(parent: OverviewNodeID, after sibling: OverviewNodeID? = nil) {
        guard parent != .unassigned, !parent.isCard, commitTopicEditing() else { return }
        let parentID = parent.areaID
        let area = NoteOverview.Area(title: "", parentID: parentID)
        guard owner?.changeOverview({ state in
            if case .area(let id) = sibling,
               let idx = state.areas.firstIndex(where: { $0.id == id }) {
                state.areas.insert(area, at: idx + 1)
            } else {
                state.areas.append(area)
            }
        }) == true else { return }
        collapsed.remove(parent)
        let newNode = OverviewNodeID.area(area.id)
        activeNode = newNode
        reloadActivePresentation()
        beginTopicEdit(newNode, details: false)
    }

    func createSibling(of node: OverviewNodeID) {
        if case .card(let cardID) = node {
            owner?.createNoteInOverview(area: contentIndex.cards[cardID]?.areaID)
            return
        }
        let parent = node == focusedRoot ? focusedRoot : (contentIndex.tree.parents[node] ?? .root)
        createTopic(parent: parent == .unassigned ? .root : parent, after: node)
    }

    func canMove(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool {
        let tree = contentIndex.tree
        guard tree.parents[node] != nil,
              node != parent,
              !parent.isCard,
              parent == .root || tree.parents[parent] != nil else { return false }
        if node.isArea {
            return parent != .unassigned && !tree.ancestors(of: parent).contains(node)
        }
        return node.isCard
    }

    @discardableResult
    func move(
        _ node: OverviewNodeID,
        to parent: OverviewNodeID,
        at childIndex: Int? = nil,
        relativeTo target: OverviewNodeID? = nil,
        after: Bool = false
    ) -> Bool {
        guard canMove(node, to: parent), commitTopicEditing() else { return false }
        let parentID = parent.areaID
        let existingChildren = contentIndex.tree.children[parent, default: []]

        let resolvedTarget: OverviewNodeID?
        let resolvedAfter: Bool
        if let target {
            resolvedTarget = target
            resolvedAfter = after
        } else if let childIndex, childIndex >= 0 {
            let filtered = existingChildren.filter { $0 != node }
            if childIndex < filtered.count {
                resolvedTarget = filtered[childIndex]
                resolvedAfter = false
            } else {
                resolvedTarget = filtered.last
                resolvedAfter = true
            }
        } else {
            resolvedTarget = nil
            resolvedAfter = false
        }

        let success = owner?.changeOverview { state in
            switch node {
            case .area(let id):
                guard let index = state.areas.firstIndex(where: { $0.id == id }) else { return }
                var area = state.areas.remove(at: index)
                area.parentID = parentID
                area.mapPosition = nil
                if case .area(let targetID) = resolvedTarget,
                   let at = state.areas.firstIndex(where: { $0.id == targetID }) {
                    state.areas.insert(area, at: at + (resolvedAfter ? 1 : 0))
                } else {
                    state.areas.append(area)
                }
            case .card(let id):
                guard let index = state.cards.firstIndex(where: { $0.id == id }) else { return }
                var card = state.cards.remove(at: index)
                card.areaID = parentID
                card.mapPosition = nil
                if case .card(let targetID) = resolvedTarget,
                   let at = state.cards.firstIndex(where: { $0.id == targetID }) {
                    state.cards.insert(card, at: at + (resolvedAfter ? 1 : 0))
                } else {
                    state.cards.append(card)
                }
            default:
                break
            }
        } == true

        if success {
            collapsed.remove(parent)
            activeNode = node
            reloadActivePresentation()
            if presentation == .outline {
                outlineView.scrollToNode(node)
            } else {
                mindMapView.centerNode(node)
            }
        }
        return success
    }

    @discardableResult
    func changeIndent(_ node: OverviewNodeID, outward: Bool) -> Bool {
        let tree = contentIndex.tree
        guard node != focusedRoot, let parent = tree.parents[node] else { return false }
        let destination: OverviewNodeID
        if outward {
            guard parent != .root && parent != .unassigned else { return false }
            destination = tree.parents[parent] ?? .root
        } else {
            let siblings = tree.children[parent, default: []]
            guard let index = siblings.firstIndex(of: node),
                  let previous = siblings[..<index].last(where: \.isArea) else { return false }
            destination = previous
        }
        return move(node, to: destination, relativeTo: outward ? parent : nil, after: outward)
    }

    /// Safe removal from Overview ONLY (preserves disk Markdown files, reversible via Cmd+Z).
    func removeFromOverview(_ node: OverviewNodeID) {
        guard node != .root, node != .unassigned, commitTopicEditing() else { return }
        let tree = contentIndex.tree
        let parentNode = tree.parents[node] ?? .root
        if case .card(let cardID) = node {
            _ = owner?.changeOverview { $0.removeCard(cardID) }
        } else {
            let removed = Set([node] + tree.descendants(of: node))
            let cardIDs = Set(removed.compactMap(\.cardID))
            _ = owner?.changeOverview { state in
                state.areas.removeAll { removed.contains(.area($0.id)) }
                state.cards.removeAll { cardIDs.contains($0.id) }
                state.connections.removeAll { cardIDs.contains($0.from) || cardIDs.contains($0.to) }
            }
        }
        activeNode = parentNode
        reloadActivePresentation()
    }

    func recordChange(from previous: NoteOverview) {
        guard !replayingHistory else { return }
        let grouping = structuralUndo.groupingLevel == 0
        if grouping { structuralUndo.beginUndoGrouping() }
        structuralUndo.registerUndo(withTarget: self) { $0.restoreOverview(previous) }
        structuralUndo.setActionName("编辑总览")
        if grouping { structuralUndo.endUndoGrouping() }
    }

    func restoreOverview(_ snapshot: NoteOverview) {
        guard commitTopicEditing(), let previous = owner?.overviewState else { return }
        replayingHistory = true
        defer { replayingHistory = false }
        if owner?.changeOverview({ $0 = snapshot }) == true {
            structuralUndo.registerUndo(withTarget: self) { $0.restoreOverview(previous) }
            structuralUndo.setActionName("编辑总览")
        }
    }

    @objc func undo(_ sender: Any?) { structuralUndo.undo() }
    @objc func redo(_ sender: Any?) { structuralUndo.redo() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(undo(_:)) { return structuralUndo.canUndo }
        if menuItem.action == #selector(redo(_:)) { return structuralUndo.canRedo }
        return true
    }

    // MARK: - Single Lazy Inline Topic Editor (Commits Once on Blur/Enter)

    func beginTopicEdit(_ node: OverviewNodeID, details: Bool = false) {
        guard !node.isCard, node != .unassigned else { return }
        if topicEdit?.node == node && topicEdit?.details == details { return }
        guard commitTopicEditing() else { return }

        activeNode = node
        topicEdit = (node, details)

        let rawValue = details ? contentIndex.details(for: node) : contentIndex.rawTitle(for: node)
        mountTopicEditor(for: node, details: details, initialValue: rawValue)
    }

    private func mountTopicEditor(for node: OverviewNodeID, details: Bool, initialValue: String) {
        let targetHost: NSView
        let frame: NSRect
        if presentation == .outline {
            outlineView.updateSelectionAndEditing(activeNode: activeNode, editing: topicEdit)
            guard let rect = outlineView.editorFrame(for: node, details: details) else {
                topicEdit = nil
                return
            }
            targetHost = outlineView.outlineView
            frame = NSRect(x: rect.minX - 2, y: rect.minY - 2, width: max(120, rect.width + 4), height: max(24, rect.height + 4))
        } else {
            mindMapView.updateSelectionAndEditing(activeNode: activeNode, editingNode: node)
            guard let rect = mindMapView.editorFrame(for: node, details: details) else {
                topicEdit = nil
                return
            }
            targetHost = mindMapView.canvas
            frame = NSRect(x: rect.minX - 4, y: rect.minY - 2, width: max(140, rect.width + 16), height: max(26, rect.height + 4))
        }

        let isRoot = (node == focusedRoot)
        let font: NSFont
        let lineHeight: CGFloat
        if details {
            font = presentation == .outline ? OverviewMetrics.outlineDetailFont : OverviewMetrics.mapDetailFont
            lineHeight = presentation == .outline ? 19 : 18
        } else if presentation == .outline {
            font = isRoot ? OverviewMetrics.outlineRootTitleFont : OverviewMetrics.outlineTopicFont
            lineHeight = isRoot ? 38 : 22
        } else {
            let depth = mindMapView.mapLayout?.node(for: node)?.depth ?? 1
            font = depth == 0 ? OverviewMetrics.mapRootFont : (depth == 1 ? OverviewMetrics.mapBranchFont : OverviewMetrics.mapLeafFont)
            lineHeight = depth == 0 ? 28 : (depth == 1 ? 22 : 20)
        }

        let paragraph = OverviewMetrics.paragraphStyle(lineHeight: lineHeight)
        topicEditor.removeFromSuperview()
        topicEditor.frame = frame
        topicEditor.font = font
        topicEditor.textColor = details ? OverviewMetrics.secondaryText : OverviewMetrics.primaryText
        topicEditor.insertionPointColor = OverviewMetrics.primaryText
        topicEditor.defaultParagraphStyle = paragraph
        topicEditor.typingAttributes = [
            .font: font,
            .foregroundColor: topicEditor.textColor ?? OverviewMetrics.primaryText,
            .paragraphStyle: paragraph
        ]
        topicEditor.textContainer?.containerSize = NSSize(width: max(80, frame.width - 4), height: .greatestFiniteMagnitude)
        topicEditor.string = initialValue
        topicEditor.isHidden = false
        targetHost.addSubview(topicEditor)
        topicEditor.setSelectedRange(NSRange(location: (initialValue as NSString).length, length: 0))
        window?.makeFirstResponder(topicEditor)
        topicEditor.scrollToVisible(topicEditor.bounds)
    }

    @discardableResult
    func commitTopicEditing() -> Bool {
        guard let edit = topicEdit else { return true }
        guard !endingTopicEdit else { return true }
        endingTopicEdit = true
        defer { endingTopicEdit = false }

        topicEditor.unmarkText()
        let nextValue = topicEditor.string
        let previousValue = edit.details ? contentIndex.details(for: edit.node) : contentIndex.rawTitle(for: edit.node)

        topicEdit = nil
        topicEditor.isHidden = true
        topicEditor.removeFromSuperview()

        if nextValue != previousValue {
            _ = owner?.changeOverview { state in
                switch edit.node {
                case .root:
                    if edit.details { state.principles = nextValue } else { state.title = nextValue }
                case .area(let id):
                    guard let idx = state.areas.firstIndex(where: { $0.id == id }) else { return }
                    if edit.details { state.areas[idx].details = nextValue } else { state.areas[idx].title = nextValue }
                default:
                    break
                }
            }
        } else {
            if presentation == .outline {
                outlineView.updateSelectionAndEditing(activeNode: activeNode, editing: nil)
            } else {
                mindMapView.updateSelectionAndEditing(activeNode: activeNode, editingNode: nil)
            }
        }

        if window?.firstResponder === topicEditor {
            focusFirstResponder()
        }
        return true
    }

    func textDidChange(_ notification: Notification) {
        guard notification.object as AnyObject? === topicEditor,
              let layoutManager = topicEditor.layoutManager,
              let container = topicEditor.textContainer else { return }
        layoutManager.ensureLayout(for: container)
        let used = layoutManager.usedRect(for: container)
        let neededHeight = ceil(max(26, used.height + 6))
        if abs(topicEditor.frame.height - neededHeight) > 2 {
            var frame = topicEditor.frame
            frame.size.height = neededHeight
            topicEditor.frame = frame
        }
    }

    func textDidEndEditing(_ notification: Notification) {
        if notification.object as AnyObject? === topicEditor {
            _ = commitTopicEditing()
        }
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard textView === topicEditor, let edit = topicEdit else { return false }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            _ = commitTopicEditing()
            focusFirstResponder()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)), !edit.details {
            guard commitTopicEditing() else { return true }
            createSibling(of: edit.node)
            return true
        }
        if commandSelector == #selector(NSResponder.insertTab(_:)) ||
            commandSelector == #selector(NSResponder.insertBacktab(_:)) {
            guard commitTopicEditing() else { return true }
            if presentation == .mindMap && commandSelector == #selector(NSResponder.insertTab(_:)) {
                createTopic(parent: edit.node)
            } else {
                _ = changeIndent(edit.node, outward: commandSelector == #selector(NSResponder.insertBacktab(_:)))
                beginTopicEdit(edit.node, details: edit.details)
            }
            return true
        }
        return false
    }

    // MARK: - Keyboard Handling

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard topicEdit == nil,
              let responder = window?.firstResponder as? NSView,
              responder === self || responder.isDescendant(of: self),
              event.modifierFlags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        return handleKey(event) || super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if !handleKey(event) { super.keyDown(with: event) }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let text = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.modifierFlags.contains(.command) {
            if text == "z" {
                event.modifierFlags.contains(.shift) ? structuralUndo.redo() : structuralUndo.undo()
                return true
            }
            if presentation == .mindMap && ["+", "=", "-", "0"].contains(text) {
                if text == "0" {
                    mindMapView.setZoom(1.0)
                    mindMapView.centerRoot()
                } else {
                    mindMapView.changeZoom(by: text == "-" ? -0.15 : 0.15)
                }
                return true
            }
            return false
        }
        if !event.modifierFlags.intersection([.option, .control]).isEmpty { return false }

        let node = activeNode ?? focusedRoot
        switch event.keyCode {
        case 36, 76: // Return / Enter
            if case .card(let cardID) = node {
                owner?.openOverviewCard(cardID)
            } else {
                createSibling(of: node)
            }
            return true
        case 48: // Tab / Shift-Tab
            if event.modifierFlags.contains(.shift) {
                _ = changeIndent(node, outward: true)
            } else if presentation == .outline {
                _ = changeIndent(node, outward: false)
            } else if case .card(let cardID) = node {
                owner?.openOverviewCard(cardID)
            } else {
                createTopic(parent: node)
            }
            return true
        case 51, 117: // Delete / Forward Delete -> safe remove from overview only (undoable!)
            removeFromOverview(node)
            return true
        case 53: // Escape -> step back to parent/root when focused in a subtopic
            if focusedRoot != .root {
                focus(contentIndex.tree.parents[focusedRoot] ?? .root)
                return true
            }
            return false
        case 123, 124: // Left / Right
            let forward = event.keyCode == 124
            let tree = contentIndex.tree
            if forward {
                if collapsed.contains(node) {
                    toggleBranch(node)
                } else if let firstChild = tree.children[node]?.first {
                    _ = select(firstChild)
                    revealSelectionInViewport()
                }
            } else {
                if !collapsed.contains(node), tree.children[node]?.isEmpty == false, node != focusedRoot {
                    toggleBranch(node)
                } else if let parent = tree.parents[node], node != focusedRoot {
                    _ = select(parent)
                    revealSelectionInViewport()
                }
            }
            return true
        case 125, 126: // Down / Up
            let order = presentation == .outline ? outlineView.visibleNodeOrder() : (mindMapView.mapLayout?.order ?? [])
            guard let idx = order.firstIndex(of: node) else {
                if let first = order.first {
                    _ = select(first)
                    revealSelectionInViewport()
                }
                return true
            }
            let next = idx + (event.keyCode == 125 ? 1 : -1)
            if order.indices.contains(next) {
                _ = select(order[next])
                revealSelectionInViewport()
            }
            return true
        default:
            let isPrintableText = !text.isEmpty && text.unicodeScalars.allSatisfy { scalar in
                !CharacterSet.controlCharacters.contains(scalar)
                    && !(0xF700...0xF8FF).contains(scalar.value)
            }
            if isPrintableText, !node.isCard, node != .unassigned {
                beginTopicEdit(node, details: false)
                topicEditor.setSelectedRange(NSRange(location: 0, length: (topicEditor.string as NSString).length))
                topicEditor.insertText(event.characters ?? "", replacementRange: topicEditor.selectedRange())
                return true
            }
            return false
        }
    }

    private func revealSelectionInViewport() {
        guard let activeNode else { return }
        if presentation == .outline {
            outlineView.scrollToNode(activeNode)
        } else {
            mindMapView.centerNode(activeNode)
        }
    }

    // MARK: - Menus

    func showSettingsMenu() {
        let menu = makeSettingsMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: moreButton.bounds.maxY + 4), in: moreButton)
    }

    func makeSettingsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if presentation == .mindMap {
            let structure = NSMenuItem(title: "导图结构", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for (choice, label) in [
                (OverviewMapStructure.balanced, "思维导图 · 左右展开"),
                (.right, "逻辑图 · 向右展开")
            ] {
                let item = OverviewMenuItem(label) { [weak self] in self?.setStructure(choice) }
                item.state = mapStructure == choice ? .on : .off
                sub.addItem(item)
            }
            structure.submenu = sub
            menu.addItem(structure)
            menu.addItem(.separator())
        }
        menu.addItem(OverviewMenuItem("展开全部") { [weak self] in
            guard let self else { return }
            self.collapsed.removeAll()
            self.reloadActivePresentation()
        })
        menu.addItem(OverviewMenuItem("折叠全部") { [weak self] in
            guard let self, self.commitTopicEditing() else { return }
            self.collapsed = Set(self.contentIndex.tree.children.keys.filter { $0 != self.focusedRoot })
            self.reloadActivePresentation()
        })
        if focusedRoot != .root {
            menu.addItem(OverviewMenuItem("返回总览") { [weak self] in self?.focus(.root) })
        }
        menu.addItem(.separator())
        let undo = OverviewMenuItem("撤销") { [weak self] in self?.structuralUndo.undo() }
        undo.isEnabled = structuralUndo.canUndo
        menu.addItem(undo)
        let redo = OverviewMenuItem("重做") { [weak self] in self?.structuralUndo.redo() }
        redo.isEnabled = structuralUndo.canRedo
        menu.addItem(redo)
        return menu
    }

    func makeContextMenu(for node: OverviewNodeID?) -> NSMenu {
        guard let node else {
            let menu = NSMenu()
            menu.addItem(OverviewMenuItem("添加主题") { [weak self] in
                guard let self else { return }
                self.createTopic(parent: self.focusedRoot == .unassigned ? .root : self.focusedRoot)
            })
            menu.addItem(OverviewMenuItem("新建笔记") { [weak self, weak owner] in
                owner?.createNoteInOverview(area: self?.focusedRoot.areaID)
            })
            menu.addItem(OverviewMenuItem("关联已有笔记…") { [weak self, weak owner] in
                owner?.pickOverviewNote(area: self?.focusedRoot.areaID)
            })
            if presentation == .mindMap {
                menu.addItem(.separator())
                menu.addItem(OverviewMenuItem("回到中心主题") { [weak self] in self?.mindMapView.centerRoot() })
                menu.addItem(OverviewMenuItem("适应全部内容") { [weak self] in self?.mindMapView.fitToWindow() })
            }
            return menu
        }

        if case .card(let cardID) = node {
            return owner?.makeOverviewCardContextMenu(cardID) ?? NSMenu()
        }

        let menu = NSMenu()
        menu.autoenablesItems = false
        if node != .unassigned {
            menu.addItem(OverviewMenuItem("编辑主题") { [weak self] in self?.beginTopicEdit(node, details: false) })
            menu.addItem(OverviewMenuItem("编辑描述") { [weak self] in self?.beginTopicEdit(node, details: true) })
            menu.addItem(OverviewMenuItem("添加子主题") { [weak self] in self?.createTopic(parent: node) })
            if node != focusedRoot {
                menu.addItem(OverviewMenuItem("添加同级主题") { [weak self] in self?.createSibling(of: node) })
            }
        }
        menu.addItem(OverviewMenuItem("新建笔记") { [weak owner] in
            owner?.createNoteInOverview(area: node.areaID)
        })
        menu.addItem(OverviewMenuItem("关联已有笔记…") { [weak owner] in
            owner?.pickOverviewNote(area: node.areaID)
        })

        if node != focusedRoot {
            menu.addItem(.separator())
            menu.addItem(OverviewMenuItem("进入主题") { [weak self] in self?.focus(node) })
            if (contentIndex.tree.directChildCounts[node] ?? 0) > 0 {
                menu.addItem(OverviewMenuItem(collapsed.contains(node) ? "展开主题" : "折叠主题") { [weak self] in
                    self?.toggleBranch(node)
                })
            }
            if node != .unassigned {
                menu.addItem(.separator())
                let hasCards = contentIndex.tree.containsCard(in: node)
                let title = hasCards ? "删除主题…" : "删除主题"
                menu.addItem(OverviewMenuItem(title) { [weak owner] in
                    owner?.confirmDeleteOverviewTopic(node)
                })
            }
        }
        return menu
    }

    // MARK: - OverviewOutlineViewDelegate

    func outlineSelectNode(_ node: OverviewNodeID) { _ = select(node) }
    func outlineBeginTopicEdit(_ node: OverviewNodeID, details: Bool) { beginTopicEdit(node, details: details) }
    func outlineFocusNode(_ node: OverviewNodeID) { focus(node) }
    func outlineOpenCard(_ cardID: UUID) { owner?.openOverviewCard(cardID) }
    func outlineToggleBranch(_ node: OverviewNodeID) { toggleBranch(node) }
    func outlineCreateChild(of node: OverviewNodeID) { createTopic(parent: node) }
    func outlineRemoveFromOverview(_ node: OverviewNodeID) { removeFromOverview(node) }
    func outlineMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID, at index: Int?) -> Bool {
        move(node, to: parent, at: index)
    }
    func outlineCanMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool {
        canMove(node, to: parent)
    }
    func outlineContextMenu(for node: OverviewNodeID) -> NSMenu? { makeContextMenu(for: node) }
    func outlineHandleKeyDown(_ event: NSEvent) -> Bool { handleKey(event) }

    // MARK: - OverviewMindMapViewDelegate

    func mindMapSelectNode(_ node: OverviewNodeID?) { _ = select(node) }
    func mindMapBeginTopicEdit(_ node: OverviewNodeID, details: Bool) { beginTopicEdit(node, details: details) }
    func mindMapOpenCard(_ cardID: UUID) { owner?.openOverviewCard(cardID) }
    func mindMapToggleBranch(_ node: OverviewNodeID) { toggleBranch(node) }
    func mindMapCreateChild(of node: OverviewNodeID) { createTopic(parent: node) }
    func mindMapMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool { move(node, to: parent) }
    func mindMapCanMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool { canMove(node, to: parent) }
    func mindMapContextMenu(for node: OverviewNodeID?) -> NSMenu? { makeContextMenu(for: node) }
    func mindMapHandleKeyDown(_ event: NSEvent) -> Bool { handleKey(event) }

    // MARK: - Helpers

    func nodeTitle(_ node: OverviewNodeID) -> String { contentIndex.displayTitle(for: node) }
    func rawNodeTitle(_ node: OverviewNodeID) -> String { contentIndex.rawTitle(for: node) }
    func nodeDetails(_ node: OverviewNodeID) -> String { contentIndex.details(for: node) }
}
