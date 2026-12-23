import AppKit
import Combine
import SwiftUI
import WorkspaceManagerCore

enum NavTab: Int {
    case workspaces = 0
    case history = 1
    case ai = 2
}

enum FileSortColumn: String {
    case type, name, size, mtime, path
}

struct UndoRemoveItem {
    let workspace: String
    let removedPaths: [String]
    let previousOrder: [String]
}

final class AppState: ObservableObject {
    let repo: WorkspaceRepository
    let ai: AIController
    let hotkeyManager = GlobalHotkeyManager()
    let quickChatHotkeyManager = GlobalHotkeyManager()
    var statusBarController: StatusBarController?
    var quickChatController: QuickChatPanelController?
    weak var mainWindow: NSWindow?

    @Published var activeTab: NavTab = .workspaces
    @Published var workspaces: [WorkspaceSummary] = []
    @Published var selectedWorkspaceName: String = ""
    @Published var selectedWorkspaceNames: Set<String> = []

    @Published var wsEntries: [FileEntry] = []
    @Published var filteredWsEntries: [FileEntry] = []
    @Published var selectedWsPaths: Set<String> = []
    @Published var wsFilterText: String = "" {
        didSet { applyWsFilter() }
    }

    @Published var historyEntries: [FileEntry] = []
    @Published var filteredHistoryEntries: [FileEntry] = []
    @Published var selectedHistoryPaths: Set<String> = []
    @Published var histFilterText: String = "" {
        didSet { scheduleHistoryFilter() }
    }

    @Published var wsSidebarVisible: Bool = true
    @Published var histSidebarVisible: Bool = false
    @Published var autoOpenedSidebarForDrag: Bool = false
    @Published var sidebarWidth: CGFloat = 250
    @Published var titlebarHeight: CGFloat = 40
    var activeDraggedPaths: [String] = []

    @Published var sortPreviewActive: Bool = false
    @Published var sortColumn: FileSortColumn?
    @Published var sortAscending: Bool = true
    @Published var isGlobalWsSearchActive: Bool = false
    @Published var globalWsFallbackCount: Int = 0

    @Published var effectiveTheme: String = "light"
    @Published var statusMessage: String = "就绪 | 按 ⌘? 查看帮助 | 支持拖拽文件或 ⌘V 粘贴路径"

    @Published var showSettingsSheet: Bool = false
    @Published var showHelpSheet: Bool = false
    @Published var showChangelogSheet: Bool = false
    @Published var noteEditorTargetPaths: [String]? = nil
    @Published var noteEditorInitialText: String = ""
    @Published var saveHistorySheetActive: Bool = false
    @Published var renameWorkspaceTarget: String? = nil
    @Published var inlineEditingWorkspaceName: String? = nil
    @Published var renameDiskFileTarget: String? = nil
    @Published var focusFilterTrigger: Int = 0
    @Published var focusWsTableTrigger: Int = 0
    @Published var focusNewWorkspaceTrigger: Int = 0
    @Published var aiSidebarVisible: Bool = true
    @Published var aiComposerFocusTrigger: Int = 0
    @Published var quickChatFocusTrigger: Int = 0
    @Published var showCommandHints: Bool = false

    var palette: ThemePalette { ThemePalette.forTheme(effectiveTheme) }
    var fontSize: CGFloat { CGFloat(max(12, min(20, repo.config.fontSize))) }

    var missingPathsInCurrentWs: [String] {
        wsEntries.filter { !$0.exists }.map { $0.path }
    }

    var sidebarVisible: Bool {
        switch activeTab {
        case .workspaces: return wsSidebarVisible
        case .history: return histSidebarVisible
        case .ai: return aiSidebarVisible
        }
    }

    private var undoStack: [UndoRemoveItem] = []
    private var wsEntriesCache: [String: [FileEntry]] = [:]
    private var configSaveWork: DispatchWorkItem?
    private var autoSaveTimer: Timer?
    private var historyTimer: Timer?
    private var themeTimer: Timer?
    private var filterDebounceWork: DispatchWorkItem?
    private var appearanceObserver: NSKeyValueObservation?

    init() {
        let appDir = Bundle.main.bundleURL.deletingLastPathComponent()
        let repository = WorkspaceRepository(appDir: appDir)
        self.repo = repository
        self.ai = AIController(sessionDir: repository.sessionDir)
        self.sidebarWidth = CGFloat(max(160, min(600, repo.config.sidebarWidth)))
        seedDemoIfEmpty()
        refreshTheme()
        refreshWorkspaceList()
        if !repo.config.lastWorkspace.isEmpty, workspaces.contains(where: { $0.name == repo.config.lastWorkspace }) {
            selectWorkspace(repo.config.lastWorkspace)
        } else if let first = workspaces.first {
            selectWorkspace(first.name)
        }
        refreshHistoryTab(silent: true)
        setupTimers()
        registerGlobalHotkey()
        observeSystemAppearance()
    }

