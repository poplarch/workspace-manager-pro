import AppKit
import SwiftUI
import WorkspaceManagerCore

private final class CodeBlockLocalState: ObservableObject {
    @Published var wrapLines: Bool = false
}

struct CodeBlockCardView: View {
    let language: String
    let code: String
    let palette: ThemePalette
    let fontSize: CGFloat
    var searchQuery: String = ""
    var activeOccurrenceIndex: Int? = nil

    @StateObject private var local = CodeBlockLocalState()

    var body: some View {
        let baseHighlighted = CodeSyntaxHighlighter.highlight(
            code,
            language: language,
            fontSize: max(11.5, fontSize - 1.5),
            isDark: palette.isDark
        )
        let highlighted = MarkdownTextView.applySearchHighlight(
            baseHighlighted,
            query: searchQuery,
            isDark: palette.isDark,
            activeOccurrenceIndex: activeOccurrenceIndex
        )
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(language.isEmpty ? "code" : language)
                    .font(.system(size: max(10.5, fontSize - 3), weight: .medium, design: .monospaced))
                    .foregroundColor(Color(hex: palette.textMuted))
                Spacer()
                Button {
                    local.wrapLines.toggle()
                } label: {
                    Label(local.wrapLines ? "不换行" : "换行", systemImage: "arrow.turn.down.left")
                        .font(.system(size: max(10.5, fontSize - 3)))
                        .foregroundColor(Color(hex: local.wrapLines ? palette.accentText : palette.textSec))
                }
                .buttonStyle(.plain)
                .help("切换代码自动换行与横向滚动")

                CopyActionButton(
                    title: "复制",
                    copiedTitle: "已复制",
                    icon: "doc.on.doc",
                    palette: palette,
                    fontSize: max(10.5, fontSize - 3)
                ) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(hex: palette.bgCard))

            Rectangle()
                .fill(Color(hex: palette.divider))
                .frame(height: 1)

            if local.wrapLines {
                Text(highlighted)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(highlighted)
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(Color(hex: palette.isDark ? "#161B22" : "#F6F8FA"))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: palette.borderLight), lineWidth: 1))
        .cornerRadius(7)
    }
}
