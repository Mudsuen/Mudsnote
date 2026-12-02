import AppKit
import MudsnoteCore

@MainActor
protocol OverviewOutlineViewDelegate: AnyObject {
    func outlineSelectNode(_ node: OverviewNodeID)
    func outlineBeginTopicEdit(_ node: OverviewNodeID, details: Bool)
    func outlineFocusNode(_ node: OverviewNodeID)
    func outlineOpenCard(_ cardID: UUID)
    func outlineToggleBranch(_ node: OverviewNodeID)
    func outlineCreateChild(of node: OverviewNodeID)
    func outlineRemoveFromOverview(_ node: OverviewNodeID)
    func outlineMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID, at index: Int?) -> Bool
    func outlineCanMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool
    func outlineContextMenu(for node: OverviewNodeID) -> NSMenu?
    func outlineHandleKeyDown(_ event: NSEvent) -> Bool
}

struct OverviewFlatRow {
    let node: OverviewNodeID
    let isRootHeader: Bool
    let depth: Int
    let hasChildren: Bool
    let isCollapsed: Bool
    let parent: OverviewNodeID?
    let childIndexInParent: Int
}

@MainActor
final class OverviewOutlineTableView: NSTableView {
    var onHoverRowChanged: ((Int, Int) -> Void)?
    var onKeyDown: ((NSEvent) -> Bool)?
    var onContextMenu: ((Int) -> NSMenu?)?
    private(set) var hoveredRow: Int = -1
    private var hoverTrackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        updateHoveredRow(row(at: point))
    }

    override func mouseEntered(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        updateHoveredRow(row(at: point))
    }

    override func mouseExited(with event: NSEvent) {
        updateHoveredRow(-1)
    }

    func updateHoveredRow(_ nextRow: Int) {
        guard hoveredRow != nextRow else { return }
        let previous = hoveredRow
        hoveredRow = nextRow
        onHoverRowChanged?(previous, nextRow)
    }

    override func keyDown(with event: NSEvent) {
        if onKeyDown?(event) == true { return }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let targetRow = row(at: point)
        guard targetRow >= 0 else { return nil }
        return onContextMenu?(targetRow)
    }
}

@MainActor
private final class OverviewOutlineRootCellView: NSTableCellView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("OverviewOutlineRootCell")
    override var isFlipped: Bool { true }

    let titleLabel = NSTextField(wrappingLabelWithString: "")
    let detailLabel = NSTextField(wrappingLabelWithString: "")
    var onTitleClick: (() -> Void)?
    var onDetailClick: (() -> Void)?
    private(set) var titleRect: NSRect = .zero
    private(set) var detailRect: NSRect = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        titleLabel.font = OverviewMetrics.outlineRootTitleFont
        titleLabel.textColor = OverviewMetrics.primaryText
        titleLabel.maximumNumberOfLines = 0
        titleLabel.lineBreakMode = .byWordWrapping
        detailLabel.font = OverviewMetrics.outlineDetailFont
        detailLabel.textColor = OverviewMetrics.secondaryText
        detailLabel.maximumNumberOfLines = 0
        detailLabel.lineBreakMode = .byWordWrapping
        addSubview(titleLabel)
        addSubview(detailLabel)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, details: String, isEditingTitle: Bool, isEditingDetails: Bool) {
        if titleLabel.stringValue != title { titleLabel.stringValue = title }
        titleLabel.isHidden = isEditingTitle
        if detailLabel.stringValue != details { detailLabel.stringValue = details }
        detailLabel.isHidden = details.isEmpty || isEditingDetails
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let colWidth = OverviewOutlineView.columnWidth(for: bounds.width)
        let colX = OverviewOutlineView.columnOriginX(for: bounds.width, columnWidth: colWidth)
        let titleSize = OverviewMetrics.measureText(
            titleLabel.stringValue,
            maxWidth: colWidth,
            font: OverviewMetrics.outlineRootTitleFont,
            lineHeight: 38
        )
        titleRect = NSRect(x: colX, y: 12, width: colWidth, height: max(38, titleSize.height))
        titleLabel.frame = titleRect

        if !detailLabel.stringValue.isEmpty {
            let detailSize = OverviewMetrics.measureText(
                detailLabel.stringValue,
                maxWidth: colWidth,
                font: OverviewMetrics.outlineDetailFont,
                lineHeight: 20
            )
            detailRect = NSRect(x: colX, y: titleRect.maxY + 4, width: colWidth, height: max(20, detailSize.height))
            detailLabel.frame = detailRect
        } else {
            detailRect = NSRect(x: colX, y: titleRect.maxY + 4, width: colWidth, height: 20)
            detailLabel.frame = .zero
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !detailLabel.isHidden, detailRect.contains(point) {
            onDetailClick?()
            return
        }
        if titleRect.contains(point) {
            onTitleClick?()
            return
        }
        super.mouseDown(with: event)
    }
}

