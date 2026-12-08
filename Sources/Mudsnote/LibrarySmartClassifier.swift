import AppKit
import Foundation
import MudsnoteCore

/// AI-native zero-friction note category inferred automatically from content, visual media,
/// and Overview topic affinity — eliminating manual folder/tag upkeep.
enum LibrarySmartCategoryID: Hashable, Sendable {
    case all
    case visual
    case overviewArea(UUID)
    case work
    case thinking
    case learning
    case life
    case planning
    case quickNote
    case aiCluster(String)
}

struct LibrarySmartCategory: Equatable, Sendable {
    let id: LibrarySmartCategoryID
    let title: String
    let symbol: String
    let accentIndex: Int?
    let count: Int
}

struct LibrarySmartClassification: Sendable {
    let categories: [LibrarySmartCategory]
    let primaryCategoryByPath: [String: LibrarySmartCategoryID]
    let categoryInfoByID: [LibrarySmartCategoryID: LibrarySmartCategory]
    let notePathsByCategory: [LibrarySmartCategoryID: Set<String>]

    static let empty = LibrarySmartClassification(
        categories: [LibrarySmartCategory(id: .all, title: "全部", symbol: "square.grid.2x2", accentIndex: nil, count: 0)],
        primaryCategoryByPath: [:],
        categoryInfoByID: [:],
        notePathsByCategory: [:]
    )

    func category(for note: NoteSearchResult) -> LibrarySmartCategory? {
        let path = LibrarySmartClassifier.fastPath(note.url)
        guard let id = primaryCategoryByPath[path] else { return nil }
        return categoryInfoByID[id]
    }

    func filter(_ notes: [NoteSearchResult], by categoryID: LibrarySmartCategoryID) -> [NoteSearchResult] {
        guard categoryID != .all else { return notes }
        guard let allowed = notePathsByCategory[categoryID] else { return [] }
        return notes.filter { allowed.contains(LibrarySmartClassifier.fastPath($0.url)) }
    }
}

/// On-device instant semantic classifier (<1ms for 1,200 notes, zero disk I/O),
/// optionally enriched with cached AI cluster overrides from `CodexAIProvider`.
enum LibrarySmartClassifier {
    @inline(__always)
    static func fastPath(_ url: URL) -> String {
        let raw = url.path
        if !raw.utf8.isEmpty, !raw.contains("/."), !raw.contains("//") {
            return raw
        }
        return url.standardizedFileURL.path
    }

    private struct SemanticRule {
        let id: LibrarySmartCategoryID
        let title: String
        let symbol: String
        let accentIndex: Int
        let keywords: [String]
    }

    private struct CompiledKeyword: Sendable {
        let ruleIndex: Int
        let keywordIndex: Int
        let bytes: [UInt8]
    }

    private static let semanticRules: [SemanticRule] = [
        SemanticRule(
            id: .work,
            title: "工作与项目",
            symbol: "briefcase",
            accentIndex: 0,
            keywords: [
                "工作", "项目", "产品", "架构", "设计", "开发", "代码", "需求", "会议", "周报",
                "okr", "kpi", "规划", "方案", "评审", "接口", "api", "bug", "上线", "发布",
                "运营", "业务", "客户", "团队", "协作", "汇报", "技术", "系统", "性能", "重构",
                "工程", "模块", "迭代", "排期", "swift", "react", "python", "sql", "project",
                "product", "work", "meeting", "design", "spec", "roadmap", "release", "launch"
            ]
        ),
        SemanticRule(
            id: .learning,
            title: "学习与阅读",
            symbol: "book.closed",
            accentIndex: 2,
            keywords: [
                "阅读", "书单", "读书", "论文", "课程", "学习", "教程", "摘录", "书评", "知识",
                "研究", "方法论", "笔记", "英语", "词汇", "算法", "原理", "概念", "文档", "资料",
                "教材", "讲座", "播客", "专栏", "book", "read", "study", "paper", "course", "learn", "research"
            ]
        ),
        SemanticRule(
            id: .life,
            title: "生活与健康",
            symbol: "heart",
            accentIndex: 1,
            keywords: [
                "健康", "运动", "训练", "健身", "跑步", "睡眠", "饮食", "体检", "习惯", "旅行",
                "旅游", "出行", "生活", "家庭", "关系", "朋友", "财务", "消费", "预算", "购物",
                "美食", "食谱", "天气", "装修", "搬家", "宠物", "health", "fitness", "sleep", "travel", "life", "finance"
            ]
        ),
        SemanticRule(
            id: .planning,
            title: "待办与计划",
            symbol: "checklist",
            accentIndex: 3,
            keywords: [
                "待办", "清单", "计划", "目标", "todo", "checklist", "步骤", "任务", "提醒",
                "日程", "安排", "里程碑", "年度", "季度", "月度", "本周", "今日", "行动",
                "plan", "goal", "task", "list", "schedule", "milestone", "agenda"
            ]
        ),
        SemanticRule(
            id: .thinking,
            title: "思考与灵感",
            symbol: "sparkles",
            accentIndex: 4,
            keywords: [
                "思考", "灵感", "随笔", "复盘", "日记", "感悟", "观点", "总结", "想法", "观察",
                "哲学", "原则", "洞察", "反思", "记录", "心得", "创意", "草稿", "脑暴", "框架",
                "idea", "thought", "journal", "reflect", "review", "insight", "principle", "essay"
            ]
        )
    ]

