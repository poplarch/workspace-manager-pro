import Foundation

public enum UserFileRename: Equatable {
    case unchanged
    case invalidName
    case missingSource
    case destinationExists
    case failed(message: String)
    case renamed(newPath: String)
}

public struct UserFileRemoval: Equatable {
    public var remaining: [String]
    public var removed: [String]
}

public struct UserFileTrashFailure: Equatable {
    public var path: String
    public var message: String
}

public struct UserFileTrashResult: Equatable {
    public var trashed: [String]
    public var failures: [UserFileTrashFailure]
}

public protocol UserFileTrashing {
    func fileExists(atPath path: String) -> Bool
    func trashItem(at url: URL) throws
}

public struct FileManagerUserFileTrash: UserFileTrashing {
    public var fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func fileExists(atPath path: String) -> Bool {
        fileManager.fileExists(atPath: path)
    }

    public func trashItem(at url: URL) throws {
        try fileManager.trashItem(at: url, resultingItemURL: nil)
    }
}

public enum WorkspaceTrashListUpdate: Equatable {
    case updated
    case failed(message: String)
}

public struct UserFileTrashEverywhere: Equatable {
    public var trashed: [String]
    public var failures: [UserFileTrashFailure]
    public var lists: WorkspaceTrashListUpdate
}

/// Disk changes for user files. Workspace list files stay in `WorkspaceRepository`.
public enum UserFileGateway {
    public static func renameDiskFile(
        repo: WorkspaceRepository,
        oldPath: String,
        newFileName: String,
        fileManager: FileManager = .default
    ) -> UserFileRename {
        let cleanName = newFileName.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldName = (oldPath as NSString).lastPathComponent
        guard !cleanName.isEmpty, cleanName != oldName else { return .unchanged }
        if cleanName.contains("/") || cleanName.contains("\\") { return .invalidName }
        guard fileManager.fileExists(atPath: oldPath) else { return .missingSource }
        let parentDir = (oldPath as NSString).deletingLastPathComponent
        let newPath = (parentDir as NSString).appendingPathComponent(cleanName)
        guard !fileManager.fileExists(atPath: newPath) else { return .destinationExists }
        do {
            try fileManager.moveItem(atPath: oldPath, toPath: newPath)
        } catch {
            return .failed(message: error.localizedDescription)
        }
        repo.renameNote(oldPath: oldPath, newPath: newPath)
        for workspace in repo.listWorkspaces() {
            let url = repo.wsURL(workspace.name)
            let paths = repo.loadFileList(url: url)
            guard paths.contains(oldPath) else { continue }
            repo.saveFileList(url: url, paths: paths.map { $0 == oldPath ? newPath : $0 })
        }
        return .renamed(newPath: newPath)
    }

    /// Trashes paths that exist. Does not edit workspace lists.
    public static func trashExisting(
        paths: [String],
        trasher: UserFileTrashing = FileManagerUserFileTrash()
    ) -> UserFileTrashResult {
        var trashed: [String] = []
        var failures: [UserFileTrashFailure] = []
        for path in paths where trasher.fileExists(atPath: path) {
            do {
                try trasher.trashItem(at: URL(fileURLWithPath: path))
                trashed.append(path)
            } catch {
                failures.append(UserFileTrashFailure(path: path, message: error.localizedDescription))
            }
        }
        return UserFileTrashResult(trashed: trashed, failures: failures)
    }

    /// Removes already trashed paths from every `Sessions/*.txt` and from notes.
    /// An unreadable or unsaved list stops the rest. Those files are not rewritten, including not rewritten as empty.
    public static func removeFromAllWorkspaces(
        repo: WorkspaceRepository,
        paths: [String],
        saveList: ((URL, [String]) -> Bool)? = nil
    ) -> WorkspaceTrashListUpdate {
        let doomed = Set(paths.filter { !$0.isEmpty })
        guard !doomed.isEmpty else { return .updated }
        let save = saveList ?? { repo.saveFileList(url: $0, paths: $1) }
        let lists = (try? FileManager.default.contentsOfDirectory(atPath: repo.sessionDir.path))?
            .filter { $0.hasSuffix(".txt") }
            .sorted() ?? []
        for name in lists {
            let url = repo.sessionDir.appendingPathComponent(name)
            let title = String(name.dropLast(4))
            switch repo.inspectFileList(url: url) {
            case .missing:
                continue
            case .unreadable:
                return .failed(message: "无法读取「\(title)」的文件列表，已停止更新其余列表。")
            case .paths(let current):
                guard current.contains(where: { doomed.contains($0) }) else { continue }
                let updated = current.filter { !doomed.contains($0) }
                guard save(url, updated) else {
                    return .failed(message: "无法保存「\(title)」的文件列表，尚未写入的列表保持原样。")
                }
            }
        }
        let notesBefore = repo.fileNotes
        var changed = false
        for path in doomed {
            let key = WorkspaceRepository.noteKey(path)
            guard !key.isEmpty, repo.fileNotes.removeValue(forKey: key) != nil else { continue }
            changed = true
        }
        if changed && !repo.saveFileNotes() {
            repo.fileNotes = notesBefore
            return .failed(message: "文件列表已更新，但备注保存失败。")
        }
        return .updated
    }

    public static func trashEverywhere(
        repo: WorkspaceRepository,
        paths: [String],
        trasher: UserFileTrashing = FileManagerUserFileTrash(),
        saveList: ((URL, [String]) -> Bool)? = nil
    ) -> UserFileTrashEverywhere {
        let trash = trashExisting(paths: paths, trasher: trasher)
        let lists = removeFromAllWorkspaces(repo: repo, paths: trash.trashed, saveList: saveList)
        return UserFileTrashEverywhere(trashed: trash.trashed, failures: trash.failures, lists: lists)
    }
}

/// In-memory workspace path lists. Removing a row does not delete the file.
public enum WorkspaceListEdits {
    public static func removal(order: [String], selected: Set<String>) -> UserFileRemoval {
        UserFileRemoval(
            remaining: order.filter { !selected.contains($0) },
            removed: order.filter { selected.contains($0) }
        )
    }
}
