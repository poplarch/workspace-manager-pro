import Foundation

public enum GeminiConnectionMode: String, Codable, Hashable, CaseIterable, Identifiable {
    case acp
    case apiKey

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .acp: return "ACP（推荐）"
        case .apiKey: return "API Key"
        }
    }
}

public struct ACPAgentConfig: Codable, Equatable {
    public var name: String
    public var executablePath: String
    public var argumentsText: String
    public var environmentText: String
    public var sandboxEnabled: Bool
    public var idleTimeoutSeconds: Int

    public init(
        name: String = "Antigravity CLI (agy)",
        executablePath: String = "",
        argumentsText: String = "acp\n--stdio",
        environmentText: String = "",
        sandboxEnabled: Bool = true,
        idleTimeoutSeconds: Int = 900
    ) {
        self.name = name
        self.executablePath = executablePath
        self.argumentsText = argumentsText
        self.environmentText = environmentText
        self.sandboxEnabled = sandboxEnabled
        self.idleTimeoutSeconds = idleTimeoutSeconds
    }

    public static let defaultAGY = ACPAgentConfig()

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Antigravity CLI (agy)"
        executablePath = try c.decodeIfPresent(String.self, forKey: .executablePath) ?? ""
        argumentsText = try c.decodeIfPresent(String.self, forKey: .argumentsText) ?? "acp\n--stdio"
        environmentText = try c.decodeIfPresent(String.self, forKey: .environmentText) ?? ""
        sandboxEnabled = try c.decodeIfPresent(Bool.self, forKey: .sandboxEnabled) ?? true
        let rawIdle = try c.decodeIfPresent(Int.self, forKey: .idleTimeoutSeconds) ?? 900
        idleTimeoutSeconds = max(60, min(3600, rawIdle))
    }
}

public enum ACPConfigParser {
    public static let defaultSearchCandidates: [String] = [
        "/opt/homebrew/bin/agy",
        "/usr/local/bin/agy",
        "/usr/bin/agy"
    ]

    public static func parsedArguments(from text: String) -> [String] {
        text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public static func effectiveArguments(from config: ACPAgentConfig, addDirs: [String] = []) -> [String] {
        var args = parsedArguments(from: config.argumentsText)
        if config.sandboxEnabled && !args.contains("--sandbox") {
            args.append("--sandbox")
        }
        var seenDirs = Set<String>()
        for dir in addDirs {
            let trimmed = dir.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seenDirs.insert(trimmed).inserted else { continue }
            args.append("--add-dir")
            args.append(trimmed)
        }
        return args
    }

    public static func parsedEnvironment(from text: String) -> [String: String] {
        var result: [String: String] = [:]
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            result[key] = value
        }
        return result
    }

    public static func resolveExecutablePath(
        configured: String,
        fileExists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) },
        envPath: String? = ProcessInfo.processInfo.environment["PATH"],
        homeDirectory: String = NSHomeDirectory()
    ) -> String? {
        let trimmed = configured.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let expanded = (trimmed as NSString).expandingTildeInPath
            return fileExists(expanded) ? expanded : nil
        }

        for candidate in defaultSearchCandidates {
            if fileExists(candidate) {
                return candidate
            }
        }
        let homeLocal = (homeDirectory as NSString).appendingPathComponent(".local/bin/agy")
        if fileExists(homeLocal) {
            return homeLocal
        }
        if let envPath = envPath, !envPath.isEmpty {
            for dir in envPath.split(separator: ":") {
                let candidate = (String(dir) as NSString).appendingPathComponent("agy")
                if fileExists(candidate) {
                    return candidate
                }
            }
        }
        return nil
    }
}

public struct ACPIncomingMessage: Equatable {
    public let id: Int?
    public let method: String?
    public let rawJSON: Data

    public init(id: Int?, method: String?, rawJSON: Data) {
        self.id = id
        self.method = method
        self.rawJSON = rawJSON
    }

