import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

struct FileTableView: NSViewRepresentable {
    let entries: [FileEntry]
    @Binding var selectedPaths: Set<String>
    let palette: ThemePalette
    let fontSize: CGFloat
    let isWorkspaceMode: Bool
    var isGlobalSearchMode: Bool = false
    let isActive: Bool
    var focusTrigger: Int = 0
    let allWorkspaces: [WorkspaceSummary]
    let currentWorkspace: String

    var onOpenPaths: ([String]) -> Void
    var onDropExternalPaths: ([String]) -> Void
    var onReorderRows: ((IndexSet, Int) -> Void)?
    var onDeleteSelected: (() -> Void)?
    var onUndoRemove: (() -> Void)?
    var onMoveRows: ((Bool) -> Void)?
    var onTypeToFilter: ((String) -> Void)?
    var onCopyFiles: ([String]) -> Void
    var onCopyPaths: ([String]) -> Void
    var onPasteFiles: (() -> Void)?
    var onRevealInFinder: ([String]) -> Void
    var onPreviewSelected: ([String]) -> Void
    var onEditNotes: ([String]) -> Void
    var onRenameFile: ((String) -> Void)?
    var onSaveAsNewWorkspace: (() -> Void)?
    var onJumpToWorkspace: ((String, String) -> Void)?
    var onSendToAI: (([String]) -> Void)?
    var onTransferToWorkspace: (String, [String], Bool) -> Void
    var onMoveToTrash: ([String]) -> Void
    var onHeaderClick: ((FileSortColumn) -> Void)?
    var onDragStateChanged: ((Bool, [String]) -> Void)?

    private static func diffRemovedIndices(from oldList: [FileEntry], to newList: [FileEntry]) -> IndexSet? {
        guard oldList.count > newList.count, !newList.isEmpty else { return nil }
        var removed = IndexSet()
        var j = 0
        for (i, item) in oldList.enumerated() {
            if j < newList.count && item == newList[j] {
                j += 1
            } else {
                removed.insert(i)
            }
        }
        return j == newList.count && !removed.isEmpty ? removed : nil
    }

    private static func diffInsertedIndices(from oldList: [FileEntry], to newList: [FileEntry]) -> IndexSet? {
        guard newList.count > oldList.count, !oldList.isEmpty else { return nil }
        var inserted = IndexSet()
        var i = 0
        for (j, item) in newList.enumerated() {
            if i < oldList.count && item == oldList[i] {
                i += 1
            } else {
                inserted.insert(j)
            }
        }
        return i == oldList.count && !inserted.isEmpty ? inserted : nil
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = NSColor(hex: palette.bgCard)

        let table = InteractiveTableView()
        table.coordinator = context.coordinator
        table.style = .inset
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = false
        table.allowsColumnResizing = true
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.gridStyleMask = []
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        table.draggingDestinationFeedbackStyle = .regular

        let cols: [(id: String, title: String, width: CGFloat, minWidth: CGFloat, maxWidth: CGFloat?, align: NSTextAlignment, isLast: Bool)] = [
            ("name", "名称", 290, 180, nil, .left, false),
            ("size", "大小", 96, 84, 120, .right, false),
            ("mtime", "修改时间", 168, 152, 200, .left, false),
            ("path", "路径", 320, 160, nil, .left, true)
        ]

        for col in cols {
            let tc = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(col.id))
            tc.title = col.title
            tc.width = col.width
            tc.minWidth = col.minWidth
            if let mx = col.maxWidth { tc.maxWidth = mx }
            let hCell = StyledHeaderCell(textCell: col.title)
            hCell.alignment = col.align
            hCell.palette = palette
            hCell.fontSize = fontSize
            hCell.isLastColumn = col.isLast
            hCell.colId = col.id
            tc.headerCell = hCell
            table.addTableColumn(tc)
        }

