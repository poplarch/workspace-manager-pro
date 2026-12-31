import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

private final class MainWindowLocalState: ObservableObject {
    @Published var emptyDropTargeted: Bool = false
    @Published var dragStartWidth: CGFloat? = nil
}

private struct TitlebarDragDoubleClickView: NSViewRepresentable {
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = DragDoubleClickNSView()
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let v = nsView as? DragDoubleClickNSView {
            v.onDoubleClick = onDoubleClick
        }
    }

    private final class DragDoubleClickNSView: NSView {
        var onDoubleClick: (() -> Void)?

        // Let mouseDown reach this view so double-click isn't swallowed by isMovableByWindowBackground.
        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                onDoubleClick?()
            } else {
                window?.performDrag(with: event)
            }
        }
    }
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
        .sheet(isPresented: $state.showFeedbackSheet) {
            FeedbackDialogView(state: state)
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
            .help("切换侧栏 (⌘B)")

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(width: 1, height: 16)
                .padding(.horizontal, 4)

            navTabButton(title: "工作区管理", tab: .workspaces, pal: pal)
            navTabButton(title: "最近历史", tab: .history, pal: pal)
            navTabButton(title: "AI 助手", tab: .ai, pal: pal)

            TitlebarDragDoubleClickView {
                state.toggleMaximizeMainWindow()
            }
            .frame(minWidth: 16, maxWidth: .infinity, maxHeight: .infinity)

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
                .help("发现新版本 \(rel.tagName)，点击更新")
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
            .help("使用帮助 (⌘?)")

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
            .help("设置 (⌘,)")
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
            HStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(state.isGlobalWsSearchActive ? "全部工作区检索" : (state.selectedWorkspaceName.isEmpty ? "未选择工作区" : state.selectedWorkspaceName))
                        .font(.system(size: state.fontSize, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textStrong))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !state.isGlobalWsSearchActive && !state.selectedWorkspaceName.isEmpty {
                        Text(UXDisplayHelpers.workspaceMetaText(fileCount: state.wsEntries.count))
                            .font(.system(size: max(11, state.fontSize - 2.5)).monospacedDigit())
                            .foregroundStyle(Color(hex: pal.textMuted))
                            .lineLimit(1)
                    }
                }

                let missing = state.missingPathsInCurrentWs.count
                if missing > 0 {
                    Button {
                        state.repairMissingPaths()
                    } label: {
                        Label("\(missing) 项失效", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: max(11, state.fontSize - 2), weight: .semibold))
                            .foregroundStyle(Color(hex: pal.danger))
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
                    .help("批量修复失效路径")
                }

                Spacer()

                InlineFilterField(
                    text: $state.wsFilterText,
                    placeholder: UXDisplayHelpers.workspaceFilterPlaceholder,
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
                .frame(width: 220)
                .help("搜索文件名、拼音或备注 (⌘F)")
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

            // Bottom Action Row (ViewThatFits avoids button truncation at narrower widths)
            let btnFont = max(12, state.fontSize - 1)
            let aiTargets = state.selectedWsPaths.isEmpty ? state.wsEntries.map(\.path) : Array(state.selectedWsPaths)
            HStack(spacing: 8) {
                Button { state.browseAndAddFiles() } label: {
                    Label("添加文件", systemImage: "plus")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: btnFont))
                .help("添加文件 (⌘O)")

                if !state.selectedWsPaths.isEmpty {
                    Button { state.removeSelectedWsFiles() } label: {
                        Label("移除 (\(state.selectedWsPaths.count))", systemImage: "minus.circle")
                    }
                    .buttonStyle(DangerButtonStyle(palette: pal, fontSize: btnFont))
                    .help("仅移除记录，不删原文件 (⌫)")
                }

                Spacer(minLength: 8)

                if !aiTargets.isEmpty {
                    Button { state.sendFilesToAI(aiTargets) } label: {
                        Label("AI 分析", systemImage: "sparkles")
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: btnFont))
                    .help(state.selectedWsPaths.isEmpty ? "带全部文件去 AI 分析" : "带选中文件去 AI 分析")
                }

                Button { state.launchSelectedWorkspaces() } label: {
                    Label(
                        UXDisplayHelpers.openWorkspaceButtonTitle(fileCount: state.wsEntries.count),
                        systemImage: "play.fill"
                    )
                }
                .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: btnFont))
                .disabled(state.wsEntries.isEmpty)
                .help("打开全部文件 (↩)，可拖拽排序")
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
        let showQuickStart = UXDisplayHelpers.shouldShowQuickStartGuide(
            workspaceCount: state.workspaces.count,
            currentFileCount: state.wsEntries.count
        )
        VStack(spacing: 14) {
            Spacer()
            if showQuickStart {
                VStack(alignment: .leading, spacing: 10) {
                    Text("三步开始使用")
                        .font(.system(size: state.fontSize + 2, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textStrong))
                    quickStartStep(num: "1", icon: "folder.badge.plus", title: "把常用文件拖进来（仅保存快捷方式）", actionTitle: "选择文件") {
                        state.browseAndAddFiles()
                    }
                    quickStartStep(num: "2", icon: "clock.arrow.circlepath", title: "在「最近历史」按拼音秒找近期文档", actionTitle: "前往查看") {
                        state.switchTab(.history)
                    }
                    quickStartStep(num: "3", icon: "sparkles", title: "一键把文件发给 AI 助手总结或追问", actionTitle: "打开 AI") {
                        state.switchTab(.ai)
                    }
                }
                .padding(18)
                .frame(maxWidth: 460)
                .background(Color(hex: pal.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                .cornerRadius(12)
            } else {
                Image(systemName: "tray.and.arrow.down")
                    .font(.system(size: 28))
                    .foregroundStyle(Color(hex: pal.textMuted))
                Text("拖入文件或文件夹")
                    .font(.system(size: state.fontSize + 1, weight: .semibold))
                    .foregroundStyle(Color(hex: pal.text))
                Text("仅保存快捷方式，不会移动或删除原文件")
                    .font(.system(size: max(12, state.fontSize - 1.5)))
                    .foregroundStyle(Color(hex: pal.textSec))
                Button {
                    state.browseAndAddFiles()
                } label: {
                    Label("选择文件", systemImage: "plus")
                }
                .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1)))
                .padding(.top, 2)
            }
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

    @ViewBuilder
    private func quickStartStep(num: String, icon: String, title: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        let pal = state.palette
        HStack(spacing: 10) {
            Text(num)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color(hex: pal.accentText))
                .frame(width: 22, height: 22)
                .background(Color(hex: pal.accentTint))
                .clipShape(Circle())
            Image(systemName: icon)
                .font(.system(size: 12.5))
                .foregroundStyle(Color(hex: pal.textSec))
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(Color(hex: pal.text))
            Spacer(minLength: 8)
            Button(actionTitle, action: action)
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 11.5, height: 24))
        }
    }

    // MARK: - Recent History Card

    @ViewBuilder
    private func historyDetailCard(pal: ThemePalette) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                InlineFilterField(
                    text: $state.histFilterText,
                    placeholder: UXDisplayHelpers.historySearchPlaceholder,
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
                .help("搜索文件名、拼音或路径 (⌘F)")

                let histBtnFont = max(12, state.fontSize - 1)
                Button { state.refreshHistoryTab() } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: histBtnFont))
                .help("刷新最近历史列表")

                Button { state.saveHistorySheetActive = true } label: {
                    Label("存为工作区", systemImage: "folder.badge.plus")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: histBtnFont))
                .help("保存为新工作区 (⌘S)")

                Button { state.restoreAutosavedSession() } label: {
                    Label("恢复上次", systemImage: "bolt.fill")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: histBtnFont))
                .help("按上限重新打开上次文档 (⇧⌘R)")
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
                                .foregroundStyle(Color(hex: active ? pal.accentText : pal.textSec))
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

                if histFilterFocused || !state.histFilterText.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(UXDisplayHelpers.historySyntaxChips) { chip in
                            Button(chip.label) {
                                state.histFilterText = UXDisplayHelpers.appendSyntaxToken(
                                    query: state.histFilterText,
                                    token: chip.token
                                )
                                histFilterFocused = true
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: pal.textSec))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color(hex: pal.bgElevated))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                            .cornerRadius(5)
                        }
                    }
                }

                Spacer()

                Text("\(state.filteredHistoryEntries.count) 项")
                    .font(.system(size: max(11, state.fontSize - 2), weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(hex: pal.badgeText))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Color(hex: pal.badgeBg))
                    .cornerRadius(10)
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

            if UXDisplayHelpers.shouldShowHistorySelectionBar(selectedCount: state.selectedHistoryPaths.count) {
                let histFooterFont = max(12, state.fontSize - 1)
                HStack(spacing: 8) {
                    Text(UXDisplayHelpers.historySelectionSummary(selectedCount: state.selectedHistoryPaths.count))
                        .font(.system(size: histFooterFont, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color(hex: pal.textStrong))
                        .padding(.horizontal, 4)

                    Button { state.restoreSelectedHistory() } label: {
                        Label("打开", systemImage: "arrow.up.forward.square")
                    }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: histFooterFont))

                    Button { state.addHistoryToCurrentWorkspace() } label: {
                        Label("添加到工作区", systemImage: "plus")
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: histFooterFont))

                    Button { state.sendFilesToAI(Array(state.selectedHistoryPaths)) } label: {
                        Label("AI 分析", systemImage: "sparkles")
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: histFooterFont))

                    Spacer()

                    Button("取消选择") {
                        state.selectedHistoryPaths.removeAll()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: histFooterFont))
                    .foregroundStyle(Color(hex: pal.textSec))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(hex: pal.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                .cornerRadius(8)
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

