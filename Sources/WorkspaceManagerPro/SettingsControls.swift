import SwiftUI
import WorkspaceManagerCore

private final class HelpTipState: ObservableObject {
    @Published var isPresented: Bool = false
}

struct HelpTipButton: View {
    let tip: String
    let palette: ThemePalette
    let fontSize: CGFloat
    @StateObject private var pop = HelpTipState()

    var body: some View {
        Button {
            pop.isPresented.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: max(11.5, fontSize - 2)))
                .foregroundColor(Color(hex: pop.isPresented ? palette.accent : palette.textMuted))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tip)
        .popover(isPresented: $pop.isPresented, arrowEdge: .bottom) {
            Text(tip)
                .font(.system(size: max(11.5, fontSize - 2)))
                .foregroundColor(Color(hex: palette.text))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 260, alignment: .leading)
                .padding(12)
                .background(Color(hex: palette.bgCard))
        }
    }
}

private final class NumericInputState: ObservableObject {
    @Published var text: String = ""
}

struct NumericStepperView: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let palette: ThemePalette
    var fontSize: CGFloat = 14
    @StateObject private var input = NumericInputState()
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            Button("−") {
                commitText()
                if value > range.lowerBound {
                    value -= 1
                    input.text = String(value)
                }
            }
            .buttonStyle(.plain)
            .frame(width: 26, height: 28)

            TextField("", text: $input.text)
                .textFieldStyle(.plain)
                .clearInputOnEscape($input.text)
                .font(.system(size: max(12, fontSize - 1), weight: .medium).monospacedDigit())
                .multilineTextAlignment(.center)
                .frame(width: 36, height: 28)
                .focused($isFocused)
                .onChange(of: input.text) { newVal in
                    let digits = newVal.filter { $0.isNumber }
                    if digits != newVal {
                        input.text = digits
                    }
                    if let n = Int(digits), range.contains(n) {
                        value = n
                    }
                }
                .onSubmit {
                    commitText()
                }
                .onChange(of: isFocused) { focused in
                    if !focused {
                        commitText()
                    }
                }

            Button("+") {
                commitText()
                if value < range.upperBound {
                    value += 1
                    input.text = String(value)
                }
            }
            .buttonStyle(.plain)
            .frame(width: 26, height: 28)
        }
        .foregroundColor(Color(hex: palette.text))
        .background(Color(hex: palette.bgElevated))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(hex: isFocused ? palette.focusBorder : palette.border), lineWidth: 1)
        )
        .cornerRadius(6)
        .onAppear {
            input.text = String(value)
        }
        .onChange(of: value) { newVal in
            if !isFocused {
                input.text = String(newVal)
            }
        }
    }

    private func commitText() {
        if let n = Int(input.text) {
            let clamped = min(range.upperBound, max(range.lowerBound, n))
            value = clamped
            input.text = String(clamped)
        } else {
            input.text = String(value)
        }
    }
}

