import AppKit
import MudsnoteCore

@MainActor
protocol OverviewMindMapViewDelegate: AnyObject {
    func mindMapSelectNode(_ node: OverviewNodeID?)
    func mindMapBeginTopicEdit(_ node: OverviewNodeID, details: Bool)
    func mindMapOpenCard(_ cardID: UUID)
    func mindMapToggleBranch(_ node: OverviewNodeID)
    func mindMapCreateChild(of node: OverviewNodeID)
    func mindMapMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool
    func mindMapCanMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool
    func mindMapContextMenu(for node: OverviewNodeID?) -> NSMenu?
    func mindMapHandleKeyDown(_ event: NSEvent) -> Bool
}

@MainActor
final class OverviewZoomBar: NSStackView {
    let zoomOut = OverviewActionButton("", symbol: "minus", action: {})
    let zoomValue = OverviewActionButton("100%", action: {})
    let zoomIn = OverviewActionButton("", symbol: "plus", action: {})
    let fit = OverviewActionButton("", symbol: "arrow.up.left.and.arrow.down.right", action: {})
    let center = OverviewActionButton("", symbol: "scope", action: {})

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 2
        edgeInsets = NSEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        identifier = NSUserInterfaceItemIdentifier("OverviewViewportControls")

        for (button, label, width) in [
            (zoomOut, "缩小", 26.0),
            (zoomValue, "重置为 100%", 48.0),
            (zoomIn, "放大", 26.0),
            (fit, "适应全部内容", 28.0),
            (center, "回到中心主题", 28.0)
        ] {
            button.setAccessibilityLabel(label)
            button.toolTip = label
            addArrangedSubview(button)
            button.widthAnchor.constraint(equalToConstant: width).isActive = true
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        }
        zoomValue.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = LibraryNotesPalette.cardBackground.cgColor
            layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.7).cgColor
        }
        for button in [zoomOut, zoomValue, zoomIn, fit, center] {
            button.contentTintColor = .labelColor
        }
    }

    func sync(magnification: CGFloat, min minMag: CGFloat, max maxMag: CGFloat) {
        let label = "\(Int((magnification * 100).rounded()))%"
        if zoomValue.title != label {
            zoomValue.title = label
            zoomValue.setAccessibilityValue(label)
        }
        zoomOut.isEnabled = magnification > minMag + 0.001
        zoomIn.isEnabled = magnification < maxMag - 0.001
    }
}