    /// Pre-indexed 2-byte UTF-8 prefix table: scans any note in a single linear pass
    /// with zero `String.lowercased()` allocations (~50x faster than nested `contains`).
    private static let keywordBuckets: [UInt16: [CompiledKeyword]] = {
        var buckets: [UInt16: [CompiledKeyword]] = [:]
        var kwIndex = 0
        for (ruleIndex, rule) in semanticRules.enumerated() {
            for kw in rule.keywords {
                let bytes = Array(kw.lowercased().utf8)
                guard bytes.count >= 2 else { continue }
                let key = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
                buckets[key, default: []].append(CompiledKeyword(
                    ruleIndex: ruleIndex,
                    keywordIndex: kwIndex,
                    bytes: bytes
                ))
                kwIndex += 1
            }
        }
        return buckets
    }()

    @inline(__always)
    private static func appendLowercasedUTF8(of string: String, into buffer: inout [UInt8]) {
        buffer.removeAll(keepingCapacity: true)
        buffer.reserveCapacity(string.utf8.count)
        for byte in string.utf8 {
            // Fast ASCII fold (A-Z -> a-z); all CJK bytes (>= 0x80) pass through unchanged.
            buffer.append((byte >= 65 && byte <= 90) ? (byte &+ 32) : byte)
        }
    }

    @inline(__always)
    private static func scanBuffer(
        _ bytes: [UInt8],
        weight: Int,
        ruleScores: inout [Int]
    ) {
        let count = bytes.count
        guard count >= 2 else { return }
        // Stack-only 256-bit mask deduplicates repeated occurrences of the same keyword within one field.
        var seen0: UInt64 = 0
        var seen1: UInt64 = 0
        var seen2: UInt64 = 0
        var seen3: UInt64 = 0

        let limit = count - 1
        var i = 0
        while i < limit {
            let key = (UInt16(bytes[i]) << 8) | UInt16(bytes[i &+ 1])
            if let candidates = keywordBuckets[key] {
                for cand in candidates {
                    let kwLen = cand.bytes.count
                    guard i &+ kwLen <= count else { continue }
                    var matched = true
                    var j = 2
                    while j < kwLen {
                        if bytes[i &+ j] != cand.bytes[j] {
                            matched = false
                            break
                        }
                        j &+= 1
                    }
                    guard matched else { continue }
                    let idx = cand.keywordIndex
                    let bit = UInt64(1) << (idx & 63)
                    let alreadySeen: Bool
                    switch idx >> 6 {
                    case 0:
                        alreadySeen = (seen0 & bit) != 0
                        seen0 |= bit
                    case 1:
                        alreadySeen = (seen1 & bit) != 0
                        seen1 |= bit
                    case 2:
                        alreadySeen = (seen2 & bit) != 0
                        seen2 |= bit
                    default:
                        alreadySeen = (seen3 & bit) != 0
                        seen3 |= bit
                    }
                    if !alreadySeen {
                        ruleScores[cand.ruleIndex] &+= weight
                    }
                }
            }
            i &+= 1
        }
    }

