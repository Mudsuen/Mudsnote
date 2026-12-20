import AppKit

@MainActor
private final class NonDimmingTabButton: NSButton {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
    override func highlight(_ flag: Bool) {}
}

@MainActor
final class LibraryDocumentTabView: NSView {
    static let minimumWidth: CGFloat = 88
    static let maximumWidth: CGFloat = 168
    static let height: CGFloat = 26

    let tabID: UUID
    private let isSelected: Bool
    private var isHovered = false
    private var hoverArea: NSTrackingArea?
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?

    init(tab: LibraryDocumentTab, selected: Bool) {
        tabID = tab.id
        isSelected = selected
        super.init(frame: .zero)
        identifier = NSUserInterfaceItemIdentifier("LibraryDocumentTab-\(tab.id)")
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        updateBackgroundColor()

        let titleButton = NonDimmingTabButton(title: (tab.isDirty ? "• " : "") + tab.title, target: self, action: #selector(selectPressed))
        titleButton.identifier = NSUserInterfaceItemIdentifier("LibraryDocumentTabTitle")
        titleButton.isBordered = false
        titleButton.bezelStyle = .shadowlessSquare
        titleButton.setButtonType(.momentaryChange)
        (titleButton.cell as? NSButtonCell)?.highlightsBy = []
        titleButton.alignment = .left
        titleButton.lineBreakMode = .byTruncatingTail
        titleButton.font = .systemFont(ofSize: 12, weight: selected ? .medium : .regular)
        titleButton.contentTintColor = selected ? OverviewMetrics.primaryText : OverviewMetrics.secondaryText
        titleButton.toolTip = tab.url?.path ?? "新标签页"
        titleButton.setAccessibilityLabel(tab.title)
        titleButton.setAccessibilityValue(selected ? "已选中" : "未选中")

        let closeButton: NSButton
        if let closeImage = NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭标签页") {
            closeButton = NonDimmingTabButton(image: closeImage, target: self, action: #selector(closePressed))
        } else {
            closeButton = NonDimmingTabButton(title: "×", target: self, action: #selector(closePressed))
        }
        closeButton.identifier = NSUserInterfaceItemIdentifier("LibraryDocumentTabClose")
        closeButton.isBordered = false
        closeButton.bezelStyle = .shadowlessSquare
        closeButton.setButtonType(.momentaryChange)
        (closeButton.cell as? NSButtonCell)?.highlightsBy = []
        closeButton.image = closeButton.image?.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: 9, weight: .medium)
        )
        closeButton.contentTintColor = selected ? OverviewMetrics.controlActiveText : OverviewMetrics.tertiaryText
        closeButton.toolTip = "关闭 \(tab.title)"
        closeButton.setAccessibilityLabel("关闭标签页 \(tab.title)")

        addSubview(titleButton)
        addSubview(closeButton)
        titleButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.preferredWidth(title: tab.title, isDirty: tab.isDirty)),
            heightAnchor.constraint(equalToConstant: Self.height),
            titleButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            titleButton.topAnchor.constraint(equalTo: topAnchor),
            titleButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            titleButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -3),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 24),
            closeButton.heightAnchor.constraint(equalToConstant: 24)
        ])
    }

    static func preferredWidth(title: String, isDirty: Bool) -> CGFloat {
        let displayedTitle = (isDirty ? "• " : "") + title
        let titleWidth = ceil((displayedTitle as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium)
        ]).width)
        return min(maximumWidth, max(minimumWidth, titleWidth + 50))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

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
    }

    override func mouseEntered(with event: NSEvent) {
        guard !isHovered else { return }
        isHovered = true
        updateBackgroundColor()
    }

    override func mouseExited(with event: NSEvent) {
        guard isHovered else { return }
        isHovered = false
        updateBackgroundColor()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBackgroundColor()
    }

    private func updateBackgroundColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isSelected {
                layer?.backgroundColor = OverviewMetrics.selectionFill.cgColor
            } else if isHovered {
                layer?.backgroundColor = OverviewMetrics.hoverFill.cgColor
            } else {
                layer?.backgroundColor = NSColor.clear.cgColor
            }
        }
    }

    @objc private func selectPressed() { onSelect?() }
    @objc private func closePressed() { onClose?() }
}
