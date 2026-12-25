import AppKit
import SwiftUI

struct MultilineChatInputView: NSViewRepresentable {
    @Binding var text: String
    @Binding var measuredHeight: CGFloat
    let placeholder: String
    let fontSize: CGFloat
    let textColorHex: String
    let placeholderColorHex: String
    var minHeight: CGFloat = 24
    var maxHeight: CGFloat = 110
    var focusTrigger: Int = 0
    let onSubmit: () -> Void
    var onEscape: (() -> Void)? = nil
    var onPasteFiles: (([String]) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero

        let textView = ChatInputNSTextView()
        textView.delegate = context.coordinator
        textView.coordinator = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 0, height: 3)
        textView.textContainer?.lineFragmentPadding = 2
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]

        applyAppearance(to: textView)
        textView.string = text
        textView.placeholderText = placeholder

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.lastFocusTrigger = focusTrigger

        DispatchQueue.main.async {
            context.coordinator.recalculateHeight()
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        applyAppearance(to: textView)
        textView.placeholderText = placeholder

        let composing = textView.hasMarkedText()
        if !composing && textView.string != text {
            context.coordinator.isUpdatingFromParent = true
            if text.isEmpty {
                textView.breakUndoCoalescing()
                context.coordinator.localUndoManager.removeAllActions()
            }
            textView.string = text
            let len = (text as NSString).length
            textView.setSelectedRange(NSRange(location: len, length: 0))
            textView.needsDisplay = true
            context.coordinator.isUpdatingFromParent = false
            DispatchQueue.main.async {
                context.coordinator.recalculateHeight()
            }
        }

        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
        }
    }

    private func applyAppearance(to textView: ChatInputNSTextView) {
        guard !textView.hasMarkedText() else { return }
        let font = NSFont.systemFont(ofSize: fontSize)
        textView.font = font
        textView.textColor = NSColor(Color(hex: textColorHex))
        textView.insertionPointColor = NSColor(Color(hex: textColorHex))
        textView.placeholderColor = NSColor(Color(hex: placeholderColorHex))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MultilineChatInputView
        weak var textView: ChatInputNSTextView?
        var lastFocusTrigger: Int = 0
        var isUpdatingFromParent: Bool = false
        let localUndoManager = UndoManager()

        init(_ parent: MultilineChatInputView) {
            self.parent = parent
        }

        func undoManager(for view: NSTextView) -> UndoManager? {
            localUndoManager
        }

        func textDidChange(_ notification: Notification) {
            guard !isUpdatingFromParent, let tv = textView else { return }
            if tv.hasMarkedText() {
                recalculateHeight()
                return
            }
            if parent.text != tv.string {
                parent.text = tv.string
            }
            tv.needsDisplay = true
            recalculateHeight()
        }

        func recalculateHeight() {
            guard let tv = textView,
                  let layout = tv.layoutManager,
                  let container = tv.textContainer else { return }
            layout.ensureLayout(for: container)
            let used = layout.usedRect(for: container).height + tv.textContainerInset.height * 2
            let clamped = min(parent.maxHeight, max(parent.minHeight, ceil(used)))
            if abs(parent.measuredHeight - clamped) > 0.5 {
                DispatchQueue.main.async {
                    self.parent.measuredHeight = clamped
                }
            }
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                if textView.hasMarkedText() {
                    return false
                }
                let mods = NSApp.currentEvent?.modifierFlags ?? []
                if mods.contains(.shift) || mods.contains(.option) {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    recalculateHeight()
                    return true
                }
                parent.onSubmit()
                if parent.text.isEmpty, !textView.string.isEmpty {
                    isUpdatingFromParent = true
                    textView.breakUndoCoalescing()
                    localUndoManager.removeAllActions()
                    textView.string = ""
                    textView.setSelectedRange(NSRange(location: 0, length: 0))
                    textView.needsDisplay = true
                    isUpdatingFromParent = false
                    recalculateHeight()
                }
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                if textView.hasMarkedText() {
                    return false
                }
                if !textView.string.isEmpty {
                    isUpdatingFromParent = true
                    textView.breakUndoCoalescing()
                    localUndoManager.removeAllActions()
                    textView.string = ""
                    textView.setSelectedRange(NSRange(location: 0, length: 0))
                    parent.text = ""
                    textView.needsDisplay = true
                    isUpdatingFromParent = false
                    recalculateHeight()
                    return true
                }
                parent.onEscape?()
                return parent.onEscape != nil
            }
            return false
        }
    }
}

