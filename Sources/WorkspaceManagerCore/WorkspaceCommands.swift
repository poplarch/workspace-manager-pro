import Foundation

/// UI-free result of creating or renaming a workspace. `AppState` only applies it.
public struct WorkspaceNameCommand: Equatable {
    public var statusMessage: String?
    public var refreshList: Bool
    public var selectName: String?

    public init(statusMessage: String? = nil, refreshList: Bool = false, selectName: String? = nil) {
        self.statusMessage = statusMessage
        self.refreshList = refreshList
        self.selectName = selectName
    }
}

public enum WorkspaceCommands {
    public static func create(repo: WorkspaceRepository, name: String) -> WorkspaceNameCommand {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return WorkspaceNameCommand() }
        guard repo.createWorkspaceList(named: clean) else {
            return WorkspaceNameCommand(statusMessage: "工作区名称无效")
        }
        return WorkspaceNameCommand(
            statusMessage: "已创建工作区 [\(clean)]",
            refreshList: true,
            selectName: clean
        )
    }

    public static func rename(
        repo: WorkspaceRepository,
        oldName: String,
        newName: String,
        selectedName: String
    ) -> WorkspaceNameCommand {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != oldName else { return WorkspaceNameCommand() }
        switch repo.renameWorkspaceList(from: oldName, to: clean) {
        case .renamed:
            return WorkspaceNameCommand(
                statusMessage: "已重命名工作区为 [\(clean)]",
                refreshList: true,
                selectName: selectedName == oldName ? clean : nil
            )
        case .alreadyExists:
            return WorkspaceNameCommand(statusMessage: "工作区 [\(clean)] 已存在")
        case .invalidName:
            return WorkspaceNameCommand(statusMessage: "工作区名称无效")
        case .failed:
            return WorkspaceNameCommand(statusMessage: "重命名工作区失败")
        }
    }
}
