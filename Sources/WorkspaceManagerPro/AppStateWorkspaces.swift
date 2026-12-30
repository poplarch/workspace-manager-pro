import AppKit
import SwiftUI
import WorkspaceManagerCore

extension AppState {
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
            statusMessage = "已加载「\(name)」· \(cached.count) 项"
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

    func invalidateBackgroundLoad(for name: String) {
        guard !name.isEmpty else { return }
        workspaceLoadGeneration[name] = (workspaceLoadGeneration[name] ?? 0) + 1
    }

    private func refreshWorkspaceFilesInBackground(_ name: String) {
        let url = repo.wsURL(name)
        let notesSnapshot = repo.fileNotes
        invalidateBackgroundLoad(for: name)
        let generation = workspaceLoadGeneration[name] ?? 0
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let load = self.repo.inspectFileList(url: url)
            DispatchQueue.main.async {
                let current = self.workspaceLoadGeneration[name] ?? 0
                guard case .apply(let paths) = WorkspaceLoad.decision(load: load, loadToken: generation, currentToken: current) else {
                    return
                }
                let entries = paths.map { p -> FileEntry in
                    let k = WorkspaceRepository.noteKey(p)
                    return FileEntry.fromPath(p, note: k.isEmpty ? "" : (notesSnapshot[k] ?? ""))
                }
                self.wsEntriesCache[name] = entries
                if self.selectedWorkspaceName == name && self.wsEntries != entries {
                    self.wsEntries = entries
                    self.applyWsFilter()
                    self.statusMessage = "已加载「\(name)」· \(entries.count) 项"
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
        invalidateBackgroundLoad(for: target)
        let generation = workspaceLoadGeneration[target] ?? 0
        let load = repo.inspectFileList(url: repo.wsURL(target))
        guard case .apply(let paths) = WorkspaceLoad.decision(
            load: load,
            loadToken: generation,
            currentToken: workspaceLoadGeneration[target] ?? 0
        ) else {
            statusMessage = "无法读取工作区 [\(target)]"
            if let cached = wsEntriesCache[target] {
                wsEntries = cached
                applyWsFilter()
            } else {
                wsEntries = []
                filteredWsEntries = []
            }
            return
        }
        let entries = paths.map { FileEntry.fromPath($0, note: repo.getNote(for: $0)) }
        wsEntriesCache[target] = entries
        wsEntries = entries
        applyWsFilter()
        statusMessage = "已加载「\(target)」· \(wsEntries.count) 项"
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
        let result = WorkspaceFilter.apply(
            query: wsFilterText,
            currentEntries: wsEntries,
            otherWorkspaceMatches: { query in
                self.buildAllWorkspacesEntries(query: query, excludeWorkspace: self.selectedWorkspaceName)
            },
            allWorkspaceMatches: { query in
                self.buildAllWorkspacesEntries(query: query)
            }
        )
        isGlobalWsSearchActive = result.isGlobalSearch
        globalWsFallbackCount = result.fallbackCount
        var list = result.entries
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
        let result = WorkspaceCommands.create(repo: repo, name: name)
        if result.refreshList {
            refreshWorkspaceList()
        }
        if let selected = result.selectName {
            selectWorkspace(selected)
        }
        if let message = result.statusMessage {
            statusMessage = message
        }
    }

    func renameWorkspace(oldName: String, newName: String) {
        let result = WorkspaceCommands.rename(
            repo: repo,
            oldName: oldName,
            newName: newName,
            selectedName: selectedWorkspaceName
        )
        if result.refreshList {
            refreshWorkspaceList()
        }
        if let selected = result.selectName {
            selectWorkspace(selected)
        }
        if let message = result.statusMessage {
            statusMessage = message
        }
    }

    func renameDiskFile(oldPath: String, newFileName: String) {
        let cleanName = newFileName.trimmingCharacters(in: .whitespacesAndNewlines)
        switch UserFileGateway.renameDiskFile(repo: repo, oldPath: oldPath, newFileName: cleanName) {
        case .unchanged:
            return
        case .invalidName:
            AppAlertPresenter.info(
                palette: palette,
                tone: .warning,
                title: "文件名无效",
                message: "文件名不能包含斜杠（/ 或 \\）。"
            )
        case .missingSource:
            AppAlertPresenter.info(
                palette: palette,
                tone: .warning,
                title: "原文件不存在",
                message: "磁盘上的原文件已不存在或已被移动，无法重命名。"
            )
        case .destinationExists:
            AppAlertPresenter.info(
                palette: palette,
                tone: .warning,
                title: "重命名失败",
                message: "同目录下已存在同名文件「\(cleanName)」。"
            )
        case .failed(let message):
            AppAlertPresenter.info(
                palette: palette,
                tone: .warning,
                title: "重命名失败",
                message: message
            )
        case .renamed(let newPath):
            for workspace in repo.listWorkspaces() {
                wsEntriesCache.removeValue(forKey: workspace.name)
            }
            refreshWorkspaceList()
            loadCurrentWorkspaceFiles()
            selectedWsPaths = [newPath]
            statusMessage = "已重命名磁盘文件为 [\(cleanName)]"
        }
    }

    func deleteWorkspace(_ name: String) {
        let count = repo.loadFileList(url: repo.wsURL(name)).count
        AppAlertPresenter.confirm(
            palette: palette,
            tone: .destructive,
            symbol: "folder.badge.minus",
            title: "删除工作区",
            message: "确定要删除工作区「\(name)」吗？仅移除列表记录，不会删除磁盘上的原文件。",
            detail: "包含 \(count) 项文件快捷方式",
            confirmTitle: "删除工作区",
            isDestructive: true,
            onConfirm: { [weak self] in
                guard let self else { return }
                self.performDeleteWorkspace(name)
            }
        )
    }

    private func performDeleteWorkspace(_ name: String) {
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

}
