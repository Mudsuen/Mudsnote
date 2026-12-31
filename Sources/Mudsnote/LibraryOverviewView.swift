import AppKit
import MudsnoteCore

@MainActor
private final class OverviewModeSegmentButton: NSButton {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
    override func highlight(_ flag: Bool) {}
}

/// MudsUI-aligned mutually exclusive pill switcher for MindMap vs Outline presentation.
@MainActor
final class OverviewModeSwitcher: NSView {
    override var isFlipped: Bool { true }

    var onSelect: ((OverviewPresentation) -> Void)?
    var selection: OverviewPresentation = .mindMap {
        didSet {
            guard oldValue != selection else { return }
            updateSegmentVisuals()
            needsLayout = true
        }
    }

    private let trackLayer = CALayer()
    private let thumbLayer = CALayer()
    private let mapButton: NSButton = OverviewModeSegmentButton()
    private let outlineButton: NSButton = OverviewModeSegmentButton()
    private var hoverArea: NSTrackingArea?
    private var hoveredSegment: OverviewPresentation?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false

        trackLayer.cornerRadius = 9
        trackLayer.cornerCurve = .continuous
        trackLayer.borderWidth = 1
        layer?.addSublayer(trackLayer)

        thumbLayer.cornerRadius = 7
        thumbLayer.cornerCurve = .continuous
        thumbLayer.borderWidth = 1
        thumbLayer.shadowRadius = 4
        thumbLayer.shadowOffset = CGSize(width: 0, height: -1)
        thumbLayer.shadowOpacity = 1
        layer?.addSublayer(thumbLayer)

        configureButton(mapButton, title: "导图", symbol: "point.3.connected.trianglepath.dotted", action: #selector(selectMap))
        configureButton(outlineButton, title: "大纲", symbol: "list.bullet", action: #selector(selectOutline))
        mapButton.setAccessibilityLabel("思维导图")
        outlineButton.setAccessibilityLabel("大纲笔记")
        addSubview(mapButton)
        addSubview(outlineButton)

        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func configureButton(_ button: NSButton, title: String, symbol: String, action: Selector) {
        button.title = title
        button.isBordered = false
        button.bezelStyle = .shadowlessSquare
        button.setButtonType(.momentaryChange)
        (button.cell as? NSButtonCell)?.highlightsBy = []
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.focusRingType = .none
        button.image = OverviewMetrics.symbol(symbol, pointSize: 11, weight: .medium)
        button.target = self
        button.action = action
    }

    @objc private func selectMap() {
        guard selection != .mindMap else { return }
        selection = .mindMap
        onSelect?(.mindMap)
    }

    @objc private func selectOutline() {
        guard selection != .outline else { return }
        selection = .outline
        onSelect?(.outline)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let next: OverviewPresentation? = bounds.contains(p) ? (p.x < bounds.midX ? .mindMap : .outline) : nil
        if hoveredSegment != next {
            hoveredSegment = next
            updateSegmentVisuals()
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredSegment != nil {
            hoveredSegment = nil
            updateSegmentVisuals()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            trackLayer.backgroundColor = OverviewMetrics.hoverFill.cgColor
            trackLayer.borderColor = OverviewMetrics.edge.cgColor
            thumbLayer.backgroundColor = OverviewMetrics.topicFill.cgColor
            thumbLayer.borderColor = OverviewMetrics.edgeStrong.cgColor
            thumbLayer.shadowColor = NSColor.black.withAlphaComponent(
                OverviewMetrics.isDarkAppearance(effectiveAppearance) ? 0.35 : 0.08
            ).cgColor
        }
        updateSegmentVisuals()
    }

    private func updateSegmentVisuals() {
        let pairs: [(NSButton, String, OverviewPresentation)] = [
            (mapButton, "导图", .mindMap),
            (outlineButton, "大纲", .outline)
        ]
        for (button, title, mode) in pairs {
            let active = selection == mode
            let hovered = hoveredSegment == mode
            let color: NSColor = active
                ? OverviewMetrics.primaryText
                : (hovered ? OverviewMetrics.controlActiveText : OverviewMetrics.tertiaryText)
            let font = NSFont.systemFont(ofSize: 11.5, weight: active ? .medium : .regular)
            button.contentTintColor = color
            button.attributedTitle = NSAttributedString(
                string: " " + title,
                attributes: [.font: font, .foregroundColor: color]
            )
            button.setAccessibilityValue(active ? "已选中" : "")
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackLayer.frame = bounds
        let inset: CGFloat = 2
        let segW = floor((bounds.width - inset * 2) / 2)
        let segH = max(1, bounds.height - inset * 2)
        let thumbX = selection == .mindMap ? inset : (bounds.width - inset - segW)
        thumbLayer.frame = CGRect(x: thumbX, y: inset, width: segW, height: segH)
        CATransaction.commit()

        mapButton.frame = NSRect(x: inset, y: inset, width: segW, height: segH)
        outlineButton.frame = NSRect(x: bounds.width - inset - segW, y: inset, width: segW, height: segH)
    }
}

/// Floating whisper-quiet in-Overview Quick Find bar (`⌘F`), completely hidden at rest.
@MainActor
final class OverviewQuickFindBar: NSView, NSTextFieldDelegate {
    override var isFlipped: Bool { true }

    let field = NSTextField()
    let countLabel = NSTextField(labelWithString: "")
    private let iconView = NSImageView()
    private let prevButton = OverviewMicroIconButton(symbol: "chevron.up", pointSize: 10, weight: .semibold, label: "上一个匹配")
    private let nextButton = OverviewMicroIconButton(symbol: "chevron.down", pointSize: 10, weight: .semibold, label: "下一个匹配")
    private let closeButton = OverviewMicroIconButton(symbol: "xmark", pointSize: 10, weight: .semibold, label: "关闭定位")

    var onQueryChanged: ((String) -> Void)?
    var onStep: ((Int) -> Void)?
    var onClose: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.masksToBounds = false
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width: 0, height: -4)
        layer?.shadowOpacity = 1

        iconView.image = OverviewMetrics.symbol("magnifyingglass", pointSize: 12, weight: .medium)
        iconView.imageScaling = .scaleProportionallyDown

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 12.5, weight: .regular)
        field.placeholderString = "定位主题或笔记…"
        field.delegate = self

        countLabel.font = OverviewMetrics.outlineMetaFont
        countLabel.alignment = .right

        prevButton.invoke = { [weak self] in self?.onStep?(-1) }
        nextButton.invoke = { [weak self] in self?.onStep?(1) }
        closeButton.invoke = { [weak self] in self?.onClose?() }

        [iconView, field, countLabel, prevButton, nextButton, closeButton].forEach(addSubview)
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
        }
        iconView.contentTintColor = OverviewMetrics.tertiaryText
        field.textColor = OverviewMetrics.primaryText
        countLabel.textColor = OverviewMetrics.tertiaryText
    }

