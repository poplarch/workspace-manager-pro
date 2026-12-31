import Foundation

public enum InlineTextSegment: Equatable, Sendable {
    case plain(String)
    case code(String)
}

public struct SearchSyntaxChip: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let token: String

    public init(label: String, token: String) {
        self.id = label
        self.label = label
        self.token = token
    }
}

/// Pure UX copy, formatting, and progressive-disclosure helpers shared across macOS views and tests.
public enum UXDisplayHelpers {
    // Concise placeholders (keep scannable, never dump syntax walls inside TextFields).
    public static let workspaceFilterPlaceholder = "过滤文件…"
    public static let historySearchPlaceholder = "搜索文件名或拼音…"
    public static let aiComposerPlaceholder = "提问，或拖入文件 / 粘贴截图…"
    public static let quickChatPlaceholder = "快速提问…"

    public static let historySyntaxChips: [SearchSyntaxChip] = [
        SearchSyntaxChip(label: "排除 !词", token: "!"),
        SearchSyntaxChip(label: "仅 PDF", token: "ext:pdf"),
        SearchSyntaxChip(label: "按路径", token: "path:"),
        SearchSyntaxChip(label: "多词空格", token: " ")
    ]

    /// Parses backtick-wrapped inline code tokens inside changelog items without leaving raw backticks.
    public static func parseInlineCodeSegments(_ text: String) -> [InlineTextSegment] {
        guard !text.isEmpty else { return [] }
        var segments: [InlineTextSegment] = []
        var plainBuffer = ""
        var idx = text.startIndex

        func flushPlain() {
            if !plainBuffer.isEmpty {
                segments.append(.plain(plainBuffer))
                plainBuffer.removeAll(keepingCapacity: true)
            }
        }

        while idx < text.endIndex {
            if text[idx] == "`" {
                let afterOpen = text.index(after: idx)
                if let closeIdx = text[afterOpen...].firstIndex(of: "`") {
                    let inner = String(text[afterOpen..<closeIdx])
                    if !inner.isEmpty {
                        flushPlain()
                        segments.append(.code(inner))
                        idx = text.index(after: closeIdx)
                        continue
                    } else {
                        plainBuffer.append("``")
                        idx = text.index(after: closeIdx)
                        continue
                    }
                }
            }
            plainBuffer.append(text[idx])
            idx = text.index(after: idx)
        }
        flushPlain()
        return segments
    }

    /// Splits `"短标题：正文"` changelog entries so the UI can highlight concise release-note leads.
    public static func splitChangelogLead(_ raw: String) -> (lead: String?, body: String) {
        guard let colonIdx = raw.firstIndex(of: "：") else {
            return (nil, raw)
        }
        let lead = String(raw[..<colonIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
        let body = String(raw[raw.index(after: colonIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lead.isEmpty, lead.count <= 20, !body.isEmpty else {
            return (nil, raw)
        }
        return (lead, body)
    }

    public static func workspaceMetaText(fileCount: Int) -> String {
        if fileCount <= 0 {
            return "仅快捷方式 · 暂无文件"
        }
        return "仅快捷方式 · \(fileCount) 个文件"
    }

    public static func openWorkspaceButtonTitle(fileCount: Int) -> String {
        fileCount > 0 ? "全部打开 (\(fileCount))" : "全部打开"
    }

    public static func appendSyntaxToken(query: String, token: String) -> String {
        if token == " " {
            return query.hasSuffix(" ") || query.isEmpty ? query : query + " "
        }
        let trimmedEnd = query.trimmingCharacters(in: .whitespaces)
        if trimmedEnd.isEmpty {
            return token
        }
        return "\(trimmedEnd) \(token)"
    }

    public static func shouldShowHistorySelectionBar(selectedCount: Int) -> Bool {
        selectedCount > 0
    }

    public static func historySelectionSummary(selectedCount: Int) -> String {
        "已选 \(max(0, selectedCount)) 项"
    }

    public static func modelSourceBadge(
        provider: AIProvider,
        geminiMode: GeminiConnectionMode,
        acpReady: Bool,
        grokSignedIn: Bool
    ) -> String {
        switch provider {
        case .gemini:
            return (geminiMode == .acp && acpReady) ? "订阅" : "API"
        case .grok:
            return grokSignedIn ? "订阅" : "API"
        }
    }

    public static func shouldShowQuickStartGuide(workspaceCount: Int, currentFileCount: Int) -> Bool {
        workspaceCount == 0 && currentFileCount == 0
    }

    /// Detects proxy URL from process environment variables for display/suggestion only (never auto-applied).
    public static func detectEnvironmentProxy(
        from environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> (key: String, value: String)? {
        let priorityKeys = ["HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy"]
        for key in priorityKeys {
            if let value = environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return (key: key, value: value)
            }
        }
        return nil
    }
}

/// Progressive-disclosure policy for the in-app Changelog sheet so long release histories
/// remain crisp and scannable: latest 2 releases open by default, older releases collapse
/// into single-line headers, and entries beyond `initialVisibleCount` stay tucked behind
/// a "show older releases" button.
public enum ChangelogCollapsePolicy {
    public static let defaultExpandedCount: Int = 2
    public static let initialVisibleCount: Int = 12

    public static func defaultExpandedIds(for entries: [ChangelogEntry]) -> Set<String> {
        Set(entries.prefix(defaultExpandedCount).map(\.id))
    }

    public static func visibleEntries(from entries: [ChangelogEntry], showAll: Bool) -> [ChangelogEntry] {
        showAll ? entries : Array(entries.prefix(initialVisibleCount))
    }

    public static func hiddenOlderCount(totalCount: Int, showAll: Bool) -> Int {
        guard !showAll else { return 0 }
        return max(0, totalCount - initialVisibleCount)
    }

    public static func shouldShowExpandAllToggle(totalCount: Int) -> Bool {
        totalCount > defaultExpandedCount
    }

    public static func allExpanded(entries: [ChangelogEntry], expandedIds: Set<String>) -> Bool {
        guard !entries.isEmpty else { return false }
        return entries.allSatisfy { expandedIds.contains($0.id) }
    }
}
