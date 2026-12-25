import AppKit
import WorkspaceManagerCore

final class StyledHeaderCell: NSTableHeaderCell {
    var palette: ThemePalette = .githubLight
    var fontSize: CGFloat = 14
    var isLastColumn: Bool = false
    var colId: String = ""

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        NSColor(hex: palette.bgCard).setFill()
        cellFrame.fill()

        NSColor(hex: palette.borderLight).setFill()
        NSRect(x: cellFrame.minX, y: cellFrame.maxY - 1, width: cellFrame.width, height: 1).fill()

        if !isLastColumn {
            let sepH: CGFloat = 14
            NSColor(hex: palette.borderLight).setFill()
            NSRect(
                x: cellFrame.maxX - 1,
                y: cellFrame.minY + (cellFrame.height - sepH) / 2.0,
                width: 1,
                height: sepH
            ).fill()
        }

        let para = NSMutableParagraphStyle()
        para.alignment = alignment
        para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: max(11.5, fontSize - 1.5), weight: .semibold),
            .foregroundColor: NSColor(hex: palette.textSec),
            .paragraphStyle: para
        ]

        let insetX: CGFloat
        let insetW: CGFloat
        switch colId {
        case "size":
            insetX = cellFrame.minX + 4
            insetW = cellFrame.width - 16
        case "mtime":
            insetX = cellFrame.minX + 12
            insetW = cellFrame.width - 20
        case "path":
            insetX = cellFrame.minX + 10
            insetW = cellFrame.width - 18
        default:
            insetX = cellFrame.minX + 16
            insetW = cellFrame.width - 22
        }

        let str = NSAttributedString(string: stringValue, attributes: attrs)
        let textH = str.size().height
        let drawRect = NSRect(
            x: insetX,
            y: cellFrame.minY + (cellFrame.height - textH) / 2.0 - 0.5,
            width: max(0, insetW),
            height: textH
        )
        str.draw(in: drawRect)
    }
}

final class FinderTableRowView: NSTableRowView {
    var activeSelectionColor: NSColor = .selectedContentBackgroundColor
    var inactiveSelectionColor: NSColor = .unemphasizedSelectedContentBackgroundColor
    var activeBorderColor: NSColor?

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let fill = isEmphasized ? activeSelectionColor : inactiveSelectionColor
        let rect = bounds.insetBy(dx: 10, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        fill.setFill()
        path.fill()
        if isEmphasized, let border = activeBorderColor {
            border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }
}

final class AlignedTextCellView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let fullTooltip: String?

    init(
        text: String,
        alignment: NSTextAlignment,
        font: NSFont,
        color: NSColor,
        lineBreakMode: NSLineBreakMode,
        leading: CGFloat,
        trailing: CGFloat,
        tooltip: String? = nil
    ) {
        self.fullTooltip = tooltip
        super.init(frame: .zero)
        label.stringValue = text
        label.alignment = alignment
        label.font = font
        label.textColor = color
        label.lineBreakMode = lineBreakMode
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: leading),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -trailing),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    override func layout() {
        super.layout()
        if let tip = fullTooltip, label.bounds.width > 0 {
            let truncated = label.intrinsicContentSize.width > label.bounds.width + 0.5
            self.toolTip = truncated ? tip : nil
        } else {
            self.toolTip = nil
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class NameNoteCellView: NSView {
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let noteBadge = NSTextField(labelWithString: "")
    private let noteContainer = NSView()
    private var entryName: String = ""
    private var entryNote: String = ""
    private var entryExists: Bool = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        iconView.imageScaling = .scaleProportionallyDown
        iconView.translatesAutoresizingMaskIntoConstraints = false

        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        noteContainer.wantsLayer = true
        noteContainer.layer?.cornerRadius = 5
        noteContainer.layer?.borderWidth = 1

        noteBadge.lineBreakMode = .byTruncatingTail
        noteBadge.alignment = .center
        noteBadge.setContentCompressionResistancePriority(.required, for: .horizontal)

        addSubview(iconView)
        addSubview(nameLabel)
        noteContainer.addSubview(noteBadge)
        addSubview(noteContainer)

        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        noteContainer.translatesAutoresizingMaskIntoConstraints = false
        noteBadge.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: noteContainer.leadingAnchor, constant: -8),

            noteContainer.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            noteContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            noteContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 180),

            noteBadge.leadingAnchor.constraint(equalTo: noteContainer.leadingAnchor, constant: 6),
            noteBadge.trailingAnchor.constraint(equalTo: noteContainer.trailingAnchor, constant: -6),
            noteBadge.topAnchor.constraint(equalTo: noteContainer.topAnchor, constant: 2),
            noteBadge.bottomAnchor.constraint(equalTo: noteContainer.bottomAnchor, constant: -2)
        ])
    }

    func configure(entry: FileEntry, icon: NSImage?, iconTint: NSColor?, palette: ThemePalette, fontSize: CGFloat) {
        iconView.image = icon
        iconView.contentTintColor = iconTint

        entryName = entry.name
        entryNote = entry.note
        entryExists = entry.exists

        nameLabel.stringValue = entry.name
        nameLabel.font = NSFont.systemFont(ofSize: fontSize)
        nameLabel.textColor = entry.exists ? NSColor(hex: palette.text) : NSColor(hex: palette.danger)

        let badgeText: String
        if !entry.sourceWorkspace.isEmpty && !entry.note.isEmpty {
            badgeText = "\(entry.sourceWorkspace) · \(entry.note)"
        } else if !entry.sourceWorkspace.isEmpty {
            badgeText = entry.sourceWorkspace
        } else {
            badgeText = entry.note
        }

        if badgeText.isEmpty {
            noteContainer.isHidden = true
        } else {
            noteContainer.isHidden = false
            noteBadge.stringValue = badgeText
            noteBadge.font = NSFont.systemFont(ofSize: max(11, fontSize - 2), weight: .medium)
            noteBadge.textColor = NSColor(hex: palette.badgeText)
            noteContainer.layer?.backgroundColor = NSColor(hex: palette.badgeBg).cgColor
            noteContainer.layer?.borderColor = NSColor(hex: palette.borderLight).cgColor
        }
        updateToolTip()
    }

    override func layout() {
        super.layout()
        updateToolTip()
    }

    private func updateToolTip() {
        let isTruncated = nameLabel.bounds.width > 0 && nameLabel.intrinsicContentSize.width > nameLabel.bounds.width + 0.5
        var tipLines: [String] = []
        if !entryNote.isEmpty { tipLines.append("备注：\(entryNote)") }
        if isTruncated || !entryExists { tipLines.append(entryName) }
        if !entryExists { tipLines.append("文件不存在或已移动") }
        self.toolTip = tipLines.isEmpty ? nil : tipLines.joined(separator: "\n")
    }
}

