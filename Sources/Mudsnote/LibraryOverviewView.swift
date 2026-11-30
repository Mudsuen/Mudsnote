import AppKit
import MudsnoteCore

@MainActor final class OverviewActionButton: NSButton {
    var invoke: (() -> Void)?
    var doubleClick: ((NSEvent) -> Void)?
    var beginDrag: ((NSEvent, NSEvent) -> Void)?
    var keyHandler: ((NSEvent) -> Bool)?
    var contextAction: (() -> Void)?
    var drawsHoverBackground = true
    private var hoverTrackingArea: NSTrackingArea?
    private(set) var isPointerHovered = false
    private struct TopicTitleKey: Equatable {
        let title: String
        let fontSize: CGFloat
        let lineHeight: CGFloat
        let isMap: Bool
        let dark: Bool
    }
    private var lastTopicTitleKey: TopicTitleKey?

    func configureTopicTitle(fontSize: CGFloat, lineHeight: CGFloat, isMap: Bool, textColor: NSColor, dark: Bool) {
        let key = TopicTitleKey(title: title, fontSize: fontSize, lineHeight: lineHeight, isMap: isMap, dark: dark)
        guard key != lastTopicTitleKey else { return }
        lastTopicTitleKey = key
        alignment = .left
        let resolvedFont = OverviewTypography.font(fontSize, map: isMap)
        font = resolvedFont
        cell?.wraps = true
        cell?.usesSingleLineMode = false
        lineBreakMode = .byWordWrapping
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        paragraph.lineBreakMode = .byWordWrapping
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [.font: resolvedFont, .paragraphStyle: paragraph, .foregroundColor: textColor]
        )
        setAccessibilityLabel(title.isEmpty ? "未命名主题" : title)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
        setPointerHovered(LibraryPointerTracking.containsPointer(in: self))
    }
    override func mouseEntered(with event: NSEvent) { setPointerHovered(LibraryPointerTracking.contains(self, event: event)) }
    override func mouseExited(with event: NSEvent) { isPointerHovered = false; needsDisplay = true }
    func setPointerHovered(_ hovered: Bool) {
        guard isPointerHovered != hovered else { return }
        isPointerHovered = hovered
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        if drawsHoverBackground && isEnabled && isPointerHovered {
            NSColor.labelColor.withAlphaComponent(0.10).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7).fill()
        }
        super.draw(dirtyRect)
    }
    init(_ title: String, symbol: String? = nil, action: @escaping () -> Void) {
        super.init(frame: .zero)
        self.title = title
        self.invoke = action
        bezelStyle = .rounded
        isBordered = false
        font = .systemFont(ofSize: 12)
        target = self
        self.action = #selector(pressed)
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
            imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func pressed() { invoke?() }
    override func mouseDown(with event: NSEvent) {
        guard doubleClick != nil || beginDrag != nil else { super.mouseDown(with: event); return }
        if event.clickCount > 1, let doubleClick { doubleClick(event); return }
        window?.makeFirstResponder(self)
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { invoke?(); return }
            if hypot(next.locationInWindow.x - event.locationInWindow.x, next.locationInWindow.y - event.locationInWindow.y) > 4,
               let beginDrag { beginDrag(next, event); return }
        }
    }
    override func rightMouseDown(with event: NSEvent) {
        if let contextAction { contextAction() } else { super.rightMouseDown(with: event) }
    }
    override func keyDown(with event: NSEvent) {
        if keyHandler?(event) != true { super.keyDown(with: event) }
    }
}

