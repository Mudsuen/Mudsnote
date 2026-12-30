import AppKit
import MudsnoteCore

struct OverviewMapNode {
    let id: OverviewNodeID
    let parentID: OverviewNodeID?
    let depth: Int
    let side: CGFloat
    let branchAccentIndex: Int?
    let frame: CGRect
    let textRect: CGRect
    let detailRect: CGRect
    let missingBadgeRect: CGRect
    let foldBadgeRect: CGRect
    let addBadgeRect: CGRect
    let hitBounds: CGRect
    let title: String
    let details: String
    let isCard: Bool
    let isUnassigned: Bool
    let isMissingFile: Bool
    let hasChildren: Bool
    let childCount: Int
    let descendantCount: Int
    let isCollapsed: Bool
    let allowsChild: Bool
}

struct OverviewMapEdge {
    let parentID: OverviewNodeID
    let childID: OverviewNodeID
    let depth: Int
    let side: CGFloat
    let branchAccentIndex: Int?
    let start: CGPoint
    let end: CGPoint
    let bounds: CGRect
}

/// Uniform 2D spatial grid for O(1) hit-testing and O(visible) viewport-culled drawing,
/// keeping hover/pan/zoom flat even on 5,000+ node trees.
final class OverviewSpatialGrid {
    static let cellSize: CGFloat = 256

    private let cols: Int
    private let rows: Int
    private var nodeBuckets: [[Int]]
    private var edgeBuckets: [[Int]]
    private var nodeVisitMarks: [UInt32]
    private var edgeVisitMarks: [UInt32]
    private var currentStamp: UInt32 = 0

    init(canvasSize: CGSize, nodes: [OverviewMapNode], edges: [OverviewMapEdge]) {
        let cell = Self.cellSize
        cols = max(1, Int(ceil(canvasSize.width / cell)))
        rows = max(1, Int(ceil(canvasSize.height / cell)))
        let totalCells = cols * rows
        nodeBuckets = Array(repeating: [], count: totalCells)
        edgeBuckets = Array(repeating: [], count: totalCells)
        nodeVisitMarks = Array(repeating: 0, count: nodes.count)
        edgeVisitMarks = Array(repeating: 0, count: edges.count)

        for idx in nodes.indices {
            let r = nodes[idx].hitBounds
            let minCol = max(0, min(cols - 1, Int(floor(r.minX / cell))))
            let maxCol = max(0, min(cols - 1, Int(floor(r.maxX / cell))))
            let minRow = max(0, min(rows - 1, Int(floor(r.minY / cell))))
            let maxRow = max(0, min(rows - 1, Int(floor(r.maxY / cell))))
            for row in minRow...maxRow {
                let rowOffset = row * cols
                for col in minCol...maxCol {
                    nodeBuckets[rowOffset + col].append(idx)
                }
            }
        }

        for idx in edges.indices {
            let r = edges[idx].bounds
            let minCol = max(0, min(cols - 1, Int(floor(r.minX / cell))))
            let maxCol = max(0, min(cols - 1, Int(floor(r.maxX / cell))))
            let minRow = max(0, min(rows - 1, Int(floor(r.minY / cell))))
            let maxRow = max(0, min(rows - 1, Int(floor(r.maxY / cell))))
            for row in minRow...maxRow {
                let rowOffset = row * cols
                for col in minCol...maxCol {
                    edgeBuckets[rowOffset + col].append(idx)
                }
            }
        }
    }

    private func nextStamp() -> UInt32 {
        currentStamp &+= 1
        if currentStamp == 0 {
            for i in nodeVisitMarks.indices { nodeVisitMarks[i] = 0 }
            for i in edgeVisitMarks.indices { edgeVisitMarks[i] = 0 }
            currentStamp = 1
        }
        return currentStamp
    }

    /// O(1) candidate node indices at a single canvas point (ordered back-to-front).
    func candidateNodeIndices(at point: CGPoint) -> [Int] {
        let cell = Self.cellSize
        let col = Int(floor(point.x / cell))
        let row = Int(floor(point.y / cell))
        guard col >= 0, col < cols, row >= 0, row < rows else { return [] }
        return nodeBuckets[row * cols + col]
    }

