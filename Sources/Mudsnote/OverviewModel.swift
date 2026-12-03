import AppKit
import MudsnoteCore

enum OverviewPresentation: Int {
    case mindMap = 0
    case outline = 1
}

enum OverviewMapStructure: Int {
    case balanced = 0
    case right = 1
}

enum OverviewNodeID: Hashable, Sendable {
    case root
    case area(UUID)
    case unassigned
    case card(UUID)

    var dragString: String {
        switch self {
        case .root: return "root"
        case .unassigned: return "unassigned"
        case .area(let id): return "area:" + id.uuidString
        case .card(let id): return "card:" + id.uuidString
        }
    }

    init?(dragString: String) {
        if dragString == "unassigned" { self = .unassigned; return }
        if dragString == "root" { self = .root; return }
        let parts = dragString.split(separator: ":")
        guard parts.count == 2, let id = UUID(uuidString: String(parts[1])) else { return nil }
        switch parts[0] {
        case "area": self = .area(id)
        case "card": self = .card(id)
        default: return nil
        }
    }

    var isCard: Bool {
        if case .card = self { return true }
        return false
    }

    var isArea: Bool {
        if case .area = self { return true }
        return false
    }

    var areaID: UUID? {
        if case .area(let id) = self { return id }
        return nil
    }

    var cardID: UUID? {
        if case .card(let id) = self { return id }
        return nil
    }
}

/// Ownership tree shared by both Outline and MindMap presentations.
/// Imported cyclic or orphaned areas stay reachable under `.root` without mutating persisted data.
struct OverviewTree {
    var children: [OverviewNodeID: [OverviewNodeID]] = [:]
    var parents: [OverviewNodeID: OverviewNodeID] = [:]
    var directChildCounts: [OverviewNodeID: Int] = [:]

    init(_ state: NoteOverview) {
        let areaIDs = Set(state.areas.map(\.id))
        let areasByParent = Dictionary(grouping: state.areas, by: \.parentID)
        var visited = Set<UUID>()

        func append(_ area: NoteOverview.Area, to parent: OverviewNodeID) {
            guard visited.insert(area.id).inserted else { return }
            let node = OverviewNodeID.area(area.id)
            children[parent, default: []].append(node)
            parents[node] = parent
            for child in areasByParent[area.id] ?? [] {
                append(child, to: node)
            }
        }

        for area in state.areas where area.parentID == nil || !areaIDs.contains(area.parentID!) || area.parentID == area.id {
            append(area, to: .root)
        }
        // Keep orphaned/cyclic imported metadata reachable without changing it.
        for area in state.areas where !visited.contains(area.id) {
            append(area, to: .root)
        }

        for card in state.cards {
            let parent = card.areaID.flatMap { areaIDs.contains($0) ? OverviewNodeID.area($0) : nil } ?? .unassigned
            if parent == .unassigned, parents[.unassigned] == nil {
                children[.root, default: []].append(.unassigned)
                parents[.unassigned] = .root
            }
            let node = OverviewNodeID.card(card.id)
            children[parent, default: []].append(node)
            parents[node] = parent
        }

        for (node, list) in children {
            directChildCounts[node] = list.count
        }
    }

    func ancestors(of node: OverviewNodeID) -> [OverviewNodeID] {
        var result: [OverviewNodeID] = []
        var current = parents[node]
        while let parent = current {
            result.append(parent)
            current = parents[parent]
        }
        return result
    }

    func descendants(of node: OverviewNodeID) -> [OverviewNodeID] {
        var result: [OverviewNodeID] = []
        var stack = Array((children[node] ?? []).reversed())
        while let current = stack.popLast() {
            result.append(current)
            if let childNodes = children[current], !childNodes.isEmpty {
                stack.append(contentsOf: childNodes.reversed())
            }
        }
        return result
    }

    func containsCard(in node: OverviewNodeID) -> Bool {
        if node.isCard { return true }
        var stack = children[node] ?? []
        while let current = stack.popLast() {
            if current.isCard { return true }
            if let next = children[current], !next.isEmpty {
                stack.append(contentsOf: next)
            }
        }
        return false
    }
}

/// Snapshot rebuilt only when overview structure or linked card titles actually change.
struct OverviewContentIndex {
    let state: NoteOverview
    let tree: OverviewTree
    let areas: [UUID: NoteOverview.Area]
    let cards: [UUID: NoteOverview.Card]
    let cardTitles: [UUID: String]
    let missingCardIDs: Set<UUID>

