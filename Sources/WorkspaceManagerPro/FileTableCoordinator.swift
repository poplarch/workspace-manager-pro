import AppKit
import UniformTypeIdentifiers
import WorkspaceManagerCore

extension FileTableView {
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        static let internalRowDragType = NSPasteboard.PasteboardType("com.yangfan.workspacemanager.rows")

        var parent: FileTableView
        weak var tableView: InteractiveTableView?
        var cachedEntries: [FileEntry] = []
        var cachedTheme: String = ""
        var cachedFontSize: CGFloat = 14
        var isSyncingSelection = false
        var lastFocusTrigger: Int = 0
        private var iconCache: [String: NSImage] = [:]
        var draggedRowIndices: IndexSet = []

        private func cachedIcon(for entry: FileEntry) -> NSImage {
            let ext = (entry.name as NSString).pathExtension.lowercased()
            let key = entry.isDirectory ? "__DIR__" : (ext == "app" ? entry.path : (ext.isEmpty ? "__FILE__" : ext))
            if let hit = iconCache[key] {
                return hit
            }
            let raw = NSWorkspace.shared.icon(forFile: entry.path)
            let fixed = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
                raw.draw(in: rect)
                return true
            }
            iconCache[key] = fixed
            return fixed
        }

        init(_ parent: FileTableView) {
            self.parent = parent
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            cachedEntries.count
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let rv = FinderTableRowView()
            let pal = parent.palette
            rv.activeSelectionColor = NSColor(hex: pal.accentTint)
            rv.inactiveSelectionColor = NSColor(hex: pal.selBg)
            rv.activeBorderColor = NSColor(hex: pal.accent).withAlphaComponent(pal.isDark ? 0.45 : 0.30)
            rv.isEvenRow = (row % 2 == 0)
            rv.alternatingFillColor = NSColor(hex: pal.text).withAlphaComponent(pal.isDark ? 0.03 : 0.022)
            rv.hoverBackgroundColor = NSColor(hex: pal.bgElevated)
            rv.actionBgColor = NSColor(hex: pal.bgCard)
            rv.actionBorderColor = NSColor(hex: pal.border)
            rv.actionIconColor = NSColor(hex: pal.icon)
            rv.actionHoverIconColor = NSColor(hex: pal.accentText)
            rv.actionHoverBgColor = NSColor(hex: pal.isDark ? pal.bgHover : pal.accentTint)
            rv.applyActionAppearance()
            if row < cachedEntries.count {
                let path = cachedEntries[row].path
                rv.onPreview = { [weak self] in
                    self?.parent.onPreviewSelected([path])
                }
                rv.onReveal = { [weak self] in
                    self?.parent.onRevealInFinder([path])
                }
                rv.onSendToAI = { [weak self] in
                    self?.parent.onSendToAI?([path])
                }
            }
            return rv
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < cachedEntries.count, let colId = tableColumn?.identifier.rawValue else { return nil }
            let entry = cachedEntries[row]
            let pal = parent.palette
            let fs = parent.fontSize

            switch colId {
            case "name":
                let cell = NameNoteCellView()
                let icon: NSImage?
                let iconTint: NSColor?
                if entry.exists {
                    icon = cachedIcon(for: entry)
                    iconTint = nil
                } else {
                    icon = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "缺失")
                    iconTint = NSColor(hex: pal.danger)
                }
                cell.configure(entry: entry, icon: icon, iconTint: iconTint, palette: pal, fontSize: fs)
                return cell

            case "size":
                return AlignedTextCellView(
                    text: entry.sizeStr,
                    alignment: .right,
                    font: NSFont.monospacedDigitSystemFont(ofSize: max(11, fs - 1), weight: .regular),
                    color: entry.exists ? NSColor(hex: pal.textSec) : NSColor(hex: pal.danger),
                    lineBreakMode: .byTruncatingTail,
                    leading: 4,
                    trailing: 12
                )

            case "mtime":
                return AlignedTextCellView(
                    text: entry.timeStr,
                    alignment: .left,
                    font: NSFont.monospacedDigitSystemFont(ofSize: max(11, fs - 1), weight: .regular),
                    color: entry.exists ? NSColor(hex: pal.textSec) : NSColor(hex: pal.danger),
                    lineBreakMode: .byTruncatingTail,
                    leading: 12,
                    trailing: 8
                )

            case "path":
                return AlignedTextCellView(
                    text: entry.path,
                    alignment: .left,
                    font: NSFont.systemFont(ofSize: max(11, fs - 1)),
                    color: NSColor(hex: pal.textMuted),
                    lineBreakMode: .byTruncatingMiddle,
                    leading: 10,
                    trailing: 8,
                    tooltip: entry.path
                )

            default:
                return nil
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncingSelection, let table = tableView else { return }
            let paths = Set(table.selectedRowIndexes.compactMap { idx -> String? in
                idx < cachedEntries.count ? cachedEntries[idx].path : nil
            })
            DispatchQueue.main.async {
                self.parent.selectedPaths = paths
            }
        }

        func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
            let col: FileSortColumn
            switch tableColumn.identifier.rawValue {
            case "name": col = .name
            case "size": col = .size
            case "mtime": col = .mtime
            case "path": col = .path
            default: return
            }
            parent.onHeaderClick?(col)
        }

        func autoFitColumn(at index: Int) {
            guard let table = tableView,
                  index >= 0,
                  index < table.tableColumns.count else { return }
            let column = table.tableColumns[index]
            let colId = column.identifier.rawValue
            let fs = parent.fontSize

            let headerFont = NSFont.systemFont(ofSize: max(11.5, fs - 1.5), weight: .semibold)
            let headerTextW = (column.title as NSString).size(withAttributes: [.font: headerFont]).width + 24

            var widest: CGFloat = 0
            let sampleRows = cachedEntries.prefix(600)
            switch colId {
            case "name":
                let nameFont = NSFont.systemFont(ofSize: fs, weight: .regular)
                let noteFont = NSFont.systemFont(ofSize: max(10.5, fs - 2.5), weight: .medium)
                for entry in sampleRows {
                    let nameW = (entry.name as NSString).size(withAttributes: [.font: nameFont]).width
                    var noteW: CGFloat = 0
                    if !entry.note.isEmpty {
                        let rawNote = (entry.note as NSString).size(withAttributes: [.font: noteFont]).width + 12
                        noteW = 8 + min(180, rawNote)
                    }
                    // 6 leading + 18 icon + 6 gap + name + note + 10 trailing
                    widest = max(widest, 6 + 18 + 6 + nameW + noteW + 10)
                }

            case "size":
                let font = NSFont.monospacedDigitSystemFont(ofSize: max(11, fs - 1), weight: .regular)
                for entry in sampleRows {
                    let w = (entry.sizeStr as NSString).size(withAttributes: [.font: font]).width
                    widest = max(widest, 4 + w + 12)
                }

            case "mtime":
                let font = NSFont.monospacedDigitSystemFont(ofSize: max(11, fs - 1), weight: .regular)
                for entry in sampleRows {
                    let w = (entry.timeStr as NSString).size(withAttributes: [.font: font]).width
                    widest = max(widest, 12 + w + 8)
                }

            case "path":
                let font = NSFont.systemFont(ofSize: max(11, fs - 1))
                for entry in sampleRows {
                    let w = (entry.path as NSString).size(withAttributes: [.font: font]).width
                    widest = max(widest, 10 + w + 8)
                }

            default:
                return
            }

            let targetW = TableColumnAutoFitPolicy.fittedWidth(
                contentWidth: widest,
                headerWidth: headerTextW,
                minWidth: column.minWidth,
                maxWidth: column.maxWidth
            )
            column.width = targetW
            table.tile()
            table.headerView?.needsDisplay = true
        }

        @objc func handleDoubleClick() {
            let paths = currentTargetPaths()
            if !paths.isEmpty {
                parent.onOpenPaths(paths)
            }
        }

        func currentTargetPaths() -> [String] {
            guard let table = tableView else { return [] }
            let clicked = table.clickedRow
            var rows = table.selectedRowIndexes
            if clicked >= 0 && !rows.contains(clicked) {
                rows = IndexSet(integer: clicked)
            }
            return rows.compactMap { $0 < cachedEntries.count ? cachedEntries[$0].path : nil }
        }

        // MARK: - Drag & Drop

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard row < cachedEntries.count else { return nil }
            let url = URL(fileURLWithPath: cachedEntries[row].path) as NSURL
            return url
        }

        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
            let draggedPaths = rowIndexes.compactMap { $0 < cachedEntries.count ? cachedEntries[$0].path : nil }
            self.draggedRowIndices = rowIndexes
            parent.onDragStateChanged?(true, draggedPaths)

            guard let firstIdx = rowIndexes.first, firstIdx < cachedEntries.count else { return }
            let firstEntry = cachedEntries[firstIdx]
            let title = rowIndexes.count > 1 ? "\(firstEntry.name) 等 \(rowIndexes.count) 项" : firstEntry.name
            let icon = firstEntry.exists ? cachedIcon(for: firstEntry) : NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
            let pill = Self.makeCompactDragImage(title: title, icon: icon, palette: parent.palette)

            session.enumerateDraggingItems(options: [], for: tableView, classes: [NSURL.self], searchOptions: [:]) { item, idx, _ in
                if idx == 0 {
                    let frame = NSRect(
                        x: item.draggingFrame.origin.x + 12,
                        y: item.draggingFrame.origin.y + 4,
                        width: pill.size.width,
                        height: pill.size.height
                    )
                    item.setDraggingFrame(frame, contents: pill)
                } else {
                    item.imageComponentsProvider = { [] }
                }
            }
        }

        private static func makeCompactDragImage(title: String, icon: NSImage?, palette: ThemePalette) -> NSImage {
            let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor(hex: palette.textStrong)
            ]
            let textStr = NSAttributedString(string: title, attributes: attrs)
            let textW = min(220, ceil(textStr.size().width))
            let height: CGFloat = 26
            let width = 10 + 16 + 6 + textW + 12

            return NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
                let bgRect = rect.insetBy(dx: 0.5, dy: 0.5)
                let path = NSBezierPath(roundedRect: bgRect, xRadius: 6, yRadius: 6)
                NSColor(hex: palette.bgCard).withAlphaComponent(0.95).setFill()
                path.fill()
                NSColor(hex: palette.accent).withAlphaComponent(0.75).setStroke()
                path.lineWidth = 1
                path.stroke()

                if let ic = icon {
                    ic.draw(in: NSRect(x: 8, y: (height - 16) / 2, width: 16, height: 16))
                }
                let textH = textStr.size().height
                textStr.draw(in: NSRect(x: 30, y: (height - textH) / 2, width: textW, height: textH))
                return true
            }
        }

        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            self.draggedRowIndices = []
            parent.onDragStateChanged?(false, [])
        }

        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
            guard parent.isWorkspaceMode else { return [] }
            if info.draggingSource as? NSTableView === tableView {
                let targetRow = max(0, min(row, cachedEntries.count))
                tableView.setDropRow(targetRow, dropOperation: .above)
                return .move
            }
            tableView.setDropRow(-1, dropOperation: .on)
            return .copy
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            guard parent.isWorkspaceMode else { return false }
            let pb = info.draggingPasteboard

            if info.draggingSource as? NSTableView === tableView, !self.draggedRowIndices.isEmpty {
                let idxs = self.draggedRowIndices
                self.draggedRowIndices = []
                parent.onReorderRows?(idxs, row)
                return true
            }

            var dropped: [String] = []
            if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
                dropped.append(contentsOf: urls.map { $0.path })
            } else if let str = pb.string(forType: .string) {
                for line in str.components(separatedBy: .newlines) {
                    let clean = cleanImportedPath(line)
                    if !clean.isEmpty { dropped.append(clean) }
                }
            }
            if !dropped.isEmpty {
                parent.onDropExternalPaths(dropped)
                return true
            }
            return false
        }

    }
}
