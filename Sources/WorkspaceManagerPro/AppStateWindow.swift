import AppKit
import SwiftUI
import WorkspaceManagerCore

extension AppState {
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
        NSApp.setActivationPolicy(.accessory)
        NSApp.deactivate()
    }

    func toggleMainWindow() {
        if let win = mainWindow, win.isVisible && NSApp.isActive {
            hideToBackground()
        } else {
            bringToFront()
        }
    }

    func quitApp() {
        prepareForQuit()
        NSApp.terminate(nil)
    }

    func prepareForQuit() {
        saveWindowGeometry()
        autoSaveTimer?.invalidate()
        autoSaveTimer = nil
        historyTimer?.invalidate()
        historyTimer = nil
        themeTimer?.invalidate()
        themeTimer = nil
        quickChatController?.close()
        ai.stopQuickChat()
        ai.shutdownACPBlocking()
        hotkeyManager.unregister()
        quickChatHotkeyManager.unregister()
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
        if activeTab == .ai {
            aiFindBarVisible = true
            aiFindFocusTrigger += 1
        } else {
            focusFilterTrigger += 1
        }
    }

    func openAIGlobalSearch() {
        showAIGlobalSearch = true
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
        if showAIGlobalSearch {
            showAIGlobalSearch = false
            return
        }
        if activeTab == .ai && aiFindBarVisible {
            aiFindBarVisible = false
            return
        }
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

}
