import SwiftUI

enum MudsnoteAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon.stars"
        }
    }
}

enum MudsnoteColors {
    // APCA-calibrated tokens aligned with MudsUI v0.3.0:
    // Light: bg #F7F7F6, sidebar #F1F1F0, ink #17181A, ink3 #52565E, edge 8%, wash 5%.
    // Dark:  bg #0A0A0A, sidebar #111111, ink #EAECEF, ink3 #AEB3BC, edge 9%, wash 7%.
    static let canvas = adaptive(light: 0xF7F7F6, dark: 0x0A0A0A)
    static let panel = adaptive(light: 0xF1F1F0, dark: 0x111111)
    /// Elevated matte paper surface for scrolling note cards (Light #FFFFFF on #F7F7F6, Dark #161616 on #0A0A0A).
    static let noteCard = adaptive(light: 0xFFFFFF, dark: 0x161616)
    static let card = adaptive(
        light: 0x17181A,
        dark: 0xEAECEF,
        lightAlpha: 0.05,
        darkAlpha: 0.07
    )
    static let well = adaptive(
        light: 0x17181A,
        dark: 0xEAECEF,
        lightAlpha: 0.05,
        darkAlpha: 0.07
    )
    static let line = adaptive(
        light: 0x17181A,
        dark: 0xEAECEF,
        lightAlpha: 0.08,
        darkAlpha: 0.09
    )
    static let text = adaptive(light: 0x17181A, dark: 0xEAECEF)
    static let muted = adaptive(light: 0x52565E, dark: 0xAEB3BC)
    /// APCA ink4 metadata tier for timestamps, folder labels, and subtle card chrome.
    static let meta = adaptive(light: 0x6B7078, dark: 0x9096A0)
    static let tagBackground = adaptive(
        light: 0x17181A,
        dark: 0xEAECEF,
        lightAlpha: 0.045,
        darkAlpha: 0.065
    )
    static let primary = adaptive(light: 0x17181A, dark: 0xEAECEF)
    static let primaryForeground = adaptive(light: 0xFFFFFF, dark: 0x0A0A0A)
    /// WCAG AA (>= 4.5:1) link tint in both Light (#9A6300 on light) and Dark (#E5BF52 on dark).
    static let linkAccentUIColor = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0xE5BF52) : UIColor(hex: 0x9A6300)
    }
    static let linkAccent = Color(uiColor: linkAccentUIColor)

    fileprivate static func adaptive(
        light: UInt32,
        dark: UInt32,
        lightAlpha: CGFloat = 1,
        darkAlpha: CGFloat = 1
    ) -> Color {
        Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(hex: dark).withAlphaComponent(darkAlpha)
            }
            return UIColor(hex: light).withAlphaComponent(lightAlpha)
        })
    }
}

enum NotesCloneColors {
    static let background = MudsnoteColors.canvas
    static let separator = MudsnoteColors.line
    /// Adaptive WCAG AA (>= 4.5:1) warm accent across Light (#9A6300) and Dark (#E5BF52).
    static let folderYellow = MudsnoteColors.linkAccent
    static let chip = MudsnoteColors.adaptive(light: 0xECEBE7, dark: 0x202020)
}

enum MudsnoteRadius {
    static let panel: CGFloat = 34
    static let card: CGFloat = 24
}

enum MudsnoteSpacing {
    static let safeHorizontal: CGFloat = 24
    static let tapTargetMin: CGFloat = 44
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension View {
    @ViewBuilder
    func mudsnoteGlassSurface<S: Shape>(
        in shape: S,
        tint: Color = MudsnoteColors.card.opacity(0.58)
    ) -> some View {
        if #available(iOS 26.0, *) {
            background(tint, in: shape)
                .glassEffect(.regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
                .background(tint, in: shape)
        }
    }
}

struct MudsnoteReaderSheetBackground: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(
                colors: [
                    MudsnoteColors.card.opacity(0.35),
                    MudsnoteColors.panel.opacity(0.96),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .ignoresSafeArea()
        .accessibilityElement()
        .accessibilityIdentifier("note-reader-surface")
    }
}

private struct ReduceMotionPressModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var isPressed: Bool
    var pressedScale: CGFloat
    var duration: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? pressedScale : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: duration), value: isPressed)
    }
}

struct CapsuleCommandButtonStyle: ButtonStyle {
    var isPrimary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded, weight: .semibold))
            .foregroundStyle(isPrimary ? MudsnoteColors.primaryForeground : MudsnoteColors.text)
            .frame(minHeight: MudsnoteSpacing.tapTargetMin)
            .padding(.horizontal, 16)
            .background(isPrimary ? MudsnoteColors.primary : MudsnoteColors.card)
            .clipShape(Capsule())
            .overlay {
                Capsule().stroke(MudsnoteColors.line.opacity(isPrimary ? 0 : 1), lineWidth: 1)
            }
            .modifier(ReduceMotionPressModifier(isPressed: configuration.isPressed, pressedScale: 0.96, duration: 0.16))
    }
}

struct CompactCaptureButtonStyle: ButtonStyle {
    var isActive = false
    var fillsActiveBackground = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(
                isActive
                    ? (fillsActiveBackground ? MudsnoteColors.primaryForeground : Color.red)
                    : MudsnoteColors.text
            )
            .frame(width: 36, height: 36)
            .background(
                isActive && fillsActiveBackground ? MudsnoteColors.primary : Color.clear,
                in: Capsule()
            )
            .frame(minWidth: MudsnoteSpacing.tapTargetMin, minHeight: CaptureCommandMetrics.minimumHitHeight)
            .contentShape(Rectangle())
            .modifier(ReduceMotionPressModifier(isPressed: configuration.isPressed, pressedScale: 0.92, duration: 0.16))
    }
}

enum CaptureCommandMetrics {
    static let saveVisualWidth: CGFloat = 52
    static let saveVisualHeight: CGFloat = 32
    static let minimumHitHeight: CGFloat = MudsnoteSpacing.tapTargetMin
}

struct CaptureSaveButtonStyle: ButtonStyle {
    var isActive = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(isActive ? MudsnoteColors.primaryForeground : MudsnoteColors.muted)
            .frame(
                width: CaptureCommandMetrics.saveVisualWidth,
                height: CaptureCommandMetrics.saveVisualHeight
            )
            .mudsnoteGlassSurface(
                in: Capsule(),
                tint: isActive
                    ? MudsnoteColors.primary.opacity(0.82)
                    : MudsnoteColors.card.opacity(0.32)
            )
            .overlay {
                Capsule()
                    .stroke(MudsnoteColors.line.opacity(isActive ? 0.35 : 0.7), lineWidth: 0.75)
            }
            .frame(
                width: CaptureCommandMetrics.saveVisualWidth,
                height: CaptureCommandMetrics.minimumHitHeight
            )
            .contentShape(Rectangle())
            .modifier(ReduceMotionPressModifier(isPressed: configuration.isPressed, pressedScale: 0.96, duration: 0.14))
    }
}

struct MudsnotePlainButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

extension ButtonStyle where Self == MudsnotePlainButtonStyle {
    static var mudsnotePlain: MudsnotePlainButtonStyle { MudsnotePlainButtonStyle() }
}
