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

final class ChatInputNSTextView: NSTextView {
    weak var coordinator: MultilineChatInputView.Coordinator?
    var placeholderText: String = ""
    var placeholderColor: NSColor = .placeholderTextColor
    private var lastEditWasDeletion: Bool? = nil

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if lastEditWasDeletion == true && !hasMarkedText() {
            breakUndoCoalescing()
        }
        lastEditWasDeletion = false
        super.insertText(string, replacementRange: replacementRange)
    }

    override func deleteBackward(_ sender: Any?) {
        if lastEditWasDeletion == false {
            breakUndoCoalescing()
        }
        lastEditWasDeletion = true
        super.deleteBackward(sender)
    }

    override func deleteForward(_ sender: Any?) {
        if lastEditWasDeletion == false {
            breakUndoCoalescing()
        }
        lastEditWasDeletion = true
        super.deleteForward(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self,
           event.type == .keyDown {
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if mods == .command {
                switch key {
                case "v":
                    paste(nil)
                    return true
                case "c":
                    copy(nil)
                    return true
                case "x":
                    cut(nil)
                    return true
                case "a":
                    selectAll(nil)
                    return true
                case "z":
                    if undoManager?.canUndo == true {
                        undoManager?.undo()
                        let end = selectedRange().location + selectedRange().length
                        setSelectedRange(NSRange(location: min(end, (string as NSString).length), length: 0))
                        lastEditWasDeletion = nil
                        return true
                    }
                default:
                    break
                }
            } else if mods == [.command, .shift], key == "z" {
                if undoManager?.canRedo == true {
                    undoManager?.redo()
                    let end = selectedRange().location + selectedRange().length
                    setSelectedRange(NSRange(location: min(end, (string as NSString).length), length: 0))
                    lastEditWasDeletion = nil
                    return true
                }
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)),
           coordinator?.parent.onPasteFiles != nil,
           Self.extractAttachmentPaths(from: .general, dryRunCheckOnly: true) != nil {
            return true
        }
        return super.validateUserInterfaceItem(item)
    }

    override func paste(_ sender: Any?) {
        if let onPasteFiles = coordinator?.parent.onPasteFiles,
           let paths = Self.extractAttachmentPaths(from: .general, dryRunCheckOnly: false),
           !paths.isEmpty {
            onPasteFiles(paths)
            return
        }
        super.paste(sender)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if coordinator?.parent.onPasteFiles != nil,
           Self.extractAttachmentPaths(from: sender.draggingPasteboard, dryRunCheckOnly: true) != nil {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if coordinator?.parent.onPasteFiles != nil,
           Self.extractAttachmentPaths(from: sender.draggingPasteboard, dryRunCheckOnly: true) != nil {
            return .copy
        }
        return super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if coordinator?.parent.onPasteFiles != nil,
           Self.extractAttachmentPaths(from: sender.draggingPasteboard, dryRunCheckOnly: true) != nil {
            return true
        }
        return super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let onPasteFiles = coordinator?.parent.onPasteFiles,
           let paths = Self.extractAttachmentPaths(from: sender.draggingPasteboard, dryRunCheckOnly: false),
           !paths.isEmpty {
            DispatchQueue.main.async {
                onPasteFiles(paths)
            }
            return true
        }
        return super.performDragOperation(sender)
    }

    private static func extractAttachmentPaths(from pb: NSPasteboard, dryRunCheckOnly: Bool) -> [String]? {

        // 1. File URLs copied from Finder or other apps
        if let urls = pb.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            let paths = urls.map { $0.path }.filter { !$0.isEmpty }
            if !paths.isEmpty {
                return paths
            }
        }

        // 2. Image data (Snipaste / macOS screenshot / copied image)
        let types = pb.types ?? []
        let hasRichText = types.contains(.rtf) || types.contains(.rtfd) || types.contains(.html)
        let plainText = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if let pngData = pb.data(forType: .png), !pngData.isEmpty,
           (plainText.isEmpty || !hasRichText) {
            if dryRunCheckOnly { return ["__image__"] }
            if let saved = savePastedImageData(pngData) {
                return [saved]
            }
        }

        if plainText.isEmpty || !hasRichText {
            if let img = NSImage(pasteboard: pb) {
                if dryRunCheckOnly { return ["__image__"] }
                if let tiff = img.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let pngData = rep.representation(using: .png, properties: [:]),
                   let saved = savePastedImageData(pngData) {
                    return [saved]
                }
            }
        }

        return nil
    }

    private static func savePastedImageData(_ data: Data) -> String? {
        let fm = FileManager.default
        let baseDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = baseDir
            .appendingPathComponent("WorkspaceManagerPro", isDirectory: true)
            .appendingPathComponent("ai_pasted_attachments", isDirectory: true)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyyMMdd_HHmmss"
            let stamp = fmt.string(from: Date())
            let suffix = String(UUID().uuidString.prefix(6)).lowercased()
            let fileURL = dir.appendingPathComponent("pasted_\(stamp)_\(suffix).png")
            try data.write(to: fileURL, options: .atomic)
            return fileURL.path
        } catch {
            return nil
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !placeholderText.isEmpty {
            let font = self.font ?? NSFont.systemFont(ofSize: 14)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: placeholderColor
            ]
            let pad = (textContainer?.lineFragmentPadding ?? 2) + textContainerInset.width
            let rect = NSRect(
                x: pad,
                y: textContainerInset.height,
                width: max(0, bounds.width - pad * 2),
                height: bounds.height - textContainerInset.height * 2
            )
            NSAttributedString(string: placeholderText, attributes: attrs).draw(in: rect)
        }
    }
}
