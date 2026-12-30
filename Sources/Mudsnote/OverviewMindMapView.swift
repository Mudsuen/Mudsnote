import AppKit
import CoreText
import MudsnoteCore

enum OverviewMindMapDropPlacement: Equatable {
    case onto(OverviewNodeID)
    case before(OverviewNodeID, parent: OverviewNodeID)
    case after(OverviewNodeID, parent: OverviewNodeID)

    var anchorNodeID: OverviewNodeID {
        switch self {
        case .onto(let id), .before(let id, _), .after(let id, _):
            return id
        }
    }
}

@MainActor
protocol OverviewMindMapViewDelegate: AnyObject {
    func mindMapSelectNode(_ node: OverviewNodeID?)
    func mindMapFocusNode(_ node: OverviewNodeID)
    func mindMapBeginTopicEdit(_ node: OverviewNodeID, details: Bool)
    func mindMapOpenCard(_ cardID: UUID)
    func mindMapToggleBranch(_ node: OverviewNodeID)
    func mindMapCreateChild(of node: OverviewNodeID)
    func mindMapMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool
    func mindMapMoveNode(_ node: OverviewNodeID, placement: OverviewMindMapDropPlacement) -> Bool
    func mindMapCanMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool
    func mindMapContextMenu(for node: OverviewNodeID?) -> NSMenu?
    func mindMapHandleKeyDown(_ event: NSEvent) -> Bool
    func mindMapSpaceTapped()
    func mindMapToggleStructure()
}

/// Floating MudsUI-calibrated viewport HUD (structure toggle, zoom controls, fit & center).
@MainActor
final class OverviewZoomBar: NSStackView {
    let structureButton = OverviewActionButton("", symbol: "point.3.connected.trianglepath.dotted", action: {})
    let zoomOut = OverviewActionButton("", symbol: "minus", action: {})
    let zoomValue = OverviewActionButton("100%", action: {})
    let zoomIn = OverviewActionButton("", symbol: "plus", action: {})
    let fit = OverviewActionButton("", symbol: "arrow.up.left.and.arrow.down.right", action: {})
    let center = OverviewActionButton("", symbol: "scope", action: {})

