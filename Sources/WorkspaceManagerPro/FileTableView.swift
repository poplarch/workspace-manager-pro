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
        // Disable built-in zebra striping so empty rows below the last file don't paint gray stripes.
        table.usesAlternatingRowBackgroundColors = false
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
            ("name", "名称", 290, 180, 640, .left, false),
            ("size", "大小", 96, 84, 160, .right, false),
            ("mtime", isWorkspaceMode ? "修改时间" : "最近活动", 176, 152, 280, .left, false),
            ("path", "路径", 320, 160, 1200, .left, true)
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

        let header = AutoFitTableHeaderView()
        header.wantsLayer = true
        let coordinator = context.coordinator
        header.onDoubleClickDivider = { [weak coordinator] colIndex in
            coordinator?.autoFitColumn(at: colIndex)
        }
        table.headerView = header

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
        if !isActive {
            table.clearHoveredRow()
        } else if appearanceChanged || dataChanged {
            DispatchQueue.main.async {
                table.refreshHoverState()
            }
        }
    }

}
