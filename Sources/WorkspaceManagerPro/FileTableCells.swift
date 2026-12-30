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

private final class RowActionIconButton: NSButton {
    var normalTint: NSColor = .labelColor
    var hoverTint: NSColor = .controlAccentColor
    var hoverFill: NSColor = .clear
    private var tracking: NSTrackingArea?
    private var hovering = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 4
        bezelStyle = .shadowlessSquare
        isBordered = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    func applyColors() {
        contentTintColor = hovering ? hoverTint : normalTint
        layer?.backgroundColor = hovering ? hoverFill.cgColor : NSColor.clear.cgColor
    }

    override func mouseEntered(with event: NSEvent) {
        // Do not call super so sub-button tracking events never bubble to FinderTableRowView
        hovering = true
        applyColors()
    }

    override func mouseExited(with event: NSEvent) {
        // Do not call super so gliding between eye / folder / sparkles never hides the pill
        hovering = false
        applyColors()
    }

    func resetHover() {
        hovering = false
        applyColors()
    }
}

final class FinderTableRowView: NSTableRowView {
    var activeSelectionColor: NSColor = .selectedContentBackgroundColor
    var inactiveSelectionColor: NSColor = .unemphasizedSelectedContentBackgroundColor
    var activeBorderColor: NSColor?
    var alternatingFillColor: NSColor?
    var isEvenRow: Bool = true
    var hoverBackgroundColor: NSColor?
    var actionBgColor: NSColor = .windowBackgroundColor
    var actionBorderColor: NSColor = .separatorColor
    var actionIconColor: NSColor = .labelColor
    var actionHoverIconColor: NSColor = .controlAccentColor
    var actionHoverBgColor: NSColor = .clear
    var onPreview: (() -> Void)?
    var onReveal: (() -> Void)?
    var onSendToAI: (() -> Void)?

    private var isHovered: Bool = false
    private let actionsContainer = NSView()
    private var actionsTrailingConstraint: NSLayoutConstraint?
    private var actionButtons: [RowActionIconButton] = []
    private var actionsConfigured = false

    /// Prevent AppKit from forcing template SF Symbols and labels white on selected rows
    /// when we paint our own light/dark tinted selection background.
    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        .normal
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        isHovered = false
        actionsContainer.isHidden = true
        for btn in actionButtons {
            btn.resetHover()
        }
    }

    override func layout() {
        super.layout()
        if actionsConfigured {
            updateActionTrailingConstant()
        }
    }

    private func setupActionsIfNeeded() {
        guard !actionsConfigured else { return }
        actionsConfigured = true
        actionsContainer.translatesAutoresizingMaskIntoConstraints = false
        actionsContainer.wantsLayer = true
        actionsContainer.layer?.cornerRadius = 6
        actionsContainer.layer?.borderWidth = 1
        actionsContainer.layer?.shadowColor = NSColor.black.cgColor
        actionsContainer.layer?.shadowOpacity = 0.08
        actionsContainer.layer?.shadowRadius = 4
        actionsContainer.layer?.shadowOffset = CGSize(width: 0, height: -1)
        actionsContainer.isHidden = true

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false

        func makeIconBtn(symbol: String, tip: String, action: Selector) -> RowActionIconButton {
            let btn = RowActionIconButton()
            btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
            btn.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
            btn.toolTip = tip
            btn.target = self
            btn.action = action
            btn.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                btn.widthAnchor.constraint(equalToConstant: 24),
                btn.heightAnchor.constraint(equalToConstant: 22)
            ])
            return btn
        }

        let b1 = makeIconBtn(symbol: "eye", tip: "快速预览 (Space)", action: #selector(handlePreview))
        let b2 = makeIconBtn(symbol: "folder", tip: "在访达中显示 (⌘↩)", action: #selector(handleReveal))
        let b3 = makeIconBtn(symbol: "sparkles", tip: "AI 分析", action: #selector(handleSendToAI))
        actionButtons = [b1, b2, b3]
        for btn in actionButtons {
            stack.addArrangedSubview(btn)
        }

        actionsContainer.addSubview(stack)
        addSubview(actionsContainer)
        let trailing = actionsContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14)
        actionsTrailingConstraint = trailing
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: actionsContainer.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: actionsContainer.trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: actionsContainer.topAnchor, constant: 2),
            stack.bottomAnchor.constraint(equalTo: actionsContainer.bottomAnchor, constant: -2),
            trailing,
            actionsContainer.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        updateActionTrailingConstant()
    }

    private func updateActionTrailingConstant() {
        guard let trailing = actionsTrailingConstraint else { return }
        if let table = superview as? NSTableView,
           let clip = table.enclosingScrollView?.contentView {
            let visibleInRow = convert(clip.bounds, from: clip)
            trailing.constant = TableColumnAutoFitPolicy.actionTrailingConstant(
                rowMaxX: bounds.maxX,
                visibleMaxX: visibleInRow.maxX,
                inset: 14
            )
        } else {
            trailing.constant = -14
        }
    }

    func applyActionAppearance() {
        actionsContainer.layer?.backgroundColor = actionBgColor.withAlphaComponent(0.98).cgColor
        actionsContainer.layer?.borderColor = actionBorderColor.cgColor
        for btn in actionButtons {
            btn.normalTint = actionIconColor
            btn.hoverTint = actionHoverIconColor
            btn.hoverFill = actionHoverBgColor
            btn.applyColors()
        }
    }

    func showActions() {
        isHovered = true
        setupActionsIfNeeded()
        updateActionTrailingConstant()
        applyActionAppearance()
        // Guarantee the floating pill stays above all column cell views even after reloads/reuses.
        if actionsContainer.superview === self && subviews.last !== actionsContainer {
            addSubview(actionsContainer, positioned: .above, relativeTo: nil)
        }
        actionsContainer.isHidden = false
        needsDisplay = true
    }

    func hideActions() {
        isHovered = false
        actionsContainer.isHidden = true
        for btn in actionButtons {
            btn.resetHover()
        }
        needsDisplay = true
    }

    func refreshHoverFromPointer() {
        guard let win = window, win.isKeyWindow, !isHiddenOrHasHiddenAncestor else {
            if isHovered { hideActions() }
            return
        }
        let localPt = convert(win.mouseLocationOutsideOfEventStream, from: nil)
        if bounds.contains(localPt) {
            showActions()
        } else if isHovered {
            hideActions()
        }
    }

    @objc private func handlePreview() { onPreview?() }
    @objc private func handleReveal() { onReveal?() }
    @objc private func handleSendToAI() { onSendToAI?() }

    override func drawBackground(in dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 10, dy: 0.5)
        if !isSelected && isHovered, let hover = hoverBackgroundColor {
            let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            hover.setFill()
            path.fill()
            return
        }
        if !isSelected && !isEvenRow, let alt = alternatingFillColor {
            let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            alt.setFill()
            path.fill()
        }
    }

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

