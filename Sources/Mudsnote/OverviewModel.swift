import AppKit
import CoreText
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
    var descendantCounts: [OverviewNodeID: Int] = [:]
    /// Maps each node under `.root` to its top-level branch color index (0..<6), or `nil` for `.root`/`.unassigned`.
    var branchAccentIndex: [OverviewNodeID: Int] = [:]

    init(_ state: NoteOverview, excludingCardIDs: Set<UUID> = []) {
        let totalExpected = state.areas.count + max(0, state.cards.count - excludingCardIDs.count) + 2
        children.reserveCapacity(max(16, state.areas.count + 2))
        parents.reserveCapacity(totalExpected)
        directChildCounts.reserveCapacity(max(16, state.areas.count + 2))
        descendantCounts.reserveCapacity(max(16, state.areas.count + 2))
        branchAccentIndex.reserveCapacity(totalExpected)

        var areaIDs = Set<UUID>()
        areaIDs.reserveCapacity(state.areas.count)
        for area in state.areas { areaIDs.insert(area.id) }

        var areasByParent: [UUID?: [NoteOverview.Area]] = [:]
        areasByParent.reserveCapacity(state.areas.count)
        for area in state.areas {
            areasByParent[area.parentID, default: []].append(area)
        }

        var visited = Set<UUID>()
        visited.reserveCapacity(state.areas.count)

        func append(_ area: NoteOverview.Area, to parent: OverviewNodeID, accentIndex: Int) {
            guard visited.insert(area.id).inserted else { return }
            let node = OverviewNodeID.area(area.id)
            children[parent, default: []].append(node)
            parents[node] = parent
            branchAccentIndex[node] = accentIndex
            if let subAreas = areasByParent[area.id] {
                for child in subAreas {
                    append(child, to: node, accentIndex: accentIndex)
                }
            }
        }

        var rootAreaOrdinal = 0
        for area in state.areas where area.parentID == nil || !areaIDs.contains(area.parentID!) || area.parentID == area.id {
            let accent = rootAreaOrdinal % OverviewMetrics.branchAccentCount
            rootAreaOrdinal += 1
            append(area, to: .root, accentIndex: accent)
        }
        // Keep orphaned/cyclic imported metadata reachable without changing it.
        for area in state.areas where !visited.contains(area.id) {
            let accent = rootAreaOrdinal % OverviewMetrics.branchAccentCount
            rootAreaOrdinal += 1
            append(area, to: .root, accentIndex: accent)
        }

        for card in state.cards where !excludingCardIDs.contains(card.id) {
            let parent: OverviewNodeID
            if let areaID = card.areaID, areaIDs.contains(areaID) {
                parent = .area(areaID)
            } else {
                parent = .unassigned
            }
            if parent == .unassigned, parents[.unassigned] == nil {
                children[.root, default: []].append(.unassigned)
                parents[.unassigned] = .root
            }
            let node = OverviewNodeID.card(card.id)
            children[parent, default: []].append(node)
            parents[node] = parent
            if let accent = branchAccentIndex[parent] {
                branchAccentIndex[node] = accent
            }
        }

        for (node, list) in children {
            directChildCounts[node] = list.count
        }

        // Iterative post-order pass for O(N) descendantCounts without recursion limit risks.
        var order: [OverviewNodeID] = [.root]
        order.reserveCapacity(totalExpected)
        var cursor = 0
        while cursor < order.count {
            let current = order[cursor]
            cursor += 1
            if let list = children[current] {
                order.append(contentsOf: list)
            }
        }
        for node in order.reversed() {
            guard let list = children[node], !list.isEmpty else {
                descendantCounts[node] = 0
                continue
            }
            var total = list.count
            for child in list {
                total += descendantCounts[child, default: 0]
            }
            descendantCounts[node] = total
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

    func subtreeStats(for root: OverviewNodeID) -> (topics: Int, notes: Int) {
        var topics = 0
        var notes = 0
        var stack = children[root] ?? []
        while let current = stack.popLast() {
            if current.isCard {
                notes += 1
            } else if current.isArea {
                topics += 1
            }
            if let next = children[current], !next.isEmpty {
                stack.append(contentsOf: next)
            }
        }
        return (topics, notes)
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

    init(
        _ state: NoteOverview,
        notesByPath: [String: NoteSearchResult] = [:],
        hasVaultLookup: Bool? = nil,
        missingCardIDsOverride: Set<UUID>? = nil
    ) {
        self.state = state
        areas = Dictionary(state.areas.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        cards = Dictionary(state.cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var titles: [UUID: String] = [:]
        titles.reserveCapacity(state.cards.count)
        let shouldCheckDisk = missingCardIDsOverride == nil && (hasVaultLookup ?? !notesByPath.isEmpty)
        var missing = missingCardIDsOverride ?? Set<UUID>()
        for card in state.cards {
            let path = LibrarySmartClassifier.fastPath(card.url)
            if let note = notesByPath[path] ?? notesByPath[card.url.path] {
                titles[card.id] = Self.displayTitle(note.title, fallback: card.url.deletingPathExtension().lastPathComponent)
            } else {
                titles[card.id] = card.url.deletingPathExtension().lastPathComponent
                if shouldCheckDisk && !FileManager.default.fileExists(atPath: path) {
                    missing.insert(card.id)
                }
            }
        }
        cardTitles = titles
        missingCardIDs = missing
        tree = OverviewTree(state, excludingCardIDs: missing)
    }

    @inline(__always)
    static func displayTitle(_ title: String?, fallback: String) -> String {
        guard let title, !title.isEmpty else { return fallback }
        for b in title.utf8 {
            if b != 0x20 && b != 0x09 && b != 0x0A && b != 0x0D {
                return title
            }
        }
        return fallback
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

    func withMissingCardIDs(_ updatedMissing: Set<UUID>) -> OverviewContentIndex {
        OverviewContentIndex(
            state: state,
            tree: OverviewTree(state, excludingCardIDs: updatedMissing),
            areas: areas,
            cards: cards,
            cardTitles: cardTitles,
            missingCardIDs: updatedMissing
        )
    }

    private init(
        state: NoteOverview,
        tree: OverviewTree,
        areas: [UUID: NoteOverview.Area],
        cards: [UUID: NoteOverview.Card],
        cardTitles: [UUID: String],
        missingCardIDs: Set<UUID>
    ) {
        self.state = state
        self.tree = tree
        self.areas = areas
        self.cards = cards
        self.cardTitles = cardTitles
        self.missingCardIDs = missingCardIDs
    }
}

/// High-performance CoreText measurement, MudsUI v0.3.0 APCA calibrated color tokens,
/// cached paragraph styles, and pre-rasterized Retina tinted SF Symbols.
@MainActor
enum OverviewMetrics {
    // MARK: - Zero-Allocation Value-Type Measurement Cache (2-generation bounded)

    private struct MeasureKey: Hashable {
        let text: String
        let fontID: UInt8
        let lineHeightTenths: Int16
        let widthBucket: Int16
    }

    private struct ParagraphKey: Hashable {
        let lineHeightTenths: Int16
        let alignment: Int8
        let lineBreak: Int8
    }

    private struct SymbolKey: Hashable {
        let name: String
        let sizeTenths: Int16
        let weightHundredths: Int16
    }

    private struct TintedCGImageKey: Hashable {
        let name: String
        let sizeTenths: Int16
        let weightHundredths: Int16
        let tintTag: UInt8
        let isDark: Bool
        let scaleTenths: Int8
    }

    private static var activeSizeCache: [MeasureKey: CGSize] = {
        var dict: [MeasureKey: CGSize] = [:]
        dict.reserveCapacity(4096)
        return dict
    }()
    private static var previousSizeCache: [MeasureKey: CGSize] = [:]
    private static let maxSizeCacheGeneration = 8_192

    private static var paragraphCache: [ParagraphKey: NSParagraphStyle] = [:]
    private static var symbolCache: [SymbolKey: NSImage] = [:]
    private static var tintedCGImageCache: [TintedCGImageKey: CGImage] = [:]

    // MARK: - Typography Scale (Calibrated to MudsUI APCA Hierarchy)

    static let outlineRootTitleFont = NSFont.systemFont(ofSize: 26, weight: .semibold)
    static let outlinePrimaryTopicFont = NSFont.systemFont(ofSize: 15.5, weight: .medium)
    static let outlineTopicFont = NSFont.systemFont(ofSize: 14.5, weight: .regular)
    static let outlineDetailFont = NSFont.systemFont(ofSize: 12.5, weight: .regular)
    static let outlineMetaFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)

    static let mapRootFont = NSFont.systemFont(ofSize: 19, weight: .semibold)
    static let mapBranchFont = NSFont.systemFont(ofSize: 14.5, weight: .medium)
    static let mapLeafFont = NSFont.systemFont(ofSize: 13.5, weight: .regular)
    static let mapDetailFont = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let mapBadgeFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    static let mapMissingBadgeFont = NSFont.systemFont(ofSize: 10, weight: .medium)

    private static func fontID(for font: NSFont) -> UInt8 {
        if font === outlineRootTitleFont { return 1 }
        if font === outlinePrimaryTopicFont { return 2 }
        if font === outlineTopicFont { return 3 }
        if font === outlineDetailFont { return 4 }
        if font === mapRootFont { return 5 }
        if font === mapBranchFont { return 6 }
        if font === mapLeafFont { return 7 }
        if font === mapDetailFont { return 8 }
        if font === mapBadgeFont { return 9 }
        return UInt8(truncatingIfNeeded: font.hashValue)
    }

    static func symbol(_ name: String, pointSize: CGFloat, weight: NSFont.Weight = .regular) -> NSImage? {
        let key = SymbolKey(
            name: name,
            sizeTenths: Int16((pointSize * 10).rounded()),
            weightHundredths: Int16((weight.rawValue * 100).rounded())
        )
        if let cached = symbolCache[key] { return cached }
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: weight)) else {
            return nil
        }
        image.isTemplate = true
        symbolCache[key] = image
        return image
    }

    enum SymbolTintTag: UInt8 {
        case ink = 1
        case ink3 = 2
        case ink4 = 3
        case pick = 4
        case warning = 5
        case onSlab = 6
    }

    /// Pre-rasterized Retina tinted CGImage for zero-allocation, artifact-free CoreGraphics drawing.
    /// Completely eliminates `.sourceAtop` rectangle artifacts on opaque canvas backgrounds.
    static func tintedSymbolCGImage(
        _ name: String,
        pointSize: CGFloat,
        weight: NSFont.Weight = .regular,
        tintTag: SymbolTintTag,
        tintColor: NSColor,
        isDark: Bool,
        backingScale: CGFloat = 2.0
    ) -> CGImage? {
        let scale = max(1.0, min(3.0, backingScale))
        let key = TintedCGImageKey(
            name: name,
            sizeTenths: Int16((pointSize * 10).rounded()),
            weightHundredths: Int16((weight.rawValue * 100).rounded()),
            tintTag: tintTag.rawValue,
            isDark: isDark,
            scaleTenths: Int8((scale * 10).rounded())
        )
        if let cached = tintedCGImageCache[key] { return cached }

        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: weight)) else {
            return nil
        }
        let ptSize = base.size
        guard ptSize.width > 0, ptSize.height > 0 else { return nil }
        let pxW = max(1, Int(ceil(ptSize.width * scale)))
        let pxH = max(1, Int(ceil(ptSize.height * scale)))

        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.scaleBy(x: scale, y: scale)
        let drawRect = CGRect(origin: .zero, size: ptSize)
        var proposed = drawRect
        if let mask = base.cgImage(forProposedRect: &proposed, context: nil, hints: nil) {
            ctx.clip(to: drawRect, mask: mask)
            ctx.setFillColor(tintColor.cgColor)
            ctx.fill(drawRect)
        } else {
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx
            base.isTemplate = true
            base.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            tintColor.setFill()
            drawRect.fill(using: .sourceAtop)
            NSGraphicsContext.restoreGraphicsState()
        }

        guard let result = ctx.makeImage() else { return nil }
        if tintedCGImageCache.count > 256 {
            tintedCGImageCache.removeAll(keepingCapacity: true)
        }
        tintedCGImageCache[key] = result
        return result
    }

    static func paragraphStyle(
        lineHeight: CGFloat,
        alignment: NSTextAlignment = .left,
        lineBreakMode: NSLineBreakMode = .byWordWrapping
    ) -> NSParagraphStyle {
        let key = ParagraphKey(
            lineHeightTenths: Int16((lineHeight * 10).rounded()),
            alignment: Int8(alignment.rawValue),
            lineBreak: Int8(lineBreakMode.rawValue)
        )
        if let cached = paragraphCache[key] { return cached }
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        paragraph.lineBreakMode = lineBreakMode
        paragraph.alignment = alignment
        paragraphCache[key] = paragraph
        return paragraph
    }

    /// O(1) mathematical guarantee for Outline row height: if a single-line string's worst-case
    /// UTF-16 glyph upper bound fits strictly inside `maxWidth`, skip CoreText/AppKit measurement entirely.
    @inline(__always)
    static func definitelyFitsSingleLine(_ text: String, maxWidth: CGFloat, font: NSFont) -> Bool {
        guard !text.isEmpty else { return true }
        let conservativeMaxAdvance = font.pointSize * 1.15
        let upperBound = CGFloat(text.utf16.count) * conservativeMaxAdvance
        if upperBound > maxWidth { return false }
        for unit in text.utf16 {
            if unit == 0x0A || unit == 0x0D || unit == 0x2028 || unit == 0x2029 {
                return false
            }
        }
        return true
    }

    /// Fast CoreText-backed text measurement with 2-generation value-type cache (zero ObjC key allocations).
    static func measureText(
        _ text: String,
        maxWidth: CGFloat,
        font: NSFont,
        lineHeight: CGFloat
    ) -> CGSize {
        guard !text.isEmpty else { return .zero }
        let clampedWidth = max(1, floor(maxWidth))
        let widthBucket = Int16(clamping: Int((clampedWidth / 4).rounded()) * 4)
        let key = MeasureKey(
            text: text,
            fontID: fontID(for: font),
            lineHeightTenths: Int16(clamping: Int((lineHeight * 10).rounded())),
            widthBucket: widthBucket
        )
        if let hit = activeSizeCache[key] { return hit }
        if let hit = previousSizeCache[key] {
            activeSizeCache[key] = hit
            return hit
        }

        let hasNewline = text.utf16.contains { $0 == 0x0A || $0 == 0x0D }
        let result: CGSize

        if !hasNewline {
            let attr = NSAttributedString(string: text, attributes: [.font: font])
            let line = CTLineCreateWithAttributedString(attr)
            let singleLineWidth = ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
            if singleLineWidth <= clampedWidth {
                result = CGSize(width: singleLineWidth, height: lineHeight)
            } else {
                result = measureWrappedCoreText(text, maxWidth: clampedWidth, font: font, lineHeight: lineHeight)
            }
        } else {
            result = measureWrappedCoreText(text, maxWidth: clampedWidth, font: font, lineHeight: lineHeight)
        }

        if activeSizeCache.count >= maxSizeCacheGeneration {
            previousSizeCache = activeSizeCache
            activeSizeCache.removeAll(keepingCapacity: true)
        }
        activeSizeCache[key] = result
        return result
    }

    private static func measureWrappedCoreText(
        _ text: String,
        maxWidth: CGFloat,
        font: NSFont,
        lineHeight: CGFloat
    ) -> CGSize {
        let paragraph = paragraphStyle(lineHeight: lineHeight)
        let attr = NSAttributedString(
            string: text,
            attributes: [.font: font, .paragraphStyle: paragraph]
        )
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: maxWidth, height: 100_000), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
        let lines = CTFrameGetLines(frame) as NSArray
        var lineCount = lines.count
        var maxLineWidth: CGFloat = 0
        for case let line as CTLine in lines {
            let w = ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
            if w > maxLineWidth { maxLineWidth = w }
        }
        if text.hasSuffix("\n") || text.hasSuffix("\r") {
            lineCount += 1
        }
        return CGSize(
            width: min(maxWidth, max(1, maxLineWidth)),
            height: CGFloat(max(1, lineCount)) * lineHeight
        )
    }

    // MARK: - MudsUI v0.3.0 APCA Calibrated Color System

    private static func adaptive(
        light: UInt32,
        dark: UInt32,
        lightAlpha: CGFloat = 1,
        darkAlpha: CGFloat = 1
    ) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            let alpha = isDark ? darkAlpha : lightAlpha
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha
            )
        }
    }

    // Surfaces (bg -> surface2 -> card -> raised)
    static let background: NSColor = LibraryNotesPalette.editorBackground
    static let surface2: NSColor = adaptive(light: 0xF1F1F0, dark: 0x181818)
    static let topicFill: NSColor = LibraryNotesPalette.cardBackground
    static let raisedSurface: NSColor = adaptive(light: 0xFFFFFF, dark: 0x262626)

    // APCA Ink Ramp (Anti-halation dark #EAECEF; Lc>=60 reading floor #AEB3BC)
    static let primaryText: NSColor = adaptive(light: 0x17181A, dark: 0xEAECEF)
    static let controlActiveText: NSColor = adaptive(light: 0x3A3D42, dark: 0xC8CCD2)
    static let secondaryText: NSColor = adaptive(light: 0x52565E, dark: 0xAEB3BC)
    static let tertiaryText: NSColor = adaptive(light: 0x6B7078, dark: 0x9096A0)
    static let subtleText: NSColor = adaptive(light: 0x848992, dark: 0x737882)

    // Root Slab (Inverted Ink)
    static let rootFill: NSColor = adaptive(light: 0x17181A, dark: 0xEAECEF)
    static let rootText: NSColor = adaptive(light: 0xFFFFFF, dark: 0x0A0A0A)

    // Hairlines & Washes
    static let edge: NSColor = adaptive(light: 0x17181A, dark: 0xEAECEF, lightAlpha: 0.08, darkAlpha: 0.09)
    static let edgeStrong: NSColor = adaptive(light: 0x17181A, dark: 0xEAECEF, lightAlpha: 0.14, darkAlpha: 0.16)
    static let edgeHighlight: NSColor = adaptive(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.72, darkAlpha: 0.08)
    static let hoverFill: NSColor = adaptive(light: 0x17181A, dark: 0xEAECEF, lightAlpha: 0.05, darkAlpha: 0.07)
    static let selectionFill: NSColor = adaptive(light: 0x17181A, dark: 0xEAECEF, lightAlpha: 0.09, darkAlpha: 0.12)

    // Tree Guides, Connectors, & Dots
    static let guideLine: NSColor = adaptive(light: 0x17181A, dark: 0xEAECEF, lightAlpha: 0.10, darkAlpha: 0.12)
    static let branchLine: NSColor = adaptive(light: 0x17181A, dark: 0xEAECEF, lightAlpha: 0.22, darkAlpha: 0.24)
    static let topicBorder: NSColor = edge
    static let bulletDot: NSColor = adaptive(light: 0x6B7078, dark: 0x9096A0, lightAlpha: 0.80, darkAlpha: 0.85)

    // Semantic Tokens
    static let accentStroke: NSColor = adaptive(light: 0x0D99FF, dark: 0x3AA9FF)
    static let warningColor: NSColor = adaptive(light: 0xD9820B, dark: 0xF0AD29)
    static let warningWash: NSColor = adaptive(light: 0xE09A12, dark: 0xF0AD29, lightAlpha: 0.13, darkAlpha: 0.16)
    static let floatingShadow: NSColor = adaptive(light: 0x17181A, dark: 0x000000, lightAlpha: 0.12, darkAlpha: 0.50)

    // Calm Harmonized Branch Accent Dots & Subtle Connectors (6 tones)
    nonisolated static let branchAccentCount = 6
    static let branchAccents: [NSColor] = [
        adaptive(light: 0x3B82F6, dark: 0x60A5FA), // Slate Blue
        adaptive(light: 0x0D9488, dark: 0x2DD4BF), // Teal
        adaptive(light: 0x7C3AED, dark: 0xA78BFA), // Violet
        adaptive(light: 0xD97706, dark: 0xFBBF24), // Amber
        adaptive(light: 0xE11D48, dark: 0xFB7185), // Rose
        adaptive(light: 0x059669, dark: 0x34D399)  // Emerald
    ]

    static func branchAccent(for index: Int?) -> NSColor {
        guard let index, !branchAccents.isEmpty else { return branchLine }
        let safe = ((index % branchAccents.count) + branchAccents.count) % branchAccents.count
        return branchAccents[safe]
    }

    static func isDarkAppearance(_ appearance: NSAppearance?) -> Bool {
        (appearance ?? NSAppearance.currentDrawing()).bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}

