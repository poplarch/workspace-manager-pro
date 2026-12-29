import SwiftUI
import WorkspaceManagerCore

struct CalloutBlockView: View {
    let kind: CalloutKind
    let title: String?
    let lines: [String]
    let palette: ThemePalette
    let fontSize: CGFloat
    var searchQuery: String = ""
    var activeOccurrenceIndex: Int? = nil

    var body: some View {
        let accent = Color(hex: kind.accentHex(isDark: palette.isDark))
        let displayTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? title!
            : kind.defaultTitle

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: kind.icon)
                    .font(.system(size: max(12, fontSize - 1)))
                Text(displayTitle)
                    .font(.system(size: max(12.5, fontSize - 0.5), weight: .semibold))
            }
            .foregroundColor(accent)

            let bodyText = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !bodyText.isEmpty {
                MarkdownTextView(
                    text: bodyText,
                    palette: palette,
                    fontSize: max(12.5, fontSize - 0.5),
                    searchQuery: searchQuery,
                    activeOccurrenceIndex: activeOccurrenceIndex
                )
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(palette.isDark ? 0.11 : 0.06))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(accent)
                .frame(width: 3.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(accent.opacity(0.28), lineWidth: 1)
        )
    }
}

// MARK: - Collapsible <details> Block View

private final class CollapsibleBlockState: ObservableObject {
    @Published var isExpanded: Bool = false
}

struct CollapsibleMarkdownBlockView: View {
    let summary: String
    let bodyMarkdown: String
    let palette: ThemePalette
    let fontSize: CGFloat
    var searchQuery: String = ""
    var activeOccurrenceIndex: Int? = nil

    @StateObject private var state = CollapsibleBlockState()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    state.isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: state.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: max(10.5, fontSize - 3), weight: .semibold))
                        .foregroundColor(Color(hex: palette.textMuted))
                    Text(summary.isEmpty ? "展开详情" : summary)
                        .font(.system(size: max(12.5, fontSize - 0.5), weight: .medium))
                        .foregroundColor(Color(hex: palette.textStrong))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if state.isExpanded {
                Rectangle()
                    .fill(Color(hex: palette.divider))
                    .frame(height: 1)

                MarkdownTextView(
                    text: bodyMarkdown,
                    palette: palette,
                    fontSize: max(12.5, fontSize - 0.5),
                    searchQuery: searchQuery
                )
                .padding(12)
            }
        }
        .background(Color(hex: palette.bgElevated))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(hex: palette.borderLight), lineWidth: 1)
        )
    }
}

