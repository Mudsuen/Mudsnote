import AppKit
import MudsnoteCore

struct LibraryGallerySection {
    let title: String?
    var notes: [NoteSearchResult]
}

enum LibraryGalleryProjection {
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

// MARK: - High-Performance Multi-Column Masonry Waterfall Layout (O(N) prepare, O(visible) query)

@MainActor
protocol LibraryWaterfallLayoutDelegate: AnyObject {
    func waterfallLayout(_ layout: LibraryWaterfallLayout, heightForItemAt indexPath: IndexPath, columnWidth: CGFloat) -> CGFloat
    func waterfallLayout(_ layout: LibraryWaterfallLayout, headerHeightForSection section: Int) -> CGFloat
}

@MainActor
final class LibraryWaterfallLayout: NSCollectionViewLayout {
    weak var delegate: LibraryWaterfallLayoutDelegate?

    var horizontalInset: CGFloat = 22
    var verticalInset: CGFloat = 14
    var columnSpacing: CGFloat = 14
    var itemSpacing: CGFloat = 14
    var sectionSpacing: CGFloat = 16

    private var itemAttributes: [[NSCollectionViewLayoutAttributes]] = []
    private var headerAttributes: [Int: NSCollectionViewLayoutAttributes] = [:]
    private var stripBuckets: [[NSCollectionViewLayoutAttributes]] = []
    private let stripHeight: CGFloat = 256
    private var contentSize: CGSize = .zero
    private var lastPreparedWidth: CGFloat = 0

    static func columnCount(for availableWidth: CGFloat) -> Int {
        switch availableWidth {
        case ..<500: return 2
        case 500..<760: return 3
        case 760..<1060: return 4
        default: return 5
        }
    }

    override func prepare() {
        super.prepare()
        guard let collectionView else { return }
        let viewportWidth = collectionView.enclosingScrollView?.contentView.bounds.width ?? 0
        let width = max(240, viewportWidth > 1 ? viewportWidth : collectionView.bounds.width)
        lastPreparedWidth = width

        itemAttributes.removeAll(keepingCapacity: true)
        headerAttributes.removeAll(keepingCapacity: true)
        stripBuckets.removeAll(keepingCapacity: true)

        let sectionCount = collectionView.numberOfSections
        guard sectionCount > 0 else {
            contentSize = CGSize(width: width, height: 0)
            return
        }

        let innerWidth = max(180, width - horizontalInset * 2)
        let columns = Self.columnCount(for: innerWidth)
        let colWidth = floor((innerWidth - CGFloat(columns - 1) * columnSpacing) / CGFloat(columns))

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
                attr.frame = CGRect(x: horizontalInset, y: cursorY, width: innerWidth, height: headerH)
                headerAttributes[section] = attr
                allAttrs.append(attr)
                cursorY += headerH + 6
            }

            let itemCount = collectionView.numberOfItems(inSection: section)
            var sectionAttrs: [NSCollectionViewLayoutAttributes] = []
            sectionAttrs.reserveCapacity(itemCount)

            var columnHeights = Array(repeating: cursorY, count: columns)
            for item in 0..<itemCount {
                // Place card into the shortest column for rhythmic balanced waterfall density.
                var targetCol = 0
                var minH = columnHeights[0]
                for c in 1..<columns where columnHeights[c] < minH {
                    minH = columnHeights[c]
                    targetCol = c
                }

                let indexPath = IndexPath(item: item, section: section)
                let cardH = ceil(delegate?.waterfallLayout(self, heightForItemAt: indexPath, columnWidth: colWidth) ?? 140)
                let x = horizontalInset + CGFloat(targetCol) * (colWidth + columnSpacing)
                let y = columnHeights[targetCol]

                let attr = NSCollectionViewLayoutAttributes(forItemWith: indexPath)
                attr.frame = CGRect(x: x, y: y, width: colWidth, height: cardH)
                sectionAttrs.append(attr)
                allAttrs.append(attr)
                columnHeights[targetCol] = y + cardH + itemSpacing
            }

