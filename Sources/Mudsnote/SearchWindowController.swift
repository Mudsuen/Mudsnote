import AppKit
import Foundation
import MudsnoteCore

@MainActor
final class SearchResultCellView: NSTableCellView {
    let titleLabel = NSTextField(labelWithString: "")
    let snippetLabel = NSTextField(wrappingLabelWithString: "")
    let pathLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = panelPrimaryTextColor()
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1

        snippetLabel.font = .systemFont(ofSize: 12)
        snippetLabel.textColor = panelSecondaryTextColor()
        snippetLabel.maximumNumberOfLines = 2
        snippetLabel.lineBreakMode = .byTruncatingTail

        pathLabel.font = .systemFont(ofSize: 11)
        pathLabel.textColor = OverviewMetrics.tertiaryText
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.maximumNumberOfLines = 1

        let stack = NSStackView(views: [titleLabel, snippetLabel, pathLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 5, left: 12, bottom: 5, right: 12)
        for label in [titleLabel, snippetLabel, pathLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, constant: -24).isActive = true
        }

        addSubview(stack)
        pin(stack, to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

@MainActor
private final class SearchResultsTableView: NSTableView {
    var onReturn: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
           event.keyCode == 36 || event.keyCode == 76 {
            onReturn?()
            return
        }
        super.keyDown(with: event)
    }
}

@MainActor
final class SearchWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, WindowOpacityAdjusting {
    private let noteStore: NoteStore
    private let onOpen: (URL) -> Void
    private let onClose: () -> Void

    let searchField = LibrarySearchField(frame: .zero)
    let scopePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let filterPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let infoLabel = NSTextField(labelWithString: "")
    private let tableView = SearchResultsTableView()
    private var results: [NoteSearchResult] = []
    private lazy var searchController = DebouncedNoteSearchController(noteStore: noteStore, limit: 60)
    private var cachedParsedQuery: (raw: String, query: NoteSearchQuery)?
    private var pendingQuery: String?
    private var displayedQuery: String?
    private(set) var isWindowClosed = false
    private var currentPanelOpacity: Double
    private weak var backdropView: GradientBackdropView?

    var resultTitlesForTesting: [String] { results.map(\.title) }
    var searchInfoForTesting: String { infoLabel.stringValue }

