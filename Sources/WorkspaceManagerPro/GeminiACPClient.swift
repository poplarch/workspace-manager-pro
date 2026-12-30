import Foundation
import WorkspaceManagerCore

enum GeminiACPClientError: LocalizedError {
    case executableNotFound(configured: String)
    case authRequired(String)
    case quotaExceeded(String)
    case sessionNotFound
    case cancelled
    case message(String)

    var errorDescription: String? {
        switch self {
        case .executableNotFound(let configured):
            if configured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "未找到 ACP 可执行文件（agy）。请先安装 Antigravity CLI，或在「设置 → AI 与模型」中自定义路径。"
            }
            return "未找到指定的 ACP 可执行文件：\(configured)。请检查设置中的路径配置。"
        case .authRequired(let detail):
            return detail.isEmpty ? "ACP 尚未登录 Google 账号，请先在终端执行 `agy acp --login`。" : detail
        case .quotaExceeded(let detail):
            return detail.isEmpty ? "Google AI 订阅额度已达上限，请稍后再试。" : detail
        case .sessionNotFound:
            return "ACP 会话已失效。"
        case .cancelled:
            return "已取消。"
        case .message(let text):
            return text
        }
    }
}

struct ACPHandshakeResult: Sendable {
    let serverName: String
    let serverVersion: String
    let protocolVersion: Int
    let executablePath: String
    let sessionInfo: ACPSessionInfo?
}

private struct ACPProcessFingerprint: Equatable {
    let executablePath: String
    let arguments: [String]
    let environment: [String: String]
}

