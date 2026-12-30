import SwiftUI
import WorkspaceManagerCore

struct CardButtonStyle: ButtonStyle {
    let palette: ThemePalette
    let fontSize: CGFloat
    var height: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .medium))
            .foregroundColor(Color(hex: palette.text))
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(Color(hex: configuration.isPressed ? palette.bgPressed : palette.bgCard))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(hex: palette.border), lineWidth: 1)
            )
            .cornerRadius(6)
            .contentShape(Rectangle())
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    let palette: ThemePalette
    let fontSize: CGFloat
    var height: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(Color(hex: configuration.isPressed ? palette.accentPressed : palette.accent))
            .cornerRadius(6)
            .contentShape(Rectangle())
    }
}

struct DangerButtonStyle: ButtonStyle {
    let palette: ThemePalette
    let fontSize: CGFloat
    var height: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .medium))
            .foregroundColor(Color(hex: palette.danger))
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(Color(hex: configuration.isPressed ? palette.dangerHover : palette.bgCard))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(hex: palette.border), lineWidth: 1)
            )
            .cornerRadius(6)
            .contentShape(Rectangle())
    }
}

struct SolidDangerButtonStyle: ButtonStyle {
    let palette: ThemePalette
    let fontSize: CGFloat
    var height: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(Color(hex: configuration.isPressed ? "#DC2626" : "#EF4444"))
            .cornerRadius(6)
            .contentShape(Rectangle())
    }
}
