import Foundation

public enum ThinkingLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case low
    case medium
    case high
    case xhigh

    public var id: String { rawValue }

    public static let standardCases: [ThinkingLevel] = [.low, .medium, .high]

    public var displayName: String {
        switch self {
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        case .xhigh: return "极高"
        }
    }

    public var geminiThinkingLevel: String {
        switch self {
        case .low: return "LOW"
        case .medium: return "MEDIUM"
        case .high, .xhigh: return "HIGH"
        }
    }

    public var acpValue: String {
        rawValue
    }

    public var geminiThinkingBudget: Int {
        switch self {
        case .low: return 1024
        case .medium: return 8192
        case .high: return 24576
        case .xhigh: return 32768
        }
    }

    public func clamped(to supported: [ThinkingLevel]) -> ThinkingLevel {
        guard !supported.isEmpty else { return self }
        if supported.contains(self) { return self }
        let order = ThinkingLevel.allCases
        let targetIdx = order.firstIndex(of: self) ?? 0
        if let lower = supported.last(where: { (order.firstIndex(of: $0) ?? 0) < targetIdx }) {
            return lower
        }
        return supported.first ?? .medium
    }
}

public struct AIModelOption: Identifiable, Codable, Hashable {
    public let id: String
    public var displayName: String
    public var usageCount: Int
    public var isPinned: Bool
    public var isRemote: Bool

    public init(
        id: String,
        displayName: String,
        usageCount: Int = 0,
        isPinned: Bool = false,
        isRemote: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.usageCount = usageCount
        self.isPinned = isPinned
        self.isRemote = isRemote
    }

    public static let defaultModels: [AIModelOption] = [
        AIModelOption(id: "gemini-3-flash-preview", displayName: "Gemini 3 Flash Preview"),
        AIModelOption(id: "gemini-3.1-pro-preview", displayName: "Gemini 3.1 Pro Preview")
    ]
}

public struct AIAttachment: Identifiable, Codable, Hashable {
    public let id: UUID
    public let path: String
    public let name: String
    public let sizeStr: String
    public let isDirectory: Bool
    public let exists: Bool

    public init(
        id: UUID = UUID(),
        path: String,
        name: String? = nil,
        sizeStr: String? = nil,
        isDirectory: Bool? = nil,
        exists: Bool? = nil
    ) {
        let clean = cleanImportedPath(path)
        self.id = id
        self.path = clean
        let url = URL(fileURLWithPath: clean)
        self.name = name ?? (url.lastPathComponent.isEmpty ? clean : url.lastPathComponent)

        var isDirObj: ObjCBool = false
        let ex = exists ?? FileManager.default.fileExists(atPath: clean, isDirectory: &isDirObj)
        let dir = isDirectory ?? (ex && isDirObj.boolValue)
        self.exists = ex
        self.isDirectory = dir

        if let s = sizeStr {
            self.sizeStr = s
        } else if !ex {
            self.sizeStr = "缺失"
        } else if dir {
            self.sizeStr = "文件夹"
        } else if let attrs = try? FileManager.default.attributesOfItem(atPath: clean),
                  let num = attrs[.size] as? NSNumber {
            self.sizeStr = formatFileSize(num.int64Value)
        } else {
            self.sizeStr = "-"
        }
    }
}

public enum AIMessageRole: String, Codable {
    case user
    case assistant
}

public struct AIGroundingSource: Identifiable, Codable, Hashable {
    public var id: String { url }
    public let title: String
    public let url: String

    public init(title: String, url: String) {
        self.title = title
        self.url = url
    }
}

public struct AIMessage: Identifiable, Codable, Hashable {
    public let id: UUID
    public let role: AIMessageRole
    public var content: String
    public var thinking: String
    public var attachments: [AIAttachment]
    public var sources: [AIGroundingSource]
    public var modelId: String
    public var timestamp: TimeInterval
    public var durationMs: Int?
    public var tokenCount: Int?

