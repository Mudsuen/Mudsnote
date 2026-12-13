import SwiftUI
import UIKit
import WidgetKit

struct QuickCaptureWidget: Widget {
    private let kind = "MudsnoteQuickCaptureWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuickCaptureProvider()) { entry in
            QuickCaptureWidgetView(entry: entry)
                .containerBackground(MnoteWidgetStyle.canvas, for: .widget)
                .widgetURL(CaptureWidgetRoute.text.url)
        }
        .configurationDisplayName("Mnote Capture")
        .description("Open Mnote for text, audio, or image capture.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct MudsnoteActionsWidget: Widget {
    private let kind = "MudsnoteActionsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuickCaptureProvider()) { entry in
            MudsnoteActionsWidgetView(entry: entry)
                .containerBackground(MnoteWidgetStyle.canvas, for: .widget)
        }
        .configurationDisplayName("Mnote Actions")
        .description("Search notes, capture speech, or start a quick note.")
        .supportedFamilies([.systemMedium])
    }
}

private struct QuickCaptureEntry: TimelineEntry {
    let date: Date
    let latestTitle: String?
    let pendingSyncCount: Int
    let totalNoteCount: Int
}

private struct WidgetSharedSummary: Decodable {
    let totalNoteCount: Int
    let pinnedTitles: [String]
    let recentTitles: [String]
    let pendingSyncCount: Int

    static func load() -> WidgetSharedSummary? {
        guard let defaults = UserDefaults(suiteName: "group.app.mudsnote.companion"),
              let data = defaults.data(forKey: "mudsnote.widget.sharedSnapshot.v1") else {
            return nil
        }
        return try? JSONDecoder().decode(WidgetSharedSummary.self, from: data)
    }
}

private struct QuickCaptureProvider: TimelineProvider {
    private func makeEntry(date: Date = .now) -> QuickCaptureEntry {
        let summary = WidgetSharedSummary.load()
        let headline = summary?.pinnedTitles.first ?? summary?.recentTitles.first
        return QuickCaptureEntry(
            date: date,
            latestTitle: headline,
            pendingSyncCount: summary?.pendingSyncCount ?? 0,
            totalNoteCount: summary?.totalNoteCount ?? 0
        )
    }

    func placeholder(in context: Context) -> QuickCaptureEntry {
        QuickCaptureEntry(date: .now, latestTitle: nil, pendingSyncCount: 0, totalNoteCount: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping (QuickCaptureEntry) -> Void) {
        completion(makeEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickCaptureEntry>) -> Void) {
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now.addingTimeInterval(1800)
        completion(Timeline(entries: [makeEntry()], policy: .after(nextRefresh)))
    }
}

private struct QuickCaptureWidgetView: View {
    let entry: QuickCaptureEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            Image(systemName: "square.and.pencil")
                .font(.system(size: 22, weight: .semibold))
                .widgetAccentable()
        default:
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MnoteWidgetStyle.meta)
                    Text("Mnote")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MnoteWidgetStyle.muted)
                    Spacer(minLength: 0)
                    if entry.totalNoteCount > 0 {
                        Text("\(entry.totalNoteCount)")
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(MnoteWidgetStyle.meta)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(MnoteWidgetStyle.slabForeground)
                    .frame(width: 48, height: 48)
                    .background(MnoteWidgetStyle.slab, in: Circle())
                    .widgetAccentable()
                Spacer(minLength: 8)
                Text("Quick Note")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(MnoteWidgetStyle.ink)
                if entry.pendingSyncCount > 0 {
                    Text("\(entry.pendingSyncCount) pending sync")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(MnoteWidgetStyle.muted)
                        .lineLimit(1)
                } else if let latestTitle = entry.latestTitle, !latestTitle.isEmpty {
                    Text(latestTitle)
                        .font(.caption2)
                        .foregroundStyle(MnoteWidgetStyle.muted)
                        .lineLimit(1)
                } else {
                    Text("Capture an idea")
                        .font(.caption2)
                        .foregroundStyle(MnoteWidgetStyle.meta)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

private struct MudsnoteActionsWidgetView: View {
    let entry: QuickCaptureEntry

    var body: some View {
        VStack(spacing: 10) {
            Link(destination: CaptureWidgetRoute.search.url) {
                HStack(spacing: 11) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(MnoteWidgetStyle.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Search Notes")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(MnoteWidgetStyle.ink)
                        Text("Find anything in Mnote")
                            .font(.caption2)
                            .foregroundStyle(MnoteWidgetStyle.meta)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(MnoteWidgetStyle.meta)
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    MnoteWidgetStyle.card,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(MnoteWidgetStyle.line, lineWidth: 1)
                }
            }
            .buttonStyle(WidgetPlainButtonStyle())

            HStack(spacing: 10) {
                MudsnoteActionLink(
                    route: .audio,
                    title: "Voice input",
                    systemImage: "waveform",
                    isPrimary: false
                )
                MudsnoteActionLink(
                    route: .text,
                    title: "Quick Note",
                    systemImage: "square.and.pencil",
                    isPrimary: true
                )
            }
        }
    }
}

private enum CaptureWidgetRoute {
    case search
    case text
    case audio

    var url: URL {
        switch self {
        case .search:
            return URL(string: "mudsnote://search")!
        case .text:
            return URL(string: "mudsnote://capture?mode=text")!
        case .audio:
            return URL(string: "mudsnote://capture?mode=audio")!
        }
    }
}

private struct MudsnoteActionLink: View {
    var route: CaptureWidgetRoute
    var title: LocalizedStringKey
    var systemImage: String
    var isPrimary: Bool

    var body: some View {
        Link(destination: route.url) {
            HStack(spacing: 9) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(
                        isPrimary ? MnoteWidgetStyle.slabForeground : MnoteWidgetStyle.ink
                    )
                    .frame(width: 32, height: 32)
                    .background(
                        isPrimary ? MnoteWidgetStyle.slab : MnoteWidgetStyle.wash,
                        in: Circle()
                    )
                    .widgetAccentable()
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(MnoteWidgetStyle.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                MnoteWidgetStyle.card,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(MnoteWidgetStyle.line, lineWidth: 1)
            }
        }
        .buttonStyle(WidgetPlainButtonStyle())
    }
}

private enum MnoteWidgetStyle {
    static let canvas = adaptive(light: 0xF7F7F6, dark: 0x0A0A0A)
    static let card = adaptive(light: 0xFFFFFF, dark: 0x161616)
    static let wash = adaptive(light: 0x17181A, dark: 0xEAECEF, lightAlpha: 0.06, darkAlpha: 0.09)
    static let line = adaptive(light: 0x17181A, dark: 0xEAECEF, lightAlpha: 0.08, darkAlpha: 0.09)
    static let ink = adaptive(light: 0x17181A, dark: 0xEAECEF)
    static let muted = adaptive(light: 0x52565E, dark: 0xAEB3BC)
    static let meta = adaptive(light: 0x6B7078, dark: 0x9096A0)
    static let slab = adaptive(light: 0x17181A, dark: 0xEAECEF)
    static let slabForeground = adaptive(light: 0xFFFFFF, dark: 0x0A0A0A)

    private static func adaptive(
        light: UInt32,
        dark: UInt32,
        lightAlpha: CGFloat = 1,
        darkAlpha: CGFloat = 1
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            let alpha = traits.userInterfaceStyle == .dark ? darkAlpha : lightAlpha
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha
            )
        })
    }
}

private struct WidgetPlainButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
