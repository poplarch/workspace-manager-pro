import SwiftUI
import WorkspaceManagerCore

struct InlineFilterField: View {
    @Binding var text: String
    let placeholder: String
    let palette: ThemePalette
    let fontSize: CGFloat
    var isFocused: FocusState<Bool>.Binding
    var onSubmit: () -> Void
    var onEscape: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: fontSize))
                .foregroundColor(Color(hex: palette.text))
                .focused(isFocused)
                .onSubmit(onSubmit)
                .onExitCommand(perform: onEscape)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: palette.textMuted))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Color(hex: isFocused.wrappedValue ? palette.bgCard : palette.bgElevated))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(hex: isFocused.wrappedValue ? palette.focusBorder : palette.border), lineWidth: 1)
        )
        .cornerRadius(6)
        .help("支持拼音/首字母、备注检索\n组合：空格(与)  |(或)  !(排除)\n限定：all:跨全区  ext:pdf,docx  path:目录（或 /）\n快捷键：⌘F 聚焦 · ↩ 打开首项 · Esc 清空")
    }
}

