import AppKit
import Combine
import Foundation
import WorkspaceManagerCore

final class AIController: ObservableObject, @unchecked Sendable {
    let store: AISessionStore

    @Published var config: AIConfig
    @Published var apiKey: String
    @Published var grokAPIKey: String
    @Published var sessions: [AIChatSession] = []
    @Published var deletedSessions: [AIChatSession] = []
    private var deletedSessionUndoStack: [UUID] = []
    @Published var activeSessionId: UUID?
    @Published var availableModels: [AIModelOption] = []
    @Published var acpModels: [ACPModelOption] = []
    @Published var grokModelIDs: [String] = []
    @Published var grokSignedIn: Bool = false
    @Published var grokAccountLabel: String = ""
    @Published var grokLoginHint: String = ""
    @Published var grokLoginBusy: Bool = false

    @Published var composerText: String = ""
    @Published var isStreaming: Bool = false
    @Published var acpLiveStatus: String = ""
    @Published var errorMessage: String? = nil
    @Published var handoffStatus: String = ""
    @Published var handoffNotice: String = ""
    private var handoffNoticeToken: UUID?
    @Published var followUpSuggestions: [String] = []
    @Published var isGeneratingFollowUps: Bool = false
    @Published var renamingSessionId: UUID? = nil
    @Published var renamingSessionTitle: String = ""
    @Published var showArchivedSessions: Bool = false
    @Published var highlightedSessionId: UUID?
    private var arrowCommit: DispatchWorkItem?
    private var lastArrowNudge: TimeInterval = 0

    // Quick Chat Floating Panel state
    @Published var quickPrompt: String = ""
    @Published var quickMessages: [AIMessage] = []
    @Published var quickAttachments: [AIAttachment] = []
    @Published var quickStreaming: Bool = false
    @Published var quickError: String? = nil
    @Published var quickFollowUpSuggestions: [String] = []
    @Published var isGeneratingQuickFollowUps: Bool = false

    struct ACPNoticePrompt: Identifiable {
        enum Kind {
            case quotaExceeded
            case executableNotFound
            case authRequired
        }
        let id = UUID()
        let kind: Kind
        let title: String
        let message: String
        let canRetryWithAPIKey: Bool
        let retryWithAPIKey: (() -> Void)?
    }

    @Published var activeACPNotice: ACPNoticePrompt? = nil
    var onOpenAISettingsRequested: (() -> Void)? = nil
    var paletteProvider: (() -> ThemePalette)? = nil
    private var quickACPSessionId: String? = nil

    private var grokOAuthSession: GrokOAuthSession?
    private var appSecrets = AppSecrets()
    private let secretBundle: KeychainGeminiSecretStore
    private var grokLoginTask: Task<Void, Never>?
    private var sessionStreams: [UUID: SessionStream] = [:]
    private var nextStreamGeneration = 0
    private var quickGeneration = 0

    private struct SessionStream {
        var generation: Int
        var task: Task<Void, Never>?
    }

    private func sessionIsStreaming(_ id: UUID?) -> Bool {
        guard let id else { return false }
        return sessionStreams[id] != nil
    }

    private func refreshStreamingFlag() {
        let streaming = sessionIsStreaming(activeSessionId)
        if isStreaming != streaming {
            isStreaming = streaming
        }
    }

    private func endStream(sessionId: UUID, generation: Int) {
        guard sessionStreams[sessionId]?.generation == generation else { return }
        sessionStreams[sessionId] = nil
        refreshStreamingFlag()
    }

    private func cancelStream(sessionId: UUID) {
        guard var live = sessionStreams[sessionId] else { return }
        live.generation += 1
        sessionStreams[sessionId] = live
        live.task?.cancel()
        sessionStreams[sessionId] = nil
        refreshStreamingFlag()
        if config.geminiConnectionMode == .acp {
            let key = "main:\(sessionId.uuidString)"
            Task { await GeminiACPClient.shared.cancel(sessionKey: key) }
        }
    }
    private var quickTask: Task<Void, Never>?
    private var followUpTask: Task<Void, Never>?
    private var quickFollowUpTask: Task<Void, Never>?

    init(sessionDir: URL) {
        self.store = AISessionStore(sessionDir: sessionDir)
        var cfg = store.loadConfig()
        var cfgChanged = false
        if cfg.quickChatHotkey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "alt+space" {
            cfg.quickChatHotkey = "Ctrl+Alt+Space"
            cfgChanged = true
        }
        if AIConfig.legacyDefaultSystemPrompts.contains(cfg.systemPrompt) {
            cfg.systemPrompt = AIConfig.defaultSystemPrompt
            cfgChanged = true
        }
        if cfgChanged {
            store.saveConfig(cfg)
        }
        self.config = cfg
        self.secretBundle = KeychainGeminiSecretStore(account: KeychainGeminiSecretStore.bundleAccount)
        let secretDir = KeychainHelper.defaultStorageDirectory()
        let loaded = SecretStore.loadLaunchSecrets(
            bundle: secretBundle,
            gemini: KeychainGeminiSecretStore(),
            grokKey: KeychainGeminiSecretStore(account: KeychainGeminiSecretStore.grokAccount),
            oauth: KeychainGeminiSecretStore(account: KeychainGeminiSecretStore.grokOAuthAccount)
        )
        self.appSecrets = loaded
        self.apiKey = loaded.geminiAPIKey
        self.grokAPIKey = loaded.grokAPIKey
        self.grokOAuthSession = loaded.grokOAuth
        self.grokSignedIn = loaded.grokOAuth != nil
        self.grokAccountLabel = loaded.grokOAuth?.accountLabel ?? ""
        _ = SecretStore.retireGeminiKeyFiles(storageDir: secretDir, keychain: secretBundle, alreadyRead: loaded.geminiAPIKey)
        refreshGrokModelChoices()
        let partitioned = AISessionTrashHelper.partition(store.loadSessions())
        self.sessions = partitioned.active
        self.deletedSessions = partitioned.trashed
        for expired in partitioned.expired {
            store.deleteSession(id: expired.id)
        }
        if let first = sessions.first(where: { !$0.isArchived }) ?? sessions.first {
            self.activeSessionId = first.id
            self.followUpSuggestions = first.followUpSuggestions
        } else {
            let initial = AIChatSession(
                title: "新对话",
                modelId: config.provider == .grok ? config.grokModelId : config.defaultModelId,
                thinkingLevel: config.provider == .grok ? config.grokThinkingLevel : config.thinkingLevel
            )
            self.sessions = [initial]
            self.activeSessionId = initial.id
            store.saveSession(initial)
        }
        rebuildModelList()
        if self.config.geminiConnectionMode == .acp && self.geminiACPReady {
            Task { [weak self] in
                guard let self = self else { return }
                _ = try? await self.refreshACPModels()
            }
        }
        if !self.apiKey.isEmpty && self.config.cachedRemoteModels.isEmpty {
            Task { [weak self] in
                guard let self = self else { return }
                _ = try? await self.refreshRemoteModels()
            }
        }
        if (self.grokSignedIn || !self.grokAPIKey.isEmpty) && self.config.cachedGrokModelIDs.isEmpty {
            Task { [weak self] in
                guard let self = self else { return }
                _ = try? await self.refreshGrokModels()
            }
        }
    }

    var activeSession: AIChatSession? {
        guard let id = activeSessionId else { return nil }
        return sessions.first { $0.id == id }
    }

    var activeSessionIndex: Int? {
        guard let id = activeSessionId else { return nil }
        return sessions.firstIndex { $0.id == id }
    }

