import AppKit
import Foundation
import WorkspaceManagerCore

// Main-thread owned ObservableObject; all @Published mutations run on MainActor / DispatchQueue.main.async.
final class AIController: ObservableObject, @unchecked Sendable {
    let store: AISessionStore

    @Published var config: AIConfig
    @Published var apiKey: String
    @Published var sessions: [AIChatSession] = []
    @Published var activeSessionId: UUID?
    @Published var availableModels: [AIModelOption] = []

    @Published var composerText: String = ""
    @Published var isStreaming: Bool = false
    @Published var errorMessage: String? = nil
    @Published var followUpSuggestions: [String] = []
    @Published var isGeneratingFollowUps: Bool = false
    @Published var renamingSessionId: UUID? = nil
    @Published var renamingSessionTitle: String = ""
    @Published var showArchivedSessions: Bool = false

    // Quick Chat Floating Panel state
    @Published var quickPrompt: String = ""
    @Published var quickMessages: [AIMessage] = []
    @Published var quickAttachments: [AIAttachment] = []
    @Published var quickStreaming: Bool = false
    @Published var quickError: String? = nil
    @Published var quickFollowUpSuggestions: [String] = []
    @Published var isGeneratingQuickFollowUps: Bool = false

    private var streamTask: Task<Void, Never>?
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
        self.apiKey = KeychainHelper.loadAPIKey()
        self.sessions = store.loadSessions()
        if let first = sessions.first(where: { !$0.isArchived }) ?? sessions.first {
            self.activeSessionId = first.id
            self.followUpSuggestions = first.followUpSuggestions
        } else {
            let initial = AIChatSession(
                title: "新对话",
                modelId: config.defaultModelId,
                thinkingLevel: config.thinkingLevel
            )
            self.sessions = [initial]
            self.activeSessionId = initial.id
            store.saveSession(initial)
        }
        rebuildModelList()
        if !self.apiKey.isEmpty && self.config.cachedRemoteModels.isEmpty {
            Task { [weak self] in
                guard let self = self else { return }
                _ = try? await self.refreshRemoteModels()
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
        if !availableModels.contains(where: { $0.id == config.defaultModelId }),
           let first = availableModels.first {
            config.defaultModelId = first.id
        }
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
        systemPrompt: String
    ) {
        let trimmedKey = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedProxy = proxyURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let networkChanged = (trimmedKey != self.apiKey) || (trimmedBase != config.baseURL) || (trimmedProxy != config.proxyURL)
        _ = KeychainHelper.saveAPIKey(trimmedKey)
        self.apiKey = trimmedKey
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
        config.defaultModelId = modelId
        store.saveConfig(config)
        if let idx = activeSessionIndex {
            sessions[idx].modelId = modelId
            store.saveSession(sessions[idx])
        }
    }

    func setThinkingLevel(_ level: ThinkingLevel) {
        config.thinkingLevel = level
        store.saveConfig(config)
        if let idx = activeSessionIndex {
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

        let session = AIChatSession(
            title: autoTitle,
            modelId: config.defaultModelId,
            thinkingLevel: config.thinkingLevel,
            messages: [],
            pendingAttachments: atts
        )
        sessions.insert(session, at: 0)
        sortSessions()
        activeSessionId = session.id
        errorMessage = nil
        clearMainFollowUps()
        store.saveSession(session)
        return session
    }

    func selectSession(_ id: UUID) {
        if renamingSessionId != nil && renamingSessionId != id {
            commitRenameSession()
        }
        guard !isStreaming else { return }
        activeSessionId = id
        errorMessage = nil
        followUpTask?.cancel()
        followUpTask = nil
        isGeneratingFollowUps = false
        followUpSuggestions = sessions.first(where: { $0.id == id })?.followUpSuggestions ?? []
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
        let currentIdx = list.firstIndex(where: { $0.id == activeSessionId }) ?? 0
        let nextIdx = max(0, min(list.count - 1, currentIdx + delta))
        if nextIdx != currentIdx || activeSessionId != list[nextIdx].id {
            selectSession(list[nextIdx].id)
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

    func deleteSession(_ id: UUID) {
        if renamingSessionId == id {
            renamingSessionId = nil
        }
        if activeSessionId == id && isStreaming {
            stopStreaming()
        }
        sessions.removeAll { $0.id == id }
        store.deleteSession(id: id)
        if activeSessionId == id {
            if let first = sessions.first(where: { !$0.isArchived }) ?? sessions.first {
                activeSessionId = first.id
            } else {
                _ = createNewSession()
            }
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
        sessions[idx].updatedAt = Date().timeIntervalSince1970
        errorMessage = nil
        clearMainFollowUps(persistToActiveSession: true)
        store.saveSession(sessions[idx])
    }

    func deleteMessage(_ messageId: UUID) {
        guard !isStreaming, let idx = activeSessionIndex else { return }
        sessions[idx].messages.removeAll { $0.id == messageId }
        sessions[idx].updatedAt = Date().timeIntervalSince1970
        store.saveSession(sessions[idx])
    }

    func regenerateLastResponse() {
        guard !isStreaming, let idx = activeSessionIndex else { return }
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

    func sendCurrentMessage(overrideText: String? = nil) {
        guard !isStreaming else { return }
        let raw = (overrideText ?? composerText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idx = activeSessionIndex else { return }
        let attachments = sessions[idx].pendingAttachments
        guard !raw.isEmpty || !attachments.isEmpty else { return }

        let promptText = raw.isEmpty ? "请帮我分析上述文件内容，总结核心要点。" : raw
        if overrideText == nil {
            composerText = ""
        }
        errorMessage = nil
        clearMainFollowUps(persistToActiveSession: true)

        let modelId = sessions[idx].modelId.isEmpty ? config.defaultModelId : sessions[idx].modelId
        let thinking = sessions[idx].thinkingLevel
        recordModelUsage(modelId)

        let userMsg = AIMessage(role: .user, content: promptText, attachments: attachments)
        let assistantMsg = AIMessage(role: .assistant, content: "", thinking: "", modelId: modelId)
        sessions[idx].messages.append(userMsg)
        sessions[idx].messages.append(assistantMsg)
        sessions[idx].pendingAttachments.removeAll()

        if sessions[idx].title == "新对话" {
            if let first = attachments.first {
                sessions[idx].title = attachments.count == 1 ? "分析：\(first.name)" : "分析：\(first.name) 等 \(attachments.count) 项"
            } else {
                sessions[idx].title = String(promptText.prefix(20))
            }
        }
        sessions[idx].updatedAt = Date().timeIntervalSince1970
        store.saveSession(sessions[idx])

        let sessionId = sessions[idx].id
        let historyToSend = Array(sessions[idx].messages.dropLast())
        let startTime = Date()
        isStreaming = true

        streamTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                try await GeminiClient.streamGenerateContent(
                    apiKey: self.apiKey,
                    baseURL: self.config.baseURL,
                    proxyURL: self.config.proxyURL,
                    timeoutSeconds: self.config.timeoutSeconds,
                    modelId: modelId,
                    thinkingLevel: thinking,
                    webSearchEnabled: self.config.webSearchEnabled,
                    systemPrompt: self.config.systemPrompt,
                    historyMessages: historyToSend
                ) { thoughtDelta, textDelta, totalTokens, sourcesChunk in
                    DispatchQueue.main.async {
                        guard let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }),
                              !self.sessions[sIdx].messages.isEmpty else { return }
                        let mIdx = self.sessions[sIdx].messages.count - 1
                        if !thoughtDelta.isEmpty {
                            self.sessions[sIdx].messages[mIdx].thinking += thoughtDelta
                        }
                        if !textDelta.isEmpty {
                            self.sessions[sIdx].messages[mIdx].content += textDelta
                        }
                        if let tok = totalTokens {
                            self.sessions[sIdx].messages[mIdx].tokenCount = tok
                        }
                        for src in sourcesChunk {
                            if !self.sessions[sIdx].messages[mIdx].sources.contains(where: { $0.url == src.url }) {
                                self.sessions[sIdx].messages[mIdx].sources.append(src)
                            }
                        }
                    }
                }
                await MainActor.run {
                    if let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }),
                       !self.sessions[sIdx].messages.isEmpty {
                        let mIdx = self.sessions[sIdx].messages.count - 1
                        self.sessions[sIdx].messages[mIdx].durationMs = Int(Date().timeIntervalSince(startTime) * 1000)
                        self.sessions[sIdx].updatedAt = Date().timeIntervalSince1970
                        self.store.saveSession(self.sessions[sIdx])
                        let replyText = self.sessions[sIdx].messages[mIdx].content
                        self.isStreaming = false
                        self.streamTask = nil
                        if self.config.autoFollowUpEnabled && !replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            self.triggerMainFollowUps(sessionId: sessionId, modelId: modelId, userPrompt: promptText, assistantReply: replyText)
                        }
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isStreaming = false
                    self.streamTask = nil
                    if let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }) {
                        if let last = self.sessions[sIdx].messages.last,
                           last.role == .assistant && last.content.isEmpty && last.thinking.isEmpty {
                            self.sessions[sIdx].messages.removeLast()
                        }
                        self.store.saveSession(self.sessions[sIdx])
                    }
                }
            } catch {
                await MainActor.run {
                    self.isStreaming = false
                    self.streamTask = nil
                    self.errorMessage = error.localizedDescription
                    if let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }),
                       let last = self.sessions[sIdx].messages.last,
                       last.role == .assistant && last.content.isEmpty && last.thinking.isEmpty {
                        self.sessions[sIdx].messages.removeLast()
                    }
                }
            }
            await MainActor.run {
                self.isStreaming = false
                self.streamTask = nil
            }
        }
    }

    func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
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

    func sendQuickChat() {
        let raw = quickPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = quickAttachments
        guard (!raw.isEmpty || !attachments.isEmpty), !quickStreaming else { return }
        let q = raw.isEmpty ? "请帮我分析上述文件内容，总结核心要点。" : raw
        quickPrompt = ""
        quickAttachments.removeAll()
        quickError = nil
        clearQuickFollowUps()
        quickStreaming = true

        let modelId = config.defaultModelId
        let thinking = config.thinkingLevel
        recordModelUsage(modelId)

        let userMsg = AIMessage(role: .user, content: q, attachments: attachments)
        let assistantPlaceholder = AIMessage(role: .assistant, content: "", thinking: "", modelId: modelId)
        quickMessages.append(userMsg)
        quickMessages.append(assistantPlaceholder)
        let historyToSend = Array(quickMessages.dropLast())

        quickTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                try await GeminiClient.streamGenerateContent(
                    apiKey: self.apiKey,
                    baseURL: self.config.baseURL,
                    proxyURL: self.config.proxyURL,
                    timeoutSeconds: self.config.timeoutSeconds,
                    modelId: modelId,
                    thinkingLevel: thinking,
                    webSearchEnabled: self.config.webSearchEnabled,
                    systemPrompt: self.config.systemPrompt,
                    historyMessages: historyToSend
                ) { thoughtDelta, textDelta, _, sourcesChunk in
                    DispatchQueue.main.async {
                        guard !self.quickMessages.isEmpty else { return }
                        let idx = self.quickMessages.count - 1
                        if !thoughtDelta.isEmpty { self.quickMessages[idx].thinking += thoughtDelta }
                        if !textDelta.isEmpty { self.quickMessages[idx].content += textDelta }
                        for src in sourcesChunk {
                            if !self.quickMessages[idx].sources.contains(where: { $0.url == src.url }) {
                                self.quickMessages[idx].sources.append(src)
                            }
                        }
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    if let last = self.quickMessages.last,
                       last.role == .assistant && last.content.isEmpty && last.thinking.isEmpty {
                        self.quickMessages.removeLast()
                    }
                }
            } catch {
                await MainActor.run {
                    self.quickError = error.localizedDescription
                    if let last = self.quickMessages.last, last.role == .assistant && last.content.isEmpty && last.thinking.isEmpty {
                        self.quickMessages.removeLast()
                    }
                }
            }
            await MainActor.run {
                self.quickStreaming = false
                self.quickTask = nil
                if self.quickError == nil,
                   self.config.autoFollowUpEnabled,
                   let last = self.quickMessages.last,
                   last.role == .assistant,
                   !last.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.triggerQuickFollowUps(modelId: modelId, userPrompt: q, assistantReply: last.content)
                }
            }
        }
    }

    func stopQuickChat() {
        quickTask?.cancel()
        quickTask = nil
        quickStreaming = false
    }

    func clearQuickChat() {
        stopQuickChat()
        quickMessages.removeAll()
        quickAttachments.removeAll()
        quickError = nil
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

    private func triggerMainFollowUps(sessionId: UUID, modelId: String, userPrompt: String, assistantReply: String) {
        clearMainFollowUps()
        isGeneratingFollowUps = true
        followUpTask = Task { [weak self] in
            guard let self = self else { return }
            let questions = await GeminiClient.generateFollowUpQuestions(
                apiKey: self.apiKey,
                baseURL: self.config.baseURL,
                proxyURL: self.config.proxyURL,
                timeoutSeconds: self.config.timeoutSeconds,
                modelId: modelId,
                userPrompt: userPrompt,
                assistantReply: assistantReply
            )
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.isGeneratingFollowUps = false
                if let sIdx = self.sessions.firstIndex(where: { $0.id == sessionId }) {
                    self.sessions[sIdx].followUpSuggestions = questions
                    self.store.saveSession(self.sessions[sIdx])
                }
                if self.activeSessionId == sessionId && !self.isStreaming {
                    self.followUpSuggestions = questions
                }
            }
        }
    }

    private func triggerQuickFollowUps(modelId: String, userPrompt: String, assistantReply: String) {
        clearQuickFollowUps()
        isGeneratingQuickFollowUps = true
        quickFollowUpTask = Task { [weak self] in
            guard let self = self else { return }
            let questions = await GeminiClient.generateFollowUpQuestions(
                apiKey: self.apiKey,
                baseURL: self.config.baseURL,
                proxyURL: self.config.proxyURL,
                timeoutSeconds: self.config.timeoutSeconds,
                modelId: modelId,
                userPrompt: userPrompt,
                assistantReply: assistantReply
            )
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.isGeneratingQuickFollowUps = false
                if !self.quickStreaming && !self.quickMessages.isEmpty {
                    self.quickFollowUpSuggestions = questions
                }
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
            modelId: config.defaultModelId,
            thinkingLevel: config.thinkingLevel,
            messages: quickMessages,
            pendingAttachments: quickAttachments
        )
        session.updatedAt = Date().timeIntervalSince1970
        sessions.insert(session, at: 0)
        sortSessions()
        activeSessionId = session.id
        store.saveSession(session)
        quickMessages.removeAll()
        quickAttachments.removeAll()
        quickError = nil
        clearQuickFollowUps()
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
