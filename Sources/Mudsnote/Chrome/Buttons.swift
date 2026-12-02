import AppKit

@MainActor
private final class OffsetImageButtonCell: NSButtonCell {
    var imageOffsetY: CGFloat = 0

    override func imageRect(forBounds rect: NSRect) -> NSRect {
        var imageRect = super.imageRect(forBounds: rect)
        imageRect.origin.y += imageOffsetY
        return imageRect
    }
}

@MainActor
func styleSecondaryButton(_ button: NSButton) {
    button.bezelStyle = .rounded
    button.controlSize = .regular
    button.contentTintColor = panelPrimaryTextColor()
    button.imageHugsTitle = true
    button.bezelColor = NSColor.controlBackgroundColor.withAlphaComponent(0.9)
}

@MainActor
final class HoverToolbarButton: NSButton {
    private var trackingAreaRef: NSTrackingArea?
    private var isPressing = false
    private(set) var isHovered = false
    var onMouseDown: (() -> Void)?
    var performsActionOnMouseDown = false
    var usesSubtlePressFeedback = false
    var imageOffsetY: CGFloat = 0 {
        didSet {
            (cell as? OffsetImageButtonCell)?.imageOffsetY = imageOffsetY
            needsDisplay = true
        }
    }
    var preferredSize: NSSize? {
        didSet { invalidateIntrinsicContentSize() }
    }
    var isActive = false { didSet { updateAppearance() } }
    var isWindowFocused = true { didSet { updateAppearance() } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let buttonCell = OffsetImageButtonCell()
        buttonCell.imagePosition = .imageOnly
        cell = buttonCell
        wantsLayer = true
        isBordered = false
        bezelStyle = .shadowlessSquare
        focusRingType = .none
        contentTintColor = NSColor.white.withAlphaComponent(0.74)
        updateAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        preferredSize ?? super.intrinsicContentSize
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let tracking = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)
        trackingAreaRef = tracking
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        if performsActionOnMouseDown {
            if let action {
                NSApp.sendAction(action, to: target, from: self)
            }
            return
        }
        super.mouseDown(with: event)
    }

    override func highlight(_ flag: Bool) {
        guard usesSubtlePressFeedback else {
            super.highlight(flag)
            return
        }
        isPressing = flag
        updateAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        let foregroundColor: NSColor
        let highlightColor: NSColor
        if isActive {
            foregroundColor = panelPrimaryTextColor()
            highlightColor = NSColor.labelColor.withAlphaComponent(isWindowFocused ? 0.16 : 0.11)
        } else if isHovered {
            foregroundColor = panelPrimaryTextColor()
            highlightColor = NSColor.labelColor.withAlphaComponent(isWindowFocused ? 0.11 : 0.08)
        } else {
            foregroundColor = isWindowFocused ? panelSecondaryTextColor() : panelTertiaryTextColor()
            highlightColor = panelSubtleFillColor().withAlphaComponent(isWindowFocused ? 0.86 : 0.64)
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (isActive || isHovered) ? highlightColor.cgColor : NSColor.clear.cgColor
        }
        layer?.borderWidth = 0
        layer?.borderColor = NSColor.clear.cgColor
        alphaValue = isPressing ? 0.72 : (isWindowFocused ? 1.0 : 0.92)
        layer?.transform = isPressing
            ? CATransform3DMakeScale(0.97, 0.97, 1)
            : CATransform3DIdentity
        contentTintColor = foregroundColor
        if !title.isEmpty {
            attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .font: font ?? NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold),
                    .foregroundColor: foregroundColor
                ]
            )
        }
    }
}

@MainActor
struct PillButtonPalette {
    let foreground: NSColor
    let background: NSColor
    let border: NSColor
    let shadowColor: NSColor
    let shadowOpacity: Float
    let shadowRadius: CGFloat
    let shadowOffset: CGSize
}

