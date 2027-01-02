import AppKit

/// Preserve native search, cancel and field-editor layout within MudsUI rounded chrome,
/// using neutral window-aware focus borders and scoped outside-click/deactivation blur.
@MainActor final class LibrarySearchField: NSSearchField {
    nonisolated(unsafe) private var outsideClickMonitor: Any?
    nonisolated(unsafe) private var windowObservers: [NSObjectProtocol] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        focusRingType = .none
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        focusRingType = .none
    }

    deinit {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: super.intrinsicContentSize.width, height: 28)
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window {
            removeWindowObservers()
            removeOutsideClickMonitor()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installWindowObservers()
        needsDisplay = true
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            installOutsideClickMonitor()
            needsDisplay = true
        }
        return accepted
    }

    override func textDidBeginEditing(_ notification: Notification) {
        super.textDidBeginEditing(notification)
        installOutsideClickMonitor()
        needsDisplay = true
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        removeOutsideClickMonitor()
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
        let active = currentEditor() != nil && (window?.isKeyWindow ?? false)
        let borderColor = active
            ? OverviewMetrics.primaryText.withAlphaComponent(0.38)
            : OverviewMetrics.edge
        borderColor.setStroke()
        outline.lineWidth = 1
        outline.stroke()
    }

    private func installWindowObservers() {
        removeWindowObservers()
        guard let window else { return }
        let nc = NotificationCenter.default
        let became = nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsDisplay = true }
        }
        let resigned = nc.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.clearFocusPreservingIME() }
        }
        let appResigned = nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.clearFocusPreservingIME() }
        }
        windowObservers = [became, resigned, appResigned]
    }

    private func removeWindowObservers() {
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        windowObservers.removeAll()
    }

    private func installOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouseDown(event)
            }
            return event
        }
    }

    private func removeOutsideClickMonitor() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    private func handleMouseDown(_ event: NSEvent) {
        guard let window, event.window === window,
              let editor = currentEditor() as? NSTextView else {
            return
        }
        let rootView = window.contentView?.superview ?? window.contentView
        if let hitView = rootView?.hitTest(event.locationInWindow) {
            if hitView === self || hitView.isDescendant(of: self) || hitView === editor || hitView.isDescendant(of: editor) {
                return
            }
        }
        guard !editor.hasMarkedText() else { return }
        window.makeFirstResponder(nil)
    }

    private func clearFocusPreservingIME() {
        if let editor = currentEditor() as? NSTextView, editor.hasMarkedText() {
            needsDisplay = true
            return
        }
        if let window, let editor = currentEditor(), window.firstResponder === editor || window.firstResponder === self {
            window.makeFirstResponder(nil)
        }
        removeOutsideClickMonitor()
        needsDisplay = true
    }
}
