import AppKit
import SwiftUI

struct InlineSessionRenameField: NSViewRepresentable {
    @Binding var text: String
    let fontSize: CGFloat
    let textColorHex: String
    let onCommit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> RenameNSTextField {
        let tf = RenameNSTextField()
        tf.isBordered = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = NSFont.systemFont(ofSize: fontSize)
        tf.textColor = NSColor(Color(hex: textColorHex))
        tf.stringValue = text
        tf.delegate = context.coordinator
        tf.lineBreakMode = .byTruncatingTail
        return tf
    }

    func updateNSView(_ tf: RenameNSTextField, context: Context) {
        context.coordinator.parent = self
        tf.font = NSFont.systemFont(ofSize: fontSize)
        tf.textColor = NSColor(Color(hex: textColorHex))
        if tf.stringValue != text && tf.currentEditor() == nil {
            tf.stringValue = text
        }
        tf.focusAndSelectAllIfNeeded()
    }

    final class RenameNSTextField: NSTextField {
        private var didAutoSelect = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            focusAndSelectAllIfNeeded()
        }

        func focusAndSelectAllIfNeeded() {
            guard window != nil, !didAutoSelect else { return }
            didAutoSelect = true
            DispatchQueue.main.async { [weak self] in
                guard let self = self, let win = self.window else { return }
                win.makeFirstResponder(self)
                self.currentEditor()?.selectAll(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: InlineSessionRenameField
        var didFinish = false

        init(_ parent: InlineSessionRenameField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            if let tf = obj.object as? NSTextField {
                parent.text = tf.stringValue
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard !didFinish else { return }
            didFinish = true
            parent.onCommit()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                guard !textView.hasMarkedText() else { return false }
                didFinish = true
                parent.onCommit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                guard !textView.hasMarkedText() else { return false }
                if !textView.string.isEmpty {
                    textView.string = ""
                    parent.text = ""
                    return true
                }
                didFinish = true
                parent.onCancel()
                return true
            }
            return false
        }
    }
}