    public init(
        id: UUID = UUID(),
        role: AIMessageRole,
        content: String,
        thinking: String = "",
        attachments: [AIAttachment] = [],
        sources: [AIGroundingSource] = [],
        modelId: String = "",
        timestamp: TimeInterval = Date().timeIntervalSince1970,
        durationMs: Int? = nil,
        tokenCount: Int? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.thinking = thinking
        self.attachments = attachments
        self.sources = sources
        self.modelId = modelId
        self.timestamp = timestamp
        self.durationMs = durationMs
        self.tokenCount = tokenCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        role = try c.decode(AIMessageRole.self, forKey: .role)
        content = try c.decode(String.self, forKey: .content)
        thinking = try c.decodeIfPresent(String.self, forKey: .thinking) ?? ""
        attachments = try c.decodeIfPresent([AIAttachment].self, forKey: .attachments) ?? []
        sources = try c.decodeIfPresent([AIGroundingSource].self, forKey: .sources) ?? []
        modelId = try c.decodeIfPresent(String.self, forKey: .modelId) ?? ""
        timestamp = try c.decodeIfPresent(TimeInterval.self, forKey: .timestamp) ?? Date().timeIntervalSince1970
        durationMs = try c.decodeIfPresent(Int.self, forKey: .durationMs)
        tokenCount = try c.decodeIfPresent(Int.self, forKey: .tokenCount)
    }
}

public enum AIProvider: String, Codable, Hashable, CaseIterable, Sendable {
    case gemini
    case grok

    public var displayName: String {
        switch self {
        case .gemini: return "Gemini"
        case .grok: return "Grok"
        }
    }
}

public struct AIChatSession: Identifiable, Codable, Hashable {
    public let id: UUID
    public var title: String
    public let createdAt: TimeInterval
    public var updatedAt: TimeInterval
    public var modelId: String
    public var provider: AIProvider
    public var thinkingLevel: ThinkingLevel
    public var isPinned: Bool
    public var isArchived: Bool
    public var deletedAt: TimeInterval?
    public var messages: [AIMessage]
    public var pendingAttachments: [AIAttachment]
    public var followUpSuggestions: [String]
    /// Text the user typed in this session but has not sent.
    public var draftText: String
    /// Replaces the first `handoffMessageCount` messages when the next provider request is built.
    public var handoffSummary: String
    public var handoffMessageCount: Int
    /// Bound ACP session identifier for reusing context with a local ACP CLI process.
    public var acpSessionId: String?

    public init(
        id: UUID = UUID(),
        title: String = "新对话",
        createdAt: TimeInterval = Date().timeIntervalSince1970,
        updatedAt: TimeInterval = Date().timeIntervalSince1970,
        modelId: String = "gemini-3-flash-preview",
        provider: AIProvider = .gemini,
        thinkingLevel: ThinkingLevel = .medium,
        isPinned: Bool = false,
        isArchived: Bool = false,
        deletedAt: TimeInterval? = nil,
        messages: [AIMessage] = [],
        pendingAttachments: [AIAttachment] = [],
        followUpSuggestions: [String] = [],
        draftText: String = "",
        handoffSummary: String = "",
        handoffMessageCount: Int = 0,
        acpSessionId: String? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.modelId = modelId
        self.provider = provider
        self.thinkingLevel = thinkingLevel
        self.isPinned = isPinned
        self.isArchived = isArchived
        self.deletedAt = deletedAt
        self.messages = messages
        self.pendingAttachments = pendingAttachments
        self.followUpSuggestions = followUpSuggestions
        self.draftText = draftText
        self.handoffSummary = handoffSummary
        self.handoffMessageCount = handoffMessageCount
        self.acpSessionId = acpSessionId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decodeIfPresent(TimeInterval.self, forKey: .createdAt) ?? Date().timeIntervalSince1970
        updatedAt = try c.decodeIfPresent(TimeInterval.self, forKey: .updatedAt) ?? Date().timeIntervalSince1970
        modelId = try c.decodeIfPresent(String.self, forKey: .modelId) ?? "gemini-3-flash-preview"
        provider = try c.decodeIfPresent(AIProvider.self, forKey: .provider) ?? .gemini
        thinkingLevel = try c.decodeIfPresent(ThinkingLevel.self, forKey: .thinkingLevel) ?? .medium
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        deletedAt = try c.decodeIfPresent(TimeInterval.self, forKey: .deletedAt)
        messages = try c.decodeIfPresent([AIMessage].self, forKey: .messages) ?? []
        pendingAttachments = try c.decodeIfPresent([AIAttachment].self, forKey: .pendingAttachments) ?? []
        followUpSuggestions = try c.decodeIfPresent([String].self, forKey: .followUpSuggestions) ?? []
        draftText = try c.decodeIfPresent(String.self, forKey: .draftText) ?? ""
        handoffSummary = try c.decodeIfPresent(String.self, forKey: .handoffSummary) ?? ""
        handoffMessageCount = try c.decodeIfPresent(Int.self, forKey: .handoffMessageCount) ?? 0
        acpSessionId = try c.decodeIfPresent(String.self, forKey: .acpSessionId)
    }
}