actor GeminiACPClient {
    static let shared = GeminiACPClient()

    private struct StreamHandler {
        let onDelta: @MainActor (_ thoughtDelta: String, _ textDelta: String) -> Void
    }

    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?
    private var stderrHandle: FileHandle?
    private var stdoutTask: Task<Void, Never>?
    private var stderrTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?

    private var fingerprint: ACPProcessFingerprint?
    private var serverInfo: ACPServerInfo?
    private var parser = ACPMessageParser()
    private var nextRequestId = 1
    private var pendingRequests: [Int: CheckedContinuation<[String: Any], Error>] = [:]
    private var streamHandlers: [String: StreamHandler] = [:]
    private var sessionKeyToACPSessionId: [String: String] = [:]
    private var appliedModelBySession: [String: String] = [:]
    private var appliedThinkingBySession: [String: String] = [:]
    private var activePromptCount = 0
    private var lastIdleTimeoutSeconds = 900
    private var stderrLines: [String] = []
    private var startTask: Task<ACPServerInfo, Error>?
    private var sessionGeneration = 0

    func testConnection(config: ACPAgentConfig, proxyURL: String, cwd: String = NSHomeDirectory()) async throws -> ACPHandshakeResult {
        guard let resolvedPath = ACPConfigParser.resolveExecutablePath(configured: config.executablePath) else {
            throw GeminiACPClientError.executableNotFound(configured: config.executablePath)
        }
        let targetFP = makeFingerprint(executablePath: resolvedPath, config: config, proxyURL: proxyURL)
        let info = try await ensureRunning(fingerprint: targetFP, idleTimeoutSeconds: config.idleTimeoutSeconds)
        let sessionInfo = try? await probeSessionInfo(cwd: cwd)
        return ACPHandshakeResult(
            serverName: info.name,
            serverVersion: info.version,
            protocolVersion: info.protocolVersion,
            executablePath: resolvedPath,
            sessionInfo: sessionInfo
        )
    }

    func fetchModels(config: ACPAgentConfig, proxyURL: String, cwd: String = NSHomeDirectory()) async throws -> ACPSessionInfo {
        guard let resolvedPath = ACPConfigParser.resolveExecutablePath(configured: config.executablePath) else {
            throw GeminiACPClientError.executableNotFound(configured: config.executablePath)
        }
        let targetFP = makeFingerprint(executablePath: resolvedPath, config: config, proxyURL: proxyURL)
        _ = try await ensureRunning(fingerprint: targetFP, idleTimeoutSeconds: config.idleTimeoutSeconds)
        return try await probeSessionInfo(cwd: cwd)
    }

    private func probeSessionInfo(cwd: String) async throws -> ACPSessionInfo {
        let resp = try await sendRequest(builder: { id in
            try ACPRequestBuilder.newSession(id: id, cwd: cwd)
        })
        if let err = ACPPayloadParser.parseError(resp) {
            throw mapACPError(code: err.code, message: err.message)
        }
        guard let parsed = ACPPayloadParser.parseNewSessionResult(resp) else {
            throw GeminiACPClientError.message("未能解析 ACP 模型列表。")
        }
        return parsed
    }

    func streamPrompt(
        config: ACPAgentConfig,
        proxyURL: String,
        sessionKey: String,
        existingACPSessionId: String?,
        cwd: String,
        modelId: String? = nil,
        thinkingLevel: ThinkingLevel? = nil,
        text: String,
        attachmentPaths: [String],
        onSessionCreated: @escaping @MainActor (ACPSessionInfo) -> Void,
        onDelta: @escaping @MainActor (_ thoughtDelta: String, _ textDelta: String) -> Void
    ) async throws {
        guard let resolvedPath = ACPConfigParser.resolveExecutablePath(configured: config.executablePath) else {
            throw GeminiACPClientError.executableNotFound(configured: config.executablePath)
        }
        let targetFP = makeFingerprint(executablePath: resolvedPath, config: config, proxyURL: proxyURL)
        _ = try await ensureRunning(fingerprint: targetFP, idleTimeoutSeconds: config.idleTimeoutSeconds)

        cancelIdleTimer()
        activePromptCount += 1
        defer {
            activePromptCount = max(0, activePromptCount - 1)
            scheduleIdleTimerIfNeeded()
        }

        let acpSessionId: String
        if let existing = existingACPSessionId, !existing.isEmpty {
            acpSessionId = existing
        } else {
            let info = try await probeSessionInfo(cwd: cwd)
            acpSessionId = info.sessionId
            if let currentModel = info.currentConfigModelId {
                appliedModelBySession[acpSessionId] = currentModel
            }
            if let currentThink = info.currentThoughtLevel {
                appliedThinkingBySession[acpSessionId] = currentThink
            }
            await onSessionCreated(info)
        }

        if let desiredModel = modelId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !desiredModel.isEmpty,
           appliedModelBySession[acpSessionId] != desiredModel {
            let resp = try? await sendRequest(builder: { id in
                try ACPRequestBuilder.setConfigOption(id: id, sessionId: acpSessionId, configId: "model", value: desiredModel)
            })
            if let resp, ACPPayloadParser.parseError(resp) == nil {
                appliedModelBySession[acpSessionId] = desiredModel
            }
        }

        if let desiredThink = thinkingLevel?.acpValue,
           appliedThinkingBySession[acpSessionId] != desiredThink {
            let resp = try? await sendRequest(builder: { id in
                try ACPRequestBuilder.setConfigOption(id: id, sessionId: acpSessionId, configId: "thought_level", value: desiredThink)
            })
            if let resp, ACPPayloadParser.parseError(resp) == nil {
                appliedThinkingBySession[acpSessionId] = desiredThink
            }
        }

        sessionKeyToACPSessionId[sessionKey] = acpSessionId
        streamHandlers[acpSessionId] = StreamHandler(onDelta: onDelta)
        defer {
            streamHandlers.removeValue(forKey: acpSessionId)
            sessionKeyToACPSessionId.removeValue(forKey: sessionKey)
        }

        do {
            let resp = try await withTaskCancellationHandler {
                try await sendRequest(builder: { id in
                    try ACPRequestBuilder.prompt(
                        id: id,
                        sessionId: acpSessionId,
                        text: text,
                        attachmentPaths: attachmentPaths
                    )
                })
            } onCancel: {
                Task { await self.cancel(sessionKey: sessionKey) }
            }
            if Task.isCancelled {
                throw CancellationError()
            }
            if let err = ACPPayloadParser.parseError(resp) {
                throw mapACPError(code: err.code, message: err.message)
            }
        } catch let err as GeminiACPClientError {
            if case .cancelled = err {
                throw CancellationError()
            }
            throw err
        }
    }

    func cancel(sessionKey: String) async {
        guard let acpSessionId = sessionKeyToACPSessionId[sessionKey] else { return }
        if let payload = try? ACPRequestBuilder.cancel(sessionId: acpSessionId) {
            writeRaw(payload)
        }
    }

    func shutdown() async {
        cancelIdleTimer()
        sessionGeneration += 1
        startTask?.cancel()
        startTask = nil
        terminateCurrentProcess(error: GeminiACPClientError.cancelled)
    }

    nonisolated func shutdownBlocking(timeoutSeconds: TimeInterval = 1.0) {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            await Self.shared.shutdown()
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + timeoutSeconds)
    }

    // MARK: - Process Lifecycle

    private func makeFingerprint(
        executablePath: String,
        config: ACPAgentConfig,
        proxyURL: String
    ) -> ACPProcessFingerprint {
        let args = ACPConfigParser.effectiveArguments(from: config)
        var env = ProcessInfo.processInfo.environment
        let existingPath = env["PATH"] ?? ""
        let prefix = "/opt/homebrew/bin:/usr/local/bin"
        if existingPath.isEmpty {
            env["PATH"] = "\(prefix):/usr/bin:/bin"
        } else if !existingPath.contains("/opt/homebrew/bin") {
            env["PATH"] = "\(prefix):\(existingPath)"
        }
        let trimmedProxy = proxyURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedProxy.isEmpty {
            let normalized = trimmedProxy.contains("://") ? trimmedProxy : "http://\(trimmedProxy)"
            if env["HTTP_PROXY"] == nil { env["HTTP_PROXY"] = normalized }
            if env["HTTPS_PROXY"] == nil { env["HTTPS_PROXY"] = normalized }
            if env["http_proxy"] == nil { env["http_proxy"] = normalized }
            if env["https_proxy"] == nil { env["https_proxy"] = normalized }
        }
        for (k, v) in ACPConfigParser.parsedEnvironment(from: config.environmentText) {
            env[k] = v
        }
        return ACPProcessFingerprint(executablePath: executablePath, arguments: args, environment: env)
    }

    private func ensureRunning(
        fingerprint targetFP: ACPProcessFingerprint,
        idleTimeoutSeconds: Int
    ) async throws -> ACPServerInfo {
        lastIdleTimeoutSeconds = max(60, min(3600, idleTimeoutSeconds))
        if let proc = process, proc.isRunning, fingerprint == targetFP, let info = serverInfo {
            cancelIdleTimer()
            return info
        }
        if let existingStart = startTask, fingerprint == targetFP {
            return try await existingStart.value
        }
        if process != nil && activePromptCount == 0 {
            terminateCurrentProcess(error: GeminiACPClientError.cancelled)
        } else if let proc = process, proc.isRunning, fingerprint != targetFP, activePromptCount > 0 {
            throw GeminiACPClientError.message("当前仍有正在生成的 ACP 对话，请先停止后再应用新配置。")
        }

        let gen = sessionGeneration + 1
        sessionGeneration = gen
        fingerprint = targetFP
        let task = Task<ACPServerInfo, Error> {
            try await self.spawnAndInitialize(fingerprint: targetFP, generation: gen)
        }
        startTask = task
        do {
            let info = try await task.value
            if sessionGeneration == gen {
                startTask = nil
                scheduleIdleTimerIfNeeded()
            }
            return info
        } catch {
            if sessionGeneration == gen {
                startTask = nil
                terminateCurrentProcess(error: error)
            }
            throw error
        }
    }

    private func spawnAndInitialize(
        fingerprint targetFP: ACPProcessFingerprint,
        generation gen: Int
    ) async throws -> ACPServerInfo {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: targetFP.executablePath)
        proc.arguments = targetFP.arguments
        proc.environment = targetFP.environment

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        parser = ACPMessageParser()
        stderrLines.removeAll()

        let (stdoutStream, stdoutContinuation) = AsyncStream<Data>.makeStream()
        let (stderrStream, stderrContinuation) = AsyncStream<Data>.makeStream()

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                stdoutContinuation.finish()
            } else {
                stdoutContinuation.yield(data)
            }
        }
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                stderrContinuation.finish()
            } else {
                stderrContinuation.yield(data)
            }
        }

        proc.terminationHandler = { [weak self] terminated in
            stdoutContinuation.finish()
            stderrContinuation.finish()
            Task { await self?.handleTermination(status: terminated.terminationStatus, generation: gen) }
        }

        do {
            try proc.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            stdoutContinuation.finish()
            stderrContinuation.finish()
            throw GeminiACPClientError.message("启动 ACP 进程失败：\(error.localizedDescription)")
        }

        process = proc
        stdinHandle = inPipe.fileHandleForWriting
        stdoutHandle = outPipe.fileHandleForReading
        stderrHandle = errPipe.fileHandleForReading

        stdoutTask = Task { [weak self] in
            for await chunk in stdoutStream {
                await self?.handleStdoutChunk(chunk, generation: gen)
            }
        }
        stderrTask = Task { [weak self] in
            for await chunk in stderrStream {
                await self?.handleStderrChunk(chunk, generation: gen)
            }
        }

        let resp = try await sendRequest(builder: { id in
            try ACPRequestBuilder.initialize(id: id)
        })
        if let err = ACPPayloadParser.parseError(resp) {
            throw mapACPError(code: err.code, message: err.message)
        }
        guard let info = ACPPayloadParser.parseInitializeResult(resp) else {
            throw GeminiACPClientError.message("ACP initialize 握手返回格式无效。")
        }
        serverInfo = info
        return info
    }

    private func sendRequest(builder: (Int) throws -> Data) async throws -> [String: Any] {
        let id = nextRequestId
        nextRequestId += 1
        let data = try builder(id)
        return try await withCheckedThrowingContinuation { continuation in
            pendingRequests[id] = continuation
            if !writeRaw(data) {
                pendingRequests.removeValue(forKey: id)
                continuation.resume(throwing: GeminiACPClientError.message("ACP 进程写入失败，请重试。"))
            }
        }
    }

    @discardableResult
    private func writeRaw(_ data: Data) -> Bool {
        guard let handle = stdinHandle else { return false }
        do {
            try handle.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }

    private func handleStdoutChunk(_ data: Data, generation gen: Int) async {
        guard sessionGeneration == gen else { return }
        let messages = parser.append(data)
        for msg in messages {
            guard let json = msg.jsonObject else { continue }
            if msg.isResponse, let id = msg.id {
                if let cont = pendingRequests.removeValue(forKey: id) {
                    cont.resume(returning: json)
                }
            } else if msg.isNotification {
                if let chunk = ACPPayloadParser.parseSessionUpdate(json),
                   let handler = streamHandlers[chunk.sessionId] {
                    await handler.onDelta(chunk.thoughtDelta, chunk.textDelta)
                }
            } else if msg.isRequest, let id = msg.id, let method = msg.method {
                // Safe default: never auto-approve edits, deletes, or shell execution.
                if method == "session/request_permission" {
                    if let resp = try? ACPRequestBuilder.permissionCancelledResponse(id: id) {
                        writeRaw(resp)
                    }
                } else if let resp = try? ACPRequestBuilder.methodNotFoundResponse(id: id, method: method) {
                    writeRaw(resp)
                }
            }
        }
    }

    private func handleStderrChunk(_ data: Data, generation gen: Int) {
        guard sessionGeneration == gen,
              let text = String(data: data, encoding: .utf8) else { return }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        stderrLines.append(contentsOf: lines)
        if stderrLines.count > 20 {
            stderrLines.removeFirst(stderrLines.count - 20)
        }
    }

    private func handleTermination(status: Int32, generation gen: Int) {
        guard sessionGeneration == gen else { return }
        let tail = stderrLines.suffix(3).joined(separator: " | ")
        let msg = tail.isEmpty ? "ACP 进程已退出（代码 \(status)）。" : "ACP 进程已退出（代码 \(status)）：\(tail)"
        let classified = mapACPError(code: nil, message: msg)
        cleanupHandles()
        failPendingRequests(with: classified)
    }

    private func terminateCurrentProcess(error: Error) {
        let proc = process
        cleanupHandles()
        if let proc = proc, proc.isRunning {
            proc.terminate()
        }
        failPendingRequests(with: error)
    }

    private func cleanupHandles() {
        stdoutHandle?.readabilityHandler = nil
        stderrHandle?.readabilityHandler = nil
        try? stdinHandle?.close()
        stdinHandle = nil
        stdoutHandle = nil
        stderrHandle = nil
        stdoutTask?.cancel()
        stdoutTask = nil
        stderrTask?.cancel()
        stderrTask = nil
        process = nil
        serverInfo = nil
        fingerprint = nil
        appliedModelBySession.removeAll()
        appliedThinkingBySession.removeAll()
    }

    private func failPendingRequests(with error: Error) {
        let pending = pendingRequests
        pendingRequests.removeAll()
        for (_, cont) in pending {
            cont.resume(throwing: error)
        }
    }

    private func scheduleIdleTimerIfNeeded() {
        cancelIdleTimer()
        guard process != nil, activePromptCount == 0 else { return }
        let seconds = max(60, min(3600, lastIdleTimeoutSeconds))
        idleTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            } catch {
                return
            }
            await self?.reclaimIfIdle()
        }
    }

    private func reclaimIfIdle() {
        guard activePromptCount == 0, process != nil else { return }
        sessionGeneration += 1
        terminateCurrentProcess(error: GeminiACPClientError.cancelled)
    }

    private func cancelIdleTimer() {
        idleTask?.cancel()
        idleTask = nil
    }

    private func mapACPError(code: Int?, message: String) -> GeminiACPClientError {
        switch ACPErrorClassifier.classify(code: code, message: message) {
        case .executableNotFound:
            return .executableNotFound(configured: fingerprint?.executablePath ?? "")
        case .authRequired:
            return .authRequired(message)
        case .quotaExceeded:
            return .quotaExceeded(message)
        case .sessionNotFound:
            return .sessionNotFound
        case .processTerminated, .protocolError:
            return .message(message)
        }
    }
}
