import AppKit
import MudsnoteCore
import Synchronization

struct LibraryGallerySection {
    let title: String?
    var notes: [NoteSearchResult]
}

enum LibraryGalleryProjection {
    static func displayTitle(for note: NoteSearchResult) -> String {
        let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.isEmpty else { return title }
        let fallback = note.url.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? LibraryCopy.newNote : fallback
    }

    static func sections(from rows: [LibraryNoteListRow]) -> [LibraryGallerySection] {
        var sections: [LibraryGallerySection] = []
        var pendingTitle: String?
        var pendingNotes: [NoteSearchResult] = []

        func appendPendingSection() {
            guard !pendingNotes.isEmpty else { return }
            sections.append(LibraryGallerySection(title: pendingTitle, notes: pendingNotes))
            pendingNotes.removeAll(keepingCapacity: true)
        }

        for row in rows {
            switch row {
            case .group(let title):
                appendPendingSection()
                pendingTitle = title
            case .note(let note):
                pendingNotes.append(note)
            }
        }
        appendPendingSection()
        return sections
    }
}

// MARK: - Single-Column Flomo Card Stream Layout (O(N) prepare, O(visible) query)

@MainActor
protocol LibraryWaterfallLayoutDelegate: AnyObject {
    func waterfallLayout(_ layout: LibraryWaterfallLayout, heightsForSection section: Int, columnWidth: CGFloat) -> [CGFloat]
    func waterfallLayout(_ layout: LibraryWaterfallLayout, headerHeightForSection section: Int) -> CGFloat
}

@MainActor
final class LibraryWaterfallLayout: NSCollectionViewLayout {
    static let maxCardWidth: CGFloat = 680

    weak var delegate: LibraryWaterfallLayoutDelegate? { didSet { resetPreparedGeometry() } }

    var horizontalInset: CGFloat = 22 { didSet { resetPreparedGeometry() } }
    var verticalInset: CGFloat = 14 { didSet { resetPreparedGeometry() } }
    var columnSpacing: CGFloat = 14
    var itemSpacing: CGFloat = 12 { didSet { resetPreparedGeometry() } }
    var sectionSpacing: CGFloat = 18 { didSet { resetPreparedGeometry() } }

    private var itemAttributes: [[NSCollectionViewLayoutAttributes]] = []
    private var headerAttributes: [Int: NSCollectionViewLayoutAttributes] = [:]
    private var stripBuckets: [[NSCollectionViewLayoutAttributes]] = []
    private let stripHeight: CGFloat = 256
    private var contentSize: CGSize = .zero
    private var lastPreparedWidth: CGFloat = 0
    var editingPath: IndexPath? {
        didSet {
            resetPreparedGeometry()
            invalidateLayout()
        }
    }

    func resetPreparedGeometry() {
        lastPreparedWidth = 0
    }

    static func columnCount(for availableWidth: CGFloat) -> Int {
        1
    }

    static func cardColumnFrame(in viewportWidth: CGFloat, horizontalInset: CGFloat = 22) -> (x: CGFloat, width: CGFloat) {
        let innerWidth = max(180, viewportWidth - horizontalInset * 2)
        let cardWidth = min(maxCardWidth, innerWidth)
        let cardX = floor((viewportWidth - cardWidth) / 2)
        return (cardX, cardWidth)
    }

    override func prepare() {
        super.prepare()
        guard let collectionView else { return }
        let viewportWidth = collectionView.enclosingScrollView?.contentView.bounds.width ?? 0
        let width = max(240, viewportWidth > 1 ? viewportWidth : collectionView.bounds.width)
        // AppKit can prepare again while scrolling or changing selection.
        guard width != lastPreparedWidth else { return }
        lastPreparedWidth = width

        itemAttributes.removeAll(keepingCapacity: true)
        headerAttributes.removeAll(keepingCapacity: true)
        stripBuckets.removeAll(keepingCapacity: true)

        let sectionCount = collectionView.numberOfSections
        guard sectionCount > 0 else {
            contentSize = CGSize(width: width, height: 0)
            return
        }

        let column = Self.cardColumnFrame(in: width, horizontalInset: horizontalInset)
        let colWidth = column.width
        let cardX = column.x

        var allAttrs: [NSCollectionViewLayoutAttributes] = []
        var cursorY = verticalInset

        for section in 0..<sectionCount {
            let headerH = delegate?.waterfallLayout(self, headerHeightForSection: section) ?? 0
            if headerH > 0 {
                let headerIndexPath = IndexPath(item: 0, section: section)
                let attr = NSCollectionViewLayoutAttributes(
                    forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
                    with: headerIndexPath
                )
                attr.frame = CGRect(x: cardX, y: cursorY, width: colWidth, height: headerH)
                headerAttributes[section] = attr
                allAttrs.append(attr)
                cursorY += headerH + 6
            }

            let itemCount = collectionView.numberOfItems(inSection: section)
            let heights = delegate?.waterfallLayout(self, heightsForSection: section, columnWidth: colWidth) ?? []
            var sectionAttrs: [NSCollectionViewLayoutAttributes] = []
            sectionAttrs.reserveCapacity(itemCount)

            for item in 0..<itemCount {
                let indexPath = IndexPath(item: item, section: section)
                let cardH = indexPath == editingPath ? GalleryInlineEditor.height : (heights.indices.contains(item) ? heights[item] : 96)
                let attr = NSCollectionViewLayoutAttributes(forItemWith: indexPath)
                attr.frame = CGRect(x: cardX, y: cursorY, width: colWidth, height: cardH)
                sectionAttrs.append(attr)
                allAttrs.append(attr)
                cursorY += cardH + itemSpacing
            }

            itemAttributes.append(sectionAttrs)
            if itemCount > 0 {
                cursorY -= itemSpacing
            }
            if section < sectionCount - 1 {
                cursorY += sectionSpacing
            }
        }

        let totalHeight = max(cursorY + verticalInset, 0)
        contentSize = CGSize(width: width, height: totalHeight)

        // Index attributes into 256pt horizontal strips for O(visible) scroll queries.
        let bucketCount = max(1, Int(ceil(totalHeight / stripHeight)))
        stripBuckets = Array(repeating: [], count: bucketCount)
        for attr in allAttrs {
            let minB = max(0, min(bucketCount - 1, Int(floor(attr.frame.minY / stripHeight))))
            let maxB = max(0, min(bucketCount - 1, Int(floor(attr.frame.maxY / stripHeight))))
            for b in minB...maxB {
                stripBuckets[b].append(attr)
            }
        }
    }

