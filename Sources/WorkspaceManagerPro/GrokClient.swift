import Foundation
import WorkspaceManagerCore

enum GrokClientError: LocalizedError {
    case missingAPIKey
    case invalidURL
    case httpError(Int, String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "请先用 Grok 账号登录，或在「设置 → AI 与模型」中填写 API Key。"
        case .invalidURL:
            return "Grok API 地址无效。"
        case .httpError(let code, let body):
            return "API 请求失败 (HTTP \(code))：\(body)"
        case .invalidResponse:
            return "未能解析 Grok API 返回的数据。"
        }
    }
}

enum GrokChatRoute {
    case apiKey(String)
    case subscription(String)
}

enum GrokClient {
    static func streamChat(
        apiKey: String,
        proxyURL: String = "",
        timeoutSeconds: Int = 120,
        modelId: String,
        thinkingLevel: ThinkingLevel,
        systemPrompt: String,
        historyMessages: [AIMessage],
        webSearchEnabled: Bool = false,
        onDelta: @escaping @MainActor (_ thinkingDelta: String, _ textDelta: String, _ totalTokens: Int?, _ sources: [AIGroundingSource]) -> Void
    ) async throws {
        try await streamChat(
            route: .apiKey(apiKey),
            proxyURL: proxyURL,
            timeoutSeconds: timeoutSeconds,
            modelId: modelId,
            thinkingLevel: thinkingLevel,
            systemPrompt: systemPrompt,
            historyMessages: historyMessages,
            webSearchEnabled: webSearchEnabled,
            onDelta: onDelta
        )
    }

    static func streamChat(
        route: GrokChatRoute,
        proxyURL: String = "",
        timeoutSeconds: Int = 120,
        modelId: String,
        thinkingLevel: ThinkingLevel,
        systemPrompt: String,
        historyMessages: [AIMessage],
        webSearchEnabled: Bool = false,
        onDelta: @escaping @MainActor (_ thinkingDelta: String, _ textDelta: String, _ totalTokens: Int?, _ sources: [AIGroundingSource]) -> Void
    ) async throws {
        let prepared = try preparedRequest(
            route: route,
            modelId: modelId,
            thinkingLevel: thinkingLevel,
            systemPrompt: systemPrompt,
            historyMessages: historyMessages,
            webSearchEnabled: webSearchEnabled,
            timeoutSeconds: timeoutSeconds
        )
        let session = GeminiClient.makeSession(proxyURL: proxyURL, timeoutSeconds: timeoutSeconds)
        let (bytes, response) = try await session.bytes(for: prepared)
        guard let http = response as? HTTPURLResponse else { throw GrokClientError.invalidResponse }
        if !(200..<300).contains(http.statusCode) {
            var errData = Data()
            for try await byte in bytes {
                errData.append(byte)
                if errData.count > 16_384 { break }
            }
            let message = GrokTransport.errorMessage(from: errData)
            throw GrokClientError.httpError(http.statusCode, message)
        }

        var decoder = GrokEventDecoder()
        for try await line in bytes.lines {
            try Task.checkCancellation()
            switch decoder.feed(line) {
            case .ignore:
                await flushPending(decoder: &decoder, onDelta: onDelta)
            case .done:
                await flushPending(decoder: &decoder, onDelta: onDelta)
                return
            case .failed(let message):
                throw GrokClientError.httpError(http.statusCode, message)
            case .reasoning(let text):
                let side = takePending(decoder: &decoder)
                await onDelta(text, "", side.tokens, side.sources)
            case .delta(let text):
                let side = takePending(decoder: &decoder)
                await onDelta("", text, side.tokens, side.sources)
            }
        }
        await flushPending(decoder: &decoder, onDelta: onDelta)
    }

    private static func takePending(decoder: inout GrokEventDecoder) -> (tokens: Int?, sources: [AIGroundingSource]) {
        let side = (decoder.pendingTokens, decoder.pendingSources)
        decoder.pendingTokens = nil
        decoder.pendingSources = []
        return side
    }

    private static func flushPending(
        decoder: inout GrokEventDecoder,
        onDelta: @escaping @MainActor (String, String, Int?, [AIGroundingSource]) -> Void
    ) async {
        let side = takePending(decoder: &decoder)
        guard side.tokens != nil || !side.sources.isEmpty else { return }
        await onDelta("", "", side.tokens, side.sources)
    }