    init(noteStore: NoteStore, onOpen: @escaping (URL) -> Void, onClose: @escaping () -> Void) {
        self.noteStore = noteStore
        self.onOpen = onOpen
        self.onClose = onClose
        self.currentPanelOpacity = noteStore.panelOpacity

        let window = QuickEntryPanel(size: NSSize(width: 860, height: 480))
        window.title = "搜索笔记"
        window.isReleasedWhenClosed = false

        super.init(window: window)
        window.delegate = self
        window.onEscape = { [weak self] in
            self?.closePressed()
        }
        window.onCommandF = { [weak self] in self?.focusSearch() }
        buildUI()
        scheduleSearch(delay: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showWindowAndFocus() {
        isWindowClosed = false
        showWindow(nil)
        guard let window else { return }
        positionPanelNearTopCenter(window, topMargin: 96)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        focusSearch()
    }

    func focusSearch() {
        guard (searchField.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        window?.makeFirstResponder(searchField)
        searchField.selectText(nil)
    }

    func windowWillClose(_ notification: Notification) {
        isWindowClosed = true
        searchController.cancel()
        onClose()
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        let backdrop = GradientBackdropView(frame: contentView.bounds, panelOpacity: currentPanelOpacity)
        contentView.addSubview(backdrop)
        pin(backdrop, to: contentView)
        backdropView = backdrop

        let title = NSTextField(labelWithString: "搜索笔记")
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        title.textColor = OverviewMetrics.primaryText

        searchField.placeholderString = "搜索标题、正文、标签或待办"
        searchField.setAccessibilityLabel("搜索笔记")
        searchField.font = .systemFont(ofSize: 14)
        searchField.isBordered = false
        searchField.isBezeled = true
        searchField.drawsBackground = false
        searchField.bezelStyle = .roundedBezel
        searchField.focusRingType = .exterior
        searchField.target = self
        searchField.action = #selector(openSelectedResult)
        searchField.sendsWholeSearchString = true
        searchField.delegate = self

        configureSearchOptions()
        scopePopUp.setAccessibilityLabel("搜索文件夹")
        scopePopUp.toolTip = "搜索文件夹"
        scopePopUp.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        filterPopUp.setAccessibilityLabel("筛选笔记")
        filterPopUp.toolTip = "筛选笔记"
        func symbol(_ name: String) -> NSImageView {
            let view = NSImageView()
            view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
            view.contentTintColor = OverviewMetrics.secondaryText
            return view
        }
        let optionsRow = NSStackView(views: [
            symbol("folder"),
            scopePopUp,
            symbol("line.3.horizontal.decrease.circle"),
            filterPopUp,
            NSView()
        ])
        optionsRow.orientation = .horizontal
        optionsRow.alignment = .centerY
        optionsRow.spacing = 6
        optionsRow.setCustomSpacing(12, after: scopePopUp)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("result"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.style = .plain
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.setAccessibilityLabel("笔记搜索结果")
        tableView.headerView = nil
        tableView.rowHeight = 74
        tableView.intercellSpacing = NSSize(width: 0, height: 6)
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.delegate = self
        tableView.dataSource = self
        tableView.target = self
        tableView.doubleAction = #selector(openSelectedResult)
        tableView.onReturn = { [weak self] in
            self?.openSelectedResult()
        }

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.horizontalScrollElasticity = .none
        scrollView.documentView = tableView

        // Keep the text on a theme-matched surface even over a bright desktop.
        // The window still follows the user's panel opacity.
        let resultSurface = LibraryAdaptiveSurfaceView(color: OverviewMetrics.surface2)
        resultSurface.layer?.cornerRadius = 14
        resultSurface.layer?.cornerCurve = .continuous
        resultSurface.layer?.masksToBounds = true
        resultSurface.addSubview(scrollView)
        pin(scrollView, to: resultSurface, insets: .init(top: 6, left: 6, bottom: 6, right: 6))

        let closeButton = NSButton(title: "关闭", target: self, action: #selector(closePressed))
        closeButton.keyEquivalent = "\u{1b}"
        closeButton.bezelStyle = .rounded

        infoLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        infoLabel.textColor = OverviewMetrics.tertiaryText
        infoLabel.lineBreakMode = .byTruncatingTail
        infoLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let footer = NSStackView(views: [infoLabel, NSView(), closeButton])
        footer.orientation = .horizontal
        footer.spacing = 10
        title.translatesAutoresizingMaskIntoConstraints = false
        searchField.translatesAutoresizingMaskIntoConstraints = false
        optionsRow.translatesAutoresizingMaskIntoConstraints = false
        resultSurface.translatesAutoresizingMaskIntoConstraints = false
        footer.translatesAutoresizingMaskIntoConstraints = false

        backdrop.addSubview(title)
        backdrop.addSubview(searchField)
        backdrop.addSubview(optionsRow)
        backdrop.addSubview(resultSurface)
        backdrop.addSubview(footer)

        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 18),
            title.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -18),
            title.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: 16),

            searchField.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 18),
            searchField.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -18),
            searchField.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 10),