    func updateMatchCount(current: Int, total: Int, hasQuery: Bool) {
        if !hasQuery {
            countLabel.stringValue = ""
            prevButton.isEnabled = false
            nextButton.isEnabled = false
        } else if total == 0 {
            countLabel.stringValue = "0/0"
            countLabel.textColor = OverviewMetrics.warningColor
            prevButton.isEnabled = false
            nextButton.isEnabled = false
        } else {
            countLabel.stringValue = "\(current + 1)/\(total)"
            countLabel.textColor = OverviewMetrics.tertiaryText
            prevButton.isEnabled = total > 1
            nextButton.isEnabled = total > 1
        }
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        iconView.frame = NSRect(x: 9, y: (h - 14) / 2, width: 14, height: 14)
        closeButton.frame = NSRect(x: bounds.width - 26, y: (h - 22) / 2, width: 22, height: 22)
        nextButton.frame = NSRect(x: closeButton.frame.minX - 22, y: (h - 22) / 2, width: 22, height: 22)
        prevButton.frame = NSRect(x: nextButton.frame.minX - 22, y: (h - 22) / 2, width: 22, height: 22)
        countLabel.frame = NSRect(x: prevButton.frame.minX - 42, y: (h - 15) / 2, width: 38, height: 15)
        let fieldX: CGFloat = 28
        field.frame = NSRect(x: fieldX, y: (h - 18) / 2, width: max(60, countLabel.frame.minX - fieldX - 4), height: 18)
    }