@MainActor final class OverviewCardView: NSView {
    let cardID: UUID
    let heading = OverviewTextLabel(wrappingLabelWithString: "")
    let preview = NSTextField(wrappingLabelWithString: "")
    let expand: OverviewActionButton
    let more: OverviewActionButton
    var editor: NSView?
    var isCompact = false { didSet { if oldValue != isCompact { needsLayout = true; needsDisplay = true } } }
    var isOutline = false
    var mapDepth = 2
    var colors = OverviewColors(dark: true, mapStyle: .ink)
    var selectNode: (() -> Void)?
    var beginDrag: ((NSEvent, NSEvent) -> Void)?
    var keyHandler: ((NSEvent) -> Bool)?
    private var hoverTrackingArea: NSTrackingArea?
    private(set) var isPointerHovered = false
    private struct LayoutSignature: Equatable {
        let width: CGFloat
        let height: CGFloat
        let heading: String
        let preview: String
        let isCompact: Bool
        let isOutline: Bool
        let mapDepth: Int
        let dark: Bool
    }
    private var lastLayoutSignature: LayoutSignature?
    override var wantsUpdateLayer: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
        setPointerHovered(LibraryPointerTracking.containsPointer(in: self))
    }
    override func mouseEntered(with event: NSEvent) { setPointerHovered(LibraryPointerTracking.contains(self, event: event)) }
    override func mouseExited(with event: NSEvent) { setPointerHovered(false) }
    func setPointerHovered(_ hovered: Bool) {
        guard isPointerHovered != hovered else { return }
        isPointerHovered = hovered
        needsDisplay = true
    }
    override var isFlipped: Bool { true }
    init(id: UUID, open: @escaping () -> Void, menu: @escaping () -> Void) {
        cardID = id
        expand = OverviewActionButton("", symbol: "square.and.pencil", action: open)
        expand.setAccessibilityLabel("编辑笔记")
        expand.toolTip = "编辑笔记"
        more = OverviewActionButton("", symbol: "ellipsis", action: menu)
        more.setAccessibilityLabel("关联与归属")
        more.toolTip = "关联与归属"
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 0
        heading.font = .systemFont(ofSize: 15, weight: .semibold)
        heading.lineBreakMode = .byTruncatingTail
        preview.font = .systemFont(ofSize: 14)
        preview.textColor = .secondaryLabelColor
        preview.maximumNumberOfLines = 4
        preview.lineBreakMode = .byTruncatingTail
        [heading, preview, expand, more].forEach(addSubview)
        focusRingType = .exterior
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp("双击编辑笔记；右键查看关联与归属")
        setAccessibilityIdentifier("OverviewCard-" + id.uuidString)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateLayer() {
        layer?.backgroundColor = (isOutline ? NSColor.clear : isPointerHovered && !isCompact ? LibraryNotesPalette.hoverBackground : isCompact && editor == nil ? NSColor.clear
            : colors.mapBackground).cgColor
        layer?.borderWidth = !isOutline && (editor != nil || !isCompact) ? 1 : 0
        layer?.borderColor = colors.mapLine.cgColor
        layer?.cornerRadius = isOutline || (isCompact && editor == nil) ? 0 : 8
        if editor != nil {
            more.isHidden = !isPointerHovered
            expand.isHidden = !isPointerHovered
        } else if !isCompact {
            more.isHidden = isOutline || !isPointerHovered
            expand.isHidden = true
        } else {
            more.isHidden = true
            expand.isHidden = true
        }
    }
    override func layout() {
        super.layout()
        if let editor {
            lastLayoutSignature = nil
            heading.isHidden = true
            preview.isHidden = true
            editor.frame = bounds.insetBy(dx: 4, dy: 6)
            expand.frame = NSRect(x: bounds.width - 30, y: bounds.height - 28, width: 24, height: 22)
            more.frame = NSRect(x: bounds.width - 58, y: bounds.height - 28, width: 24, height: 22)
            return
        }
        let signature = LayoutSignature(
            width: bounds.width,
            height: bounds.height,
            heading: heading.stringValue,
            preview: preview.stringValue,
            isCompact: isCompact,
            isOutline: isOutline,
            mapDepth: mapDepth,
            dark: colors.dark
        )
        guard signature != lastLayoutSignature else { return }
        lastLayoutSignature = signature

        if isCompact {
            let inset: CGFloat = isOutline ? OverviewTopicHost.outlineTextInset : mapDepth == 1 ? 16 : 32
            let top: CGFloat = isOutline ? 3 : mapDepth == 1 ? 12 : 11
            heading.frame = NSRect(x: inset, y: top, width: max(0, bounds.width - (isOutline ? inset : inset * 2)), height: max(1, bounds.height - top * 2))
            heading.cell?.usesSingleLineMode = false
            heading.maximumNumberOfLines = 0
            heading.lineBreakMode = .byWordWrapping
            more.frame = NSRect(x: bounds.width - 34, y: (bounds.height - 26) / 2, width: 28, height: 26)
            expand.frame = NSRect(x: bounds.width - 64, y: (bounds.height - 26) / 2, width: 28, height: 26)
            heading.font = OverviewTypography.font(isOutline || mapDepth == 1 ? 16 : 14, map: !isOutline)
            heading.textColor = isOutline ? colors.text : colors.mapText
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = isOutline ? 25.6 : mapDepth == 1 ? 26 : 22
            paragraph.maximumLineHeight = paragraph.minimumLineHeight
            paragraph.lineBreakMode = .byWordWrapping
            heading.attributedStringValue = NSAttributedString(string: heading.stringValue, attributes: [.font: heading.font!, .foregroundColor: heading.textColor!, .paragraphStyle: paragraph])
            heading.isHidden = false
            preview.isHidden = true
            return
        }
        if isOutline {
            let textInset = OverviewTopicHost.outlineTextInset
            let titleHeight = OverviewTypography.textHeight(heading.stringValue, width: max(1, bounds.width - textInset), size: 16, lineHeight: 25.6)
            heading.isHidden = false; heading.maximumNumberOfLines = 0
            heading.font = OverviewTypography.font(16); heading.textColor = colors.text
            let titleStyle = NSMutableParagraphStyle(); titleStyle.minimumLineHeight = 25.6; titleStyle.maximumLineHeight = 25.6
            heading.attributedStringValue = NSAttributedString(string: heading.stringValue,
                attributes: [.font: heading.font!, .foregroundColor: colors.text, .paragraphStyle: titleStyle])
            heading.frame = NSRect(x: textInset, y: 3, width: bounds.width - textInset, height: titleHeight)
            preview.isHidden = false; preview.font = OverviewTypography.font(14); preview.textColor = colors.detail
            preview.maximumNumberOfLines = 5
            let bodyStyle = NSMutableParagraphStyle(); bodyStyle.minimumLineHeight = 22; bodyStyle.maximumLineHeight = 22
            preview.attributedStringValue = NSAttributedString(string: preview.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
                attributes: [.font: preview.font!, .foregroundColor: colors.detail, .paragraphStyle: bodyStyle])
            preview.frame = NSRect(x: textInset, y: titleHeight + 9, width: bounds.width - textInset, height: max(0, bounds.height - titleHeight - 14))
            return
        }
        let headingHeight = min(66, OverviewTypography.textHeight(heading.stringValue, width: max(1, bounds.width - 60), size: 16, lineHeight: 22, weight: .semibold))
        heading.isHidden = false; heading.maximumNumberOfLines = 3
        heading.font = .systemFont(ofSize: 16, weight: .semibold)
        heading.textColor = colors.mapText
        let paragraph = NSMutableParagraphStyle(); paragraph.minimumLineHeight = 22; paragraph.maximumLineHeight = 22
        heading.attributedStringValue = NSAttributedString(string: heading.stringValue,
            attributes: [.font: heading.font!, .foregroundColor: heading.textColor!, .paragraphStyle: paragraph])
        heading.frame = NSRect(x: 16, y: 14, width: bounds.width - 60, height: headingHeight)
        preview.isHidden = false; preview.font = .systemFont(ofSize: 13)
        preview.textColor = colors.mapText.withAlphaComponent(0.8)
        preview.maximumNumberOfLines = 5
        let bodyParagraph = NSMutableParagraphStyle(); bodyParagraph.minimumLineHeight = 20; bodyParagraph.maximumLineHeight = 20
        bodyParagraph.lineBreakMode = .byWordWrapping
        preview.attributedStringValue = NSAttributedString(string: preview.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
            attributes: [.font: preview.font!, .foregroundColor: preview.textColor!, .paragraphStyle: bodyParagraph])
        preview.frame = NSRect(x: 16, y: 20 + headingHeight, width: bounds.width - 32, height: max(0, bounds.height - headingHeight - 32))
        expand.frame = NSRect(x: 12, y: bounds.height - 36, width: 28, height: 26)
        more.frame = NSRect(x: bounds.width - 28, y: 8, width: 22, height: 22)
    }
    override func mouseDown(with event: NSEvent) {
        guard editor == nil else { super.mouseDown(with: event); return }
        if event.clickCount > 1 || selectNode == nil { expand.invoke?(); return }
        window?.makeFirstResponder(self)
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { selectNode?(); return }
            if hypot(next.locationInWindow.x - event.locationInWindow.x, next.locationInWindow.y - event.locationInWindow.y) > 4,
               let beginDrag { beginDrag(next, event); return }
        }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, bounds.contains(convert(point, from: superview)) else { return nil }
        if editor == nil {
            if isCompact { return self }
            let p = convert(point, from: superview)
            for button in [expand, more] where !button.isHidden && button.frame.contains(p) { return button }
            return self
        }
        return super.hitTest(point)
    }
    override func accessibilityPerformPress() -> Bool {
        if let selectNode { selectNode() } else { expand.invoke?() }
        return true
    }
    override func rightMouseDown(with event: NSEvent) { more.invoke?() }
    override var acceptsFirstResponder: Bool { editor == nil }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func keyDown(with event: NSEvent) {
        if keyHandler?(event) == true { return }
        if [36, 49, 76].contains(event.keyCode), editor == nil { expand.invoke?() }
        else { super.keyDown(with: event) }
    }
    func embed(_ view: NSView?) {
        editor?.removeFromSuperview()
        editor = view
        setAccessibilityElement(view == nil)
        if let view {
            view.translatesAutoresizingMaskIntoConstraints = true; view.autoresizingMask = []; view.clipsToBounds = true
            addSubview(view, positioned: .below, relativeTo: expand)
        }
        heading.isHidden = view != nil
        preview.isHidden = view != nil
        expand.title = ""
        expand.image = NSImage(systemSymbolName: view == nil ? "square.and.pencil" : "xmark", accessibilityDescription: nil)
        expand.imagePosition = .imageOnly
        expand.setAccessibilityLabel(view == nil ? "编辑笔记" : "收起")
        expand.toolTip = view == nil ? "编辑笔记" : "收起"
        needsLayout = true
        needsDisplay = true
    }
}