        let saveKey = isWorkspaceMode ? "WorkspaceManagerPro.wsTableCols.v1" : "WorkspaceManagerPro.histTableCols.v1"
        table.autosaveName = NSTableView.AutosaveName(saveKey)
        table.autosaveTableColumns = true

        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.handleDoubleClick)

        var draggedTypes: [NSPasteboard.PasteboardType] = [.fileURL, .string]
        if isWorkspaceMode {
            draggedTypes.append(Coordinator.internalRowDragType)
        }
        table.registerForDraggedTypes(draggedTypes)
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        table.setDraggingSourceOperationMask(.copy, forLocal: false)

        let header = table.headerView
        header?.wantsLayer = true

        scroll.documentView = table
        context.coordinator.tableView = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coord = context.coordinator
        coord.parent = self
        scroll.isHidden = !isActive
        guard let table = coord.tableView else { return }

        if coord.lastFocusTrigger != focusTrigger {
            coord.lastFocusTrigger = focusTrigger
            if isActive {
                DispatchQueue.main.async {
                    table.window?.makeFirstResponder(table)
                    if table.selectedRowIndexes.isEmpty && table.numberOfRows > 0 {
                        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                        table.scrollRowToVisible(0)
                    }
                }
            }
        }

        scroll.backgroundColor = NSColor(hex: palette.bgCard)
        table.backgroundColor = .clear
        table.gridColor = NSColor(hex: palette.divider)
        table.rowHeight = max(26, fontSize + 12)
        for tc in table.tableColumns {
            if let hCell = tc.headerCell as? StyledHeaderCell {
                hCell.palette = palette
                hCell.fontSize = fontSize
            }
        }
        table.headerView?.needsDisplay = true

        let prevEntries = coord.cachedEntries
        let appearanceChanged = coord.cachedTheme != palette.name || coord.cachedFontSize != fontSize
        let dataChanged = prevEntries != entries || appearanceChanged
        coord.cachedEntries = entries
        coord.cachedTheme = palette.name
        coord.cachedFontSize = fontSize

        if dataChanged {
            coord.isSyncingSelection = true
            if !appearanceChanged,
               let removedIndices = Self.diffRemovedIndices(from: prevEntries, to: entries) {
                table.removeRows(at: removedIndices, withAnimation: [])
            } else if !appearanceChanged,
                      let insertedIndices = Self.diffInsertedIndices(from: prevEntries, to: entries) {
                table.insertRows(at: insertedIndices, withAnimation: [])
            } else {
                table.reloadData()
            }
            let indexSet = NSMutableIndexSet()
            for (idx, item) in entries.enumerated() where selectedPaths.contains(item.path) {
                indexSet.add(idx)
            }
            table.selectRowIndexes(indexSet as IndexSet, byExtendingSelection: false)
            coord.isSyncingSelection = false
        } else {
            let currentTableSelection = Set(table.selectedRowIndexes.compactMap { idx -> String? in
                idx < entries.count ? entries[idx].path : nil
            })
            if currentTableSelection != selectedPaths {
                coord.isSyncingSelection = true
                let indexSet = NSMutableIndexSet()
                for (idx, item) in entries.enumerated() where selectedPaths.contains(item.path) {
                    indexSet.add(idx)
                }
                table.selectRowIndexes(indexSet as IndexSet, byExtendingSelection: false)
                if let firstRow = (indexSet as IndexSet).first {
                    table.scrollRowToVisible(firstRow)
                }
                coord.isSyncingSelection = false
            }
        }
    }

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

        // MARK: - Context Menu

        private func makeMenuTitle(_ title: String, symbol: String) -> NSAttributedString {
            MenuHelper.attributedTitle(title, symbol: symbol)
        }

        func buildContextMenu(for paths: [String]) -> NSMenu? {
            guard !paths.isEmpty else { return nil }
            let menu = NSMenu()

            let openItem = NSMenuItem(title: "打开文件", action: #selector(ctxOpen), keyEquivalent: "\r")
            openItem.keyEquivalentModifierMask = []
            openItem.attributedTitle = makeMenuTitle("打开文件", symbol: "arrow.up.right.square")
            openItem.target = self
            openItem.representedObject = paths
            menu.addItem(openItem)

            let revealItem = NSMenuItem(title: "在访达中定位", action: #selector(ctxReveal), keyEquivalent: "\r")
            revealItem.keyEquivalentModifierMask = [.command]
            revealItem.attributedTitle = makeMenuTitle("在访达中定位", symbol: "folder")
            revealItem.target = self
            revealItem.representedObject = paths
            menu.addItem(revealItem)

            if parent.isGlobalSearchMode, paths.count == 1,
               let entry = cachedEntries.first(where: { $0.path == paths[0] }),
               !entry.sourceWorkspace.isEmpty {
                let jumpItem = NSMenuItem(title: "定位到工作区「\(entry.sourceWorkspace)」", action: #selector(ctxJumpToWs(_:)), keyEquivalent: "")
                jumpItem.attributedTitle = makeMenuTitle("定位到工作区「\(entry.sourceWorkspace)」", symbol: "arrow.right.circle")
                jumpItem.target = self
                jumpItem.representedObject = (entry.sourceWorkspace, entry.path)
                menu.addItem(jumpItem)
            }

            let aiItem = NSMenuItem(title: "发送到 AI 分析", action: #selector(ctxSendToAI), keyEquivalent: "")
            aiItem.attributedTitle = makeMenuTitle("发送到 AI 分析", symbol: "sparkles")
            aiItem.target = self
            aiItem.representedObject = paths
            menu.addItem(aiItem)

            if parent.isWorkspaceMode {
                let noteItem = NSMenuItem(title: "添加 / 编辑备注...", action: #selector(ctxEditNote), keyEquivalent: "")
                noteItem.attributedTitle = makeMenuTitle("添加 / 编辑备注...", symbol: "note.text")
                noteItem.target = self
                noteItem.representedObject = paths
                menu.addItem(noteItem)

                if paths.count == 1, FileManager.default.fileExists(atPath: paths[0]) {
                    let renameItem = NSMenuItem(title: "重命名磁盘原文件...", action: #selector(ctxRenameFile), keyEquivalent: "\r")
                    renameItem.keyEquivalentModifierMask = [.option]
                    renameItem.attributedTitle = makeMenuTitle("重命名磁盘原文件...", symbol: "pencil")
                    renameItem.target = self
                    renameItem.representedObject = paths[0]
                    menu.addItem(renameItem)
                }
            }

            menu.addItem(.separator())

            let otherWorkspaces = parent.allWorkspaces.filter { !parent.isWorkspaceMode || $0.name != parent.currentWorkspace }
            if !otherWorkspaces.isEmpty || !parent.isWorkspaceMode {
                let hasPinned = otherWorkspaces.contains { $0.isPinned }
                let copyWsMenu = NSMenu()
                if !parent.isWorkspaceMode {
                    let newWsItem = MenuHelper.item(
                        "新建工作区并保存...",
                        symbol: "plus",
                        reserveIconSpace: true,
                        target: self,
                        action: #selector(ctxSaveAsNewWorkspace),
                        keyEquivalent: "s",
                        modifiers: [.command]
                    )
                    copyWsMenu.addItem(newWsItem)
                    if !otherWorkspaces.isEmpty {
                        copyWsMenu.addItem(.separator())
                    }
                }
                for ws in otherWorkspaces {
                    let mi = NSMenuItem(title: ws.name, action: #selector(ctxCopyToWs(_:)), keyEquivalent: "")
                    if ws.isPinned || hasPinned || !parent.isWorkspaceMode {
                        mi.attributedTitle = MenuHelper.attributedTitle(ws.name, symbol: ws.isPinned ? "pin.fill" : nil)
                    }
                    mi.target = self
                    mi.representedObject = (ws.name, paths)
                    copyWsMenu.addItem(mi)
                }
                let copyWsRoot = NSMenuItem(title: "复制到工作区", action: nil, keyEquivalent: "")
                copyWsRoot.attributedTitle = makeMenuTitle("复制到工作区", symbol: "doc.on.doc")
                copyWsRoot.submenu = copyWsMenu
                menu.addItem(copyWsRoot)

                if parent.isWorkspaceMode && !otherWorkspaces.isEmpty {
                    let moveWsMenu = NSMenu()
                    for ws in otherWorkspaces {
                        let mi = NSMenuItem(title: ws.name, action: #selector(ctxMoveToWs(_:)), keyEquivalent: "")
                        if ws.isPinned || hasPinned {
                            mi.attributedTitle = MenuHelper.attributedTitle(ws.name, symbol: ws.isPinned ? "pin.fill" : nil)
                        }
                        mi.target = self
                        mi.representedObject = (ws.name, paths)
                        moveWsMenu.addItem(mi)
                    }
                    let moveWsRoot = NSMenuItem(title: "移动到工作区", action: nil, keyEquivalent: "")
                    moveWsRoot.attributedTitle = makeMenuTitle("移动到工作区", symbol: "arrow.right.doc.on.clipboard")
                    moveWsRoot.submenu = moveWsMenu
                    menu.addItem(moveWsRoot)
                }
                menu.addItem(.separator())
            }

            let copyPathItem = NSMenuItem(title: "复制文件路径", action: #selector(ctxCopyPaths), keyEquivalent: "c")
            copyPathItem.keyEquivalentModifierMask = [.command, .shift]
            copyPathItem.attributedTitle = makeMenuTitle("复制文件路径", symbol: "link")
            copyPathItem.target = self
            copyPathItem.representedObject = paths
            menu.addItem(copyPathItem)

            let copyObjItem = NSMenuItem(title: "复制文件对象", action: #selector(ctxCopyFiles), keyEquivalent: "c")
            copyObjItem.keyEquivalentModifierMask = [.command]
            copyObjItem.attributedTitle = makeMenuTitle("复制文件对象", symbol: "doc.on.clipboard")
            copyObjItem.target = self
            copyObjItem.representedObject = paths
            menu.addItem(copyObjItem)

            menu.addItem(.separator())

            if parent.isWorkspaceMode && !parent.isGlobalSearchMode {
                let removeItem = NSMenuItem(title: "从工作区移除", action: #selector(ctxRemove), keyEquivalent: "\u{8}")
                removeItem.keyEquivalentModifierMask = []
                removeItem.attributedTitle = makeMenuTitle("从工作区移除", symbol: "minus.circle")
                removeItem.target = self
                menu.addItem(removeItem)
            }

            let trashItem = NSMenuItem(title: "移到废纸篓", action: #selector(ctxTrash), keyEquivalent: "")
            trashItem.attributedTitle = makeMenuTitle("移到废纸篓", symbol: "trash")
            trashItem.target = self
            trashItem.representedObject = paths
            menu.addItem(trashItem)

            return menu
        }

        @objc private func ctxOpen(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onOpenPaths(paths) }
        }

        @objc private func ctxReveal(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onRevealInFinder(paths) }
        }

        @objc private func ctxEditNote(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onEditNotes(paths) }
        }

        @objc private func ctxRenameFile(_ sender: NSMenuItem) {
            if let path = sender.representedObject as? String { parent.onRenameFile?(path) }
        }

        @objc private func ctxSaveAsNewWorkspace() {
            parent.onSaveAsNewWorkspace?()
        }

        @objc private func ctxJumpToWs(_ sender: NSMenuItem) {
            if let pair = sender.representedObject as? (String, String) {
                parent.onJumpToWorkspace?(pair.0, pair.1)
            }
        }

        @objc private func ctxSendToAI(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] {
                parent.onSendToAI?(paths)
            }
        }

        @objc private func ctxCopyToWs(_ sender: NSMenuItem) {
            if let (ws, paths) = sender.representedObject as? (String, [String]) {
                parent.onTransferToWorkspace(ws, paths, false)
            }
        }

        @objc private func ctxMoveToWs(_ sender: NSMenuItem) {
            if let (ws, paths) = sender.representedObject as? (String, [String]) {
                parent.onTransferToWorkspace(ws, paths, true)
            }
        }

        @objc private func ctxCopyPaths(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onCopyPaths(paths) }
        }

        @objc private func ctxCopyFiles(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onCopyFiles(paths) }
        }

        @objc private func ctxRemove() {
            parent.onDeleteSelected?()
        }

        @objc private func ctxTrash(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onMoveToTrash(paths) }
        }
    }
}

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
