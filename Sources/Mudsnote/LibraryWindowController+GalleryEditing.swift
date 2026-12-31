import AppKit

/// Lives in the clip view so collection item recycling cannot detach the active text view.
@MainActor
final class GalleryInlineEditor: NSView {
    static let height: CGFloat = 260
    let path: IndexPath
    let originalScrollOrigin: NSPoint
    let doneButton: OverviewActionButton
    override var isFlipped: Bool { true }

    init(path: IndexPath, origin: NSPoint, stack: NSStackView, done: @escaping () -> Void) {
        self.path = path
        originalScrollOrigin = origin
        doneButton = OverviewActionButton("完成", action: done)
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: Self.height))
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        let surface = LibraryAdaptiveSurfaceView(color: LibraryNotesPalette.cardBackground)
        surface.frame = bounds
        surface.autoresizingMask = [.width, .height]
        addSubview(surface)
        addSubview(stack)
        addSubview(doneButton)
        doneButton.toolTip = "保存并收起 (Esc)"
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            doneButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            doneButton.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            doneButton.widthAnchor.constraint(equalToConstant: 52),
            doneButton.heightAnchor.constraint(equalToConstant: 26),
            stack.topAnchor.constraint(equalTo: doneButton.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

extension LibraryWindowController {
    func beginGalleryEdit(at path: IndexPath, body: Bool = false) {
        guard isShowingWaterfallCanvas, let note = galleryNote(at: path) else { return }
        if selectedScope == .trash {
            openWaterfallNoteInEditor(at: note.url)
            return
        }
        guard finishGalleryEdit() else { return }
        do {
            try saveCurrentNoteIfNeeded()
        } catch {
            presentErrorAlert(message: "无法保存当前笔记", details: error.localizedDescription)
            return
        }
        guard let currentPath = galleryIndexPath(for: note.url.standardizedFileURL.path) else { return }
        galleryCollectionView.selectionIndexPaths = [currentPath]
        synchronizeTableSelectionFromGallery()
        pendingGalleryEdit = (note.url.standardizedFileURL, body)
        load(note: note)
    }

    func mountGalleryEditorIfReady(for url: URL) {
        guard let request = pendingGalleryEdit, request.url == url.standardizedFileURL else { return }
        pendingGalleryEdit = nil
        guard isShowingWaterfallCanvas, let stack = editorStackView,
              let clip = galleryScrollView?.contentView, let layout = waterfallLayout,
              let path = galleryIndexPath(for: url.standardizedFileURL.path),
              galleryCollectionView.selectionIndexPaths.contains(path) else { return }
        NSLayoutConstraint.deactivate(editorHomeConstraints)
        stack.removeFromSuperview()
        let host = GalleryInlineEditor(path: path, origin: clip.bounds.origin, stack: stack) { [weak self] in
            _ = self?.finishGalleryEdit()
        }
        editorTextView.enclosingScrollView?.contentView.drawsBackground = false
        galleryEditor = host
        clip.addSubview(host, positioned: .above, relativeTo: galleryCollectionView)
        galleryCollectionView.inlineEditor = host
        layout.editingPath = path
        galleryCollectionView.layoutSubtreeIfNeeded()
        galleryCollectionView.positionInlineEditor()
        galleryCollectionView.scrollToItems(at: [path], scrollPosition: .nearestVerticalEdge)
        stack.isHidden = false
        host.layoutSubtreeIfNeeded()
        window?.makeFirstResponder(editorTextView)
        let text = editorTextView.string as NSString
        let title = text.lineRange(for: NSRange(location: 0, length: 0))
        var line = title
        if request.body {
            let rest = NSRange(location: NSMaxRange(title), length: text.length - NSMaxRange(title))
            let first = text.rangeOfCharacter(from: .newlines.inverted, options: [], range: rest)
            if first.location != NSNotFound { line = text.lineRange(for: first) }
        }
        let length = text.substring(with: line).trimmingCharacters(in: .newlines).utf16.count
        editorTextView.setSelectedRange(NSRange(location: line.location + length, length: 0))
        editorTextView.scrollRangeToVisible(editorTextView.selectedRange())
    }

    @discardableResult
    func finishGalleryEdit() -> Bool {
        pendingGalleryEdit = nil
        guard let host = galleryEditor, let stack = editorStackView, let home = regularEditorView else { return true }
        editorTextView.unmarkText()
        do {
            _ = try saveCurrentNote(force: false)
        } catch {
            presentErrorAlert(message: "无法保存当前笔记", details: error.localizedDescription)
            return false
        }
        window?.makeFirstResponder(galleryCollectionView)
        stack.isHidden = true
        editorTextView.enclosingScrollView?.contentView.drawsBackground = true
        stack.removeFromSuperview()
        home.addSubview(stack)
        NSLayoutConstraint.activate(editorHomeConstraints)
        host.removeFromSuperview()
        galleryCollectionView.inlineEditor = nil
        galleryEditor = nil
        waterfallLayout?.editingPath = nil
        reloadGalleryData()
        synchronizeGallerySelectionFromTable()
        galleryCollectionView.layoutSubtreeIfNeeded()
        galleryCollectionView.scroll(host.originalScrollOrigin)
        return true
    }
}