    public var isResponse: Bool { id != nil && method == nil }
    public var isNotification: Bool { id == nil && method != nil }
    public var isRequest: Bool { id != nil && method != nil }

    public var jsonObject: [String: Any]? {
        (try? JSONSerialization.jsonObject(with: rawJSON)) as? [String: Any]
    }
}

public struct ACPMessageParser {
    private var buffer = Data()

    public init() {}

    public mutating func append(_ data: Data) -> [ACPIncomingMessage] {
        guard !data.isEmpty else { return [] }
        buffer.append(data)
        var messages: [ACPIncomingMessage] = []
        while let newlineIndex = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[..<newlineIndex]
            buffer.removeSubrange(...newlineIndex)
            if let msg = Self.parseLine(Data(lineData)) {
                messages.append(msg)
            }
        }
        return messages
    }

    public mutating func flush() -> [ACPIncomingMessage] {
        guard !buffer.isEmpty else { return [] }
        let tail = buffer
        buffer.removeAll()
        if let msg = Self.parseLine(tail) {
            return [msg]
        }
        return []
    }

    private static func parseLine(_ raw: Data) -> ACPIncomingMessage? {
        guard let line = String(data: raw, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              line.hasPrefix("{"),
              let cleanData = line.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: cleanData)) as? [String: Any] else {
            return nil
        }
        let idValue: Int?
        if let intId = obj["id"] as? Int {
            idValue = intId
        } else if let numId = obj["id"] as? NSNumber {
            idValue = numId.intValue
        } else {
            idValue = nil
        }
        let method = obj["method"] as? String
        return ACPIncomingMessage(id: idValue, method: method, rawJSON: cleanData)
    }
}

public struct ACPServerInfo: Equatable, Sendable {
    public let name: String
    public let version: String
    public let protocolVersion: Int

    public init(name: String, version: String, protocolVersion: Int) {
        self.name = name
        self.version = version
        self.protocolVersion = protocolVersion
    }
}

public struct ACPModelOption: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let supportedThinkingLevels: [ThinkingLevel]

    public init(id: String, name: String, supportedThinkingLevels: [ThinkingLevel] = ThinkingLevel.standardCases) {
        self.id = id
        self.name = name
        self.supportedThinkingLevels = supportedThinkingLevels
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        supportedThinkingLevels = try c.decodeIfPresent([ThinkingLevel].self, forKey: .supportedThinkingLevels) ?? ThinkingLevel.standardCases
    }
}

public struct ACPSessionInfo: Equatable, Sendable {
    public let sessionId: String
    public let tierName: String?
    public let currentModelId: String?
    public let availableModelIds: [String]
    public let configModels: [ACPModelOption]
    public let currentConfigModelId: String?
    public let currentThoughtLevel: String?
    public let supportedThoughtLevels: [String]

    public init(
        sessionId: String,
        tierName: String?,
        currentModelId: String?,
        availableModelIds: [String],
        configModels: [ACPModelOption] = [],
        currentConfigModelId: String? = nil,
        currentThoughtLevel: String? = nil,
        supportedThoughtLevels: [String] = []
    ) {
        self.sessionId = sessionId
        self.tierName = tierName
        self.currentModelId = currentModelId
        self.availableModelIds = availableModelIds
        self.configModels = configModels
        self.currentConfigModelId = currentConfigModelId
        self.currentThoughtLevel = currentThoughtLevel
        self.supportedThoughtLevels = supportedThoughtLevels
    }
}

public struct ACPStreamChunk: Equatable, Sendable {
    public let sessionId: String
    public let thoughtDelta: String
    public let textDelta: String
    public let statusMessage: String?

    public init(sessionId: String, thoughtDelta: String, textDelta: String, statusMessage: String? = nil) {
        self.sessionId = sessionId
        self.thoughtDelta = thoughtDelta
        self.textDelta = textDelta
        self.statusMessage = statusMessage
    }
}

