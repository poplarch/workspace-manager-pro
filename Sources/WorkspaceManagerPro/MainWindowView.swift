import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

private final class MainWindowLocalState: ObservableObject {
    @Published var emptyDropTargeted: Bool = false
    @Published var dragStartWidth: CGFloat? = nil
}

struct MainWindowView: View {
    @ObservedObject var state: AppState
    @FocusState private var wsFilterFocused: Bool
    @FocusState private var histFilterFocused: Bool
    @StateObject private var local = MainWindowLocalState()

    var body: some View {
        let pal = state.palette
        VStack(spacing: 0) {
            topNavBar(pal: pal)
                .layoutPriority(1)
                .zIndex(10)

            if state.activeTab == .ai {
                AIAssistantView(state: state)
                    .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .clipped()
                    .zIndex(0)
            } else {
                HStack(spacing: 0) {
                    if state.sidebarVisible {
                        WorkspaceSidebarView(state: state)
                            .frame(width: state.sidebarWidth)

                        // Draggable splitter handle (10px hit area)
                        Rectangle()
                            .fill(Color.clear)
                            .frame(width: 10)
                            .contentShape(Rectangle())
                            .onHover { hovering in
                                if hovering {
                                    NSCursor.resizeLeftRight.push()
                                } else {
                                    NSCursor.pop()
                                }
                            }
                            .gesture(
                                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                    .onChanged { value in
                                        if local.dragStartWidth == nil {
                                            local.dragStartWidth = state.sidebarWidth
                                        }
                                        let base = local.dragStartWidth ?? state.sidebarWidth
                                        let next = max(180, min(480, base + value.translation.width))
                                        state.sidebarWidth = next
                                    }
                                    .onEnded { _ in
                                        local.dragStartWidth = nil
                                        state.saveWindowGeometry()
                                    }
                            )
                    }

                    ZStack {
                        workspaceDetailCard(pal: pal)
                            .opacity(state.activeTab == .workspaces ? 1 : 0)
                            .allowsHitTesting(state.activeTab == .workspaces)
                            .zIndex(state.activeTab == .workspaces ? 1 : 0)

                        historyDetailCard(pal: pal)
                            .opacity(state.activeTab == .history ? 1 : 0)
                            .allowsHitTesting(state.activeTab == .history)
                            .zIndex(state.activeTab == .history ? 1 : 0)
                    }
                    .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 8)
            }

            // Status Bar
            HStack {
                Text(state.statusMessage)
                    .font(.system(size: max(11, state.fontSize - 2)))
                    .foregroundColor(Color(hex: pal.textSec))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
        .background(Color(hex: pal.bgWin))
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(pal.isDark ? .dark : .light)
        .sheet(isPresented: $state.showSettingsSheet) {
            SettingsDialogView(state: state)
        }
        .sheet(isPresented: $state.showHelpSheet) {
            HelpDialogView(state: state)
        }
        .sheet(isPresented: $state.showChangelogSheet) {
            ChangelogDialogView(state: state)
        }
        .sheet(isPresented: Binding(
            get: { state.noteEditorTargetPaths != nil },
            set: { if !$0 { state.noteEditorTargetPaths = nil } }
        )) {
            NoteEditorDialogView(state: state)
        }
        .sheet(isPresented: $state.saveHistorySheetActive) {
            SaveHistoryWorkspaceDialogView(state: state)
        }
        .sheet(isPresented: Binding(
            get: { state.renameWorkspaceTarget != nil },
            set: { if !$0 { state.renameWorkspaceTarget = nil } }
        )) {
            RenameWorkspaceDialogView(state: state)
        }
        .sheet(isPresented: Binding(
            get: { state.renameDiskFileTarget != nil },
            set: { if !$0 { state.renameDiskFileTarget = nil } }
        )) {
            RenameDiskFileDialogView(state: state)
        }
        .onChange(of: state.focusFilterTrigger) { _ in
            if state.activeTab == .workspaces {
                wsFilterFocused = true
            } else {
                histFilterFocused = true
            }
        }
    }

    // MARK: - Top Navigation Bar (44px)

    @ViewBuilder
    private func topNavBar(pal: ThemePalette) -> some View {
        HStack(spacing: 6) {
            Button {
                state.toggleSidebar()
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Color(hex: pal.icon))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("收起/展开侧边栏 (⌘B)")

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(width: 1, height: 16)
                .padding(.horizontal, 4)

            navTabButton(title: "工作区管理", tab: .workspaces, pal: pal)
            navTabButton(title: "最近历史", tab: .history, pal: pal)
            navTabButton(title: "AI 助手", tab: .ai, pal: pal)

            Spacer()

            Button {
                state.showHelpSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 13))
                    Text("帮助")
                        .font(.system(size: max(12, state.fontSize - 1), weight: .medium))
                }
                .foregroundColor(Color(hex: pal.textSec))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("查看快捷键与使用说明 (⌘?)")

            Button {
                state.showSettingsSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13))
                    Text("设置")
                        .font(.system(size: max(12, state.fontSize - 1), weight: .medium))
                }
                .foregroundColor(Color(hex: pal.textSec))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("打开设置选项 (⌘,)")
        }
        .padding(.leading, 86)
        .padding(.trailing, 14)
        .frame(height: state.titlebarHeight)
        .background(Color(hex: pal.bgCard))
        .overlay(
            Rectangle()
                .fill(Color(hex: pal.borderLight))
                .frame(height: 1),
            alignment: .bottom
        )
    }

    @ViewBuilder
    private func navTabButton(title: String, tab: NavTab, pal: ThemePalette) -> some View {
        let active = state.activeTab == tab
        Button {
            state.switchTab(tab)
        } label: {
            Text(title)
                .font(.system(size: state.fontSize, weight: active ? .semibold : .medium))
                .foregroundColor(Color(hex: active ? pal.textStrong : pal.textSec))
                .padding(.horizontal, 12)
                .frame(height: state.titlebarHeight)
                .overlay(
                    Rectangle()
                        .fill(active ? Color(hex: pal.accent) : Color.clear)
                        .frame(height: 2),
                    alignment: .bottom
                )
                .contentShape(Rectangle())
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Workspace Detail Card

    @ViewBuilder
    private func workspaceDetailCard(pal: ThemePalette) -> some View {
        VStack(spacing: 10) {
            // Header row
            HStack(spacing: 8) {
                Text(state.isGlobalWsSearchActive ? "全部工作区检索" : (state.selectedWorkspaceName.isEmpty ? "未选择工作区" : state.selectedWorkspaceName))
                    .font(.system(size: state.fontSize, weight: .semibold))
                    .foregroundColor(Color(hex: pal.textStrong))

                Text("\(state.filteredWsEntries.count) 项")
                    .font(.system(size: max(11, state.fontSize - 2), weight: .semibold))
                    .foregroundColor(Color(hex: pal.badgeText))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 2)
                    .background(Color(hex: pal.badgeBg))
                    .cornerRadius(10)

                let missing = state.missingPathsInCurrentWs.count
                if missing > 0 {
                    Button {
                        state.repairMissingPaths()
                    } label: {
                        Text("\(missing) 项失效 · 点击修复")
                            .font(.system(size: max(11, state.fontSize - 2), weight: .semibold))
                            .foregroundColor(Color(hex: pal.danger))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 2)
                            .background(Color(hex: pal.dangerBg))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color(hex: pal.dangerBorder), lineWidth: 1)
                            )
                            .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                InlineFilterField(
                    text: $state.wsFilterText,
                    placeholder: "过滤文件名（全拼 / 首字母）...",
                    palette: pal,
                    fontSize: max(12, state.fontSize - 1),
                    isFocused: $wsFilterFocused,
                    onSubmit: {
                        if let first = state.filteredWsEntries.first {
                            state.openPaths([first.path])
                        }
                    },
                    onEscape: {
                        if !state.wsFilterText.isEmpty {
                            state.wsFilterText = ""
                        } else {
                            state.hideToBackground()
                        }
                    }
                )
                .frame(width: 260)
            }

            // Sort preview banner
            if state.sortPreviewActive {
                HStack(spacing: 8) {
                    Text("当前为预览排序（未改变原手工顺序）")
                        .font(.system(size: max(12, state.fontSize - 1), weight: .medium))
                        .foregroundColor(Color(hex: pal.sortBarText))
                    Spacer()
                    Button("保存此排序") {
                        state.savePreviewSortOrder()
                    }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1), height: 26))

                    Button("恢复原顺序") {
                        state.restoreManualSortOrder()
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1), height: 26))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(hex: pal.sortBarBg))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(hex: pal.sortBarBorder), lineWidth: 1)
                )
                .cornerRadius(8)
            }

            // File Table or Empty Drop Zone / Global Search Fallback
            if state.wsEntries.isEmpty && state.wsFilterText.isEmpty {
                emptyDropZone(pal: pal)
            } else if !state.isGlobalWsSearchActive && state.filteredWsEntries.isEmpty && state.globalWsFallbackCount > 0 {
                globalSearchFallbackView(pal: pal)
            } else {
                FileTableView(
                    entries: state.filteredWsEntries,
                    selectedPaths: $state.selectedWsPaths,
                    palette: pal,
                    fontSize: state.fontSize,
                    isWorkspaceMode: true,
                    isGlobalSearchMode: state.isGlobalWsSearchActive,
                    isActive: state.activeTab == .workspaces,
                    focusTrigger: state.focusWsTableTrigger,
                    allWorkspaces: state.workspaces,
                    currentWorkspace: state.selectedWorkspaceName,
                    onOpenPaths: { state.openPaths($0) },
                    onDropExternalPaths: { state.addPathsToCurrentWorkspace($0) },
                    onReorderRows: { idxs, row in state.reorderWsRows(fromIndices: idxs, toRow: row) },
                    onDeleteSelected: { state.removeSelectedWsFiles() },
                    onUndoRemove: { state.undoLastRemove() },
                    onMoveRows: { up in state.moveWsRows(up: up) },
                    onTypeToFilter: { ch in
                        state.wsFilterText += ch
                        wsFilterFocused = true
                    },
                    onCopyFiles: { state.copyFileObjectsToPasteboard($0) },
                    onCopyPaths: { state.copyPathsToPasteboard($0) },
                    onPasteFiles: { state.pasteFilesFromPasteboard() },
                    onRevealInFinder: { state.revealInFinder($0) },
                    onPreviewSelected: { QuickLookCoordinator.shared.togglePreview(paths: $0) },
                    onEditNotes: { state.openNoteEditor(for: $0) },
                    onRenameFile: { state.renameDiskFileTarget = $0 },
                    onJumpToWorkspace: { wsName, path in state.jumpToWorkspace(named: wsName, selectingPath: path) },
                    onSendToAI: { state.sendFilesToAI($0) },
                    onTransferToWorkspace: { ws, paths, move in state.transferPaths(paths, toWorkspace: ws, move: move) },
                    onMoveToTrash: { state.moveToTrash($0) },
                    onHeaderClick: { col in state.toggleSortPreview(column: col) },
                    onDragStateChanged: { active, paths in
                        state.activeDraggedPaths = active ? paths : []
                    }
                )
            }

            // Bottom Action Row
            HStack(spacing: 8) {
                Button("+ 添加文件") { state.browseAndAddFiles() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: state.fontSize))
                    .help("添加文件到当前工作区 (⌘O)")

                Button("移除") { state.removeSelectedWsFiles() }
                    .buttonStyle(DangerButtonStyle(palette: pal, fontSize: state.fontSize))
                    .help("从工作区移除记录，不会删除磁盘文件 (⌫)")

                Button("↑ 上移") { state.moveWsRows(up: true) }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: state.fontSize))
                    .help("上移选中文件 (⌥↑)")

                Button("↓ 下移") { state.moveWsRows(up: false) }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: state.fontSize))
                    .help("下移选中文件 (⌥↓)")

                Spacer()

                Button("▶ 启动工作区") { state.launchSelectedWorkspaces() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: state.fontSize))
                    .help("批量打开当前工作区文件 (↩)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(hex: pal.bgCard))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: pal.borderLight), lineWidth: 1)
        )
        .cornerRadius(12)
    }

    @ViewBuilder
    private func globalSearchFallbackView(pal: ThemePalette) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Text("当前工作区无匹配项")
                .font(.system(size: state.fontSize + 1, weight: .semibold))
                .foregroundColor(Color(hex: pal.text))
            Text("在其他工作区找到 \(state.globalWsFallbackCount) 个匹配文件")
                .font(.system(size: max(12, state.fontSize - 1)))
                .foregroundColor(Color(hex: pal.textSec))
            Button("查看全部工作区结果") {
                state.switchToGlobalWsSearch()
            }
            .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: state.fontSize))
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func emptyDropZone(pal: ThemePalette) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Text("工作区暂无文件")
                .font(.system(size: state.fontSize + 1, weight: .semibold))
                .foregroundColor(Color(hex: pal.text))
            Text("将文件或文件夹直接拖放到此处，或按 ⌘O 添加 / ⌘V 粘贴路径")
                .font(.system(size: max(12, state.fontSize - 1)))
                .foregroundColor(Color(hex: pal.textSec))
            Button("选择文件添加") {
                state.browseAndAddFiles()
            }
            .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: state.fontSize))
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(local.emptyDropTargeted ? Color(hex: pal.accentTint).opacity(0.35) : Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )
                .foregroundColor(Color(hex: local.emptyDropTargeted ? pal.accent : pal.border))
        )
        .onDrop(of: [UTType.fileURL], isTargeted: $local.emptyDropTargeted) { providers in
            var paths: [String] = []
            let group = DispatchGroup()
            for p in providers {
                group.enter()
                p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    if let d = item as? Data, let u = URL(dataRepresentation: d, relativeTo: nil) {
                        paths.append(u.path)
                    } else if let u = item as? URL {
                        paths.append(u.path)
                    }
                }
            }
            group.notify(queue: .main) {
                if !paths.isEmpty {
                    state.addPathsToCurrentWorkspace(paths)
                }
            }
            return true
        }
    }

    // MARK: - Recent History Card

    @ViewBuilder
    private func historyDetailCard(pal: ThemePalette) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                InlineFilterField(
                    text: $state.histFilterText,
                    placeholder: "搜索文件名、全拼/首字母（空格=与  |=或  !=排除  /=查路径，⌘F）...",
                    palette: pal,
                    fontSize: max(12, state.fontSize - 1),
                    isFocused: $histFilterFocused,
                    onSubmit: {
                        if !state.selectedHistoryPaths.isEmpty {
                            state.restoreSelectedHistory()
                        } else if let first = state.filteredHistoryEntries.first {
                            state.openPaths([first.path])
                        }
                    },
                    onEscape: {
                        if !state.histFilterText.isEmpty {
                            state.histFilterText = ""
                        } else {
                            state.hideToBackground()
                        }
                    }
                )

                Text("\(state.filteredHistoryEntries.count) 项")
                    .font(.system(size: max(11, state.fontSize - 2), weight: .semibold))
                    .foregroundColor(Color(hex: pal.badgeText))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 2)
                    .background(Color(hex: pal.badgeBg))
                    .cornerRadius(10)

                Button("刷新列表") { state.refreshHistoryTab() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: state.fontSize))

                Button("⚡ 恢复会话") { state.restoreAutosavedSession() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: state.fontSize))
                    .help("按分类限流顺序恢复最近文档 (⌘R)")
            }

            FileTableView(
                entries: state.filteredHistoryEntries,
                selectedPaths: $state.selectedHistoryPaths,
                palette: pal,
                fontSize: state.fontSize,
                isWorkspaceMode: false,
                isActive: state.activeTab == .history,
                allWorkspaces: state.workspaces,
                currentWorkspace: state.selectedWorkspaceName,
                onOpenPaths: { state.openPaths($0) },
                onDropExternalPaths: { _ in },
                onReorderRows: nil,
                onDeleteSelected: nil,
                onMoveRows: nil,
                onTypeToFilter: { ch in
                    state.histFilterText += ch
                    histFilterFocused = true
                },
                onCopyFiles: { state.copyFileObjectsToPasteboard($0) },
                onCopyPaths: { state.copyPathsToPasteboard($0) },
                onPasteFiles: nil,
                onRevealInFinder: { state.revealInFinder($0) },
                onPreviewSelected: { QuickLookCoordinator.shared.togglePreview(paths: $0) },
                onEditNotes: { state.openNoteEditor(for: $0) },
                onSaveAsNewWorkspace: { state.saveHistorySheetActive = true },
                onSendToAI: { state.sendFilesToAI($0) },
                onTransferToWorkspace: { ws, paths, _ in state.addPaths(paths, toWorkspace: ws) },
                onMoveToTrash: { state.moveToTrash($0) },
                onHeaderClick: nil,
                onDragStateChanged: { active, paths in
                    state.activeDraggedPaths = active ? paths : []
                    state.onHistoryDragState(active: active)
                }
            )

            HStack(spacing: 8) {
                Button("打开选中文件") { state.restoreSelectedHistory() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: state.fontSize))

                Button("+ 添加到当前工作区") { state.addHistoryToCurrentWorkspace() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: state.fontSize))

                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(hex: pal.bgCard))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: pal.borderLight), lineWidth: 1)
        )
        .cornerRadius(12)
    }
}