    private func observeSystemAppearance() {
        appearanceObserver = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.refreshTheme()
            }
        }
    }

    private func setupTimers() {
        let intervalMin = max(1, repo.config.autoSaveInterval)
        autoSaveTimer?.invalidate()
        autoSaveTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(intervalMin * 60), repeats: true) { [weak self] _ in
            self?.autoSaveSession()
        }

        historyTimer?.invalidate()
        historyTimer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            self?.refreshHistoryTab(silent: true)
        }

        themeTimer?.invalidate()
        themeTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.refreshTheme()
        }
    }

    func reconfigureTimers() {
        setupTimers()
    }

    func refreshTheme() {
        let isDarkSystem: () -> Bool = {
            let match = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua
        }
        let next = resolveEffectiveTheme(
            mode: repo.config.themeMode,
            darkStart: repo.config.darkStartHour,
            darkEnd: repo.config.darkEndHour,
            systemIsDark: isDarkSystem
        )
        if next != effectiveTheme {
            effectiveTheme = next
        }
        if let win = mainWindow {
            win.appearance = NSAppearance(named: next == "dark" ? .darkAqua : .aqua)
        }
    }

    func registerGlobalHotkey() {
        let hk = repo.config.globalHotkey
        _ = hotkeyManager.register(hotkey: hk) { [weak self] in
            self?.toggleMainWindow()
        }
    }

    func registerQuickChatHotkey() {
        let hk = ai.config.quickChatHotkey
        _ = quickChatHotkeyManager.register(hotkey: hk) { [weak self] in
            self?.quickChatController?.toggle()
        }
    }

    func sendFilesToAI(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        _ = ai.createNewSession(withPaths: paths)
        activeTab = .ai
        aiComposerFocusTrigger += 1
        bringToFront()
        updateWindowTitle()
    }

    private func seedDemoIfEmpty() {
        if repo.listWorkspaces().isEmpty {
            let demoURL = repo.wsURL("示例工作区")
            repo.saveFileList(url: demoURL, paths: [])
        }
    }

    // MARK: - Window Management

    func updateWindowTitle() {
        let title: String
        if activeTab == .ai {
            title = "AI 助手"
        } else if activeTab == .history {
            title = "最近历史"
        } else if !selectedWorkspaceName.isEmpty {
            title = selectedWorkspaceName
        } else {
            title = "工作区管理器 Pro"
        }
        mainWindow?.title = title
    }

    func bringToFront() {
        NSApp.setActivationPolicy(.regular)
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let win = mainWindow {
            win.makeKeyAndOrderFront(nil)
        }
        updateWindowTitle()
    }

    func hideToBackground() {
        QuickLookCoordinator.shared.closeIfVisible()
        mainWindow?.orderOut(nil)
        NSApp.hide(nil)
    }

    func toggleMainWindow() {
        if let win = mainWindow, win.isVisible && NSApp.isActive {
            hideToBackground()
        } else {
            bringToFront()
        }
    }

    func quitApp() {
        saveWindowGeometry()
        hotkeyManager.unregister()
        quickChatHotkeyManager.unregister()
        NSApp.terminate(nil)
    }

    func saveWindowGeometry() {
        guard let win = mainWindow else { return }
        repo.config.winW = Int(win.frame.width)
        repo.config.winH = Int(win.frame.height)
        repo.config.sidebarWidth = Int(sidebarWidth)
        repo.saveConfig()
    }

    // MARK: - Navigation & Sidebar

    func switchTab(_ tab: NavTab) {
        if ai.renamingSessionId != nil {
            ai.commitRenameSession()
        }
        activeTab = tab
        updateWindowTitle()
    }

    func focusSearch() {
        focusFilterTrigger += 1
    }

    func focusWorkspaceTable() {
        activeTab = .workspaces
        updateWindowTitle()
        focusWsTableTrigger += 1
    }

    func focusNewWorkspaceInput() {
        if activeTab != .workspaces {
            switchTab(.workspaces)
        }
        wsSidebarVisible = true
        focusNewWorkspaceTrigger += 1
    }

    func selectWorkspaceByIndex(_ index: Int) {
        guard index >= 0, index < workspaces.count else { return }
        if activeTab != .workspaces {
            switchTab(.workspaces)
        }
        wsSidebarVisible = true
        selectWorkspace(workspaces[index].name)
    }

    func selectAdjacentWorkspace(delta: Int) {
        guard !workspaces.isEmpty else { return }
        let currentIdx = workspaces.firstIndex { $0.name == selectedWorkspaceName } ?? 0
        let nextIdx = max(0, min(workspaces.count - 1, currentIdx + delta))
        guard nextIdx != currentIdx || selectedWorkspaceName.isEmpty else { return }
        selectWorkspace(workspaces[nextIdx].name)
    }

    func handleEscapeKey() {
        if QuickLookCoordinator.shared.isVisible {
            QuickLookCoordinator.shared.closeIfVisible()
            mainWindow?.makeKeyAndOrderFront(nil)
            return
        }
        if showSettingsSheet { showSettingsSheet = false; return }
        if showHelpSheet { showHelpSheet = false; return }
        if showChangelogSheet { showChangelogSheet = false; return }
        if noteEditorTargetPaths != nil { noteEditorTargetPaths = nil; return }
        if saveHistorySheetActive { saveHistorySheetActive = false; return }
        if renameWorkspaceTarget != nil { renameWorkspaceTarget = nil; return }
        if inlineEditingWorkspaceName != nil { inlineEditingWorkspaceName = nil; return }
        if ai.renamingSessionId != nil { ai.cancelRenameSession(); return }
        if renameDiskFileTarget != nil { renameDiskFileTarget = nil; return }

        if activeTab == .workspaces && !wsFilterText.isEmpty {
            wsFilterText = ""
            return
        }
        if activeTab == .history && !histFilterText.isEmpty {
            histFilterText = ""
            return
        }
        hideToBackground()
    }

    func toggleSidebar() {
        switch activeTab {
        case .workspaces: wsSidebarVisible.toggle()
        case .history: histSidebarVisible.toggle()
        case .ai: aiSidebarVisible.toggle()
        }
    }

    func onHistoryDragState(active: Bool) {
        guard activeTab == .history else { return }
        if active {
            if !histSidebarVisible {
                histSidebarVisible = true
                autoOpenedSidebarForDrag = true
            }
        } else if autoOpenedSidebarForDrag {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self = self else { return }
                if self.autoOpenedSidebarForDrag {
                    self.histSidebarVisible = false
                    self.autoOpenedSidebarForDrag = false
                }
            }
        }
    }

    // MARK: - Workspaces

    func refreshWorkspaceList() {
        workspaces = repo.listWorkspaces()
        statusBarController?.rebuildMenu()
    }

    func selectWorkspace(_ name: String) {
        guard selectedWorkspaceName != name || wsEntries.isEmpty else { return }
        if selectedWorkspaceName != name {
            selectedWsPaths.removeAll()
        }
        selectedWorkspaceName = name
        selectedWorkspaceNames = [name]
        repo.config.lastWorkspace = name
        sortPreviewActive = false
        sortColumn = nil

        if let cached = wsEntriesCache[name] {
            wsEntries = cached
            applyWsFilter()
            statusMessage = "已加载工作区 [\(name)]（共 \(cached.count) 个条目）"
            refreshWorkspaceFilesInBackground(name)
        } else {
            loadCurrentWorkspaceFiles()
        }
        updateWindowTitle()
        scheduleConfigSave()
        DispatchQueue.main.async { [weak self] in
            self?.statusBarController?.rebuildMenu()
        }
    }

    private func scheduleConfigSave() {
        configSaveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.repo.saveConfig()
        }
        configSaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func refreshWorkspaceFilesInBackground(_ name: String) {
        let url = repo.wsURL(name)
        let notesSnapshot = repo.fileNotes
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let paths = self.repo.loadFileList(url: url)
            let entries = paths.map { p -> FileEntry in
                let k = WorkspaceRepository.noteKey(p)
                return FileEntry.fromPath(p, note: k.isEmpty ? "" : (notesSnapshot[k] ?? ""))
            }
            DispatchQueue.main.async {
                self.wsEntriesCache[name] = entries
                if self.selectedWorkspaceName == name && self.wsEntries != entries {
                    self.wsEntries = entries
                    self.applyWsFilter()
                    self.statusMessage = "已加载工作区 [\(name)]（共 \(entries.count) 个条目）"
                }
            }
        }
    }

    func loadCurrentWorkspaceFiles() {
        guard !selectedWorkspaceName.isEmpty else {
            wsEntries = []
            filteredWsEntries = []
            return
        }
        let target = selectedWorkspaceName
        let paths = repo.loadFileList(url: repo.wsURL(target))
        let entries = paths.map { FileEntry.fromPath($0, note: repo.getNote(for: $0)) }
        wsEntriesCache[target] = entries
        wsEntries = entries
        applyWsFilter()
        statusMessage = "已加载工作区 [\(target)]（共 \(wsEntries.count) 个条目）"
    }

    private func entriesForWorkspace(_ wsName: String) -> [FileEntry] {
        if let cached = wsEntriesCache[wsName] {
            return cached.map { e in
                var copy = e
                copy.updateNote(repo.getNote(for: e.path))
                return copy
            }
        }
        let paths = repo.loadFileList(url: repo.wsURL(wsName))
        let built = paths.map { FileEntry.fromPath($0, note: repo.getNote(for: $0)) }
        wsEntriesCache[wsName] = built
        return built
    }

    func workspacePickerEntries(sourceWorkspace: String?, query: String) -> [FileEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let wsName = sourceWorkspace, !wsName.isEmpty {
            let list = entriesForWorkspace(wsName)
            guard !trimmed.isEmpty else { return list }
            return list.filter { $0.matches(query: trimmed) }
        }
        var seen = Set<String>()
        var result: [FileEntry] = []
        for entry in buildAllWorkspacesEntries(query: "") {
            let matchesQuery: Bool
            if trimmed.isEmpty {
                matchesQuery = true
            } else if trimmed.lowercased().hasPrefix("ws:") {
                let wsKey = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                matchesQuery = wsKey.isEmpty || entry.sourceWorkspace.localizedCaseInsensitiveContains(wsKey)
            } else {
                matchesQuery = entry.matches(query: trimmed) || entry.sourceWorkspace.localizedCaseInsensitiveContains(trimmed)
            }
            if matchesQuery && seen.insert(entry.path).inserted {
                result.append(entry)
            }
        }
        return result
    }

    private func buildAllWorkspacesEntries(query: String, excludeWorkspace: String? = nil) -> [FileEntry] {
        var result: [FileEntry] = []
        for ws in workspaces {
            if let ex = excludeWorkspace, ws.name == ex { continue }
            let entries = entriesForWorkspace(ws.name)
            for var e in entries {
                if query.isEmpty || e.matches(query: query) {
                    e.sourceWorkspace = ws.name
                    result.append(e)
                }
            }
        }
        return result
    }

    func switchToGlobalWsSearch() {
        let kw = wsFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.lowercased().hasPrefix("all:") else { return }
        wsFilterText = "all:\(kw)"
    }

    func jumpToWorkspace(named wsName: String, selectingPath path: String) {
        wsFilterText = ""
        isGlobalWsSearchActive = false
        globalWsFallbackCount = 0
        selectWorkspace(wsName)
        selectedWsPaths = [path]
    }

    func applyWsFilter() {
        let kw = wsFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
        var list: [FileEntry]
        if kw.lowercased().hasPrefix("all:") {
            isGlobalWsSearchActive = true
            globalWsFallbackCount = 0
            let subKw = String(kw.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            list = buildAllWorkspacesEntries(query: subKw)
        } else {
            isGlobalWsSearchActive = false
            list = wsEntries
            if !kw.isEmpty {
                list = list.filter { $0.matches(query: kw) }
            }
            if !kw.isEmpty && list.isEmpty {
                globalWsFallbackCount = buildAllWorkspacesEntries(query: kw, excludeWorkspace: selectedWorkspaceName).count
            } else {
                globalWsFallbackCount = 0
            }
        }
        if sortPreviewActive, let col = sortColumn {
            list.sort { a, b in
                let cmp: Bool
                switch col {
                case .type: cmp = a.sortKey.localizedStandardCompare(b.sortKey) == .orderedAscending
                case .name: cmp = a.name.localizedStandardCompare(b.name) == .orderedAscending
                case .size: cmp = a.sizeBytes < b.sizeBytes
                case .mtime: cmp = a.mtime < b.mtime
                case .path: cmp = a.path.localizedStandardCompare(b.path) == .orderedAscending
                }
                return sortAscending ? cmp : !cmp
            }
        }
        filteredWsEntries = list
    }

    func toggleSortPreview(column: FileSortColumn) {
        if sortColumn == column {
            sortAscending.toggle()
        } else {
            sortColumn = column
            sortAscending = true
        }
        sortPreviewActive = true
        applyWsFilter()
    }

    func savePreviewSortOrder() {
        guard sortPreviewActive, !selectedWorkspaceName.isEmpty else { return }
        let prevOrder = wsEntries.map { $0.path }
        let orderedPaths = filteredWsEntries.map { $0.path }
        let remaining = prevOrder.filter { !orderedPaths.contains($0) }
        let nextOrder = orderedPaths + remaining
        if nextOrder != prevOrder {
            undoStack.append(UndoRemoveItem(workspace: selectedWorkspaceName, removedPaths: Array(selectedWsPaths), previousOrder: prevOrder))
        }
        repo.saveFileList(url: repo.wsURL(selectedWorkspaceName), paths: nextOrder)
        sortPreviewActive = false
        sortColumn = nil
        loadCurrentWorkspaceFiles()
        refreshWorkspaceList()
        statusMessage = "已保存排序到 [\(selectedWorkspaceName)]（⌘Z 可撤销）"
    }

    func restoreManualSortOrder() {
        sortPreviewActive = false
        sortColumn = nil
        applyWsFilter()
        statusMessage = "已恢复原手工顺序"
    }

    func createWorkspace(name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let url = repo.wsURL(clean)
        if !FileManager.default.fileExists(atPath: url.path) {
            repo.saveFileList(url: url, paths: [])
            repo.prependWorkspaceOrder(clean)
        }
        refreshWorkspaceList()
        selectWorkspace(clean)
        statusMessage = "已创建工作区 [\(clean)]"
    }

    func renameWorkspace(oldName: String, newName: String) {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != oldName else { return }
        let oldURL = repo.wsURL(oldName)
        let newURL = repo.wsURL(clean)
        guard !FileManager.default.fileExists(atPath: newURL.path) else {
            statusMessage = "工作区 [\(clean)] 已存在"
            return
        }
        try? FileManager.default.moveItem(at: oldURL, to: newURL)
        repo.renamePinned(oldName: oldName, newName: clean)
        repo.renameWorkspaceOrder(oldName: oldName, newName: clean)
        refreshWorkspaceList()
        if selectedWorkspaceName == oldName {
            selectWorkspace(clean)
        }
        statusMessage = "已重命名工作区为 [\(clean)]"
    }

    func renameDiskFile(oldPath: String, newFileName: String) {
        let cleanName = newFileName.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldName = (oldPath as NSString).lastPathComponent
        guard !cleanName.isEmpty, cleanName != oldName else { return }
        if cleanName.contains("/") || cleanName.contains("\\") {
            let alert = NSAlert()
            alert.messageText = "文件名无效"
            alert.informativeText = "文件名不能包含斜杠（/ 或 \\）。"
            alert.alertStyle = .warning
            alert.runModal()
            return
        }
        guard FileManager.default.fileExists(atPath: oldPath) else {
            let alert = NSAlert()
            alert.messageText = "原文件不存在"
            alert.informativeText = "磁盘上的原文件已不存在或已被移动，无法重命名。"
            alert.alertStyle = .warning
            alert.runModal()
            return
        }
        let parentDir = (oldPath as NSString).deletingLastPathComponent
        let newPath = (parentDir as NSString).appendingPathComponent(cleanName)
        guard !FileManager.default.fileExists(atPath: newPath) else {
            let alert = NSAlert()
            alert.messageText = "重命名失败"
            alert.informativeText = "同目录下已存在同名文件「\(cleanName)」。"
            alert.alertStyle = .warning
            alert.runModal()
            return
        }
        do {
            try FileManager.default.moveItem(atPath: oldPath, toPath: newPath)
        } catch {
            let alert = NSAlert()
            alert.messageText = "重命名失败"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
            return
        }

        repo.renameNote(oldPath: oldPath, newPath: newPath)

        for ws in repo.listWorkspaces() {
            let url = repo.wsURL(ws.name)
            let paths = repo.loadFileList(url: url)
            if paths.contains(oldPath) {
                let updated = paths.map { $0 == oldPath ? newPath : $0 }
                repo.saveFileList(url: url, paths: updated)
                wsEntriesCache.removeValue(forKey: ws.name)
            }
        }
        refreshWorkspaceList()
        loadCurrentWorkspaceFiles()
        selectedWsPaths = [newPath]
        statusMessage = "已重命名磁盘文件为 [\(cleanName)]"
    }

    func deleteWorkspace(_ name: String) {
        let count = repo.loadFileList(url: repo.wsURL(name)).count
        let alert = NSAlert()
        alert.messageText = "删除工作区确认"
        alert.informativeText = "确定要删除工作区「\(name)」吗？\n仅移除工作区列表记录（共 \(count) 项），不会删除磁盘上的原文件。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let wasPinned = repo.isPinned(name)
        let url = repo.wsURL(name)
        try? FileManager.default.removeItem(at: url)
        wsEntriesCache.removeValue(forKey: name)
        repo.removePinned(name)
        repo.removeWorkspaceOrder(name)
        refreshWorkspaceList()
        if selectedWorkspaceName == name {
            let nextTarget: WorkspaceSummary?
            if wasPinned {
                nextTarget = workspaces.first(where: { $0.isPinned }) ?? workspaces.first(where: { !$0.isPinned })
            } else {
                nextTarget = workspaces.first(where: { !$0.isPinned }) ?? workspaces.first
            }
            if let target = nextTarget {
                selectWorkspace(target.name)
            } else {
                selectedWorkspaceName = ""
                wsEntries = []
                filteredWsEntries = []
                selectedWsPaths.removeAll()
                updateWindowTitle()
            }
        }
        statusMessage = "已删除工作区 [\(name)]"
    }

    func togglePinWorkspace(_ name: String) {
        let pinned = repo.togglePin(name)
        refreshWorkspaceList()
        statusMessage = pinned ? "已置顶工作区 [\(name)]" : "已取消置顶 [\(name)]"
    }

    func reorderWorkspaces(orderedNames: [String]) {
        repo.setWorkspaceOrder(orderedNames)
        refreshWorkspaceList()
    }

    // MARK: - File Operations in Workspace

    func browseAndAddFiles() {
        let panel = NSOpenPanel()
        panel.title = "选择要添加到工作区的文件或文件夹"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            addPathsToCurrentWorkspace(panel.urls.map { $0.path })
        }
    }

    func addPathsToCurrentWorkspace(_ rawPaths: [String]) {
        guard !selectedWorkspaceName.isEmpty else { return }
        addPaths(rawPaths, toWorkspace: selectedWorkspaceName)
    }

    func addPaths(_ rawPaths: [String], toWorkspace targetWs: String) {
        let url = repo.wsURL(targetWs)
        var current = repo.loadFileList(url: url)
        let incoming = rawPaths.map(cleanImportedPath).filter { !$0.isEmpty }
        guard !incoming.isEmpty else { return }

        var added = 0
        var existingSet = Set(current)
        var toPrepend: [String] = []
        var duplicates: [String] = []
        for p in incoming {
            if !existingSet.contains(p) {
                existingSet.insert(p)
                toPrepend.append(p)
                added += 1
            } else {
                duplicates.append(p)
            }
        }
        if added > 0 {
            current = toPrepend + current
            repo.saveFileList(url: url, paths: current)
            wsEntriesCache.removeValue(forKey: targetWs)
            refreshWorkspaceList()
            if targetWs == selectedWorkspaceName {
                loadCurrentWorkspaceFiles()
                selectedWsPaths = Set(toPrepend)
            }
            if duplicates.isEmpty {
                statusMessage = "已添加 \(added) 项到 [\(targetWs)]"
            } else {
                statusMessage = "已添加 \(added) 项到 [\(targetWs)]，自动跳过 \(duplicates.count) 项重复"
            }
        } else if !duplicates.isEmpty {
            if targetWs == selectedWorkspaceName {
                selectedWsPaths = Set(duplicates)
            }
            let firstName = (duplicates[0] as NSString).lastPathComponent
            if duplicates.count == 1 {
                statusMessage = "「\(firstName)」已在 [\(targetWs)] 中，已高亮定位"
            } else {
                statusMessage = "「\(firstName)」等 \(duplicates.count) 项均已在 [\(targetWs)] 中，已高亮定位"
            }
        }
    }

    func removeSelectedWsFiles() {
        guard !selectedWorkspaceName.isEmpty, !selectedWsPaths.isEmpty else { return }
        let firstIdx = filteredWsEntries.firstIndex(where: { selectedWsPaths.contains($0.path) }) ?? 0
        let prevOrder = wsEntries.map { $0.path }
        let removedSet = selectedWsPaths
        let removed = prevOrder.filter { removedSet.contains($0) }
        guard !removed.isEmpty else { return }
        undoStack.append(UndoRemoveItem(workspace: selectedWorkspaceName, removedPaths: removed, previousOrder: prevOrder))

        let remainingPaths = prevOrder.filter { !removedSet.contains($0) }
        repo.saveFileList(url: repo.wsURL(selectedWorkspaceName), paths: remainingPaths)

        let nextEntries = wsEntries.filter { !removedSet.contains($0.path) }
        wsEntriesCache[selectedWorkspaceName] = nextEntries

        let nextFiltered = filteredWsEntries.filter { !removedSet.contains($0.path) }
        if !nextFiltered.isEmpty {
            let nextIdx = min(firstIdx, nextFiltered.count - 1)
            selectedWsPaths = [nextFiltered[nextIdx].path]
        } else {
            selectedWsPaths.removeAll()
        }

        wsEntries = nextEntries
        applyWsFilter()
        refreshWorkspaceList()
        statusMessage = "已移除 \(removed.count) 项（⌘Z 可撤销）"
    }

    func undoLastRemove() {
        guard let item = undoStack.popLast() else { return }
        repo.saveFileList(url: repo.wsURL(item.workspace), paths: item.previousOrder)
        wsEntriesCache.removeValue(forKey: item.workspace)
        refreshWorkspaceList()
        if item.workspace != selectedWorkspaceName {
            selectWorkspace(item.workspace)
        } else {
            loadCurrentWorkspaceFiles()
        }
        selectedWsPaths = Set(item.removedPaths)
        statusMessage = "已撤销移除（恢复 \(item.removedPaths.count) 项）"
    }

    func moveWsRows(up: Bool) {
        guard !selectedWorkspaceName.isEmpty, wsFilterText.isEmpty, !sortPreviewActive else {
            if !wsFilterText.isEmpty || sortPreviewActive {
                statusMessage = "过滤或排序预览状态下暂不支持上下移动"
            }
            return
        }
        var paths = wsEntries.map { $0.path }
        let selectedIndices = paths.indices.filter { selectedWsPaths.contains(paths[$0]) }
        guard !selectedIndices.isEmpty else { return }

        if up {
            guard selectedIndices.first! > 0 else { return }
            for idx in selectedIndices {
                paths.swapAt(idx, idx - 1)
            }
        } else {
            guard selectedIndices.last! < paths.count - 1 else { return }
            for idx in selectedIndices.reversed() {
                paths.swapAt(idx, idx + 1)
            }
        }
        let moved = paths
        let prevOrder = wsEntries.map { $0.path }
        if moved != prevOrder {
            undoStack.append(UndoRemoveItem(workspace: selectedWorkspaceName, removedPaths: Array(selectedWsPaths), previousOrder: prevOrder))
        }
        repo.saveFileList(url: repo.wsURL(selectedWorkspaceName), paths: moved)
        loadCurrentWorkspaceFiles()
        statusMessage = up ? "已上移选中项（⌘Z 可撤销）" : "已下移选中项（⌘Z 可撤销）"
    }

    func reorderWsRows(fromIndices: IndexSet, toRow: Int) {
        guard !selectedWorkspaceName.isEmpty, wsFilterText.isEmpty, !sortPreviewActive else { return }
        let prevOrder = wsEntries.map { $0.path }
        var paths = prevOrder
        let validIndices = fromIndices.filter { $0 >= 0 && $0 < paths.count }
        guard !validIndices.isEmpty else { return }
        let moving = validIndices.sorted().map { paths[$0] }
        let offset = validIndices.filter { $0 < toRow }.count
        for idx in validIndices.sorted(by: >) {
            paths.remove(at: idx)
        }
        let dest = max(0, min(paths.count, toRow - offset))
        paths.insert(contentsOf: moving, at: dest)
        guard paths != prevOrder else { return }
        undoStack.append(UndoRemoveItem(workspace: selectedWorkspaceName, removedPaths: moving, previousOrder: prevOrder))
        repo.saveFileList(url: repo.wsURL(selectedWorkspaceName), paths: paths)
        loadCurrentWorkspaceFiles()
        selectedWsPaths = Set(moving)
        statusMessage = "已调整文件顺序（⌘Z 可撤销）"
    }

    func transferPaths(_ paths: [String], toWorkspace targetWs: String, move: Bool) {
        addPaths(paths, toWorkspace: targetWs)
        if move && !selectedWorkspaceName.isEmpty && targetWs != selectedWorkspaceName {
            let set = Set(paths)
            let remaining = wsEntries.map { $0.path }.filter { !set.contains($0) }
            repo.saveFileList(url: repo.wsURL(selectedWorkspaceName), paths: remaining)
            wsEntriesCache.removeValue(forKey: selectedWorkspaceName)
            refreshWorkspaceList()
            loadCurrentWorkspaceFiles()
        }
        statusMessage = "\(move ? "已移动" : "已复制") \(paths.count) 项到 [\(targetWs)]"
    }

    func launchWorkspace(named name: String) {
        let paths = repo.loadFileList(url: repo.wsURL(name))
        let opened = openPaths(paths, skipBatchConfirm: false)
        if opened > 0 {
            statusMessage = "已启动工作区 [\(name)]（打开 \(opened) 个文件）"
            if repo.config.hideAfterLaunch {
                hideToBackground()
            }
        }
    }

    func launchSelectedWorkspaces() {
        let targets = selectedWorkspaceNames.isEmpty ? (selectedWorkspaceName.isEmpty ? [] : [selectedWorkspaceName]) : Array(selectedWorkspaceNames)
        guard !targets.isEmpty else { return }
        var allPaths: [String] = []
        for ws in targets {
            allPaths.append(contentsOf: repo.loadFileList(url: repo.wsURL(ws)))
        }
        let opened = openPaths(allPaths, skipBatchConfirm: false)
        if opened > 0 {
            statusMessage = "已启动工作区（打开 \(opened) 个文件）"
            if repo.config.hideAfterLaunch {
                hideToBackground()
            }
        }
    }

    @discardableResult
    func openPaths(_ paths: [String], skipBatchConfirm: Bool = false) -> Int {
        let fm = FileManager.default
        let valid = paths.filter { fm.fileExists(atPath: $0) }
        let missingCount = paths.count - valid.count

        guard !valid.isEmpty else {
            if missingCount > 0 {
                let alert = NSAlert()
                alert.messageText = "无法打开文件"
                alert.informativeText = "所选工作区中的 \(missingCount) 个路径均已失效，请先修复或更新文件列表。"
                alert.alertStyle = .informational
                alert.addButton(withTitle: "确定")
                alert.runModal()
            } else {
                statusMessage = "工作区为空，暂无可打开的文件"
            }
            return 0
        }

        if !skipBatchConfirm && valid.count > 8 {
            let alert = NSAlert()
            alert.messageText = "高风险操作确认"
            var msg = "即将同时打开 \(valid.count) 个文件，可能导致系统短暂卡顿或打开大量窗口。\n确定继续吗？"
            if missingCount > 0 {
                msg += "\n（另有 \(missingCount) 个失效路径将自动跳过）"
            }
            alert.informativeText = msg
            alert.alertStyle = .warning
            alert.addButton(withTitle: "继续打开")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return 0 }
        }

        var opened = 0
        for p in valid {
            NSWorkspace.shared.open(URL(fileURLWithPath: p))
            opened += 1
        }
        if opened > 0 {
            statusMessage = missingCount > 0
                ? "已打开 \(opened) 个文件（跳过 \(missingCount) 个失效路径）"
                : "已打开 \(opened) 个文件"
        }
        return opened
    }

    func revealInFinder(_ paths: [String]) {
        let urls = paths.filter { FileManager.default.fileExists(atPath: $0) }.prefix(10).map { URL(fileURLWithPath: $0) }
        if !urls.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    func moveToTrash(_ paths: [String]) {
        let fm = FileManager.default
        let valid = paths.filter { fm.fileExists(atPath: $0) }
        guard !valid.isEmpty else { return }

        let previewNames = valid.prefix(3).map { ($0 as NSString).lastPathComponent }.joined(separator: "、")
        let suffix = valid.count > 3 ? " 等共 \(valid.count) 项" : "（共 \(valid.count) 项）"
        let alert = NSAlert()
        alert.messageText = "移到废纸篓确认"
        alert.informativeText = "确定要将磁盘上的实际文件移到废纸篓吗？\n\(previewNames)\(suffix)"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "移到废纸篓")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        var trashed: [String] = []
        for p in valid {
            do {
                try fm.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: nil)
                trashed.append(p)
            } catch {
                AppLogger.shared.error("Trash failed for \(p): \(error.localizedDescription)")
            }
        }
        if !trashed.isEmpty && activeTab == .workspaces && !selectedWorkspaceName.isEmpty {
            let set = Set(trashed)
            let remaining = wsEntries.map { $0.path }.filter { !set.contains($0) }
            repo.saveFileList(url: repo.wsURL(selectedWorkspaceName), paths: remaining)
            loadCurrentWorkspaceFiles()
            refreshWorkspaceList()
        }
        if activeTab == .history {
            refreshHistoryTab(silent: true)
        }
        statusMessage = "已移到废纸篓 \(trashed.count) 项"
    }

    func copyPathsToPasteboard(_ paths: [String]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(paths.joined(separator: "\n"), forType: .string)
        statusMessage = "已复制 \(paths.count) 个路径"
    }

    func copyFileObjectsToPasteboard(_ paths: [String]) {
        let urls = paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) as NSURL }
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls)
        statusMessage = "已复制 \(urls.count) 个文件对象"
    }

    func pasteFilesFromPasteboard() {
        let pb = NSPasteboard.general
        var found: [String] = []
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            for u in urls {
                let p = u.path
                if !p.isEmpty && FileManager.default.fileExists(atPath: p) {
                    found.append(p)
                }
            }
        }
        if found.isEmpty, let txt = pb.string(forType: .string) {
            for line in txt.components(separatedBy: .newlines) {
                let p = cleanImportedPath(line)
                if !p.isEmpty && FileManager.default.fileExists(atPath: p) {
                    found.append(p)
                }
            }
        }
        if !found.isEmpty {
            addPathsToCurrentWorkspace(found)
        }
    }

    // MARK: - Notes

    func openNoteEditor(for paths: [String]) {
        guard !paths.isEmpty else { return }
        noteEditorInitialText = paths.count == 1 ? repo.getNote(for: paths[0]) : ""
        noteEditorTargetPaths = paths
    }

    func saveNotes(for paths: [String], note: String) {
        repo.setNotes(paths: paths, note: note)
        loadCurrentWorkspaceFiles()
        filterHistory()
        statusMessage = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "已清除备注" : "已保存备注"
    }

    // MARK: - Missing Path Repair

    func repairMissingPaths() {
        guard !selectedWorkspaceName.isEmpty else { return }
        let missing = missingPathsInCurrentWs
        guard !missing.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.title = "选择新目录以智能修复 \(missing.count) 个失效路径"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let dirURL = panel.url {
            let baseDir = dirURL.path
            let fm = FileManager.default
            var replacementMap: [String: String] = [:]
            for oldPath in missing {
                let fileName = (oldPath as NSString).lastPathComponent
                let direct = (baseDir as NSString).appendingPathComponent(fileName)
                if fm.fileExists(atPath: direct) {
                    replacementMap[oldPath] = direct
                } else if let enumerator = fm.enumerator(atPath: baseDir) {
                    while let sub = enumerator.nextObject() as? String {
                        if (sub as NSString).lastPathComponent == fileName {
                            replacementMap[oldPath] = (baseDir as NSString).appendingPathComponent(sub)
                            break
                        }
                    }
                }
            }
            if !replacementMap.isEmpty {
                let updated = wsEntries.map { replacementMap[$0.path] ?? $0.path }
                repo.saveFileList(url: repo.wsURL(selectedWorkspaceName), paths: updated)
                loadCurrentWorkspaceFiles()
                statusMessage = "已智能修复 \(replacementMap.count) 个失效路径"
            } else {
                statusMessage = "未在所选目录找到匹配文件名"
            }
        }
    }

    // MARK: - Import / Export

    func exportCurrentWorkspace() {
        guard !selectedWorkspaceName.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = "导出工作区"
        panel.nameFieldStringValue = "\(selectedWorkspaceName).txt"
        if panel.runModal() == .OK, let url = panel.url {
            repo.saveFileList(url: url, paths: wsEntries.map { $0.path })
            statusMessage = "已导出工作区到 \(url.lastPathComponent)"
        }
    }

    func importWorkspace() {
        let panel = NSOpenPanel()
        panel.title = "导入工作区文件 (.txt)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            let paths = repo.loadFileList(url: url)
            let name = url.deletingPathExtension().lastPathComponent
            repo.saveFileList(url: repo.wsURL(name), paths: paths)
            repo.prependWorkspaceOrder(name)
            refreshWorkspaceList()
            selectWorkspace(name)
            statusMessage = "已导入工作区 [\(name)]（\(paths.count) 项）"
        }
    }

    // MARK: - Recent History

    func refreshHistoryTab(silent: Bool = false) {
        let maxScan = max(10, repo.config.maxScanFiles)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let paths = RecentHistoryService.scanRecentFiles(maxScan: maxScan)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.historyEntries = paths.map { FileEntry.fromPath($0, note: self.repo.getNote(for: $0)) }
                self.filterHistory()
                if !silent {
                    self.statusMessage = "已刷新最近历史（\(self.historyEntries.count) 项）"
                }
            }
        }
    }

    private func scheduleHistoryFilter() {
        filterDebounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.filterHistory()
        }
        filterDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    func filterHistory() {
        let kw = histFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if kw.isEmpty {
            filteredHistoryEntries = historyEntries
            return
        }
        filteredHistoryEntries = historyEntries
            .map { ($0, $0.matchScore(query: kw)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .map { $0.0 }
    }

    func autoSaveSession() {
        if !historyEntries.isEmpty {
            repo.saveFileList(url: repo.autosaveFile, paths: historyEntries.map { $0.path })
            return
        }
        let paths = RecentHistoryService.scanRecentFiles(maxScan: max(10, repo.config.maxScanFiles))
        if !paths.isEmpty {
            repo.saveFileList(url: repo.autosaveFile, paths: paths)
        }
    }

    func restoreAutosavedSession() {
        var source = historyEntries.map { $0.path }
        if source.isEmpty {
            source = repo.loadFileList(url: repo.autosaveFile)
        }
        let (ordered, counts) = repo.buildOrderedRestoreList(paths: source)
        guard !ordered.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "提示"
            alert.informativeText = "暂无可恢复的近期文档记录。"
            alert.alertStyle = .informational
            alert.addButton(withTitle: "确定")
            alert.runModal()
            return
        }

        let confirm = NSAlert()
        confirm.messageText = "恢复确认"
        confirm.informativeText = "确定要按分类限流顺序恢复最近历史中的 \(ordered.count) 个文档吗？\n(DOC:\(counts["DOC"] ?? 0)  XLS:\(counts["XLS"] ?? 0)  PPT:\(counts["PPT"] ?? 0)  PDF:\(counts["PDF"] ?? 0)  其他:\(counts["OTHER"] ?? 0))"
        confirm.alertStyle = .informational
        confirm.addButton(withTitle: "恢复")
        confirm.addButton(withTitle: "取消")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }

        openPaths(ordered, skipBatchConfirm: true)
        statusMessage = "已按序恢复 \(ordered.count) 个文件 (DOC:\(counts["DOC"] ?? 0) XLS:\(counts["XLS"] ?? 0) PPT:\(counts["PPT"] ?? 0) PDF:\(counts["PDF"] ?? 0))"
    }

    func restoreSelectedHistory() {
        let targets = filteredHistoryEntries.filter { selectedHistoryPaths.contains($0.path) }.map { $0.path }
        openPaths(targets)
    }

    func addHistoryToCurrentWorkspace() {
        let targets = filteredHistoryEntries.filter { selectedHistoryPaths.contains($0.path) }.map { $0.path }
        guard !targets.isEmpty else { return }
        addPathsToCurrentWorkspace(targets)
    }

    func saveHistoryAsNewWorkspace(name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let targets: [String]
        if activeTab == .history {
            let selected = filteredHistoryEntries.filter { selectedHistoryPaths.contains($0.path) }.map { $0.path }
            targets = selected.isEmpty ? filteredHistoryEntries.map { $0.path } : selected
        } else {
            let selected = filteredWsEntries.filter { selectedWsPaths.contains($0.path) }.map { $0.path }
            targets = selected.isEmpty ? filteredWsEntries.map { $0.path } : selected
        }
        guard !targets.isEmpty else {
            statusMessage = "当前列表为空，无法保存为新工作区"
            return
        }
        let destURL = repo.wsURL(clean)
        if FileManager.default.fileExists(atPath: destURL.path) {
            let alert = NSAlert()
            alert.messageText = "覆盖工作区确认"
            alert.informativeText = "工作区「\(clean)」已存在，确定要用当前选中的 \(targets.count) 项覆盖它吗？"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "覆盖")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        repo.saveFileList(url: destURL, paths: targets)
        repo.prependWorkspaceOrder(clean)
        refreshWorkspaceList()
        selectWorkspace(clean)
        activeTab = .workspaces
        statusMessage = "已保存 \(targets.count) 项为新工作区 [\(clean)]"
    }
}