public enum ACPPayloadParser {
    public static func parseInitializeResult(_ json: [String: Any]) -> ACPServerInfo? {
        guard let result = json["result"] as? [String: Any] else { return nil }
        let protocolVersion = (result["protocolVersion"] as? Int) ?? 1
        let info = (result["agentInfo"] as? [String: Any]) ?? (result["serverInfo"] as? [String: Any])
        let name = (info?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = (info?["version"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ACPServerInfo(
            name: (name?.isEmpty == false ? name! : "ACP Server"),
            version: (version?.isEmpty == false ? version! : "unknown"),
            protocolVersion: protocolVersion
        )
    }

    public static func parseNewSessionResult(_ json: [String: Any]) -> ACPSessionInfo? {
        guard let result = json["result"] as? [String: Any],
              let sessionId = result["sessionId"] as? String,
              !sessionId.isEmpty else {
            return nil
        }
        let modelsObj = result["models"] as? [String: Any]
        let currentModelId = modelsObj?["currentModelId"] as? String
        let rawAvailable = modelsObj?["availableModels"] as? [[String: Any]] ?? []
        let available = rawAvailable.compactMap { $0["modelId"] as? String }

        var configModels: [ACPModelOption] = []
        var currentConfigModelId: String? = nil
        var currentThoughtLevel: String? = nil
        var supportedThoughtLevels: [String] = []

        let configOptions = (result["configOptions"] as? [[String: Any]]) ?? []
        if let thoughtOpt = configOptions.first(where: {
            ($0["id"] as? String) == "thought_level" || ($0["category"] as? String) == "thought_level"
        }) {
            currentThoughtLevel = thoughtOpt["currentValue"] as? String
            let values = thoughtOpt["options"] as? [[String: Any]] ?? []
            supportedThoughtLevels = values.compactMap { $0["value"] as? String }
        }

        let globalThoughtLevels = supportedThoughtLevels.compactMap { ThinkingLevel(rawValue: $0) }
        let fallbackLevels = globalThoughtLevels.isEmpty ? ThinkingLevel.standardCases : globalThoughtLevels

        for opt in configOptions {
            let optId = (opt["id"] as? String) ?? ""
            let category = (opt["category"] as? String) ?? ""
            guard optId == "model" || category == "model" else { continue }
            currentConfigModelId = opt["currentValue"] as? String
            let values = opt["options"] as? [[String: Any]] ?? []
            configModels = values.compactMap { entry in
                guard let val = entry["value"] as? String, !val.isEmpty else { return nil }
                let name = (entry["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let perModelLevels = Self.inferThinkingLevels(
                    forModelId: val,
                    availableModelIds: available,
                    fallback: fallbackLevels
                )
                return ACPModelOption(
                    id: val,
                    name: (name?.isEmpty == false ? name! : val),
                    supportedThinkingLevels: perModelLevels
                )
            }
        }

        if configModels.isEmpty && !rawAvailable.isEmpty {
            configModels = rawAvailable.compactMap { entry in
                guard let id = entry["modelId"] as? String, !id.isEmpty else { return nil }
                let name = (entry["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                return ACPModelOption(id: id, name: (name?.isEmpty == false ? name! : id), supportedThinkingLevels: fallbackLevels)
            }
            currentConfigModelId = currentModelId
        }

        let meta = result["_meta"] as? [String: Any]
        let agyMeta = meta?["antigravity"] as? [String: Any]
        let tier = agyMeta?["tier"] as? [String: Any]
        let tierName = tier?["name"] as? String
        return ACPSessionInfo(
            sessionId: sessionId,
            tierName: tierName,
            currentModelId: currentModelId,
            availableModelIds: available,
            configModels: configModels,
            currentConfigModelId: currentConfigModelId,
            currentThoughtLevel: currentThoughtLevel,
            supportedThoughtLevels: supportedThoughtLevels
        )
    }

    public static func parseConfigOptionsThoughtLevels(_ json: [String: Any]) -> [ThinkingLevel]? {
        guard let result = json["result"] as? [String: Any],
              let configOptions = result["configOptions"] as? [[String: Any]] else {
            return nil
        }
        guard let thoughtOpt = configOptions.first(where: {
            ($0["id"] as? String) == "thought_level" || ($0["category"] as? String) == "thought_level"
        }) else {
            return []
        }
        let values = thoughtOpt["options"] as? [[String: Any]] ?? []
        return values.compactMap { entry in
            guard let raw = entry["value"] as? String else { return nil }
            return ThinkingLevel(rawValue: raw)
        }
    }

    private static func inferThinkingLevels(
        forModelId modelId: String,
        availableModelIds: [String],
        fallback: [ThinkingLevel]
    ) -> [ThinkingLevel] {
        guard !availableModelIds.isEmpty else { return fallback }
        let prefix = "\(modelId)-"
        let matched = ThinkingLevel.allCases.filter { lvl in
            availableModelIds.contains(prefix + lvl.rawValue)
        }
        if !matched.isEmpty {
            return matched
        }
        // Explicit entry with no level suffix (e.g. orchestrator) means no user-selectable thinking level.
        if availableModelIds.contains(modelId) {
            return []
        }
        return fallback
    }

    public static func parseSessionUpdate(_ json: [String: Any]) -> ACPStreamChunk? {
        guard (json["method"] as? String) == "session/update",
              let params = json["params"] as? [String: Any],
              let sessionId = params["sessionId"] as? String,
              let update = params["update"] as? [String: Any] else {
            return nil
        }
        let kind = (update["sessionUpdate"] as? String) ?? (update["type"] as? String) ?? ""
        if kind == "tool_call" || kind == "tool_call_update" {
            let title = (update["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let status = (update["status"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let msg: String
            if let title, !title.isEmpty {
                msg = (status?.isEmpty == false) ? "工具：\(title)（\(status!)）" : "正在调用工具：\(title)"
            } else if let status, !status.isEmpty {
                msg = "工具状态：\(status)"
            } else {
                msg = "正在调用工具…"
            }
            return ACPStreamChunk(sessionId: sessionId, thoughtDelta: "", textDelta: "", statusMessage: msg)
        }
        let text: String
        if let contentObj = update["content"] as? [String: Any],
           let nested = contentObj["text"] as? String {
            text = nested
        } else if let flat = update["text"] as? String {
            text = flat
        } else {
            return nil
        }
        guard !text.isEmpty else { return nil }
        switch kind {
        case "agent_thought_chunk", "thought_chunk", "thinking":
            return ACPStreamChunk(sessionId: sessionId, thoughtDelta: text, textDelta: "")
        case "agent_message_chunk", "message_chunk", "text":
            return ACPStreamChunk(sessionId: sessionId, thoughtDelta: "", textDelta: text)
        default:
            return nil
        }
    }

    public static func parsePermissionNotice(_ json: [String: Any]) -> String? {
        guard (json["method"] as? String) == "session/request_permission" else { return nil }
        let params = json["params"] as? [String: Any]
        let toolCall = params?["toolCall"] as? [String: Any]
        let rawName = (toolCall?["title"] as? String)
            ?? (params?["tool"] as? String)
            ?? (params?["name"] as? String)
        let name = rawName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty {
            return "已拦截本地工具请求（\(name)），请直接用文字或 Mermaid 输出。"
        }
        return "已拦截本地工具/命令执行请求。"
    }

    public static func parseError(_ json: [String: Any]) -> (code: Int?, message: String)? {
        guard let err = json["error"] as? [String: Any] else { return nil }
        let code = err["code"] as? Int
        let msg = (err["message"] as? String) ?? "未知 ACP 错误"
        return (code, msg)
    }
}

public enum ACPErrorClassifier {
    public enum Kind: Equatable, Sendable {
        case executableNotFound
        case authRequired
        case quotaExceeded
        case sessionNotFound
        case processTerminated
        case protocolError
    }

    public static func classify(code: Int?, message: String) -> Kind {
        let lower = message.lowercased()
        if code == 429 ||
            lower.contains("quota") ||
            lower.contains("resource_exhausted") ||
            lower.contains("rate limit") ||
            lower.contains("rate_limit") ||
            lower.contains("exhausted") ||
            lower.contains("limit reached") ||
            lower.contains("额度") ||
            lower.contains("限流") ||
            lower.contains("too many requests") {
            return .quotaExceeded
        }
        if code == 401 ||
            code == -32000 ||
            lower.contains("not logged in") ||
            lower.contains("unauthenticated") ||
            lower.contains("unauthorized") ||
            lower.contains("auth required") ||
            lower.contains("login required") ||
            lower.contains("please sign in") ||
            lower.contains("please log in") ||
            lower.contains("未登录") {
            return .authRequired
        }
        if lower.contains("session not found") ||
            lower.contains("unknown session") ||
            lower.contains("invalid session") ||
            lower.contains("no such session") {
            return .sessionNotFound
        }
        if lower.contains("no such file") ||
            lower.contains("not found") && lower.contains("executable") {
            return .executableNotFound
        }
        if lower.contains("process terminated") ||
            lower.contains("broken pipe") ||
            lower.contains("eof") {
            return .processTerminated
        }
        return .protocolError
    }
}

public enum ACPRequestBuilder {
    public static func serializeLine(_ object: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: object, options: [])
        data.append(0x0A)
        return data
    }

    public static func initialize(id: Int, clientVersion: String = APP_VERSION) throws -> Data {
        try serializeLine([
            "jsonrpc": "2.0",
            "id": id,
            "method": "initialize",
            "params": [
                "protocolVersion": 1,
                "clientInfo": [
                    "name": "WorkspaceManagerPro",
                    "version": clientVersion
                ],
                "capabilities": [:] as [String: Any]
            ]
        ])
    }

    public static func newSession(id: Int, cwd: String) throws -> Data {
        try serializeLine([
            "jsonrpc": "2.0",
            "id": id,
            "method": "session/new",
            "params": [
                "cwd": cwd,
                "mcpServers": [] as [[String: Any]]
            ]
        ])
    }

    public static func prompt(
        id: Int,
        sessionId: String,
        text: String,
        attachmentPaths: [String] = []
    ) throws -> Data {
        var blocks: [[String: Any]] = []
        var fullText = text
        if !attachmentPaths.isEmpty {
            let listing = attachmentPaths.map { "- \($0)" }.joined(separator: "\n")
            fullText += "\n\n关联本地文件：\n\(listing)"
        }
        blocks.append([
            "type": "text",
            "text": fullText
        ])
        return try serializeLine([
            "jsonrpc": "2.0",
            "id": id,
            "method": "session/prompt",
            "params": [
                "sessionId": sessionId,
                "prompt": blocks
            ]
        ])
    }

    public static func cancel(sessionId: String) throws -> Data {
        try serializeLine([
            "jsonrpc": "2.0",
            "method": "session/cancel",
            "params": [
                "sessionId": sessionId
            ]
        ])
    }

    public static func setConfigOption(
        id: Int,
        sessionId: String,
        configId: String,
        value: String
    ) throws -> Data {
        try serializeLine([
            "jsonrpc": "2.0",
            "id": id,
            "method": "session/set_config_option",
            "params": [
                "sessionId": sessionId,
                "configId": configId,
                "value": value
            ]
        ])
    }

    public static func permissionCancelledResponse(id: Int) throws -> Data {
        try serializeLine([
            "jsonrpc": "2.0",
            "id": id,
            "result": [
                "outcome": [
                    "outcome": "cancelled"
                ]
            ]
        ])
    }

    public static func methodNotFoundResponse(id: Int, method: String) throws -> Data {
        try serializeLine([
            "jsonrpc": "2.0",
            "id": id,
            "error": [
                "code": -32601,
                "message": "Method not supported by WorkspaceManagerPro: \(method)"
            ]
        ])
    }
}

public enum ACPAlertPolicy {
    public struct Decision: Equatable, Sendable {
        public let canRetryWithAPIKey: Bool
        public let primaryButtonTitle: String
        public let secondaryButtonTitle: String

        public init(canRetryWithAPIKey: Bool, primaryButtonTitle: String, secondaryButtonTitle: String) {
            self.canRetryWithAPIKey = canRetryWithAPIKey
            self.primaryButtonTitle = primaryButtonTitle
            self.secondaryButtonTitle = secondaryButtonTitle
        }
    }

    public static func resolve(kind: ACPErrorClassifier.Kind, hasAPIKey: Bool) -> Decision? {
        switch kind {
        case .quotaExceeded:
            if hasAPIKey {
                return Decision(
                    canRetryWithAPIKey: true,
                    primaryButtonTitle: "改用 API Key 重试",
                    secondaryButtonTitle: "知道了"
                )
            }
            return Decision(
                canRetryWithAPIKey: false,
                primaryButtonTitle: "前往设置",
                secondaryButtonTitle: "知道了"
            )
        case .executableNotFound:
            return Decision(
                canRetryWithAPIKey: false,
                primaryButtonTitle: "前往设置",
                secondaryButtonTitle: "取消"
            )
        case .authRequired:
            return Decision(
                canRetryWithAPIKey: false,
                primaryButtonTitle: "打开终端登录",
                secondaryButtonTitle: "取消"
            )
        case .sessionNotFound, .processTerminated, .protocolError:
            return nil
        }
    }
}

public enum ACPTimeoutPolicy {
    public static let cancelGraceSeconds: TimeInterval = 1.5

    public static func stallTimeoutSeconds(configured: Int) -> TimeInterval {
        TimeInterval(max(30, min(600, configured)))
    }

    public static func formatTimeoutMessage(seconds: Int, stderrTail: [String]) -> String {
        let clamped = max(30, min(600, seconds))
        let base = "ACP 超过 \(clamped) 秒未收到新响应，已自动停止本次请求。可尝试重试或切换其他模型。"
        let tail = stderrTail.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.suffix(3)
        guard !tail.isEmpty else { return base }
        return "\(base)\n诊断日志：\(tail.joined(separator: " | "))"
    }
}

public enum ACPContextFormatter {
    public static let capabilityHint = "环境说明：当前为纯对话阅读端，不支持执行本地 Python/Shell 脚本或写入图片文件；如需图表，请直接输出标准 mermaid Markdown 代码块。"

    public static func withCapabilityHint(_ text: String) -> String {
        if text.contains(capabilityHint) {
            return text
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return capabilityHint }
        return "\(capabilityHint)\n\n\(text)"
    }

    /// Formats outbound messages into a single prompt string when bootstrapping a fresh ACP session
    /// (for example after switching from API Key/Grok or recovering from a terminated process).
    public static func bootstrapPrompt(from history: [AIMessage]) -> (text: String, attachmentPaths: [String]) {
        guard let last = history.last else { return ("", []) }
        let prior = history.dropLast().filter { !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let attachmentPaths = last.attachments.map(\.path).filter { !$0.isEmpty }
        guard !prior.isEmpty else {
            return (last.content, attachmentPaths)
        }
        var lines: [String] = ["以下是此前的对话上下文，请在此基础上继续回答最后一条用户问题：", ""]
        for msg in prior {
            let roleLabel = msg.role == .user ? "用户" : "助手"
            lines.append("[\(roleLabel)]")
            lines.append(msg.content)
            lines.append("")
        }
        lines.append("[当前用户问题]")
        lines.append(last.content)
        return (lines.joined(separator: "\n"), attachmentPaths)
    }
}