@MainActor final class OverviewCanvas: NSView {
    private struct CachedLine {
        let bounds: NSRect
        let path: NSBezierPath
        let accent: Bool
    }

    override var isFlipped: Bool { true }
    var lines: [([NSPoint], Bool)] = [] { didSet { rebuildCachedLines() } }
    var isOutline = false { didSet { if oldValue != isOutline { rebuildCachedLines() } } }
    var strokeColor = NSColor.gray
    var blankClick: (() -> Void)?
    var blankMenu: ((NSPoint, NSEvent) -> Void)?
    var panTo: ((NSPoint) -> Void)?
    private var cachedLines: [CachedLine] = []

    private func rebuildCachedLines() {
        cachedLines.removeAll(keepingCapacity: true)
        cachedLines.reserveCapacity(lines.count)
        for (points, accent) in lines {
            guard let first = points.first else { continue }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in points.dropFirst() {
                if p.x < minX { minX = p.x }
                if p.x > maxX { maxX = p.x }
                if p.y < minY { minY = p.y }
                if p.y > maxY { maxY = p.y }
            }
            let boundsRect = NSRect(x: minX, y: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
            let path = NSBezierPath()
            path.move(to: first)
            if !isOutline && points.count > 2 {
                for i in 1..<(points.count - 1) {
                    let previous = points[i - 1], current = points[i], next = points[i + 1]
                    let a = hypot(current.x - previous.x, current.y - previous.y), b = hypot(next.x - current.x, next.y - current.y)
                    let radius = min(12, min(a, b) / 2)
                    guard a > 0, b > 0 else { path.line(to: current); continue }
                    let enter = NSPoint(x: current.x + (previous.x - current.x) * radius / a, y: current.y + (previous.y - current.y) * radius / a)
                    let leave = NSPoint(x: current.x + (next.x - current.x) * radius / b, y: current.y + (next.y - current.y) * radius / b)
                    path.line(to: enter); path.curve(to: leave, controlPoint1: current, controlPoint2: current)
                }
                path.line(to: points.last!)
            } else {
                for point in points.dropFirst() { path.line(to: point) }
            }
            path.lineWidth = isOutline ? 1 : (accent ? 2 : 1)
            if !accent { path.setLineDash([4, 3], count: 2, phase: 0) }
            path.lineJoinStyle = .round
            cachedLines.append(CachedLine(bounds: boundsRect, path: path, accent: accent))
        }
    }
    private lazy var dropIndicatorLayer: CAShapeLayer = {
        let shape = CAShapeLayer()
        shape.fillColor = nil
        shape.lineWidth = 2
        shape.zPosition = 1000
        return shape
    }()
    var dropRect: NSRect? {
        didSet {
            guard oldValue != dropRect else { return }
            wantsLayer = true
            if dropIndicatorLayer.superlayer == nil { layer?.addSublayer(dropIndicatorLayer) }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if let dropRect {
                dropIndicatorLayer.isHidden = false
                dropIndicatorLayer.strokeColor = NSColor.keyboardFocusIndicatorColor.cgColor
                dropIndicatorLayer.path = CGPath(roundedRect: dropRect, cornerWidth: 4, cornerHeight: 4, transform: nil)
            } else {
                dropIndicatorLayer.isHidden = true
                dropIndicatorLayer.path = nil
            }
            CATransaction.commit()
        }
    }
    override func mouseDown(with event: NSEvent) {
        guard let scroll = enclosingScrollView, let window else { return }
        var last = event.locationInWindow
        var panned = false
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { if !panned { blankClick?() }; return }
            guard !isOutline else { continue }
            panned = true
            let dx = (next.locationInWindow.x - last.x) / scroll.magnification
            let dy = (next.locationInWindow.y - last.y) / scroll.magnification
            let origin = scroll.contentView.bounds.origin
            let target = NSPoint(x: origin.x - dx, y: origin.y + dy)
            if let panTo { panTo(target) }
            else { scroll.contentView.scroll(to: target); scroll.reflectScrolledClipView(scroll.contentView) }
            last = next.locationInWindow
        }
    }
    override func rightMouseDown(with event: NSEvent) { blankMenu?(convert(event.locationInWindow, from: nil), event) }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let expandedDirty = dirtyRect.insetBy(dx: -4, dy: -4)
        let accentColor = strokeColor
        let secondaryColor = strokeColor.withAlphaComponent(strokeColor.alphaComponent * 0.9)
        var lastAccent: Bool?
        for entry in cachedLines where expandedDirty.intersects(entry.bounds) {
            if lastAccent != entry.accent {
                (entry.accent ? accentColor : secondaryColor).setStroke()
                lastAccent = entry.accent
            }
            entry.path.stroke()
        }
    }
}