/// Pure single-view CoreGraphics MindMap canvas: ZERO per-node NSViews, ZERO per-node NSTrackingAreas.
/// Draws strictly nodes and edges intersecting `dirtyRect`.
@MainActor
final class OverviewMindMapCanvas: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    weak var delegate: OverviewMindMapViewDelegate?
    private(set) var mapLayout: OverviewMapLayout?
    var activeNode: OverviewNodeID? {
        didSet {
            guard oldValue != activeNode else { return }
            invalidateNode(oldValue)
            invalidateNode(activeNode)
        }
    }
    var editingNode: OverviewNodeID? {
        didSet {
            guard oldValue != editingNode else { return }
            invalidateNode(oldValue)
            invalidateNode(editingNode)
        }
    }

    private var hoveredNode: OverviewNodeID?
    private var hoverTrackingArea: NSTrackingArea?

    private enum DragMode {
        case none
        case pan(startInWindow: NSPoint, startOrigin: NSPoint)
        case pendingNode(node: OverviewNodeID, startInWindow: NSPoint, grabOffset: CGPoint)
        case draggingNode(node: OverviewNodeID, currentPoint: NSPoint, grabOffset: CGPoint, dropTarget: OverviewNodeID?)
    }
    private var dragMode: DragMode = .none

    func apply(layout: OverviewMapLayout, minimumSize: CGSize) {
        mapLayout = layout
        let targetSize = CGSize(
            width: max(minimumSize.width, layout.canvasSize.width),
            height: max(minimumSize.height, layout.canvasSize.height)
        )
        if frame.size != targetSize {
            setFrameSize(targetSize)
        }
        needsDisplay = true
    }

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
        setHoveredNode(hitTestHoverNode(at: point))
    }

    override func mouseExited(with event: NSEvent) {
        setHoveredNode(nil)
    }

    private func setHoveredNode(_ next: OverviewNodeID?) {
        guard hoveredNode != next else { return }
        let old = hoveredNode
        hoveredNode = next
        invalidateNode(old)
        invalidateNode(next)
    }

    private func invalidateNode(_ id: OverviewNodeID?) {
        guard let id, let node = mapLayout?.node(for: id) else { return }
        setNeedsDisplay(node.hitBounds.insetBy(dx: -8, dy: -8))
    }

    private enum HitResult {
        case foldBadge(OverviewNodeID)
        case addBadge(OverviewNodeID)
        case node(OverviewMapNode)
        case blank
    }

    private func hitTestElement(at point: NSPoint) -> HitResult {
        guard let mapLayout else { return .blank }
        for node in mapLayout.nodes.reversed() where node.hitBounds.contains(point) {
            if !node.foldBadgeRect.isEmpty && (node.isCollapsed || node.id == hoveredNode || node.id == activeNode),
               node.foldBadgeRect.insetBy(dx: -3, dy: -3).contains(point) {
                return .foldBadge(node.id)
            }
            if !node.addBadgeRect.isEmpty && (node.id == hoveredNode || node.id == activeNode),
               node.addBadgeRect.insetBy(dx: -3, dy: -3).contains(point) {
                return .addBadge(node.id)
            }
            if node.frame.contains(point) {
                return .node(node)
            }
        }
        return .blank
    }

    private func hitTestHoverNode(at point: NSPoint) -> OverviewNodeID? {
        guard let mapLayout else { return nil }
        for node in mapLayout.nodes.reversed() where node.hitBounds.contains(point) {
            return node.id
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        switch hitTestElement(at: point) {
        case .foldBadge(let id):
            dragMode = .none
            delegate?.mindMapToggleBranch(id)
        case .addBadge(let id):
            dragMode = .none
            delegate?.mindMapCreateChild(of: id)
        case .node(let node):
            if event.clickCount >= 2 {
                dragMode = .none
                if case .card(let cardID) = node.id {
                    delegate?.mindMapOpenCard(cardID)
                } else if node.id != .unassigned {
                    delegate?.mindMapBeginTopicEdit(node.id, details: false)
                }
                return
            }
            delegate?.mindMapSelectNode(node.id)
            if node.id != mapLayout?.root && node.id != .unassigned {
                let offset = CGPoint(x: point.x - node.frame.minX, y: point.y - node.frame.minY)
                dragMode = .pendingNode(node: node.id, startInWindow: event.locationInWindow, grabOffset: offset)
            } else {
                dragMode = .none
            }
        case .blank:
            delegate?.mindMapSelectNode(nil)
            let origin = enclosingScrollView?.contentView.bounds.origin ?? .zero
            dragMode = .pan(startInWindow: event.locationInWindow, startOrigin: origin)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        switch dragMode {
        case .none:
            return
        case .pan(let startInWindow, let startOrigin):
            guard let scroll = enclosingScrollView else { return }
            let mag = max(0.01, scroll.magnification)
            let dx = (event.locationInWindow.x - startInWindow.x) / mag
            let dy = (event.locationInWindow.y - startInWindow.y) / mag
            let target = NSPoint(x: startOrigin.x - dx, y: startOrigin.y + dy)
            var nextBounds = scroll.contentView.bounds
            nextBounds.origin = target
            let constrained = scroll.contentView.constrainBoundsRect(nextBounds).origin
            scroll.contentView.scroll(to: constrained)
            scroll.reflectScrolledClipView(scroll.contentView)
        case .pendingNode(let node, let startInWindow, let grabOffset):
            let dist = hypot(event.locationInWindow.x - startInWindow.x, event.locationInWindow.y - startInWindow.y)
            guard dist > 5 else { return }
            let point = convert(event.locationInWindow, from: nil)
            let target = validDropTarget(for: node, at: point)
            dragMode = .draggingNode(node: node, currentPoint: point, grabOffset: grabOffset, dropTarget: target)
            NSCursor.closedHand.push()
            needsDisplay = true
        case .draggingNode(let node, let oldPoint, let grabOffset, let oldTarget):
            let point = convert(event.locationInWindow, from: nil)
            let target = validDropTarget(for: node, at: point)
            let oldGhost = dragGhostRect(for: node, point: oldPoint, grabOffset: grabOffset)
            let newGhost = dragGhostRect(for: node, point: point, grabOffset: grabOffset)
            dragMode = .draggingNode(node: node, currentPoint: point, grabOffset: grabOffset, dropTarget: target)
            if oldTarget != target {
                invalidateNode(oldTarget)
                invalidateNode(target)
            }
            setNeedsDisplay(oldGhost.union(newGhost).insetBy(dx: -8, dy: -8))
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch dragMode {
        case .draggingNode(let node, _, _, let dropTarget):
            NSCursor.pop()
            dragMode = .none
            needsDisplay = true
            if let dropTarget {
                _ = delegate?.mindMapMoveNode(node, to: dropTarget)
            }
        case .pan, .pendingNode, .none:
            dragMode = .none
        }
    }

    override func keyDown(with event: NSEvent) {
        if case .draggingNode = dragMode, event.keyCode == 53 {
            NSCursor.pop()
            dragMode = .none
            needsDisplay = true
            return
        }
        if delegate?.mindMapHandleKeyDown(event) == true { return }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        switch hitTestElement(at: point) {
        case .node(let node):
            delegate?.mindMapSelectNode(node.id)
            return delegate?.mindMapContextMenu(for: node.id)
        case .foldBadge(let id), .addBadge(let id):
            delegate?.mindMapSelectNode(id)
            return delegate?.mindMapContextMenu(for: id)
        case .blank:
            return delegate?.mindMapContextMenu(for: nil)
        }
    }

    private func validDropTarget(for dragged: OverviewNodeID, at point: NSPoint) -> OverviewNodeID? {
        guard let mapLayout else { return nil }
        for candidate in mapLayout.nodes.reversed() where candidate.frame.insetBy(dx: -6, dy: -6).contains(point) {
            if delegate?.mindMapCanMoveNode(dragged, to: candidate.id) == true {
                return candidate.id
            }
            return nil
        }
        return nil
    }

    private func dragGhostRect(for nodeID: OverviewNodeID, point: NSPoint, grabOffset: CGPoint) -> CGRect {
        let size = mapLayout?.node(for: nodeID)?.frame.size ?? CGSize(width: 120, height: 34)
        return CGRect(x: point.x - grabOffset.x, y: point.y - grabOffset.y, width: size.width, height: size.height)
    }

    // MARK: - CoreGraphics Viewport-Culled Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        OverviewMetrics.background.setFill()
        dirtyRect.fill()

        guard let mapLayout else { return }

        // 1. Draw visible branch connectors.
        ctx.saveGState()
        ctx.setStrokeColor(OverviewMetrics.branchLine.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for edge in mapLayout.edges where edge.bounds.intersects(dirtyRect) {
            ctx.addPath(edge.path)
        }
        ctx.strokePath()
        ctx.restoreGState()

        let draggedID: OverviewNodeID?
        let dropTargetID: OverviewNodeID?
        if case .draggingNode(let id, _, _, let target) = dragMode {
            draggedID = id
            dropTargetID = target
        } else {
            draggedID = nil
            dropTargetID = nil
        }

        // 2. Draw visible nodes only.
        for node in mapLayout.nodes where node.hitBounds.intersects(dirtyRect) {
            drawNode(
                node,
                in: ctx,
                isActive: node.id == activeNode,
                isHovered: node.id == hoveredNode,
                isDropTarget: node.id == dropTargetID,
                isDimmedByDrag: node.id == draggedID,
                isEditing: node.id == editingNode
            )
        }

        // 3. Draw drag ghost if dragging.
        if case .draggingNode(let id, let currentPoint, let grabOffset, _) = dragMode,
           let source = mapLayout.node(for: id) {
            let ghost = dragGhostRect(for: id, point: currentPoint, grabOffset: grabOffset)
            if ghost.intersects(dirtyRect) {
                ctx.saveGState()
                ctx.setAlpha(0.75)
                let path = NSBezierPath(roundedRect: ghost, xRadius: 8, yRadius: 8)
                OverviewMetrics.topicFill.setFill()
                path.fill()
                OverviewMetrics.accentStroke.setStroke()
                path.lineWidth = 1.5
                path.stroke()
                let titleFont = OverviewMetrics.mapLeafFont
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: titleFont,
                    .foregroundColor: OverviewMetrics.primaryText,
                    .paragraphStyle: OverviewMetrics.paragraphStyle(lineHeight: 20)
                ]
                (source.title as NSString).draw(
                    with: ghost.insetBy(dx: 10, dy: 6),
                    options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine],
                    attributes: attrs
                )
                ctx.restoreGState()
            }
        }
    }

    private func drawNode(
        _ node: OverviewMapNode,
        in ctx: CGContext,
        isActive: Bool,
        isHovered: Bool,
        isDropTarget: Bool,
        isDimmedByDrag: Bool,
        isEditing: Bool
    ) {
        ctx.saveGState()
        if isDimmedByDrag { ctx.setAlpha(0.4) }

        let radius: CGFloat = node.depth == 0 ? 12 : (node.depth == 1 ? 9 : 6)
        let bgPath = NSBezierPath(roundedRect: node.frame, xRadius: radius, yRadius: radius)

        if node.depth == 0 {
            OverviewMetrics.rootFill.setFill()
            bgPath.fill()
        } else if node.depth == 1 {
            OverviewMetrics.topicFill.setFill()
            bgPath.fill()
            OverviewMetrics.topicBorder.setStroke()
            bgPath.lineWidth = 1
            bgPath.stroke()
        } else {
            if node.isCard {
                (isHovered ? OverviewMetrics.hoverFill : OverviewMetrics.topicFill.withAlphaComponent(0.7)).setFill()
                bgPath.fill()
                OverviewMetrics.topicBorder.withAlphaComponent(0.6).setStroke()
                bgPath.lineWidth = 0.75
                bgPath.stroke()
            } else if isHovered {
                OverviewMetrics.hoverFill.setFill()
                bgPath.fill()
            }
            // Bottom branch stem underline for depth >= 2 topics.
            if !node.isCard {
                OverviewMetrics.branchLine.setFill()
                NSRect(x: node.frame.minX, y: node.frame.maxY - 2, width: node.frame.width, height: 1.5).fill()
            }
        }

        if isDropTarget {
            OverviewMetrics.accentStroke.withAlphaComponent(0.14).setFill()
            bgPath.fill()
            OverviewMetrics.accentStroke.setStroke()
            bgPath.lineWidth = 2
            bgPath.stroke()
        } else if isActive {
            let ring = NSBezierPath(roundedRect: node.frame.insetBy(dx: -1.5, dy: -1.5), xRadius: radius + 1.5, yRadius: radius + 1.5)
            OverviewMetrics.accentStroke.setStroke()
            ring.lineWidth = 1.75
            ring.stroke()
        }

        if !isEditing {
            if node.isCard, let icon = OverviewMetrics.symbol("doc.text", pointSize: 11.5, weight: .regular) {
                let iconRect = NSRect(
                    x: node.textRect.minX - 16,
                    y: node.textRect.minY + 3,
                    width: 13,
                    height: 14
                )
                let tinted = icon.copy() as? NSImage ?? icon
                tinted.isTemplate = true
                let color = node.isMissingFile ? OverviewMetrics.tertiaryText : OverviewMetrics.secondaryText
                NSGraphicsContext.saveGraphicsState()
                tinted.draw(in: iconRect)
                color.set()
                iconRect.fill(using: .sourceAtop)
                NSGraphicsContext.restoreGraphicsState()
            }

            let font: NSFont
            let lineHeight: CGFloat
            let textColor: NSColor
            if node.depth == 0 {
                font = OverviewMetrics.mapRootFont
                lineHeight = 28
                textColor = OverviewMetrics.rootText
            } else if node.depth == 1 {
                font = OverviewMetrics.mapBranchFont
                lineHeight = 22
                textColor = node.isMissingFile ? OverviewMetrics.tertiaryText : OverviewMetrics.primaryText
            } else {
                font = OverviewMetrics.mapLeafFont
                lineHeight = 20
                textColor = node.isMissingFile ? OverviewMetrics.tertiaryText : OverviewMetrics.primaryText
            }

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor,
                .paragraphStyle: OverviewMetrics.paragraphStyle(lineHeight: lineHeight)
            ]
            (node.title as NSString).draw(
                with: node.textRect,
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: titleAttrs
            )

            if !node.details.isEmpty && !node.detailRect.isEmpty {
                let detailColor = node.depth == 0
                    ? OverviewMetrics.rootText.withAlphaComponent(0.75)
                    : OverviewMetrics.secondaryText
                let detailAttrs: [NSAttributedString.Key: Any] = [
                    .font: OverviewMetrics.mapDetailFont,
                    .foregroundColor: detailColor,
                    .paragraphStyle: OverviewMetrics.paragraphStyle(lineHeight: 18)
                ]
                (node.details as NSString).draw(
                    with: node.detailRect,
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: detailAttrs
                )
            }
        }

        // Fold badge (always shown when collapsed; shown on hover/active when expanded).
        if !node.foldBadgeRect.isEmpty && (node.isCollapsed || isHovered || isActive) {
            let circle = NSBezierPath(ovalIn: node.foldBadgeRect)
            OverviewMetrics.topicFill.setFill()
            circle.fill()
            OverviewMetrics.branchLine.setStroke()
            circle.lineWidth = 1
            circle.stroke()

            let label = node.isCollapsed ? "\(node.childCount)" : "−"
            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: node.isCollapsed ? 9.5 : 11, weight: .medium),
                .foregroundColor: OverviewMetrics.secondaryText
            ]
            let size = (label as NSString).size(withAttributes: badgeAttrs)
            let drawOrigin = NSPoint(
                x: node.foldBadgeRect.midX - size.width / 2,
                y: node.foldBadgeRect.midY - size.height / 2
            )
            (label as NSString).draw(at: drawOrigin, withAttributes: badgeAttrs)
        }

        // Add-child badge (shown only on hover/active).
        if !node.addBadgeRect.isEmpty && (isHovered || isActive) {
            let circle = NSBezierPath(ovalIn: node.addBadgeRect)
            OverviewMetrics.topicFill.setFill()
            circle.fill()
            OverviewMetrics.branchLine.setStroke()
            circle.lineWidth = 1
            circle.stroke()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: OverviewMetrics.secondaryText
            ]
            let size = ("+" as NSString).size(withAttributes: attrs)
            ("+" as NSString).draw(
                at: NSPoint(x: node.addBadgeRect.midX - size.width / 2, y: node.addBadgeRect.midY - size.height / 2 - 0.5),
                withAttributes: attrs
            )
        }

        ctx.restoreGState()
    }
}