/// Compact, zero-press-darkening hover icon button aligned with MudsUI Principle 5.
@MainActor
final class OverviewMicroIconButton: NSButton {
    var invoke: (() -> Void)?
    var cornerRadius: CGFloat = 6
    var activeFill: NSColor = OverviewMetrics.selectionFill
    var hoverFill: NSColor = OverviewMetrics.hoverFill
    var normalTint: NSColor = OverviewMetrics.tertiaryText
    var hoverTint: NSColor = OverviewMetrics.primaryText
    var isSelectedState = false {
        didSet {
            guard oldValue != isSelectedState else { return }
            updateTint()
            needsDisplay = true
        }
    }

    private var hoverArea: NSTrackingArea?
    private(set) var isPointerHovered = false

    init(symbol: String, pointSize: CGFloat = 11.5, weight: NSFont.Weight = .medium, label: String, action: @escaping () -> Void = {}) {
        self.invoke = action
        super.init(frame: .zero)
        title = ""
        isBordered = false
        bezelStyle = .shadowlessSquare
        setButtonType(.momentaryChange)
        (cell as? NSButtonCell)?.highlightsBy = []
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        focusRingType = .none
        image = OverviewMetrics.symbol(symbol, pointSize: pointSize, weight: weight)
        toolTip = label
        setAccessibilityLabel(label)
        target = self
        self.action = #selector(pressed)
        updateTint()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    override func highlight(_ flag: Bool) {}

    @objc private func pressed() { invoke?() }

    func updateTint() {
        let next = (isSelectedState || isPointerHovered) ? hoverTint : normalTint
        if contentTintColor != next { contentTintColor = next }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
        setHovered(LibraryPointerTracking.containsPointer(in: self))
    }

    override func mouseEntered(with event: NSEvent) {
        setHovered(LibraryPointerTracking.contains(self, event: event))
    }

    override func mouseExited(with event: NSEvent) {
        setHovered(false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTint()
        needsDisplay = true
    }

    func setHovered(_ hovered: Bool) {
        guard isPointerHovered != hovered else { return }
        isPointerHovered = hovered
        updateTint()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if isEnabled && (isSelectedState || isPointerHovered) {
            (isSelectedState ? activeFill : hoverFill).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: cornerRadius, yRadius: cornerRadius).fill()
        }
        super.draw(dirtyRect)
    }
}
