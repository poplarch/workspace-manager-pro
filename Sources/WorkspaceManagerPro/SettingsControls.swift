import SwiftUI
import WorkspaceManagerCore

private final class HelpTipState: ObservableObject {
    @Published var isPresented: Bool = false
}

struct HelpTipButton: View {
    let tip: String
    let palette: ThemePalette
    var fontSize: CGFloat = 12
    @StateObject private var pop = HelpTipState()

    var body: some View {
        Button {
            pop.isPresented.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: pop.isPresented ? palette.accent : palette.textMuted))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tip)
        .popover(isPresented: $pop.isPresented, arrowEdge: .bottom) {
            Text(tip)
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: palette.text))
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
    var fontSize: CGFloat = 13
    var fieldWidth: CGFloat = 40
    @StateObject private var input = NumericInputState()
    @FocusState private var isFocused: Bool

    var body: some View {
        let canDecrease = value > range.lowerBound
        let canIncrease = value < range.upperBound

        HStack(spacing: 0) {
            Button {
                commitText()
                if value > range.lowerBound {
                    value -= 1
                    input.text = String(value)
                }
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(hex: canDecrease ? palette.text : palette.textMuted).opacity(canDecrease ? 1 : 0.45))
                    .frame(width: 24, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canDecrease)

            Rectangle()
                .fill(Color(hex: palette.divider))
                .frame(width: 1, height: 14)

            TextField("", text: $input.text)
                .textFieldStyle(.plain)
                .clearInputOnEscape($input.text)
                .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                .foregroundStyle(Color(hex: palette.textStrong))
                .multilineTextAlignment(.center)
                .frame(width: fieldWidth, height: 26)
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

            Rectangle()
                .fill(Color(hex: palette.divider))
                .frame(width: 1, height: 14)

            Button {
                commitText()
                if value < range.upperBound {
                    value += 1
                    input.text = String(value)
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(hex: canIncrease ? palette.text : palette.textMuted).opacity(canIncrease ? 1 : 0.45))
                    .frame(width: 24, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canIncrease)
        }
        .background(Color(hex: palette.bgElevated))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(hex: isFocused ? palette.focusBorder : palette.border), lineWidth: isFocused ? 1.5 : 1)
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

