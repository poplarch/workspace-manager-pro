import AppKit
import SwiftUI
import WorkspaceManagerCore

extension AppState {
    // MARK: - Notes

    func openNoteEditor(for paths: [String]) {
        guard !paths.isEmpty else { return }
        noteEditorInitialText = paths.count == 1 ? repo.getNote(for: paths[0]) : ""
        noteEditorTargetPaths = paths
    }

    func saveNotes(for paths: [String], note: String) {
        repo.setNotes(paths: paths, note: note)
        loadCurrentWorkspaceFiles()
        let pathSet = Set(paths)
        for category in HistoryFileCategory.allCases {
            guard var list = historyEntriesByCategory[category] else { continue }
            var changed = false
            for idx in list.indices where pathSet.contains(list[idx].path) {
                list[idx].updateNote(note)
                changed = true
            }
            if changed {
                historyEntriesByCategory[category] = list
            }
        }
        for idx in historyEntries.indices where pathSet.contains(historyEntries[idx].path) {
            historyEntries[idx].updateNote(note)
        }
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

    func setHistoryCategory(_ category: HistoryFileCategory) {
        guard historyCategory != category else { return }
        historyCategory = category
        UserDefaults.standard.set(category.rawValue, forKey: "WorkspaceManagerPro.historyCategory")
        if let cached = historyEntriesByCategory[category] {
            historyEntries = cached
            filterHistory()
            return
        }
        if !historyScanInFlight {
            refreshHistoryTab(silent: true)
        }
    }

    func refreshHistoryTab(silent: Bool = false) {
        historyScanGeneration += 1
        let generation = historyScanGeneration
        historyScanInFlight = true
        let maxScan = max(10, repo.config.maxScanFiles)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let itemBuckets = RecentHistoryService.scanAllCategories(maxScan: maxScan)
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard HistoryScanGeneration.shouldPublish(scan: generation, current: self.historyScanGeneration) else { return }
                self.historyScanInFlight = false
                var entryByPath: [String: FileEntry] = [:]
                var entryBuckets: [HistoryFileCategory: [FileEntry]] = [:]
                for category in HistoryFileCategory.allCases {
                    let items = itemBuckets[category] ?? []
                    entryBuckets[category] = items.map { item in
                        if let existing = entryByPath[item.path] {
                            return existing
                        }
                        let built = FileEntry.fromPath(
                            item.path,
                            note: self.repo.getNote(for: item.path),
                            displayTimeOverride: item.activityAt
                        )
                        entryByPath[item.path] = built
                        return built
                    }
                }
                self.historyEntriesByCategory = entryBuckets
                self.historyEntries = entryBuckets[self.historyCategory] ?? []
                self.filterHistory()
                if !silent {
                    self.statusMessage = "已刷新最近历史（\(self.historyCategory.displayName) · \(self.historyEntries.count) 项）"
                }
            }
        }
    }

    func scheduleHistoryFilter() {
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
        if historyScanInFlight { return }
        let paths = RecentHistoryService.scanRecentFiles(maxScan: max(10, repo.config.maxScanFiles), category: historyCategory)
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