            itemAttributes.append(sectionAttrs)
            let sectionBottom = columnHeights.max() ?? cursorY
            cursorY = sectionBottom + (section < sectionCount - 1 ? sectionSpacing : 0)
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

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty else {
            super.keyDown(with: event)
            return
        }

        let command: LibraryNoteKeyCommand?
        switch event.keyCode {
        case 36, 76:
            command = .open
        case 51, 117:
            command = .delete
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

// MARK: - MudsUI APCA Paper Masonry Card Item

@MainActor
final class LibraryGalleryItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("LibraryGalleryItem")
    private static let cardTitleFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
    private static let cardBodyFont = NSFont.systemFont(ofSize: 12.5, weight: .regular)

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
    private var bodyTopToImageConstraint: NSLayoutConstraint?
    private var bodyTopToSurfaceConstraint: NSLayoutConstraint?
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
            let textW = max(80, width - 28)
            self.titleLabel.preferredMaxLayoutWidth = textW
            self.previewTextLabel.preferredMaxLayoutWidth = textW
        }

        previewSurface.wantsLayer = true
        previewSurface.layer?.cornerRadius = 14
        previewSurface.layer?.cornerCurve = .continuous
        previewSurface.layer?.masksToBounds = true
        previewSurface.layer?.borderWidth = 1
        previewSurface.onAppearanceChanged = { [weak self] in
            self?.updateCardAppearance()
        }

        previewImageView.imageScaling = .scaleAxesIndependently
        previewImageView.imageAlignment = .alignCenter
        previewImageView.wantsLayer = true
        previewImageView.layer?.contentsGravity = .resizeAspectFill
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
        previewTextLabel.maximumNumberOfLines = 5
        previewTextLabel.setContentCompressionResistancePriority(.defaultHigh, for: .vertical)

        metadataLabel.font = .systemFont(ofSize: 11, weight: .medium)
        metadataLabel.textColor = OverviewMetrics.tertiaryText
        metadataLabel.maximumNumberOfLines = 1
        metadataLabel.lineBreakMode = .byTruncatingTail

        dateLabel.font = OverviewMetrics.outlineMetaFont
        dateLabel.textColor = OverviewMetrics.tertiaryText
        dateLabel.alignment = .right
        dateLabel.maximumNumberOfLines = 1
        dateLabel.setContentHuggingPriority(.required, for: .horizontal)
        dateLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        pinBadgeView.image = OverviewMetrics.symbol("pin.fill", pointSize: 9.5, weight: .medium)
        pinBadgeView.contentTintColor = OverviewMetrics.controlActiveText
        pinBadgeView.isHidden = true
        pinBadgeView.translatesAutoresizingMaskIntoConstraints = false

        openHoverButton.cornerRadius = 6
        openHoverButton.wantsLayer = true
        openHoverButton.isHidden = true
        openHoverButton.invoke = { [weak self] in self?.onQuickOpen?() }
        openHoverButton.translatesAutoresizingMaskIntoConstraints = false

        let bodyStack = NSStackView(views: [titleLabel, previewTextLabel])
        bodyStack.orientation = .vertical
        bodyStack.alignment = .leading
        bodyStack.spacing = 6
        bodyStack.translatesAutoresizingMaskIntoConstraints = false

        let footerRow = NSStackView(views: [metadataLabel, NSView(), dateLabel])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = 6
        footerRow.translatesAutoresizingMaskIntoConstraints = false

        previewSurface.translatesAutoresizingMaskIntoConstraints = false
        previewImageView.translatesAutoresizingMaskIntoConstraints = false

        previewSurface.addSubview(previewImageView)
        previewSurface.addSubview(imageDivider)
        previewSurface.addSubview(bodyStack)
        previewSurface.addSubview(footerRow)
        previewSurface.addSubview(pinBadgeView)
        previewSurface.addSubview(openHoverButton)
        root.addSubview(previewSurface)