    func rebuildModelList() {
        var map: [String: AIModelOption] = [:]
        for m in AIModelOption.defaultModels {
            map[m.id] = m
        }
        for (id, display) in config.cachedRemoteModels {
            let lower = id.lowercased()
            if lower.contains("gemini-1.") || lower.contains("gemini-2.") { continue }
            if let existing = map[id] {
                var updated = existing
                updated.displayName = display
                updated.isRemote = true
                map[id] = updated
            } else {
                map[id] = AIModelOption(id: id, displayName: display, isRemote: true)
            }
        }
        let pinnedSet = Set(config.pinnedModels)
        var list = Array(map.values).map { m -> AIModelOption in
            var copy = m
            copy.usageCount = config.modelUsageCounts[m.id] ?? 0
            copy.isPinned = pinnedSet.contains(m.id)
            return copy
        }
        list.sort { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            if a.usageCount != b.usageCount { return a.usageCount > b.usageCount }
            let scoreA = Self.modelRecencyScore(a.id)
            let scoreB = Self.modelRecencyScore(b.id)
            if scoreA != scoreB { return scoreA > scoreB }
            return a.displayName.localizedStandardCompare(b.displayName) == .orderedDescending
        }
        availableModels = list
        acpModels = config.cachedACPModels
        if !availableModels.contains(where: { $0.id == config.defaultModelId }),
           let first = availableModels.first {
            config.defaultModelId = first.id
        }
        if !acpModels.isEmpty && !acpModels.contains(where: { $0.id == config.acpModelId }),
           let first = acpModels.first {
            config.acpModelId = first.id
        }
    }

    func applyFetchedACPModels(_ info: ACPSessionInfo) {
        if !info.configModels.isEmpty {
            config.cachedACPModels = info.configModels
        }
        if let tier = info.tierName, !tier.isEmpty {
            config.acpTierName = tier
        }
        if let cur = info.currentConfigModelId, !cur.isEmpty,
           config.acpModelId.isEmpty || !config.cachedACPModels.contains(where: { $0.id == config.acpModelId }) {
            config.acpModelId = cur
        }
        store.saveConfig(config)
        rebuildModelList()
    }

    func refreshACPModels() async throws -> ACPSessionInfo {
        let info = try await GeminiACPClient.shared.fetchModels(
            config: config.acpConfig,
            proxyURL: config.proxyURL,
            cwd: NSHomeDirectory()
        )
        await MainActor.run {
            self.applyFetchedACPModels(info)
        }
        return info
    }

    func activeGeminiModelId(for session: AIChatSession?) -> String {
        if config.geminiConnectionMode == .acp {
            if let sidModel = session?.modelId,
               !sidModel.isEmpty,
               (acpModels.isEmpty || acpModels.contains(where: { $0.id == sidModel })) {
                return sidModel
            }
            if !config.acpModelId.isEmpty { return config.acpModelId }
            return acpModels.first?.id ?? config.defaultModelId
        }
        if let sidModel = session?.modelId, !sidModel.isEmpty { return sidModel }
        return config.defaultModelId
    }

    func refreshGrokModelChoices() {
        var ids = config.cachedGrokModelIDs
        if !ids.contains(config.grokModelId) {
            ids.insert(config.grokModelId, at: 0)
        }
        grokModelIDs = ids
    }

    func applyFetchedGrokModels(_ ids: [String]) {
        let clean = ids.filter { !$0.isEmpty }
        guard !clean.isEmpty else { return }
        config.cachedGrokModelIDs = clean
        if !clean.contains(config.grokModelId) {
            config.grokModelId = clean[0]
        }
        refreshGrokModelChoices()
        store.saveConfig(config)
    }

    private static func modelRecencyScore(_ id: String) -> Int {
        let lower = id.lowercased()
        var score = 0
        if lower.contains("gemini-4") { score += 4000 }
        else if lower.contains("gemini-3.1") { score += 3100 }
        else if lower.contains("gemini-3") { score += 3000 }
        else if lower.contains("gemini-2.5") { score += 2500 }
        else if lower.contains("gemini-2.0") { score += 2000 }
        else if lower.contains("gemini-1.5") { score += 1500 }
        else if lower.contains("latest") { score += 2400 }

        if lower.contains("pro") { score += 30 }
        else if lower.contains("flash") && !lower.contains("lite") { score += 20 }
        else if lower.contains("lite") { score += 10 }

        if lower.contains("tts") || lower.contains("image") || lower.contains("audio") || lower.contains("robotics") || lower.contains("computer-use") {
            score -= 500
        }
        return score
    }

    func updateCredentialsAndConfig(
        apiKey newKey: String,
        baseURL: String,
        proxyURL: String,
        timeoutSeconds: Int,
        defaultModel: String,
        thinking: ThinkingLevel,
        quickHotkey: String,
        quickHideOnBlur: Bool,
        autoFollowUpEnabled: Bool,
        systemPrompt: String,
        provider: AIProvider,
        grokModelId: String,
        grokThinkingLevel: ThinkingLevel,
        grokAPIKey: String,
        geminiConnectionMode: GeminiConnectionMode = .acp,
        acpConfig: ACPAgentConfig = .defaultAGY
    ) {
        let trimmedKey = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedProxy = proxyURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedGrokKey = grokAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let networkChanged = (trimmedKey != self.apiKey) || (trimmedBase != config.baseURL) || (trimmedProxy != config.proxyURL)
        var secretsChanged = false
        if trimmedKey != self.apiKey {
            appSecrets.geminiAPIKey = trimmedKey
            self.apiKey = trimmedKey
            secretsChanged = true
        }
        if trimmedGrokKey != self.grokAPIKey {
            appSecrets.grokAPIKey = trimmedGrokKey
            self.grokAPIKey = trimmedGrokKey
            secretsChanged = true
        }
        if secretsChanged {
            _ = SecretStore.saveAppSecrets(appSecrets, keychain: secretBundle)
        }
        config.provider = provider
        config.geminiConnectionMode = geminiConnectionMode
        config.acpConfig = acpConfig
        let trimmedGrokModel = grokModelId.trimmingCharacters(in: .whitespacesAndNewlines)
        config.grokModelId = trimmedGrokModel.isEmpty ? GrokTransport.defaultModelId : trimmedGrokModel
        config.grokThinkingLevel = grokThinkingLevel
        config.baseURL = trimmedBase
        config.proxyURL = trimmedProxy
        config.timeoutSeconds = max(30, min(600, timeoutSeconds))
        config.defaultModelId = defaultModel
        config.thinkingLevel = thinking
        config.quickChatHotkey = quickHotkey.trimmingCharacters(in: .whitespacesAndNewlines)
        config.quickChatHideOnBlur = quickHideOnBlur
        config.autoFollowUpEnabled = autoFollowUpEnabled
        if !autoFollowUpEnabled {
            clearMainFollowUps()
            clearQuickFollowUps()
        }
        config.systemPrompt = systemPrompt
        store.saveConfig(config)
        rebuildModelList()
        if !trimmedKey.isEmpty && (networkChanged || config.cachedRemoteModels.isEmpty) {
            Task { [weak self] in
                guard let self = self else { return }
                _ = try? await self.refreshRemoteModels()
            }
        }
    }

    func togglePinModel(_ modelId: String) {
        if let idx = config.pinnedModels.firstIndex(of: modelId) {
            config.pinnedModels.remove(at: idx)
        } else {
            config.pinnedModels.append(modelId)
        }
        store.saveConfig(config)
        rebuildModelList()
    }

    func selectModel(_ modelId: String) {
        selectChatModel(provider: config.provider, modelId: modelId)
    }

    func supportedThinkingLevels(for provider: AIProvider, modelId: String) -> [ThinkingLevel] {
        if provider == .gemini && config.geminiConnectionMode == .acp {
            if let model = acpModels.first(where: { $0.id == modelId }) {
                return model.supportedThinkingLevels
            }
            if let cur = acpModels.first(where: { $0.id == config.acpModelId }) {
                return cur.supportedThinkingLevels
            }
        }
        return ThinkingLevel.standardCases
    }

