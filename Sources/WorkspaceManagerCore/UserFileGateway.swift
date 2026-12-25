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

public struct UserFileTrashLocation: Equatable {
    public var originalPath: String
    public var trashPath: String

    public init(originalPath: String, trashPath: String) {
        self.originalPath = originalPath
        self.trashPath = trashPath
    }
}

public struct WorkspaceListSnapshot: Equatable {
    public var fileName: String
    public var paths: [String]

    public init(fileName: String, paths: [String]) {
        self.fileName = fileName
        self.paths = paths
    }
}

public struct TrashUndoRecord: Equatable {
    public var files: [UserFileTrashLocation]
    public var lists: [WorkspaceListSnapshot]
    public var notes: [String: String]

    public init(files: [UserFileTrashLocation], lists: [WorkspaceListSnapshot], notes: [String: String]) {
        self.files = files
        self.lists = lists
        self.notes = notes
    }
}

public struct UserFileTrashResult: Equatable {
    public var trashed: [String]
    public var failures: [UserFileTrashFailure]
    public var locations: [UserFileTrashLocation]

    public init(trashed: [String], failures: [UserFileTrashFailure], locations: [UserFileTrashLocation] = []) {
        self.trashed = trashed
        self.failures = failures
        self.locations = locations
    }
}

public protocol UserFileTrashing {
    func fileExists(atPath path: String) -> Bool
    func trashItem(at url: URL) throws
    func trashItemReportingLocation(at url: URL) throws -> URL?
}

extension UserFileTrashing {
    public func trashItemReportingLocation(at url: URL) throws -> URL? {
        try trashItem(at: url)
        return nil
    }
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

    public func trashItemReportingLocation(at url: URL) throws -> URL? {
        var result: NSURL?
        try fileManager.trashItem(at: url, resultingItemURL: &result)
        return result as URL?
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
    public var undo: TrashUndoRecord?

    public init(trashed: [String], failures: [UserFileTrashFailure], lists: WorkspaceTrashListUpdate, undo: TrashUndoRecord? = nil) {
        self.trashed = trashed
        self.failures = failures
        self.lists = lists
        self.undo = undo
    }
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
        var locations: [UserFileTrashLocation] = []
        for path in paths where trasher.fileExists(atPath: path) {
            do {
                let trashedURL = try trasher.trashItemReportingLocation(at: URL(fileURLWithPath: path))
                trashed.append(path)
                if let trashedURL {
                    locations.append(UserFileTrashLocation(originalPath: path, trashPath: trashedURL.path))
                }
            } catch {
                failures.append(UserFileTrashFailure(path: path, message: error.localizedDescription))
            }
        }
        return UserFileTrashResult(trashed: trashed, failures: failures, locations: locations)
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
        let snapshots = listSnapshots(repo: repo, paths: paths)
        var notes: [String: String] = [:]
        for path in paths {
            let note = repo.getNote(for: path)
            if !note.isEmpty { notes[path] = note }
        }
        let trash = trashExisting(paths: paths, trasher: trasher)
        let lists = removeFromAllWorkspaces(repo: repo, paths: trash.trashed, saveList: saveList)
        let undo: TrashUndoRecord?
        if case .updated = lists {
            let files = trash.locations.filter { trash.trashed.contains($0.originalPath) }
            undo = TrashUndoRecord(files: files, lists: snapshots, notes: notes)
        } else {
            undo = nil
        }
        return UserFileTrashEverywhere(trashed: trash.trashed, failures: trash.failures, lists: lists, undo: undo)
    }

    public static func listSnapshots(repo: WorkspaceRepository, paths: [String]) -> [WorkspaceListSnapshot] {
        let doomed = Set(paths.filter { !$0.isEmpty })
        guard !doomed.isEmpty else { return [] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: repo.sessionDir.path))?
            .filter { $0.hasSuffix(".txt") }
            .sorted() ?? []
        var snapshots: [WorkspaceListSnapshot] = []
        for name in names {
            let url = repo.sessionDir.appendingPathComponent(name)
            guard case .paths(let current) = repo.inspectFileList(url: url) else { continue }
            guard current.contains(where: { doomed.contains($0) }) else { continue }
            snapshots.append(WorkspaceListSnapshot(fileName: name, paths: current))
        }
        return snapshots
    }

    /// Moves trashed files back to their original paths, then writes the saved lists and notes.
    /// An occupied original path is left untouched. A missing trash item is reported and skipped.
    public static func restoreTrashed(
        repo: WorkspaceRepository,
        record: TrashUndoRecord,
        fileManager: FileManager = .default
    ) -> [String] {
        var problems: [String] = []
        for file in record.files {
            let name = (file.originalPath as NSString).lastPathComponent
            if fileManager.fileExists(atPath: file.originalPath) {
                problems.append("\(name) 的原位置已有文件，废纸篓中的副本未移动")
                continue
            }
            guard fileManager.fileExists(atPath: file.trashPath) else {
                problems.append("\(name) 已不在废纸篓")
                continue
            }
            do {
                try fileManager.moveItem(atPath: file.trashPath, toPath: file.originalPath)
            } catch {
                problems.append("\(name)：\(error.localizedDescription)")
            }
        }
        for snapshot in record.lists {
            let url = repo.sessionDir.appendingPathComponent(snapshot.fileName)
            _ = repo.saveFileList(url: url, paths: snapshot.paths)
        }
        for (path, note) in record.notes {
            repo.setNotes(paths: [path], note: note)
        }
        return problems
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
