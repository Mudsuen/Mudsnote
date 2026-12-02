import AppKit
import MudsnoteCore

struct OverviewMapNode {
    let id: OverviewNodeID
    let parentID: OverviewNodeID?
    let depth: Int
    let side: CGFloat
    let frame: CGRect
    let textRect: CGRect
    let detailRect: CGRect
    let foldBadgeRect: CGRect
    let addBadgeRect: CGRect
    let hitBounds: CGRect
    let title: String
    let details: String
    let isCard: Bool
    let isMissingFile: Bool
    let hasChildren: Bool
    let childCount: Int
    let isCollapsed: Bool
    let allowsChild: Bool
}

struct OverviewMapEdge {
    let parentID: OverviewNodeID
    let childID: OverviewNodeID
    let bounds: CGRect
    let path: CGPath
}

/// Viewport-independent MindMap layout snapshot.
/// Resizing the window or zooming NEVER invalidates this layout.
struct OverviewMapLayout {
    static let canvasPadding: CGFloat = 320

    let root: OverviewNodeID
    let structure: OverviewMapStructure
    let nodes: [OverviewMapNode]
    let nodeIndexByID: [OverviewNodeID: Int]
    let edges: [OverviewMapEdge]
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

    var order: [OverviewNodeID] {
        nodes.map(\.id)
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
        structure: OverviewMapStructure = .balanced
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
        }

        var measuredByNode: [OverviewNodeID: Measured] = [:]