    /// O(visible) deduplicated node indices intersecting `rect`.
    func queryNodeIndices(in rect: CGRect, into output: inout [Int]) {
        output.removeAll(keepingCapacity: true)
        guard !rect.isNull, !rect.isEmpty else { return }
        let cell = Self.cellSize
        let minCol = max(0, min(cols - 1, Int(floor(rect.minX / cell))))
        let maxCol = max(0, min(cols - 1, Int(floor(rect.maxX / cell))))
        let minRow = max(0, min(rows - 1, Int(floor(rect.minY / cell))))
        let maxRow = max(0, min(rows - 1, Int(floor(rect.maxY / cell))))
        if minCol == maxCol && minRow == maxRow {
            output.append(contentsOf: nodeBuckets[minRow * cols + minCol])
            return
        }
        let stamp = nextStamp()
        for row in minRow...maxRow {
            let rowOffset = row * cols
            for col in minCol...maxCol {
                for idx in nodeBuckets[rowOffset + col] where nodeVisitMarks[idx] != stamp {
                    nodeVisitMarks[idx] = stamp
                    output.append(idx)
                }
            }
        }
    }

    /// O(visible) deduplicated edge indices intersecting `rect`.
    func queryEdgeIndices(in rect: CGRect, into output: inout [Int]) {
        output.removeAll(keepingCapacity: true)
        guard !rect.isNull, !rect.isEmpty else { return }
        let cell = Self.cellSize
        let minCol = max(0, min(cols - 1, Int(floor(rect.minX / cell))))
        let maxCol = max(0, min(cols - 1, Int(floor(rect.maxX / cell))))
        let minRow = max(0, min(rows - 1, Int(floor(rect.minY / cell))))
        let maxRow = max(0, min(rows - 1, Int(floor(rect.maxY / cell))))
        if minCol == maxCol && minRow == maxRow {
            output.append(contentsOf: edgeBuckets[minRow * cols + minCol])
            return
        }
        let stamp = nextStamp()
        for row in minRow...maxRow {
            let rowOffset = row * cols
            for col in minCol...maxCol {
                for idx in edgeBuckets[rowOffset + col] where edgeVisitMarks[idx] != stamp {
                    edgeVisitMarks[idx] = stamp
                    output.append(idx)
                }
            }
        }
    }
}

struct OverviewMapDraft: Equatable {
    let node: OverviewNodeID
    let details: Bool
    let text: String
}

/// Viewport-independent MindMap layout snapshot.
/// Resizing the window or zooming NEVER invalidates this layout.
struct OverviewMapLayout {
    static let canvasPadding: CGFloat = 320
    static let missingBadgeWidth: CGFloat = 34
    static let missingBadgeHeight: CGFloat = 17
    static let missingBadgeGap: CGFloat = 6

    let root: OverviewNodeID
    let structure: OverviewMapStructure
    let nodes: [OverviewMapNode]
    let nodeIndexByID: [OverviewNodeID: Int]
    let order: [OverviewNodeID]
    let edges: [OverviewMapEdge]
    let spatialGrid: OverviewSpatialGrid
    let contentBounds: CGRect
    let canvasSize: CGSize

    var frames: [OverviewNodeID: CGRect] {
        var result: [OverviewNodeID: CGRect] = [:]
        result.reserveCapacity(nodes.count)
        for node in nodes { result[node.id] = node.frame }
        return result
    }

    var depths: [OverviewNodeID: Int] {
        var result: [OverviewNodeID: Int] = [:]
        result.reserveCapacity(nodes.count)
        for node in nodes { result[node.id] = node.depth }
        return result
    }

    var sides: [OverviewNodeID: CGFloat] {
        var result: [OverviewNodeID: CGFloat] = [:]
        result.reserveCapacity(nodes.count)
        for node in nodes { result[node.id] = node.side }
        return result
    }

    func node(for id: OverviewNodeID) -> OverviewMapNode? {
        guard let idx = nodeIndexByID[id] else { return nil }
        return nodes[idx]
    }