final class AutoFitTableHeaderView: NSTableHeaderView {
    var onDoubleClickDivider: ((Int) -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let table = tableView {
            let pt = convert(event.locationInWindow, from: nil)
            let rects = (0..<table.tableColumns.count).map { headerRect(ofColumn: $0) }
            if let colIndex = TableColumnAutoFitPolicy.hitColumnIndex(atX: pt.x, columnRects: rects) {
                onDoubleClickDivider?(colIndex)
                return
            }
        }
        super.mouseDown(with: event)
    }
}

final class InteractiveTableView: NSTableView {
    weak var coordinator: FileTableView.Coordinator?
    private var hoverTrackingArea: NSTrackingArea?
    private var hoveredRow: Int = -1

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updateHoveredRow(at: event.locationInWindow)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        updateHoveredRow(at: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if let win = window {
            let pt = convert(win.mouseLocationOutsideOfEventStream, from: nil)
            if bounds.contains(pt) {
                updateHoveredRow(at: win.mouseLocationOutsideOfEventStream)
                return
            }
        }
        clearHoveredRow()
    }

    func updateHoveredRow(at windowPoint: NSPoint) {
        let localPt = convert(windowPoint, from: nil)
        let nextRow = row(at: localPt)
        guard nextRow >= 0 && nextRow < numberOfRows else {
            clearHoveredRow()
            return
        }
        if hoveredRow != nextRow {
            if hoveredRow >= 0 && hoveredRow < numberOfRows {
                (rowView(atRow: hoveredRow, makeIfNecessary: false) as? FinderTableRowView)?.hideActions()
            }
            hoveredRow = nextRow
        }
        (rowView(atRow: nextRow, makeIfNecessary: false) as? FinderTableRowView)?.showActions()
    }

    func clearHoveredRow() {
        if hoveredRow >= 0 && hoveredRow < numberOfRows {
            (rowView(atRow: hoveredRow, makeIfNecessary: false) as? FinderTableRowView)?.hideActions()
        }
        hoveredRow = -1
    }

    func refreshHoverState() {
        guard let win = window, win.isKeyWindow, !isHiddenOrHasHiddenAncestor else {
            clearHoveredRow()
            return
        }
        updateHoveredRow(at: win.mouseLocationOutsideOfEventStream)
    }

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
