import AppKit

final class QuickChatPanel: NSPanel {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        if let textView = firstResponder as? NSTextView, textView.hasMarkedText() {
            return
        }
        onEscapePressed?()
    }
}