@MainActor
private final class OverviewOutlineRowCellView: NSTableCellView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("OverviewOutlineRowCell")
    static let indentStep: CGFloat = 24
    static let chevronWidth: CGFloat = 16
    static let iconX: CGFloat = 16
    static let iconSize: CGFloat = 18
    static let textLeading: CGFloat = 38
    static let guideCenterX: CGFloat = 25

    override var isFlipped: Bool { true }

    let foldButton = NSButton()
    let iconButton = NSButton()
    let titleLabel = NSTextField(wrappingLabelWithString: "")
    let detailLabel = NSTextField(wrappingLabelWithString: "")
    let addChildButton = NSButton()
    let removeButton = NSButton()
    let moreButton = NSButton()

    private(set) var node: OverviewNodeID = .root
    private(set) var depth: Int = 0
    private(set) var isCard: Bool = false
    private(set) var isMissingFile: Bool = false
    private(set) var hasChildren: Bool = false
    private(set) var isCollapsed: Bool = false
    private(set) var allowsChild: Bool = false
    private(set) var allowsRemove: Bool = false
    private(set) var isRowHovered: Bool = false
    private(set) var isRowSelected: Bool = false
    private(set) var isEditingTitle: Bool = false
    private(set) var isEditingDetail: Bool = false

    private(set) var titleRect: NSRect = .zero
    private(set) var detailRect: NSRect = .zero
    private var lastIconToolTip: String = ""

    var onFold: (() -> Void)?
    var onIconClick: (() -> Void)?
    var onTitleClick: (() -> Void)?
    var onTitleDoubleClick: (() -> Void)?
    var onDetailClick: (() -> Void)?
    var onAddChild: (() -> Void)?
    var onRemove: (() -> Void)?
    var onMore: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        for button in [foldButton, iconButton, addChildButton, removeButton, moreButton] {
            button.isBordered = false
            button.title = ""
            button.imagePosition = .imageOnly
            button.target = self
        }
        foldButton.action = #selector(foldPressed)
        iconButton.action = #selector(iconPressed)
        addChildButton.action = #selector(addChildPressed)
        removeButton.action = #selector(removePressed)
        moreButton.action = #selector(morePressed)

        addChildButton.image = OverviewMetrics.symbol("plus", pointSize: 11, weight: .medium)
        addChildButton.contentTintColor = OverviewMetrics.secondaryText
        addChildButton.toolTip = "添加子主题"
        addChildButton.setAccessibilityLabel("添加子主题")

        removeButton.image = OverviewMetrics.symbol("xmark", pointSize: 10.5, weight: .medium)
        removeButton.contentTintColor = OverviewMetrics.secondaryText
        removeButton.toolTip = "从总览移出"
        removeButton.setAccessibilityLabel("从总览移出")

        moreButton.image = OverviewMetrics.symbol("ellipsis", pointSize: 11.5, weight: .medium)
        moreButton.contentTintColor = OverviewMetrics.secondaryText
        moreButton.toolTip = "更多操作"
        moreButton.setAccessibilityLabel("更多操作")

        titleLabel.font = OverviewMetrics.outlineTopicFont
        titleLabel.maximumNumberOfLines = 0
        titleLabel.lineBreakMode = .byWordWrapping

        detailLabel.font = OverviewMetrics.outlineDetailFont
        detailLabel.textColor = OverviewMetrics.secondaryText
        detailLabel.maximumNumberOfLines = 0
        detailLabel.lineBreakMode = .byWordWrapping

        [foldButton, iconButton, titleLabel, detailLabel, addChildButton, removeButton, moreButton].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func foldPressed() { onFold?() }
    @objc private func iconPressed() { onIconClick?() }
    @objc private func addChildPressed() { onAddChild?() }
    @objc private func removePressed() { onRemove?() }
    @objc private func morePressed() { onMore?() }

    func configure(
        node: OverviewNodeID,
        depth: Int,
        title: String,
        details: String,
        hasChildren: Bool,
        isCollapsed: Bool,
        isMissingFile: Bool,
        hovered: Bool,
        selected: Bool,
        isEditingTitle: Bool,
        isEditingDetail: Bool
    ) {
        self.node = node
        self.depth = depth
        self.isCard = node.isCard
        self.isMissingFile = isMissingFile
        self.hasChildren = hasChildren
        self.isCollapsed = isCollapsed
        self.allowsChild = !node.isCard && node != .unassigned
        self.allowsRemove = node.isArea || node.isCard
        self.isRowHovered = hovered
        self.isRowSelected = selected
        self.isEditingTitle = isEditingTitle
        self.isEditingDetail = isEditingDetail

        let displayTitle = isMissingFile ? "\(title)（文件未找到）" : title
        if titleLabel.stringValue != displayTitle {
            titleLabel.stringValue = displayTitle
        }
        titleLabel.textColor = isMissingFile ? OverviewMetrics.tertiaryText : OverviewMetrics.primaryText
        titleLabel.isHidden = isEditingTitle

        if detailLabel.stringValue != details {
            detailLabel.stringValue = details
        }
        detailLabel.isHidden = details.isEmpty || isEditingDetail

        if hasChildren {
            let symbolName = isCollapsed ? "chevron.right" : "chevron.down"
            foldButton.image = OverviewMetrics.symbol(symbolName, pointSize: 9, weight: .semibold)
            foldButton.contentTintColor = OverviewMetrics.secondaryText
            foldButton.setAccessibilityLabel(isCollapsed ? "展开主题" : "折叠主题")
        }

        let nextTip: String
        if isCard {
            iconButton.image = OverviewMetrics.symbol("doc.text", pointSize: 12, weight: .regular)
            iconButton.contentTintColor = isMissingFile ? OverviewMetrics.tertiaryText : OverviewMetrics.secondaryText
            nextTip = "打开笔记"
            iconButton.setAccessibilityLabel("打开笔记 \(title)")
        } else {
            iconButton.image = nil
            nextTip = node == .unassigned ? "进入未归属" : "进入「\(title)」"
            iconButton.setAccessibilityLabel("进入主题 \(title)")
        }
        if lastIconToolTip != nextTip {
            lastIconToolTip = nextTip
            iconButton.toolTip = nextTip
        }

        syncVisibility()
        needsLayout = true
        needsDisplay = true
    }

    func setHoverState(_ hovered: Bool) {
        guard isRowHovered != hovered else { return }
        isRowHovered = hovered
        syncVisibility()
        needsLayout = true
        needsDisplay = true
    }

    func setSelectionState(_ selected: Bool) {
        guard isRowSelected != selected else { return }
        isRowSelected = selected
        syncVisibility()
        needsDisplay = true
    }

    private func syncVisibility() {
        foldButton.isHidden = !hasChildren || (!isCollapsed && !isRowHovered && !isRowSelected)
        let showActions = (isRowHovered || isRowSelected) && !isEditingTitle && !isEditingDetail
        moreButton.isHidden = !showActions
        removeButton.isHidden = !showActions || !allowsRemove
        addChildButton.isHidden = !showActions || !allowsChild
    }

    override func layout() {
        super.layout()
        let colWidth = OverviewOutlineView.columnWidth(for: bounds.width)
        let colX = OverviewOutlineView.columnOriginX(for: bounds.width, columnWidth: colWidth)
        let indent = CGFloat(depth) * Self.indentStep
        let rowStartX = colX + indent
        let rowEndX = colX + colWidth

        let firstLineMidY: CGFloat = 15
        foldButton.frame = NSRect(x: rowStartX, y: firstLineMidY - 8, width: Self.chevronWidth, height: 16)
        iconButton.frame = NSRect(x: rowStartX + Self.iconX, y: firstLineMidY - 9, width: Self.iconSize, height: Self.iconSize)

        var trailingX = rowEndX
        moreButton.frame = NSRect(x: trailingX - 22, y: firstLineMidY - 11, width: 22, height: 22)
        trailingX -= 22
        if allowsRemove {
            removeButton.frame = NSRect(x: trailingX - 22, y: firstLineMidY - 11, width: 22, height: 22)
            trailingX -= 22
        } else {
            removeButton.frame = .zero
        }
        if allowsChild {
            addChildButton.frame = NSRect(x: trailingX - 22, y: firstLineMidY - 11, width: 22, height: 22)
            trailingX -= 22
        } else {
            addChildButton.frame = .zero
        }

        let textX = rowStartX + Self.textLeading
        let reserveTrailing: CGFloat = (isRowHovered || isRowSelected) ? (rowEndX - trailingX + 6) : 0
        let textWidth = max(80, rowEndX - textX - reserveTrailing)
        let fullTextWidth = max(80, rowEndX - textX)

        let titleSize = OverviewMetrics.measureText(
            titleLabel.stringValue,
            maxWidth: fullTextWidth,
            font: OverviewMetrics.outlineTopicFont,
            lineHeight: 22
        )
        titleRect = NSRect(x: textX, y: 4, width: textWidth, height: max(22, titleSize.height))
        titleLabel.frame = titleRect

        if !detailLabel.stringValue.isEmpty {
            let detailSize = OverviewMetrics.measureText(
                detailLabel.stringValue,
                maxWidth: fullTextWidth,
                font: OverviewMetrics.outlineDetailFont,
                lineHeight: 19
            )
            detailRect = NSRect(x: textX, y: titleRect.maxY + 2, width: fullTextWidth, height: max(19, detailSize.height))
            detailLabel.frame = detailRect
        } else {
            detailRect = NSRect(x: textX, y: titleRect.maxY + 2, width: fullTextWidth, height: 19)
            detailLabel.frame = .zero
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let colWidth = OverviewOutlineView.columnWidth(for: bounds.width)
        let colX = OverviewOutlineView.columnOriginX(for: bounds.width, columnWidth: colWidth)
        let indent = CGFloat(depth) * Self.indentStep
        let rowStartX = colX + indent
        let rowEndX = colX + colWidth

        if isRowSelected {
            OverviewMetrics.selectionFill.setFill()
            NSBezierPath(
                roundedRect: NSRect(x: rowStartX - 4, y: 1, width: max(40, rowEndX - rowStartX + 8), height: bounds.height - 2),
                xRadius: 6,
                yRadius: 6
            ).fill()
        } else if isRowHovered {
            OverviewMetrics.hoverFill.withAlphaComponent(0.65).setFill()
            NSBezierPath(
                roundedRect: NSRect(x: rowStartX - 4, y: 1, width: max(40, rowEndX - rowStartX + 8), height: bounds.height - 2),
                xRadius: 6,
                yRadius: 6
            ).fill()
        }

        if depth > 0 {
            OverviewMetrics.guideLine.setFill()
            for level in 0..<depth {
                let guideX = colX + CGFloat(level) * Self.indentStep + Self.guideCenterX - 0.5
                NSRect(x: guideX, y: 0, width: 1, height: bounds.height).fill()
            }
        }

        if !isCard {
            let dotRect = iconButton.frame
            let cx = dotRect.midX
            let cy = dotRect.midY
            if isRowHovered || isCollapsed {
                NSColor.labelColor.withAlphaComponent(isCollapsed ? 0.12 : 0.08).setFill()
                NSBezierPath(ovalIn: NSRect(x: cx - 6.5, y: cy - 6.5, width: 13, height: 13)).fill()
            }
            (isRowHovered || isRowSelected ? OverviewMetrics.primaryText : OverviewMetrics.bulletDot).setFill()
            NSBezierPath(ovalIn: NSRect(x: cx - 2.75, y: cy - 2.75, width: 5.5, height: 5.5)).fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !detailLabel.isHidden, detailRect.contains(point), !isCard, node != .unassigned {
            onDetailClick?()
            return
        }
        if titleRect.contains(point) {
            if isCard {
                if event.clickCount >= 2 {
                    onTitleDoubleClick?()
                } else {
                    super.mouseDown(with: event)
                }
            } else if node == .unassigned {
                onIconClick?()
            } else {
                onTitleClick?()
            }
            return
        }
        super.mouseDown(with: event)
    }
}

/// Flat virtualized NSTableView-based outliner:
/// Flattens the visible tree in a single O(N) DFS (<0.2ms for 2,000 nodes), avoiding NSOutlineView's O(N^2) expandItem cost.
/// AppKit instantiates ONLY the ~25 visible rows regardless of total overview size.
@MainActor
final class OverviewOutlineView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    static let dragPasteboardType = NSPasteboard.PasteboardType("local.codex.mudsnote.overview-node")
    override var isFlipped: Bool { true }

    weak var delegate: OverviewOutlineViewDelegate?
    let scrollView = NSScrollView()
    let outlineView = OverviewOutlineTableView()

    private var index = OverviewContentIndex(NoteOverview())
    private var focusedRoot: OverviewNodeID = .root
    private var collapsed = Set<OverviewNodeID>()
    private var activeNode: OverviewNodeID?
    private var editingState: (node: OverviewNodeID, details: Bool)?

    private var flatRows: [OverviewFlatRow] = []
    private var rowIndexByNode: [OverviewNodeID: Int] = [:]
    private var isSyncingState = false
    private var lastColumnWidth: CGFloat = 0

    static func columnWidth(for viewWidth: CGFloat) -> CGFloat {
        min(840, max(240, viewWidth - 64))
    }

    static func columnOriginX(for viewWidth: CGFloat, columnWidth: CGFloat) -> CGFloat {
        max(16, floor((viewWidth - columnWidth) / 2))
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("OutlineColumn"))
        column.resizingMask = .autoresizingMask
        outlineView.addTableColumn(column)
        outlineView.headerView = nil
        outlineView.intercellSpacing = NSSize(width: 0, height: 2)
        outlineView.backgroundColor = .clear
        outlineView.selectionHighlightStyle = .none
        outlineView.rowSizeStyle = .custom
        outlineView.allowsMultipleSelection = false
        outlineView.allowsEmptySelection = true
        outlineView.usesAutomaticRowHeights = false
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.registerForDraggedTypes([Self.dragPasteboardType])
        outlineView.setDraggingSourceOperationMask(.move, forLocal: true)
        outlineView.doubleAction = #selector(outlineDoubleClicked)
        outlineView.target = self

        outlineView.onHoverRowChanged = { [weak self] previous, next in
            self?.updateHoverRow(previous: previous, next: next)
        }
        outlineView.onKeyDown = { [weak self] event in
            self?.delegate?.outlineHandleKeyDown(event) ?? false
        }
        outlineView.onContextMenu = { [weak self] row in
            guard let self, self.flatRows.indices.contains(row) else { return nil }
            return self.delegate?.outlineContextMenu(for: self.flatRows[row].node)
        }

        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        addSubview(scrollView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        let nextColWidth = Self.columnWidth(for: bounds.width)
        if abs(nextColWidth - lastColumnWidth) > 2, outlineView.numberOfRows > 0 {
            lastColumnWidth = nextColWidth
            outlineView.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<outlineView.numberOfRows))
        }
    }

    func reload(
        index: OverviewContentIndex,
        focusedRoot: OverviewNodeID,
        collapsed: Set<OverviewNodeID>,
        activeNode: OverviewNodeID?,
        editing: (node: OverviewNodeID, details: Bool)?
    ) {
        self.index = index
        self.focusedRoot = focusedRoot
        self.collapsed = collapsed
        self.activeNode = activeNode
        self.editingState = editing

        let previousScrollOrigin = scrollView.contentView.bounds.origin
        rebuildFlatRows()

        isSyncingState = true
        outlineView.reloadData()
        syncSelection(to: activeNode)
        isSyncingState = false

        lastColumnWidth = Self.columnWidth(for: bounds.width)
        let maxScrollY = max(0, outlineView.frame.height - scrollView.contentView.bounds.height)
        if previousScrollOrigin.y > 0 {
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(previousScrollOrigin.y, maxScrollY)))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    func updateSelectionAndEditing(
        activeNode: OverviewNodeID?,
        editing: (node: OverviewNodeID, details: Bool)?
    ) {
        let previousActive = self.activeNode
        let previousEdit = self.editingState
        self.activeNode = activeNode
        self.editingState = editing

        isSyncingState = true
        syncSelection(to: activeNode)
        isSyncingState = false

        var affectedNodes = Set<OverviewNodeID>()
        if let previousActive { affectedNodes.insert(previousActive) }
        if let activeNode { affectedNodes.insert(activeNode) }
        if let previousEdit { affectedNodes.insert(previousEdit.node) }
        if let editing { affectedNodes.insert(editing.node) }

        for node in affectedNodes {
            refreshVisibleRow(for: node)
        }
    }

    func syncCollapseState(_ collapsed: Set<OverviewNodeID>, toggledNode: OverviewNodeID) {
        reload(
            index: index,
            focusedRoot: focusedRoot,
            collapsed: collapsed,
            activeNode: activeNode,
            editing: editingState
        )
    }

    func scrollToNode(_ node: OverviewNodeID) {
        guard let row = rowIndexByNode[node] else { return }
        outlineView.scrollRowToVisible(row)
    }

    func scrollToTop() {
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func editorFrame(for node: OverviewNodeID, details: Bool) -> NSRect? {
        guard let targetRow = rowIndexByNode[node] else { return nil }
        outlineView.scrollRowToVisible(targetRow)
        guard let cell = outlineView.view(atColumn: 0, row: targetRow, makeIfNecessary: true) else { return nil }
        cell.layoutSubtreeIfNeeded()
        if let rootCell = cell as? OverviewOutlineRootCellView {
            let local = details ? rootCell.detailRect : rootCell.titleRect
            return outlineView.convert(local, from: rootCell)
        }
        if let rowCell = cell as? OverviewOutlineRowCellView {
            let local = details ? rowCell.detailRect : rowCell.titleRect
            return outlineView.convert(local, from: rowCell)
        }
        return nil
    }

    func visibleNodeOrder() -> [OverviewNodeID] {
        flatRows.map(\.node)
    }

    private func rebuildFlatRows() {
        var rows: [OverviewFlatRow] = []
        rows.reserveCapacity(index.areas.count + index.cards.count + 2)
        var lookup: [OverviewNodeID: Int] = [:]
        lookup.reserveCapacity(index.areas.count + index.cards.count + 2)

        rows.append(OverviewFlatRow(
            node: focusedRoot,
            isRootHeader: true,
            depth: 0,
            hasChildren: (index.tree.directChildCounts[focusedRoot] ?? 0) > 0,
            isCollapsed: false,
            parent: nil,
            childIndexInParent: 0
        ))
        lookup[focusedRoot] = 0

        let tree = index.tree
        func visitChildren(of parent: OverviewNodeID, depth: Int) {
            let children = tree.children[parent, default: []]
            for (childIdx, child) in children.enumerated() {
                let childCount = tree.directChildCounts[child] ?? 0
                let isFolded = collapsed.contains(child)
                lookup[child] = rows.count
                rows.append(OverviewFlatRow(
                    node: child,
                    isRootHeader: false,
                    depth: depth,
                    hasChildren: childCount > 0,
                    isCollapsed: isFolded,
                    parent: parent,
                    childIndexInParent: childIdx
                ))
                if childCount > 0 && !isFolded {
                    visitChildren(of: child, depth: depth + 1)
                }
            }
        }
        visitChildren(of: focusedRoot, depth: 0)

        flatRows = rows
        rowIndexByNode = lookup
    }

    private func syncSelection(to node: OverviewNodeID?) {
        if let node, let row = rowIndexByNode[node] {
            outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            return
        }
        outlineView.deselectAll(nil)
    }

    private func refreshVisibleRow(for node: OverviewNodeID) {
        guard let targetRow = rowIndexByNode[node],
              flatRows.indices.contains(targetRow),
              let cell = outlineView.view(atColumn: 0, row: targetRow, makeIfNecessary: false) else { return }
        let rowModel = flatRows[targetRow]
        if let rootCell = cell as? OverviewOutlineRootCellView {
            rootCell.configure(
                title: index.displayTitle(for: focusedRoot),
                details: index.details(for: focusedRoot),
                isEditingTitle: editingState?.node == focusedRoot && editingState?.details == false,
                isEditingDetails: editingState?.node == focusedRoot && editingState?.details == true
            )
        } else if let rowCell = cell as? OverviewOutlineRowCellView {
            rowCell.configure(
                node: rowModel.node,
                depth: rowModel.depth,
                title: index.displayTitle(for: rowModel.node),
                details: index.details(for: rowModel.node),
                hasChildren: rowModel.hasChildren,
                isCollapsed: rowModel.isCollapsed,
                isMissingFile: rowModel.node.cardID.map { index.missingCardIDs.contains($0) } ?? false,
                hovered: targetRow == outlineView.hoveredRow,
                selected: rowModel.node == activeNode,
                isEditingTitle: editingState?.node == rowModel.node && editingState?.details == false,
                isEditingDetail: editingState?.node == rowModel.node && editingState?.details == true
            )
        }
    }

    private func updateHoverRow(previous: Int, next: Int) {
        if previous >= 0, let cell = outlineView.view(atColumn: 0, row: previous, makeIfNecessary: false) as? OverviewOutlineRowCellView {
            cell.setHoverState(false)
        }
        if next >= 0, let cell = outlineView.view(atColumn: 0, row: next, makeIfNecessary: false) as? OverviewOutlineRowCellView {
            cell.setHoverState(true)
        }
    }

    @objc private func outlineDoubleClicked() {
        let clickedRow = outlineView.clickedRow
        guard flatRows.indices.contains(clickedRow) else { return }
        let rowModel = flatRows[clickedRow]
        if case .card(let cardID) = rowModel.node {
            delegate?.outlineOpenCard(cardID)
        } else if !rowModel.isRootHeader, rowModel.node != .unassigned {
            delegate?.outlineBeginTopicEdit(rowModel.node, details: false)
        }
    }

    // MARK: - NSTableViewDataSource

    func numberOfRows(in tableView: NSTableView) -> Int {
        flatRows.count
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard flatRows.indices.contains(row) else { return nil }
        let rowModel = flatRows[row]
        guard !rowModel.isRootHeader, rowModel.node != .root, rowModel.node != .unassigned else { return nil }
        let pbItem = NSPasteboardItem()
        pbItem.setString(rowModel.node.dragString, forType: Self.dragPasteboardType)
        return pbItem
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard let dragString = info.draggingPasteboard.string(forType: Self.dragPasteboardType),
              let draggedNode = OverviewNodeID(dragString: dragString) else { return [] }

        let targetParent: OverviewNodeID
        if dropOperation == .on, flatRows.indices.contains(row) {
            let target = flatRows[row]
            targetParent = target.isRootHeader ? focusedRoot : target.node
        } else {
            let clampedRow = max(1, row)
            if clampedRow != row {
                tableView.setDropRow(clampedRow, dropOperation: .above)
            }
            if flatRows.indices.contains(clampedRow), let parent = flatRows[clampedRow].parent {
                targetParent = parent
            } else if clampedRow > 1, flatRows.indices.contains(clampedRow - 1), let parent = flatRows[clampedRow - 1].parent {
                targetParent = parent
            } else {
                targetParent = focusedRoot
            }
        }
        guard delegate?.outlineCanMoveNode(draggedNode, to: targetParent) == true else { return [] }
        return .move
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: NSDraggingInfo,
        row: Int,
        dropOperation: NSTableView.DropOperation
    ) -> Bool {
        guard let dragString = info.draggingPasteboard.string(forType: Self.dragPasteboardType),
              let draggedNode = OverviewNodeID(dragString: dragString) else { return false }

        if dropOperation == .on, flatRows.indices.contains(row) {
            let target = flatRows[row]
            let parent = target.isRootHeader ? focusedRoot : target.node
            return delegate?.outlineMoveNode(draggedNode, to: parent, at: nil) ?? false
        }

        let clampedRow = max(1, row)
        if flatRows.indices.contains(clampedRow), let parent = flatRows[clampedRow].parent {
            return delegate?.outlineMoveNode(draggedNode, to: parent, at: flatRows[clampedRow].childIndexInParent) ?? false
        }
        return delegate?.outlineMoveNode(draggedNode, to: focusedRoot, at: nil) ?? false
    }

    // MARK: - NSTableViewDelegate

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard flatRows.indices.contains(row) else { return 30 }
        let rowModel = flatRows[row]
        let colWidth = Self.columnWidth(for: max(320, bounds.width))

        if rowModel.isRootHeader {
            let title = index.displayTitle(for: focusedRoot)
            let details = index.details(for: focusedRoot)
            let titleH = max(38, OverviewMetrics.measureText(title, maxWidth: colWidth, font: OverviewMetrics.outlineRootTitleFont, lineHeight: 38).height)
            let detailH = details.isEmpty
                ? 0
                : (4 + max(20, OverviewMetrics.measureText(details, maxWidth: colWidth, font: OverviewMetrics.outlineDetailFont, lineHeight: 20).height))
            return ceil(12 + titleH + detailH + 14)
        }

        let textWidth = max(80, colWidth - CGFloat(rowModel.depth) * OverviewOutlineRowCellView.indentStep - OverviewOutlineRowCellView.textLeading)
        let title = index.displayTitle(for: rowModel.node)
        let details = index.details(for: rowModel.node)
        let titleH = max(22, OverviewMetrics.measureText(title, maxWidth: textWidth, font: OverviewMetrics.outlineTopicFont, lineHeight: 22).height)
        let detailH = details.isEmpty
            ? 0
            : (2 + max(19, OverviewMetrics.measureText(details, maxWidth: textWidth, font: OverviewMetrics.outlineDetailFont, lineHeight: 19).height))
        return ceil(4 + titleH + detailH + 4)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard flatRows.indices.contains(row) else { return nil }
        let rowModel = flatRows[row]

        if rowModel.isRootHeader {
            let cell = (tableView.makeView(withIdentifier: OverviewOutlineRootCellView.reuseIdentifier, owner: self) as? OverviewOutlineRootCellView)
                ?? {
                    let created = OverviewOutlineRootCellView()
                    created.identifier = OverviewOutlineRootCellView.reuseIdentifier
                    return created
                }()
            let rootNode = focusedRoot
            cell.configure(
                title: index.displayTitle(for: rootNode),
                details: index.details(for: rootNode),
                isEditingTitle: editingState?.node == rootNode && editingState?.details == false,
                isEditingDetails: editingState?.node == rootNode && editingState?.details == true
            )
            cell.onTitleClick = { [weak self] in self?.delegate?.outlineBeginTopicEdit(rootNode, details: false) }
            cell.onDetailClick = { [weak self] in self?.delegate?.outlineBeginTopicEdit(rootNode, details: true) }
            return cell
        }

        let cell = (tableView.makeView(withIdentifier: OverviewOutlineRowCellView.reuseIdentifier, owner: self) as? OverviewOutlineRowCellView)
            ?? {
                let created = OverviewOutlineRowCellView()
                created.identifier = OverviewOutlineRowCellView.reuseIdentifier
                return created
            }()

        let node = rowModel.node
        cell.configure(
            node: node,
            depth: rowModel.depth,
            title: index.displayTitle(for: node),
            details: index.details(for: node),
            hasChildren: rowModel.hasChildren,
            isCollapsed: rowModel.isCollapsed,
            isMissingFile: node.cardID.map { index.missingCardIDs.contains($0) } ?? false,
            hovered: row == outlineView.hoveredRow,
            selected: node == activeNode,
            isEditingTitle: editingState?.node == node && editingState?.details == false,
            isEditingDetail: editingState?.node == node && editingState?.details == true
        )
        cell.onFold = { [weak self] in self?.delegate?.outlineToggleBranch(node) }
        cell.onIconClick = { [weak self] in
            if case .card(let cardID) = node {
                self?.delegate?.outlineOpenCard(cardID)
            } else {
                self?.delegate?.outlineFocusNode(node)
            }
        }
        cell.onTitleClick = { [weak self] in self?.delegate?.outlineBeginTopicEdit(node, details: false) }
        cell.onTitleDoubleClick = { [weak self] in
            if case .card(let cardID) = node {
                self?.delegate?.outlineOpenCard(cardID)
            }
        }
        cell.onDetailClick = { [weak self] in self?.delegate?.outlineBeginTopicEdit(node, details: true) }
        cell.onAddChild = { [weak self] in self?.delegate?.outlineCreateChild(of: node) }
        cell.onRemove = { [weak self] in self?.delegate?.outlineRemoveFromOverview(node) }
        cell.onMore = { [weak self, weak cell] in
            guard let self, let cell, let menu = self.delegate?.outlineContextMenu(for: node) else { return }
            let anchor = NSPoint(x: cell.moreButton.frame.minX, y: cell.moreButton.frame.maxY)
            menu.popUp(positioning: nil, at: anchor, in: cell)
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isSyncingState else { return }
        let row = outlineView.selectedRow
        guard flatRows.indices.contains(row) else { return }
        delegate?.outlineSelectNode(flatRows[row].node)
    }
}
