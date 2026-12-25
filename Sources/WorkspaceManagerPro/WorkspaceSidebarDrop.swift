import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

struct WorkspaceRowDropDelegate: DropDelegate {
    let ws: WorkspaceSummary
    let state: AppState
    let local: SidebarLocalState
    let onReorder: (String, String, Bool) -> Void
    let onFileDrop: ([NSItemProvider], String) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        if let src = local.draggingWsName {
            return state.repo.isPinned(src) == ws.isPinned
        }
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if let src = local.draggingWsName {
            guard state.repo.isPinned(src) == ws.isPinned else {
                local.reorderInsertTarget = nil
                return DropProposal(operation: .forbidden)
            }
            if src != ws.name {
                let after = info.location.y >= 18
                local.reorderInsertTarget = (ws.name, after)
            } else {
                local.reorderInsertTarget = nil
            }
            local.dropTargetWs = nil
            return DropProposal(operation: .move)
        }
        local.reorderInsertTarget = nil
        local.dropTargetWs = ws.name
        let isMove = state.activeTab == .workspaces && !state.activeDraggedPaths.isEmpty && ws.name != state.selectedWorkspaceName && !NSEvent.modifierFlags.contains(.option)
        return DropProposal(operation: isMove ? .move : .copy)
    }

    func dropExited(info: DropInfo) {
        if local.dropTargetWs == ws.name {
            local.dropTargetWs = nil
        }
        if local.reorderInsertTarget?.name == ws.name {
            local.reorderInsertTarget = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        let insertAfter = local.reorderInsertTarget?.after ?? false
        local.dropTargetWs = nil
        local.reorderInsertTarget = nil

        if let srcName = local.draggingWsName {
            local.draggingWsName = nil
            if srcName != ws.name && state.repo.isPinned(srcName) == ws.isPinned {
                onReorder(srcName, ws.name, insertAfter)
            }
            return true
        }

        if !state.activeDraggedPaths.isEmpty {
            let paths = state.activeDraggedPaths
            state.activeDraggedPaths = []
            if state.activeTab == .workspaces && ws.name != state.selectedWorkspaceName {
                let isCopy = NSEvent.modifierFlags.contains(.option)
                state.transferPaths(paths, toWorkspace: ws.name, move: !isCopy)
            } else {
                state.addPaths(paths, toWorkspace: ws.name)
            }
            state.onHistoryDragState(active: false)
            return true
        }

        let providers = info.itemProviders(for: [UTType.fileURL, UTType.url, UTType.text])
        onFileDrop(providers, ws.name)
        return true
    }
}
