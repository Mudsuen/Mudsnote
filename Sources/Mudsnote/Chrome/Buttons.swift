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
private func centeredPressScaleTransform(for bounds: NSRect, scale: CGFloat) -> CATransform3D {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
        return CATransform3DIdentity
    }
    guard bounds.width > 0, bounds.height > 0 else {
        return CATransform3DMakeScale(scale, scale, 1)
    }
    let cx = bounds.midX
    let cy = bounds.midY
    var t = CATransform3DMakeTranslation(cx, cy, 0)
    t = CATransform3DScale(t, scale, scale, 1)
    t = CATransform3DTranslate(t, -cx, -cy, 0)
    return t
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
        setButtonType(.momentaryChange)
        (cell as? NSButtonCell)?.highlightsBy = []
        focusRingType = .none
        updateAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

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
        guard usesSubtlePressFeedback else { return }
        isPressing = flag
        updateAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        let foregroundColor: NSColor
        let highlightColor: NSColor
        if isActive {
            foregroundColor = panelPrimaryTextColor()
            highlightColor = OverviewMetrics.selectionFill
        } else if isHovered {
            foregroundColor = panelPrimaryTextColor()
            highlightColor = OverviewMetrics.hoverFill
        } else {
            foregroundColor = isWindowFocused ? panelSecondaryTextColor() : panelTertiaryTextColor()
            highlightColor = .clear
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (isActive || isHovered) ? highlightColor.cgColor : NSColor.clear.cgColor
        }
        layer?.borderWidth = 0
        layer?.borderColor = NSColor.clear.cgColor
        alphaValue = isWindowFocused ? 1.0 : 0.92
        layer?.transform = isPressing
            ? centeredPressScaleTransform(for: bounds, scale: 0.97)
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
        (cell as? NSButtonCell)?.highlightsBy = []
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
        var resolvedPalette: PillButtonPalette!
        layer?.cornerRadius = 11
        layer?.cornerCurve = .continuous
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let palette = currentPalette()
            resolvedPalette = palette
            layer?.backgroundColor = palette.background.cgColor
            layer?.borderWidth = palette.border == .clear ? 0 : 1
            layer?.borderColor = palette.border.cgColor
            layer?.shadowColor = nil
        }
        layer?.shadowOpacity = 0
        layer?.shadowRadius = 0
        layer?.shadowOffset = .zero

        alphaValue = isWindowFocused ? 1.0 : 0.94
        contentTintColor = resolvedPalette.foreground
        image?.isTemplate = true
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: font ?? NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: resolvedPalette.foreground
            ]
        )
    }
}

@MainActor
final class FocusAwareAccentButton: ModernPillButton {
    override func currentPalette() -> PillButtonPalette {
        let base = OverviewMetrics.rootFill.usingColorSpace(.sRGB) ?? OverviewMetrics.rootFill
        let ink = OverviewMetrics.rootText.usingColorSpace(.sRGB) ?? OverviewMetrics.rootText
        let foreground = isEnabled
            ? OverviewMetrics.rootText
            : OverviewMetrics.rootText.withAlphaComponent(0.65)
        let background: NSColor

        if !isEnabled {
            background = base.withAlphaComponent(0.32)
        } else if isHovered || isHighlighted {
            background = isWindowFocused
                ? (base.blended(withFraction: 0.08, of: ink) ?? base)
                : base.withAlphaComponent(0.76)
        } else {
            background = isWindowFocused ? base : base.withAlphaComponent(0.70)
        }

        return PillButtonPalette(
            foreground: foreground,
            background: background,
            border: .clear,
            shadowColor: .clear,
            shadowOpacity: 0,
            shadowRadius: 0,
            shadowOffset: .zero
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
        (cell as? NSButtonCell)?.highlightsBy = []
        updateAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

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

        if isHovered {
            foreground = panelPrimaryTextColor()
            background = OverviewMetrics.hoverFill
        } else {
            foreground = isWindowFocused ? panelPrimaryTextColor() : panelSecondaryTextColor()
            background = .clear
        }

        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = background.cgColor
        }
        layer?.borderWidth = 0
        layer?.shadowOpacity = 0
        alphaValue = isWindowFocused ? 1.0 : 0.92
        layer?.transform = isPressing
            ? centeredPressScaleTransform(for: bounds, scale: 0.97)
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
    var cornerRadius: CGFloat = 8
    private var hoverTrackingArea: NSTrackingArea?
    private(set) var isPointerHovered = false

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    override var isEnabled: Bool {
        didSet {
            updateTint()
            needsDisplay = true
        }
    }

    init(_ title: String, symbol: String? = nil, action: @escaping () -> Void) {
        super.init(frame: .zero)
        self.title = title
        self.invoke = action
        bezelStyle = .shadowlessSquare
        isBordered = false
        setButtonType(.momentaryChange)
        (cell as? NSButtonCell)?.highlightsBy = []
        focusRingType = .none
        font = .systemFont(ofSize: 12)
        target = self
        self.action = #selector(pressed)
        if let symbol {
            let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
            icon?.isTemplate = true
            image = icon
            imagePosition = title.isEmpty ? .imageOnly : .imageLeading
            if title.isEmpty {
                imageScaling = .scaleNone
            }
        }
        setAccessibilityLabel(title)
        updateTint()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func pressed() { invoke?() }

    override func highlight(_ flag: Bool) {}

    private func updateTint() {
        let next: NSColor
        if !isEnabled {
            next = OverviewMetrics.subtleText.withAlphaComponent(0.55)
        } else if isPointerHovered {
            next = OverviewMetrics.primaryText
        } else {
            next = OverviewMetrics.controlActiveText
        }
        if contentTintColor != next {
            contentTintColor = next
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTint()
        needsDisplay = true
    }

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
        updateTint()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if drawsHoverBackground && isEnabled && isPointerHovered {
            OverviewMetrics.hoverFill.setFill()
            NSBezierPath(
                roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                xRadius: cornerRadius,
                yRadius: cornerRadius
            ).fill()
        }
        super.draw(dirtyRect)
    }
}