    @MainActor
    static func make(
        index: OverviewContentIndex,
        root requestedRoot: OverviewNodeID = .root,
        collapsed: Set<OverviewNodeID> = [],
        structure: OverviewMapStructure = .balanced,
        draft: OverviewMapDraft? = nil
    ) -> OverviewMapLayout {
        let tree = index.tree
        let root: OverviewNodeID = (requestedRoot == .root || tree.parents[requestedRoot] != nil) ? requestedRoot : .root

        func visibleChildren(of node: OverviewNodeID) -> [OverviewNodeID] {
            guard !collapsed.contains(node) || node == root else { return [] }
            return tree.children[node, default: []]
        }

        struct Measured {
            let size: CGSize
            let textSize: CGSize
            let detailSize: CGSize
            let title: String
            let details: String
            let horizontalPadding: CGFloat
            let verticalPadding: CGFloat
            let iconLeading: CGFloat
            let trailingBadgeReserve: CGFloat
            let isMissingFile: Bool
        }

        let estimatedNodes = index.areas.count + index.cards.count + 2
        var measuredByNode: [OverviewNodeID: Measured] = [:]
        measuredByNode.reserveCapacity(estimatedNodes)

        func measureNode(_ node: OverviewNodeID, depth: Int) -> Measured {
            if let cached = measuredByNode[node] { return cached }
            var title = index.displayTitle(for: node)
            var details = index.details(for: node)
            if let draft, draft.node == node {
                // Reserve a line for the caret even after clearing the field or pressing Shift-Return.
                let text = draft.text.isEmpty || draft.text.hasSuffix("\n") ? draft.text + " " : draft.text
                if draft.details { details = text } else { title = text }
            }
            let isCard = node.isCard
            let isUnassigned = node == .unassigned
            let isMissing: Bool
            if case .card(let cardID) = node {
                isMissing = index.missingCardIDs.contains(cardID)
            } else {
                isMissing = false
            }

            let font: NSFont
            let lineHeight: CGFloat
            let horizontalPadding: CGFloat
            let verticalPadding: CGFloat
            let maxTextWidth: CGFloat
            let iconLeading: CGFloat
            let trailingBadgeReserve: CGFloat = isMissing ? (missingBadgeWidth + missingBadgeGap) : 0

            if depth == 0 {
                font = OverviewMetrics.mapRootFont
                lineHeight = 26
                horizontalPadding = 22
                verticalPadding = 13
                maxTextWidth = 340
                iconLeading = 0
            } else if depth == 1 {
                font = OverviewMetrics.mapBranchFont
                lineHeight = 21
                horizontalPadding = 14
                verticalPadding = 9
                maxTextWidth = 290
                if isCard {
                    iconLeading = 24
                } else if isUnassigned {
                    iconLeading = 20
                } else {
                    iconLeading = 14 // Semantic branch color dot
                }
            } else {
                font = OverviewMetrics.mapLeafFont
                lineHeight = 20
                horizontalPadding = isCard ? 11 : 11
                verticalPadding = isCard ? 7 : 6.5
                maxTextWidth = 276
                iconLeading = isCard ? 24 : 0
            }

            let availableTitleWidth = max(60, maxTextWidth - iconLeading - trailingBadgeReserve)
            let detailIndent: CGFloat = (depth == 1 && !isCard && !isUnassigned) ? iconLeading : 0
            let titleSize = OverviewMetrics.measureText(title, maxWidth: availableTitleWidth, font: font, lineHeight: lineHeight)
            let detailSize = details.isEmpty
                ? .zero
                : OverviewMetrics.measureText(details, maxWidth: max(60, maxTextWidth - detailIndent), font: OverviewMetrics.mapDetailFont, lineHeight: 17)

            let titleRowWidth = titleSize.width + iconLeading + trailingBadgeReserve
            let contentWidth = max(titleRowWidth, detailSize.width + detailIndent)
            let width = max(64, contentWidth + horizontalPadding * 2)
            let detailGap: CGFloat = detailSize.height > 0 ? 4 : 0
            let height = titleSize.height + detailGap + detailSize.height + verticalPadding * 2

            let result = Measured(
                size: CGSize(width: ceil(width), height: ceil(height)),
                textSize: titleSize,
                detailSize: detailSize,
                title: title,
                details: details,
                horizontalPadding: horizontalPadding,
                verticalPadding: verticalPadding,
                iconLeading: iconLeading,
                trailingBadgeReserve: trailingBadgeReserve,
                isMissingFile: isMissing
            )
            measuredByNode[node] = result
            return result
        }

        struct SubtreeMetrics {
            let span: CGFloat
            let anchor: CGFloat
            let children: [(OverviewNodeID, CGFloat)]
        }

        var metricsByNode: [OverviewNodeID: SubtreeMetrics] = [:]
        metricsByNode.reserveCapacity(estimatedNodes)
        let siblingSpacing: CGFloat = 10
        let primaryBranchSpacing: CGFloat = 18

        @discardableResult
        func measureSubtree(_ node: OverviewNodeID, depth: Int) -> SubtreeMetrics {
            let measured = measureNode(node, depth: depth)
            let h = measured.size.height
            let anchorOff = h / 2 // Universal midY alignment across all node types & depths
            let children = visibleChildren(of: node)
            guard !children.isEmpty else {
                let m = SubtreeMetrics(span: h, anchor: anchorOff, children: [])
                metricsByNode[node] = m
                return m
            }

            var offsets: [(OverviewNodeID, CGFloat)] = []
            offsets.reserveCapacity(children.count)
            var y: CGFloat = 0
            for (idx, child) in children.enumerated() {
                if idx > 0 { y += siblingSpacing }
                let childMetrics = measureSubtree(child, depth: depth + 1)
                offsets.append((child, y))
                y += childMetrics.span
            }
            let first = offsets.first!
            let last = offsets.last!
            let firstAnchor = first.1 + metricsByNode[first.0]!.anchor
            let lastAnchor = last.1 + metricsByNode[last.0]!.anchor
            let anchor = (firstAnchor + lastAnchor) / 2
            let top = min(0, anchor - anchorOff)
            let bottom = max(y, anchor - anchorOff + h)
            let m = SubtreeMetrics(
                span: bottom - top,
                anchor: anchor - top,
                children: offsets.map { ($0.0, $0.1 - top) }
            )
            metricsByNode[node] = m
            return m
        }

        struct RawNode {
            let id: OverviewNodeID
            let parentID: OverviewNodeID?
            let depth: Int
            let side: CGFloat
            let frame: CGRect
            let measured: Measured
        }

        var rawNodes: [RawNode] = []
        rawNodes.reserveCapacity(estimatedNodes)
        var rawLinks: [(parent: OverviewNodeID, child: OverviewNodeID, side: CGFloat, depth: Int)] = []
        rawLinks.reserveCapacity(estimatedNodes)

        // Generous horizontal gaps guarantee fold & add badges NEVER collide with child nodes.
        func horizontalGap(for depth: Int) -> CGFloat {
            switch depth {
            case 0: return 64
            case 1: return 50
            default: return 46
            }
        }

        func place(_ node: OverviewNodeID, parent: OverviewNodeID?, x: CGFloat, top: CGFloat, depth: Int, side: CGFloat) {
            let m = metricsByNode[node]!
            let measured = measuredByNode[node]!
            let anchorOff = measured.size.height / 2
            let rect = CGRect(x: x, y: top + m.anchor - anchorOff, width: measured.size.width, height: measured.size.height)
            rawNodes.append(RawNode(id: node, parentID: parent, depth: depth, side: side, frame: rect, measured: measured))

            let gap = horizontalGap(for: depth)
            for (child, childOffset) in m.children {
                rawLinks.append((node, child, side, depth))
                let childSize = measuredByNode[child]!.size
                let childX = side > 0 ? x + measured.size.width + gap : x - gap - childSize.width
                place(child, parent: node, x: childX, top: top + childOffset, depth: depth + 1, side: side)
            }
        }

        let rootMeasured = measureNode(root, depth: 0)
        let rootRect = CGRect(
            x: 0,
            y: -rootMeasured.size.height / 2,
            width: rootMeasured.size.width,
            height: rootMeasured.size.height
        )
        rawNodes.append(RawNode(id: root, parentID: nil, depth: 0, side: 1, frame: rootRect, measured: rootMeasured))

        let rootChildren = visibleChildren(of: root)
        let rightCount = structure == .balanced ? (rootChildren.count + 1) / 2 : rootChildren.count
        let sidesGroups: [(CGFloat, ArraySlice<OverviewNodeID>)] = [
            (1, rootChildren.prefix(rightCount)),
            (-1, rootChildren.dropFirst(rightCount))
        ]

        let rootGap = horizontalGap(for: 0)
        for (side, group) in sidesGroups where !group.isEmpty {
            var offsets: [(OverviewNodeID, CGFloat)] = []
            offsets.reserveCapacity(group.count)
            var y: CGFloat = 0
            for (idx, child) in group.enumerated() {
                if idx > 0 { y += primaryBranchSpacing }
                let m = measureSubtree(child, depth: 1)
                offsets.append((child, y))
                y += m.span
            }
            let first = offsets.first!
            let last = offsets.last!
            let center = (first.1 + metricsByNode[first.0]!.anchor + last.1 + metricsByNode[last.0]!.anchor) / 2
            for (child, offset) in offsets {
                rawLinks.append((root, child, side, 0))
                let childSize = measuredByNode[child]!.size
                let childX = side > 0 ? rootMeasured.size.width + rootGap : -rootGap - childSize.width
                place(child, parent: root, x: childX, top: offset - center, depth: 1, side: side)
            }
        }

        var rawBounds = CGRect.null
        for raw in rawNodes {
            rawBounds = rawBounds.union(raw.frame)
        }
        let shiftX = canvasPadding - rawBounds.minX
        let shiftY = canvasPadding - rawBounds.minY

        var nodes: [OverviewMapNode] = []
        nodes.reserveCapacity(rawNodes.count)
        var nodeIndexByID: [OverviewNodeID: Int] = [:]
        nodeIndexByID.reserveCapacity(rawNodes.count)
        var order: [OverviewNodeID] = []
        order.reserveCapacity(rawNodes.count)

        for (idx, raw) in rawNodes.enumerated() {
            let frame = raw.frame.offsetBy(dx: shiftX, dy: shiftY)
            let measured = raw.measured
            let isCard = raw.id.isCard
            let isUnassigned = raw.id == .unassigned
            let childCount = tree.directChildCounts[raw.id, default: 0]
            let descendantCount = tree.descendantCounts[raw.id, default: 0]
            let hasChildren = childCount > 0
            let isCollapsed = collapsed.contains(raw.id) && raw.id != root
            let allowsChild = !isUnassigned && !isCard
            let branchAccent = raw.depth == 0 ? nil : tree.branchAccentIndex[raw.id]

            let textWidth = max(1, frame.width - measured.horizontalPadding * 2 - measured.iconLeading - measured.trailingBadgeReserve)
            let textRect = CGRect(
                x: frame.minX + measured.horizontalPadding + measured.iconLeading,
                y: frame.minY + measured.verticalPadding,
                width: textWidth,
                height: measured.textSize.height
            )

            let missingBadgeRect: CGRect
            if measured.isMissingFile {
                missingBadgeRect = CGRect(
                    x: frame.maxX - measured.horizontalPadding - missingBadgeWidth,
                    y: textRect.minY + (measured.textSize.height - missingBadgeHeight) / 2,
                    width: missingBadgeWidth,
                    height: missingBadgeHeight
                )
            } else {
                missingBadgeRect = .zero
            }

            let detailRect: CGRect
            if measured.detailSize.height > 0 {
                let detailX = frame.minX + measured.horizontalPadding + (raw.depth == 1 && !isCard && !isUnassigned ? measured.iconLeading : 0)
                detailRect = CGRect(
                    x: detailX,
                    y: textRect.maxY + 4,
                    width: max(1, frame.maxX - measured.horizontalPadding - detailX),
                    height: measured.detailSize.height
                )
            } else {
                detailRect = .zero
            }

            // Universal midY anchor for fold & add badges.
            let anchorY = frame.midY
            let foldBadgeRect: CGRect
            if raw.depth > 0 && hasChildren {
                let displayCount = max(childCount, descendantCount)
                let foldWidth: CGFloat
                if isCollapsed {
                    let digits = displayCount >= 100 ? 3 : (displayCount >= 10 ? 2 : 1)
                    foldWidth = digits == 1 ? 18 : CGFloat(10 + digits * 6)
                } else {
                    foldWidth = 18
                }
                let bx = raw.side > 0 ? frame.maxX + 5 : frame.minX - 5 - foldWidth
                foldBadgeRect = CGRect(x: bx, y: anchorY - 9, width: foldWidth, height: 18)
            } else {
                foldBadgeRect = .zero
            }

            let addBadgeRect: CGRect
            if allowsChild {
                let addSize: CGFloat = 16
                let bx: CGFloat
                if !foldBadgeRect.isEmpty {
                    bx = raw.side > 0 ? foldBadgeRect.maxX + 3 : foldBadgeRect.minX - 3 - addSize
                } else {
                    bx = raw.side > 0 ? frame.maxX + 5 : frame.minX - 5 - addSize
                }
                addBadgeRect = CGRect(x: bx, y: anchorY - addSize / 2, width: addSize, height: addSize)
            } else {
                addBadgeRect = .zero
            }

            var hitBounds = frame.insetBy(dx: -5, dy: -5)
            if !foldBadgeRect.isEmpty { hitBounds = hitBounds.union(foldBadgeRect.insetBy(dx: -4, dy: -4)) }
            if !addBadgeRect.isEmpty { hitBounds = hitBounds.union(addBadgeRect.insetBy(dx: -4, dy: -4)) }

            nodes.append(OverviewMapNode(
                id: raw.id,
                parentID: raw.parentID,
                depth: raw.depth,
                side: raw.side,
                branchAccentIndex: branchAccent,
                frame: frame,
                textRect: textRect,
                detailRect: detailRect,
                missingBadgeRect: missingBadgeRect,
                foldBadgeRect: foldBadgeRect,
                addBadgeRect: addBadgeRect,
                hitBounds: hitBounds,
                title: measured.title,
                details: measured.details,
                isCard: isCard,
                isUnassigned: isUnassigned,
                isMissingFile: measured.isMissingFile,
                hasChildren: hasChildren,
                childCount: childCount,
                descendantCount: descendantCount,
                isCollapsed: isCollapsed,
                allowsChild: allowsChild
            ))
            nodeIndexByID[raw.id] = idx
            order.append(raw.id)
        }

        // Smooth organic cubic Bézier S-curves connecting midY -> midY.
        // Stored as flat endpoints (zero per-edge CGPath allocations or Bezier root-finding!).
        var edges: [OverviewMapEdge] = []
        edges.reserveCapacity(rawLinks.count)
        for link in rawLinks {
            guard let pIdx = nodeIndexByID[link.parent], let cIdx = nodeIndexByID[link.child] else { continue }
            let parent = nodes[pIdx]
            let child = nodes[cIdx]
            let startY = parent.frame.midY
            let endY = child.frame.midY
            let startX = link.side > 0 ? parent.frame.maxX : parent.frame.minX
            let endX = link.side > 0 ? child.frame.minX : child.frame.maxX

            let start = CGPoint(x: startX, y: startY)
            let end = CGPoint(x: endX, y: endY)
            let edgeBounds = CGRect(
                x: min(startX, endX) - 3,
                y: min(startY, endY) - 3,
                width: abs(endX - startX) + 6,
                height: abs(endY - startY) + 6
            )
            edges.append(OverviewMapEdge(
                parentID: link.parent,
                childID: link.child,
                depth: link.depth,
                side: link.side,
                branchAccentIndex: child.branchAccentIndex,
                start: start,
                end: end,
                bounds: edgeBounds
            ))
        }

        let contentBounds = rawBounds.offsetBy(dx: shiftX, dy: shiftY)
        let canvasSize = CGSize(
            width: ceil(contentBounds.maxX + canvasPadding),
            height: ceil(contentBounds.maxY + canvasPadding)
        )
        let spatialGrid = OverviewSpatialGrid(canvasSize: canvasSize, nodes: nodes, edges: edges)

        return OverviewMapLayout(
            root: root,
            structure: structure,
            nodes: nodes,
            nodeIndexByID: nodeIndexByID,
            order: order,
            edges: edges,
            spatialGrid: spatialGrid,
            contentBounds: contentBounds,
            canvasSize: canvasSize
        )
    }
}
