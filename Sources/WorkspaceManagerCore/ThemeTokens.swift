import AppKit
import SwiftUI

public struct ThemePalette {
    public let name: String
    public let isDark: Bool

    public let bgWin: String
    public let bgCard: String
    public let bgElevated: String
    public let bgHover: String
    public let bgPressed: String
    public let bgSeg: String
    public let border: String
    public let borderLight: String
    public let divider: String
    public let text: String
    public let textStrong: String
    public let textSec: String
    public let textMuted: String
    public let accent: String
    public let accentHover: String
    public let accentPressed: String
    public let accentTint: String
    public let accentTintInactive: String
    public let accentText: String
    public let focusBorder: String
    public let selBg: String
    public let selBgInactive: String
    public let badgeBg: String
    public let badgeText: String
    public let danger: String
    public let dangerBg: String
    public let dangerHover: String
    public let dangerBorder: String
    public let icon: String
    public let sortBarBg: String
    public let sortBarBorder: String
    public let sortBarText: String
    public let codeBg: String

    public static let githubLight = ThemePalette(
        name: "light",
        isDark: false,
        bgWin: "#F6F8FA",
        bgCard: "#FFFFFF",
        bgElevated: "#F6F8FA",
        bgHover: "#F3F4F6",
        bgPressed: "#EAECEF",
        bgSeg: "#EAECEF",
        border: "#D0D7DE",
        borderLight: "#E1E4E8",
        divider: "#EAECEF",
        text: "#1F2328",
        textStrong: "#1F2328",
        textSec: "#656D76",
        textMuted: "#8C959F",
        accent: "#0969DA",
        accentHover: "#0550AE",
        accentPressed: "#033D8B",
        accentTint: "#DCE8FB",
        accentTintInactive: "#EBF1FA",
        accentText: "#0550AE",
        focusBorder: "#54AEFF",
        selBg: "#EAECEF",
        selBgInactive: "#F3F4F6",
        badgeBg: "#F3F4F6",
        badgeText: "#57606A",
        danger: "#CF222E",
        dangerBg: "#FFEBE9",
        dangerHover: "#FFD8D5",
        dangerBorder: "#FF8182",
        icon: "#57606A",
        sortBarBg: "#DDF4FF",
        sortBarBorder: "#80CCFF",
        sortBarText: "#0550AE",
        codeBg: "#F6F8FA"
    )

    public static let ideaDark = ThemePalette(
        name: "dark",
        isDark: true,
        bgWin: "#1E1F22",
        bgCard: "#2B2D30",
        bgElevated: "#26282E",
        bgHover: "#35373B",
        bgPressed: "#404247",
        bgSeg: "#1E1F22",
        border: "#43454A",
        borderLight: "#393B40",
        divider: "#393B40",
        text: "#DFE1E5",
        textStrong: "#FFFFFF",
        textSec: "#9DA0A8",
        textMuted: "#6F737A",
        accent: "#3574F0",
        accentHover: "#2E65D8",
        accentPressed: "#2554B8",
        accentTint: "#2E436E",
        accentTintInactive: "#263554",
        accentText: "#8AB4F8",
        focusBorder: "#568AF2",
        selBg: "#35373B",
        selBgInactive: "#2E3034",
        badgeBg: "#35373B",
        badgeText: "#9DA0A8",
        danger: "#F75464",
        dangerBg: "#402529",
        dangerHover: "#522B31",
        dangerBorder: "#7F3139",
        icon: "#9DA0A8",
        sortBarBg: "#25324D",
        sortBarBorder: "#3574F0",
        sortBarText: "#8AB4F8",
        codeBg: "#1E1F22"
    )

    public static func forTheme(_ theme: String) -> ThemePalette {
        theme.lowercased() == "dark" ? .ideaDark : .githubLight
    }
}

public extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

public extension NSColor {
    convenience init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}
