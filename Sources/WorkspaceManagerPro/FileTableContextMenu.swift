import AppKit
import WorkspaceManagerCore

extension FileTableView.Coordinator {
        // MARK: - Context Menu

        private func makeMenuTitle(_ title: String, symbol: String) -> NSAttributedString {
            MenuHelper.attributedTitle(title, symbol: symbol)
        }

        func buildContextMenu(for paths: [String]) -> NSMenu? {
            guard !paths.isEmpty else { return nil }
            let menu = NSMenu()

            let openItem = NSMenuItem(title: "打开文件", action: #selector(ctxOpen), keyEquivalent: "\r")
            openItem.keyEquivalentModifierMask = []
            openItem.attributedTitle = makeMenuTitle("打开文件", symbol: "arrow.up.right.square")
            openItem.target = self
            openItem.representedObject = paths
            menu.addItem(openItem)

            let revealItem = NSMenuItem(title: "在访达中定位", action: #selector(ctxReveal), keyEquivalent: "\r")
            revealItem.keyEquivalentModifierMask = [.command]
            revealItem.attributedTitle = makeMenuTitle("在访达中定位", symbol: "folder")
            revealItem.target = self
            revealItem.representedObject = paths
            menu.addItem(revealItem)

            if parent.isGlobalSearchMode, paths.count == 1,
               let entry = cachedEntries.first(where: { $0.path == paths[0] }),
               !entry.sourceWorkspace.isEmpty {
                let jumpItem = NSMenuItem(title: "定位到工作区「\(entry.sourceWorkspace)」", action: #selector(ctxJumpToWs(_:)), keyEquivalent: "")
                jumpItem.attributedTitle = makeMenuTitle("定位到工作区「\(entry.sourceWorkspace)」", symbol: "arrow.right.circle")
                jumpItem.target = self
                jumpItem.representedObject = (entry.sourceWorkspace, entry.path)
                menu.addItem(jumpItem)
            }

            let aiItem = NSMenuItem(title: "发送到 AI 分析", action: #selector(ctxSendToAI), keyEquivalent: "")
            aiItem.attributedTitle = makeMenuTitle("发送到 AI 分析", symbol: "sparkles")
            aiItem.target = self
            aiItem.representedObject = paths
            menu.addItem(aiItem)

            if parent.isWorkspaceMode {
                let noteItem = NSMenuItem(title: "添加 / 编辑备注...", action: #selector(ctxEditNote), keyEquivalent: "")
                noteItem.attributedTitle = makeMenuTitle("添加 / 编辑备注...", symbol: "note.text")
                noteItem.target = self
                noteItem.representedObject = paths
                menu.addItem(noteItem)

                if paths.count == 1, FileManager.default.fileExists(atPath: paths[0]) {
                    let renameItem = NSMenuItem(title: "重命名磁盘原文件...", action: #selector(ctxRenameFile), keyEquivalent: "\r")
                    renameItem.keyEquivalentModifierMask = [.option]
                    renameItem.attributedTitle = makeMenuTitle("重命名磁盘原文件...", symbol: "pencil")
                    renameItem.target = self
                    renameItem.representedObject = paths[0]
                    menu.addItem(renameItem)
                }
            }

            menu.addItem(.separator())

            let otherWorkspaces = parent.allWorkspaces.filter { !parent.isWorkspaceMode || $0.name != parent.currentWorkspace }
            if !otherWorkspaces.isEmpty || !parent.isWorkspaceMode {
                let hasPinned = otherWorkspaces.contains { $0.isPinned }
                let copyWsMenu = NSMenu()
                if !parent.isWorkspaceMode {
                    let newWsItem = MenuHelper.item(
                        "新建工作区并保存...",
                        symbol: "plus",
                        reserveIconSpace: true,
                        target: self,
                        action: #selector(ctxSaveAsNewWorkspace),
                        keyEquivalent: "s",
                        modifiers: [.command]
                    )
                    copyWsMenu.addItem(newWsItem)
                    if !otherWorkspaces.isEmpty {
                        copyWsMenu.addItem(.separator())
                    }
                }
                for ws in otherWorkspaces {
                    let mi = NSMenuItem(title: ws.name, action: #selector(ctxCopyToWs(_:)), keyEquivalent: "")
                    if ws.isPinned || hasPinned || !parent.isWorkspaceMode {
                        mi.attributedTitle = MenuHelper.attributedTitle(ws.name, symbol: ws.isPinned ? "pin.fill" : nil)
                    }
                    mi.target = self
                    mi.representedObject = (ws.name, paths)
                    copyWsMenu.addItem(mi)
                }
                let copyWsRoot = NSMenuItem(title: "复制到工作区", action: nil, keyEquivalent: "")
                copyWsRoot.attributedTitle = makeMenuTitle("复制到工作区", symbol: "doc.on.doc")
                copyWsRoot.submenu = copyWsMenu
                menu.addItem(copyWsRoot)

                if parent.isWorkspaceMode && !otherWorkspaces.isEmpty {
                    let moveWsMenu = NSMenu()
                    for ws in otherWorkspaces {
                        let mi = NSMenuItem(title: ws.name, action: #selector(ctxMoveToWs(_:)), keyEquivalent: "")
                        if ws.isPinned || hasPinned {
                            mi.attributedTitle = MenuHelper.attributedTitle(ws.name, symbol: ws.isPinned ? "pin.fill" : nil)
                        }
                        mi.target = self
                        mi.representedObject = (ws.name, paths)
                        moveWsMenu.addItem(mi)
                    }
                    let moveWsRoot = NSMenuItem(title: "移动到工作区", action: nil, keyEquivalent: "")
                    moveWsRoot.attributedTitle = makeMenuTitle("移动到工作区", symbol: "arrow.right.doc.on.clipboard")
                    moveWsRoot.submenu = moveWsMenu
                    menu.addItem(moveWsRoot)
                }
                menu.addItem(.separator())
            }

            let copyPathItem = NSMenuItem(title: "复制文件路径", action: #selector(ctxCopyPaths), keyEquivalent: "c")
            copyPathItem.keyEquivalentModifierMask = [.command, .shift]
            copyPathItem.attributedTitle = makeMenuTitle("复制文件路径", symbol: "link")
            copyPathItem.target = self
            copyPathItem.representedObject = paths
            menu.addItem(copyPathItem)

            let copyObjItem = NSMenuItem(title: "复制文件对象", action: #selector(ctxCopyFiles), keyEquivalent: "c")
            copyObjItem.keyEquivalentModifierMask = [.command]
            copyObjItem.attributedTitle = makeMenuTitle("复制文件对象", symbol: "doc.on.clipboard")
            copyObjItem.target = self
            copyObjItem.representedObject = paths
            menu.addItem(copyObjItem)

            menu.addItem(.separator())

            if parent.isWorkspaceMode && !parent.isGlobalSearchMode {
                let removeItem = NSMenuItem(title: "从工作区移除", action: #selector(ctxRemove), keyEquivalent: "\u{8}")
                removeItem.keyEquivalentModifierMask = []
                removeItem.attributedTitle = makeMenuTitle("从工作区移除", symbol: "minus.circle")
                removeItem.target = self
                menu.addItem(removeItem)
            }

            let trashItem = NSMenuItem(title: "移到废纸篓", action: #selector(ctxTrash), keyEquivalent: "")
            trashItem.attributedTitle = makeMenuTitle("移到废纸篓", symbol: "trash")
            trashItem.target = self
            trashItem.representedObject = paths
            menu.addItem(trashItem)

            return menu
        }

        @objc private func ctxOpen(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onOpenPaths(paths) }
        }

        @objc private func ctxReveal(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onRevealInFinder(paths) }
        }

        @objc private func ctxEditNote(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onEditNotes(paths) }
        }

        @objc private func ctxRenameFile(_ sender: NSMenuItem) {
            if let path = sender.representedObject as? String { parent.onRenameFile?(path) }
        }

        @objc private func ctxSaveAsNewWorkspace() {
            parent.onSaveAsNewWorkspace?()
        }

        @objc private func ctxJumpToWs(_ sender: NSMenuItem) {
            if let pair = sender.representedObject as? (String, String) {
                parent.onJumpToWorkspace?(pair.0, pair.1)
            }
        }

        @objc private func ctxSendToAI(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] {
                parent.onSendToAI?(paths)
            }
        }

        @objc private func ctxCopyToWs(_ sender: NSMenuItem) {
            if let (ws, paths) = sender.representedObject as? (String, [String]) {
                parent.onTransferToWorkspace(ws, paths, false)
            }
        }

        @objc private func ctxMoveToWs(_ sender: NSMenuItem) {
            if let (ws, paths) = sender.representedObject as? (String, [String]) {
                parent.onTransferToWorkspace(ws, paths, true)
            }
        }

        @objc private func ctxCopyPaths(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onCopyPaths(paths) }
        }

        @objc private func ctxCopyFiles(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onCopyFiles(paths) }
        }

        @objc private func ctxRemove() {
            parent.onDeleteSelected?()
        }

        @objc private func ctxTrash(_ sender: NSMenuItem) {
            if let paths = sender.representedObject as? [String] { parent.onMoveToTrash(paths) }
        }
}