        let imgH = previewImageView.heightAnchor.constraint(equalToConstant: 0)
        imageHeightConstraint = imgH
        let topToImg = bodyStack.topAnchor.constraint(equalTo: previewImageView.bottomAnchor, constant: 11)
        let topToSurface = bodyStack.topAnchor.constraint(equalTo: previewSurface.topAnchor, constant: 13)
        bodyTopToImageConstraint = topToImg
        bodyTopToSurfaceConstraint = topToSurface
        topToImg.isActive = false
        topToSurface.isActive = true

        NSLayoutConstraint.activate([
            previewSurface.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            previewSurface.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            previewSurface.topAnchor.constraint(equalTo: root.topAnchor),
            previewSurface.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            previewImageView.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor),
            previewImageView.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor),
            previewImageView.topAnchor.constraint(equalTo: previewSurface.topAnchor),
            imgH,

            imageDivider.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor),
            imageDivider.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor),
            imageDivider.topAnchor.constraint(equalTo: previewImageView.bottomAnchor),
            imageDivider.heightAnchor.constraint(equalToConstant: 1),

            bodyStack.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: 14),
            bodyStack.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -14),
            bodyStack.bottomAnchor.constraint(lessThanOrEqualTo: footerRow.topAnchor, constant: -10),
            titleLabel.widthAnchor.constraint(equalTo: bodyStack.widthAnchor),
            previewTextLabel.widthAnchor.constraint(equalTo: bodyStack.widthAnchor),

            footerRow.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: 14),
            footerRow.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -14),
            footerRow.bottomAnchor.constraint(equalTo: previewSurface.bottomAnchor, constant: -11),
            footerRow.heightAnchor.constraint(equalToConstant: 16),

            pinBadgeView.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -11),
            pinBadgeView.topAnchor.constraint(equalTo: previewSurface.topAnchor, constant: 11),
            pinBadgeView.widthAnchor.constraint(equalToConstant: 12),
            pinBadgeView.heightAnchor.constraint(equalToConstant: 12),

            openHoverButton.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -8),
            openHoverButton.topAnchor.constraint(equalTo: previewSurface.topAnchor, constant: 8),
            openHoverButton.widthAnchor.constraint(equalToConstant: 24),
            openHoverButton.heightAnchor.constraint(equalToConstant: 24)
        ])

        view = root
        updateCardAppearance()
    }

    override var isSelected: Bool {
        didSet { updateCardAppearance() }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        isCardHovered = false
        isPinnedNote = false
        openHoverButton.isHidden = true
        pinBadgeView.isHidden = true
        pinBadgeView.alphaValue = 1
        onQuickOpen = nil
        updateCardAppearance()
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
        let trimmedPreview = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        previewTextLabel.stringValue = trimmedPreview
        previewTextLabel.isHidden = trimmedPreview.isEmpty
        dateLabel.stringValue = date
        metadataLabel.stringValue = metadata
        metadataLabel.isHidden = metadata.isEmpty
        isPinnedNote = isPinned
        pinBadgeView.alphaValue = 1
        pinBadgeView.isHidden = !isPinned || isCardHovered
        hasThumbnailImage = hasImageSlot || thumbnail != nil
        updateThumbnail(thumbnail, hasImageSlot: hasImageSlot)
        updateCardAppearance()
        view.setAccessibilityLabel(metadata.isEmpty ? "\(title), \(date)" : "\(title), \(metadata), \(date)")
    }

    func updateThumbnail(_ thumbnail: NSImage?, hasImageSlot: Bool? = nil) {
        let showImage = (hasImageSlot ?? hasThumbnailImage) || thumbnail != nil
        hasThumbnailImage = showImage
        previewImageView.image = thumbnail
        previewImageView.isHidden = !showImage
        imageDivider.isHidden = !showImage
        previewTextLabel.maximumNumberOfLines = showImage ? 3 : 5
        imageHeightConstraint?.constant = showImage ? 124 : 0
        bodyTopToImageConstraint?.isActive = showImage
        bodyTopToSurfaceConstraint?.isActive = !showImage
    }

    private func setCardHovered(_ hovered: Bool) {
        guard isCardHovered != hovered else { return }
        isCardHovered = hovered
        openHoverButton.isHidden = !hovered
        pinBadgeView.isHidden = !isPinnedNote || hovered
        updateCardAppearance()
    }

    private func updateCardAppearance() {
        guard isViewLoaded else { return }
        titleLabel.textColor = OverviewMetrics.primaryText
        previewTextLabel.textColor = OverviewMetrics.secondaryText
        metadataLabel.textColor = OverviewMetrics.tertiaryText
        dateLabel.textColor = OverviewMetrics.tertiaryText
        pinBadgeView.contentTintColor = OverviewMetrics.controlActiveText
        previewSurface.effectiveAppearance.performAsCurrentDrawingAppearance {
            if isSelected {
                previewSurface.layer?.borderWidth = 2
                previewSurface.layer?.borderColor = OverviewMetrics.primaryText.cgColor
            } else {
                previewSurface.layer?.borderWidth = 1
                previewSurface.layer?.borderColor = (isCardHovered ? OverviewMetrics.edgeStrong : OverviewMetrics.edge).cgColor
            }
            previewImageView.layer?.backgroundColor = OverviewMetrics.surface2.cgColor
            imageDivider.layer?.backgroundColor = OverviewMetrics.edge.cgColor
            openHoverButton.layer?.backgroundColor = OverviewMetrics.raisedSurface.cgColor
            openHoverButton.layer?.borderWidth = 1
            openHoverButton.layer?.borderColor = OverviewMetrics.edge.cgColor
            openHoverButton.layer?.cornerRadius = 6
            openHoverButton.layer?.cornerCurve = .continuous
        }
    }

    /// Computes exact variable masonry card height matching the Auto Layout stack above (O(1) fast path).
    static func preferredHeight(
        title: String,
        snippet: String,
        hasImage: Bool,
        columnWidth: CGFloat
    ) -> CGFloat {
        let textW = max(80, columnWidth - 28)
        let titleFont = cardTitleFont
        let bodyFont = cardBodyFont

        let titleLines: CGFloat
        if OverviewMetrics.definitelyFitsSingleLine(title, maxWidth: textW, font: titleFont) {
            titleLines = 1
        } else {
            let measured = OverviewMetrics.measureText(title, maxWidth: textW, font: titleFont, lineHeight: 19)
            titleLines = min(2, max(1, ceil(measured.height / 19)))
        }
        let titleH = titleLines * 19

        let trimmed: String
        if let first = snippet.utf8.first, let last = snippet.utf8.last,
           first > 32, last > 32 {
            trimmed = snippet
        } else {
            trimmed = snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let bodyH: CGFloat
        if trimmed.isEmpty {
            bodyH = 0
        } else {
            let maxLines: CGFloat = hasImage ? 3 : 5
            if OverviewMetrics.definitelyFitsSingleLine(trimmed, maxWidth: textW, font: bodyFont) {
                bodyH = 6 + 18
            } else {
                // Fast length estimate first; exact CoreText only when near cap.
                let approxLines = ceil(CGFloat(trimmed.utf16.count) * 10.5 / textW)
                if approxLines >= maxLines + 2 {
                    bodyH = 6 + maxLines * 18
                } else {
                    let measured = OverviewMetrics.measureText(trimmed, maxWidth: textW, font: bodyFont, lineHeight: 18)
                    let clampedLines = min(maxLines, max(1, ceil(measured.height / 18)))
                    bodyH = 6 + clampedLines * 18
                }
            }
        }

        let imagePart: CGFloat = hasImage ? (124 + 11) : 13
        let footerPart: CGFloat = 10 + 16 + 11
        return ceil(max(hasImage ? 210 : 104, imagePart + titleH + bodyH + footerPart))
    }
}

