import SwiftUI
import WorkspaceManagerCore

struct CardButtonStyle: ButtonStyle {
    let palette: ThemePalette
    let fontSize: CGFloat
    var height: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .medium))
            .foregroundColor(Color(hex: palette.text))
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(Color(hex: configuration.isPressed ? palette.bgPressed : palette.bgCard))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(hex: palette.border), lineWidth: 1)
            )
            .cornerRadius(6)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    let palette: ThemePalette
    let fontSize: CGFloat
    var height: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(Color(hex: configuration.isPressed ? palette.accentPressed : palette.accent))
            .cornerRadius(6)
    }
}

struct DangerButtonStyle: ButtonStyle {
    let palette: ThemePalette
    let fontSize: CGFloat
    var height: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .medium))
            .foregroundColor(Color(hex: palette.danger))
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(Color(hex: configuration.isPressed ? palette.dangerHover : palette.bgCard))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(hex: palette.border), lineWidth: 1)
            )
            .cornerRadius(6)
    }
}
