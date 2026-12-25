import AppKit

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