        func measureNode(_ node: OverviewNodeID, depth: Int) -> Measured {
            if let cached = measuredByNode[node] { return cached }
            let title = index.displayTitle(for: node)
            let details = index.details(for: node)
            let isCard = node.isCard

            let font: NSFont
            let lineHeight: CGFloat
            let horizontalPadding: CGFloat
            let verticalPadding: CGFloat
            let maxTextWidth: CGFloat
            let iconLeading: CGFloat = isCard ? 18 : 0

            if depth == 0 {
                font = OverviewMetrics.mapRootFont
                lineHeight = 28
                horizontalPadding = 22
                verticalPadding = 12
                maxTextWidth = 340
            } else if depth == 1 {
                font = OverviewMetrics.mapBranchFont
                lineHeight = 22
                horizontalPadding = 14
                verticalPadding = 9
                maxTextWidth = 300
            } else {
                font = OverviewMetrics.mapLeafFont
                lineHeight = 20
                horizontalPadding = 12
                verticalPadding = 7
                maxTextWidth = 280
            }

            let titleSize = OverviewMetrics.measureText(title, maxWidth: maxTextWidth - iconLeading, font: font, lineHeight: lineHeight)
            let detailSize = details.isEmpty
                ? .zero
                : OverviewMetrics.measureText(details, maxWidth: maxTextWidth, font: OverviewMetrics.mapDetailFont, lineHeight: 18)

            let contentWidth = max(titleSize.width + iconLeading, detailSize.width)
            let width = max(56, contentWidth + horizontalPadding * 2)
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
                iconLeading: iconLeading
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
        let verticalSpacing: CGFloat = 10

        func anchorOffset(for node: OverviewNodeID, depth: Int) -> CGFloat {
            let h = measureNode(node, depth: depth).size.height
            return depth < 2 ? h / 2 : h - 2
        }

        @discardableResult
        func measureSubtree(_ node: OverviewNodeID, depth: Int) -> SubtreeMetrics {
            let measured = measureNode(node, depth: depth)
            let h = measured.size.height
            let children = visibleChildren(of: node)
            let anchorOff = anchorOffset(for: node, depth: depth)
            guard !children.isEmpty else {
                let m = SubtreeMetrics(span: h, anchor: anchorOff, children: [])
                metricsByNode[node] = m
                return m
            }

            var offsets: [(OverviewNodeID, CGFloat)] = []
            offsets.reserveCapacity(children.count)
            var y: CGFloat = 0
            for (idx, child) in children.enumerated() {
                if idx > 0 { y += verticalSpacing }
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
        }

        var rawNodes: [RawNode] = []
        var rawLinks: [(OverviewNodeID, OverviewNodeID, CGFloat)] = []

        func place(_ node: OverviewNodeID, parent: OverviewNodeID?, x: CGFloat, top: CGFloat, depth: Int, side: CGFloat) {
            let m = metricsByNode[node]!
            let measured = measureNode(node, depth: depth)
            let anchorOff = anchorOffset(for: node, depth: depth)
            let rect = CGRect(x: x, y: top + m.anchor - anchorOff, width: measured.size.width, height: measured.size.height)
            rawNodes.append(RawNode(id: node, parentID: parent, depth: depth, side: side, frame: rect))

            let gap: CGFloat = depth == 0 ? 72 : (depth == 1 ? 36 : 28)
            for (child, childOffset) in m.children {
                rawLinks.append((node, child, side))
                let childSize = measureNode(child, depth: depth + 1).size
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
        rawNodes.append(RawNode(id: root, parentID: nil, depth: 0, side: 1, frame: rootRect))

        let rootChildren = visibleChildren(of: root)
        let rightCount = structure == .balanced ? (rootChildren.count + 1) / 2 : rootChildren.count
        let sidesGroups: [(CGFloat, ArraySlice<OverviewNodeID>)] = [
            (1, rootChildren.prefix(rightCount)),
            (-1, rootChildren.dropFirst(rightCount))
        ]

        for (side, group) in sidesGroups where !group.isEmpty {
            var offsets: [(OverviewNodeID, CGFloat)] = []
            offsets.reserveCapacity(group.count)
            var y: CGFloat = 0
            for (idx, child) in group.enumerated() {
                if idx > 0 { y += verticalSpacing + 4 }
                let m = measureSubtree(child, depth: 1)
                offsets.append((child, y))
                y += m.span
            }
            let first = offsets.first!
            let last = offsets.last!
            let center = (first.1 + metricsByNode[first.0]!.anchor + last.1 + metricsByNode[last.0]!.anchor) / 2
            for (child, offset) in offsets {
                rawLinks.append((root, child, side))
                let childSize = measureNode(child, depth: 1).size
                let childX = side > 0 ? rootMeasured.size.width + 72 : -72 - childSize.width
                place(child, parent: root, x: childX, top: offset - center, depth: 1, side: side)
            }
        }

        let rawBounds = rawNodes.reduce(CGRect.null) { $0.union($1.frame) }
        let shiftX = canvasPadding - rawBounds.minX
        let shiftY = canvasPadding - rawBounds.minY

        var nodes: [OverviewMapNode] = []
        nodes.reserveCapacity(rawNodes.count)
        var nodeIndexByID: [OverviewNodeID: Int] = [:]
        nodeIndexByID.reserveCapacity(rawNodes.count)

        for (idx, raw) in rawNodes.enumerated() {
            let frame = raw.frame.offsetBy(dx: shiftX, dy: shiftY)
            let measured = measureNode(raw.id, depth: raw.depth)
            let isCard = raw.id.isCard
            let childCount = tree.directChildCounts[raw.id, default: 0]
            let hasChildren = childCount > 0
            let isCollapsed = collapsed.contains(raw.id) && raw.id != root
            let allowsChild = raw.id != .unassigned && !isCard

            let textRect = CGRect(
                x: frame.minX + measured.horizontalPadding + measured.iconLeading,
                y: frame.minY + measured.verticalPadding,
                width: max(1, frame.width - measured.horizontalPadding * 2 - measured.iconLeading),
                height: measured.textSize.height
            )
            let detailRect: CGRect
            if measured.detailSize.height > 0 {
                detailRect = CGRect(
                    x: frame.minX + measured.horizontalPadding,
                    y: textRect.maxY + 4,
                    width: max(1, frame.width - measured.horizontalPadding * 2),
                    height: measured.detailSize.height
                )
            } else {
                detailRect = .zero
            }

            let anchorY = raw.depth < 2 ? frame.midY : frame.maxY - 2
            let foldBadgeRect: CGRect
            if raw.depth > 0 && hasChildren {
                let bx = raw.side > 0 ? frame.maxX + 4 : frame.minX - 22
                foldBadgeRect = CGRect(x: bx, y: anchorY - 9, width: 18, height: 18)
            } else {
                foldBadgeRect = .zero
            }

            let addBadgeRect: CGRect
            if allowsChild {
                let offsetX: CGFloat = (raw.depth > 0 && hasChildren) ? 24 : 4
                let bx = raw.side > 0 ? frame.maxX + offsetX : frame.minX - offsetX - 18
                addBadgeRect = CGRect(x: bx, y: anchorY - 9, width: 18, height: 18)
            } else {
                addBadgeRect = .zero
            }

            var hitBounds = frame.insetBy(dx: -4, dy: -4)
            if !foldBadgeRect.isEmpty { hitBounds = hitBounds.union(foldBadgeRect.insetBy(dx: -4, dy: -4)) }
            if !addBadgeRect.isEmpty { hitBounds = hitBounds.union(addBadgeRect.insetBy(dx: -4, dy: -4)) }

            let isMissing: Bool
            if case .card(let cardID) = raw.id {
                isMissing = index.missingCardIDs.contains(cardID)
            } else {
                isMissing = false
            }

            nodes.append(OverviewMapNode(
                id: raw.id,
                parentID: raw.parentID,
                depth: raw.depth,
                side: raw.side,
                frame: frame,
                textRect: textRect,
                detailRect: detailRect,
                foldBadgeRect: foldBadgeRect,
                addBadgeRect: addBadgeRect,
                hitBounds: hitBounds,
                title: measured.title,
                details: measured.details,
                isCard: isCard,
                isMissingFile: isMissing,
                hasChildren: hasChildren,
                childCount: childCount,
                isCollapsed: isCollapsed,
                allowsChild: allowsChild
            ))
            nodeIndexByID[raw.id] = idx
        }

        var edges: [OverviewMapEdge] = []
        edges.reserveCapacity(rawLinks.count)
        for (parentID, childID, side) in rawLinks {
            guard let pIdx = nodeIndexByID[parentID], let cIdx = nodeIndexByID[childID] else { continue }
            let parent = nodes[pIdx]
            let child = nodes[cIdx]
            let startY = parent.depth < 2 ? parent.frame.midY : parent.frame.maxY - 2
            let endY = child.depth < 2 ? child.frame.midY : child.frame.maxY - 2
            let startX = side > 0 ? parent.frame.maxX : parent.frame.minX
            let endX = side > 0 ? child.frame.minX : child.frame.maxX

            let path = CGMutablePath()
            let start = CGPoint(x: startX, y: startY)
            let end = CGPoint(x: endX, y: endY)
            path.move(to: start)
            if abs(startY - endY) < 0.5 {
                path.addLine(to: end)
            } else {
                let bendX = (startX + endX) / 2
                let mid1 = CGPoint(x: bendX, y: startY)
                let mid2 = CGPoint(x: bendX, y: endY)
                let radius = min(10, abs(endX - startX) / 4, abs(endY - startY) / 2)
                path.addArc(tangent1End: mid1, tangent2End: mid2, radius: radius)
                path.addArc(tangent1End: mid2, tangent2End: end, radius: radius)
                path.addLine(to: end)
            }
            let edgeBounds = path.boundingBoxOfPath.insetBy(dx: -3, dy: -3)
            edges.append(OverviewMapEdge(parentID: parentID, childID: childID, bounds: edgeBounds, path: path))
        }

        let contentBounds = rawBounds.offsetBy(dx: shiftX, dy: shiftY)
        let canvasSize = CGSize(
            width: ceil(contentBounds.maxX + canvasPadding),
            height: ceil(contentBounds.maxY + canvasPadding)
        )

        return OverviewMapLayout(
            root: root,
            structure: structure,
            nodes: nodes,
            nodeIndexByID: nodeIndexByID,
            edges: edges,
            contentBounds: contentBounds,
            canvasSize: canvasSize
        )
    }
}