@MainActor final class OverviewRootTitle: NSTextField {
    var isMap = true
    var pressed: ((NSEvent) -> Void)?
    var contextAction: (() -> Void)?
    var textFrame = NSRect.zero
    override func mouseDown(with event: NSEvent) { pressed?(event) }
    override func rightMouseDown(with event: NSEvent) { contextAction?() }
    override func draw(_ dirtyRect: NSRect) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.minimumLineHeight = isMap ? 38 : 54.4
        paragraph.maximumLineHeight = paragraph.minimumLineHeight
        paragraph.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.systemFont(ofSize: 16, weight: .semibold),
            .foregroundColor: textColor ?? NSColor.labelColor, .paragraphStyle: paragraph
        ]
        (stringValue as NSString).draw(with: textFrame == .zero ? bounds : textFrame,
                                      options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes)
    }
}

@MainActor final class LibraryOverviewView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var undoManager: UndoManager? {
        selectedID != nil || topicEdit != nil ? super.undoManager : structuralUndo
    }
    weak var owner: LibraryWindowController?
    let scroll = NSScrollView()
    let canvas = OverviewCanvas()
    let title = OverviewRootTitle(labelWithString: "我的生活")
    let principles = OverviewDescriptionLabel(wrappingLabelWithString: "")
    let newNote = OverviewActionButton("", symbol: "square.and.pencil", action: {})
    let add = OverviewActionButton("", symbol: "link", action: {})
    let addArea = OverviewActionButton("", symbol: "plus", action: {})
    let appearanceButton = OverviewActionButton("", symbol: "ellipsis", action: {})
    let presentationButton = OverviewActionButton("", symbol: "list.bullet", action: {})
    let cardDisplayButton = OverviewActionButton("", symbol: "rectangle.expand.vertical", action: {})
    let breadcrumbScroll = NSScrollView()
    let breadcrumb = NSView()
    let unassigned = OverviewActionButton("未归属", action: {})
    let topicEditor = NSTextView()
    let zoomPopover = NSPopover()
    let viewportControls = OverviewViewportControls()
    let structuralUndo = UndoManager()
    var hosts: [OverviewNodeID: OverviewTopicHost] = [:]
    var rootHost: OverviewTopicHost!
    var collapsed = Set<OverviewNodeID>() {
        didSet { owner?.noteStore.libraryOverviewCollapsedNodes = collapsed.map(\.dragString).sorted() }
    }
    var presentation: OverviewPresentation
    var appearanceMode: OverviewAppearance
    var mapStructure: OverviewMapStructure
    var focusedRoot: OverviewNodeID = .root
    var activeNode: OverviewNodeID?
    var plan: OverviewLayout?
    var initialViewport = true
    var cards: [UUID: OverviewCardView] = [:]
    var areas: [UUID: OverviewActionButton] = [:]
    var previews: [UUID: String] = [:]
    var previewVersions: [UUID: Date] = [:]
    var previewTasks: [UUID: Task<Void, Never>] = [:]
    var selectedID: UUID?
    var expandedCardIDs = Set<UUID>()
    var cardTransition: (source: OverviewLayout, progress: CGFloat, visiblePreviews: Set<UUID>, alphas: [UUID: CGFloat])?
    var cardTransitionTask: Task<Void, Never>?
    var state = NoteOverview()
    var contentIndex = OverviewContentIndex(NoteOverview())
    var layoutRevision = 0
    var cachedLayout: (key: OverviewLayoutKey, value: OverviewLayout)?
    var layoutBuildCount = 0
    var breadcrumbKey: OverviewBreadcrumbKey?
    var topicEdit: (node: OverviewNodeID, details: Bool)?
    var topicSaveWork: DispatchWorkItem?
    var endingTopicEdit = false
    var replayingHistory = false
    var canvasTranslation = CGPoint.zero
    var updatingViewport = false
    var viewportLayoutQueued = false
    var dragOffset = CGPoint.zero
    var editorAppearance: NSAppearance?
    var overriddenEditor: NSView?
    var editorLayers: [(NSView, CGColor?)] = []
    var editorClips: [(NSClipView, NSColor)] = []
    var editorStackInsets: [(NSStackView, NSEdgeInsets)] = []
    var editorHiddenViews: [(NSView, Bool)] = []
    var editorFooterInset: CGFloat?
    var editorRelationsSuppressed: Bool?

    var colors: OverviewColors {
        let dark = appearanceMode == .dark || (appearanceMode == .system && effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        return OverviewColors(dark: dark, mapStyle: dark ? .focus : .ink)
    }

    init(owner: LibraryWindowController) {
        self.owner = owner
        presentation = OverviewPresentation(rawValue: owner.noteStore.libraryOverviewModeRawValue) ?? .mindMap
        appearanceMode = OverviewAppearance(rawValue: owner.noteStore.libraryOverviewAppearanceRawValue) ?? .system
        mapStructure = OverviewMapStructure(rawValue: owner.noteStore.libraryOverviewMapStructureRawValue) ?? .balanced
        collapsed = Set(owner.noteStore.libraryOverviewCollapsedNodes.compactMap(OverviewNodeID.init(dragString:)))
        super.init(frame: .zero)
        structuralUndo.groupsByEvent = false
        identifier = NSUserInterfaceItemIdentifier("LibraryHomeOverview")
        wantsLayer = true
        topicEditor.isRichText = false; topicEditor.drawsBackground = false
        topicEditor.textContainerInset = .zero; topicEditor.textContainer?.lineFragmentPadding = 0
        topicEditor.delegate = self
        topicEditor.isHidden = true
        topicEditor.setAccessibilityLabel("主题内容")
        topicEditor.setAccessibilityIdentifier("OverviewTopicEditor")
        scroll.hasVerticalScroller = presentation == .outline; scroll.hasHorizontalScroller = false
        scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false; scroll.drawsBackground = false
        scroll.allowsMagnification = presentation == .mindMap
        scroll.minMagnification = 0.2; scroll.maxMagnification = 4
        scroll.documentView = canvas
        canvas.blankClick = { [weak self] in
            guard let self, self.commitTopicEditing() else { return }
            self.activeNode = nil; self.window?.makeFirstResponder(self); self.needsLayout = true
        }
        canvas.panTo = { [weak self] point in self?.panViewport(to: point) }
        canvas.blankMenu = { [weak self] point, event in self?.showCanvasMenu(at: point, event: event) }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(canvasViewportChanged), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        addSubview(scroll)
        breadcrumbScroll.drawsBackground = false; breadcrumbScroll.hasHorizontalScroller = false
        breadcrumbScroll.documentView = breadcrumb
        [breadcrumbScroll, presentationButton, cardDisplayButton, newNote, add, addArea, appearanceButton].forEach(addSubview)
        viewportControls.bind(to: self)
        addSubview(viewportControls)
        rootHost = OverviewTopicHost(node: .root, content: title)
        canvas.addSubview(rootHost)
        rootHost.addSubview(principles)
        canvas.addSubview(topicEditor)
        title.pressed = { [weak self] event in
            guard let self else { return }
            self.select(self.focusedRoot)
            if event.clickCount > 1 || self.presentation == .outline { self.beginTopicEdit(self.focusedRoot) }
        }
        title.contextAction = { [weak self] in self?.showTopicMenu(self?.focusedRoot ?? .root) }
        principles.alignment = .left
        principles.maximumNumberOfLines = 0
        principles.pressed = { [weak self] in self?.beginTopicEdit(self?.focusedRoot ?? .root, details: true) }
        rootHost.addChild.invoke = { [weak self] in self?.createTopic(parent: self?.focusedRoot ?? .root) }
        rootHost.more.invoke = { [weak self] in self?.showTopicMenu(self?.focusedRoot ?? .root) }
        rootHost.contextAction = { [weak self] in self?.showTopicMenu(self?.focusedRoot ?? .root) }
        presentationButton.identifier = NSUserInterfaceItemIdentifier("OverviewPresentation")
        presentationButton.invoke = { [weak self] in
            guard let self else { return }; self.setPresentation(self.presentation == .mindMap ? .outline : .mindMap)
        }
        cardDisplayButton.identifier = NSUserInterfaceItemIdentifier("OverviewCardDisplay")
        cardDisplayButton.invoke = { [weak self] in self?.toggleAllCardPreviews() }
        appearanceButton.invoke = { [weak self] in self?.showSettingsMenu() }
        for (button, label) in [(newNote, "新建笔记到总览"), (add, "关联笔记"), (addArea, "添加主题"),
                                (appearanceButton, "总览设置与操作")] {
            button.toolTip = label; button.setAccessibilityLabel(label)
        }
        newNote.identifier = NSUserInterfaceItemIdentifier("OverviewNewNote")
        newNote.invoke = { [weak self, weak owner] in owner?.createNoteInOverview(area: self?.insertionArea) }
        add.invoke = { [weak self, weak owner] in owner?.pickOverviewNote(area: self?.insertionArea, connecting: nil) }
        addArea.invoke = { [weak self] in self?.createTopic(parent: self?.focusedRoot ?? .root) }
        unassigned.invoke = { [weak self] in self?.topicPressed(.unassigned) }
        updatePresentationChrome(); applyAppearance()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); applyAppearance() }

    func update(_ state: NoteOverview, notes: [NoteSearchResult]) {
        self.state = state
        contentIndex = OverviewContentIndex(state)
        layoutRevision &+= 1
        let tree = contentIndex.tree
        if focusedRoot != .root && tree.parents[focusedRoot] == nil { focusedRoot = .root }
        let valid = Set(state.cards.map(\.id))
        expandedCardIDs.formIntersection(valid)
        for id in Array(cards.keys) where !valid.contains(id) {
            cards.removeValue(forKey: id)?.removeFromSuperview()
            previewTasks.removeValue(forKey: id)?.cancel(); previews[id] = nil; previewVersions[id] = nil
        }
        let notesByPath = Dictionary(notes.map { ($0.url.standardizedFileURL.path, $0) }, uniquingKeysWith: { first, _ in first })
        let areaIDs = Set(state.areas.map(\.id))
        for id in Array(areas.keys) where !areaIDs.contains(id) { areas.removeValue(forKey: id)?.removeFromSuperview() }
        for area in state.areas {
            let node = OverviewNodeID.area(area.id)
            if areas[area.id] == nil {
                let button = OverviewActionButton(area.title) { [weak self] in self?.topicPressed(node) }
                button.drawsHoverBackground = false
                button.doubleClick = { [weak self] _ in self?.topicDoubleClicked(node) }
                button.beginDrag = { [weak self] event, origin in self?.startDrag(node, event: event, origin: origin) }
                button.contextAction = { [weak self] in self?.showTopicMenu(node) }
                button.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
                areas[area.id] = button
                attachHost(node, content: button)
            }
            let label = OverviewContentIndex.displayTitle(area.title, fallback: "未命名主题")
            areas[area.id]?.title = label
            areas[area.id]?.toolTip = nil
        }
        if hosts[.unassigned] == nil { attachHost(.unassigned, content: unassigned) }
        for card in state.cards {
            let node = OverviewNodeID.card(card.id)
            let view: OverviewCardView
            if let existing = cards[card.id] { view = existing }
            else {
                view = OverviewCardView(id: card.id, open: { [weak owner] in owner?.toggleOverviewCard(card.id) }, menu: { [weak self] in self?.showTopicMenu(node) })
                view.selectNode = { [weak self] in self?.toggleCardPreview(card.id) }
                view.beginDrag = { [weak self] event, origin in self?.startDrag(node, event: event, origin: origin) }
                view.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
                cards[card.id] = view; attachHost(node, content: view)
            }
            let note = notesByPath[card.url.standardizedFileURL.path]
            if let note, previewVersions[card.id] != note.modifiedAt { invalidatePreview(card.id); previewVersions[card.id] = note.modifiedAt }
            view.isCompact = !expandedCardIDs.contains(card.id)
            let nextHeading = note?.title ?? card.url.deletingPathExtension().lastPathComponent
            if view.heading.stringValue != nextHeading {
                view.heading.stringValue = nextHeading
                view.setAccessibilityLabel(nextHeading)
                view.needsLayout = true
            }
            let nextPreview = previews[card.id] ?? note?.snippet ?? ""
            if view.preview.stringValue != nextPreview {
                view.preview.stringValue = nextPreview
                view.needsLayout = true
            }
            if expandedCardIDs.contains(card.id) { loadCardPreview(card) }
        }
        let validNodes = Set(state.areas.map { OverviewNodeID.area($0.id) } + state.cards.map { .card($0.id) } + [.unassigned])
        for node in Array(hosts.keys) where !validNodes.contains(node) { hosts.removeValue(forKey: node)?.removeFromSuperview() }
        if let activeNode, activeNode != .root && tree.parents[activeNode] == nil { self.activeNode = nil }
        updateBreadcrumbs(); needsLayout = true
    }
    func attachHost(_ node: OverviewNodeID, content: NSView) {
        let host = OverviewTopicHost(node: node, content: content)
        host.fold.invoke = { [weak self] in self?.toggleBranch(node) }
        host.bullet.invoke = { [weak self] in self?.focus(node) }
        host.bullet.beginDrag = { [weak self] event, origin in self?.startDrag(node, event: event, origin: origin) }
        host.detail.pressed = { [weak self] in self?.beginTopicEdit(node, details: true) }
        host.more.invoke = { [weak self] in self?.showTopicMenu(node) }
        host.deleteButton.invoke = { [weak self] in self?.requestDeleteNode(node) }
        host.contextAction = { [weak self] in self?.showTopicMenu(node) }
        host.addChild.invoke = { [weak self] in self?.createTopic(parent: node) }
        hosts[node] = host; canvas.addSubview(host)
    }
    func loadCardPreview(_ card: NoteOverview.Card) {
        let id = card.id
        guard previews[id] == nil, previewTasks[id] == nil, let store = owner?.noteStore else { return }
        previewTasks[id] = Task { [weak self] in
            let result = await Task.detached {
                (try? store.loadNoteDocument(at: card.url).body).map { String($0.prefix(1200)) }
            }.value
            guard !Task.isCancelled, let self else { return }
            self.previewTasks[id] = nil
            self.previews[id] = result ?? "文件暂不可用"
            self.cards[id]?.preview.stringValue = self.previews[id] ?? ""
            self.layoutRevision &+= 1
            if self.expandedCardIDs.contains(id) { self.needsLayout = true }
        }
    }
    func invalidatePreview(_ id: UUID) { previews[id] = nil; previewTasks.removeValue(forKey: id)?.cancel() }
    func cancelPendingWork() {
        previewTasks.values.forEach { $0.cancel() }
        previewTasks.removeAll()
        cardTransitionTask?.cancel()
        cardTransitionTask = nil
        cardTransition = nil
        topicSaveWork?.cancel()
        topicSaveWork = nil
        zoomPopover.close()
    }
    func nodeTitle(_ node: OverviewNodeID) -> String {
        OverviewContentIndex.displayTitle(rawNodeTitle(node), fallback: node == .root ? "我的生活" : "未命名主题")
    }
    func rawNodeTitle(_ node: OverviewNodeID) -> String {
        switch node {
        case .root: return state.title ?? "我的生活"
        case .unassigned: return "未归属"
        case .area(let id): return contentIndex.areas[id]?.title ?? ""
        case .card(let id): return cards[id]?.heading.stringValue ?? "笔记"
        }
    }
    func nodeDetails(_ node: OverviewNodeID) -> String {
        if node == .root { return state.principles }
        if case .area(let id) = node { return contentIndex.areas[id]?.details ?? "" }
        return ""
    }
    func applyAppearance() {
        let desired: NSAppearance.Name? = appearanceMode == .system ? nil : appearanceMode == .dark ? .darkAqua : .aqua
        if appearance?.name != desired { appearance = desired.flatMap(NSAppearance.init(named:)) }
        layer?.backgroundColor = colors.outlineBackground.cgColor
        if selectedID != nil, let editor = owner?.regularEditorView { prepareEditorAppearance(editor) }
        if rootHost != nil { updateBreadcrumbs() }
        needsLayout = true
    }
    func updatePresentationChrome() {
        let label = presentation == .mindMap ? "大纲笔记" : "思维导图"
        presentationButton.image = NSImage(systemSymbolName: presentation == .mindMap ? "list.bullet" : "point.3.connected.trianglepath.dotted", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        presentationButton.setAccessibilityLabel(label); presentationButton.toolTip = label
    }

    override func layout() {
        super.layout()
        layoutOverview()
    }
    func isCard(_ node: OverviewNodeID) -> Bool { if case .card = node { return true }; return false }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard selectedID == nil, topicEdit == nil,
              let responder = window?.firstResponder as? NSView,
              responder === self || responder.isDescendant(of: self),
              event.modifierFlags.contains(.command) else { return super.performKeyEquivalent(with: event) }
        return handleKey(event) || super.performKeyEquivalent(with: event)
    }
    override func keyDown(with event: NSEvent) { if !handleKey(event) { super.keyDown(with: event) } }
}
