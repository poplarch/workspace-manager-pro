import AppKit
import SwiftUI
import WorkspaceManagerCore

extension AppState {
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
        let edit = WorkspaceListEdits.removal(order: prevOrder, selected: selectedWsPaths)
        guard !edit.removed.isEmpty else { return }
        invalidateBackgroundLoad(for: selectedWorkspaceName)
        undoStack.append(UndoRemoveItem(workspace: selectedWorkspaceName, removedPaths: edit.removed, previousOrder: prevOrder))

        repo.saveFileList(url: repo.wsURL(selectedWorkspaceName), paths: edit.remaining)

        let nextEntries = wsEntries.filter { !selectedWsPaths.contains($0.path) }
        wsEntriesCache[selectedWorkspaceName] = nextEntries

        let nextFiltered = filteredWsEntries.filter { !selectedWsPaths.contains($0.path) }
        if !nextFiltered.isEmpty {
            let nextIdx = min(firstIdx, nextFiltered.count - 1)
            selectedWsPaths = [nextFiltered[nextIdx].path]
        } else {
            selectedWsPaths.removeAll()
        }

        wsEntries = nextEntries
        applyWsFilter()
        refreshWorkspaceList()
        statusMessage = "已移除 \(edit.removed.count) 项（⌘Z 可撤销）"
    }

    func undoLastRemove() {
        guard let item = undoStack.popLast() else { return }
        if let record = item.trashUndo {
            let problems = UserFileGateway.restoreTrashed(repo: repo, record: record)
            wsEntriesCache.removeAll()
            refreshWorkspaceList()
            if !item.workspace.isEmpty {
                if item.workspace != selectedWorkspaceName {
                    selectWorkspace(item.workspace)
                } else {
                    loadCurrentWorkspaceFiles()
                }
                selectedWsPaths = Set(item.removedPaths)
            }
            if problems.isEmpty {
                statusMessage = "已撤销移到废纸篓（恢复 \(record.files.count) 个文件和文件列表）"
            } else {
                statusMessage = "文件列表已恢复，但" + problems.joined(separator: "；")
            }
            return
        }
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
        openPaths(paths, skipBatchConfirm: false) { [weak self] opened in
            guard let self, opened > 0 else { return }
            self.statusMessage = "已启动工作区 [\(name)]（打开 \(opened) 个文件）"
            if self.repo.config.hideAfterLaunch {
                self.hideToBackground()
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
        openPaths(allPaths, skipBatchConfirm: false) { [weak self] opened in
            guard let self, opened > 0 else { return }
            self.statusMessage = "已启动工作区（打开 \(opened) 个文件）"
            if self.repo.config.hideAfterLaunch {
                self.hideToBackground()
            }
        }
    }

    @discardableResult
    func openPaths(_ paths: [String], skipBatchConfirm: Bool = false, onComplete: ((Int) -> Void)? = nil) -> Int {
        let fm = FileManager.default
        let valid = paths.filter { fm.fileExists(atPath: $0) }
        let missingCount = paths.count - valid.count

        guard !valid.isEmpty else {
            if missingCount > 0 {
                AppAlertPresenter.info(
                    palette: palette,
                    tone: .info,
                    symbol: "exclamationmark.circle.fill",
                    title: "无法打开文件",
                    message: "所选中的 \(missingCount) 个路径均已失效，请先修复或更新列表。"
                )
            } else {
                statusMessage = "工作区为空，暂无可打开的文件"
            }
            onComplete?(0)
            return 0
        }

        let performOpen = { [weak self] () -> Int in
            guard let self else { return 0 }
            var opened = 0
            for p in valid {
                NSWorkspace.shared.open(URL(fileURLWithPath: p))
                opened += 1
            }
            if opened > 0 {
                self.statusMessage = missingCount > 0
                    ? "已打开 \(opened) 个文件（跳过 \(missingCount) 个失效路径）"
                    : "已打开 \(opened) 个文件"
            }
            onComplete?(opened)
            return opened
        }

        switch BatchOpen.confirmation(validCount: valid.count, skipBatchConfirm: skipBatchConfirm) {
        case .needsConfirmation:
            let detail = missingCount > 0 ? "另有 \(missingCount) 个失效路径将自动跳过" : nil
            AppAlertPresenter.confirm(
                palette: palette,
                tone: .warning,
                symbol: "square.on.square.fill",
                title: "批量打开 \(valid.count) 个文件",
                message: "同时打开大量文件可能导致系统短暂卡顿或弹出多个窗口，确定继续吗？",
                detail: detail,
                confirmTitle: "继续打开",
                onConfirm: { _ = performOpen() }
            )
            return 0
        case .proceed, .alreadyConfirmed:
            return performOpen()
        }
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
        AppAlertPresenter.confirm(
            palette: palette,
            tone: .destructive,
            symbol: "trash.fill",
            title: "移到废纸篓",
            message: "确定将磁盘上的原文件移到废纸篓吗？可在访达废纸篓或按 ⌘Z 恢复。",
            detail: "\(previewNames)\(suffix)",
            confirmTitle: "移到废纸篓",
            isDestructive: true,
            onConfirm: { [weak self] in
                guard let self else { return }
                self.performMoveToTrash(valid)
            }
        )
    }

    private func performMoveToTrash(_ valid: [String]) {
        let outcome = UserFileGateway.trashEverywhere(repo: repo, paths: valid)
        for failure in outcome.failures {
            AppLogger.shared.error("Trash failed for \(failure.path): \(failure.message)")
        }
        if !outcome.failures.isEmpty {
            let detail = outcome.failures
                .map { "\(($0.path as NSString).lastPathComponent)：\($0.message)" }
                .joined(separator: "\n")
            AppAlertPresenter.info(
                palette: palette,
                tone: .warning,
                title: "部分文件未能移到废纸篓",
                message: "以下文件处理失败，请检查权限或文件占用状态。",
                detail: detail
            )
        } else if case .failed(let message) = outcome.lists {
            AppAlertPresenter.info(
                palette: palette,
                tone: .warning,
                title: "列表更新未完成",
                message: message
            )
        }
        if !outcome.trashed.isEmpty {
            wsEntriesCache.removeAll()
            if activeTab == .workspaces && !selectedWorkspaceName.isEmpty {
                loadCurrentWorkspaceFiles()
            }
            refreshWorkspaceList()
            if activeTab == .history {
                refreshHistoryTab(silent: true)
            }
            statusMessage = "已移到废纸篓 \(outcome.trashed.count) 项（⌘Z 可撤销）"
            if let undo = outcome.undo {
                undoStack.append(UndoRemoveItem(
                    workspace: selectedWorkspaceName,
                    removedPaths: outcome.trashed,
                    previousOrder: [],
                    trashUndo: undo
                ))
            }
        }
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

}