    private let divider1 = NSView()
    private let divider2 = NSView()

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 2
        edgeInsets = NSEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.masksToBounds = false
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width: 0, height: -4)
        layer?.shadowOpacity = 1
        identifier = NSUserInterfaceItemIdentifier("OverviewViewportControls")

        for div in [divider1, divider2] {
            div.wantsLayer = true
            div.translatesAutoresizingMaskIntoConstraints = false
            div.widthAnchor.constraint(equalToConstant: 1).isActive = true
            div.heightAnchor.constraint(equalToConstant: 14).isActive = true
        }

        let configs: [(OverviewActionButton, String, CGFloat)] = [
            (structureButton, "切换导图结构（左右 / 向右）", 28),
            (zoomOut, "缩小 (⌘-)", 26),
            (zoomValue, "重置为 100% (⌘0)", 44),
            (zoomIn, "放大 (⌘+)", 26),
            (fit, "适应全部内容 (⌘1)", 28),
            (center, "回到中心主题 (⌘0)", 28)
        ]
        for (button, label, width) in configs {
            button.setAccessibilityLabel(label)
            button.toolTip = label
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: width).isActive = true
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        }
        zoomValue.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        structureButton.image = OverviewMetrics.symbol("point.3.connected.trianglepath.dotted", pointSize: 12.5, weight: .regular)
        zoomOut.image = OverviewMetrics.symbol("minus", pointSize: 12, weight: .medium)
        zoomIn.image = OverviewMetrics.symbol("plus", pointSize: 12, weight: .medium)
        fit.image = OverviewMetrics.symbol("arrow.up.left.and.arrow.down.right", pointSize: 11.5, weight: .regular)
        center.image = OverviewMetrics.symbol("scope", pointSize: 12.5, weight: .regular)

        addArrangedSubview(structureButton)
        addArrangedSubview(divider1)
        addArrangedSubview(zoomOut)
        addArrangedSubview(zoomValue)
        addArrangedSubview(zoomIn)
        addArrangedSubview(divider2)
        addArrangedSubview(fit)
        addArrangedSubview(center)
        setCustomSpacing(5, after: structureButton)
        setCustomSpacing(5, after: divider1)
        setCustomSpacing(5, after: zoomIn)
        setCustomSpacing(5, after: divider2)

        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = OverviewMetrics.raisedSurface.cgColor
            layer?.borderColor = OverviewMetrics.edgeStrong.cgColor
            layer?.shadowColor = OverviewMetrics.floatingShadow.cgColor
            divider1.layer?.backgroundColor = OverviewMetrics.edge.cgColor
            divider2.layer?.backgroundColor = OverviewMetrics.edge.cgColor
        }
        for button in [structureButton, zoomOut, zoomIn, fit, center] {
            button.contentTintColor = OverviewMetrics.controlActiveText
        }
        zoomValue.contentTintColor = OverviewMetrics.primaryText
    }

    func syncStructure(_ structure: OverviewMapStructure) {
        let symbol = structure == .balanced ? "point.3.connected.trianglepath.dotted" : "list.bullet.indent"
        let tip = structure == .balanced ? "当前：左右导图（点击切换为向右逻辑图）" : "当前：向右逻辑图（点击切换为左右导图）"
        structureButton.image = OverviewMetrics.symbol(symbol, pointSize: 12.5, weight: .regular)
        structureButton.toolTip = tip
        structureButton.setAccessibilityLabel(tip)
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

/// Pure single-view CoreGraphics + CoreText MindMap canvas:
/// - ZERO per-node NSViews, ZERO per-node NSTrackingAreas
/// - O(1) spatial grid hit-testing & O(visible) dirty-rect drawing
/// - Cached CoreText CTLine layouts and pre-rasterized Retina tinted SF Symbols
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
    var editingDetails = false
    var editingNode: OverviewNodeID? {
        didSet {
            guard oldValue != editingNode else { return }
            invalidateNode(oldValue)
            invalidateNode(editingNode)
        }
    }
    var highlightedNodes: Set<OverviewNodeID> = [] {
        didSet {
            guard oldValue != highlightedNodes else { return }
            for id in oldValue.symmetricDifference(highlightedNodes) {
                invalidateNode(id)
            }
        }
    }

    private enum HoverPart: Equatable {
        case none
        case body(OverviewNodeID)
        case foldBadge(OverviewNodeID)
        case addBadge(OverviewNodeID)

        var nodeID: OverviewNodeID? {
            switch self {
            case .none: return nil
            case .body(let id), .foldBadge(let id), .addBadge(let id): return id
            }
        }
    }

    private var hoverPart: HoverPart = .none
    private var hoveredNode: OverviewNodeID? { hoverPart.nodeID }
    private var hoverTrackingArea: NSTrackingArea?

    private enum DragMode {
        case none
        case pan(startInWindow: NSPoint, startOrigin: NSPoint)
        case pendingNode(node: OverviewNodeID, startInWindow: NSPoint, grabOffset: CGPoint)
        case draggingNode(node: OverviewNodeID, currentPoint: NSPoint, grabOffset: CGPoint, placement: OverviewMindMapDropPlacement?)
    }
    private var dragMode: DragMode = .none
    private var pushedClosedHandCursor = false
    private(set) var isSpacePanning = false
    private var didPanDuringSpace = false

    // Reusable scratch buffers for zero-allocation viewport queries during draw().
    private var visibleEdgeIndices: [Int] = []
    private var visibleNodeIndices: [Int] = []

    // Pre-shaped CoreText line cache keyed by (nodeIndex, isDetail) for the active layout + appearance.
    private struct ShapedText {
        let lines: [CTLine]
        let lineHeight: CGFloat
        let ascents: [CGFloat]
    }
    private struct TextCacheKey: Hashable {
        let nodeID: OverviewNodeID
        let isDetail: Bool
    }
    private var shapedTextCache: [TextCacheKey: ShapedText] = [:]
    private var cachedTextIsDark: Bool?

    func apply(layout: OverviewMapLayout, minimumSize: CGSize) {
        mapLayout = layout
        shapedTextCache.removeAll(keepingCapacity: true)
        let targetSize = CGSize(
            width: max(minimumSize.width, layout.canvasSize.width),
            height: max(minimumSize.height, layout.canvasSize.height)
        )
        if frame.size != targetSize {
            setFrameSize(targetSize)
        }
        needsDisplay = true
    }

    func invalidateAppearanceCaches() {
        shapedTextCache.removeAll(keepingCapacity: true)
        cachedTextIsDark = nil
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        invalidateAppearanceCaches()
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

    private func setClosedHandCursor(_ active: Bool) {
        guard pushedClosedHandCursor != active else { return }
        pushedClosedHandCursor = active
        if active {
            NSCursor.closedHand.push()
        } else {
            NSCursor.pop()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            isSpacePanning = false
            didPanDuringSpace = false
            dragMode = .none
            setClosedHandCursor(false)
        }
    }

    override func resignFirstResponder() -> Bool {
        isSpacePanning = false
        didPanDuringSpace = false
        setClosedHandCursor(false)
        return super.resignFirstResponder()
    }

    override func mouseMoved(with event: NSEvent) {
        if isSpacePanning {
            NSCursor.openHand.set()
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        setHoverPart(hitTestHoverPart(at: point))
    }

    override func mouseExited(with event: NSEvent) {
        setHoverPart(.none)
    }

    private func setHoverPart(_ next: HoverPart) {
        guard hoverPart != next else { return }
        let oldNode = hoverPart.nodeID
        let newNode = next.nodeID
        hoverPart = next
        invalidateNode(oldNode)
        if newNode != oldNode {
            invalidateNode(newNode)
        }
        switch next {
        case .foldBadge, .addBadge:
            NSCursor.pointingHand.set()
        case .body(let id) where id.isCard:
            NSCursor.pointingHand.set()
        default:
            NSCursor.arrow.set()
        }
    }

    private func invalidateNode(_ id: OverviewNodeID?) {
        guard let id, let node = mapLayout?.node(for: id) else { return }
        setNeedsDisplay(node.hitBounds.insetBy(dx: -10, dy: -10))
    }

    private enum HitResult {
        case foldBadge(OverviewNodeID)
        case addBadge(OverviewNodeID)
        case node(OverviewMapNode)
        case blank
    }

    private func hitTestElement(at point: NSPoint) -> HitResult {
        guard let mapLayout else { return .blank }
        let candidates = mapLayout.spatialGrid.candidateNodeIndices(at: point)
        for idx in candidates.reversed() {
            let node = mapLayout.nodes[idx]
            guard node.hitBounds.contains(point) else { continue }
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

    private func hitTestHoverPart(at point: NSPoint) -> HoverPart {
        guard let mapLayout else { return .none }
        let candidates = mapLayout.spatialGrid.candidateNodeIndices(at: point)
        for idx in candidates.reversed() {
            let node = mapLayout.nodes[idx]
            guard node.hitBounds.contains(point) else { continue }
            if !node.foldBadgeRect.isEmpty && (node.isCollapsed || node.id == hoveredNode || node.id == activeNode),
               node.foldBadgeRect.insetBy(dx: -3, dy: -3).contains(point) {
                return .foldBadge(node.id)
            }
            if !node.addBadgeRect.isEmpty && (node.id == hoveredNode || node.id == activeNode),
               node.addBadgeRect.insetBy(dx: -3, dy: -3).contains(point) {
                return .addBadge(node.id)
            }
            return .body(node.id)
        }
        return .none
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if isSpacePanning {
            didPanDuringSpace = true
            let origin = enclosingScrollView?.contentView.bounds.origin ?? .zero
            dragMode = .pan(startInWindow: event.locationInWindow, startOrigin: origin)
            setClosedHandCursor(true)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        switch hitTestElement(at: point) {
        case .foldBadge(let id):
            dragMode = .none
            delegate?.mindMapToggleBranch(id)
        case .addBadge(let id):
            dragMode = .none
            delegate?.mindMapCreateChild(of: id)
        case .node(let node):
            if event.modifierFlags.contains(.command) && !node.isCard {
                dragMode = .none
                delegate?.mindMapFocusNode(node.id)
                return
            }
            if event.clickCount >= 2 {
                dragMode = .none
                if case .card(let cardID) = node.id {
                    delegate?.mindMapOpenCard(cardID)
                } else if !node.isUnassigned {
                    delegate?.mindMapBeginTopicEdit(node.id, details: false)
                }
                return
            }
            delegate?.mindMapSelectNode(node.id)
            if node.id != mapLayout?.root && !node.isUnassigned {
                let offset = CGPoint(x: point.x - node.frame.minX, y: point.y - node.frame.minY)
                dragMode = .pendingNode(node: node.id, startInWindow: event.locationInWindow, grabOffset: offset)
            } else {
                dragMode = .none
            }
        case .blank:
            delegate?.mindMapSelectNode(nil)
            let origin = enclosingScrollView?.contentView.bounds.origin ?? .zero
            dragMode = .pan(startInWindow: event.locationInWindow, startOrigin: origin)
            setClosedHandCursor(true)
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
            let placement = validDropPlacement(for: node, at: point)
            dragMode = .draggingNode(node: node, currentPoint: point, grabOffset: grabOffset, placement: placement)
            setClosedHandCursor(true)
            invalidateNode(node)
            invalidateDropPlacement(placement)
            setNeedsDisplay(dragGhostRect(for: node, point: point, grabOffset: grabOffset).insetBy(dx: -16, dy: -16))
        case .draggingNode(let node, let oldPoint, let grabOffset, let oldPlacement):
            let point = convert(event.locationInWindow, from: nil)
            let placement = validDropPlacement(for: node, at: point)
            let oldGhost = dragGhostRect(for: node, point: oldPoint, grabOffset: grabOffset)
            let newGhost = dragGhostRect(for: node, point: point, grabOffset: grabOffset)
            dragMode = .draggingNode(node: node, currentPoint: point, grabOffset: grabOffset, placement: placement)
            if oldPlacement != placement {
                invalidateDropPlacement(oldPlacement)
                invalidateDropPlacement(placement)
            }
            setNeedsDisplay(oldGhost.union(newGhost).insetBy(dx: -24, dy: -24))
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch dragMode {
        case .draggingNode(let node, let lastPoint, let grabOffset, let placement):
            setClosedHandCursor(false)
            dragMode = .none
            invalidateNode(node)
            invalidateDropPlacement(placement)
            setNeedsDisplay(dragGhostRect(for: node, point: lastPoint, grabOffset: grabOffset).insetBy(dx: -24, dy: -24))
            if let placement {
                _ = delegate?.mindMapMoveNode(node, placement: placement)
            }
        case .pan:
            setClosedHandCursor(false)
            dragMode = .none
            if isSpacePanning {
                NSCursor.openHand.set()
            }
        case .pendingNode, .none:
            dragMode = .none
        }
    }

    override func keyDown(with event: NSEvent) {
        if case .draggingNode(let node, let lastPoint, let grabOffset, let placement) = dragMode, event.keyCode == 53 {
            setClosedHandCursor(false)
            dragMode = .none
            invalidateNode(node)
            invalidateDropPlacement(placement)
            setNeedsDisplay(dragGhostRect(for: node, point: lastPoint, grabOffset: grabOffset).insetBy(dx: -24, dy: -24))
            return
        }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.numericPad, .function])
        if event.keyCode == 49, modifiers.isEmpty {
            if !event.isARepeat && !isSpacePanning {
                isSpacePanning = true
                didPanDuringSpace = false
                NSCursor.openHand.set()
            }
            return
        }
        if delegate?.mindMapHandleKeyDown(event) == true { return }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49, isSpacePanning {
            let panned = didPanDuringSpace
            isSpacePanning = false
            didPanDuringSpace = false
            if case .pan = dragMode {
                dragMode = .none
            }
            setClosedHandCursor(false)
            NSCursor.arrow.set()
            if !panned {
                delegate?.mindMapSpaceTapped()
            }
            return
        }
        super.keyUp(with: event)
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

    private func invalidateDropPlacement(_ placement: OverviewMindMapDropPlacement?) {
        guard let placement, let node = mapLayout?.node(for: placement.anchorNodeID) else { return }
        setNeedsDisplay(node.hitBounds.insetBy(dx: -18, dy: -18))
    }

    func validDropPlacement(for dragged: OverviewNodeID, at point: NSPoint) -> OverviewMindMapDropPlacement? {
        guard let mapLayout else { return nil }
        let candidates = mapLayout.spatialGrid.candidateNodeIndices(at: point)
        for idx in candidates.reversed() {
            let candidate = mapLayout.nodes[idx]
            guard candidate.id != dragged else { continue }
            guard candidate.frame.insetBy(dx: -10, dy: -9).contains(point) else { continue }

            // Non-root sibling top/bottom 25% edges trigger sibling insertion before/after.
            if candidate.id != mapLayout.root,
               !candidate.isUnassigned,
               let parentID = candidate.parentID,
               delegate?.mindMapCanMoveNode(dragged, to: parentID) == true {
                let edgeBand = max(7, candidate.frame.height * 0.25)
                if point.y <= candidate.frame.minY + edgeBand {
                    return .before(candidate.id, parent: parentID)
                }
                if point.y >= candidate.frame.maxY - edgeBand {
                    return .after(candidate.id, parent: parentID)
                }
            }
            if delegate?.mindMapCanMoveNode(dragged, to: candidate.id) == true {
                return .onto(candidate.id)
            }
            return nil
        }
        return nil
    }

    private func dragGhostRect(for nodeID: OverviewNodeID, point: NSPoint, grabOffset: CGPoint) -> CGRect {
        let size = mapLayout?.node(for: nodeID)?.frame.size ?? CGSize(width: 120, height: 34)
        return CGRect(x: point.x - grabOffset.x, y: point.y - grabOffset.y, width: size.width, height: size.height)
    }

    // MARK: - CoreText Text Shaping & Drawing

    private func shapedText(
        for nodeID: OverviewNodeID,
        isDetail: Bool,
        text: String,
        rect: CGRect,
        font: NSFont,
        lineHeight: CGFloat,
        color: NSColor
    ) -> ShapedText {
        let key = TextCacheKey(nodeID: nodeID, isDetail: isDetail)
        if let cached = shapedTextCache[key] { return cached }

        let attr = NSAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: OverviewMetrics.paragraphStyle(lineHeight: lineHeight)
            ]
        )
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        let box = CGRect(x: 0, y: 0, width: max(1, rect.width + 1), height: 100_000)
        let path = CGPath(rect: box, transform: nil)
        let ctFrame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
        let rawLines = CTFrameGetLines(ctFrame) as NSArray
        var lines: [CTLine] = []
        var ascents: [CGFloat] = []
        lines.reserveCapacity(rawLines.count)
        ascents.reserveCapacity(rawLines.count)
        for case let line as CTLine in rawLines {
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            lines.append(line)
            // Center optical glyph height cleanly inside `lineHeight`.
            let baselineOffset = (lineHeight + ascent - descent) / 2
            ascents.append(baselineOffset)
        }
        let result = ShapedText(lines: lines, lineHeight: lineHeight, ascents: ascents)
        shapedTextCache[key] = result
        return result
    }

    private func drawShapedText(_ shaped: ShapedText, in rect: CGRect, ctx: CGContext) {
        guard !shaped.lines.isEmpty else { return }
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for i in shaped.lines.indices {
            let y = rect.minY + CGFloat(i) * shaped.lineHeight + shaped.ascents[i]
            ctx.textPosition = CGPoint(x: rect.minX, y: y)
            CTLineDraw(shaped.lines[i], ctx)
        }
        ctx.restoreGState()
    }

    private func drawCGImageFlipped(_ cgImage: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cgImage, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    // MARK: - CoreGraphics Viewport-Culled Drawing (O(visible))

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let isDark = OverviewMetrics.isDarkAppearance(effectiveAppearance)
        if cachedTextIsDark != isDark {
            shapedTextCache.removeAll(keepingCapacity: true)
            cachedTextIsDark = isDark
        }

        ctx.setFillColor(OverviewMetrics.background.cgColor)
        ctx.fill(dirtyRect)

        guard let mapLayout else { return }
        let backingScale = window?.backingScaleFactor ?? 2.0

        // 1. Batched organic Bézier connector curves (O(visible) via spatial grid).
        mapLayout.spatialGrid.queryEdgeIndices(in: dirtyRect, into: &visibleEdgeIndices)
        drawVisibleEdges(in: ctx, dirtyRect: dirtyRect, layout: mapLayout, isDark: isDark)

        let draggedID: OverviewNodeID?
        let dropPlacement: OverviewMindMapDropPlacement?
        let dropTargetID: OverviewNodeID?
        if case .draggingNode(let id, _, _, let placement) = dragMode {
            draggedID = id
            dropPlacement = placement
            if case .onto(let target) = placement {
                dropTargetID = target
            } else {
                dropTargetID = nil
            }
        } else {
            draggedID = nil
            dropPlacement = nil
            dropTargetID = nil
        }

        // 2. Visible nodes only (O(visible) via spatial grid).
        mapLayout.spatialGrid.queryNodeIndices(in: dirtyRect, into: &visibleNodeIndices)
        for idx in visibleNodeIndices {
            let node = mapLayout.nodes[idx]
            guard node.hitBounds.intersects(dirtyRect) else { continue }
            drawNode(
                node,
                in: ctx,
                isDark: isDark,
                backingScale: backingScale,
                isActive: node.id == activeNode,
                isHovered: node.id == hoveredNode,
                isHighlighted: highlightedNodes.contains(node.id),
                isDropTarget: node.id == dropTargetID,
                isDimmedByDrag: node.id == draggedID,
                isEditing: node.id == editingNode
            )
        }

        // 2b. Crisp XMind/Mubu sibling reorder insertion bar (before/after).
        if let dropPlacement {
            switch dropPlacement {
            case .before(let siblingID, _), .after(let siblingID, _):
                if let sibling = mapLayout.node(for: siblingID) {
                    let isBefore: Bool
                    if case .before = dropPlacement { isBefore = true } else { isBefore = false }
                    let barY = isBefore ? (sibling.frame.minY - 5) : (sibling.frame.maxY + 5)
                    let startX = sibling.frame.minX
                    let endX = sibling.frame.maxX
                    let indicatorRect = CGRect(x: startX - 6, y: barY - 6, width: (endX - startX) + 12, height: 12)
                    if indicatorRect.intersects(dirtyRect) {
                        ctx.saveGState()
                        ctx.setStrokeColor(OverviewMetrics.accentStroke.cgColor)
                        ctx.setFillColor(OverviewMetrics.accentStroke.cgColor)
                        ctx.setLineWidth(2)
                        ctx.setLineCap(.round)
                        ctx.move(to: CGPoint(x: startX + 3, y: barY))
                        ctx.addLine(to: CGPoint(x: endX, y: barY))
                        ctx.strokePath()
                        ctx.fillEllipse(in: CGRect(x: startX - 3, y: barY - 3, width: 6, height: 6))
                        ctx.restoreGState()
                    }
                }
            case .onto:
                break
            }
        }

        // 3. Floating drag ghost preview.
        if case .draggingNode(let id, let currentPoint, let grabOffset, _) = dragMode,
           let source = mapLayout.node(for: id) {
            let ghost = dragGhostRect(for: id, point: currentPoint, grabOffset: grabOffset)
            if ghost.intersects(dirtyRect) {
                ctx.saveGState()
                ctx.setAlpha(0.88)
                let path = CGPath(roundedRect: ghost, cornerWidth: 10, cornerHeight: 10, transform: nil)
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -4),
                    blur: 14,
                    color: OverviewMetrics.floatingShadow.cgColor
                )
                ctx.addPath(path)
                ctx.setFillColor(OverviewMetrics.raisedSurface.cgColor)
                ctx.fillPath()
                ctx.setShadow(offset: .zero, blur: 0, color: nil)
                ctx.addPath(path)
                ctx.setStrokeColor(OverviewMetrics.accentStroke.cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokePath()
                let ghostAttrs: [NSAttributedString.Key: Any] = [
                    .font: OverviewMetrics.mapLeafFont,
                    .foregroundColor: OverviewMetrics.primaryText,
                    .paragraphStyle: OverviewMetrics.paragraphStyle(lineHeight: 20, lineBreakMode: .byTruncatingTail)
                ]
                (source.title as NSString).draw(
                    with: ghost.insetBy(dx: 12, dy: max(4, (ghost.height - 20) / 2)),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                    attributes: ghostAttrs
                )
                ctx.restoreGState()
            }
        }
    }

    private func drawVisibleEdges(
        in ctx: CGContext,
        dirtyRect: CGRect,
        layout: OverviewMapLayout,
        isDark: Bool
    ) {
        guard !visibleEdgeIndices.isEmpty else { return }

        struct EdgeBucketKey: Hashable {
            let depthTier: UInt8 // 0 = root->L1, 1 = L1->L2, 2 = deep
            let accentIndex: Int8 // -1 = neutral/unassigned, 0..<6 = branch accent
            let isDashed: Bool
        }

        var buckets: [EdgeBucketKey: [OverviewMapEdge]] = [:]
        buckets.reserveCapacity(12)

        for idx in visibleEdgeIndices {
            let edge = layout.edges[idx]
            guard edge.bounds.intersects(dirtyRect) else { continue }
            let tier: UInt8 = edge.depth == 0 ? 0 : (edge.depth == 1 ? 1 : 2)
            let accent: Int8 = edge.branchAccentIndex.map { Int8($0) } ?? -1
            let isDashed = edge.childID == .unassigned || edge.parentID == .unassigned
            let key = EdgeBucketKey(depthTier: tier, accentIndex: accent, isDashed: isDashed)
            buckets[key, default: []].append(edge)
        }

        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        for (key, groupEdges) in buckets {
            let lineWidth: CGFloat
            let alpha: CGFloat
            switch key.depthTier {
            case 0:
                lineWidth = 2.0
                alpha = isDark ? 0.50 : 0.44
            case 1:
                lineWidth = 1.5
                alpha = isDark ? 0.36 : 0.32
            default:
                lineWidth = 1.25
                alpha = isDark ? 0.28 : 0.24
            }

            let strokeColor: NSColor
            if key.accentIndex >= 0 {
                strokeColor = OverviewMetrics.branchAccent(for: Int(key.accentIndex)).withAlphaComponent(alpha)
            } else {
                strokeColor = OverviewMetrics.branchLine
            }

            ctx.setStrokeColor(strokeColor.cgColor)
            ctx.setLineWidth(lineWidth)
            if key.isDashed {
                ctx.setLineDash(phase: 0, lengths: [4, 3])
            } else {
                ctx.setLineDash(phase: 0, lengths: [])
            }
            for edge in groupEdges {
                ctx.move(to: edge.start)
                if abs(edge.start.y - edge.end.y) < 0.5 {
                    ctx.addLine(to: edge.end)
                } else {
                    let ctrlOffset = abs(edge.end.x - edge.start.x) * 0.48
                    ctx.addCurve(
                        to: edge.end,
                        control1: CGPoint(x: edge.start.x + edge.side * ctrlOffset, y: edge.start.y),
                        control2: CGPoint(x: edge.end.x - edge.side * ctrlOffset, y: edge.end.y)
                    )
                }
            }
            ctx.strokePath()
        }

        ctx.restoreGState()
    }

    private func drawNode(
        _ node: OverviewMapNode,
        in ctx: CGContext,
        isDark: Bool,
        backingScale: CGFloat,
        isActive: Bool,
        isHovered: Bool,
        isHighlighted: Bool,
        isDropTarget: Bool,
        isDimmedByDrag: Bool,
        isEditing: Bool
    ) {
        ctx.saveGState()
        if isDimmedByDrag { ctx.setAlpha(0.38) }

        let radius: CGFloat
        if node.depth == 0 {
            radius = 14
        } else if node.isCard {
            radius = 9
        } else if node.depth == 1 {
            radius = 11
        } else {
            radius = 8
        }

        let bgPath = CGPath(roundedRect: node.frame, cornerWidth: radius, cornerHeight: radius, transform: nil)

        // 1. Node surface fill & hairline border (MudsUI Paper, Ink, and Hairlines).
        if node.depth == 0 {
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -3),
                blur: 12,
                color: NSColor.black.withAlphaComponent(isDark ? 0.38 : 0.12).cgColor
            )
            ctx.addPath(bgPath)
            ctx.setFillColor(OverviewMetrics.rootFill.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        } else if node.isUnassigned {
            ctx.addPath(bgPath)
            ctx.setFillColor((isHovered ? OverviewMetrics.topicFill : OverviewMetrics.surface2).cgColor)
            ctx.fillPath()
            ctx.saveGState()
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.addPath(bgPath)
            ctx.setStrokeColor((isHovered ? OverviewMetrics.edgeStrong : OverviewMetrics.edge).cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
            ctx.restoreGState()
        } else if node.isCard {
            ctx.addPath(bgPath)
            ctx.setFillColor(OverviewMetrics.topicFill.cgColor)
            ctx.fillPath()
            if isHovered {
                ctx.addPath(bgPath)
                ctx.setFillColor(OverviewMetrics.hoverFill.cgColor)
                ctx.fillPath()
            }
            ctx.addPath(bgPath)
            ctx.setStrokeColor((isHovered ? OverviewMetrics.edgeStrong : OverviewMetrics.edge).cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
        } else if node.depth == 1 {
            ctx.addPath(bgPath)
            ctx.setFillColor(OverviewMetrics.topicFill.cgColor)
            ctx.fillPath()
            if isHovered {
                ctx.addPath(bgPath)
                ctx.setFillColor(OverviewMetrics.hoverFill.cgColor)
                ctx.fillPath()
            }
            ctx.addPath(bgPath)
            ctx.setStrokeColor((isHovered ? OverviewMetrics.edgeStrong : OverviewMetrics.edge).cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()

            // Subtle top specular hairline matching MudsUI paper cards.
            let specY = node.frame.minY + 0.75
            ctx.setStrokeColor(OverviewMetrics.edgeHighlight.cgColor)
            ctx.setLineWidth(0.75)
            ctx.move(to: CGPoint(x: node.frame.minX + radius, y: specY))
            ctx.addLine(to: CGPoint(x: node.frame.maxX - radius, y: specY))
            ctx.strokePath()
        } else {
            // Depth >= 2 subtopic: airy, calm pill — crisp surface2 at rest, lifts cleanly on hover.
            ctx.addPath(bgPath)
            ctx.setFillColor((isHovered || isActive ? OverviewMetrics.topicFill : OverviewMetrics.surface2).cgColor)
            ctx.fillPath()
            ctx.addPath(bgPath)
            ctx.setStrokeColor((isHovered || isActive ? OverviewMetrics.edgeStrong : OverviewMetrics.edge).cgColor)
            ctx.setLineWidth(0.75)
            ctx.strokePath()
        }

        // 2. Search highlight / Drop target / Active focus ring.
        if isHighlighted && !isActive {
            ctx.addPath(bgPath)
            ctx.setFillColor(OverviewMetrics.warningWash.cgColor)
            ctx.fillPath()
            ctx.addPath(bgPath)
            ctx.setStrokeColor(OverviewMetrics.warningColor.withAlphaComponent(0.75).cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokePath()
        }

        if isDropTarget {
            ctx.addPath(bgPath)
            ctx.setFillColor(OverviewMetrics.accentStroke.withAlphaComponent(0.14).cgColor)
            ctx.fillPath()
            ctx.addPath(bgPath)
            ctx.setStrokeColor(OverviewMetrics.accentStroke.cgColor)
            ctx.setLineWidth(2)
            ctx.strokePath()
        } else if isActive {
            let ringRect = node.frame.insetBy(dx: -1.75, dy: -1.75)
            let ringPath = CGPath(roundedRect: ringRect, cornerWidth: radius + 1.75, cornerHeight: radius + 1.75, transform: nil)
            ctx.addPath(ringPath)
            ctx.setStrokeColor(OverviewMetrics.accentStroke.cgColor)
            ctx.setLineWidth(1.75)
            ctx.strokePath()
        }

        // 3. Leading semantic visual cue (branch accent dot, note icon well, or unassigned tray icon).
        do {
            if node.isCard {
                let chipSize: CGFloat = 18
                let chipRect = CGRect(
                    x: node.textRect.minX - 24,
                    y: node.textRect.minY + (min(20, node.textRect.height) - chipSize) / 2,
                    width: chipSize,
                    height: chipSize
                )
                let chipPath = CGPath(roundedRect: chipRect, cornerWidth: 5, cornerHeight: 5, transform: nil)
                let chipBg = node.isMissingFile
                    ? OverviewMetrics.warningWash
                    : (isHovered || isActive ? OverviewMetrics.accentStroke.withAlphaComponent(0.14) : OverviewMetrics.hoverFill)
                ctx.addPath(chipPath)
                ctx.setFillColor(chipBg.cgColor)
                ctx.fillPath()

                let symbolName = node.isMissingFile ? "exclamationmark.triangle.fill" : "doc.text"
                let tintTag: OverviewMetrics.SymbolTintTag = node.isMissingFile
                    ? .warning
                    : ((isHovered || isActive) ? .pick : .ink3)
                let tintColor = node.isMissingFile
                    ? OverviewMetrics.warningColor
                    : ((isHovered || isActive) ? OverviewMetrics.accentStroke : OverviewMetrics.secondaryText)

                if let cgImg = OverviewMetrics.tintedSymbolCGImage(
                    symbolName,
                    pointSize: 10.5,
                    weight: .medium,
                    tintTag: tintTag,
                    tintColor: tintColor,
                    isDark: isDark,
                    backingScale: backingScale
                ) {
                    let imgW = CGFloat(cgImg.width) / backingScale
                    let imgH = CGFloat(cgImg.height) / backingScale
                    let iconRect = CGRect(
                        x: chipRect.midX - imgW / 2,
                        y: chipRect.midY - imgH / 2,
                        width: imgW,
                        height: imgH
                    )
                    drawCGImageFlipped(cgImg, in: iconRect, ctx: ctx)
                }
            } else if node.isUnassigned {
                if let cgImg = OverviewMetrics.tintedSymbolCGImage(
                    "tray",
                    pointSize: 11.5,
                    weight: .regular,
                    tintTag: .ink4,
                    tintColor: OverviewMetrics.tertiaryText,
                    isDark: isDark,
                    backingScale: backingScale
                ) {
                    let imgW = CGFloat(cgImg.width) / backingScale
                    let imgH = CGFloat(cgImg.height) / backingScale
                    let iconRect = CGRect(
                        x: node.textRect.minX - 18 + (14 - imgW) / 2,
                        y: node.textRect.minY + (min(21, node.textRect.height) - imgH) / 2,
                        width: imgW,
                        height: imgH
                    )
                    drawCGImageFlipped(cgImg, in: iconRect, ctx: ctx)
                }
            } else if node.depth == 1 {
                let dotSize: CGFloat = 6.5
                let dotRect = CGRect(
                    x: node.textRect.minX - 14,
                    y: node.textRect.minY + (min(21, node.textRect.height) - dotSize) / 2,
                    width: dotSize,
                    height: dotSize
                )
                ctx.setFillColor(OverviewMetrics.branchAccent(for: node.branchAccentIndex).cgColor)
                ctx.fillEllipse(in: dotRect)
            }

            // 4. Cached CoreText Title & Details.
            let font: NSFont
            let lineHeight: CGFloat
            let textColor: NSColor
            if node.depth == 0 {
                font = OverviewMetrics.mapRootFont
                lineHeight = 26
                textColor = OverviewMetrics.rootText
            } else if node.depth == 1 {
                font = OverviewMetrics.mapBranchFont
                lineHeight = 21
                textColor = node.isUnassigned
                    ? OverviewMetrics.secondaryText
                    : (node.isMissingFile ? OverviewMetrics.secondaryText : OverviewMetrics.primaryText)
            } else {
                font = OverviewMetrics.mapLeafFont
                lineHeight = 20
                textColor = node.isMissingFile ? OverviewMetrics.secondaryText : OverviewMetrics.primaryText
            }

            if !isEditing || editingDetails {
                let titleShaped = shapedText(
                    for: node.id,
                    isDetail: false,
                    text: node.title,
                    rect: node.textRect,
                    font: font,
                    lineHeight: lineHeight,
                    color: textColor
                )
                drawShapedText(titleShaped, in: node.textRect, ctx: ctx)
            }

            if (!isEditing || !editingDetails) && !node.details.isEmpty && !node.detailRect.isEmpty {
                let detailColor = node.depth == 0
                    ? OverviewMetrics.rootText.withAlphaComponent(0.72)
                    : OverviewMetrics.secondaryText
                let detailShaped = shapedText(
                    for: node.id,
                    isDetail: true,
                    text: node.details,
                    rect: node.detailRect,
                    font: OverviewMetrics.mapDetailFont,
                    lineHeight: 17,
                    color: detailColor
                )
                drawShapedText(detailShaped, in: node.detailRect, ctx: ctx)
            }

            // 5. Inline semantic "缺失" badge for missing files (never alters title string!).
            if node.isMissingFile && !node.missingBadgeRect.isEmpty {
                let bRect = node.missingBadgeRect
                let pillPath = CGPath(roundedRect: bRect, cornerWidth: bRect.height / 2, cornerHeight: bRect.height / 2, transform: nil)
                ctx.addPath(pillPath)
                ctx.setFillColor(OverviewMetrics.warningWash.cgColor)
                ctx.fillPath()

                let badgeAttrs: [NSAttributedString.Key: Any] = [
                    .font: OverviewMetrics.mapMissingBadgeFont,
                    .foregroundColor: OverviewMetrics.warningColor
                ]
                let label = "缺失" as NSString
                let size = label.size(withAttributes: badgeAttrs)
                label.draw(
                    at: NSPoint(x: bRect.midX - size.width / 2, y: bRect.midY - size.height / 2),
                    withAttributes: badgeAttrs
                )
            }
        }

        // 6. Fold / Count pill (always shown when collapsed; shown on hover/active when expanded).
        if !node.foldBadgeRect.isEmpty && (node.isCollapsed || isHovered || isActive) {
            let bRect = node.foldBadgeRect
            let isBadgeHovered = hoverPart == .foldBadge(node.id)
            let pillPath = CGPath(roundedRect: bRect, cornerWidth: bRect.height / 2, cornerHeight: bRect.height / 2, transform: nil)

            if node.isCollapsed {
                let accent = node.branchAccentIndex.map { OverviewMetrics.branchAccent(for: $0) }
                let fillColor = isBadgeHovered
                    ? (accent?.withAlphaComponent(0.24) ?? OverviewMetrics.selectionFill)
                    : (accent?.withAlphaComponent(0.14) ?? OverviewMetrics.raisedSurface)
                let strokeColor = accent?.withAlphaComponent(isBadgeHovered ? 0.7 : 0.45) ?? OverviewMetrics.edgeStrong

                ctx.addPath(pillPath)
                ctx.setFillColor(fillColor.cgColor)
                ctx.fillPath()
                ctx.addPath(pillPath)
                ctx.setStrokeColor(strokeColor.cgColor)
                ctx.setLineWidth(1)
                ctx.strokePath()

                let countLabel = "\(max(node.childCount, node.descendantCount))" as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: OverviewMetrics.mapBadgeFont,
                    .foregroundColor: accent ?? OverviewMetrics.controlActiveText
                ]
                let size = countLabel.size(withAttributes: attrs)
                countLabel.draw(
                    at: NSPoint(x: bRect.midX - size.width / 2, y: bRect.midY - size.height / 2),
                    withAttributes: attrs
                )
            } else {
                ctx.addPath(pillPath)
                ctx.setFillColor((isBadgeHovered ? OverviewMetrics.selectionFill : OverviewMetrics.raisedSurface).cgColor)
                ctx.fillPath()
                ctx.addPath(pillPath)
                ctx.setStrokeColor((isBadgeHovered ? OverviewMetrics.accentStroke : OverviewMetrics.edgeStrong).cgColor)
                ctx.setLineWidth(1)
                ctx.strokePath()

                // Crisp vector minus sign (zero font baseline drift).
                ctx.setStrokeColor((isBadgeHovered ? OverviewMetrics.primaryText : OverviewMetrics.secondaryText).cgColor)
                ctx.setLineWidth(1.3)
                ctx.setLineCap(.round)
                let half: CGFloat = 3.5
                ctx.move(to: CGPoint(x: bRect.midX - half, y: bRect.midY))
                ctx.addLine(to: CGPoint(x: bRect.midX + half, y: bRect.midY))
                ctx.strokePath()
            }
        }

        // 7. Add-child pill (shown on hover/active, guaranteed strictly inside gap without touching child nodes).
        if !node.addBadgeRect.isEmpty && (isHovered || isActive) {
            let bRect = node.addBadgeRect
            let isBadgeHovered = hoverPart == .addBadge(node.id)
            let pillPath = CGPath(ellipseIn: bRect, transform: nil)
            ctx.addPath(pillPath)
            ctx.setFillColor((isBadgeHovered ? OverviewMetrics.accentStroke : OverviewMetrics.raisedSurface).cgColor)
            ctx.fillPath()
            ctx.addPath(pillPath)
            ctx.setStrokeColor((isBadgeHovered ? OverviewMetrics.accentStroke : OverviewMetrics.edgeStrong).cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()

            // Crisp vector plus sign.
            ctx.setStrokeColor((isBadgeHovered ? OverviewMetrics.rootText : OverviewMetrics.secondaryText).cgColor)
            ctx.setLineWidth(1.3)
            ctx.setLineCap(.round)
            let half: CGFloat = 3.25
            ctx.move(to: CGPoint(x: bRect.midX - half, y: bRect.midY))
            ctx.addLine(to: CGPoint(x: bRect.midX + half, y: bRect.midY))
            ctx.move(to: CGPoint(x: bRect.midX, y: bRect.midY - half))
            ctx.addLine(to: CGPoint(x: bRect.midX, y: bRect.midY + half))
            ctx.strokePath()
        }

        ctx.restoreGState()
    }
}

/// Hosts the single-view MindMap canvas in a native hardware-accelerated NSScrollView + MudsUI floating HUD.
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
        let draft: OverviewMapDraft?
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

        zoomBar.structureButton.invoke = { [weak self] in self?.canvas.delegate?.mindMapToggleStructure() }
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
        let barSize = zoomBar.fittingSize
        let barWidth = max(214, ceil(barSize.width))
        let barHeight: CGFloat = 36
        zoomBar.frame = NSRect(
            x: max(14, bounds.width - barWidth - 16),
            y: max(14, bounds.height - barHeight - 16),
            width: barWidth,
            height: barHeight
        )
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
        draft: OverviewMapDraft?
    ) {
        zoomBar.syncStructure(structure)
        let key = LayoutCacheKey(revision: revision, root: focusedRoot, collapsed: collapsed, structure: structure, draft: draft)
        if lastLayoutKey != key || mapLayout == nil {
            let oldRootFrame = mapLayout?.node(for: focusedRoot)?.frame
            let oldOrigin = scrollView.contentView.bounds.origin
            let next = OverviewMapLayout.make(
                index: index,
                root: focusedRoot,
                collapsed: collapsed,
                structure: structure,
                draft: draft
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
        canvas.editingDetails = draft?.details == true
        canvas.editingNode = draft?.node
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

    /// Pans smoothly by the minimal delta needed to keep `node` comfortably in view without
    /// jarring re-centering jumps during keyboard navigation or topic insertion.
    func ensureNodeVisible(_ node: OverviewNodeID, padding: CGFloat = 72) {
        guard let target = mapLayout?.node(for: node) else { return }
        let visible = scrollView.contentView.bounds
        guard visible.width > 1, visible.height > 1 else { return }
        let padded = target.frame.insetBy(dx: -padding, dy: -padding)
        if visible.contains(padded) { return }

        var origin = visible.origin
        if padded.width >= visible.width {
            origin.x = target.frame.midX - visible.width / 2
        } else if padded.minX < visible.minX {
            origin.x = padded.minX
        } else if padded.maxX > visible.maxX {
            origin.x = padded.maxX - visible.width
        }

        if padded.height >= visible.height {
            origin.y = target.frame.midY - visible.height / 2
        } else if padded.minY < visible.minY {
            origin.y = padded.minY
        } else if padded.maxY > visible.maxY {
            origin.y = padded.maxY - visible.height
        }

        var nextBounds = visible
        nextBounds.origin = origin
        scrollView.contentView.scroll(to: scrollView.contentView.constrainBoundsRect(nextBounds).origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        syncZoomBar()
    }

    func centerCanvasPoint(_ point: NSPoint) {
        let visible = scrollView.contentView.bounds.size
        var nextBounds = scrollView.contentView.bounds
        nextBounds.origin = NSPoint(x: point.x - visible.width / 2, y: point.y - visible.height / 2)
        scrollView.contentView.scroll(to: scrollView.contentView.constrainBoundsRect(nextBounds).origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        syncZoomBar()
    }

    /// Always fits the full map inside the viewport (explicit user action & verification contract).
    func fitToWindow() {
        guard let content = mapLayout?.contentBounds, !content.isNull, !content.isEmpty else { return }
        let viewport = scrollView.contentView.frame.size
        guard viewport.width > 1, viewport.height > 1 else { return }
        let scale = min(1.0, min(viewport.width / (content.width + 88), viewport.height / (content.height + 88)))
        setZoom(scale, centering: NSPoint(x: content.midX, y: content.midY))
    }

    /// Smart initial framing: fits small/medium maps completely; on very large trees centers
    /// cleanly on the focused root at readable scale instead of shrinking to tiny illegible dots.
    func fitInitialViewport() {
        guard let mapLayout, !mapLayout.contentBounds.isNull, !mapLayout.contentBounds.isEmpty else { return }
        let viewport = scrollView.contentView.frame.size
        guard viewport.width > 1, viewport.height > 1 else { return }
        let fitScale = min(
            1.0,
            min(viewport.width / (mapLayout.contentBounds.width + 88), viewport.height / (mapLayout.contentBounds.height + 88))
        )
        if fitScale >= 0.62 {
            setZoom(fitScale, centering: NSPoint(x: mapLayout.contentBounds.midX, y: mapLayout.contentBounds.midY))
        } else if let root = mapLayout.node(for: mapLayout.root) {
            setZoom(0.90, centering: NSPoint(x: root.frame.midX, y: root.frame.midY))
        }
    }

    func editorFrame(for node: OverviewNodeID, details: Bool) -> NSRect? {
        guard let mapNode = mapLayout?.node(for: node) else { return nil }
        if details {
            return mapNode.detailRect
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