@MainActor
private final class HoverForwardingCardView: NSView {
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
        trackLayer.borderWidth = 1
        layer?.addSublayer(trackLayer)

        thumbLayer.cornerRadius = 6
        thumbLayer.cornerCurve = .continuous
        thumbLayer.borderWidth = 0
        thumbLayer.shadowRadius = 3
        thumbLayer.shadowOffset = CGSize(width: 0, height: -1)
        layer?.addSublayer(thumbLayer)

        waterfallButton.identifier = NSUserInterfaceItemIdentifier("LibraryViewModeWaterfallButton")
        listButton.identifier = NSUserInterfaceItemIdentifier("LibraryViewModeListButton")
        configure(waterfallButton, symbol: "square.grid.2x2", label: "瀑布流视图", action: #selector(selectWaterfall))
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
            trackLayer.borderColor = OverviewMetrics.edge.cgColor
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
        layer?.borderWidth = 1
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
        let borderColor: NSColor

        if isSelectedChip {
            textColor = OverviewMetrics.rootText
            countColor = OverviewMetrics.rootText.withAlphaComponent(0.68)
            bgColor = OverviewMetrics.rootFill
            borderColor = OverviewMetrics.rootFill
        } else if isHovered {
            textColor = OverviewMetrics.primaryText
            countColor = OverviewMetrics.tertiaryText
            bgColor = OverviewMetrics.selectionFill
            borderColor = OverviewMetrics.edgeStrong
        } else {
            textColor = OverviewMetrics.controlActiveText
            countColor = OverviewMetrics.tertiaryText
            bgColor = OverviewMetrics.surface2
            borderColor = OverviewMetrics.edge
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
            layer?.borderColor = borderColor.cgColor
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
        searchContainer.layer?.borderWidth = 1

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
            searchContainer.layer?.borderColor = (isSearchFocused ? focusBorder : OverviewMetrics.edge).cgColor
        }
    }