    init(_ state: NoteOverview, notesByPath: [String: NoteSearchResult] = [:]) {
        self.state = state
        tree = OverviewTree(state)
        areas = Dictionary(state.areas.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        cards = Dictionary(state.cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var titles: [UUID: String] = [:]
        titles.reserveCapacity(state.cards.count)
        var missing = Set<UUID>()
        let hasVaultLookup = !notesByPath.isEmpty
        for card in state.cards {
            let path = card.url.path
            if let note = notesByPath[path] {
                titles[card.id] = Self.displayTitle(note.title, fallback: card.url.deletingPathExtension().lastPathComponent)
            } else {
                titles[card.id] = card.url.deletingPathExtension().lastPathComponent
                if hasVaultLookup && !FileManager.default.fileExists(atPath: path) {
                    missing.insert(card.id)
                }
            }
        }
        cardTitles = titles
        missingCardIDs = missing
    }

    static func displayTitle(_ title: String?, fallback: String) -> String {
        guard let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return fallback
        }
        return title
    }

    func rawTitle(for node: OverviewNodeID) -> String {
        switch node {
        case .root: return state.title ?? "我的生活"
        case .unassigned: return "未归属"
        case .area(let id): return areas[id]?.title ?? ""
        case .card(let id): return cardTitles[id] ?? cards[id]?.url.deletingPathExtension().lastPathComponent ?? "笔记"
        }
    }

    func displayTitle(for node: OverviewNodeID) -> String {
        switch node {
        case .root: return Self.displayTitle(state.title, fallback: "我的生活")
        case .unassigned: return "未归属"
        case .area(let id): return Self.displayTitle(areas[id]?.title, fallback: "未命名主题")
        case .card(let id): return Self.displayTitle(cardTitles[id] ?? cards[id]?.url.deletingPathExtension().lastPathComponent, fallback: "未命名笔记")
        }
    }

    func details(for node: OverviewNodeID) -> String {
        switch node {
        case .root: return state.principles
        case .area(let id): return areas[id]?.details ?? ""
        case .unassigned, .card: return ""
        }
    }
}

/// Bounded NSCache-backed typography, text measurement, and unified native colors.
/// Replaces the legacy 1024-entry cache that wiped itself mid-layout on large overviews.
@MainActor
enum OverviewMetrics {
    private final class MeasureCacheKey: NSObject {
        let text: String
        let fontName: String
        let sizeTenths: Int
        let lineHeightTenths: Int
        let widthBucket: Int
        private let cachedHash: Int

        init(text: String, fontName: String, sizeTenths: Int, lineHeightTenths: Int, widthBucket: Int) {
            self.text = text
            self.fontName = fontName
            self.sizeTenths = sizeTenths
            self.lineHeightTenths = lineHeightTenths
            self.widthBucket = widthBucket
            var hasher = Hasher()
            hasher.combine(text)
            hasher.combine(fontName)
            hasher.combine(sizeTenths)
            hasher.combine(lineHeightTenths)
            hasher.combine(widthBucket)
            self.cachedHash = hasher.finalize()
            super.init()
        }

        override var hash: Int { cachedHash }

        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? MeasureCacheKey else { return false }
            return cachedHash == other.cachedHash
                && widthBucket == other.widthBucket
                && sizeTenths == other.sizeTenths
                && lineHeightTenths == other.lineHeightTenths
                && fontName == other.fontName
                && text == other.text
        }
    }

    private static let sizeCache: NSCache<MeasureCacheKey, NSValue> = {
        let cache = NSCache<MeasureCacheKey, NSValue>()
        cache.countLimit = 16_384
        return cache
    }()
    private static var symbolCache: [String: NSImage] = [:]

    private static let sharedStorage = NSTextStorage()
    private static let sharedTextContainer: NSTextContainer = {
        let container = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        return container
    }()
    private static let sharedLayoutManager: NSLayoutManager = {
        let manager = NSLayoutManager()
        sharedStorage.addLayoutManager(manager)
        manager.addTextContainer(sharedTextContainer)
        return manager
    }()

    static let outlineRootTitleFont = NSFont.systemFont(ofSize: 28, weight: .semibold)
    static let outlineTopicFont = NSFont.systemFont(ofSize: 15, weight: .regular)
    static let outlineDetailFont = NSFont.systemFont(ofSize: 13, weight: .regular)

