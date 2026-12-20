import AppKit

@MainActor
enum MudsnoteThemeColor: String, CaseIterable {
    case classicYellow
    case ocean
    case violet
    case teal
    case coral
    case rose
    case gray
    case black

    init(identifier: String) {
        self = Self(rawValue: identifier) ?? .ocean
    }

    var title: String {
        switch self {
        case .classicYellow: return "经典黄"
        case .ocean: return "海湾蓝"
        case .violet: return "靛紫"
        case .teal: return "松石"
        case .coral: return "珊瑚"
        case .rose: return "玫瑰"
        case .gray: return "石墨灰"
        case .black: return "炭黑"
        }
    }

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

    // Cached adaptive foreground colors calibrated for >= 4.5:1 readability on Light (#F1F1F0) and Dark (#111111) sidebars.
    private static let cachedForegroundColors: [MudsnoteThemeColor: NSColor] = [
        .classicYellow: adaptive(light: 0x9A6300, dark: 0xF5B82E),
        .ocean: adaptive(light: 0x0969DA, dark: 0x60A5FA),
        .violet: adaptive(light: 0x6D28D9, dark: 0xA78BFA),
        .teal: adaptive(light: 0x0F766E, dark: 0x2DD4BF),
        .coral: adaptive(light: 0xC2410C, dark: 0xFB923C),
        .rose: adaptive(light: 0xBE185D, dark: 0xF472B6),
        .gray: adaptive(light: 0x52565E, dark: 0xAEB3BC),
        .black: adaptive(light: 0x17181A, dark: 0xEAECEF)
    ]

    private static let cachedNoteSelectionColors: [MudsnoteThemeColor: NSColor] = [
        .classicYellow: adaptive(light: 0x9A6300, dark: 0xF5B82E, lightAlpha: 0.14, darkAlpha: 0.18),
        .ocean: adaptive(light: 0x0969DA, dark: 0x60A5FA, lightAlpha: 0.13, darkAlpha: 0.18),
        .violet: adaptive(light: 0x6D28D9, dark: 0xA78BFA, lightAlpha: 0.13, darkAlpha: 0.18),
        .teal: adaptive(light: 0x0F766E, dark: 0x2DD4BF, lightAlpha: 0.13, darkAlpha: 0.18),
        .coral: adaptive(light: 0xC2410C, dark: 0xFB923C, lightAlpha: 0.13, darkAlpha: 0.18),
        .rose: adaptive(light: 0xBE185D, dark: 0xF472B6, lightAlpha: 0.13, darkAlpha: 0.18),
        .gray: adaptive(light: 0x52565E, dark: 0xAEB3BC, lightAlpha: 0.14, darkAlpha: 0.18),
        .black: adaptive(light: 0x17181A, dark: 0xEAECEF, lightAlpha: 0.11, darkAlpha: 0.15)
    ]

    var foregroundColor: NSColor {
        Self.cachedForegroundColors[self] ?? Self.cachedForegroundColors[.ocean]!
    }

    var noteSelectionColor: NSColor {
        Self.cachedNoteSelectionColors[self] ?? Self.cachedNoteSelectionColors[.ocean]!
    }

    var swatchImage: NSImage {
        let size = NSSize(width: 14, height: 14)
        let color = foregroundColor
        let image = NSImage(size: size, flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

@MainActor
func panelAccentColor() -> NSColor {
    .controlAccentColor
}

@MainActor
func panelPrimaryTextColor() -> NSColor {
    .labelColor
}

@MainActor
func panelSecondaryTextColor() -> NSColor {
    .secondaryLabelColor
}

@MainActor
func panelTertiaryTextColor() -> NSColor {
    .tertiaryLabelColor
}

@MainActor
func panelSeparatorColor(alpha: CGFloat = 0.82) -> NSColor {
    NSColor.separatorColor.withAlphaComponent(alpha)
}

@MainActor
func panelSubtleFillColor() -> NSColor {
    NSColor.quaternaryLabelColor.withAlphaComponent(0.10)
}