    override var collectionViewContentSize: NSSize {
        contentSize
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        abs(newBounds.width - lastPreparedWidth) > 1
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        guard !stripBuckets.isEmpty, !rect.isEmpty else { return [] }
        let minB = max(0, min(stripBuckets.count - 1, Int(floor(rect.minY / stripHeight))))
        let maxB = max(0, min(stripBuckets.count - 1, Int(floor(rect.maxY / stripHeight))))
        if minB == maxB {
            return stripBuckets[minB].filter { $0.frame.intersects(rect) }
        }
        var seen = Set<ObjectIdentifier>()
        var result: [NSCollectionViewLayoutAttributes] = []
        result.reserveCapacity(32)
        for b in minB...maxB {
            for attr in stripBuckets[b] where attr.frame.intersects(rect) {
                if seen.insert(ObjectIdentifier(attr)).inserted {
                    result.append(attr)
                }
            }
        }
        return result
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard itemAttributes.indices.contains(indexPath.section),
              itemAttributes[indexPath.section].indices.contains(indexPath.item) else {
            return nil
        }
        return itemAttributes[indexPath.section][indexPath.item]
    }

    override func layoutAttributesForSupplementaryView(
        ofKind elementKind: NSCollectionView.SupplementaryElementKind,
        at indexPath: IndexPath
    ) -> NSCollectionViewLayoutAttributes? {
        guard elementKind == NSCollectionView.elementKindSectionHeader else { return nil }
        return headerAttributes[indexPath.section]
    }
}

// MARK: - Collection View

@MainActor
final class LibraryGalleryCollectionView: NSCollectionView {
    var onKeyCommand: ((LibraryNoteKeyCommand) -> Bool)?
    var onContextMenu: ((IndexPath) -> NSMenu?)?
    var onEscape: (() -> Bool)?
    var onEdit: ((IndexPath, Bool) -> Void)?
    weak var inlineEditor: GalleryInlineEditor?

    override func layout() {
        super.layout()
        positionInlineEditor()
    }

    func positionInlineEditor() {
        guard let inlineEditor, let clip = inlineEditor.superview,
              let frame = collectionViewLayout?.layoutAttributesForItem(at: inlineEditor.path)?.frame else { return }
        inlineEditor.frame = convert(frame, to: clip)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2, let path = indexPathForItem(at: point) {
            let label = (item(at: path) as? LibraryGalleryItem)?.previewTextLabel
            let body = label.map { !$0.isHidden && $0.bounds.contains($0.convert(point, from: self)) } ?? false
            onEdit?(path, body)
            return
        }
        let card = indexPathForItem(at: point).flatMap { item(at: $0) as? LibraryGalleryItem }
        card?.isPointerDown = true
        defer { card?.isPointerDown = false }
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.numericPad, .function])
        guard modifiers.isEmpty else {
            super.keyDown(with: event)
            return
        }

        if event.keyCode == 53, onEscape?() == true {
            return
        }

        let command: LibraryNoteKeyCommand?
        switch event.keyCode {
        case 36, 76:
            command = .open
        case 51, 117:
            command = .delete
        case 125:
            command = .moveDown
        case 126:
            command = .moveUp
        default:
            command = nil
        }
        if let command, onKeyCommand?(command) == true {
            return
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let location = convert(event.locationInWindow, from: nil)
        guard let indexPath = indexPathForItem(at: location) else {
            return super.menu(for: event)
        }
        if !selectionIndexPaths.contains(indexPath) {
            selectionIndexPaths = [indexPath]
        }
        return onContextMenu?(indexPath) ?? super.menu(for: event)
    }
}

/// One measurement per note, shared across category filters and search results.
@MainActor
struct LibraryGalleryHeightCache {
    private struct Entry {
        let title: String
        let snippet: String
        let hasImage: Bool
        let width: CGFloat
        let height: CGFloat
    }
    private var entries: [URL: Entry] = [:]

    mutating func heights(for notes: [NoteSearchResult], width: CGFloat) -> [CGFloat] {
        var values = Array(repeating: CGFloat.zero, count: notes.count)
        var missing: [Int] = []
        for (i, note) in notes.enumerated() {
            if let entry = entries[note.url], entry.width == width, entry.hasImage == (note.thumbnailURL != nil),
               entry.title == note.title, entry.snippet == note.snippet {
                values[i] = entry.height
            } else {
                missing.append(i)
            }
        }
        guard !missing.isEmpty else { return values }

        // Use independent Core Text objects per batch. Only the main actor publishes the final geometry.
        let indices = missing
        let batchSize = 64
        let batches = (indices.count + batchSize - 1) / batchSize
        let measured = Mutex(Array(repeating: [CGFloat](), count: batches))
        DispatchQueue.concurrentPerform(iterations: batches) { batch in
            let start = batch * batchSize
            let heights = indices[start..<min(start + batchSize, indices.count)].map { i in
                let note = notes[i]
                return LibraryGalleryItem.preferredHeight(
                    title: LibraryGalleryProjection.displayTitle(for: note), snippet: note.snippet,
                    hasImage: note.thumbnailURL != nil, columnWidth: width
                )
            }
            measured.withLock { $0[batch] = heights }
        }
        if entries.count + indices.count > 8192 { entries.removeAll(keepingCapacity: true) }
        for (i, height) in zip(indices, measured.withLock({ $0 }).joined()) {
            let note = notes[i]
            values[i] = height
            if entries.count < 8192 {
                entries[note.url] = Entry(title: note.title, snippet: note.snippet,
                    hasImage: note.thumbnailURL != nil, width: width, height: height)
            }
        }
        return values
    }
}

// MARK: - MudsUI Single-Column Flomo Paper Card Item