    static let mapRootFont = NSFont.systemFont(ofSize: 20, weight: .semibold)
    static let mapBranchFont = NSFont.systemFont(ofSize: 15, weight: .medium)
    static let mapLeafFont = NSFont.systemFont(ofSize: 13.5, weight: .regular)
    static let mapDetailFont = NSFont.systemFont(ofSize: 12, weight: .regular)

    static func symbol(_ name: String, pointSize: CGFloat, weight: NSFont.Weight = .regular) -> NSImage? {
        let key = "\(name)|\(Int((pointSize * 10).rounded()))|\(Int((weight.rawValue * 100).rounded()))"
        if let cached = symbolCache[key] { return cached }
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: weight)) else {
            return nil
        }
        symbolCache[key] = image
        return image
    }

    static func paragraphStyle(lineHeight: CGFloat, alignment: NSTextAlignment = .left) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.alignment = alignment
        return paragraph
    }

    /// Measures single-line width and wrapped height in one cached pass.
    static func measureText(
        _ text: String,
        maxWidth: CGFloat,
        font: NSFont,
        lineHeight: CGFloat
    ) -> CGSize {
        guard !text.isEmpty else { return CGSize(width: 0, height: 0) }
        let clampedWidth = max(1, floor(maxWidth))
        let widthBucket = Int((clampedWidth / 4).rounded()) * 4
        let cacheKey = MeasureCacheKey(
            text: text,
            fontName: font.fontName,
            sizeTenths: Int((font.pointSize * 10).rounded()),
            lineHeightTenths: Int((lineHeight * 10).rounded()),
            widthBucket: widthBucket
        )
        if let cached = sizeCache.object(forKey: cacheKey) {
            return cached.sizeValue
        }

        let result: CGSize
        let singleLineWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        if !text.contains("\n"), !text.contains("\r"), singleLineWidth <= clampedWidth {
            result = CGSize(width: singleLineWidth, height: lineHeight)
        } else {
            let paragraph = paragraphStyle(lineHeight: lineHeight)
            sharedTextContainer.containerSize = NSSize(width: clampedWidth, height: .greatestFiniteMagnitude)
            sharedStorage.setAttributedString(NSAttributedString(
                string: text,
                attributes: [.font: font, .paragraphStyle: paragraph]
            ))
            sharedLayoutManager.ensureLayout(for: sharedTextContainer)
            var lines = 0
            var maxLineWidth: CGFloat = 0
            let glyphRange = sharedLayoutManager.glyphRange(for: sharedTextContainer)
            sharedLayoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { _, usedRect, _, _, _ in
                lines += 1
                if usedRect.width > maxLineWidth { maxLineWidth = usedRect.width }
            }
            if sharedLayoutManager.extraLineFragmentTextContainer === sharedTextContainer {
                lines += 1
            }
            result = CGSize(
                width: min(clampedWidth, ceil(maxLineWidth)),
                height: CGFloat(max(1, lines)) * lineHeight
            )
        }
        sizeCache.setObject(NSValue(size: result), forKey: cacheKey)
        return result
    }

    // Unified adaptive semantic colors aligned with Mudsnote's window palette.
    static var background: NSColor { LibraryNotesPalette.editorBackground }
    static var primaryText: NSColor { .labelColor }
    static var secondaryText: NSColor { .secondaryLabelColor }
    static var tertiaryText: NSColor { .tertiaryLabelColor }
    static var guideLine: NSColor { NSColor.separatorColor.withAlphaComponent(0.55) }
    static var branchLine: NSColor { NSColor.separatorColor.withAlphaComponent(0.9) }
    static var rootFill: NSColor { .labelColor }
    static var rootText: NSColor { LibraryNotesPalette.editorBackground }
    static var topicFill: NSColor { LibraryNotesPalette.cardBackground }
    static var topicBorder: NSColor { NSColor.separatorColor.withAlphaComponent(0.65) }
    static var hoverFill: NSColor { LibraryNotesPalette.hoverBackground }
    static var selectionFill: NSColor { LibraryNotesPalette.selectionBackground }
    static var accentStroke: NSColor { .controlAccentColor }
    static var bulletDot: NSColor { NSColor.secondaryLabelColor.withAlphaComponent(0.75) }
}