/// Hosts the single-view MindMap canvas in a native hardware-accelerated NSScrollView + compact zoom bar.
@MainActor
final class OverviewMindMapView: NSView {
    override var isFlipped: Bool { true }

    let scrollView = NSScrollView()
    let canvas = OverviewMindMapCanvas()
    let zoomBar = OverviewZoomBar()

    private(set) var mapLayout: OverviewMapLayout?
    private var lastLayoutKey: LayoutCacheKey?
    private(set) var layoutBuildCount = 0

    private struct LayoutCacheKey: Equatable {
        let revision: Int
        let root: OverviewNodeID
        let collapsed: Set<OverviewNodeID>
        let structure: OverviewMapStructure
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        scrollView.documentView = canvas
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.25
        scrollView.maxMagnification = 3.0
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollViewportChanged),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        addSubview(scrollView)

        zoomBar.zoomOut.invoke = { [weak self] in self?.changeZoom(by: -0.15) }
        zoomBar.zoomValue.invoke = { [weak self] in self?.setZoom(1.0) }
        zoomBar.zoomIn.invoke = { [weak self] in self?.changeZoom(by: 0.15) }
        zoomBar.fit.invoke = { [weak self] in self?.fitToWindow() }
        zoomBar.center.invoke = { [weak self] in self?.centerRoot() }
        addSubview(zoomBar)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        zoomBar.frame = NSRect(x: max(12, bounds.width - 186), y: max(12, bounds.height - 46), width: 172, height: 34)
        if let mapLayout {
            let minSize = scrollView.contentView.frame.size
            let target = CGSize(
                width: max(minSize.width, mapLayout.canvasSize.width),
                height: max(minSize.height, mapLayout.canvasSize.height)
            )
            if canvas.frame.size != target {
                canvas.setFrameSize(target)
            }
        }
        syncZoomBar()
    }

    func reload(
        index: OverviewContentIndex,
        revision: Int,
        focusedRoot: OverviewNodeID,
        collapsed: Set<OverviewNodeID>,
        structure: OverviewMapStructure,
        activeNode: OverviewNodeID?,
        editingNode: OverviewNodeID?
    ) {
        let key = LayoutCacheKey(revision: revision, root: focusedRoot, collapsed: collapsed, structure: structure)
        if lastLayoutKey != key || mapLayout == nil {
            let oldRootFrame = mapLayout?.node(for: focusedRoot)?.frame
            let oldOrigin = scrollView.contentView.bounds.origin
            let next = OverviewMapLayout.make(
                index: index,
                root: focusedRoot,
                collapsed: collapsed,
                structure: structure
            )
            lastLayoutKey = key
            mapLayout = next
            layoutBuildCount += 1
            canvas.apply(layout: next, minimumSize: scrollView.contentView.frame.size)

            // Keep focused root visually anchored across collapse/add/edit relayouts.
            if let oldRootFrame, let newRootFrame = next.node(for: focusedRoot)?.frame {
                let shifted = NSPoint(
                    x: oldOrigin.x + (newRootFrame.midX - oldRootFrame.midX),
                    y: oldOrigin.y + (newRootFrame.midY - oldRootFrame.midY)
                )
                var bounds = scrollView.contentView.bounds
                bounds.origin = shifted
                scrollView.contentView.scroll(to: scrollView.contentView.constrainBoundsRect(bounds).origin)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }
        canvas.activeNode = activeNode
        canvas.editingNode = editingNode
        syncZoomBar()
    }

    func updateSelectionAndEditing(activeNode: OverviewNodeID?, editingNode: OverviewNodeID?) {
        canvas.activeNode = activeNode
        canvas.editingNode = editingNode
    }

    func changeZoom(by delta: CGFloat) {
        setZoom(scrollView.magnification + delta)
    }

    func setZoom(_ value: CGFloat, centering canvasPoint: NSPoint? = nil) {
        let clamped = min(scrollView.maxMagnification, max(scrollView.minMagnification, value))
        let center = canvasPoint ?? NSPoint(
            x: scrollView.contentView.bounds.midX,
            y: scrollView.contentView.bounds.midY
        )
        if abs(scrollView.magnification - clamped) >= 0.001 {
            scrollView.setMagnification(clamped, centeredAt: center)
        }
        centerCanvasPoint(center)
    }

    func centerRoot() {
        guard let mapLayout, let root = mapLayout.node(for: mapLayout.root) else { return }
        centerCanvasPoint(NSPoint(x: root.frame.midX, y: root.frame.midY))
    }

    func centerNode(_ node: OverviewNodeID) {
        guard let target = mapLayout?.node(for: node) else { return }
        centerCanvasPoint(NSPoint(x: target.frame.midX, y: target.frame.midY))
    }

    func centerCanvasPoint(_ point: NSPoint) {
        let visible = scrollView.contentView.bounds.size
        var nextBounds = scrollView.contentView.bounds
        nextBounds.origin = NSPoint(x: point.x - visible.width / 2, y: point.y - visible.height / 2)
        scrollView.contentView.scroll(to: scrollView.contentView.constrainBoundsRect(nextBounds).origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        syncZoomBar()
    }

    func fitToWindow() {
        guard let content = mapLayout?.contentBounds, !content.isNull, !content.isEmpty else { return }
        let viewport = scrollView.contentView.frame.size
        guard viewport.width > 1, viewport.height > 1 else { return }
        let scale = min(1.0, min(viewport.width / (content.width + 96), viewport.height / (content.height + 96)))
        setZoom(scale, centering: NSPoint(x: content.midX, y: content.midY))
    }

    func editorFrame(for node: OverviewNodeID, details: Bool) -> NSRect? {
        guard let mapNode = mapLayout?.node(for: node) else { return nil }
        if details {
            if !mapNode.detailRect.isEmpty { return mapNode.detailRect }
            return NSRect(x: mapNode.textRect.minX, y: mapNode.textRect.maxY + 4, width: max(140, mapNode.textRect.width), height: 22)
        }
        return mapNode.textRect
    }

    @objc private func scrollViewportChanged() {
        // Lightweight zoom-label sync ONLY. Never triggers layout or canvas rebuild!
        syncZoomBar()
    }

    private func syncZoomBar() {
        zoomBar.sync(
            magnification: scrollView.magnification,
            min: scrollView.minMagnification,
            max: scrollView.maxMagnification
        )
    }
}
