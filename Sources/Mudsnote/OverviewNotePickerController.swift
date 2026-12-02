import AppKit
import MudsnoteCore

/// Fast searchable note picker sheet replacing the sluggish modal NSAlert + NSComboBox.
@MainActor
final class OverviewNotePickerController: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let allNotes: [NoteSearchResult]
    private var filteredNotes: [NoteSearchResult]
    private let onSelect: (NoteSearchResult) -> Void

    private let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let confirmButton = NSButton(title: "关联", target: nil, action: nil)
    private let cancelButton = NSButton(title: "取消", target: nil, action: nil)

    init(notes: [NoteSearchResult], onSelect: @escaping (NoteSearchResult) -> Void) {
        let sorted = notes.sorted { $0.modifiedAt > $1.modifiedAt }
        self.allNotes = sorted
        self.filteredNotes = sorted
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 360))
        view = root

        let header = NSTextField(labelWithString: "关联已有笔记到总览")
        header.font = .systemFont(ofSize: 14, weight: .semibold)
        header.translatesAutoresizingMaskIntoConstraints = false

        searchField.placeholderString = "按标题或文件名筛选笔记…"
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("NoteColumn"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 36
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(confirmSelection)
        tableView.allowsEmptySelection = false

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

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

        [header, searchField, scrollView, cancelButton, confirmButton].forEach(root.addSubview)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            searchField.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            searchField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scrollView.bottomAnchor.constraint(equalTo: confirmButton.topAnchor, constant: -12),

            confirmButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            confirmButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),

            cancelButton.trailingAnchor.constraint(equalTo: confirmButton.leadingAnchor, constant: -8),
            cancelButton.centerYAnchor.constraint(equalTo: confirmButton.centerYAnchor)
        ])

        if !filteredNotes.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        confirmButton.isEnabled = !filteredNotes.isEmpty
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(searchField)
    }

    func controlTextDidChange(_ obj: Notification) {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty {
            filteredNotes = allNotes
        } else {
            filteredNotes = allNotes.filter {
                $0.title.lowercased().contains(query) || $0.url.lastPathComponent.lowercased().contains(query)
            }
        }
        tableView.reloadData()
        if !filteredNotes.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        confirmButton.isEnabled = !filteredNotes.isEmpty
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.moveDown(_:)), !filteredNotes.isEmpty {
            let next = min(filteredNotes.count - 1, max(0, tableView.selectedRow + 1))
            tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
            tableView.scrollRowToVisible(next)
            return true
        }
        if commandSelector == #selector(NSResponder.moveUp(_:)), !filteredNotes.isEmpty {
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
        guard filteredNotes.indices.contains(row) else { return }
        let selected = filteredNotes[row]
        dismissSheet()
        onSelect(selected)
    }

    @objc private func cancelSelection() {
        dismissSheet()
    }

    private func dismissSheet() {
        if let sheetWindow = view.window, let parent = sheetWindow.sheetParent {
            parent.endSheet(sheetWindow)
        } else {
            dismiss(nil)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        filteredNotes.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard filteredNotes.indices.contains(row) else { return nil }
        let note = filteredNotes[row]
        let id = NSUserInterfaceItemIdentifier("OverviewNotePickerCell")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView) ?? {
            let created = NSTableCellView()
            created.identifier = id
            let title = NSTextField(labelWithString: "")
            title.font = .systemFont(ofSize: 13, weight: .medium)
            title.lineBreakMode = .byTruncatingTail
            title.translatesAutoresizingMaskIntoConstraints = false
            let sub = NSTextField(labelWithString: "")
            sub.font = .systemFont(ofSize: 11)
            sub.textColor = .secondaryLabelColor
            sub.lineBreakMode = .byTruncatingMiddle
            sub.translatesAutoresizingMaskIntoConstraints = false
            created.addSubview(title)
            created.addSubview(sub)
            created.textField = title
            sub.tag = 101
            NSLayoutConstraint.activate([
                title.leadingAnchor.constraint(equalTo: created.leadingAnchor, constant: 8),
                title.trailingAnchor.constraint(equalTo: created.trailingAnchor, constant: -8),
                title.topAnchor.constraint(equalTo: created.topAnchor, constant: 3),
                sub.leadingAnchor.constraint(equalTo: title.leadingAnchor),
                sub.trailingAnchor.constraint(equalTo: title.trailingAnchor),
                sub.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 1)
            ])
            return created
        }()
        cell.textField?.stringValue = note.title
        (cell.viewWithTag(101) as? NSTextField)?.stringValue = note.url.lastPathComponent
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        confirmButton.isEnabled = filteredNotes.indices.contains(tableView.selectedRow)
    }
}
