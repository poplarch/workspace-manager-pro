import Foundation

public enum FeedbackKind: String, CaseIterable, Identifiable, Sendable {
    case bug
    case feature

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bug: return "Bug 反馈"
        case .feature: return "功能建议"
        }
    }

    public var githubLabel: String {
        switch self {
        case .bug: return "bug"
        case .feature: return "enhancement"
        }
    }

    public var titlePrefix: String {
        switch self {
        case .bug: return "[Bug] "
        case .feature: return "[建议] "
        }
    }

    public var descriptionPlaceholder: String {
        switch self {
        case .bug:
            return "请简述复现步骤、预期行为和实际表现…"
        case .feature:
            return "请简述想解决的问题，以及期望的功能或交互…"
        }
    }

    public var defaultBodyTemplate: String {
        switch self {
        case .bug:
            return "复现步骤：\n1. \n2. \n\n预期行为：\n\n实际表现："
        case .feature:
            return "希望解决的问题：\n\n期望的功能或交互："
        }
    }
}

public struct FeedbackEnvironment: Equatable, Sendable {
    public let appVersion: String
    public let osVersion: String
    public let architecture: String
    public let aiChannel: String
    public let themeMode: String
    public let logLevel: String

    public init(
        appVersion: String,
        osVersion: String,
        architecture: String,
        aiChannel: String,
        themeMode: String,
        logLevel: String
    ) {
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.architecture = architecture
        self.aiChannel = aiChannel
        self.themeMode = themeMode
        self.logLevel = logLevel
    }
}

public enum FeedbackHelper {
    public static let repositoryURL = "https://github.com/poplarch/workspace-manager-pro"
    public static let issuesNewURL = "https://github.com/poplarch/workspace-manager-pro/issues/new"
    public static let fallbackEmail = "poplarch@gmail.com"
    public static let maxURLLength = 3500
    private static let truncationMarker = "\n\n…（内容过长已截断，完整内容请补充到页面中）"

    public static func currentArchitecture() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    public static func currentOSVersionString() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        if v.patchVersion > 0 {
            return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        }
        return "macOS \(v.majorVersion).\(v.minorVersion)"
    }

    /// Strips local paths, URLs, credentials, and key-like tokens from diagnostic metadata fields.
    public static func sanitizeField(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"[a-zA-Z][a-zA-Z0-9+.-]*://[^\s]+"#,
            #"(?:/Users/|/home/|/private/|/tmp/|/var/)[^\s]+"#,
            #"\b(?:AIza[0-9A-Za-z_-]{8,}|sk-[0-9A-Za-z_-]{8,}|ghp_[0-9A-Za-z]{8,}|Bearer\s+[^\s]+)"#,
            #"\b\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?\b"#,
            #"[^\s@]+:[^\s@]+@"#
        ]
        for pattern in patterns {
            s = s.replacingOccurrences(of: pattern, with: "[已脱敏]", options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "unknown" : s
    }

    public static func compactSummary(env: FeedbackEnvironment) -> String {
        let ver = sanitizeField(env.appVersion)
        let os = sanitizeField(env.osVersion)
        let arch = sanitizeField(env.architecture)
        let ai = sanitizeField(env.aiChannel)
        return "v\(ver) · \(os) · \(arch) · \(ai)"
    }

    public static func buildDiagnostics(env: FeedbackEnvironment) -> String {
        let ver = sanitizeField(env.appVersion)
        let os = sanitizeField(env.osVersion)
        let arch = sanitizeField(env.architecture)
        let ai = sanitizeField(env.aiChannel)
        let theme = sanitizeField(env.themeMode)
        let log = sanitizeField(env.logLevel)
        return [
            "### 环境信息",
            "- 应用版本：v\(ver)",
            "- 系统版本：\(os)",
            "- 芯片架构：\(arch)",
            "- AI 通道：\(ai)",
            "- 外观主题：\(theme)",
            "- 日志级别：\(log)"
        ].joined(separator: "\n")
    }

    public static func buildTitle(kind: FeedbackKind, title: String) -> String {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return kind.titlePrefix }
        if cleaned.hasPrefix(kind.titlePrefix) {
            return cleaned
        }
        return kind.titlePrefix + cleaned
    }

    public static func buildIssueBody(
        kind: FeedbackKind,
        description: String,
        includeDiagnostics: Bool,
        env: FeedbackEnvironment
    ) -> String {
        let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = desc.isEmpty ? kind.defaultBodyTemplate : desc
        guard includeDiagnostics else { return primary }
        return primary + "\n\n" + buildDiagnostics(env: env)
    }

    public static func buildGitHubIssueURL(
        kind: FeedbackKind,
        title: String,
        description: String,
        includeDiagnostics: Bool,
        env: FeedbackEnvironment
    ) -> URL {
        let cappedTitle = String(buildTitle(kind: kind, title: title).prefix(100))
        let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDesc = desc.isEmpty ? kind.defaultBodyTemplate : desc
        let footer = includeDiagnostics ? ("\n\n" + buildDiagnostics(env: env)) : ""

        return buildBoundedURL(
            base: {
                var c = URLComponents(string: issuesNewURL)!
                c.queryItems = [
                    URLQueryItem(name: "labels", value: kind.githubLabel),
                    URLQueryItem(name: "title", value: cappedTitle)
                ]
                return c
            },
            bodyKey: "body",
            description: rawDesc,
            footer: footer
        )
    }

    public static func buildMailtoURL(
        kind: FeedbackKind,
        title: String,
        description: String,
        includeDiagnostics: Bool,
        env: FeedbackEnvironment
    ) -> URL {
        let cappedTitle = String(buildTitle(kind: kind, title: title).prefix(100))
        let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDesc = desc.isEmpty ? kind.defaultBodyTemplate : desc
        let footer = includeDiagnostics ? ("\n\n" + buildDiagnostics(env: env)) : ""

        return buildBoundedURL(
            base: {
                var c = URLComponents()
                c.scheme = "mailto"
                c.path = fallbackEmail
                c.queryItems = [
                    URLQueryItem(name: "subject", value: cappedTitle)
                ]
                return c
            },
            bodyKey: "body",
            description: rawDesc,
            footer: footer
        )
    }

    private static func buildBoundedURL(
        base: () -> URLComponents,
        bodyKey: String,
        description: String,
        footer: String
    ) -> URL {
        func makeURL(withBody body: String) -> URL {
            var comps = base()
            var items = comps.queryItems ?? []
            items.append(URLQueryItem(name: bodyKey, value: body))
            comps.queryItems = items
            return comps.url ?? URL(string: issuesNewURL)!
        }

        let fullBody = description + footer
        let fullURL = makeURL(withBody: fullBody)
        if fullURL.absoluteString.count <= maxURLLength {
            return fullURL
        }

        // Binary search the longest description prefix whose percent-encoded URL stays <= maxURLLength,
        // keeping the diagnostics footer intact.
        let chars = Array(description)
        var lo = 0
        var hi = chars.count
        var best = makeURL(withBody: String(truncationMarker.dropFirst(0)) + footer)
        while lo <= hi {
            let mid = (lo + hi) / 2
            let candidateDesc = String(chars[0..<mid]) + truncationMarker
            let candidateURL = makeURL(withBody: candidateDesc + footer)
            if candidateURL.absoluteString.count <= maxURLLength {
                best = candidateURL
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        if best.absoluteString.count <= maxURLLength {
            return best
        }
        return makeURL(withBody: footer.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
