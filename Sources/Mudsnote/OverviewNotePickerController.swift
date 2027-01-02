import AppKit
import MudsnoteCore

/// Fast, MudsUI-aligned searchable note picker sheet with pre-indexed filtering,
/// already-linked indicators, and empty-search feedback.
@MainActor
final class OverviewNotePickerController: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private struct IndexedNote {
        let note: NoteSearchResult
        let searchKey: String
        let folderName: String
        let isAlreadyLinked: Bool
    }

    private let allEntries: [IndexedNote]
    private var filteredEntries: [IndexedNote]
    private let onSelect: (NoteSearchResult) -> Void

    private let searchField = LibrarySearchField()
    private let outsideDismissMonitor = SheetOutsideClickDismissMonitor()
    private let listCard = NSView()
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let emptyLabel = NSTextField(labelWithString: "未找到匹配的笔记")
    private let confirmButton = NSButton(title: "关联", target: nil, action: nil)
    private let cancelButton = NSButton(title: "取消", target: nil, action: nil)

    init(
        notes: [NoteSearchResult],
        linkedPaths: Set<String> = [],
        onSelect: @escaping (NoteSearchResult) -> Void
    ) {
        let sorted = notes.sorted { $0.modifiedAt > $1.modifiedAt }
        let entries = sorted.map { note in
            let path = note.url.standardizedFileURL.path
            let folder = note.url.deletingLastPathComponent().lastPathComponent
            let key = (note.title + " " + note.url.lastPathComponent + " " + folder).lowercased()
            return IndexedNote(
                note: note,
                searchKey: key,
                folderName: folder,
                isAlreadyLinked: linkedPaths.contains(path)
            )
        }
        self.allEntries = entries
        self.filteredEntries = entries
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = LibraryAdaptiveSurfaceView(color: OverviewMetrics.background)
        root.frame = NSRect(x: 0, y: 0, width: 480, height: 390)
        view = root

        let header = NSTextField(labelWithString: "关联已有笔记到总览")
        header.font = .systemFont(ofSize: 15, weight: .semibold)
        header.textColor = OverviewMetrics.primaryText
        header.translatesAutoresizingMaskIntoConstraints = false

        searchField.placeholderString = "按标题、文件名或目录筛选…"
        searchField.font = .systemFont(ofSize: 13)
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        listCard.wantsLayer = true
        listCard.layer?.cornerRadius = 10
        listCard.layer?.cornerCurve = .continuous
        listCard.layer?.borderWidth = 1
        listCard.layer?.masksToBounds = true
        listCard.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("NoteColumn"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 44
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(confirmSelection)
        tableView.allowsEmptySelection = false

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = OverviewMetrics.tertiaryText
        emptyLabel.alignment = .center
        emptyLabel.isHidden = !filteredEntries.isEmpty
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        listCard.addSubview(scrollView)
        listCard.addSubview(emptyLabel)

        confirmButton.bezelStyle = .rounded
        confirmButton.keyEquivalent = "\r"
        confirmButton.target = self
        confirmButton.action = #selector(confirmSelection)
        confirmButton.translatesAutoresizingMaskIntoConstraints = false

        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self
        cancelButton.action = #selector(cancelSelection)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        [header, searchField, listCard, cancelButton, confirmButton].forEach(root.addSubview)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),

            searchField.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            searchField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),

            listCard.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            listCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            listCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            listCard.bottomAnchor.constraint(equalTo: confirmButton.topAnchor, constant: -14),

            scrollView.topAnchor.constraint(equalTo: listCard.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: listCard.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: listCard.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: listCard.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: listCard.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: listCard.centerYAnchor),

            confirmButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            confirmButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),

            cancelButton.trailingAnchor.constraint(equalTo: confirmButton.leadingAnchor, constant: -8),
            cancelButton.centerYAnchor.constraint(equalTo: confirmButton.centerYAnchor)
        ])

        root.onAppearanceChanged = { [weak self] in self?.updateSurfaceColors() }
        updateSurfaceColors()

        if !filteredEntries.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        confirmButton.isEnabled = !filteredEntries.isEmpty
    }

    private func updateSurfaceColors() {
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            listCard.layer?.backgroundColor = OverviewMetrics.topicFill.cgColor
            listCard.layer?.borderColor = OverviewMetrics.edge.cgColor
        }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        updateSurfaceColors()
        if let sheetWindow = view.window {
            outsideDismissMonitor.install(for: sheetWindow) { [weak self] in
                self?.cancelSelection()
            }
        }
        view.window?.makeFirstResponder(searchField)
    }

    override func viewWillDisappear() {
        outsideDismissMonitor.stop()
        super.viewWillDisappear()
    }

    func controlTextDidChange(_ obj: Notification) {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty {
            filteredEntries = allEntries
        } else {
            filteredEntries = allEntries.filter { $0.searchKey.contains(query) }
        }
        tableView.reloadData()
        emptyLabel.isHidden = !filteredEntries.isEmpty
        if !filteredEntries.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        confirmButton.isEnabled = !filteredEntries.isEmpty
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.moveDown(_:)), !filteredEntries.isEmpty {
            let next = min(filteredEntries.count - 1, max(0, tableView.selectedRow + 1))
            tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
            tableView.scrollRowToVisible(next)
            return true
        }
        if commandSelector == #selector(NSResponder.moveUp(_:)), !filteredEntries.isEmpty {
            let prev = max(0, tableView.selectedRow - 1)
            tableView.selectRowIndexes(IndexSet(integer: prev), byExtendingSelection: false)
            tableView.scrollRowToVisible(prev)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            confirmSelection()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelSelection()
            return true
        }
        return false
    }

    @objc private func confirmSelection() {
        let row = tableView.selectedRow
        guard filteredEntries.indices.contains(row) else { return }
        let selected = filteredEntries[row].note
        dismissSheet()
        onSelect(selected)
    }

    @objc private func cancelSelection() {
        dismissSheet()
    }

    private func dismissSheet() {
        outsideDismissMonitor.stop()
        if let sheetWindow = view.window, let parent = sheetWindow.sheetParent {
            parent.endSheet(sheetWindow)
        } else {
            dismiss(nil)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        filteredEntries.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard filteredEntries.indices.contains(row) else { return nil }
        let entry = filteredEntries[row]
        let id = NSUserInterfaceItemIdentifier("OverviewNotePickerCell")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView) ?? {
            let created = NSTableCellView()
            created.identifier = id

            let icon = NSImageView(image: OverviewMetrics.symbol("doc.text", pointSize: 13, weight: .regular) ?? NSImage())
            icon.contentTintColor = OverviewMetrics.tertiaryText
            icon.translatesAutoresizingMaskIntoConstraints = false

            let title = NSTextField(labelWithString: "")
            title.font = .systemFont(ofSize: 13, weight: .medium)
            title.textColor = OverviewMetrics.primaryText
            title.lineBreakMode = .byTruncatingTail
            title.translatesAutoresizingMaskIntoConstraints = false

            let sub = NSTextField(labelWithString: "")
            sub.font = .systemFont(ofSize: 11)
            sub.textColor = OverviewMetrics.tertiaryText
            sub.lineBreakMode = .byTruncatingMiddle
            sub.translatesAutoresizingMaskIntoConstraints = false
            sub.tag = 101

            let badge = NSTextField(labelWithString: "已在总览")
            badge.font = .systemFont(ofSize: 10.5, weight: .medium)
            badge.textColor = OverviewMetrics.accentStroke
            badge.translatesAutoresizingMaskIntoConstraints = false
            badge.setContentHuggingPriority(.required, for: .horizontal)
            badge.setContentCompressionResistancePriority(.required, for: .horizontal)
            badge.tag = 102

            [icon, title, sub, badge].forEach(created.addSubview)
            created.textField = title
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: created.leadingAnchor, constant: 10),
                icon.centerYAnchor.constraint(equalTo: created.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 16),
                icon.heightAnchor.constraint(equalToConstant: 16),

                title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
                title.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -8),
                title.topAnchor.constraint(equalTo: created.topAnchor, constant: 6),

                badge.trailingAnchor.constraint(equalTo: created.trailingAnchor, constant: -10),
                badge.centerYAnchor.constraint(equalTo: title.centerYAnchor),

                sub.leadingAnchor.constraint(equalTo: title.leadingAnchor),
                sub.trailingAnchor.constraint(equalTo: created.trailingAnchor, constant: -10),
                sub.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2)
            ])
            return created
        }()
        cell.textField?.stringValue = entry.note.title.isEmpty
            ? entry.note.url.deletingPathExtension().lastPathComponent
            : entry.note.title
        (cell.viewWithTag(101) as? NSTextField)?.stringValue = "\(entry.folderName) · \(entry.note.url.lastPathComponent)"
        (cell.viewWithTag(102) as? NSTextField)?.isHidden = !entry.isAlreadyLinked
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        confirmButton.isEnabled = filteredEntries.indices.contains(tableView.selectedRow)
    }
}