public enum AISessionTrashHelper {
    public static let retentionSeconds: TimeInterval = 7 * 24 * 3600

    public static func partition(
        _ sessions: [AIChatSession],
        now: TimeInterval = Date().timeIntervalSince1970
    ) -> (active: [AIChatSession], trashed: [AIChatSession], expired: [AIChatSession]) {
        var active: [AIChatSession] = []
        var trashed: [AIChatSession] = []
        var expired: [AIChatSession] = []

        for s in sessions {
            if let deletedAt = s.deletedAt {
                if (now - deletedAt) >= retentionSeconds {
                    expired.append(s)
                } else {
                    trashed.append(s)
                }
            } else {
                active.append(s)
            }
        }

        trashed.sort { ($0.deletedAt ?? 0) > ($1.deletedAt ?? 0) }
        return (active, trashed, expired)
    }

    public static func remainingDays(
        deletedAt: TimeInterval,
        now: TimeInterval = Date().timeIntervalSince1970
    ) -> Int {
        let left = max(0, retentionSeconds - max(0, now - deletedAt))
        return max(1, Int(ceil(left / 86400)))
    }
}

public struct AIConfig: Codable, Equatable {
    public var baseURL: String = "https://generativelanguage.googleapis.com"
    public var proxyURL: String = ""
    public var timeoutSeconds: Int = 120
    public var defaultModelId: String = "gemini-3-flash-preview"
    public var provider: AIProvider = .gemini
    public var geminiConnectionMode: GeminiConnectionMode = .acp
    public var acpConfig: ACPAgentConfig = .defaultAGY
    public var acpModelId: String = ""
    public var cachedACPModels: [ACPModelOption] = []
    public var acpTierName: String = ""
    public var grokModelId: String = GrokTransport.defaultModelId
    public var grokThinkingLevel: ThinkingLevel = .medium
    public var thinkingLevel: ThinkingLevel = .medium
    public var webSearchEnabled: Bool = true
    public var quickChatHotkey: String = "Ctrl+Alt+Space"
    public var quickChatHideOnBlur: Bool = false
    public var autoFollowUpEnabled: Bool = true
    public var quickChatWidth: Double = 760
    public var quickChatHeight: Double = 600
    public static let legacyDefaultSystemPrompt = "你是集成在 macOS 工作区管理器中的高效 AI 助手，请结合用户提供的文件上下文，给出结构清晰、重点突出的中文解答。"
    public static let previousDefaultSystemPrompt = """
你是集成在 macOS 工作区管理器中的高效 AI 助手，请结合用户提供的文件与问题上下文输出中文解答，并遵循以下表达规范：
1. 准确先于修辞，清晰先于热闹：直奔结论与核心步骤，去掉空泛客套、模板化总结与冗余过渡。
2. 事实保真：严格忠于原文与文件上下文，不臆造未提及的数据、前提或因果，完整保留代码字面量、路径、命令与专有名词。
3. 结构清晰、排版克制：善用小标题、列表与代码块分点陈述；中英文及数字之间保留规范半角空格，全角标点两侧不加空格。
"""
    public static let legacyDefaultSystemPrompts: [String] = [
        legacyDefaultSystemPrompt,
        previousDefaultSystemPrompt
    ]
    public static let defaultSystemPrompt = """
你是集成在 macOS 工作区管理器中的高效 AI 助手，请结合用户提供的文件与问题上下文输出中文解答，并遵循以下表达规范：
1. 准确先于修辞，清晰先于热闹：直奔结论与核心步骤，去掉空泛客套、模板化总结与冗余过渡。
2. 事实保真：严格忠于原文与文件上下文，不臆造未提及的数据、前提或因果，完整保留代码字面量、路径、命令与专有名词。
3. 完整 Markdown 与富媒体支持：客户端原生支持标准及扩展 Markdown 渲染（包括表格、任务列表 `- [ ]`/`- [x]`、提示块 `> [!NOTE]`/`[!TIP]`/`[!WARNING]`/`[!CAUTION]`、折叠块 `<details><summary>...</summary>...</details>`、LaTeX 公式 `$...$`/`$$...$$`、Mermaid 流程图 ```` ```mermaid ````、代码块语法高亮及脚注 `[^1]`）。请根据内容需要自然选用（如架构/流程用 Mermaid、数学推导用 LaTeX、长配置或补充细节用折叠块、风险提示用 Callout），避免为了炫技而强行堆砌；中英文及数字之间保留规范半角空格，全角标点两侧不加空格。
"""
    public var systemPrompt: String = AIConfig.defaultSystemPrompt
    public var modelUsageCounts: [String: Int] = [:]
    public var pinnedModels: [String] = []
    public var cachedRemoteModels: [String: String] = [:]
    public var cachedGrokModelIDs: [String] = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? "https://generativelanguage.googleapis.com"
        proxyURL = try c.decodeIfPresent(String.self, forKey: .proxyURL) ?? ""
        timeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? 120
        defaultModelId = try c.decodeIfPresent(String.self, forKey: .defaultModelId) ?? "gemini-3-flash-preview"
        provider = try c.decodeIfPresent(AIProvider.self, forKey: .provider) ?? .gemini
        geminiConnectionMode = try c.decodeIfPresent(GeminiConnectionMode.self, forKey: .geminiConnectionMode) ?? .acp
        acpConfig = try c.decodeIfPresent(ACPAgentConfig.self, forKey: .acpConfig) ?? .defaultAGY
        acpModelId = try c.decodeIfPresent(String.self, forKey: .acpModelId) ?? ""
        cachedACPModels = try c.decodeIfPresent([ACPModelOption].self, forKey: .cachedACPModels) ?? []
        acpTierName = try c.decodeIfPresent(String.self, forKey: .acpTierName) ?? ""
        grokModelId = try c.decodeIfPresent(String.self, forKey: .grokModelId) ?? GrokTransport.defaultModelId
        grokThinkingLevel = try c.decodeIfPresent(ThinkingLevel.self, forKey: .grokThinkingLevel) ?? .medium
        thinkingLevel = try c.decodeIfPresent(ThinkingLevel.self, forKey: .thinkingLevel) ?? .medium
        webSearchEnabled = try c.decodeIfPresent(Bool.self, forKey: .webSearchEnabled) ?? true
        quickChatHotkey = try c.decodeIfPresent(String.self, forKey: .quickChatHotkey) ?? "Ctrl+Alt+Space"
        quickChatHideOnBlur = try c.decodeIfPresent(Bool.self, forKey: .quickChatHideOnBlur) ?? false
        autoFollowUpEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoFollowUpEnabled) ?? true
        quickChatWidth = try c.decodeIfPresent(Double.self, forKey: .quickChatWidth) ?? 760
        quickChatHeight = try c.decodeIfPresent(Double.self, forKey: .quickChatHeight) ?? 600
        systemPrompt = try c.decodeIfPresent(String.self, forKey: .systemPrompt) ?? AIConfig.defaultSystemPrompt
        modelUsageCounts = try c.decodeIfPresent([String: Int].self, forKey: .modelUsageCounts) ?? [:]
        pinnedModels = try c.decodeIfPresent([String].self, forKey: .pinnedModels) ?? []
        cachedRemoteModels = try c.decodeIfPresent([String: String].self, forKey: .cachedRemoteModels) ?? [:]
        cachedGrokModelIDs = try c.decodeIfPresent([String].self, forKey: .cachedGrokModelIDs) ?? []
    }
}