    override func layout() {
        super.layout()
        let width = max(1, bounds.width)
        let headerH: CGFloat = 50
        headerView.frame = NSRect(x: 0, y: 0, width: width, height: headerH)

        let padX: CGFloat = 22
        let newBtnW: CGFloat = 76
        let newBtnH: CGFloat = 28
        let searchW: CGFloat = min(240, max(150, width * 0.28))
        let searchH: CGFloat = 28

        var rx = width - padX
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
        let maxTitleW = max(60, rx - padX - reservedForCount)
        let actualTitleW = min(titleSize + 4, maxTitleW)
        titleLabel.frame = NSRect(x: padX, y: (headerH - 22) / 2, width: actualTitleW, height: 22)
        countLabel.frame = NSRect(x: titleLabel.frame.maxX + 8, y: (headerH - 15) / 2 + 1, width: max(40, countTextWidth), height: 15)

        var contentTop = headerH
        if !categoryScrollView.isHidden {
            let barH: CGFloat = 34
            categoryScrollView.frame = NSRect(x: 0, y: contentTop, width: width, height: barH)
            var chipX = padX
            let chipH: CGFloat = 26
            for chip in categoryChips {
                let w = chip.preferredWidth
                chip.frame = NSRect(x: chipX, y: (barH - chipH) / 2, width: w, height: chipH)
                chipX += w + 8
            }
            categoryContentView.frame = NSRect(x: 0, y: 0, width: max(width, chipX + padX - 8), height: barH)
            contentTop += barH + 2
        }

        let gridRect = NSRect(x: 0, y: contentTop, width: width, height: max(1, bounds.height - contentTop))
        let widthChanged = abs(galleryScrollView.frame.width - gridRect.width) > 1
        galleryScrollView.frame = gridRect
        if widthChanged, let collection = galleryScrollView.documentView as? NSCollectionView {
            collection.collectionViewLayout?.invalidateLayout()
        }
        emptyLabel.frame = NSRect(x: 24, y: contentTop + max(40, gridRect.height * 0.36), width: max(100, width - 48), height: 42)
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        isSearchFocused = true
        updateColors()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        isSearchFocused = false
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
