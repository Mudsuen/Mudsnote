import AppKit
import CryptoKit

@MainActor
func displayPath(_ url: URL) -> String {
    (url.path as NSString).abbreviatingWithTildeInPath
}

func sha256Hex(_ value: String) -> String {
    let digest = SHA256.hash(data: Data(value.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
}

@MainActor
func chooseDirectory(startingAt directory: URL?) -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    panel.prompt = "选择"
    panel.directoryURL = directory

    guard panel.runModal() == .OK else { return nil }
    return panel.url
}

@MainActor
func pin(_ child: NSView, to parent: NSView, insets: NSEdgeInsets = .init(top: 0, left: 0, bottom: 0, right: 0)) {
    child.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
        child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: insets.left),
        child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -insets.right),
        child.topAnchor.constraint(equalTo: parent.topAnchor, constant: insets.top),
        child.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -insets.bottom)
    ])
}

@MainActor
func insetted(_ content: NSView, padding: NSEdgeInsets) -> NSView {
    let wrapper = NSView()
    wrapper.addSubview(content)
    pin(content, to: wrapper, insets: padding)
    return wrapper
}

@MainActor
func positionPanelNearTopCenter(_ window: NSWindow, topMargin: CGFloat = 72) {
    let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first
    guard let screen else { return }

    let frame = screen.visibleFrame
    let origin = NSPoint(
        x: frame.midX - (window.frame.width / 2),
        y: frame.maxY - window.frame.height - topMargin
    )
    window.setFrameOrigin(origin)
}

/// Dismisses a native AppKit `.sheet` when the user clicks the dimmed ancestor window outside the
/// sheet frame, swallowing the click so macOS does not beep or trigger controls underneath.
/// Only the top-most sheet (`attachedSheet == nil`) responds.
@MainActor
final class SheetOutsideClickDismissMonitor {
    nonisolated(unsafe) private var monitor: Any?
    private weak var sheetWindow: NSWindow?
    private var onDismiss: (() -> Void)?

    func install(for window: NSWindow, onDismiss: @escaping () -> Void) {
        stop()
        sheetWindow = window
        self.onDismiss = onDismiss
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            let swallowed = MainActor.assumeIsolated { [weak self] () -> Bool in
                guard let self else { return false }
                return self.handleMouseDown(event)
            }
            return swallowed ? nil : event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        sheetWindow = nil
        onDismiss = nil
    }

    private func handleMouseDown(_ event: NSEvent) -> Bool {
        guard let sheetWindow,
              sheetWindow.isVisible,
              sheetWindow.attachedSheet == nil,
              let eventWindow = event.window else {
            return false
        }
        var current = sheetWindow.sheetParent
        var isAncestor = false
        while let parent = current {
            if parent === eventWindow {
                isAncestor = true
                break
            }
            current = parent.sheetParent
        }
        guard isAncestor else { return false }
        let clickScreen = eventWindow.convertPoint(toScreen: event.locationInWindow)
        guard !sheetWindow.frame.contains(clickScreen) else { return false }
        sheetWindow.makeFirstResponder(nil)
        onDismiss?()
        return true
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