            resultSurface.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 18),
            resultSurface.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -18),
            optionsRow.leadingAnchor.constraint(equalTo: searchField.leadingAnchor),
            optionsRow.trailingAnchor.constraint(equalTo: searchField.trailingAnchor),
            optionsRow.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),
            optionsRow.heightAnchor.constraint(equalTo: scopePopUp.heightAnchor),

            resultSurface.topAnchor.constraint(equalTo: optionsRow.bottomAnchor, constant: 8),

            footer.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 18),
            footer.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -18),
            footer.topAnchor.constraint(equalTo: resultSurface.bottomAnchor, constant: 8),
            // Keep the horizontal spacer from taking the height intended for the results.
            footer.heightAnchor.constraint(equalTo: closeButton.heightAnchor),
            footer.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor, constant: -12)
        ])

        updatePanelOpacity(currentPanelOpacity)
    }

    private func configureSearchOptions() {
        scopePopUp.removeAllItems()
        scopePopUp.addItem(withTitle: "所有资料库")
        scopePopUp.lastItem?.representedObject = ""
        for directory in noteStore.preferredDirectories {
            scopePopUp.addItem(withTitle: directory.lastPathComponent)
            scopePopUp.lastItem?.representedObject = directory.standardizedFileURL.path
            scopePopUp.lastItem?.toolTip = directory.path
        }
        if noteStore.searchDefaultScope == .defaultDirectory,
           let index = scopePopUp.itemArray.firstIndex(where: {
               ($0.representedObject as? String) == noteStore.notesDirectory.standardizedFileURL.path
           }) {
            scopePopUp.selectItem(at: index)
        } else {
            scopePopUp.selectItem(at: 0)
        }
        scopePopUp.target = self
        scopePopUp.action = #selector(searchOptionsChanged(_:))

        let filters: [(String, NoteSearchFilter)] = [
            ("全部", .all),
            ("标题", .title),
            ("正文", .body),
            ("标签", .tags),
            ("含附件", .attachments),
            ("有待办", .openTasks)
        ]
        filterPopUp.removeAllItems()
        for (title, filter) in filters {
            filterPopUp.addItem(withTitle: title)
            filterPopUp.lastItem?.representedObject = filter.rawValue
        }
        filterPopUp.selectItem(at: 0)
        filterPopUp.target = self
        filterPopUp.action = #selector(searchOptionsChanged(_:))
    }

    @objc
    private func searchOptionsChanged(_ sender: Any?) {
        searchController.cancelInFlight()
        scheduleSearch(delay: .zero)
    }

    private var selectedSearchRoots: [URL] {
        guard let path = scopePopUp.selectedItem?.representedObject as? String,
              !path.isEmpty else {
            return noteStore.preferredDirectories
        }
        return [URL(fileURLWithPath: path, isDirectory: true)]
    }

    private var selectedSearchFilter: NoteSearchFilter {
        guard let rawValue = filterPopUp.selectedItem?.representedObject as? String else {
            return .all
        }
        return NoteSearchFilter(rawValue: rawValue) ?? .all
    }

    func refreshScopeOptions() {
        let previousSelection = scopePopUp.selectedItem?.representedObject as? String
        scopePopUp.removeAllItems()
        scopePopUp.addItem(withTitle: "所有资料库")
        scopePopUp.lastItem?.representedObject = ""
        for directory in noteStore.preferredDirectories {
            scopePopUp.addItem(withTitle: directory.lastPathComponent)
            scopePopUp.lastItem?.representedObject = directory.standardizedFileURL.path
            scopePopUp.lastItem?.toolTip = directory.path
        }
        if let previousSelection,
           let index = scopePopUp.itemArray.firstIndex(where: {
               ($0.representedObject as? String) == previousSelection
           }) {
            scopePopUp.selectItem(at: index)
        } else if noteStore.searchDefaultScope == .defaultDirectory,
                  let index = scopePopUp.itemArray.firstIndex(where: {
                      ($0.representedObject as? String) == noteStore.notesDirectory.standardizedFileURL.path
                  }) {
            scopePopUp.selectItem(at: index)
        } else {
            scopePopUp.selectItem(at: 0)
        }
        searchController.cancel()
        scheduleSearch(delay: .zero)
    }

    func controlTextDidChange(_ obj: Notification) {
        scheduleSearch()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === searchField, !textView.hasMarkedText() else { return false }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            moveResultSelection(by: 1)
            return true
        }
        if commandSelector == #selector(NSResponder.moveUp(_:)) {
            moveResultSelection(by: -1)
            return true
        }
        return false
    }

    private func moveResultSelection(by delta: Int) {
        guard pendingQuery == nil, displayedQuery == searchField.stringValue, !results.isEmpty else { return }
        let current = tableView.selectedRow
        let next: Int
        if current < 0 {
            next = delta > 0 ? 0 : results.count - 1
        } else {
            next = max(0, min(results.count - 1, current + delta))
        }
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        results.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let result = results[row]
        let identifier = NSUserInterfaceItemIdentifier("SearchResultCell")

        let cell: SearchResultCellView
        if let reused = tableView.makeView(withIdentifier: identifier, owner: nil) as? SearchResultCellView {
            cell = reused
        } else {
            cell = SearchResultCellView()
            cell.identifier = identifier
        }

        let rawQuery = displayedQuery ?? ""
        let query: NoteSearchQuery
        if let cached = cachedParsedQuery, cached.raw == rawQuery {
            query = cached.query
        } else {
            let parsed = NoteSearchQuery(rawQuery)
            cachedParsedQuery = (rawQuery, parsed)
            query = parsed
        }
        cell.titleLabel.attributedStringValue = highlightedSearchText(
            result.title,
            font: cell.titleLabel.font ?? .systemFont(ofSize: 13, weight: .semibold),
            baseColor: panelPrimaryTextColor(),
            query: query
        )
        cell.snippetLabel.attributedStringValue = highlightedSearchText(
            result.snippet,
            font: cell.snippetLabel.font ?? .systemFont(ofSize: 11, weight: .regular),
            baseColor: panelSecondaryTextColor(),
            query: query
        )
        cell.pathLabel.stringValue = displayPath(result.url)
        cell.toolTip = "\(result.title)\n\(cell.pathLabel.stringValue)"
        return cell
    }

    private func highlightedSearchText(
        _ text: String,
        font: NSFont,
        baseColor: NSColor,
        query: NoteSearchQuery
    ) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: baseColor, .paragraphStyle: paragraph]
        )
        guard !query.terms.isEmpty, !text.isEmpty else { return attributed }
        let highlightColor = NSColor.controlAccentColor.withAlphaComponent(0.24)
        for range in query.matchRanges(in: text) {
            attributed.addAttributes([
                .backgroundColor: highlightColor,
                .foregroundColor: panelPrimaryTextColor()
            ], range: range)
        }
        return attributed
    }

    @objc
    private func openSelectedResult() {
        guard !isWindowClosed, (searchField.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        // The native clear action can precede the editing notification.
        let query = searchField.stringValue
        guard pendingQuery == nil, displayedQuery == query else {
            if pendingQuery != query { scheduleSearch(delay: .zero) }
            return
        }
        let row = tableView.selectedRow >= 0 ? tableView.selectedRow : 0
        guard results.indices.contains(row) else { return }
        onOpen(results[row].url)
        window?.close()
    }

    @objc
    private func closePressed() {
        window?.close()
    }

    private func scheduleSearch(delay: Duration = DebouncedNoteSearchController.defaultDelay) {
        let query = searchField.stringValue
        pendingQuery = query
        let filter = selectedSearchFilter
        searchController.submit(
            query: query,
            roots: selectedSearchRoots,
            filter: filter,
            delay: delay,
            onStart: { [weak self] in
                let hasQuery = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                guard hasQuery || filter == .openTasks || filter == .attachments else { return }
                self?.infoLabel.stringValue = "正在搜索…"
            },
            completion: { [weak self] payload in
                guard let self, self.searchField.stringValue == payload.query else { return }
                self.applySearchResults(payload)
            }
        )
    }

    private func applySearchResults(_ payload: DebouncedNoteSearchResults) {
        pendingQuery = nil
        let selectedPath = displayedQuery == payload.query && results.indices.contains(tableView.selectedRow)
            ? results[tableView.selectedRow].url.standardizedFileURL.path
            : nil
        displayedQuery = payload.query
        results = payload.results
        tableView.reloadData()

        if let selectedPath,
           let selectedRow = results.firstIndex(where: {
               $0.url.standardizedFileURL.path == selectedPath
           }) {
            tableView.selectRowIndexes(IndexSet(integer: selectedRow), byExtendingSelection: false)
        } else if !results.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        } else {
            tableView.deselectAll(nil)
        }
        if tableView.selectedRow >= 0 { tableView.scrollRowToVisible(tableView.selectedRow) }

        if payload.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            switch selectedSearchFilter {
            case .openTasks:
                infoLabel.stringValue = results.isEmpty ? "暂无未完成待办" : "\(results.count) 篇含未完成待办"
            case .attachments:
                infoLabel.stringValue = results.isEmpty ? "暂无含附件笔记" : "\(results.count) 篇含附件笔记"
            default:
                infoLabel.stringValue = results.isEmpty ? "暂无最近笔记" : "\(results.count) 条最近笔记"
            }
        } else {
            infoLabel.stringValue = results.isEmpty
                ? "\(payload.searchRootCount) 个文件夹中无匹配"
                : "\(results.count) 条匹配，来自 \(payload.searchRootCount) 个文件夹"
        }
    }

    func waitForSearchForTesting() async {
        await searchController.waitForCurrentSearchForTesting()
    }

    func updatePanelOpacity(_ opacity: Double) {
        currentPanelOpacity = opacity
        window?.alphaValue = windowAlphaValue(for: opacity)
        backdropView?.updatePanelOpacity(opacity)
    }
}