    func selectChatModel(provider: AIProvider, modelId: String) {
        config.provider = provider
        let allowed = supportedThinkingLevels(for: provider, modelId: modelId)
        if provider == .grok {
            config.grokModelId = modelId
            config.grokThinkingLevel = config.grokThinkingLevel.clamped(to: allowed)
        } else if config.geminiConnectionMode == .acp {
            config.acpModelId = modelId
            config.thinkingLevel = config.thinkingLevel.clamped(to: allowed)
        } else {
            config.defaultModelId = modelId
            config.thinkingLevel = config.thinkingLevel.clamped(to: allowed)
        }
        store.saveConfig(config)
        if let idx = activeSessionIndex {
            sessions[idx].provider = provider
            sessions[idx].modelId = modelId
            let baseThinking = provider == .grok ? config.grokThinkingLevel : config.thinkingLevel
            sessions[idx].thinkingLevel = baseThinking.clamped(to: allowed)
            store.saveSession(sessions[idx])
        }
    }

    func handoffCurrentSession(to provider: AIProvider, modelId: String) {
        guard handoffStatus.isEmpty, let idx = activeSessionIndex, !sessionIsStreaming(sessions[idx].id) else { return }
        let source = sessions[idx]
        let prior = ConversationHandoff.outboundMessages(
            messages: source.messages,
            summary: source.handoffSummary,
            coveredCount: source.handoffMessageCount
        )
        let transcript = ConversationHandoff.plainTranscript(prior)
        guard !transcript.isEmpty else {
            selectChatModel(provider: provider, modelId: modelId)
            return
        }
        let sourceProvider = source.provider
        let sourceModel = source.modelId
        let sourceThinking = source.thinkingLevel
        let targetName = provider.displayName
        let sourceName = sourceProvider.displayName
        handoffStatus = "正在用 \(sourceName) 生成摘要，准备交给 \(targetName)…"
        let prompt = """
        请把下面的对话压缩成一份供另一个模型继续讨论的摘要。保留结论、决定、关键事实、文件要点和尚未完成的问题。用中文，不超过 800 字。只输出摘要。

        \(transcript.prefix(24_000))
        """
        Task { [weak self] in
            guard let self else { return }
            var summary = ""
            do {
                try await self.openProviderStream(
                    provider: sourceProvider,
                    modelId: sourceModel,
                    thinking: sourceThinking,
                    history: [AIMessage(role: .user, content: prompt)]
                ) { _, textDelta, _, _ in
                    summary += textDelta
                }
                let clean = summary.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { throw GrokClientError.invalidResponse }
                await MainActor.run {
                    guard let sIdx = self.activeSessionIndex, self.sessions[sIdx].id == source.id else {
                        self.handoffStatus = ""
                        return
                    }
                    self.sessions[sIdx].handoffSummary = clean
                    self.sessions[sIdx].handoffMessageCount = self.sessions[sIdx].messages.count
                    self.handoffStatus = ""
                    self.selectChatModel(provider: provider, modelId: modelId)
                    let notice = "已交给 \(targetName)。之后只发送摘要和这之后的新发言。"
                    let token = UUID()
                    self.handoffNotice = notice
                    self.handoffNoticeToken = token
                    Task { [weak self] in
                        try? await Task.sleep(nanoseconds: 3_500_000_000)
                        await MainActor.run {
                            guard let self, self.handoffNoticeToken == token else { return }
                            self.handoffNotice = ""
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    self.handoffStatus = ""
                    self.errorMessage = "摘要失败，未切换模型：\(error.localizedDescription)"
                }
            }
        }
    }

    func setThinkingLevel(_ level: ThinkingLevel) {
        let provider = activeSession?.provider ?? config.provider
        storeThinking(level, provider: provider, updateSession: true)
    }

    func setDefaultThinkingLevel(_ level: ThinkingLevel) {
        storeThinking(level, provider: config.provider, updateSession: false)
    }

    private func storeThinking(_ level: ThinkingLevel, provider: AIProvider, updateSession: Bool) {
        if provider == .grok {
            config.grokThinkingLevel = level
        } else {
            config.thinkingLevel = level
        }
        store.saveConfig(config)
        if updateSession, let idx = activeSessionIndex {
            sessions[idx].thinkingLevel = level
            store.saveSession(sessions[idx])
        }
    }

    func setWebSearchEnabled(_ enabled: Bool) {
        config.webSearchEnabled = enabled
        store.saveConfig(config)
    }

    private func recordModelUsage(_ modelId: String) {
        config.modelUsageCounts[modelId, default: 0] += 1
        store.saveConfig(config)
        rebuildModelList()
    }

    func applyFetchedModels(_ remote: [(id: String, displayName: String)]) {
        var dict: [String: String] = [:]
        for item in remote {
            dict[item.id] = item.displayName
        }
        config.cachedRemoteModels = dict
        store.saveConfig(config)
        rebuildModelList()
    }

    func refreshRemoteModels() async throws -> Int {
        let remote = try await GeminiClient.fetchAvailableModels(
            apiKey: apiKey,
            baseURL: config.baseURL,
            proxyURL: config.proxyURL,
            timeoutSeconds: config.timeoutSeconds
        )
        await MainActor.run {
            self.applyFetchedModels(remote)
        }
        return remote.count
    }

    var geminiAPIKeyReady: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var geminiACPReady: Bool {
        ACPConfigParser.resolveExecutablePath(configured: config.acpConfig.executablePath) != nil
    }

    var geminiReady: Bool {
        (config.geminiConnectionMode == .acp && geminiACPReady) || geminiAPIKeyReady
    }

    var grokReady: Bool {
        grokSignedIn || !grokAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var chatModelChoices: [ChatModelChoice] {
        var choices: [ChatModelChoice] = []
        if geminiReady {
            if config.geminiConnectionMode == .acp && geminiACPReady && !acpModels.isEmpty {
                let pinnedSet = Set(config.pinnedModels)
                var list = acpModels.map {
                    ChatModelChoice(
                        provider: .gemini,
                        modelId: $0.id,
                        displayName: $0.name,
                        usageCount: config.modelUsageCounts[$0.id] ?? 0,
                        isPinned: pinnedSet.contains($0.id)
                    )
                }
                list.sort { a, b in
                    if a.isPinned != b.isPinned { return a.isPinned }
                    if a.usageCount != b.usageCount { return a.usageCount > b.usageCount }
                    return false
                }
                choices.append(contentsOf: list)
            } else {
                choices.append(contentsOf: availableModels.map {
                    ChatModelChoice(provider: .gemini, modelId: $0.id, displayName: $0.displayName, usageCount: $0.usageCount, isPinned: $0.isPinned)
                })
            }
        }
        if grokReady {
            choices.append(contentsOf: grokModelIDs.map {
                ChatModelChoice(
                    provider: .grok,
                    modelId: $0,
                    displayName: $0,
                    usageCount: config.modelUsageCounts[$0] ?? 0,
                    isPinned: config.pinnedModels.contains($0)
                )
            })
        }
        return choices
    }

    func refreshSignedInModelLists() async {
        if config.geminiConnectionMode == .acp && geminiACPReady {
            _ = try? await refreshACPModels()
        } else if geminiAPIKeyReady {
            _ = try? await refreshRemoteModels()
        }
        if grokReady {
            _ = try? await refreshGrokModels()
        }
    }

    @discardableResult
    func refreshGrokModels() async throws -> Int {
        let route: GrokChatRoute
        if grokSignedIn {
            route = try await grokRoute()
        } else {
            let key = grokAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { return 0 }
            route = .apiKey(key)
        }
        let ids = try await GrokClient.fetchModels(
            route: route,
            proxyURL: config.proxyURL,
            timeoutSeconds: config.timeoutSeconds
        )
        await MainActor.run {
            self.applyFetchedGrokModels(ids)
        }
        return ids.count
    }

    @discardableResult
    func createNewSession(withPaths paths: [String] = [], title: String? = nil) -> AIChatSession {
        if renamingSessionId != nil {
            commitRenameSession()
        }
        let atts = deduplicatedAttachments(from: paths)
        let autoTitle: String
        if let t = title, !t.isEmpty {
            autoTitle = t
        } else if let first = atts.first {
            autoTitle = atts.count == 1 ? "分析：\(first.name)" : "分析：\(first.name) 等 \(atts.count) 项"
        } else {
            autoTitle = "新对话"
        }

        let modelId = config.provider == .grok ? config.grokModelId : config.defaultModelId
        let session = AIChatSession(
            title: autoTitle,
            modelId: modelId,
            provider: config.provider,
            thinkingLevel: config.provider == .grok ? config.grokThinkingLevel : config.thinkingLevel,
            messages: [],
            pendingAttachments: atts
        )
        sessions.insert(session, at: 0)
        sortSessions()
        stashComposerDraft()
        activeSessionId = session.id
        composerText = ""
        errorMessage = nil
        clearMainFollowUps()
        store.saveSession(session)
        composerText = ""
        refreshStreamingFlag()
        return session
    }

    func selectSession(_ id: UUID) {
        if renamingSessionId != nil && renamingSessionId != id {
            commitRenameSession()
        }
        followUpTask?.cancel()
        followUpTask = nil
        arrowCommit?.cancel()
        arrowCommit = nil
        if highlightedSessionId != nil { highlightedSessionId = nil }
        let target = sessions.first(where: { $0.id == id })
        let suggestions = target?.followUpSuggestions ?? []
        let changesSession = activeSessionId != id
        let changesError = errorMessage != nil
        let changesFollow = isGeneratingFollowUps || followUpSuggestions != suggestions
        guard changesSession || changesError || changesFollow else { return }
        if changesSession { stashComposerDraft() }
        if changesSession { activeSessionId = id }
        if changesError { errorMessage = nil }
        if isGeneratingFollowUps { isGeneratingFollowUps = false }
        if followUpSuggestions != suggestions { followUpSuggestions = suggestions }
        if changesSession {
            composerText = sessions.first(where: { $0.id == id })?.draftText ?? ""
        }
        refreshStreamingFlag()
    }

    private func stashComposerDraft() {
        guard let idx = activeSessionIndex else { return }
        if sessions[idx].draftText != composerText {
            sessions[idx].draftText = composerText
        }
    }

    var navigableSessions: [AIChatSession] {
        sessions.filter { !$0.isArchived }
    }

    var adjacentNavigableSessions: [AIChatSession] {
        let active = sessions.filter { !$0.isArchived }
        let includeArchived = showArchivedSessions || (activeSession?.isArchived == true)
        if includeArchived {
            return active + sessions.filter { $0.isArchived }
        }
        return active
    }

    func selectSessionByIndex(_ index: Int) {
        let list = navigableSessions
        guard index >= 0 && index < list.count else { return }
        selectSession(list[index].id)
    }

    func selectAdjacentSession(delta: Int) {
        let list = adjacentNavigableSessions
        guard !list.isEmpty else { return }
        let base = highlightedSessionId ?? activeSessionId
        let currentIdx = list.firstIndex(where: { $0.id == base }) ?? 0
        let nextIdx = max(0, min(list.count - 1, currentIdx + delta))
        let nextId = list[nextIdx].id
        guard nextId != base else { return }
        highlightedSessionId = nextId
        arrowCommit?.cancel()
        let now = Date().timeIntervalSince1970
        let rapid = now - lastArrowNudge < 0.22
        lastArrowNudge = now
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let id = self.highlightedSessionId ?? nextId
            self.highlightedSessionId = nil
            self.selectSession(id)
        }
        arrowCommit = work
        if rapid {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        } else {
            work.perform()
        }
    }

    func beginRenameSession(_ id: UUID) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        renamingSessionTitle = session.title
        renamingSessionId = id
    }

    func commitRenameSession() {
        guard let id = renamingSessionId else { return }
        let next = renamingSessionTitle
        renamingSessionId = nil
        renameSession(id, title: next)
    }

    func cancelRenameSession() {
        renamingSessionId = nil
    }

    func togglePinSession(_ id: UUID) {
        guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[idx].isPinned.toggle()
        if sessions[idx].isPinned {
            sessions[idx].isArchived = false
        }
        store.saveSession(sessions[idx])
        sortSessions()
    }

    func toggleArchiveSession(_ id: UUID) {
        if renamingSessionId == id {
            renamingSessionId = nil
        }
        guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        let nextArchived = !sessions[idx].isArchived
        sessions[idx].isArchived = nextArchived
        if nextArchived {
            sessions[idx].isPinned = false
        }
        store.saveSession(sessions[idx])
        sortSessions()

        if nextArchived && activeSessionId == id {
            if let next = sessions.first(where: { !$0.isArchived }) {
                activeSessionId = next.id
            } else {
                _ = createNewSession()
            }
            refreshStreamingFlag()
        }
    }

    private func sortSessions() {
        sessions.sort { a, b in
            if a.isArchived != b.isArchived { return !a.isArchived }
            if a.isPinned != b.isPinned { return a.isPinned }
            return a.updatedAt > b.updatedAt
        }
    }

    func renameSession(_ id: UUID, title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[idx].title = clean
        sessions[idx].updatedAt = Date().timeIntervalSince1970
        store.saveSession(sessions[idx])
    }

    @discardableResult
    func deleteSession(_ id: UUID) -> Bool {
        if renamingSessionId == id {
            renamingSessionId = nil
        }
        cancelStream(sessionId: id)
        guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return false }
        var removed = sessions.remove(at: idx)
        var movedToTrash = false
        if removed.messages.isEmpty {
            store.deleteSession(id: id)
        } else {
            removed.deletedAt = Date().timeIntervalSince1970
            removed.isPinned = false
            deletedSessions.insert(removed, at: 0)
            deletedSessionUndoStack.removeAll { $0 == id }
            deletedSessionUndoStack.append(id)
            store.saveSession(removed)
            movedToTrash = true
        }
        if activeSessionId == id {
            if let first = sessions.first(where: { !$0.isArchived }) ?? sessions.first {
                selectSession(first.id)
            } else {
                _ = createNewSession()
            }
            refreshStreamingFlag()
        }
        return movedToTrash
    }

