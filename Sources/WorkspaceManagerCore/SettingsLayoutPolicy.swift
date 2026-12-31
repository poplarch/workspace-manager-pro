import CoreGraphics
import Foundation

public enum SettingsTab: Int, CaseIterable, Identifiable, Sendable {
    case general = 0
    case workspace = 1
    case hotkeys = 2
    case models = 3
    case accounts = 4
    case network = 5

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .general: return "通用"
        case .workspace: return "工作区"
        case .hotkeys: return "热键"
        case .models: return "模型"
        case .accounts: return "账号与密钥"
        case .network: return "网络与提示"
        }
    }

    public var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .workspace: return "folder"
        case .hotkeys: return "command"
        case .models: return "cpu"
        case .accounts: return "key"
        case .network: return "network"
        }
    }

    public var subtitle: String {
        switch self {
        case .general: return "字号、主题、窗口行为与更新"
        case .workspace: return "历史记录、自动备份与恢复上限"
        case .hotkeys: return "全局快捷键与浮窗显示行为"
        case .models: return "可用模型、思考档位与默认项"
        case .accounts: return "订阅登录、ACP 与 API 密钥"
        case .network: return "代理测试、超时与系统提示词"
        }
    }

    public static func resolvedTab(from initialPage: Int?) -> SettingsTab {
        guard let initialPage, let tab = SettingsTab(rawValue: initialPage) else {
            return .general
        }
        return tab
    }
}

public enum SettingsModelFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case gemini
    case grok

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部"
        case .gemini: return "Gemini"
        case .grok: return "Grok"
        }
    }
}

public struct SettingsModelTableRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let provider: AIProvider
    public let modelId: String
    public let displayName: String
    public let sourceLabel: String
    public let providerLabel: String
    public let thinkingSummary: String
    public let isDefault: Bool

    public init(
        provider: AIProvider,
        modelId: String,
        displayName: String,
        sourceLabel: String,
        thinkingSummary: String,
        isDefault: Bool
    ) {
        self.id = "\(provider.rawValue)|\(modelId)"
        self.provider = provider
        self.modelId = modelId
        self.displayName = displayName
        self.sourceLabel = sourceLabel
        self.providerLabel = provider.displayName
        self.thinkingSummary = thinkingSummary
        self.isDefault = isDefault
    }
}

/// Pure layout, tab-routing, and model-table aggregation policy for the redesigned
/// Option-A Settings window (top monochrome icon tabs + 6 focused single-screen pages).
public enum SettingsLayoutPolicy {
    public static let windowWidth: CGFloat = 760
    public static let windowHeight: CGFloat = 532

    public static func formatThinkingSummary(_ levels: [ThinkingLevel]) -> String {
        guard !levels.isEmpty else { return "—" }
        return levels.map(\.displayName).joined(separator: " / ")
    }

    public static func buildModelRows(
        defaultProvider: AIProvider,
        defaultGeminiModelId: String,
        defaultGrokModelId: String,
        geminiMode: GeminiConnectionMode,
        geminiACPReady: Bool,
        geminiAPIKeyReady: Bool,
        grokSignedIn: Bool,
        grokAPIKeyReady: Bool,
        acpModels: [ACPModelOption],
        apiModels: [AIModelOption],
        grokModelIDs: [String]
    ) -> [SettingsModelTableRow] {
        var rows: [SettingsModelTableRow] = []
        var seen = Set<String>()

        func appendIfUnique(_ row: SettingsModelTableRow) {
            if seen.insert(row.id).inserted {
                rows.append(row)
            }
        }

        let geminiReady = (geminiMode == .acp && geminiACPReady) || geminiAPIKeyReady
        if geminiReady {
            if geminiMode == .acp && geminiACPReady && !acpModels.isEmpty {
                for m in acpModels {
                    appendIfUnique(SettingsModelTableRow(
                        provider: .gemini,
                        modelId: m.id,
                        displayName: m.name,
                        sourceLabel: "订阅",
                        thinkingSummary: formatThinkingSummary(m.supportedThinkingLevels),
                        isDefault: defaultProvider == .gemini && defaultGeminiModelId == m.id
                    ))
                }
            } else if geminiAPIKeyReady {
                for m in apiModels {
                    appendIfUnique(SettingsModelTableRow(
                        provider: .gemini,
                        modelId: m.id,
                        displayName: m.displayName,
                        sourceLabel: "API",
                        thinkingSummary: formatThinkingSummary(ThinkingLevel.standardCases),
                        isDefault: defaultProvider == .gemini && defaultGeminiModelId == m.id
                    ))
                }
            }
        }

        let grokReady = grokSignedIn || grokAPIKeyReady
        if grokReady {
            let source = grokSignedIn ? "订阅" : "API"
            for id in grokModelIDs {
                let clean = id.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { continue }
                appendIfUnique(SettingsModelTableRow(
                    provider: .grok,
                    modelId: clean,
                    displayName: clean,
                    sourceLabel: source,
                    thinkingSummary: formatThinkingSummary(ThinkingLevel.standardCases),
                    isDefault: defaultProvider == .grok && defaultGrokModelId == clean
                ))
            }
        }

        return rows
    }

    public static func filterModelRows(
        _ rows: [SettingsModelTableRow],
        filter: SettingsModelFilter
    ) -> [SettingsModelTableRow] {
        switch filter {
        case .all: return rows
        case .gemini: return rows.filter { $0.provider == .gemini }
        case .grok: return rows.filter { $0.provider == .grok }
        }
    }

    public static func canSetAsDefault(selectedRow: SettingsModelTableRow?) -> Bool {
        guard let selectedRow else { return false }
        return !selectedRow.isDefault
    }
}

public enum ProxyValidationResult: Equatable, Sendable {
    case systemDefault
    case proxy(scheme: String, host: String, port: Int, displayEndpoint: String)
    case invalid(message: String)
}

public extension SettingsLayoutPolicy {
    /// Strictly validates a configured proxy URL so malformed input never silently falls back
    /// to system/TUN networking during requests or connectivity tests.
    static func parseProxyURL(_ raw: String) -> ProxyValidationResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .systemDefault }
        if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            return .invalid(message: "代理地址不能包含空格")
        }

        let normalized = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard let comps = URLComponents(string: normalized),
              let rawScheme = comps.scheme?.lowercased(),
              ["http", "https", "socks", "socks4", "socks5", "socks5h"].contains(rawScheme) else {
            return .invalid(message: "仅支持 HTTP / HTTPS / SOCKS 代理")
        }
        guard let host = comps.host, !host.isEmpty else {
            return .invalid(message: "代理地址缺少主机名或 IP")
        }
        let defaultPort = rawScheme.hasPrefix("socks") ? 1080 : 7890
        let port = comps.port ?? defaultPort
        guard (1...65535).contains(port) else {
            return .invalid(message: "代理端口必须在 1–65535 之间")
        }
        return .proxy(
            scheme: rawScheme,
            host: host,
            port: port,
            displayEndpoint: "\(host):\(port)"
        )
    }

    static func formatProxyTestSuccess(
        proxy: ProxyValidationResult,
        statusCode: Int,
        latencyMs: Int
    ) -> String {
        switch proxy {
        case .proxy(_, _, _, let endpoint):
            return "代理可用 (\(endpoint) · HTTP \(statusCode) · \(latencyMs) ms)"
        case .systemDefault:
            return "系统网络可用 (HTTP \(statusCode) · \(latencyMs) ms)"
        case .invalid(let message):
            return "不可用：\(message)"
        }
    }
}