final class InteractiveTableView: NSTableView {
    weak var coordinator: FileTableView.Coordinator?

    override func menu(for event: NSEvent) -> NSMenu? {
        let pt = convert(event.locationInWindow, from: nil)
        let row = self.row(at: pt)
        if row >= 0 && !selectedRowIndexes.contains(row) {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        guard let coord = coordinator else { return nil }
        let paths = coord.currentTargetPaths()
        return coord.buildContextMenu(for: paths)
    }

    override func keyDown(with event: NSEvent) {
        guard let coord = coordinator else {
            super.keyDown(with: event)
            return
        }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let paths = coord.currentTargetPaths()

        // Option + Return -> rename single selected disk file in workspace mode
        if mods == .option && (event.keyCode == 36 || event.keyCode == 76) {
            if coord.parent.isWorkspaceMode && paths.count == 1 {
                coord.parent.onRenameFile?(paths[0])
                return
            }
        }
        // Cmd+Return -> Reveal in Finder
        if mods == .command && (event.keyCode == 36 || event.keyCode == 76) {
            if !paths.isEmpty { coord.parent.onRevealInFinder(paths) }
            return
        }
        // Return or Keypad Enter
        if event.keyCode == 36 || event.keyCode == 76 {
            if !paths.isEmpty { coord.parent.onOpenPaths(paths) }
            return
        }
        // Space -> Quick Look
        if event.keyCode == 49 {
            if !paths.isEmpty { coord.parent.onPreviewSelected(paths) }
            return
        }
        // Delete / Forward Delete
        if event.keyCode == 51 || event.keyCode == 117 {
            coord.parent.onDeleteSelected?()
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.window?.makeFirstResponder(self)
            }
            return
        }
        // Cmd+Z -> undo remove
        if mods == .command && event.charactersIgnoringModifiers?.lowercased() == "z" {
            coord.parent.onUndoRemove?()
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.window?.makeFirstResponder(self)
            }
            return
        }
        // Option + Up / Down
        if mods == .option && (event.keyCode == 126 || event.keyCode == 125) {
            coord.parent.onMoveRows?(event.keyCode == 126)
            return
        }
        // Cmd+A
        if mods == .command && event.charactersIgnoringModifiers?.lowercased() == "a" {
            selectAll(nil)
            return
        }
        // Cmd+Shift+C or Cmd+Opt+C -> copy paths
        if (mods == [.command, .shift] || mods == [.command, .option]) && event.charactersIgnoringModifiers?.lowercased() == "c" {
            if !paths.isEmpty { coord.parent.onCopyPaths(paths) }
            return
        }
        // Cmd+C -> copy file objects
        if mods == .command && event.charactersIgnoringModifiers?.lowercased() == "c" {
            if !paths.isEmpty { coord.parent.onCopyFiles(paths) }
            return
        }
        // Cmd+V -> paste files
        if mods == .command && event.charactersIgnoringModifiers?.lowercased() == "v" {
            coord.parent.onPasteFiles?()
            return
        }
        // Printable character without Cmd/Ctrl/Opt (exclude macOS function/arrow keys 0xF700..0xF8FF)
        if mods.intersection([.command, .control, .option]).isEmpty,
           let ch = event.characters, !ch.isEmpty,
           let scalar = ch.unicodeScalars.first,
           !CharacterSet.controlCharacters.contains(scalar),
           !(0xF700...0xF8FF).contains(scalar.value) {
            coord.parent.onTypeToFilter?(ch)
            return
        }

        super.keyDown(with: event)
    }
}