    static func generateFollowUpQuestions(
        route: GrokChatRoute,
        proxyURL: String,
        timeoutSeconds: Int,
        modelId: String,
        userPrompt: String,
        assistantReply: String
    ) async -> [String] {
        let reply = assistantReply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else { return [] }
        let prompt = """
        根据以下对话，站在用户视角预测下一步最可能继续追问的 3 个简短具体问题（每条不超过 22 个字，直接输出 JSON 字符串数组，例如 ["问题1", "问题2", "问题3"]，不要输出任何其他解释）：

        用户问题：\(String(userPrompt.prefix(400)))

        AI 回复摘要：\(String(reply.prefix(1500)))
        """
        do {
            let body = try GrokTransport.followUpBody(model: modelId, prompt: prompt)
            var request: URLRequest
            switch route {
            case .apiKey(let apiKey):
                let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty else { return [] }
                request = URLRequest(url: GrokTransport.apiResponsesURL)
                request.setValue(GrokTransport.authorizationValue(key), forHTTPHeaderField: "Authorization")
            case .subscription(let accessToken):
                let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !token.isEmpty else { return [] }
                request = URLRequest(url: GrokTransport.subscriptionResponsesURL)
                for (field, value) in GrokTransport.subscriptionHeaders(accessToken: token) {
                    request.setValue(value, forHTTPHeaderField: field)
                }
            }
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let limit = TimeInterval(min(30, max(12, timeoutSeconds)))
            request.timeoutInterval = limit
            request.httpBody = body
            let session = GeminiClient.makeSession(proxyURL: proxyURL, timeoutSeconds: Int(limit))
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return [] }
            return GeminiResponseParser.parseFollowUpJSONArray(from: GrokTransport.outputText(from: data))
        } catch {
            return []
        }
    }

    static func fetchModels(
        apiKey: String,
        proxyURL: String,
        timeoutSeconds: Int
    ) async throws -> [String] {
        try await fetchModels(route: .apiKey(apiKey), proxyURL: proxyURL, timeoutSeconds: timeoutSeconds)
    }

    static func fetchModels(
        route: GrokChatRoute,
        proxyURL: String,
        timeoutSeconds: Int
    ) async throws -> [String] {
        let request = try modelsRequest(route: route, timeoutSeconds: timeoutSeconds)
        let session = GeminiClient.makeSession(proxyURL: proxyURL, timeoutSeconds: timeoutSeconds)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GrokClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw GrokClientError.httpError(http.statusCode, GrokTransport.errorMessage(from: data))
        }
        let ids = GrokTransport.chatModelIDs(from: data)
        guard !ids.isEmpty else { throw GrokClientError.invalidResponse }
        return ids
    }

    private static func modelsRequest(
        route: GrokChatRoute,
        timeoutSeconds: Int
    ) throws -> URLRequest {
        switch route {
        case .apiKey(let apiKey):
            let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { throw GrokClientError.missingAPIKey }
            guard let url = URL(string: "https://api.x.ai/v1/models") else { throw GrokClientError.invalidURL }
            var request = URLRequest(url: url)
            request.setValue(GrokTransport.authorizationValue(key), forHTTPHeaderField: "Authorization")
            request.timeoutInterval = TimeInterval(max(15, min(120, timeoutSeconds)))
            return request
        case .subscription(let accessToken):
            let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { throw GrokClientError.missingAPIKey }
            var request = URLRequest(url: GrokTransport.subscriptionModelsURL)
            request.timeoutInterval = TimeInterval(max(15, min(120, timeoutSeconds)))
            for (field, value) in GrokTransport.subscriptionHeaders(accessToken: token) {
                request.setValue(value, forHTTPHeaderField: field)
            }
            return request
        }
    }

    private static func preparedRequest(
        route: GrokChatRoute,
        modelId: String,
        thinkingLevel: ThinkingLevel,
        systemPrompt: String,
        historyMessages: [AIMessage],
        webSearchEnabled: Bool,
        timeoutSeconds: Int
    ) throws -> URLRequest {
        switch route {
        case .apiKey(let apiKey):
            let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { throw GrokClientError.missingAPIKey }
            if webSearchEnabled || GrokTransport.containsInlineFile(historyMessages) {
                var request = URLRequest(url: GrokTransport.apiResponsesURL)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                request.setValue(GrokTransport.authorizationValue(key), forHTTPHeaderField: "Authorization")
                request.timeoutInterval = TimeInterval(max(15, min(600, timeoutSeconds)))
                request.httpBody = try GrokTransport.responsesBody(
                    model: modelId,
                    systemPrompt: systemPrompt,
                    history: historyMessages,
                    reasoning: thinkingLevel,
                    webSearch: true
                )
                return request
            }
            var request = URLRequest(url: GrokTransport.chatCompletionsURL)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(GrokTransport.authorizationValue(key), forHTTPHeaderField: "Authorization")
            request.timeoutInterval = TimeInterval(max(15, min(600, timeoutSeconds)))
            request.httpBody = try GrokTransport.requestBody(
                model: modelId,
                systemPrompt: systemPrompt,
                history: historyMessages,
                reasoning: thinkingLevel
            )
            return request
        case .subscription(let accessToken):
            let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { throw GrokClientError.missingAPIKey }
            var request = URLRequest(url: GrokTransport.subscriptionResponsesURL)
            request.httpMethod = "POST"
            request.timeoutInterval = TimeInterval(max(15, min(600, timeoutSeconds)))
            for (field, value) in GrokTransport.subscriptionHeaders(accessToken: token) {
                request.setValue(value, forHTTPHeaderField: field)
            }
            request.httpBody = try GrokTransport.responsesBody(
                model: modelId,
                systemPrompt: systemPrompt,
                history: historyMessages,
                reasoning: thinkingLevel,
                webSearch: webSearchEnabled
            )
            return request
        }
    }
}