    @discardableResult
    func restoreDeletedSession(_ id: UUID) -> AIChatSession? {
        guard let idx = deletedSessions.firstIndex(where: { $0.id == id }) else { return nil }
        var restored = deletedSessions.remove(at: idx)
        deletedSessionUndoStack.removeAll { $0 == id }
        restored.deletedAt = nil
        sessions.insert(restored, at: 0)
        sortSessions()
        store.saveSession(restored)
        selectSession(restored.id)
        return restored
    }

    @discardableResult
    func undoLastDeletedSession() -> AIChatSession? {
        purgeExpiredDeletedSessions()
        while let candidate = deletedSessionUndoStack.popLast() {
            if let restored = restoreDeletedSession(candidate) {
                return restored
            }
        }
        if let first = deletedSessions.first {
            return restoreDeletedSession(first.id)
        }
        return nil
    }

    func permanentlyDeleteSession(_ id: UUID) {
        deletedSessions.removeAll { $0.id == id }
        deletedSessionUndoStack.removeAll { $0 == id }
        store.deleteSession(id: id)
    }

    func emptyDeletedSessions() {
        for s in deletedSessions {
            store.deleteSession(id: s.id)
        }
        deletedSessions.removeAll()
        deletedSessionUndoStack.removeAll()
    }

