import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

private final class SidebarLocalState: ObservableObject {
    @Published var newWorkspaceName: String = ""
    @Published var dropTargetWs: String? = nil
    @Published var reorderInsertTarget: (name: String, after: Bool)? = nil
    @Published var draggingWsName: String? = nil
    @Published var editingNewName: String = ""
    var lastTapWs: String = ""
    var lastTapTime: Date = .distantPast
}

struct WorkspaceSidebarView: View {
    @ObservedObject var state: AppState
    @StateObject private var local = SidebarLocalState()
    @FocusState private var isNewWsFocused: Bool
    @FocusState private var editingWsFocus: String?

    private var pinnedList: [WorkspaceSummary] {
        state.workspaces.filter { $0.isPinned }
    }

    private var normalList: [WorkspaceSummary] {
        state.workspaces.filter { !$0.isPinned }
    }

    var body: some View {
        let pal = state.palette
        VStack(alignment: .leading, spacing: 8) {
            Text("工作区列表")
                .font(.system(size: max(12, state.fontSize - 1), weight: .semibold))
                .foregroundColor(Color(hex: pal.textSec))

            GeometryReader { scrollGeo in
                ScrollView(.vertical, showsIndicators: true) {
                    ZStack(alignment: .topLeading) {
                        RightClickMenuOverlay {
                            buildBlankAreaMenu()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(pinnedList.enumerated()), id: \.element) { idx, ws in
                                workspaceRow(ws, pal: pal, index: idx)
                            }

                            if !pinnedList.isEmpty && !normalList.isEmpty {
                                Rectangle()
                                    .fill(Color(hex: pal.divider))
                                    .frame(height: 1)
                                    .padding(.vertical, 3)
                            }

                            ForEach(Array(normalList.enumerated()), id: \.element) { idx, ws in
                                workspaceRow(ws, pal: pal, index: pinnedList.count + idx)
                            }
                        }
                        .padding(2)
                    }
                    .frame(minWidth: scrollGeo.size.width, minHeight: scrollGeo.size.height, alignment: .topLeading)
                }
            }

            HStack(spacing: 6) {
                TextField("新工作区名称...", text: $local.newWorkspaceName)
                    .focused($isNewWsFocused)
                    .textFieldStyle(.plain)
                    .clearInputOnEscape($local.newWorkspaceName)
                    .font(.system(size: state.fontSize))
                    .foregroundColor(Color(hex: pal.text))
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(Color(hex: pal.bgCard))
                    .overlay(alignment: .trailing) {
                        if state.showCommandHints {
                            shortcutKeycap("⌘N", pal: pal)
                                .padding(.trailing, 8)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(hex: pal.border), lineWidth: 1)
                    )
                    .cornerRadius(6)
                    .onSubmit {
                        submitNewWorkspace()
                    }

                Button("新建") {
                    submitNewWorkspace()
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: state.fontSize))
                .frame(height: 34)
            }
        }
        .onChange(of: state.focusNewWorkspaceTrigger) { _ in
            isNewWsFocused = true
        }
        .onChange(of: state.inlineEditingWorkspaceName) { target in
            if let target = target {
                DispatchQueue.main.async {
                    editingWsFocus = target
                }
            } else {
                editingWsFocus = nil
            }
        }
        .padding(12)
        .background(Color(hex: pal.bgCard))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: pal.borderLight), lineWidth: 1)
        )
        .cornerRadius(12)
    }

    @ViewBuilder
    private func shortcutKeycap(_ label: String, pal: ThemePalette) -> some View {
        Text(label)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundColor(Color(hex: pal.textSec))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(hex: pal.badgeBg))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color(hex: pal.borderLight), lineWidth: 1)
            )
    }

    @ViewBuilder
    private func workspaceRow(_ ws: WorkspaceSummary, pal: ThemePalette, index: Int) -> some View {
        let isSelected = state.selectedWorkspaceName == ws.name
        let isDropHover = local.dropTargetWs == ws.name
        let insertAbove = local.reorderInsertTarget?.name == ws.name && local.reorderInsertTarget?.after == false
        let insertBelow = local.reorderInsertTarget?.name == ws.name && local.reorderInsertTarget?.after == true

        HStack(spacing: 6) {
            if state.inlineEditingWorkspaceName == ws.name {
                TextField("", text: $local.editingNewName, onCommit: {
                    let target = ws.name
                    let next = local.editingNewName
                    state.inlineEditingWorkspaceName = nil
                    state.renameWorkspace(oldName: target, newName: next)
                })
                .focused($editingWsFocus, equals: ws.name)
                .clearInputOnEscape($local.editingNewName)
                .onExitCommand {
                    state.inlineEditingWorkspaceName = nil
                }
                .textFieldStyle(.plain)
                .font(.system(size: state.fontSize))
                .foregroundColor(Color(hex: pal.textStrong))
            } else {
                Text(ws.name)
                    .font(.system(size: state.fontSize, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(Color(hex: isSelected ? pal.textStrong : pal.text))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 6)

            if state.showCommandHints && index < 9 {
                shortcutKeycap("⌘\(index + 1)", pal: pal)
            } else {
                if ws.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: pal.icon))
                        .fixedSize()
                        .frame(width: 14, alignment: .center)
                }

                Text("\(ws.fileCount)")
                    .font(.system(size: max(11, state.fontSize - 2), weight: .semibold).monospacedDigit())
                    .foregroundColor(Color(hex: pal.textSec))
                    .frame(minWidth: 20, alignment: .trailing)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    isDropHover ? Color(hex: pal.accentTint)
                        : (isSelected ? Color(hex: pal.accentTint) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    isDropHover ? Color(hex: pal.accent)
                        : (isSelected ? Color(hex: pal.accent).opacity(pal.isDark ? 0.45 : 0.30) : Color.clear),
                    lineWidth: 1
                )
        )
        .overlay(alignment: .top) {
            if insertAbove {
                insertionLine(pal: pal)
                    .offset(y: -2)
            }
        }
        .overlay(alignment: .bottom) {
            if insertBelow {
                insertionLine(pal: pal)
                    .offset(y: 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            NSApp.keyWindow?.makeFirstResponder(nil)
            let now = Date()
            let isDouble = (local.lastTapWs == ws.name && now.timeIntervalSince(local.lastTapTime) <= NSEvent.doubleClickInterval)
            local.lastTapWs = ws.name
            local.lastTapTime = now
            if state.selectedWorkspaceName != ws.name {
                state.selectWorkspace(ws.name)
            }
            if isDouble {
                state.launchSelectedWorkspaces()
            }
        }
        .overlay(
            RightClickMenuOverlay {
                buildRowMenu(for: ws)
            }
        )
        .onDrag {
            local.draggingWsName = ws.name
            return NSItemProvider(object: ws.name as NSString)
        }
        .onDrop(
            of: [UTType.fileURL, UTType.url, UTType.text],
            delegate: WorkspaceRowDropDelegate(
                ws: ws,
                state: state,
                local: local,
                onReorder: { src, dst, after in
                    reorderDraggedWorkspace(src: src, dst: dst, after: after)
                },
                onFileDrop: { providers, target in
                    handleFileDrop(providers: providers, targetWs: target)
                }
            )
        )
    }

    private func submitNewWorkspace() {
        let name = local.newWorkspaceName
        local.newWorkspaceName = ""
        isNewWsFocused = false
        NSApp.keyWindow?.makeFirstResponder(nil)
        state.createWorkspace(name: name)
    }

    private func buildRowMenu(for ws: WorkspaceSummary) -> NSMenu {
        if state.selectedWorkspaceName != ws.name {
            state.selectWorkspace(ws.name)
        }
        let menu = NSMenu()
        menu.addItem(ActionMenuItem("启动工作区", symbol: "play.fill", keyEquivalent: "\r") {
            state.selectWorkspace(ws.name)
            state.launchSelectedWorkspaces()
        })
        menu.addItem(ActionMenuItem(
            ws.isPinned ? "取消置顶" : "置顶工作区",
            symbol: ws.isPinned ? "pin.slash" : "pin"
        ) {
            state.togglePinWorkspace(ws.name)
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("重命名...", symbol: "pencil", keyEquivalent: "\r", modifiers: [.option]) {
            local.editingNewName = ws.name
            state.inlineEditingWorkspaceName = ws.name
        })
        menu.addItem(ActionMenuItem("导出工作区...", symbol: "square.and.arrow.up") {
            state.selectWorkspace(ws.name)
            state.exportCurrentWorkspace()
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("删除工作区", symbol: "trash") {
            state.deleteWorkspace(ws.name)
        })
        return menu
    }

    private func buildBlankAreaMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ActionMenuItem("新建工作区", symbol: "plus") {
            isNewWsFocused = true
        })
        menu.addItem(ActionMenuItem("导入工作区...", symbol: "square.and.arrow.down") {
            state.importWorkspace()
        })
        menu.addItem(ActionMenuItem("按最近修改时间排序", symbol: "arrow.up.arrow.down") {
            let ordered = state.workspaces.sorted { a, b in
                if a.isPinned != b.isPinned { return a.isPinned }
                return a.mtime > b.mtime
            }.map { $0.name }
            state.reorderWorkspaces(orderedNames: ordered)
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("打开数据目录", symbol: "folder") {
            NSWorkspace.shared.open(state.repo.sessionDir)
        })
        return menu
    }

    @ViewBuilder
    private func insertionLine(pal: ThemePalette) -> some View {
        HStack(spacing: 0) {
            Circle()
                .fill(Color(hex: pal.accent))
                .frame(width: 6, height: 6)
            Rectangle()
                .fill(Color(hex: pal.accent))
                .frame(height: 2)
        }
        .padding(.horizontal, 4)
    }

    private func reorderDraggedWorkspace(src: String, dst: String, after: Bool) {
        var names = state.workspaces.map { $0.name }
        guard let fromIdx = names.firstIndex(of: src),
              names.contains(dst) else { return }
        let srcPinned = state.repo.isPinned(src)
        let dstPinned = state.repo.isPinned(dst)
        guard srcPinned == dstPinned else { return }

        names.remove(at: fromIdx)
        guard let dstIdxAfterRemove = names.firstIndex(of: dst) else { return }
        let insertIdx = after ? dstIdxAfterRemove + 1 : dstIdxAfterRemove
        names.insert(src, at: min(names.count, max(0, insertIdx)))
        state.reorderWorkspaces(orderedNames: names)
    }

    private func handleFileDrop(providers: [NSItemProvider], targetWs: String) {
        let lock = NSLock()
        var collected: [String] = []
        let group = DispatchGroup()
        for prov in providers {
            if prov.canLoadObject(ofClass: URL.self) {
                group.enter()
                _ = prov.loadObject(ofClass: URL.self) { url, _ in
                    defer { group.leave() }
                    if let p = url?.path, !p.isEmpty {
                        lock.lock()
                        collected.append(p)
                        lock.unlock()
                    }
                }
            } else if prov.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                prov.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    var resolved: String?
                    if let url = item as? URL {
                        resolved = url.path
                    } else if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        resolved = url.path
                    } else if let str = item as? String, let url = URL(string: str) {
                        resolved = url.path
                    }
                    if let p = resolved, !p.isEmpty {
                        lock.lock()
                        collected.append(p)
                        lock.unlock()
                    }
                }
            }
        }
        group.notify(queue: .main) {
            if !collected.isEmpty {
                state.addPaths(collected, toWorkspace: targetWs)
                state.onHistoryDragState(active: false)
            }
        }
    }
}

