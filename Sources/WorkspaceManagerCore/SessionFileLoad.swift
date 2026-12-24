import Foundation

/// Result of renaming a workspace path list. Metadata is updated only for `.renamed`.
public enum WorkspaceListRename: Equatable {
    case renamed
    case invalidName
    case alreadyExists
    case failed
}

public enum WorkspaceLoadApply: Equatable {
    case apply([String])
    case discard
}

public enum WorkspaceLoad {
    /// Applies a background read only when it is still the latest request and the file was readable.
    /// `.paths([])` is a real empty list. `.missing` and `.unreadable` are not.
    public static func decision(load: SessionFileLoad, loadToken: Int, currentToken: Int) -> WorkspaceLoadApply {
        guard loadToken == currentToken else { return .discard }
        switch load {
        case .paths(let paths):
            return .apply(paths)
        case .missing, .unreadable:
            return .discard
        }
    }
}

/// Result of reading a workspace path list without collapsing failures into an empty workspace.
public enum SessionFileLoad: Equatable {
    /// No file exists at the URL. A new workspace may legitimately have no list yet.
    case missing
    /// A file or directory is present but cannot be decoded as a path list.
    case unreadable
    /// The file was read. An empty array means the file exists and contains no paths.
    case paths([String])
}