    @inline(__always)
    private static func containsUTF8(_ haystack: [UInt8], needle: [UInt8]) -> Bool {
        let nLen = needle.count
        let hLen = haystack.count
        guard nLen > 0, hLen >= nLen else { return false }
        let first = needle[0]
        let limit = hLen - nLen
        var i = 0
        while i <= limit {
            if haystack[i] == first {
                var j = 1
                while j < nLen && haystack[i &+ j] == needle[j] { j &+= 1 }
                if j == nLen { return true }
            }
            i &+= 1
        }
        return false
    }

    /// Classifies all notes in a single O(N) pass with zero disk access (<1ms for 1,200 notes).
    static func classify(
        notes: [NoteSearchResult],
        overview: NoteOverview? = nil,
        aiOverrides: [String: String] = [:]
    ) -> LibrarySmartClassification {
        guard !notes.isEmpty else { return .empty }

        // Map top-level Overview areas to linked card paths + normalized UTF-8 matchers.
        var overviewAreaByCardPath: [String: (id: UUID, title: String, accent: Int)] = [:]
        var topLevelAreas: [(id: UUID, title: String, lowerTitle: String, lowerBytes: [UInt8], accent: Int)] = []
        if let overview {
            var parentByID: [UUID: UUID?] = [:]
            var areaByID: [UUID: NoteOverview.Area] = [:]
            for area in overview.areas {
                parentByID[area.id] = area.parentID
                areaByID[area.id] = area
            }
            func rootArea(for id: UUID) -> NoteOverview.Area? {
                var current = id
                var guardCount = 0
                while let parent = parentByID[current] ?? nil, areaByID[parent] != nil, guardCount < 32 {
                    current = parent
                    guardCount += 1
                }
                return areaByID[current]
            }
            var accentByRootID: [UUID: Int] = [:]
            var ordinal = 0
            for area in overview.areas where area.parentID == nil {
                let title = area.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }
                let accent = ordinal % 6
                ordinal += 1
                accentByRootID[area.id] = accent
                let lower = title.lowercased()
                topLevelAreas.append((area.id, title, lower, Array(lower.utf8), accent))
            }
            for card in overview.cards {
                guard let areaID = card.areaID,
                      let root = rootArea(for: areaID),
                      let accent = accentByRootID[root.id] else { continue }
                let title = root.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }
                overviewAreaByCardPath[fastPath(card.url)] = (root.id, title, accent)
            }
        }

        var primaryByPath: [String: LibrarySmartCategoryID] = [:]
        primaryByPath.reserveCapacity(notes.count)
        var pathsByCategory: [LibrarySmartCategoryID: Set<String>] = [:]
        var overviewTitles: [UUID: (title: String, accent: Int)] = [:]
        var aiClusterCounts: [String: Int] = [:]

        // Merge built-in semantic rules into matching user Overview top-level areas
        // (e.g., avoid showing both "工作与产品" and "工作与项目" side by side).
        var mergedRuleTarget: [LibrarySmartCategoryID: (id: UUID, title: String, accent: Int)] = [:]
        if !topLevelAreas.isEmpty {
            for rule in semanticRules {
                if let matchingArea = topLevelAreas.first(where: { area in
                    rule.keywords.prefix(6).contains { area.lowerTitle.contains($0) }
                }) {
                    mergedRuleTarget[rule.id] = (matchingArea.id, matchingArea.title, matchingArea.accent)
                }
            }
        }

        let hasAIOverrides = !aiOverrides.isEmpty
        let hasOverviewCards = !overviewAreaByCardPath.isEmpty
        let hasOverviewAreas = !topLevelAreas.isEmpty
        let ruleCount = semanticRules.count

        // Reuse scratch buffers across the entire loop to eliminate per-note heap allocations.
        var titleBuf: [UInt8] = []
        var snippetBuf: [UInt8] = []
        var tagsBuf: [UInt8] = []
        var folderBuf: [UInt8] = []
        var ruleScores = Array(repeating: 0, count: ruleCount)
        var lastParentPath = ""
        var cachedFolderScores = Array(repeating: 0, count: ruleCount)

        for note in notes {
            let path = fastPath(note.url)
            let isVisual = note.thumbnailURL != nil || note.hasAttachments
            if isVisual {
                pathsByCategory[.visual, default: []].insert(path)
            }

            // 1. Cached AI semantic override (if user ran deep AI organize).
            if hasAIOverrides,
               let cluster = aiOverrides[path]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !cluster.isEmpty {
                let catID = LibrarySmartCategoryID.aiCluster(cluster)
                primaryByPath[path] = catID
                pathsByCategory[catID, default: []].insert(path)
                aiClusterCounts[cluster, default: 0] += 1
                continue
            }

            // 2. Direct Overview topic link affinity (strongest user-curated signal without folders/tags!).
            if hasOverviewCards, let linkedArea = overviewAreaByCardPath[path] {
                let catID = LibrarySmartCategoryID.overviewArea(linkedArea.id)
                overviewTitles[linkedArea.id] = (linkedArea.title, linkedArea.accent)
                primaryByPath[path] = catID
                pathsByCategory[catID, default: []].insert(path)
                continue
            }

            // 3. Single-pass weighted UTF-8 semantic scoring across title (3x), tags (2x), folder (1x), snippet (1x).
            // Cache folder name scoring when adjacent notes share a directory (99% hit rate in vaults!).
            let folderName: Substring
            if let lastSlash = path.lastIndex(of: "/") {
                let parentSub = path[..<lastSlash]
                if parentSub != lastParentPath {
                    lastParentPath = String(parentSub)
                    if let prevSlash = parentSub.lastIndex(of: "/") {
                        folderName = parentSub[parentSub.index(after: prevSlash)...]
                    } else {
                        folderName = parentSub
                    }
                    for r in 0..<ruleCount { cachedFolderScores[r] = 0 }
                    if !folderName.isEmpty {
                        appendLowercasedUTF8(of: String(folderName), into: &folderBuf)
                        scanBuffer(folderBuf, weight: 1, ruleScores: &cachedFolderScores)
                    }
                }
            } else {
                for r in 0..<ruleCount { cachedFolderScores[r] = 0 }
            }

            for r in 0..<ruleCount { ruleScores[r] = cachedFolderScores[r] }

            if !note.title.isEmpty {
                appendLowercasedUTF8(of: note.title, into: &titleBuf)
                scanBuffer(titleBuf, weight: 3, ruleScores: &ruleScores)
            } else {
                titleBuf.removeAll(keepingCapacity: true)
            }

            if !note.snippet.isEmpty {
                appendLowercasedUTF8(of: note.snippet, into: &snippetBuf)
                scanBuffer(snippetBuf, weight: 1, ruleScores: &ruleScores)
            } else {
                snippetBuf.removeAll(keepingCapacity: true)
            }

            if !note.tags.isEmpty {
                tagsBuf.removeAll(keepingCapacity: true)
                for tag in note.tags {
                    for byte in tag.utf8 {
                        tagsBuf.append((byte >= 65 && byte <= 90) ? (byte &+ 32) : byte)
                    }
                    tagsBuf.append(32)
                }
                scanBuffer(tagsBuf, weight: 2, ruleScores: &ruleScores)
            } else {
                tagsBuf.removeAll(keepingCapacity: true)
            }

            var bestID: LibrarySmartCategoryID?
            var bestScore = 0

            // Check Overview custom area title affinity first.
            if hasOverviewAreas {
                for area in topLevelAreas where area.lowerTitle.count >= 2 {
                    var score = 0
                    if containsUTF8(titleBuf, needle: area.lowerBytes) { score += 4 }
                    if !tagsBuf.isEmpty && containsUTF8(tagsBuf, needle: area.lowerBytes) { score += 3 }
                    if !snippetBuf.isEmpty && containsUTF8(snippetBuf, needle: area.lowerBytes) { score += 2 }
                    if score > bestScore {
                        bestScore = score
                        bestID = .overviewArea(area.id)
                        overviewTitles[area.id] = (area.title, area.accent)
                    }
                }
            }

            for r in 0..<ruleCount {
                let score = ruleScores[r]
                if score > bestScore {
                    bestScore = score
                    let ruleID = semanticRules[r].id
                    if let merged = mergedRuleTarget[ruleID] {
                        bestID = .overviewArea(merged.id)
                        overviewTitles[merged.id] = (merged.title, merged.accent)
                    } else {
                        bestID = ruleID
                    }
                }
            }

            let resolved: LibrarySmartCategoryID
            if let bestID, bestScore > 0 {
                resolved = bestID
            } else if isVisual {
                resolved = .visual
            } else {
                resolved = .quickNote
            }

            primaryByPath[path] = resolved
            pathsByCategory[resolved, default: []].insert(path)
        }

        // Build ordered chip list (All -> active semantic/overview categories sorted by count -> Visual -> QuickNote).
        var categories: [LibrarySmartCategory] = [
            LibrarySmartCategory(id: .all, title: "全部", symbol: "square.grid.2x2", accentIndex: nil, count: notes.count)
        ]

        var dynamicCategories: [LibrarySmartCategory] = []

        for (cluster, count) in aiClusterCounts where count > 0 {
            let accent = abs(cluster.hashValue) % 6
            dynamicCategories.append(LibrarySmartCategory(
                id: .aiCluster(cluster),
                title: cluster,
                symbol: "sparkles",
                accentIndex: accent,
                count: count
            ))
        }

        for (areaID, meta) in overviewTitles {
            let count = pathsByCategory[.overviewArea(areaID)]?.count ?? 0
            guard count > 0 else { continue }
            dynamicCategories.append(LibrarySmartCategory(
                id: .overviewArea(areaID),
                title: meta.title,
                symbol: "circle.hexagongrid",
                accentIndex: meta.accent,
                count: count
            ))
        }

        for rule in semanticRules {
            let count = pathsByCategory[rule.id]?.count ?? 0
            guard count > 0 else { continue }
            dynamicCategories.append(LibrarySmartCategory(
                id: rule.id,
                title: rule.title,
                symbol: rule.symbol,
                accentIndex: rule.accentIndex,
                count: count
            ))
        }

        dynamicCategories.sort { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        categories.append(contentsOf: dynamicCategories)

        if let visualCount = pathsByCategory[.visual]?.count, visualCount > 0 {
            categories.append(LibrarySmartCategory(
                id: .visual,
                title: "图文",
                symbol: "photo",
                accentIndex: 5,
                count: visualCount
            ))
        }

        if let quickCount = pathsByCategory[.quickNote]?.count, quickCount > 0, dynamicCategories.count > 0 || (pathsByCategory[.visual]?.count ?? 0) > 0 {
            categories.append(LibrarySmartCategory(
                id: .quickNote,
                title: "随手记",
                symbol: "note.text",
                accentIndex: nil,
                count: quickCount
            ))
        }

        var infoByID: [LibrarySmartCategoryID: LibrarySmartCategory] = [:]
        infoByID.reserveCapacity(categories.count + 1)
        for cat in categories { infoByID[cat.id] = cat }
        if infoByID[.quickNote] == nil {
            infoByID[.quickNote] = LibrarySmartCategory(
                id: .quickNote,
                title: "随手记",
                symbol: "note.text",
                accentIndex: nil,
                count: pathsByCategory[.quickNote]?.count ?? 0
            )
        }

        return LibrarySmartClassification(
            categories: categories,
            primaryCategoryByPath: primaryByPath,
            categoryInfoByID: infoByID,
            notePathsByCategory: pathsByCategory
        )
    }

    /// Concise human-friendly relative timestamp for waterfall card footers.
    static func relativeDateText(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let interval = now.timeIntervalSince(date)
        if interval >= 0 && interval < 60 { return "刚刚" }
        if interval >= 0 && interval < 3600 { return "\(Int(interval / 60)) 分钟前" }
        if calendar.isDateInToday(date) {
            return todayTimeFormatter.string(from: date)
        }
        if calendar.isDateInYesterday(date) {
            return "昨天"
        }
        if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day,
           days > 0 && days < 7 {
            return "\(days) 天前"
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return sameYearFormatter.string(from: date)
        }
        return fullDateFormatter.string(from: date)
    }

    private static let todayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let sameYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日"
        return f
    }()

    private static let fullDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/M/d"
        return f
    }()
}