@MainActor
class ModernPillButton: NSButton {
    private var trackingAreaRef: NSTrackingArea?
    private(set) var isHovered = false
    var isWindowFocused = true { didSet { updateAppearance() } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        focusRingType = .none
        wantsLayer = true
        isBordered = false
        bezelStyle = .shadowlessSquare
        imageHugsTitle = true
        setButtonType(.momentaryChange)
        updateAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let tracking = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)
        trackingAreaRef = tracking
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateAppearance()
    }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        updateAppearance()
    }

    override var isEnabled: Bool {
        didSet { updateAppearance() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    func currentPalette() -> PillButtonPalette {
        fatalError("Subclasses must provide a palette")
    }

    func updateAppearance() {
        let palette = currentPalette()
        layer?.cornerRadius = 11
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = palette.background.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = palette.border.cgColor
        layer?.shadowColor = palette.shadowColor.cgColor
        layer?.shadowOpacity = palette.shadowOpacity
        layer?.shadowRadius = palette.shadowRadius
        layer?.shadowOffset = palette.shadowOffset

        alphaValue = isWindowFocused ? 1.0 : 0.94
        contentTintColor = palette.foreground
        image?.isTemplate = true
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: font ?? NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: palette.foreground
            ]
        )
    }
}

@MainActor
final class FocusAwareAccentButton: ModernPillButton {
    override func currentPalette() -> PillButtonPalette {
        let accent = panelAccentColor()
        let foreground = NSColor.white.withAlphaComponent(isEnabled ? 0.98 : 0.72)
        let background: NSColor
        let border: NSColor

        if !isEnabled {
            background = accent.withAlphaComponent(0.34)
            border = .clear
        } else if isHighlighted {
            background = accent.withAlphaComponent(isWindowFocused ? 0.80 : 0.62)
            border = .clear
        } else if isHovered {
            background = accent.withAlphaComponent(isWindowFocused ? 0.96 : 0.72)
            border = .clear
        } else {
            background = accent.withAlphaComponent(isWindowFocused ? 0.88 : 0.68)
            border = .clear
        }

        return PillButtonPalette(
            foreground: foreground,
            background: background,
            border: border,
            shadowColor: NSColor.black.withAlphaComponent(isWindowFocused ? 0.18 : 0.10),
            shadowOpacity: isWindowFocused ? 1 : 0.82,
            shadowRadius: isHovered ? 8 : 6,
            shadowOffset: CGSize(width: 0, height: -1)
        )
    }
}

@MainActor
final class FocusAwareGhostButton: NSButton {
    private var trackingAreaRef: NSTrackingArea?
    private var isPressing = false
    private(set) var isHovered = false
    var isWindowFocused = true { didSet { updateAppearance() } }
    var usesSubtlePressFeedback = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        focusRingType = .none
        wantsLayer = true
        isBordered = false
        bezelStyle = .shadowlessSquare
        imageHugsTitle = true
        setButtonType(.momentaryChange)
        updateAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let tracking = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)
        trackingAreaRef = tracking
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateAppearance()
    }

    override func highlight(_ flag: Bool) {
        if usesSubtlePressFeedback {
            isPressing = flag
        } else {
            super.highlight(flag)
        }
        updateAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    func updateAppearance() {
        let foreground: NSColor
        let background: NSColor

        if isHighlighted && !usesSubtlePressFeedback {
            foreground = panelPrimaryTextColor()
            background = NSColor.controlBackgroundColor.withAlphaComponent(isWindowFocused ? 0.72 : 0.56)
        } else if isHovered {
            foreground = panelPrimaryTextColor()
            background = NSColor.controlBackgroundColor.withAlphaComponent(isWindowFocused ? 0.54 : 0.40)
        } else {
            foreground = isWindowFocused ? panelPrimaryTextColor() : panelSecondaryTextColor()
            background = .clear
        }

        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = background.cgColor
        layer?.borderWidth = 0
        layer?.shadowOpacity = 0
        alphaValue = isPressing ? 0.72 : (isWindowFocused ? 1.0 : 0.92)
        layer?.transform = isPressing
            ? CATransform3DMakeScale(0.97, 0.97, 1)
            : CATransform3DIdentity
        contentTintColor = foreground
        image?.isTemplate = true
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: font ?? NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: foreground
            ]
        )
    }
}

/// Lightweight hoverable chrome button used by toolbar, sidebar, and overview header controls.
@MainActor
final class OverviewActionButton: NSButton {
    var invoke: (() -> Void)?
    var drawsHoverBackground = true
    private var hoverTrackingArea: NSTrackingArea?
    private(set) var isPointerHovered = false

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

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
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
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if drawsHoverBackground && isEnabled && isPointerHovered {
            NSColor.labelColor.withAlphaComponent(0.10).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7).fill()
        }
        super.draw(dirtyRect)
    }
}