    func controlTextDidChange(_ obj: Notification) {
        onQueryChanged?(field.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onClose?()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let reverse = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            onStep?(reverse ? -1 : 1)
            return true
        }
        return false
    }
}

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
    let headerStatsLabel = NSTextField(labelWithString: "")
    let breadcrumbScroll = NSScrollView()
    let breadcrumbContent = NSView()
    let modeSwitcher = OverviewModeSwitcher()
    // Retained & synced as an accessible/programmatic toggle proxy for keyboard/test contracts.
    let presentationButton = OverviewActionButton("", symbol: "list.bullet", action: {})
    private let headerDivider = NSView()
    let addArea = OverviewActionButton("", symbol: "plus", action: {})
    let add = OverviewActionButton("", symbol: "link", action: {})
    let newNote = OverviewActionButton("", symbol: "square.and.pencil", action: {})
    let findButton = OverviewActionButton("", symbol: "magnifyingglass", action: {})
    let moreButton = OverviewActionButton("", symbol: "ellipsis", action: {})

    let quickFindBar = OverviewQuickFindBar()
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
    private var cachedFileExistenceByPath: [String: Bool] = [:]
    private var lastBreadcrumbKey: (path: [OverviewNodeID], titles: [String], widthBucket: Int)?
    private var endingTopicEdit = false
    private var replayingHistory = false
    private var needsInitialMindMapFit = true
    private var lastOutlineScrollOrigin: NSPoint = .zero
    private var lastMindMapScrollOrigin: NSPoint?

    // In-Overview quick find state
    private var quickFindMatches: [OverviewNodeID] = []
    private var quickFindCursor: Int = 0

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
        topicEditor.textContainerInset = NSSize(width: 4, height: 2)
        topicEditor.textContainer?.lineFragmentPadding = 0
        topicEditor.delegate = self
        topicEditor.isHidden = true
        topicEditor.wantsLayer = true
        topicEditor.layer?.cornerRadius = 6
        topicEditor.layer?.cornerCurve = .continuous
        topicEditor.layer?.borderWidth = 1.5
        topicEditor.setAccessibilityLabel("主题内容")
        topicEditor.setAccessibilityIdentifier("OverviewTopicEditor")

        // Header bar.
        headerStatsLabel.font = OverviewMetrics.outlineMetaFont
        headerStatsLabel.textColor = OverviewMetrics.tertiaryText
        headerStatsLabel.lineBreakMode = .byTruncatingTail
        headerBar.addSubview(headerStatsLabel)

        breadcrumbScroll.drawsBackground = false
        breadcrumbScroll.hasHorizontalScroller = false
        breadcrumbScroll.hasVerticalScroller = false
        breadcrumbScroll.documentView = breadcrumbContent
        headerBar.addSubview(breadcrumbScroll)

        modeSwitcher.selection = presentation
        modeSwitcher.identifier = NSUserInterfaceItemIdentifier("OverviewModeSwitcher")
        modeSwitcher.onSelect = { [weak self] next in
            self?.setPresentation(next)
        }
        headerBar.addSubview(modeSwitcher)

        presentationButton.identifier = NSUserInterfaceItemIdentifier("OverviewPresentation")
        presentationButton.isHidden = true
        presentationButton.invoke = { [weak self] in
            guard let self else { return }
            self.setPresentation(self.presentation == .mindMap ? .outline : .mindMap)
        }
        headerBar.addSubview(presentationButton)

        headerDivider.wantsLayer = true
        headerBar.addSubview(headerDivider)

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
        findButton.identifier = NSUserInterfaceItemIdentifier("OverviewQuickFindButton")
        findButton.invoke = { [weak self] in
            self?.presentQuickFind()
        }
        moreButton.invoke = { [weak self] in self?.showSettingsMenu() }

        for (button, label) in [
            (addArea, "添加主题"),
            (add, "关联已有笔记"),
            (newNote, "新建笔记到总览"),
            (findButton, "在总览中快速定位 (⌘F)"),
            (moreButton, "总览设置与操作")
        ] {
            button.toolTip = label
            button.setAccessibilityLabel(label)
        }

        [addArea, add, newNote, findButton, moreButton].forEach(headerBar.addSubview)
        addSubview(headerBar)

        outlineView.delegate = self
        mindMapView.canvas.delegate = self
        addSubview(outlineView)
        addSubview(mindMapView)

        quickFindBar.isHidden = true
        quickFindBar.onQueryChanged = { [weak self] query in
            self?.applyQuickFindQuery(query)
        }
        quickFindBar.onStep = { [weak self] delta in
            self?.stepQuickFind(by: delta)
        }
        quickFindBar.onClose = { [weak self] in
            self?.dismissQuickFind()
        }
        addSubview(quickFindBar)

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
            headerDivider.layer?.backgroundColor = OverviewMetrics.edge.cgColor
            topicEditor.layer?.borderColor = OverviewMetrics.accentStroke.cgColor
        }
        headerStatsLabel.textColor = OverviewMetrics.tertiaryText
        modeSwitcher.updateColors()
        quickFindBar.updateColors()
        for button in [presentationButton, addArea, add, newNote, findButton, moreButton] {
            button.contentTintColor = OverviewMetrics.controlActiveText
        }
        mindMapView.zoomBar.updateColors()
        mindMapView.canvas.invalidateAppearanceCaches()
        outlineView.outlineView.needsDisplay = true
        updateBreadcrumbs(force: true)
    }

    override func layout() {
        super.layout()
        let headerHeight: CGFloat = 46
        let width = max(1, bounds.width)
        headerBar.frame = NSRect(x: 0, y: 0, width: width, height: headerHeight)

        let buttonSize: CGFloat = 28
        let gap: CGFloat = 4
        let rightMargin: CGFloat = 16
        let actionButtons = [addArea, add, newNote, findButton, moreButton]
        var x = width - rightMargin
        for button in actionButtons.reversed() {
            x -= buttonSize
            button.frame = NSRect(x: x, y: (headerHeight - buttonSize) / 2, width: buttonSize, height: buttonSize)
            x -= gap
        }

        x -= 6
        headerDivider.frame = NSRect(x: x, y: (headerHeight - 16) / 2, width: 1, height: 16)
        x -= 10

        let switcherWidth: CGFloat = 114
        let switcherHeight: CGFloat = 28
        x -= switcherWidth
        modeSwitcher.frame = NSRect(x: x, y: (headerHeight - switcherHeight) / 2, width: switcherWidth, height: switcherHeight)
        presentationButton.frame = modeSwitcher.frame

        let leadingX: CGFloat = 20
        let leftAvailWidth = max(1, x - leadingX - 12)
        breadcrumbScroll.frame = NSRect(x: leadingX, y: (headerHeight - 22) / 2, width: leftAvailWidth, height: 22)
        headerStatsLabel.frame = NSRect(x: leadingX, y: (headerHeight - 16) / 2, width: leftAvailWidth, height: 16)
        updateBreadcrumbs()

        let contentFrame = NSRect(x: 0, y: headerHeight, width: width, height: max(1, bounds.height - headerHeight))
        outlineView.frame = contentFrame
        mindMapView.frame = contentFrame

        let findWidth: CGFloat = min(286, max(200, width - 32))
        quickFindBar.frame = NSRect(x: width - rightMargin - findWidth, y: headerHeight + 8, width: findWidth, height: 34)

        if presentation == .mindMap && needsInitialMindMapFit && contentFrame.width > 10 && contentFrame.height > 10 {
            needsInitialMindMapFit = false
            mindMapView.layoutSubtreeIfNeeded()
            if let savedOrigin = lastMindMapScrollOrigin {
                mindMapView.scrollView.contentView.scroll(to: savedOrigin)
                mindMapView.scrollView.reflectScrolledClipView(mindMapView.scrollView.contentView)
            } else {
                mindMapView.fitInitialViewport()
            }
        }
    }

    // MARK: - Data Updates

    func update(_ nextState: NoteOverview, notes: [NoteSearchResult]) {
        // Compute a lightweight signature over linked card titles & existence only so
        // unrelated vault snapshot reloads never trigger redundant tree/UI rebuilds.
        let pendingDeletions = owner?.pendingDeletionPaths ?? []
        let hasVaultLookup: Bool
        if !notes.isEmpty {
            hasVaultLookup = true
        } else if let roots = owner?.noteStore.preferredDirectories {
            hasVaultLookup = roots.contains { FileManager.default.fileExists(atPath: $0.path) }
        } else {
            hasVaultLookup = false
        }
        var notesByPath: [String: NoteSearchResult] = [:]
        if !nextState.cards.isEmpty && !notes.isEmpty {
            var neededPaths = Set<String>()
            neededPaths.reserveCapacity(nextState.cards.count)
            for card in nextState.cards { neededPaths.insert(LibrarySmartClassifier.fastPath(card.url)) }
            notesByPath.reserveCapacity(neededPaths.count)
            for note in notes {
                let path = LibrarySmartClassifier.fastPath(note.url)
                if neededPaths.contains(path) {
                    notesByPath[path] = note
                    cachedFileExistenceByPath[path] = true
                }
            }
        }

        // Compute missing card IDs using cached disk checks so editing topic titles NEVER
        // performs redundant synchronous `FileManager.fileExists` storms on the main thread.
        var missingIDs = Set<UUID>()
        var hasher = Hasher()
        hasher.combine(hasVaultLookup)
        for card in nextState.cards {
            hasher.combine(card.id)
            let path = LibrarySmartClassifier.fastPath(card.url)
            hasher.combine(path)
            if pendingDeletions.contains(path) {
                missingIDs.insert(card.id)
                hasher.combine(false)
            } else if let note = notesByPath[path] {
                hasher.combine(true)
                hasher.combine(note.title)
            } else if hasVaultLookup {
                let exists: Bool
                if let cached = cachedFileExistenceByPath[path] {
                    exists = cached
                } else {
                    exists = FileManager.default.fileExists(atPath: path)
                    cachedFileExistenceByPath[path] = exists
                }
                if !exists {
                    missingIDs.insert(card.id)
                }
                hasher.combine(exists)
            } else {
                hasher.combine(true)
            }
        }
        let nextSignature = hasher.finalize()
        if lastLoadedOverview == nextState && lastCardSignature == nextSignature {
            return
        }

        lastLoadedOverview = nextState
        lastCardSignature = nextSignature
        state = nextState
        contentIndex = OverviewContentIndex(
            nextState,
            notesByPath: notesByPath,
            hasVaultLookup: hasVaultLookup,
            missingCardIDsOverride: missingIDs
        )
        contentRevision &+= 1

        if focusedRoot != .root && contentIndex.tree.parents[focusedRoot] == nil {
            focusedRoot = .root
        }
        if let activeNode, activeNode != .root && contentIndex.tree.parents[activeNode] == nil {
            self.activeNode = nil
        }

        updateHeaderSummary()
        updateBreadcrumbs(force: true)
        reloadActivePresentation()
        if !quickFindBar.isHidden {
            applyQuickFindQuery(quickFindBar.field.stringValue, autoReveal: false)
        }
    }

    func invalidateFileExistenceCache() {
        cachedFileExistenceByPath.removeAll(keepingCapacity: true)
    }

    private func updateHeaderSummary() {
        let stats = contentIndex.tree.subtreeStats(for: .root)
        let text: String
        if stats.topics == 0 && stats.notes == 0 {
            text = ""
        } else if stats.topics > 0 && stats.notes > 0 {
            text = "\(stats.topics) 主题 · 已关联 \(stats.notes) 篇笔记"
        } else if stats.topics > 0 {
            text = "\(stats.topics) 主题"
        } else {
            text = "已关联 \(stats.notes) 篇笔记"
        }
        if headerStatsLabel.stringValue != text {
            headerStatsLabel.stringValue = text
        }
        // In Outline at root, the document header already displays stats cleanly below the title.
        headerStatsLabel.isHidden = focusedRoot != .root || presentation == .outline || text.isEmpty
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
                draft: topicEdit.map { OverviewMapDraft(node: $0.node, details: $0.details, text: topicEditor.string) }
            )
            if let edit = topicEdit, let rect = mindMapView.editorFrame(for: edit.node, details: edit.details) {
                topicEditor.frame = rect
                topicEditor.textContainer?.containerSize = NSSize(width: rect.width, height: .greatestFiniteMagnitude)
            }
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
        dismissQuickFind(restoreFocus: false)
        structuralUndo.removeAllActions()
    }

    // MARK: - In-Overview Quick Find (⌘F)

    func presentQuickFind() {
        guard commitTopicEditing() else { return }
        quickFindBar.isHidden = false
        quickFindBar.updateMatchCount(
            current: quickFindCursor,
            total: quickFindMatches.count,
            hasQuery: !quickFindBar.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
        window?.makeFirstResponder(quickFindBar.field)
        quickFindBar.field.selectText(nil)
    }

    func dismissQuickFind(restoreFocus: Bool = true) {
        guard !quickFindBar.isHidden || !quickFindMatches.isEmpty else { return }
        quickFindBar.isHidden = true
        quickFindBar.field.stringValue = ""
        quickFindMatches = []
        quickFindCursor = 0
        mindMapView.canvas.highlightedNodes = []
        outlineView.highlightedNodes = []
        if restoreFocus {
            focusFirstResponder()
        }
    }

    private func applyQuickFindQuery(_ rawQuery: String, autoReveal: Bool = true) {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else {
            quickFindMatches = []
            quickFindCursor = 0
            mindMapView.canvas.highlightedNodes = []
            outlineView.highlightedNodes = []
            quickFindBar.updateMatchCount(current: 0, total: 0, hasQuery: false)
            return
        }

        // DFS search across entire Overview tree so matches are ordered top-to-bottom.
        var matches: [OverviewNodeID] = []
        var stack: [OverviewNodeID] = [.root]
        while let current = stack.popLast() {
            let title = contentIndex.displayTitle(for: current).lowercased()
            let details = contentIndex.details(for: current).lowercased()
            if title.contains(query) || (!details.isEmpty && details.contains(query)) {
                matches.append(current)
            }
            if let children = contentIndex.tree.children[current], !children.isEmpty {
                stack.append(contentsOf: children.reversed())
            }
        }

        quickFindMatches = matches
        quickFindCursor = 0
        let matchSet = Set(matches)
        mindMapView.canvas.highlightedNodes = matchSet
        outlineView.highlightedNodes = matchSet
        quickFindBar.updateMatchCount(current: 0, total: matches.count, hasQuery: true)

        if autoReveal, let first = matches.first {
            revealNode(first)
        }
    }

    private func stepQuickFind(by delta: Int) {
        guard !quickFindMatches.isEmpty else { return }
        let count = quickFindMatches.count
        quickFindCursor = ((quickFindCursor + delta) % count + count) % count
        quickFindBar.updateMatchCount(current: quickFindCursor, total: count, hasQuery: true)
        revealNode(quickFindMatches[quickFindCursor])
    }

    // MARK: - Presentation & Viewport Controls

    func setPresentation(_ next: OverviewPresentation) {
        guard presentation != next, commitTopicEditing() else { return }
        captureViewportState()
        presentation = next
        owner?.noteStore.libraryOverviewModeRawValue = next.rawValue
        applyPresentationVisibility()
        updatePresentationChrome()
        updateHeaderSummary()
        reloadActivePresentation()
        if next == .mindMap {
            needsInitialMindMapFit = false
            mindMapView.layoutSubtreeIfNeeded()
            if let activeNode {
                mindMapView.centerNode(activeNode)
            } else {
                mindMapView.fitInitialViewport()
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
            mindMapView.fitInitialViewport()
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
        modeSwitcher.selection = presentation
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
            headerStatsLabel.isHidden = presentation == .outline || headerStatsLabel.stringValue.isEmpty
            return
        }

        breadcrumbScroll.isHidden = false
        headerStatsLabel.isHidden = true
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

        // Quick step-up button before breadcrumbs.
        let parentNode = contentIndex.tree.parents[focusedRoot] ?? .root
        let backBtn = OverviewMicroIconButton(symbol: "chevron.left", pointSize: 10.5, weight: .semibold, label: "返回上级主题") { [weak self] in
            self?.focus(parentNode)
        }
        backBtn.frame = NSRect(x: 0, y: 1, width: 20, height: 20)
        breadcrumbContent.addSubview(backBtn)
        x = 24

        func append(_ label: String, current: Bool, action: @escaping () -> Void) {
            let button = OverviewActionButton(label, action: action)
            button.font = .systemFont(ofSize: 12.5, weight: current ? .medium : .regular)
            button.alignment = .left
            button.lineBreakMode = .byTruncatingTail
            button.cell?.usesSingleLineMode = true
            button.cell?.wraps = false
            button.attributedTitle = NSAttributedString(
                string: label,
                attributes: [
                    .font: button.font!,
                    .foregroundColor: current ? OverviewMetrics.primaryText : OverviewMetrics.tertiaryText
                ]
            )
            let natural = ceil((label as NSString).size(withAttributes: [.font: button.font!]).width) + 10
            button.frame = NSRect(x: x, y: 1, width: min(natural, max(84, available * 0.42)), height: 20)
            button.setAccessibilityLabel(current ? label : "返回 \(label)")
            button.toolTip = label
            breadcrumbContent.addSubview(button)
            x += button.frame.width
        }

        for (idx, node) in path.enumerated() {
            if idx > 0 {
                let arrow = NSImageView(image: OverviewMetrics.symbol("chevron.right", pointSize: 8.5, weight: .medium) ?? NSImage())
                arrow.contentTintColor = OverviewMetrics.subtleText
                arrow.setAccessibilityElement(false)
                arrow.frame = NSRect(x: x + 2, y: 6, width: 10, height: 10)
                breadcrumbContent.addSubview(arrow)
                x += 14
            }
            let title = node == .root ? "总览" : titles[idx]
            append(title, current: node == focusedRoot) { [weak self] in
                self?.focus(node)
            }
        }

        breadcrumbContent.frame = NSRect(x: 0, y: 0, width: max(1, x), height: 22)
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
        updateHeaderSummary()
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
        if focusedRoot != .root && !ancestors.contains(focusedRoot) && node != focusedRoot {
            focusedRoot = .root
            updateHeaderSummary()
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
        revealSelectionInViewport()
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
            revealSelectionInViewport()
        }
        return success
    }

    func canReorderSibling(_ node: OverviewNodeID, delta: Int) -> Bool {
        guard delta != 0, node != focusedRoot, node != .root, node != .unassigned else { return false }
        let tree = contentIndex.tree
        guard let parent = tree.parents[node] else { return false }
        let sameKindSiblings = tree.children[parent, default: []].filter { $0.isCard == node.isCard }
        guard let idx = sameKindSiblings.firstIndex(of: node) else { return false }
        return sameKindSiblings.indices.contains(idx + delta)
    }

    @discardableResult
    func reorderSibling(_ node: OverviewNodeID, delta: Int) -> Bool {
        guard canReorderSibling(node, delta: delta), commitTopicEditing() else { return false }
        let tree = contentIndex.tree
        guard let parent = tree.parents[node] else { return false }
        let sameKindSiblings = tree.children[parent, default: []].filter { $0.isCard == node.isCard }
        guard let idx = sameKindSiblings.firstIndex(of: node) else { return false }
        let targetIdx = idx + delta
        guard sameKindSiblings.indices.contains(targetIdx) else { return false }
        let targetSibling = sameKindSiblings[targetIdx]
        return move(node, to: parent, relativeTo: targetSibling, after: delta > 0)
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
        let siblings = tree.children[parentNode, default: []]
        let nextSelection: OverviewNodeID
        if let idx = siblings.firstIndex(of: node) {
            if idx + 1 < siblings.count {
                nextSelection = siblings[idx + 1]
            } else if idx > 0 {
                nextSelection = siblings[idx - 1]
            } else {
                nextSelection = parentNode
            }
        } else {
            nextSelection = parentNode
        }
        if case .card(let cardID) = node {
            _ = owner?.changeOverview { $0.removeCard(cardID) }
        } else {
            let removed = Set([node] + tree.descendants(of: node))
            let removedAreaIDs = Set(removed.compactMap(\.areaID))
            let cardIDs = Set(removed.compactMap(\.cardID)).union(
                state.cards.compactMap { card in
                    guard let areaID = card.areaID, removedAreaIDs.contains(areaID) else { return nil }
                    return card.id
                }
            )
            _ = owner?.changeOverview { state in
                state.areas.removeAll { removed.contains(.area($0.id)) }
                state.cards.removeAll { cardIDs.contains($0.id) }
                state.connections.removeAll { cardIDs.contains($0.from) || cardIDs.contains($0.to) }
            }
        }
        activeNode = nextSelection
        reloadActivePresentation()
        revealSelectionInViewport()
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

    // MARK: - Single Lazy Surface-Matched Inline Topic Editor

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
        let isMindMapRoot = presentation == .mindMap && node == focusedRoot
        if presentation == .outline {
            outlineView.updateSelectionAndEditing(activeNode: activeNode, editing: topicEdit)
            guard let rect = outlineView.editorFrame(for: node, details: details) else {
                topicEdit = nil
                return
            }
            targetHost = outlineView.outlineView
            frame = NSRect(x: rect.minX - 4, y: rect.minY - 2, width: max(140, rect.width + 8), height: max(25, rect.height + 4))
        } else {
            topicEditor.string = initialValue
            reloadActivePresentation()
            guard let rect = mindMapView.editorFrame(for: node, details: details) else {
                topicEdit = nil
                return
            }
            targetHost = mindMapView.canvas
            frame = rect
        }

        let isRoot = (node == focusedRoot)
        let font: NSFont
        let lineHeight: CGFloat
        if details {
            font = presentation == .outline ? OverviewMetrics.outlineDetailFont : OverviewMetrics.mapDetailFont
            lineHeight = presentation == .outline ? 19 : 17
        } else if presentation == .outline {
            let depth = contentIndex.tree.parents[node] == focusedRoot ? 0 : 1
            font = isRoot ? OverviewMetrics.outlineRootTitleFont : (depth == 0 ? OverviewMetrics.outlinePrimaryTopicFont : OverviewMetrics.outlineTopicFont)
            lineHeight = isRoot ? 34 : (depth == 0 ? 23 : 21)
        } else {
            let depth = mindMapView.mapLayout?.node(for: node)?.depth ?? 1
            font = depth == 0 ? OverviewMetrics.mapRootFont : (depth == 1 ? OverviewMetrics.mapBranchFont : OverviewMetrics.mapLeafFont)
            lineHeight = depth == 0 ? 26 : (depth == 1 ? 21 : 20)
        }

        // Surface-match inline editor seamlessly to the node being edited!
        let bgColor: NSColor
        let fgColor: NSColor
        if isMindMapRoot {
            bgColor = OverviewMetrics.rootFill
            fgColor = details ? OverviewMetrics.rootText.withAlphaComponent(0.72) : OverviewMetrics.rootText
        } else {
            bgColor = presentation == .mindMap ? OverviewMetrics.topicFill : OverviewMetrics.background
            fgColor = details ? OverviewMetrics.secondaryText : OverviewMetrics.primaryText
        }

        let paragraph = OverviewMetrics.paragraphStyle(lineHeight: lineHeight)
        topicEditor.removeFromSuperview()
        let inline = presentation == .mindMap
        topicEditor.isVerticallyResizable = !inline
        topicEditor.drawsBackground = !inline
        topicEditor.layer?.borderWidth = inline ? 0 : 1.5
        topicEditor.layer?.cornerRadius = inline ? 0 : 6
        topicEditor.textContainerInset = inline ? .zero : NSSize(width: 4, height: 2)
        topicEditor.frame = frame
        topicEditor.font = font
        topicEditor.backgroundColor = bgColor
        topicEditor.textColor = fgColor
        topicEditor.insertionPointColor = fgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            topicEditor.layer?.borderColor = OverviewMetrics.accentStroke.cgColor
        }
        topicEditor.defaultParagraphStyle = paragraph
        topicEditor.typingAttributes = [
            .font: font,
            .foregroundColor: fgColor,
            .paragraphStyle: paragraph
        ]
        // Align TextKit with the vertically centered Core Text glyphs on the canvas.
        if inline { topicEditor.typingAttributes[.baselineOffset] = 2 }
        topicEditor.textContainer?.containerSize = NSSize(width: inline ? frame.width : max(100, frame.width - 8), height: .greatestFiniteMagnitude)
        topicEditor.string = initialValue
        if inline, let storage = topicEditor.textStorage {
            storage.setAttributes(topicEditor.typingAttributes, range: NSRange(location: 0, length: storage.length))
        }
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
                reloadActivePresentation()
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

        if presentation == .mindMap {
            reloadActivePresentation()
            return
        }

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
        let modifiers = NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) ?? []

        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            _ = commitTopicEditing()
            focusFirstResponder()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:))
            || commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
            || commandSelector == #selector(NSResponder.insertLineBreak(_:)) {
            // Shift+Return or Option+Return inserts a newline inside the node title/details.
            if modifiers.contains(.shift) || modifiers.contains(.option) {
                textView.insertNewlineIgnoringFieldEditor(nil)
                return true
            }
            // Cmd+Return always commits and exits edit mode keeping the node selected.
            if modifiers.contains(.command) {
                _ = commitTopicEditing()
                focusFirstResponder()
                return true
            }
            if edit.details {
                return false
            }
            guard commitTopicEditing() else { return true }
            if presentation == .outline {
                // Mubu flow: Return in Outline commits and inserts a sibling right below.
                createSibling(of: edit.node)
            } else {
                // XMind flow: Return in MindMap commits and keeps the node selected;
                // pressing Return again while selected creates a sibling.
                focusFirstResponder()
            }
            return true
        }
        if commandSelector == #selector(NSResponder.insertTab(_:)) ||
            commandSelector == #selector(NSResponder.insertBacktab(_:)) {
            guard commitTopicEditing() else { return true }
            if presentation == .mindMap {
                if commandSelector == #selector(NSResponder.insertTab(_:)) {
                    createTopic(parent: edit.node)
                } else {
                    _ = changeIndent(edit.node, outward: true)
                    focusFirstResponder()
                }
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
        guard let responder = window?.firstResponder as? NSView,
              responder === self || responder.isDescendant(of: self),
              event.modifierFlags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        if topicEdit != nil {
            if event.keyCode == 36 || event.keyCode == 76 {
                _ = commitTopicEditing()
                focusFirstResponder()
                return true
            }
            return super.performKeyEquivalent(with: event)
        }
        return handleKey(event) || super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if !handleKey(event) { super.keyDown(with: event) }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let text = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.numericPad, .function])
        let node = activeNode ?? focusedRoot

        if modifiers.contains(.command) {
            if text == "f" {
                presentQuickFind()
                return true
            }
            if text == "z" {
                modifiers.contains(.shift) ? structuralUndo.redo() : structuralUndo.undo()
                return true
            }
            if text == "." {
                if node != focusedRoot, (contentIndex.tree.directChildCounts[node] ?? 0) > 0 {
                    toggleBranch(node)
                }
                return true
            }
            if event.keyCode == 125 || event.keyCode == 126 {
                return reorderSibling(node, delta: event.keyCode == 125 ? 1 : -1)
            }
            if presentation == .mindMap && ["+", "=", "-", "0", "1"].contains(text) {
                if text == "0" {
                    mindMapView.setZoom(1.0)
                    mindMapView.centerRoot()
                } else if text == "1" {
                    mindMapView.fitToWindow()
                } else {
                    mindMapView.changeZoom(by: text == "-" ? -0.15 : 0.15)
                }
                return true
            }
            return false
        }
        if modifiers == .option && (event.keyCode == 125 || event.keyCode == 126) {
            return reorderSibling(node, delta: event.keyCode == 125 ? 1 : -1)
        }
        if !modifiers.intersection([.option, .control]).isEmpty { return false }

        switch event.keyCode {
        case 36, 76: // Return / Enter
            if case .card(let cardID) = node {
                owner?.openOverviewCard(cardID)
            } else {
                createSibling(of: node)
            }
            return true
        case 48: // Tab / Shift-Tab
            if modifiers.contains(.shift) {
                _ = changeIndent(node, outward: true)
            } else if presentation == .outline {
                _ = changeIndent(node, outward: false)
            } else if case .card(let cardID) = node {
                owner?.openOverviewCard(cardID)
            } else {
                createTopic(parent: node)
            }
            return true
        case 49, 120: // Space / F2 -> seamless inline edit without clearing text
            if !node.isCard, node != .unassigned {
                beginTopicEdit(node, details: false)
            }
            return true
        case 44: // '/' -> fold/expand branch (XMind/Mubu standard)
            if node != focusedRoot, (contentIndex.tree.directChildCounts[node] ?? 0) > 0 {
                toggleBranch(node)
            }
            return true
        case 51, 117: // Delete / Forward Delete -> safe remove from overview only (undoable!)
            removeFromOverview(node)
            return true
        case 53: // Escape -> close quick find first, else step up from focused subtopic
            if !quickFindBar.isHidden {
                dismissQuickFind()
                return true
            }
            if focusedRoot != .root {
                focus(contentIndex.tree.parents[focusedRoot] ?? .root)
                return true
            }
            return false
        case 123, 124: // Left / Right (Spatially aware in balanced MindMap!)
            let isRightKey = event.keyCode == 124
            let tree = contentIndex.tree

            if presentation == .mindMap, mapStructure == .balanced, let layout = mindMapView.mapLayout {
                if node == focusedRoot {
                    let targetSide: CGFloat = isRightKey ? 1 : -1
                    if let firstOnSide = layout.nodes.first(where: { $0.depth == 1 && $0.side == targetSide }) {
                        _ = select(firstOnSide.id)
                        revealSelectionInViewport()
                    }
                    return true
                }
                if let mapNode = layout.node(for: node) {
                    let movingDeeper = (mapNode.side > 0 && isRightKey) || (mapNode.side < 0 && !isRightKey)
                    if movingDeeper {
                        if collapsed.contains(node) {
                            toggleBranch(node)
                        } else if let firstChild = tree.children[node]?.first {
                            _ = select(firstChild)
                            revealSelectionInViewport()
                        }
                    } else if let parent = tree.parents[node] {
                        _ = select(parent)
                        revealSelectionInViewport()
                    }
                    return true
                }
            }

            if presentation == .mindMap {
                if isRightKey {
                    if collapsed.contains(node) {
                        toggleBranch(node)
                    } else if let firstChild = tree.children[node]?.first {
                        _ = select(firstChild)
                        revealSelectionInViewport()
                    }
                } else if let parent = tree.parents[node], node != focusedRoot {
                    _ = select(parent)
                    revealSelectionInViewport()
                }
                return true
            }

            if isRightKey {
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
            let goingDown = event.keyCode == 125
            if presentation == .mindMap {
                if let nextNode = nextVerticalMindMapNode(from: node, goingDown: goingDown) {
                    _ = select(nextNode)
                    revealSelectionInViewport()
                }
                return true
            }
            let order = outlineView.visibleNodeOrder()
            guard let idx = order.firstIndex(of: node) else {
                if let first = order.first {
                    _ = select(first)
                    revealSelectionInViewport()
                }
                return true
            }
            let next = idx + (goingDown ? 1 : -1)
            if order.indices.contains(next) {
                _ = select(order[next])
                revealSelectionInViewport()
            }
            return true
        default:
            let isPrintableText = !text.isEmpty && text != " " && text != "/" && text.unicodeScalars.allSatisfy { scalar in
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

    private func nextVerticalMindMapNode(from node: OverviewNodeID, goingDown: Bool) -> OverviewNodeID? {
        guard let layout = mindMapView.mapLayout,
              let current = layout.node(for: node) else { return nil }
        if node == focusedRoot {
            let depthOne = layout.nodes.filter { $0.depth == 1 }
            guard !depthOne.isEmpty else { return nil }
            return (goingDown ? depthOne.min(by: { $0.frame.midY < $1.frame.midY }) : depthOne.max(by: { $0.frame.midY < $1.frame.midY }))?.id
        }

        // 1. Prefer immediate sibling on the same side in visual Y order (XMind intuition).
        if let parent = contentIndex.tree.parents[node] {
            let siblingsOnSide = contentIndex.tree.children[parent, default: []]
                .compactMap { layout.node(for: $0) }
                .filter { $0.side == current.side }
                .sorted { $0.frame.midY < $1.frame.midY }
            if let idx = siblingsOnSide.firstIndex(where: { $0.id == node }) {
                let nextIdx = idx + (goingDown ? 1 : -1)
                if siblingsOnSide.indices.contains(nextIdx) {
                    return siblingsOnSide[nextIdx].id
                }
            }
        }

        // 2. Otherwise jump to the visually closest node on the same side at the same depth (or any depth on same side).
        let sameSideCandidates = layout.nodes.filter { candidate in
            guard candidate.id != node, candidate.id != focusedRoot, candidate.side == current.side else { return false }
            return goingDown ? (candidate.frame.midY > current.frame.midY + 1) : (candidate.frame.midY < current.frame.midY - 1)
        }
        let sameDepth = sameSideCandidates.filter { $0.depth == current.depth }
        let pool = sameDepth.isEmpty ? sameSideCandidates : sameDepth
        return pool.min { lhs, rhs in
            let dyL = abs(lhs.frame.midY - current.frame.midY)
            let dyR = abs(rhs.frame.midY - current.frame.midY)
            if abs(dyL - dyR) > 4 { return dyL < dyR }
            return abs(lhs.frame.midX - current.frame.midX) < abs(rhs.frame.midX - current.frame.midX)
        }?.id
    }

    private func revealSelectionInViewport() {
        guard let activeNode else { return }
        if presentation == .outline {
            outlineView.scrollToNode(activeNode)
        } else {
            mindMapView.ensureNodeVisible(activeNode)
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

        menu.addItem(OverviewMenuItem("复制主题大纲") { [weak self] in
            guard let self, self.commitTopicEditing() else { return }
            let text = self.contentIndex.outlineMarkdown(for: node)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        })

        if node != focusedRoot {
            menu.addItem(.separator())
            menu.addItem(OverviewMenuItem("进入主题") { [weak self] in self?.focus(node) })
            if canReorderSibling(node, delta: -1) {
                menu.addItem(OverviewMenuItem("上移 (⌘↑)") { [weak self] in
                    _ = self?.reorderSibling(node, delta: -1)
                })
            }
            if canReorderSibling(node, delta: 1) {
                menu.addItem(OverviewMenuItem("下移 (⌘↓)") { [weak self] in
                    _ = self?.reorderSibling(node, delta: 1)
                })
            }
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
    func outlineCreateNewNote(in parent: OverviewNodeID) {
        owner?.createNoteInOverview(area: parent.areaID)
    }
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
    func mindMapFocusNode(_ node: OverviewNodeID) { focus(node) }
    func mindMapBeginTopicEdit(_ node: OverviewNodeID, details: Bool) { beginTopicEdit(node, details: details) }
    func mindMapOpenCard(_ cardID: UUID) { owner?.openOverviewCard(cardID) }
    func mindMapToggleBranch(_ node: OverviewNodeID) { toggleBranch(node) }
    func mindMapCreateChild(of node: OverviewNodeID) { createTopic(parent: node) }
    func mindMapMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool { move(node, to: parent) }
    func mindMapMoveNode(_ node: OverviewNodeID, placement: OverviewMindMapDropPlacement) -> Bool {
        switch placement {
        case .onto(let target):
            return move(node, to: target)
        case .before(let sibling, let parent):
            return move(node, to: parent, relativeTo: sibling, after: false)
        case .after(let sibling, let parent):
            return move(node, to: parent, relativeTo: sibling, after: true)
        }
    }
    func mindMapCanMoveNode(_ node: OverviewNodeID, to parent: OverviewNodeID) -> Bool { canMove(node, to: parent) }
    func mindMapContextMenu(for node: OverviewNodeID?) -> NSMenu? { makeContextMenu(for: node) }
    func mindMapHandleKeyDown(_ event: NSEvent) -> Bool { handleKey(event) }
    func mindMapSpaceTapped() {
        let node = activeNode ?? focusedRoot
        if !node.isCard, node != .unassigned {
            beginTopicEdit(node, details: false)
        }
    }
    func mindMapToggleStructure() {
        setStructure(mapStructure == .balanced ? .right : .balanced)
    }

    // MARK: - Helpers

    func nodeTitle(_ node: OverviewNodeID) -> String { contentIndex.displayTitle(for: node) }
    func rawNodeTitle(_ node: OverviewNodeID) -> String { contentIndex.rawTitle(for: node) }
    func nodeDetails(_ node: OverviewNodeID) -> String { contentIndex.details(for: node) }
}
