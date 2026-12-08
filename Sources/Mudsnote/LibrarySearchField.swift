import AppKit

/// Preserve native search, cancel and field-editor layout within MudsUI rounded chrome.
@MainActor final class LibrarySearchField: NSSearchField {
    override var intrinsicContentSize: NSSize {
        NSSize(width: super.intrinsicContentSize.width, height: 28)
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }

    override func textDidBeginEditing(_ notification: Notification) {
        super.textDidBeginEditing(notification)
        needsDisplay = true
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let outline = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: 8,
            yRadius: 8
        )
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        OverviewMetrics.surface2.setFill()
        outline.fill()
        super.draw(dirtyRect)
        NSGraphicsContext.restoreGraphicsState()
        let borderColor = currentEditor() != nil
            ? OverviewMetrics.primaryText.withAlphaComponent(0.38)
            : OverviewMetrics.edge
        borderColor.setStroke()
        outline.lineWidth = 1
        outline.stroke()
    }
}