    func purgeExpiredDeletedSessions() {
        let now = Date().timeIntervalSince1970
        let partitioned = AISessionTrashHelper.partition(deletedSessions, now: now)
        if !partitioned.expired.isEmpty {
            for exp in partitioned.expired {
                deletedSessionUndoStack.removeAll { $0 == exp.id }
                store.deleteSession(id: exp.id)
            }
            deletedSessions = partitioned.trashed
        }
    }

    func appendAttachments(_ rawPaths: [String]) {
        guard let idx = activeSessionIndex else { return }
        var existing = Set(sessions[idx].pendingAttachments.map { $0.path })
        for raw in rawPaths {
            let att = AIAttachment(path: raw)
            if !att.path.isEmpty && !existing.contains(att.path) {
                existing.insert(att.path)
                sessions[idx].pendingAttachments.append(att)
            }
        }
        store.saveSession(sessions[idx])
    }

    func removeAttachment(_ attId: UUID) {
        guard let idx = activeSessionIndex else { return }
        sessions[idx].pendingAttachments.removeAll { $0.id == attId }
        store.saveSession(sessions[idx])
    }

    func clearPendingAttachments() {
        guard let idx = activeSessionIndex, !sessions[idx].pendingAttachments.isEmpty else { return }
        sessions[idx].pendingAttachments.removeAll()
        store.saveSession(sessions[idx])
    }

    func clearCurrentSessionMessages() {
        guard !isStreaming, let idx = activeSessionIndex else { return }
        sessions[idx].messages.removeAll()
        sessions[idx].handoffSummary = ""
        sessions[idx].handoffMessageCount = 0
        sessions[idx].acpSessionId = nil
        handoffNotice = ""
        handoffNoticeToken = nil
        sessions[idx].updatedAt = Date().timeIntervalSince1970
        errorMessage = nil
        acpLiveStatus = ""
        clearMainFollowUps(persistToActiveSession: true)
        store.saveSession(sessions[idx])
    }

    func deleteMessage(_ messageId: UUID) {
        guard let idx = activeSessionIndex, !sessionIsStreaming(sessions[idx].id) else { return }
        sessions[idx].messages.removeAll { $0.id == messageId }
        sessions[idx].updatedAt = Date().timeIntervalSince1970
        store.saveSession(sessions[idx])
    }

    func regenerateLastResponse() {
        guard let idx = activeSessionIndex, !sessionIsStreaming(sessions[idx].id) else { return }
        if let last = sessions[idx].messages.last, last.role == .assistant {
            sessions[idx].messages.removeLast()
        }
        guard let lastUser = sessions[idx].messages.last, lastUser.role == .user else { return }
        sessions[idx].messages.removeLast()
        let savedAttachments = sessions[idx].pendingAttachments
        sessions[idx].pendingAttachments = lastUser.attachments
        sendCurrentMessage(overrideText: lastUser.content)
        if !savedAttachments.isEmpty {
            sessions[idx].pendingAttachments.append(contentsOf: savedAttachments)
        }
    }