@MainActor
final class LibraryGalleryItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("LibraryGalleryItem")
    nonisolated private static var cardTitleFont: NSFont { .systemFont(ofSize: 15, weight: .semibold) }
    nonisolated private static var cardBodyFont: NSFont { .systemFont(ofSize: 13.5, weight: .regular) }
    private static let cardDateFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
    nonisolated private static let cardHorizontalPadding: CGFloat = 16
    nonisolated private static let cardVerticalPadding: CGFloat = 14
    nonisolated private static let headerRowHeight: CGFloat = 16
    nonisolated private static let headerToBodyGap: CGFloat = 6
    nonisolated private static let bodyLineSpacing: CGFloat = 2.5
    nonisolated private static let imagePreviewHeight: CGFloat = 168
    nonisolated private static let bodyToImageGap: CGFloat = 10

    let previewSurface = LibraryAdaptiveSurfaceView(color: OverviewMetrics.topicFill)
    let previewImageView = NSImageView()
    let imageDivider = NSView()
    let titleLabel = NSTextField(wrappingLabelWithString: "")
    let previewTextLabel = NSTextField(wrappingLabelWithString: "")
    let metadataLabel = NSTextField(labelWithString: "")
    let dateLabel = NSTextField(labelWithString: "")
    let pinBadgeView = NSImageView()
    let openHoverButton = OverviewMicroIconButton(symbol: "arrow.up.right", pointSize: 10.5, weight: .semibold, label: "打开笔记")

    var onQuickOpen: (() -> Void)?

    private var imageHeightConstraint: NSLayoutConstraint?
    private var imageTopConstraint: NSLayoutConstraint?
    var isPointerDown = false {
        didSet { if oldValue != isPointerDown { updateCardHighlight() } }
    }
    private var isCardHovered = false
    private var isPinnedNote = false
    private var hasThumbnailImage = false

    override func loadView() {
        let root = HoverForwardingCardView()
        root.wantsLayer = true
        root.onHoverChanged = { [weak self] hovered in
            self?.setCardHovered(hovered)
        }
        root.onWidthChanged = { [weak self] width in
            guard let self else { return }
            let textW = max(120, width - Self.cardHorizontalPadding * 2)
            self.titleLabel.preferredMaxLayoutWidth = textW
            self.previewTextLabel.preferredMaxLayoutWidth = textW
        }

        previewSurface.wantsLayer = true
        previewSurface.layer?.cornerRadius = 12
        previewSurface.layer?.cornerCurve = .continuous
        previewSurface.layer?.masksToBounds = true
        previewSurface.onAppearanceChanged = { [weak self] in
            self?.updateCardAppearance()
        }

        previewImageView.imageScaling = .scaleAxesIndependently
        previewImageView.imageAlignment = .alignCenter
        previewImageView.wantsLayer = true
        previewImageView.layer?.contentsGravity = .resizeAspectFill
        previewImageView.layer?.cornerRadius = 8
        previewImageView.layer?.cornerCurve = .continuous
        previewImageView.layer?.masksToBounds = true
        previewImageView.isHidden = true

        imageDivider.wantsLayer = true
        imageDivider.isHidden = true
        imageDivider.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = Self.cardTitleFont
        titleLabel.textColor = OverviewMetrics.primaryText
        titleLabel.usesSingleLineMode = false
        titleLabel.cell?.wraps = true
        titleLabel.cell?.isScrollable = false
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.maximumNumberOfLines = 2
        titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        previewTextLabel.font = Self.cardBodyFont
        previewTextLabel.textColor = OverviewMetrics.secondaryText
        previewTextLabel.usesSingleLineMode = false
        previewTextLabel.cell?.wraps = true
        previewTextLabel.cell?.isScrollable = false
        previewTextLabel.lineBreakMode = .byWordWrapping
        previewTextLabel.cell?.truncatesLastVisibleLine = true
        previewTextLabel.maximumNumberOfLines = 4
        previewTextLabel.setContentCompressionResistancePriority(.defaultHigh, for: .vertical)

        dateLabel.font = Self.cardDateFont
        dateLabel.textColor = OverviewMetrics.tertiaryText
        dateLabel.alignment = .left
        dateLabel.maximumNumberOfLines = 1
        dateLabel.setContentHuggingPriority(.required, for: .horizontal)
        dateLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        metadataLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        metadataLabel.textColor = OverviewMetrics.tertiaryText
        metadataLabel.maximumNumberOfLines = 1
        metadataLabel.lineBreakMode = .byTruncatingTail
        metadataLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        pinBadgeView.image = OverviewMetrics.symbol("pin.fill", pointSize: 10, weight: .medium)
        pinBadgeView.contentTintColor = OverviewMetrics.controlActiveText
        pinBadgeView.isHidden = true
        pinBadgeView.translatesAutoresizingMaskIntoConstraints = false

        openHoverButton.cornerRadius = 6
        openHoverButton.wantsLayer = true
        openHoverButton.isHidden = true
        openHoverButton.invoke = { [weak self] in self?.onQuickOpen?() }
        openHoverButton.translatesAutoresizingMaskIntoConstraints = false

        let headerMetaRow = NSStackView(views: [pinBadgeView, dateLabel, metadataLabel, NSView()])
        headerMetaRow.orientation = .horizontal
        headerMetaRow.alignment = .centerY
        headerMetaRow.spacing = 6
        headerMetaRow.detachesHiddenViews = true
        headerMetaRow.translatesAutoresizingMaskIntoConstraints = false

        let bodyStack = NSStackView(views: [titleLabel, previewTextLabel])
        bodyStack.orientation = .vertical
        bodyStack.alignment = .leading
        bodyStack.spacing = 5
        bodyStack.detachesHiddenViews = true
        bodyStack.translatesAutoresizingMaskIntoConstraints = false

        previewSurface.translatesAutoresizingMaskIntoConstraints = false
        previewImageView.translatesAutoresizingMaskIntoConstraints = false

        previewSurface.addSubview(headerMetaRow)
        previewSurface.addSubview(bodyStack)
        previewSurface.addSubview(previewImageView)
        previewSurface.addSubview(openHoverButton)
        root.addSubview(previewSurface)

        let imgH = previewImageView.heightAnchor.constraint(equalToConstant: 0)
        imageHeightConstraint = imgH
        let imgTop = previewImageView.topAnchor.constraint(equalTo: bodyStack.bottomAnchor, constant: 0)
        imageTopConstraint = imgTop

        NSLayoutConstraint.activate([
            previewSurface.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            previewSurface.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            previewSurface.topAnchor.constraint(equalTo: root.topAnchor),
            previewSurface.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            headerMetaRow.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: Self.cardHorizontalPadding),
            headerMetaRow.trailingAnchor.constraint(equalTo: openHoverButton.leadingAnchor, constant: -8),
            headerMetaRow.topAnchor.constraint(equalTo: previewSurface.topAnchor, constant: Self.cardVerticalPadding),
            headerMetaRow.heightAnchor.constraint(equalToConstant: Self.headerRowHeight),

            pinBadgeView.widthAnchor.constraint(equalToConstant: 11),
            pinBadgeView.heightAnchor.constraint(equalToConstant: 11),

            openHoverButton.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -10),
            openHoverButton.centerYAnchor.constraint(equalTo: headerMetaRow.centerYAnchor),
            openHoverButton.widthAnchor.constraint(equalToConstant: 24),
            openHoverButton.heightAnchor.constraint(equalToConstant: 24),

            bodyStack.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: Self.cardHorizontalPadding),
            bodyStack.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -Self.cardHorizontalPadding),
            bodyStack.topAnchor.constraint(equalTo: headerMetaRow.bottomAnchor, constant: Self.headerToBodyGap),
            titleLabel.widthAnchor.constraint(equalTo: bodyStack.widthAnchor),
            previewTextLabel.widthAnchor.constraint(equalTo: bodyStack.widthAnchor),

            previewImageView.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: Self.cardHorizontalPadding),
            previewImageView.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -Self.cardHorizontalPadding),
            imgTop,
            imgH,
            previewImageView.bottomAnchor.constraint(lessThanOrEqualTo: previewSurface.bottomAnchor, constant: -Self.cardVerticalPadding)
        ])

        view = root
        updateCardAppearance()
    }

    override var isSelected: Bool {
        didSet { if oldValue != isSelected { updateCardHighlight() } }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        isCardHovered = false
        isPointerDown = false
        isPinnedNote = false
        openHoverButton.isHidden = true
        pinBadgeView.isHidden = true
        pinBadgeView.alphaValue = 1
        onQuickOpen = nil
        updateCardHighlight()
    }

    func configure(
        title: String,
        preview: String,
        date: String,
        metadata: String,
        isPinned: Bool = false,
        hasImageSlot: Bool = false,
        thumbnail: NSImage?
    ) {
        titleLabel.stringValue = title
        let dedupedPreview = MarkdownEditorDocument.nonRedundantPreview(title: title, snippet: preview)
        applyPreviewText(dedupedPreview)
        previewTextLabel.isHidden = dedupedPreview.isEmpty
        dateLabel.stringValue = date
        metadataLabel.stringValue = metadata.isEmpty ? "" : "· \(metadata)"
        metadataLabel.isHidden = metadata.isEmpty
        isPinnedNote = isPinned
        pinBadgeView.alphaValue = 1
        pinBadgeView.isHidden = !isPinned
        hasThumbnailImage = hasImageSlot || thumbnail != nil
        updateThumbnail(thumbnail, hasImageSlot: hasImageSlot)
        updateCardHighlight()
        view.setAccessibilityLabel(metadata.isEmpty ? "\(title), \(date)" : "\(title), \(metadata), \(date)")
    }

    func updateThumbnail(_ thumbnail: NSImage?, hasImageSlot: Bool? = nil) {
        let showImage = (hasImageSlot ?? hasThumbnailImage) || thumbnail != nil
        hasThumbnailImage = showImage
        previewImageView.image = thumbnail
        previewImageView.isHidden = !showImage
        previewTextLabel.maximumNumberOfLines = showImage ? 3 : 4
        imageHeightConstraint?.constant = showImage ? Self.imagePreviewHeight : 0
        imageTopConstraint?.constant = showImage ? Self.bodyToImageGap : 0
    }

    private func setCardHovered(_ hovered: Bool) {
        guard isCardHovered != hovered else { return }
        isCardHovered = hovered
        openHoverButton.isHidden = !hovered
        updateCardHighlight()
    }

    private func applyPreviewText(_ text: String) {
        guard !text.isEmpty else {
            previewTextLabel.stringValue = ""
            return
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = Self.bodyLineSpacing
        paragraph.lineBreakMode = .byWordWrapping
        previewTextLabel.attributedStringValue = NSAttributedString(
            string: text,
            attributes: [
                .font: Self.cardBodyFont,
                .foregroundColor: OverviewMetrics.secondaryText,
                .paragraphStyle: paragraph
            ]
        )
    }

    private func updateCardAppearance() {
        guard isViewLoaded else { return }
        titleLabel.textColor = OverviewMetrics.primaryText
        previewTextLabel.textColor = OverviewMetrics.secondaryText
        if !previewTextLabel.isHidden, !previewTextLabel.stringValue.isEmpty {
            applyPreviewText(previewTextLabel.stringValue)
        }
        metadataLabel.textColor = OverviewMetrics.tertiaryText
        dateLabel.textColor = OverviewMetrics.tertiaryText
        pinBadgeView.contentTintColor = OverviewMetrics.controlActiveText
        updateCardHighlight()
        previewSurface.effectiveAppearance.performAsCurrentDrawingAppearance {
            previewImageView.layer?.backgroundColor = OverviewMetrics.surface2.cgColor
            openHoverButton.layer?.backgroundColor = OverviewMetrics.raisedSurface.cgColor
            openHoverButton.layer?.cornerRadius = 6
            openHoverButton.layer?.cornerCurve = .continuous
        }
    }

    private func updateCardHighlight() {
        guard isViewLoaded else { return }
        let color: NSColor
        if isSelected || isPointerDown {
            color = OverviewMetrics.selectionFill
        } else {
            color = isCardHovered ? OverviewMetrics.hoverFill : OverviewMetrics.topicFill
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewSurface.effectiveAppearance.performAsCurrentDrawingAppearance {
            previewSurface.layer?.backgroundColor = color.cgColor
        }
        CATransaction.commit()
    }

    // Only count the lines the card can display. Avoid building a full Core Text frame for each note.
    nonisolated private static func lineCount(_ text: String, width: CGFloat, font: NSFont, limit: Int) -> CGFloat {
        if OverviewMetrics.definitelyFitsSingleLine(text, maxWidth: width, font: font) { return 1 }
        let typesetter = CTTypesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let length = text.utf16.count
        var offset = 0
        for line in 1..<limit {
            let count = CTTypesetterSuggestLineBreak(typesetter, offset, floor(width))
            guard count > 0 else { break }
            offset += count
            if offset >= length { return CGFloat(line) }
        }
        return CGFloat(limit)
    }

    nonisolated static func preferredHeight(
        title: String,
        snippet: String,
        hasImage: Bool,
        columnWidth: CGFloat
    ) -> CGFloat {
        let textW = max(120, columnWidth - cardHorizontalPadding * 2)
        let titleFont = cardTitleFont
        let bodyFont = cardBodyFont

        let titleLineH: CGFloat = 19.5
        let titleLines = lineCount(title, width: textW, font: titleFont, limit: 2)
        let titleH = titleLines * titleLineH

        let trimmed = MarkdownEditorDocument.nonRedundantPreview(title: title, snippet: snippet)
        let bodyLineH: CGFloat = 17
        let bodyH: CGFloat
        if trimmed.isEmpty {
            bodyH = 0
        } else {
            let bodyLines = lineCount(trimmed, width: textW, font: bodyFont, limit: hasImage ? 3 : 4)
            bodyH = 5 + bodyLines * bodyLineH + max(0, bodyLines - 1) * bodyLineSpacing
        }

        let headerPart = cardVerticalPadding + headerRowHeight + headerToBodyGap
        let imagePart: CGFloat = hasImage ? (bodyToImageGap + imagePreviewHeight) : 0
        let total = headerPart + titleH + bodyH + imagePart + cardVerticalPadding
        return ceil(max(hasImage ? 232 : 70, total))
    }
}

@MainActor
private final class HoverForwardingCardView: NSView {
    // Static labels and stacks share the card's first click. Keep the quick-open button independent.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSButton ? hit : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var onHoverChanged: ((Bool) -> Void)?
    var onWidthChanged: ((CGFloat) -> Void)?
    private var tracking: NSTrackingArea?
    private var lastWidth: CGFloat = 0

    override func layout() {
        super.layout()
        if abs(bounds.width - lastWidth) > 0.5 {
            lastWidth = bounds.width
            onWidthChanged?(bounds.width)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { onHoverChanged?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChanged?(false) }
}

// MARK: - Section Header

@MainActor
final class LibraryGallerySectionHeaderView: NSView {
    static let identifier = NSUserInterfaceItemIdentifier("LibraryGallerySectionHeader")
    let titleLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = OverviewMetrics.tertiaryText
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        titleLabel.textColor = OverviewMetrics.tertiaryText
    }
}

// MARK: - MudsUI Segmented View Mode Switcher (瀑布流 | 列表)

@MainActor
private final class NonDimmingSegmentButton: NSButton {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
    override func highlight(_ flag: Bool) {}
}

@MainActor
final class LibraryViewModeSwitcher: NSView {
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 64, height: 28) }

    var onSelect: ((LibraryNoteViewMode) -> Void)?
    var selection: LibraryNoteViewMode = .gallery {
        didSet {
            guard oldValue != selection else { return }
            updateSegmentVisuals()
            needsLayout = true
        }
    }

    let waterfallButton: NSButton = NonDimmingSegmentButton()
    let listButton: NSButton = NonDimmingSegmentButton()

    private let trackLayer = CALayer()
    private let thumbLayer = CALayer()
    private var hoverArea: NSTrackingArea?
    private var hoveredMode: LibraryNoteViewMode?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false

        trackLayer.cornerRadius = 8
        trackLayer.cornerCurve = .continuous
        layer?.addSublayer(trackLayer)

        thumbLayer.cornerRadius = 6
        thumbLayer.cornerCurve = .continuous
        thumbLayer.borderWidth = 0
        thumbLayer.shadowRadius = 3
        thumbLayer.shadowOffset = CGSize(width: 0, height: -1)
        layer?.addSublayer(thumbLayer)

        waterfallButton.identifier = NSUserInterfaceItemIdentifier("LibraryViewModeWaterfallButton")
        listButton.identifier = NSUserInterfaceItemIdentifier("LibraryViewModeListButton")
        configure(waterfallButton, symbol: "rectangle.grid.1x2", label: "卡片流视图", action: #selector(selectWaterfall))
        configure(listButton, symbol: "list.bullet", label: "列表视图", action: #selector(selectList))
        addSubview(waterfallButton)
        addSubview(listButton)
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func configure(_ button: NSButton, symbol: String, label: String, action: Selector) {
        button.title = ""
        button.isBordered = false
        button.bezelStyle = .shadowlessSquare
        button.setButtonType(.momentaryChange)
        (button.cell as? NSButtonCell)?.highlightsBy = []
        button.imagePosition = .imageOnly
        button.focusRingType = .none
        button.image = OverviewMetrics.symbol(symbol, pointSize: 13.5, weight: .medium)
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.target = self
        button.action = action
    }

    @objc private func selectWaterfall() {
        selection = .gallery
        onSelect?(.gallery)
    }

    @objc private func selectList() {
        selection = .list
        onSelect?(.list)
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
        let next: LibraryNoteViewMode? = bounds.contains(p) ? (p.x < bounds.midX ? .gallery : .list) : nil
        if hoveredMode != next {
            hoveredMode = next
            updateSegmentVisuals()
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredMode != nil {
            hoveredMode = nil
            updateSegmentVisuals()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    func updateColors() {
        let isDark = OverviewMetrics.isDarkAppearance(effectiveAppearance)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            trackLayer.backgroundColor = OverviewMetrics.hoverFill.cgColor
            thumbLayer.backgroundColor = OverviewMetrics.raisedSurface.cgColor
            thumbLayer.shadowColor = NSColor.black.cgColor
            thumbLayer.shadowOpacity = isDark ? 0.32 : 0.08
        }
        updateSegmentVisuals()
    }

    private func updateSegmentVisuals() {
        let pairs: [(NSButton, LibraryNoteViewMode)] = [
            (waterfallButton, .gallery),
            (listButton, .list)
        ]
        for (button, mode) in pairs {
            let active = selection == mode
            let hovered = hoveredMode == mode
            button.contentTintColor = active
                ? OverviewMetrics.primaryText
                : (hovered ? OverviewMetrics.controlActiveText : OverviewMetrics.tertiaryText)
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
        thumbLayer.frame = CGRect(
            x: selection == .gallery ? inset : (bounds.width - inset - segW),
            y: inset,
            width: segW,
            height: segH
        )
        CATransaction.commit()
        waterfallButton.frame = NSRect(x: inset, y: inset, width: segW, height: segH)
        listButton.frame = NSRect(x: bounds.width - inset - segW, y: inset, width: segW, height: segH)
    }
}

// MARK: - Smart Category Chip Bar

@MainActor
final class LibrarySmartCategoryChip: NSButton {
    let category: LibrarySmartCategory
    var isSelectedChip: Bool = false {
        didSet {
            guard oldValue != isSelectedChip else { return }
            updateVisuals()
        }
    }
    var onSelect: (() -> Void)?

    private var hoverArea: NSTrackingArea?
    private var isHovered = false

    init(category: LibrarySmartCategory, selected: Bool, action: @escaping () -> Void) {
        self.category = category
        self.isSelectedChip = selected
        self.onSelect = action
        super.init(frame: .zero)
        wantsLayer = true
        isBordered = false
        bezelStyle = .shadowlessSquare
        setButtonType(.momentaryChange)
        (cell as? NSButtonCell)?.highlightsBy = []
        focusRingType = .none
        layer?.cornerRadius = 13
        layer?.cornerCurve = .continuous
        target = self
        self.action = #selector(pressed)
        setAccessibilityLabel("\(category.title) \(category.count)")
        updateVisuals()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func pressed() { onSelect?() }

    override func highlight(_ flag: Bool) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
        let inside = LibraryPointerTracking.containsPointer(in: self)
        if isHovered != inside {
            isHovered = inside
            updateVisuals()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        let inside = LibraryPointerTracking.contains(self, event: event)
        if isHovered != inside {
            isHovered = inside
            updateVisuals()
        }
    }

    override func mouseExited(with event: NSEvent) {
        if isHovered {
            isHovered = false
            updateVisuals()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateVisuals()
    }

    func updateVisuals() {
        let titleFont = NSFont.systemFont(ofSize: 12, weight: isSelectedChip ? .medium : .regular)
        let countFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)

        let textColor: NSColor
        let countColor: NSColor
        let bgColor: NSColor

        if isSelectedChip {
            textColor = OverviewMetrics.rootText
            countColor = OverviewMetrics.rootText.withAlphaComponent(0.68)
            bgColor = OverviewMetrics.rootFill
        } else if isHovered {
            textColor = OverviewMetrics.primaryText
            countColor = OverviewMetrics.tertiaryText
            bgColor = OverviewMetrics.selectionFill
        } else {
            textColor = OverviewMetrics.controlActiveText
            countColor = OverviewMetrics.tertiaryText
            bgColor = OverviewMetrics.surface2
        }

        let attr = NSMutableAttributedString()
        attr.append(NSAttributedString(string: category.title, attributes: [
            .font: titleFont,
            .foregroundColor: textColor
        ]))
        attr.append(NSAttributedString(string: " \(category.count)", attributes: [
            .font: countFont,
            .foregroundColor: countColor
        ]))
        attributedTitle = attr

        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = bgColor.cgColor
        }
        setAccessibilityValue(isSelectedChip ? "已选中" : "")
    }

    var preferredWidth: CGFloat {
        let textW = ceil(attributedTitle.size().width)
        return textW + 22
    }
}

// MARK: - MudsUI Ink Slab Primary CTA

@MainActor
final class WaterfallPrimaryButton: NSButton {
    var invoke: (() -> Void)?
    private let labelTitle: String
    private var hoverArea: NSTrackingArea?
    private(set) var isPointerHovered = false

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
    override var intrinsicContentSize: NSSize { NSSize(width: 76, height: 28) }

    init(title: String = "新建", symbol: String = "plus", action: @escaping () -> Void = {}) {
        self.labelTitle = title
        self.invoke = action
        super.init(frame: NSRect(x: 0, y: 0, width: 76, height: 28))
        self.title = title
        wantsLayer = true
        isBordered = false
        bezelStyle = .shadowlessSquare
        setButtonType(.momentaryChange)
        (cell as? NSButtonCell)?.highlightsBy = []
        focusRingType = .none
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        imagePosition = .imageLeading
        imageHugsTitle = true
        image = OverviewMetrics.symbol(symbol, pointSize: 12.5, weight: .semibold)
        toolTip = "新建笔记 (⌘N)"
        setAccessibilityLabel("新建笔记")
        target = self
        self.action = #selector(pressed)
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func pressed() { invoke?() }

    override func highlight(_ flag: Bool) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
        setPointerHovered(LibraryPointerTracking.containsPointer(in: self))
    }

    override func mouseEntered(with event: NSEvent) {
        setPointerHovered(LibraryPointerTracking.contains(self, event: event))
    }

    override func mouseExited(with event: NSEvent) {
        setPointerHovered(false)
    }

    func setPointerHovered(_ hovered: Bool) {
        guard isPointerHovered != hovered else { return }
        isPointerHovered = hovered
        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let base = OverviewMetrics.rootFill.usingColorSpace(.sRGB) ?? OverviewMetrics.rootFill
            let tint = OverviewMetrics.rootText.usingColorSpace(.sRGB) ?? OverviewMetrics.rootText
            let fill = isPointerHovered
                ? (base.blended(withFraction: 0.08, of: tint) ?? base)
                : base
            layer?.backgroundColor = fill.cgColor
        }
        contentTintColor = OverviewMetrics.rootText
        attributedTitle = NSAttributedString(
            string: " " + labelTitle,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
                .foregroundColor: OverviewMetrics.rootText
            ]
        )
    }
}

// MARK: - AI-Native Waterfall Container Header + Smart Category Bar + Masonry Grid

@MainActor
final class LibraryWaterfallContainerView: NSView, NSTextFieldDelegate {
    override var isFlipped: Bool { true }

    let headerView = NSView()
    let titleLabel = NSTextField(labelWithString: "笔记")
    let countLabel = NSTextField(labelWithString: "")
    let searchContainer = NSView()
    let searchIconView = NSImageView()
    let inlineSearchField = NSTextField()
    let clearSearchButton = OverviewMicroIconButton(symbol: "xmark.circle.fill", pointSize: 12.5, weight: .medium, label: "清除搜索")
    let newNoteButton = WaterfallPrimaryButton()

    let categoryScrollView = NSScrollView()
    let categoryContentView = NSView()
    let galleryScrollView: NSScrollView
    let emptyLabel: NSTextField

    var onSearchTextChanged: ((String) -> Void)?
    var onSearchKeyCommand: ((LibraryNoteKeyCommand) -> Bool)?
    var onSelectCategory: ((LibrarySmartCategoryID) -> Void)?
    var onCreateNewNote: (() -> Void)?

    var visibleCategoryChips: [LibrarySmartCategoryChip] { categoryChips }

    private var categoryChips: [LibrarySmartCategoryChip] = []
    private var currentCategories: [LibrarySmartCategory] = []
    private var selectedCategoryID: LibrarySmartCategoryID = .all
    private var isSearchFocused = false
    nonisolated(unsafe) private var searchOutsideClickMonitor: Any?
    nonisolated(unsafe) private var searchWindowObservers: [NSObjectProtocol] = []

    deinit {
        if let searchOutsideClickMonitor { NSEvent.removeMonitor(searchOutsideClickMonitor) }
        for observer in searchWindowObservers { NotificationCenter.default.removeObserver(observer) }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window {
            removeSearchWindowObservers()
            removeSearchOutsideClickMonitor()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installSearchWindowObservers()
        updateColors()
    }

    init(galleryScrollView: NSScrollView, emptyLabel: NSTextField) {
        self.galleryScrollView = galleryScrollView
        self.emptyLabel = emptyLabel
        super.init(frame: .zero)
        wantsLayer = true
        identifier = NSUserInterfaceItemIdentifier("LibraryWaterfallContainer")

        titleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        titleLabel.textColor = OverviewMetrics.primaryText
        titleLabel.lineBreakMode = .byTruncatingTail

        countLabel.font = OverviewMetrics.outlineMetaFont
        countLabel.textColor = OverviewMetrics.tertiaryText
        countLabel.lineBreakMode = .byTruncatingTail

        searchContainer.wantsLayer = true
        searchContainer.layer?.cornerRadius = 8
        searchContainer.layer?.cornerCurve = .continuous

        searchIconView.image = OverviewMetrics.symbol("magnifyingglass", pointSize: 13, weight: .medium)
        searchIconView.imageScaling = .scaleProportionallyDown

        inlineSearchField.isBordered = false
        inlineSearchField.drawsBackground = false
        inlineSearchField.focusRingType = .none
        inlineSearchField.font = .systemFont(ofSize: 13, weight: .regular)
        inlineSearchField.placeholderString = "搜索笔记…"
        inlineSearchField.delegate = self

        clearSearchButton.isHidden = true
        clearSearchButton.invoke = { [weak self] in
            guard let self else { return }
            self.inlineSearchField.stringValue = ""
            self.clearSearchButton.isHidden = true
            self.onSearchTextChanged?("")
        }
        [searchIconView, inlineSearchField, clearSearchButton].forEach(searchContainer.addSubview)

        newNoteButton.invoke = { [weak self] in
            self?.onCreateNewNote?()
        }

        [titleLabel, countLabel, searchContainer, newNoteButton].forEach(headerView.addSubview)

        categoryScrollView.drawsBackground = false
        categoryScrollView.hasHorizontalScroller = false
        categoryScrollView.hasVerticalScroller = false
        categoryScrollView.documentView = categoryContentView
        categoryScrollView.isHidden = true

        galleryScrollView.translatesAutoresizingMaskIntoConstraints = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = true

        [headerView, categoryScrollView, galleryScrollView, emptyLabel].forEach(addSubview)
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateHeader(title: String, count: Int, searchQuery: String) {
        var changed = false
        if titleLabel.stringValue != title {
            titleLabel.stringValue = title
            changed = true
        }
        let countText = count > 0 ? "\(count) 篇" : ""
        if countLabel.stringValue != countText {
            countLabel.stringValue = countText
            changed = true
        }
        if inlineSearchField.stringValue != searchQuery {
            inlineSearchField.stringValue = searchQuery
            changed = true
        }
        let shouldHideClear = searchQuery.isEmpty
        if clearSearchButton.isHidden != shouldHideClear {
            clearSearchButton.isHidden = shouldHideClear
            changed = true
        }
        if changed { needsLayout = true }
    }

    func updateCategories(_ categories: [LibrarySmartCategory], selected: LibrarySmartCategoryID) {
        let showBar = categories.count > 1
        let structureChanged = categories != currentCategories
        selectedCategoryID = selected
        if !showBar {
            if !categoryChips.isEmpty {
                categoryChips.forEach { $0.removeFromSuperview() }
                categoryChips.removeAll(keepingCapacity: true)
            }
            currentCategories = categories
            if !categoryScrollView.isHidden {
                categoryScrollView.isHidden = true
                needsLayout = true
            }
            return
        }
        if !structureChanged {
            if categoryScrollView.isHidden {
                categoryScrollView.isHidden = false
                needsLayout = true
            }
            for chip in categoryChips {
                chip.isSelectedChip = (chip.category.id == selected)
            }
            return
        }
        currentCategories = categories
        categoryChips.forEach { $0.removeFromSuperview() }
        categoryChips.removeAll(keepingCapacity: true)

        categoryScrollView.isHidden = false
        for cat in categories {
            let chip = LibrarySmartCategoryChip(category: cat, selected: cat.id == selected) { [weak self] in
                self?.onSelectCategory?(cat.id)
            }
            categoryContentView.addSubview(chip)
            categoryChips.append(chip)
        }
        needsLayout = true
    }

    func focusInlineSearch() {
        window?.makeFirstResponder(inlineSearchField)
        inlineSearchField.selectText(nil)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    func updateColors() {
        titleLabel.textColor = OverviewMetrics.primaryText
        countLabel.textColor = OverviewMetrics.tertiaryText
        searchIconView.contentTintColor = OverviewMetrics.tertiaryText
        inlineSearchField.textColor = OverviewMetrics.primaryText
        newNoteButton.updateColors()
        for chip in categoryChips { chip.updateVisuals() }

        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = OverviewMetrics.background.cgColor
            searchContainer.layer?.backgroundColor = OverviewMetrics.surface2.cgColor
            let focusBorder = OverviewMetrics.primaryText.withAlphaComponent(0.38)
            let showFocusBorder = isSearchFocused && (window?.isKeyWindow ?? false)
            searchContainer.layer?.borderWidth = showFocusBorder ? 1 : 0
            searchContainer.layer?.borderColor = focusBorder.cgColor
        }
    }

    override func layout() {
        super.layout()
        let width = max(1, bounds.width)
        let headerH: CGFloat = 52
        headerView.frame = NSRect(x: 0, y: 0, width: width, height: headerH)

        let column = LibraryWaterfallLayout.cardColumnFrame(in: width, horizontalInset: 22)
        let colLeading = column.x
        let colTrailing = column.x + column.width
        let newBtnW: CGFloat = 76
        let newBtnH: CGFloat = 28
        let searchW: CGFloat = min(220, max(140, column.width * 0.34))
        let searchH: CGFloat = 28

        var rx = colTrailing
        rx -= newBtnW
        newNoteButton.frame = NSRect(x: rx, y: (headerH - newBtnH) / 2, width: newBtnW, height: newBtnH)

        rx -= (10 + searchW)
        searchContainer.frame = NSRect(x: rx, y: (headerH - searchH) / 2, width: searchW, height: searchH)
        searchIconView.frame = NSRect(x: 9, y: (searchH - 14) / 2, width: 14, height: 14)
        clearSearchButton.frame = NSRect(x: searchW - 24, y: (searchH - 20) / 2, width: 20, height: 20)
        let fieldRight = clearSearchButton.isHidden ? (searchW - 8) : (clearSearchButton.frame.minX - 2)
        inlineSearchField.frame = NSRect(x: 28, y: (searchH - 18) / 2, width: max(40, fieldRight - 28), height: 18)

        let countTextWidth = countLabel.stringValue.isEmpty
            ? 0
            : ceil((countLabel.stringValue as NSString).size(withAttributes: [.font: countLabel.font!]).width) + 4
        let titleSize = ceil((titleLabel.stringValue as NSString).size(withAttributes: [.font: titleLabel.font!]).width)
        let reservedForCount: CGFloat = countTextWidth > 0 ? (countTextWidth + 16) : 12
        let maxTitleW = max(60, rx - colLeading - reservedForCount)
        let actualTitleW = min(titleSize + 4, maxTitleW)
        titleLabel.frame = NSRect(x: colLeading, y: (headerH - 22) / 2, width: actualTitleW, height: 22)
        countLabel.frame = NSRect(x: titleLabel.frame.maxX + 8, y: (headerH - 15) / 2 + 1, width: max(40, countTextWidth), height: 15)

        var contentTop = headerH
        if !categoryScrollView.isHidden {
            let barH: CGFloat = 34
            categoryScrollView.frame = NSRect(x: 0, y: contentTop, width: width, height: barH)
            var chipX = colLeading
            let chipH: CGFloat = 26
            for chip in categoryChips {
                let w = chip.preferredWidth
                chip.frame = NSRect(x: chipX, y: (barH - chipH) / 2, width: w, height: chipH)
                chipX += w + 8
            }
            categoryContentView.frame = NSRect(x: 0, y: 0, width: max(width, chipX + colLeading - 8), height: barH)
            contentTop += barH + 2
        }

        let gridRect = NSRect(x: 0, y: contentTop, width: width, height: max(1, bounds.height - contentTop))
        let widthChanged = abs(galleryScrollView.frame.width - gridRect.width) > 1
        galleryScrollView.frame = gridRect
        if widthChanged, let collection = galleryScrollView.documentView as? NSCollectionView {
            collection.collectionViewLayout?.invalidateLayout()
        }
        emptyLabel.frame = NSRect(x: colLeading, y: contentTop + max(40, gridRect.height * 0.36), width: max(100, column.width), height: 42)
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        isSearchFocused = true
        installSearchOutsideClickMonitor()
        updateColors()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        isSearchFocused = false
        removeSearchOutsideClickMonitor()
        updateColors()
    }

    private func installSearchWindowObservers() {
        removeSearchWindowObservers()
        guard let window else { return }
        let nc = NotificationCenter.default
        let became = nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateColors() }
        }
        let resigned = nc.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.clearInlineSearchFocusPreservingIME() }
        }
        let appResigned = nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.clearInlineSearchFocusPreservingIME() }
        }
        searchWindowObservers = [became, resigned, appResigned]
    }

    private func removeSearchWindowObservers() {
        for observer in searchWindowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        searchWindowObservers.removeAll()
    }

    private func installSearchOutsideClickMonitor() {
        guard searchOutsideClickMonitor == nil else { return }
        searchOutsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleInlineSearchMouseDown(event)
            }
            return event
        }
    }

    private func removeSearchOutsideClickMonitor() {
        if let searchOutsideClickMonitor {
            NSEvent.removeMonitor(searchOutsideClickMonitor)
            self.searchOutsideClickMonitor = nil
        }
    }

    private func handleInlineSearchMouseDown(_ event: NSEvent) {
        guard let window, event.window === window,
              let editor = inlineSearchField.currentEditor() as? NSTextView else {
            return
        }
        let rootView = window.contentView?.superview ?? window.contentView
        if let hitView = rootView?.hitTest(event.locationInWindow) {
            if hitView === searchContainer || hitView.isDescendant(of: searchContainer) || hitView === editor || hitView.isDescendant(of: editor) {
                return
            }
        }
        guard !editor.hasMarkedText() else { return }
        window.makeFirstResponder(nil)
    }

    private func clearInlineSearchFocusPreservingIME() {
        if let editor = inlineSearchField.currentEditor() as? NSTextView, editor.hasMarkedText() {
            updateColors()
            return
        }
        if let window, let editor = inlineSearchField.currentEditor(),
           window.firstResponder === editor || window.firstResponder === inlineSearchField {
            window.makeFirstResponder(nil)
        }
        isSearchFocused = false
        removeSearchOutsideClickMonitor()
        updateColors()
    }

    func controlTextDidChange(_ obj: Notification) {
        let text = inlineSearchField.stringValue
        clearSearchButton.isHidden = text.isEmpty
        needsLayout = true
        onSearchTextChanged?(text)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            if !inlineSearchField.stringValue.isEmpty {
                inlineSearchField.stringValue = ""
                clearSearchButton.isHidden = true
                onSearchTextChanged?("")
            }
            window?.makeFirstResponder(galleryScrollView.documentView)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            return onSearchKeyCommand?(.open) ?? false
        }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            return onSearchKeyCommand?(.moveDown) ?? false
        }
        return false
    }
}
