import Foundation

/// Workspace-list filtering with no UI and no disk access.
/// `all:` is stripped once. The remainder uses `FileEntry.matches` unchanged.
public struct WorkspaceFilterResult: Equatable {
    public var isGlobalSearch: Bool
    public var fallbackCount: Int
    public var entries: [FileEntry]

    public init(isGlobalSearch: Bool, fallbackCount: Int, entries: [FileEntry]) {
        self.isGlobalSearch = isGlobalSearch
        self.fallbackCount = fallbackCount
        self.entries = entries
    }
}

public enum WorkspaceFilter {
    public static func apply(
        query raw: String,
        currentEntries: [FileEntry],
        otherWorkspaceMatches: (String) -> [FileEntry],
        allWorkspaceMatches: (String) -> [FileEntry]
    ) -> WorkspaceFilterResult {
        let kw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if kw.lowercased().hasPrefix("all:") {
            let subKw = String(kw.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            return WorkspaceFilterResult(
                isGlobalSearch: true,
                fallbackCount: 0,
                entries: allWorkspaceMatches(subKw)
            )
        }
        var list = currentEntries
        if !kw.isEmpty {
            list = list.filter { $0.matches(query: kw) }
        }
        let fallback = (!kw.isEmpty && list.isEmpty) ? otherWorkspaceMatches(kw).count : 0
        return WorkspaceFilterResult(isGlobalSearch: false, fallbackCount: fallback, entries: list)
    }
}