private struct WorkspaceRowDropDelegate: DropDelegate {
    let ws: WorkspaceSummary
    let state: AppState
    let local: SidebarLocalState
    let onReorder: (String, String, Bool) -> Void
    let onFileDrop: ([NSItemProvider], String) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        if let src = local.draggingWsName {
            return state.repo.isPinned(src) == ws.isPinned
        }
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if let src = local.draggingWsName {
            guard state.repo.isPinned(src) == ws.isPinned else {
                local.reorderInsertTarget = nil
                return DropProposal(operation: .forbidden)
            }
            if src != ws.name {
                let after = info.location.y >= 18
                local.reorderInsertTarget = (ws.name, after)
            } else {
                local.reorderInsertTarget = nil
            }
            local.dropTargetWs = nil
            return DropProposal(operation: .move)
        }
        local.reorderInsertTarget = nil
        local.dropTargetWs = ws.name
        let isMove = state.activeTab == .workspaces && !state.activeDraggedPaths.isEmpty && ws.name != state.selectedWorkspaceName && !NSEvent.modifierFlags.contains(.option)
        return DropProposal(operation: isMove ? .move : .copy)
    }

    func dropExited(info: DropInfo) {
        if local.dropTargetWs == ws.name {
            local.dropTargetWs = nil
        }
        if local.reorderInsertTarget?.name == ws.name {
            local.reorderInsertTarget = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        let insertAfter = local.reorderInsertTarget?.after ?? false
        local.dropTargetWs = nil
        local.reorderInsertTarget = nil

        if let srcName = local.draggingWsName {
            local.draggingWsName = nil
            if srcName != ws.name && state.repo.isPinned(srcName) == ws.isPinned {
                onReorder(srcName, ws.name, insertAfter)
            }
            return true
        }

        if !state.activeDraggedPaths.isEmpty {
            let paths = state.activeDraggedPaths
            state.activeDraggedPaths = []
            if state.activeTab == .workspaces && ws.name != state.selectedWorkspaceName {
                let isCopy = NSEvent.modifierFlags.contains(.option)
                state.transferPaths(paths, toWorkspace: ws.name, move: !isCopy)
            } else {
                state.addPaths(paths, toWorkspace: ws.name)
            }
            state.onHistoryDragState(active: false)
            return true
        }

        let providers = info.itemProviders(for: [UTType.fileURL, UTType.url, UTType.text])
        onFileDrop(providers, ws.name)
        return true
    }
}
