import Foundation

/// Result of reading a workspace path list without collapsing failures into an empty workspace.
public enum SessionFileLoad: Equatable {
    /// No file exists at the URL. A new workspace may legitimately have no list yet.
    case missing
    /// A file or directory is present but cannot be decoded as a path list.
    case unreadable
    /// The file was read. An empty array means the file exists and contains no paths.
    case paths([String])
}