// MARK: - Reusable Styled Controls

struct InlineFilterField: View {
    @Binding var text: String
    let placeholder: String
    let palette: ThemePalette
    let fontSize: CGFloat
    var isFocused: FocusState<Bool>.Binding
    var onSubmit: () -> Void
    var onEscape: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: fontSize))
                .foregroundColor(Color(hex: palette.text))
                .focused(isFocused)
                .onSubmit(onSubmit)
                .onExitCommand(perform: onEscape)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: palette.textMuted))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Color(hex: isFocused.wrappedValue ? palette.bgCard : palette.bgElevated))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(hex: isFocused.wrappedValue ? palette.focusBorder : palette.border), lineWidth: 1)
        )
        .cornerRadius(6)
        .help("支持拼音/首字母、备注检索\n组合：空格(与)  |(或)  !(排除)\n限定：all:跨全区  ext:pdf,docx  path:目录（或 /）\n快捷键：⌘F 聚焦 · ↩ 打开首项 · Esc 清空")
    }
}

extension View {
    /// Esc clears committed text. Marked IME text is left for the text system to cancel.
    func clearInputOnEscape(_ text: Binding<String>) -> some View {
        onExitCommand {
            if !text.wrappedValue.isEmpty {
                text.wrappedValue = ""
            }
        }
    }
}

struct CardButtonStyle: ButtonStyle {
    let palette: ThemePalette
    let fontSize: CGFloat
    var height: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .medium))
            .foregroundColor(Color(hex: palette.text))
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(Color(hex: configuration.isPressed ? palette.bgPressed : palette.bgCard))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(hex: palette.border), lineWidth: 1)
            )
            .cornerRadius(6)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    let palette: ThemePalette
    let fontSize: CGFloat
    var height: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(Color(hex: configuration.isPressed ? palette.accentPressed : palette.accent))
            .cornerRadius(6)
    }
}

struct DangerButtonStyle: ButtonStyle {
    let palette: ThemePalette
    let fontSize: CGFloat
    var height: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .medium))
            .foregroundColor(Color(hex: palette.danger))
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(Color(hex: configuration.isPressed ? palette.dangerHover : palette.bgCard))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(hex: palette.border), lineWidth: 1)
            )
            .cornerRadius(6)
    }
}
