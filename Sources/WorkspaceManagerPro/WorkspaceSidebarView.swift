import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

final class SidebarLocalState: ObservableObject {
    @Published var newWorkspaceName: String = ""
    @Published var showNewWorkspaceInput: Bool = false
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
            HStack(spacing: 6) {
                Text("工作区")
                    .font(.system(size: max(12, state.fontSize - 1), weight: .semibold))
                    .foregroundStyle(Color(hex: pal.textSec))
                Spacer()
                if state.showCommandHints {
                    shortcutKeycap("⌘N", pal: pal)
                }
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        local.showNewWorkspaceInput.toggle()
                    }
                    if local.showNewWorkspaceInput {
                        DispatchQueue.main.async { isNewWsFocused = true }
                    }
                } label: {
                    Image(systemName: local.showNewWorkspaceInput ? "xmark" : "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.icon))
                        .frame(width: 22, height: 22)
                        .background(Color(hex: pal.bgElevated))
                        .cornerRadius(5)
                }
                .buttonStyle(.plain)
                .help("新建工作区 (⌘N)")
            }

            if local.showNewWorkspaceInput {
                HStack(spacing: 6) {
                    TextField("新工作区名称…", text: $local.newWorkspaceName)
                        .focused($isNewWsFocused)
                        .textFieldStyle(.plain)
                        .clearInputOnEscape($local.newWorkspaceName)
                        .onExitCommand {
                            local.showNewWorkspaceInput = false
                        }
                        .font(.system(size: max(12, state.fontSize - 1)))
                        .foregroundStyle(Color(hex: pal.text))
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(Color(hex: pal.bgElevated))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(hex: pal.accent).opacity(0.6), lineWidth: 1)
                        )
                        .cornerRadius(6)
                        .onSubmit {
                            submitNewWorkspace()
                        }

                    Button("创建") {
                        submitNewWorkspace()
                    }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: max(11.5, state.fontSize - 1.5), height: 28))
                    .disabled(local.newWorkspaceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            GeometryReader { scrollGeo in
                ScrollView(.vertical, showsIndicators: true) {
                    ZStack(alignment: .topLeading) {
                        RightClickMenuOverlay {
                            buildBlankAreaMenu()
                        }
                        if pinnedList.isEmpty && normalList.isEmpty {
                            VStack(spacing: 6) {
                                Image(systemName: "folder.badge.plus")
                                    .font(.system(size: 20))
                                    .foregroundStyle(Color(hex: pal.textMuted))
                                Text("点击右上角 + 新建")
                                    .font(.system(size: max(11.5, state.fontSize - 2)))
                                    .foregroundStyle(Color(hex: pal.textMuted))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 48)
                        } else {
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
                    }
                    .frame(minWidth: scrollGeo.size.width, minHeight: scrollGeo.size.height, alignment: .topLeading)
                }
            }
        }
        .onChange(of: state.focusNewWorkspaceTrigger) { _ in
            local.showNewWorkspaceInput = true
            DispatchQueue.main.async { isNewWsFocused = true }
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
        .overlay(
            SidebarHoverAnchorOverlay(
                content: Self.hoverContent(for: ws),
                palette: pal,
                sidebarWidth: state.sidebarWidth,
                enabled: state.inlineEditingWorkspaceName == nil && local.draggingWsName == nil
            )
        )
        .onTapGesture {
            SidebarHoverCardPresenter.shared.hideImmediately()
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
        let trimmed = local.newWorkspaceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        local.newWorkspaceName = ""
        local.showNewWorkspaceInput = false
        isNewWsFocused = false
        NSApp.keyWindow?.makeFirstResponder(nil)
        state.createWorkspace(name: trimmed)
    }

    static func hoverContent(for ws: WorkspaceSummary) -> SidebarHoverContent {
        var meta: [SidebarHoverMetaItem] = [
            SidebarHoverMetaItem(symbol: "folder", text: "\(ws.fileCount) 个文件"),
            SidebarHoverMetaItem(symbol: "clock", text: "更新于 \(HoverTimestampFormatter.format(ws.mtime))")
        ]
        if ws.isPinned {
            meta.append(SidebarHoverMetaItem(symbol: "pin.fill", text: "已置顶"))
        }
        return SidebarHoverContent(
            id: "ws.\(ws.name)",
            title: ws.name,
            metadata: meta
        )
    }

    private func buildRowMenu(for ws: WorkspaceSummary) -> NSMenu {
        if state.selectedWorkspaceName != ws.name {
            state.selectWorkspace(ws.name)
        }
        let menu = NSMenu()
        menu.addItem(ActionMenuItem("全部打开", symbol: "play.fill", keyEquivalent: "\r") {
            state.selectWorkspace(ws.name)
            state.launchSelectedWorkspaces()
        })
        menu.addItem(ActionMenuItem(
            ws.isPinned ? "取消置顶" : "置顶",
            symbol: ws.isPinned ? "pin.slash" : "pin"
        ) {
            state.togglePinWorkspace(ws.name)
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("重命名…", symbol: "pencil", keyEquivalent: "\r", modifiers: [.option]) {
            local.editingNewName = ws.name
            state.inlineEditingWorkspaceName = ws.name
        })
        menu.addItem(ActionMenuItem("导出…", symbol: "square.and.arrow.up") {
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
        menu.addItem(ActionMenuItem("新建工作区", symbol: "plus", keyEquivalent: "n", modifiers: [.command]) {
            local.showNewWorkspaceInput = true
            DispatchQueue.main.async { isNewWsFocused = true }
        })
        menu.addItem(ActionMenuItem("导入工作区…", symbol: "square.and.arrow.down") {
            state.importWorkspace()
        })
        menu.addItem(ActionMenuItem("按修改时间排序", symbol: "arrow.up.arrow.down") {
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

