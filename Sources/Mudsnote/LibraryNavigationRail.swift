import AppKit

/// Cached unified SF Symbols keep the navigation rail optically balanced at every scale.
private enum LibraryRailGlyph {
    @MainActor private static var images: [String: NSImage] = [:]
    private static let filledWhenSelected: Set<String> = ["house", "square.grid.2x2", "folder", "clock"]

    @MainActor static func image(_ symbol: String, selected: Bool) -> NSImage? {
        let key = symbol + (selected ? ":selected" : ":idle")
        if let cached = images[key] { return cached }
        let name = (selected && filledWhenSelected.contains(symbol)) ? (symbol + ".fill") : symbol
        let weight: NSFont.Weight = selected ? .semibold : .medium
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15.5, weight: weight))
        image?.isTemplate = true
        if let image { images[key] = image }
        return image
    }
}

@MainActor final class LibraryRailButton: NSButton {
    let symbolName: String
    var invoke: (() -> Void)?
    var selected = false {
        didSet {
            guard selected != oldValue else { return }
            image = LibraryRailGlyph.image(symbolName, selected: selected)
            updateVisualState()
            setAccessibilityValue(selected ? "已选中" : "")
        }
    }
    private var hovered = false { didSet { updateVisualState() } }
    private var hoverArea: NSTrackingArea?
    init(title: String, symbol: String, action: @escaping () -> Void) {
        symbolName = symbol
        super.init(frame: NSRect(x: 0, y: 0, width: 34, height: 34))
        self.title = ""
        invoke = action
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        image = LibraryRailGlyph.image(symbol, selected: false)
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        isBordered = false
        bezelStyle = .shadowlessSquare
        setButtonType(.momentaryChange)
        (cell as? NSButtonCell)?.highlightsBy = []
        focusRingType = .exterior
        toolTip = title
        setAccessibilityLabel(title)
        target = self
        self.action = #selector(pressed)
        updateVisualState()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
    private func updateVisualState() {
        let targetTint = selected
            ? OverviewMetrics.primaryText
            : (hovered ? OverviewMetrics.controlActiveText : OverviewMetrics.tertiaryText)
        if contentTintColor != targetTint {
            contentTintColor = targetTint
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if selected {
                layer?.backgroundColor = OverviewMetrics.selectionFill.cgColor
            } else if hovered {
                layer?.backgroundColor = OverviewMetrics.hoverFill.cgColor
            } else {
                layer?.backgroundColor = NSColor.clear.cgColor
            }
        }
        needsDisplay = true
    }
    func setPointerHovered(_ isHovered: Bool) {
        guard hovered != isHovered else { return }
        hovered = isHovered
    }
    @objc private func pressed() { invoke?() }
    override func highlight(_ flag: Bool) {}
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateVisualState()
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area); hoverArea = area
        hovered = LibraryPointerTracking.containsPointer(in: self)
        updateVisualState()
    }
    override func mouseEntered(with event: NSEvent) { setPointerHovered(LibraryPointerTracking.contains(self, event: event)) }
    override func mouseExited(with event: NSEvent) { setPointerHovered(false) }
}

@MainActor final class LibraryNavigationRail: NSView {
    override var isFlipped: Bool { true }
    var buttons: [(String, LibraryRailButton)] = []
    var settings: LibraryRailButton?
    override func draw(_ dirtyRect: NSRect) {
        LibraryNotesPalette.shellBackground.setFill()
        bounds.fill()
    }
    override func layout() {
        super.layout()
        let inset = max(44, max(safeAreaInsets.top, window.map { $0.frame.height - $0.contentLayoutRect.height } ?? 44))
        let itemSize: CGFloat = 34
        let x = (bounds.width - itemSize) / 2
        for (index, pair) in buttons.enumerated() {
            pair.1.frame = NSRect(x: x, y: inset + 4 + CGFloat(index) * 42, width: itemSize, height: itemSize)
        }
        settings?.frame = NSRect(x: x, y: bounds.height - 46, width: itemSize, height: itemSize)
    }
    func select(_ name: String) {
        for (key, button) in buttons { button.selected = key == name }
    }
}

@MainActor final class LibraryShellView: NSView {
    override var isFlipped: Bool { true }
    let rail: NSView
    let content: NSView
    var contentTop: NSLayoutConstraint?
    init(rail: NSView, content: NSView) {
        self.rail = rail; self.content = content
        super.init(frame: .zero)
        addSubview(rail); addSubview(content)
        rail.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        updateShellBackground()
        content.wantsLayer = true
        content.layer?.cornerRadius = 10
        content.layer?.masksToBounds = true
        content.layer?.borderWidth = 0
        content.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        let top = content.topAnchor.constraint(equalTo: topAnchor, constant: 44)
        contentTop = top
        NSLayoutConstraint.activate([
            rail.leadingAnchor.constraint(equalTo: leadingAnchor),
            rail.topAnchor.constraint(equalTo: topAnchor),
            rail.bottomAnchor.constraint(equalTo: bottomAnchor),
            rail.widthAnchor.constraint(equalToConstant: 50),
            content.leadingAnchor.constraint(equalTo: rail.trailingAnchor),
            top,
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateShellBackground()
    }
    private func updateShellBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = LibraryNotesPalette.shellBackground.cgColor
        }
    }
    override func layout() {
        super.layout()
        let inset = max(44, window.map { $0.frame.height - $0.contentLayoutRect.height } ?? 44)
        if contentTop?.constant != inset { contentTop?.constant = inset }
    }
}