    func sendCurrentMessage(overrideText: String? = nil, forceAPIKey: Bool = false) {
        guard handoffStatus.isEmpty, let idx = activeSessionIndex, !sessionIsStreaming(sessions[idx].id) else { return }
        let raw = (overrideText ?? composerText).trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = sessions[idx].pendingAttachments
        guard !raw.isEmpty || !attachments.isEmpty else { return }

        let promptText = raw.isEmpty ? "请帮我分析上述文件内容，总结核心要点。" : raw
        errorMessage = nil
        acpLiveStatus = ""
        clearMainFollowUps(persistToActiveSession: true)

        let chatProvider = sessions[idx].provider
        let modelId = chatProvider == .gemini ? activeGeminiModelId(for: sessions[idx]) : (sessions[idx].modelId.isEmpty ? config.grokModelId : sessions[idx].modelId)
        let thinking = sessions[idx].thinkingLevel
        let useACP = (chatProvider == .gemini && config.geminiConnectionMode == .acp && !forceAPIKey)
        recordModelUsage(modelId)

        let userMsg = AIMessage(role: .user, content: promptText, attachments: attachments)
        let assistantMsg = AIMessage(role: .assistant, content: "", thinking: "", modelId: modelId)
        var session = sessions[idx]
        session.messages.append(userMsg)
        session.messages.append(assistantMsg)
        session.pendingAttachments.removeAll()
        if overrideText == nil {
            session.draftText = ""
        }
        if session.title == "新对话" {
            if let first = attachments.first {
                session.title = attachments.count == 1 ? "分析：\(first.name)" : "分析：\(first.name) 等 \(attachments.count) 项"
            } else {
                session.title = String(promptText.prefix(20))
            }
        }
        session.updatedAt = Date().timeIntervalSince1970
        sessions[idx] = session
        if overrideText == nil {
            composerText = ""
        }
        store.saveSession(session)

        let sessionId = sessions[idx].id
        let existingACPSessionId = sessions[idx].acpSessionId
        let historyToSend = ConversationHandoff.outboundMessages(
            messages: Array(sessions[idx].messages.dropLast()),
            summary: sessions[idx].handoffSummary,
            coveredCount: sessions[idx].handoffMessageCount
        )
        let startTime = Date()
        nextStreamGeneration += 1
        let generation = nextStreamGeneration
        let assistantId = assistantMsg.id
        let task = Task { [weak self] in
            guard let self = self else { return }
            do {
                try await self.openProviderStream(
                    provider: chatProvider,
                    modelId: modelId,
                    thinking: thinking,
                    history: historyToSend,
                    sessionKey: "main:\(sessionId.uuidString)",
                    existingACPSessionId: existingACPSessionId,
                    forceAPIKey: forceAPIKey,
                    onACPSessionCreated: { info in
                        self.applyFetchedACPModels(info)
                        if let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }) {
                            self.sessions[sIdx].acpSessionId = info.sessionId
                            self.store.saveSession(self.sessions[sIdx])
                        }
                    },
                    onACPSessionInvalidated: {
                        if let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }) {
                            self.sessions[sIdx].acpSessionId = nil
                            self.store.saveSession(self.sessions[sIdx])
                        }
                    },
                    onACPStatus: { status in
                        guard self.sessionStreams[sessionId]?.generation == generation else { return }
                        self.acpLiveStatus = status
                    }
                ) { thoughtDelta, textDelta, totalTokens, sourcesChunk in
                    DispatchQueue.main.async {
                        guard let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }) else { return }
                        let currentGeneration = self.sessionStreams[sessionId]?.generation ?? -1
                        if currentGeneration == generation && !textDelta.isEmpty && !self.acpLiveStatus.isEmpty {
                            self.acpLiveStatus = ""
                        }
                        guard StreamTranscript.applyDelta(
                            messages: &self.sessions[sIdx].messages,
                            assistantId: assistantId,
                            generation: generation,
                            currentGeneration: currentGeneration,
                            thoughtDelta: thoughtDelta,
                            textDelta: textDelta
                        ), let mIdx = self.sessions[sIdx].messages.firstIndex(where: { $0.id == assistantId }) else { return }
                        if let tok = totalTokens {
                            self.sessions[sIdx].messages[mIdx].tokenCount = tok
                        }
                        for src in sourcesChunk where !self.sessions[sIdx].messages[mIdx].sources.contains(where: { $0.url == src.url }) {
                            self.sessions[sIdx].messages[mIdx].sources.append(src)
                        }
                    }
                }
                await MainActor.run {
                    guard let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }),
                          let mIdx = self.sessions[sIdx].messages.firstIndex(where: { $0.id == assistantId }) else { return }
                    self.sessions[sIdx].messages[mIdx].durationMs = Int(Date().timeIntervalSince(startTime) * 1000)
                    self.sessions[sIdx].updatedAt = Date().timeIntervalSince1970
                    self.store.saveSession(self.sessions[sIdx])
                    let replyText = self.sessions[sIdx].messages[mIdx].content
                    guard self.sessionStreams[sessionId]?.generation == generation else { return }
                    self.acpLiveStatus = ""
                    self.endStream(sessionId: sessionId, generation: generation)
                    // Avoid extra silent quota consumption for follow-ups in ACP mode.
                    if !useACP && (chatProvider == .gemini || chatProvider == .grok),
                       self.config.autoFollowUpEnabled && !replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.triggerMainFollowUps(sessionId: sessionId, provider: chatProvider, modelId: modelId, userPrompt: promptText, assistantReply: replyText)
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    if let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }),
                       StreamTranscript.settle(messages: &self.sessions[sIdx].messages, assistantId: assistantId) {
                        self.store.saveSession(self.sessions[sIdx])
                    }
                    self.acpLiveStatus = ""
                    self.endStream(sessionId: sessionId, generation: generation)
                }
            } catch {
                await MainActor.run {
                    if let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }) {
                        if self.activeSessionId == sessionId {
                            self.errorMessage = error.localizedDescription
                        }
                        if StreamTranscript.settle(messages: &self.sessions[sIdx].messages, assistantId: assistantId) {
                            self.store.saveSession(self.sessions[sIdx])
                        }
                    }
                    self.acpLiveStatus = ""
                    self.endStream(sessionId: sessionId, generation: generation)
                    if let acpErr = error as? GeminiACPClientError {
                        self.presentACPNotice(for: acpErr) {
                            self.retryMainMessageWithAPIKey(sessionId: sessionId, userMsgId: userMsg.id)
                        }
                    }
                }
            }
        }
        sessionStreams[sessionId] = SessionStream(generation: generation, task: task)
        refreshStreamingFlag()
    }

    private func retryMainMessageWithAPIKey(sessionId: UUID, userMsgId: UUID) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }),
              !sessionIsStreaming(sessionId),
              !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if activeSessionId != sessionId {
            activeSessionId = sessionId
        }
        guard let uIdx = sessions[idx].messages.firstIndex(where: { $0.id == userMsgId }) else { return }
        let userMsg = sessions[idx].messages[uIdx]
        while sessions[idx].messages.count > uIdx {
            sessions[idx].messages.removeLast()
        }
        let savedAttachments = sessions[idx].pendingAttachments
        sessions[idx].pendingAttachments = userMsg.attachments
        sendCurrentMessage(overrideText: userMsg.content, forceAPIKey: true)
        if !savedAttachments.isEmpty {
            sessions[idx].pendingAttachments.append(contentsOf: savedAttachments)
        }
    }

    func stopStreaming() {
        guard let id = activeSessionId else { return }
        cancelStream(sessionId: id)
    }

    // MARK: - Quick Chat (Alfred Replacement)
    func appendQuickAttachments(_ rawPaths: [String]) {
        var existing = Set(quickAttachments.map { $0.path })
        for raw in rawPaths {
            let att = AIAttachment(path: raw)
            if !att.path.isEmpty && !existing.contains(att.path) {
                existing.insert(att.path)
                quickAttachments.append(att)
            }
        }
    }

    func removeQuickAttachment(_ attId: UUID) {
        quickAttachments.removeAll { $0.id == attId }
    }

    func sendQuickChat(forceAPIKey: Bool = false) {
        let raw = quickPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = quickAttachments
        guard (!raw.isEmpty || !attachments.isEmpty), !quickStreaming else { return }
        let q = raw.isEmpty ? "请帮我分析上述文件内容，总结核心要点。" : raw
        quickPrompt = ""
        quickAttachments.removeAll()
        quickError = nil
        clearQuickFollowUps()
        quickStreaming = true

        let chatProvider = config.provider
        let modelId = chatProvider == .grok ? config.grokModelId : activeGeminiModelId(for: nil)
        let thinking = chatProvider == .grok ? config.grokThinkingLevel : config.thinkingLevel
        let useACP = (chatProvider == .gemini && config.geminiConnectionMode == .acp && !forceAPIKey)
        recordModelUsage(modelId)

        let userMsg = AIMessage(role: .user, content: q, attachments: attachments)
        let assistantPlaceholder = AIMessage(role: .assistant, content: "", thinking: "", modelId: modelId)
        quickMessages.append(userMsg)
        quickMessages.append(assistantPlaceholder)
        let historyToSend = Array(quickMessages.dropLast())
        let existingQuickACP = quickACPSessionId
        quickGeneration += 1
        let generation = quickGeneration
        let assistantId = assistantPlaceholder.id

        quickTask = Task { [weak self] in
            guard let self = self else { return }
            let caughtACPError: GeminiACPClientError?
            do {
                try await self.openProviderStream(
                    provider: chatProvider,
                    modelId: modelId,
                    thinking: thinking,
                    history: historyToSend,
                    sessionKey: "quick",
                    existingACPSessionId: existingQuickACP,
                    forceAPIKey: forceAPIKey,
                    onACPSessionCreated: { info in
                        self.applyFetchedACPModels(info)
                        self.quickACPSessionId = info.sessionId
                    },
                    onACPSessionInvalidated: {
                        self.quickACPSessionId = nil
                    }
                ) { thoughtDelta, textDelta, totalTokens, sourcesChunk in
                    DispatchQueue.main.async {
                        guard StreamTranscript.applyDelta(
                            messages: &self.quickMessages,
                            assistantId: assistantId,
                            generation: generation,
                            currentGeneration: self.quickGeneration,
                            thoughtDelta: thoughtDelta,
                            textDelta: textDelta
                        ), let idx = self.quickMessages.firstIndex(where: { $0.id == assistantId }) else { return }
                        if let tok = totalTokens {
                            self.quickMessages[idx].tokenCount = tok
                        }
                        for src in sourcesChunk where !self.quickMessages[idx].sources.contains(where: { $0.url == src.url }) {
                            self.quickMessages[idx].sources.append(src)
                        }
                    }
                }
                caughtACPError = nil
            } catch is CancellationError {
                await MainActor.run {
                    _ = StreamTranscript.settle(messages: &self.quickMessages, assistantId: assistantId)
                }
                caughtACPError = nil
            } catch {
                let errCopy = error
                await MainActor.run {
                    self.quickError = errCopy.localizedDescription
                    _ = StreamTranscript.settle(messages: &self.quickMessages, assistantId: assistantId)
                }
                caughtACPError = errCopy as? GeminiACPClientError
            }
            await MainActor.run {
                guard StreamTranscript.shouldClearStreamHandle(generation: generation, currentGeneration: self.quickGeneration) else { return }
                self.quickStreaming = false
                self.quickTask = nil
                if let acpErr = caughtACPError {
                    self.presentACPNotice(for: acpErr) {
                        self.retryQuickChatWithAPIKey(userMsgId: userMsg.id)
                    }
                }
                if !useACP && (chatProvider == .gemini || chatProvider == .grok) && self.quickError == nil,
                   self.config.autoFollowUpEnabled,
                   let last = self.quickMessages.last,
                   last.role == .assistant,
                   !last.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.triggerQuickFollowUps(provider: chatProvider, modelId: modelId, userPrompt: q, assistantReply: last.content)
                }
            }
        }
    }

    private func retryQuickChatWithAPIKey(userMsgId: UUID) {
        guard !quickStreaming,
              !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let uIdx = quickMessages.firstIndex(where: { $0.id == userMsgId }) else { return }
        let userMsg = quickMessages[uIdx]
        while quickMessages.count > uIdx {
            quickMessages.removeLast()
        }
        quickPrompt = userMsg.content
        quickAttachments = userMsg.attachments
        sendQuickChat(forceAPIKey: true)
    }

    func stopQuickChat() {
        quickGeneration += 1
        quickTask?.cancel()
        quickStreaming = false
        if config.geminiConnectionMode == .acp {
            Task { await GeminiACPClient.shared.cancel(sessionKey: "quick") }
        }
    }

    func clearQuickChat() {
        stopQuickChat()
        quickMessages.removeAll()
        quickAttachments.removeAll()
        quickError = nil
        quickACPSessionId = nil
        clearQuickFollowUps()
    }

    func applySuggestedQuestion(_ question: String, toQuickChat: Bool, sendImmediately: Bool) {
        let clean = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if sendImmediately {
            if toQuickChat {
                quickPrompt = clean
                sendQuickChat()
            } else {
                sendCurrentMessage(overrideText: clean)
            }
            return
        }
        if toQuickChat {
            if let next = FollowUpInputHelper.nextInputText(
                currentInput: quickPrompt,
                suggestion: clean,
                availableSuggestions: quickFollowUpSuggestions
            ) {
                quickPrompt = next
            }
        } else {
            if let next = FollowUpInputHelper.nextInputText(
                currentInput: composerText,
                suggestion: clean,
                availableSuggestions: followUpSuggestions
            ) {
                composerText = next
            }
        }
    }

    private func clearMainFollowUps(persistToActiveSession: Bool = false) {
        followUpTask?.cancel()
        followUpTask = nil
        followUpSuggestions = []
        isGeneratingFollowUps = false
        if persistToActiveSession, let idx = activeSessionIndex, !sessions[idx].followUpSuggestions.isEmpty {
            sessions[idx].followUpSuggestions = []
            store.saveSession(sessions[idx])
        }
    }

    private func clearQuickFollowUps() {
        quickFollowUpTask?.cancel()
        quickFollowUpTask = nil
        quickFollowUpSuggestions = []
        isGeneratingQuickFollowUps = false
    }

    func signInToGrok() {
        grokLoginTask?.cancel()
        grokLoginBusy = true
        grokLoginHint = ""
        let proxy = config.proxyURL
        let timeout = config.timeoutSeconds
        grokLoginTask = Task { [weak self] in
            guard let self else { return }
            do {
                let session = try await GrokOAuthClient.signIn(proxyURL: proxy, timeoutSeconds: timeout) { hint in
                    self.grokLoginHint = hint
                } onSignedIn: { session in
                    self.grokOAuthSession = session
                    self.grokSignedIn = true
                    self.grokAccountLabel = session.accountLabel
                    self.grokLoginBusy = false
                    self.grokLoginHint = ""
                }
                await Task.yield()
                await MainActor.run {
                    guard self.grokSignedIn else { return }
                    self.storeGrokSession(session)
                }
                _ = try? await self.refreshGrokModels()
            } catch {
                await MainActor.run {
                    self.grokLoginBusy = false
                    if !Task.isCancelled {
                        self.grokLoginHint = error.localizedDescription
                    }
                }
            }
        }
    }

    func signOutOfGrok() {
        grokLoginTask?.cancel()
        grokLoginBusy = false
        grokLoginHint = ""
        storeGrokSession(nil)
    }

    private func storeGrokSession(_ session: GrokOAuthSession?) {
        grokOAuthSession = session
        grokSignedIn = session != nil
        grokAccountLabel = session?.accountLabel ?? ""
        appSecrets.grokOAuth = session
        _ = SecretStore.saveAppSecrets(appSecrets, keychain: secretBundle)
    }

    private func grokRoute() async throws -> GrokChatRoute {
        switch GrokOAuth.choose(session: grokOAuthSession, apiKey: grokAPIKey) {
        case .subscription(let token):
            return .subscription(token)
        case .refresh(let session):
            do {
                let refreshed = try await GrokOAuthClient.refresh(
                    session,
                    proxyURL: config.proxyURL,
                    timeoutSeconds: config.timeoutSeconds
                )
                await MainActor.run { self.storeGrokSession(refreshed) }
                return .subscription(refreshed.accessToken)
            } catch {
                await MainActor.run {
                    self.storeGrokSession(nil)
                    self.grokLoginHint = "订阅登录已失效。"
                }
                let key = grokAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                if key.isEmpty { throw error }
                return .apiKey(key)
            }
        case .apiKey(let key):
            return .apiKey(key)
        case .missing:
            throw GrokClientError.missingAPIKey
        }
    }

    private func openProviderStream(
        provider: AIProvider,
        modelId: String,
        thinking: ThinkingLevel,
        history: [AIMessage],
        sessionKey: String = "default",
        existingACPSessionId: String? = nil,
        forceAPIKey: Bool = false,
        onACPSessionCreated: @escaping @MainActor (ACPSessionInfo) -> Void = { _ in },
        onACPSessionInvalidated: @escaping @MainActor () -> Void = {},
        onACPStatus: @escaping @MainActor (String) -> Void = { _ in },
        onDelta: @escaping @MainActor (_ thinkingDelta: String, _ textDelta: String, _ totalTokens: Int?, _ sources: [AIGroundingSource]) -> Void
    ) async throws {
        switch provider {
        case .gemini:
            if config.geminiConnectionMode == .acp && !forceAPIKey {
                let cwd = NSHomeDirectory()
                let sendOnce: (String?, String, [String]) async throws -> Void = { sid, text, attPaths in
                    try await GeminiACPClient.shared.streamPrompt(
                        config: self.config.acpConfig,
                        proxyURL: self.config.proxyURL,
                        timeoutSeconds: self.config.timeoutSeconds,
                        sessionKey: sessionKey,
                        existingACPSessionId: sid,
                        cwd: cwd,
                        modelId: self.acpModels.contains(where: { $0.id == modelId }) ? modelId : nil,
                        thinkingLevel: thinking,
                        text: text,
                        attachmentPaths: attPaths,
                        onSessionCreated: onACPSessionCreated,
                        onStatus: onACPStatus
                    ) { thought, textChunk in
                        onDelta(thought, textChunk, nil, [])
                    }
                }
                let latestAttachments = history.last?.attachments.map(\.path).filter { !$0.isEmpty } ?? []
                if let existingSid = existingACPSessionId, !existingSid.isEmpty {
                    do {
                        try await sendOnce(existingSid, history.last?.content ?? "", latestAttachments)
                    } catch GeminiACPClientError.sessionNotFound {
                        await onACPSessionInvalidated()
                        let boot = ACPContextFormatter.bootstrapPrompt(from: history)
                        try await sendOnce(nil, ACPContextFormatter.withCapabilityHint(boot.text), boot.attachmentPaths)
                    }
                } else {
                    let boot = ACPContextFormatter.bootstrapPrompt(from: history)
                    try await sendOnce(nil, ACPContextFormatter.withCapabilityHint(boot.text), boot.attachmentPaths)
                }
            } else {
                try await GeminiClient.streamGenerateContent(
                    apiKey: apiKey,
                    baseURL: config.baseURL,
                    proxyURL: config.proxyURL,
                    timeoutSeconds: config.timeoutSeconds,
                    modelId: modelId,
                    thinkingLevel: thinking,
                    webSearchEnabled: config.webSearchEnabled,
                    systemPrompt: config.systemPrompt,
                    historyMessages: history,
                    onDelta: onDelta
                )
            }
        case .grok:
            let route = try await grokRoute()
            try await GrokClient.streamChat(
                route: route,
                proxyURL: config.proxyURL,
                timeoutSeconds: config.timeoutSeconds,
                modelId: modelId,
                thinkingLevel: thinking,
                systemPrompt: config.systemPrompt,
                historyMessages: history,
                webSearchEnabled: config.webSearchEnabled,
                onDelta: onDelta
            )
        }
    }

    @MainActor
    private func presentACPNotice(for error: GeminiACPClientError, onRetryAPIKey: @escaping () -> Void) {
        let hasKey = !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let errorKind: ACPErrorClassifier.Kind
        let notice: ACPNoticePrompt?
        switch error {
        case .quotaExceeded(let detail):
            errorKind = .quotaExceeded
            let msg = hasKey
                ? "\(detail)\n\n当前已配置备用 Gemini API Key，是否仅针对这一次提问改用 API Key 重试？（不会更改默认模式，会产生 API 费用）"
                : "\(detail)\n\n当前未配置备用 Gemini API Key，可稍后等待额度重置，或前往设置配置 API Key。"
            notice = ACPNoticePrompt(
                kind: .quotaExceeded,
                title: "ACP 订阅额度已达上限",
                message: msg,
                canRetryWithAPIKey: hasKey,
                retryWithAPIKey: hasKey ? onRetryAPIKey : nil
            )
        case .executableNotFound:
            errorKind = .executableNotFound
            notice = ACPNoticePrompt(
                kind: .executableNotFound,
                title: "未找到 ACP 可执行文件",
                message: error.localizedDescription,
                canRetryWithAPIKey: false,
                retryWithAPIKey: nil
            )
        case .authRequired:
            errorKind = .authRequired
            notice = ACPNoticePrompt(
                kind: .authRequired,
                title: "ACP 尚未登录",
                message: "请先在终端执行 agy acp --login 完成 Google 账号登录后重试。",
                canRetryWithAPIKey: false,
                retryWithAPIKey: nil
            )
        default:
            return
        }
        guard let notice, let decision = ACPAlertPolicy.resolve(kind: errorKind, hasAPIKey: hasKey) else { return }
        activeACPNotice = notice

        let tone: AppAlertTone
        let symbol: String
        switch notice.kind {
        case .quotaExceeded:
            tone = .warning
            symbol = "exclamationmark.triangle.fill"
        case .executableNotFound:
            tone = .warning
            symbol = "questionmark.folder.fill"
        case .authRequired:
            tone = .info
            symbol = "terminal.fill"
        }
        let pal = paletteProvider?() ?? ThemePalette.forTheme(
            NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? "dark" : "light"
        )
        AppAlertPresenter.confirm(
            palette: pal,
            tone: tone,
            symbol: symbol,
            title: notice.title,
            message: notice.message,
            width: 440,
            cancelTitle: decision.secondaryButtonTitle,
            confirmTitle: decision.primaryButtonTitle,
            onConfirm: { [weak self] in
                guard let self else { return }
                switch notice.kind {
                case .quotaExceeded:
                    if decision.canRetryWithAPIKey {
                        notice.retryWithAPIKey?()
                    } else {
                        self.onOpenAISettingsRequested?()
                    }
                case .executableNotFound:
                    self.onOpenAISettingsRequested?()
                case .authRequired:
                    self.openACPTerminalLogin(configuredPath: self.config.acpConfig.executablePath)
                }
                self.activeACPNotice = nil
            },
            onCancel: { [weak self] in
                self?.activeACPNotice = nil
            }
        )
    }

    func openACPTerminalLogin(configuredPath: String) {
        guard let resolved = ACPConfigParser.resolveExecutablePath(configured: configuredPath) else {
            onOpenAISettingsRequested?()
            return
        }
        let escaped = resolved.replacingOccurrences(of: "'", with: "'\\''")
        let script = "tell application \"Terminal\" to do script \"'\(escaped)' acp --login\"\ntell application \"Terminal\" to activate"
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", script]
        try? task.run()
    }

    func shutdownACPBlocking() {
        GeminiACPClient.shared.shutdownBlocking()
    }

    private func triggerMainFollowUps(sessionId: UUID, provider: AIProvider, modelId: String, userPrompt: String, assistantReply: String) {
        if activeSessionId == sessionId {
            clearMainFollowUps()
            isGeneratingFollowUps = true
        }
        let task = Task { [weak self] in
            guard let self = self else { return }
            let questions = await self.followUpQuestions(provider: provider, modelId: modelId, userPrompt: userPrompt, assistantReply: assistantReply)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self.activeSessionId == sessionId {
                    self.isGeneratingFollowUps = false
                }
                if let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }) {
                    self.sessions[sIdx].followUpSuggestions = questions
                    self.store.saveSession(self.sessions[sIdx])
                }
                if self.activeSessionId == sessionId && !self.sessionIsStreaming(sessionId) {
                    self.followUpSuggestions = questions
                }
            }
        }
        if activeSessionId == sessionId {
            followUpTask = task
        }
    }

    private func triggerQuickFollowUps(provider: AIProvider, modelId: String, userPrompt: String, assistantReply: String) {
        clearQuickFollowUps()
        isGeneratingQuickFollowUps = true
        quickFollowUpTask = Task { [weak self] in
            guard let self = self else { return }
            let questions = await self.followUpQuestions(provider: provider, modelId: modelId, userPrompt: userPrompt, assistantReply: assistantReply)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.isGeneratingQuickFollowUps = false
                if !self.quickStreaming && !self.quickMessages.isEmpty {
                    self.quickFollowUpSuggestions = questions
                }
            }
        }
    }

    private func followUpQuestions(provider: AIProvider, modelId: String, userPrompt: String, assistantReply: String) async -> [String] {
        switch provider {
        case .gemini:
            return await GeminiClient.generateFollowUpQuestions(
                apiKey: apiKey,
                baseURL: config.baseURL,
                proxyURL: config.proxyURL,
                timeoutSeconds: config.timeoutSeconds,
                modelId: modelId,
                userPrompt: userPrompt,
                assistantReply: assistantReply
            )
        case .grok:
            do {
                let route = try await grokRoute()
                return await GrokClient.generateFollowUpQuestions(
                    route: route,
                    proxyURL: config.proxyURL,
                    timeoutSeconds: config.timeoutSeconds,
                    modelId: modelId,
                    userPrompt: userPrompt,
                    assistantReply: assistantReply
                )
            } catch {
                return []
            }
        }
    }

    func saveQuickChatPanelSize(width: Double, height: Double) {
        let w = max(560, min(1280, width))
        let h = max(360, min(960, height))
        if abs(config.quickChatWidth - w) > 2 || abs(config.quickChatHeight - h) > 2 {
            config.quickChatWidth = w
            config.quickChatHeight = h
            store.saveConfig(config)
        }
    }

    func promoteQuickChatToMain() {
        guard !quickMessages.isEmpty else {
            let paths = quickAttachments.map(\.path)
            quickAttachments.removeAll()
            _ = createNewSession(withPaths: paths)
            return
        }
        stopQuickChat()
        let firstTitle = quickMessages.first(where: { $0.role == .user })?.content.prefix(20) ?? "快速对话"
        var session = AIChatSession(
            title: firstTitle.isEmpty ? "快速对话" : String(firstTitle),
            modelId: config.provider == .grok ? config.grokModelId : config.defaultModelId,
            provider: config.provider,
            thinkingLevel: config.provider == .grok ? config.grokThinkingLevel : config.thinkingLevel,
            messages: quickMessages,
            pendingAttachments: quickAttachments
        )
        session.updatedAt = Date().timeIntervalSince1970
        sessions.insert(session, at: 0)
        sortSessions()
        stashComposerDraft()
        activeSessionId = session.id
        composerText = ""
        store.saveSession(session)
        quickMessages.removeAll()
        quickAttachments.removeAll()
        quickError = nil
        clearQuickFollowUps()
        refreshStreamingFlag()
    }

    private func deduplicatedAttachments(from rawPaths: [String]) -> [AIAttachment] {
        var seen = Set<String>()
        var result: [AIAttachment] = []
        for raw in rawPaths {
            let att = AIAttachment(path: raw)
            if !att.path.isEmpty && !seen.contains(att.path) {
                seen.insert(att.path)
                result.append(att)
            }
        }
        return result
    }
}
