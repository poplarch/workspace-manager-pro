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
    @ObservedObject private var updater: UpdateController
    @FocusState private var wsFilterFocused: Bool
    @FocusState private var histFilterFocused: Bool
    @StateObject private var local = MainWindowLocalState()
    @ObservedObject private var webPreview = WebPreviewPanelController.shared

    init(state: AppState) {
        self.state = state
        self.updater = state.updateController
    }

    var body: some View {
        let pal = state.palette
        ZStack {
            VStack(spacing: 0) {
            topNavBar(pal: pal)
                .layoutPriority(1)
                .zIndex(10)

            HStack(spacing: 0) {
                Group {
                    if state.activeTab == .ai {
                        AIAssistantView(state: state)
                            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                            .clipped()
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
                            .frame(minWidth: webPreview.url == nil ? 460 : 280, maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 8)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if webPreview.url != nil {
                    WebPreviewDrawer(preview: webPreview, palette: pal)
                        .transition(.move(edge: .trailing))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .zIndex(0)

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
        .animation(.easeOut(duration: 0.22), value: webPreview.url)
        .background(Color(hex: pal.bgWin))

            if state.showAIGlobalSearch {
                AIGlobalSearchOverlay(state: state, ai: state.ai)
                    .zIndex(100)
            }
        }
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
        .sheet(isPresented: $updater.showUpdateSheet) {
            UpdateDialogView(state: state, updater: updater)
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

            if let rel = updater.availableRelease {
                Button {
                    updater.showUpdateSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color(hex: pal.accent))
                            .frame(width: 6, height: 6)
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 12))
                        Text("新版本 \(rel.tagName)")
                            .font(.system(size: max(11.5, state.fontSize - 1.5), weight: .semibold))
                    }
                    .foregroundColor(Color(hex: pal.accentText))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color(hex: pal.accentTint))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(hex: pal.accent).opacity(0.35), lineWidth: 1)
                    )
                    .cornerRadius(6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("发现新版本 \(rel.tagName)，点击查看并下载更新")
            }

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
                        Label("\(missing) 项失效", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: max(11, state.fontSize - 2), weight: .semibold))
                            .foregroundColor(Color(hex: pal.danger))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 2)
                            .background(Color(hex: pal.dangerBg))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color(hex: pal.dangerBorder), lineWidth: 1)
                            )
                            .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                    .help("点击批量修复失效路径")
                }

                Spacer()

                InlineFilterField(
                    text: $state.wsFilterText,
                    placeholder: "过滤文件…",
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
                .frame(width: 240)
                .help("支持文件名、全拼与首字母过滤 (⌘F)")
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
            let btnFont = max(12, state.fontSize - 1)
            HStack(spacing: 8) {
                Button { state.browseAndAddFiles() } label: {
                    Label("添加文件", systemImage: "plus")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: btnFont))
                .help("添加文件到当前工作区 (⌘O)")

                Button { state.removeSelectedWsFiles() } label: {
                    Label("移除", systemImage: "minus.circle")
                }
                .buttonStyle(DangerButtonStyle(palette: pal, fontSize: btnFont))
                .help("从工作区移除记录，不删除磁盘文件 (⌫)")

                Button { state.moveWsRows(up: true) } label: {
                    Label("上移", systemImage: "arrow.up")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: btnFont))
                .help("上移选中文件 (⌥↑)")

                Button { state.moveWsRows(up: false) } label: {
                    Label("下移", systemImage: "arrow.down")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: btnFont))
                .help("下移选中文件 (⌥↓)")

                Spacer()

                Button { state.launchSelectedWorkspaces() } label: {
                    Label("启动工作区", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: btnFont))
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
            Text("拖放文件到此，或按 ⌘O 添加 / ⌘V 粘贴")
                .font(.system(size: max(12, state.fontSize - 1)))
                .foregroundColor(Color(hex: pal.textSec))
            Button {
                state.browseAndAddFiles()
            } label: {
                Label("添加文件", systemImage: "plus")
            }
            .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1)))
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
                    placeholder: "搜索文件（支持拼音、空格与、!排除）…",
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
                .help("支持全拼/首字母；空格=与，|=或，!=排除，/=查路径 (⌘F)")

                Text("\(state.filteredHistoryEntries.count) 项")
                    .font(.system(size: max(11, state.fontSize - 2), weight: .semibold).monospacedDigit())
                    .foregroundColor(Color(hex: pal.badgeText))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Color(hex: pal.badgeBg))
                    .cornerRadius(10)

                let histBtnFont = max(12, state.fontSize - 1)
                Button { state.refreshHistoryTab() } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: histBtnFont))
                .help("刷新最近历史列表")

                Button { state.restoreAutosavedSession() } label: {
                    Label("恢复会话", systemImage: "bolt.fill")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: histBtnFont))
                .help("按分类限流顺序恢复最近文档 (⌘R)")
            }

            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(HistoryFileCategory.allCases) { category in
                        let active = state.historyCategory == category
                        Button {
                            state.setHistoryCategory(category)
                        } label: {
                            Text(category.displayName)
                                .font(.system(size: max(11.5, state.fontSize - 1.5), weight: active ? .semibold : .regular))
                                .foregroundColor(Color(hex: active ? pal.accentText : pal.textSec))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(active ? Color(hex: pal.accentTint) : Color.clear)
                                .cornerRadius(5)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(category.summary)
                    }
                }
                .padding(3)
                .background(Color(hex: pal.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                .cornerRadius(7)

                Spacer()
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

            let histFooterFont = max(12, state.fontSize - 1)
            HStack(spacing: 8) {
                Button { state.restoreSelectedHistory() } label: {
                    Label("打开选中", systemImage: "arrow.up.forward.square")
                }
                .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: histFooterFont))

                Button { state.addHistoryToCurrentWorkspace() } label: {
                    Label("添加到工作区", systemImage: "plus")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: histFooterFont))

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

