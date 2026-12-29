import AppKit
import SwiftUI
import WorkspaceManagerCore

private final class ShortcutRecorderState: ObservableObject {
    @Published var isRecording: Bool = false
}

struct ShortcutRecorderField: View {
    @Binding var shortcut: String
    let placeholder: String
    let pal: ThemePalette
    var fontSize: CGFloat = 13

    @StateObject private var recorder = ShortcutRecorderState()

    var body: some View {
        ZStack {
            ShortcutRecorderBridge(
                shortcut: $shortcut,
                isRecording: $recorder.isRecording
            )
            HStack(spacing: 6) {
                Image(systemName: recorder.isRecording ? "record.circle.fill" : "keyboard")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: recorder.isRecording ? pal.accent : pal.icon))
                Text(displayText)
                    .font(.system(size: 12.5, weight: .medium, design: hasActiveShortcut ? .rounded : .default))
                    .foregroundStyle(Color(hex: recorder.isRecording ? pal.accentText : (hasActiveShortcut ? pal.textStrong : pal.textMuted)))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if hasActiveShortcut && !recorder.isRecording {
                    Text(shortcut.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(hex: pal.textMuted))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .allowsHitTesting(false)
        }
        .frame(minWidth: 168, maxWidth: 224, minHeight: 26, maxHeight: 26)
        .background(Color(hex: pal.bgElevated))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(hex: recorder.isRecording ? pal.focusBorder : pal.border), lineWidth: recorder.isRecording ? 1.5 : 1)
        )
        .cornerRadius(6)
        .help(hasActiveShortcut ? "当前热键：\(shortcut)（点击重新录制，Backspace 清空）" : placeholder)
    }

    private var hasActiveShortcut: Bool {
        let trimmed = shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != "禁用" && trimmed.lowercased() != "none"
    }

    private var displayText: String {
        if recorder.isRecording {
            return "按下组合键…"
        }
        guard hasActiveShortcut else {
            return "点击录制"
        }
        return HotkeyHelper.formatShortcut(shortcut.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

private struct ShortcutRecorderBridge: NSViewRepresentable {
    @Binding var shortcut: String
    @Binding var isRecording: Bool

    func makeNSView(context: Context) -> ShortcutRecorderNSView {
        let v = ShortcutRecorderNSView()
        v.onRecordingChanged = { rec in
            DispatchQueue.main.async {
                self.isRecording = rec
            }
        }
        v.onShortcutCaptured = { str in
            DispatchQueue.main.async {
                self.shortcut = str
                self.isRecording = false
            }
        }
        return v
    }

    func updateNSView(_ nsView: ShortcutRecorderNSView, context: Context) {}
}

private final class ShortcutRecorderNSView: NSView {
    var onRecordingChanged: ((Bool) -> Void)?
    var onShortcutCaptured: ((String) -> Void)?
    private var isRecording = false
    private var localKeyMonitor: Any?

    override var acceptsFirstResponder: Bool { true }

    deinit {
        stopRecording()
    }

    private func startRecording() {
        guard !isRecording else { return }
        isRecording = true
        GlobalHotkeyManager.suspendAll()
        onRecordingChanged?(true)
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.isRecording else { return event }
            _ = self.handleKeyEvent(event)
            return nil
        }
    }

    private func stopRecording() {
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
        guard isRecording else { return }
        isRecording = false
        GlobalHotkeyManager.resumeAll()
        onRecordingChanged?(false)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            stopRecording()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        startRecording()
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else {
            return super.performKeyEquivalent(with: event)
        }
        return handleKeyEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        if !handleKeyEvent(event) {
            super.keyDown(with: event)
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 { // Esc
            stopRecording()
            window?.makeFirstResponder(nil)
            return true
        }
        if event.keyCode == 51 || event.keyCode == 117 { // Backspace / Delete
            stopRecording()
            onShortcutCaptured?("")
            window?.makeFirstResponder(nil)
            return true
        }
        if let str = HotkeyHelper.formatEventToHotkeyString(event) {
            stopRecording()
            onShortcutCaptured?(str)
            window?.makeFirstResponder(nil)
            return true
        }
        return true
    }
}
