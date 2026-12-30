import Foundation
import WorkspaceManagerCore

enum GeminiClientError: LocalizedError {
    case missingAPIKey
    case invalidURL
    case httpError(Int, String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "请先在「设置 → AI 与模型」中配置 Google Gemini API Key。"
        case .invalidURL:
            return "Gemini API 地址格式无效，请检查设置中的 Base URL。"
        case .httpError(let code, let body):
            return "API 请求失败 (HTTP \(code))：\(body)"
        case .invalidResponse:
            return "未能解析 Gemini API 返回的数据。"
        }
    }
}

enum GeminiClient {
    private static func normalizedBaseURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "https://generativelanguage.googleapis.com" : trimmed
        return base.hasSuffix("/") ? String(base.dropLast()) : base
    }

    static func makeSession(proxyURL: String, timeoutSeconds: Int) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        let timeout = TimeInterval(max(15, min(600, timeoutSeconds)))
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = max(timeout * 2, 300)

        let rawProxy = proxyURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawProxy.isEmpty {
            let normalized = rawProxy.contains("://") ? rawProxy : "http://\(rawProxy)"
            if let url = URL(string: normalized), let host = url.host, !host.isEmpty {
                let scheme = (url.scheme ?? "http").lowercased()
                let port = url.port ?? (scheme.hasPrefix("socks") ? 1080 : 7890)
                if scheme.hasPrefix("socks") {
                    cfg.connectionProxyDictionary = [
                        kCFNetworkProxiesSOCKSEnable as String: 1,
                        kCFNetworkProxiesSOCKSProxy as String: host,
                        kCFNetworkProxiesSOCKSPort as String: port
                    ]
                } else {
                    cfg.connectionProxyDictionary = [
                        kCFNetworkProxiesHTTPEnable as String: 1,
                        kCFNetworkProxiesHTTPProxy as String: host,
                        kCFNetworkProxiesHTTPPort as String: port,
                        kCFNetworkProxiesHTTPSEnable as String: 1,
                        kCFNetworkProxiesHTTPSProxy as String: host,
                        kCFNetworkProxiesHTTPSPort as String: port
                    ]
                }
            }
        }
        return URLSession(configuration: cfg)
    }

    static func fetchAvailableModels(
        apiKey: String,
        baseURL: String,
        proxyURL: String = "",
        timeoutSeconds: Int = 30
    ) async throws -> [(id: String, displayName: String)] {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw GeminiClientError.missingAPIKey }

        let base = normalizedBaseURL(baseURL)
        guard var comps = URLComponents(string: "\(base)/v1beta/models") else {
            throw GeminiClientError.invalidURL
        }
        comps.queryItems = [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "pageSize", value: "100")
        ]
        guard let url = comps.url else { throw GeminiClientError.invalidURL }

        var req = URLRequest(url: url)
        req.timeoutInterval = TimeInterval(max(15, min(120, timeoutSeconds)))
        let session = makeSession(proxyURL: proxyURL, timeoutSeconds: timeoutSeconds)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw GeminiClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let msg = extractAPIErrorMessage(from: data) ?? String(data: data, encoding: .utf8) ?? ""
            throw GeminiClientError.httpError(http.statusCode, msg)
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = root["models"] as? [[String: Any]] else {
            throw GeminiClientError.invalidResponse
        }

        var result: [(id: String, displayName: String)] = []
        for m in models {
            guard let fullName = m["name"] as? String else { continue }
            let methods = m["supportedGenerationMethods"] as? [String] ?? []
            guard methods.contains("generateContent") else { continue }
            let id = fullName.hasPrefix("models/") ? String(fullName.dropFirst(7)) : fullName
            let lower = id.lowercased()
            guard lower.contains("gemini") else { continue }
            if lower.contains("gemini-1.") || lower.contains("gemini-2.") { continue }
            let display = (m["displayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            result.append((id: id, displayName: (display?.isEmpty == false ? display! : id)))
        }
        return result
    }

    static func streamGenerateContent(
        apiKey: String,
        baseURL: String,
        proxyURL: String = "",
        timeoutSeconds: Int = 120,
        modelId: String,
        thinkingLevel: ThinkingLevel,
        webSearchEnabled: Bool = false,
        systemPrompt: String,
        historyMessages: [AIMessage],
        onDelta: @escaping @MainActor (_ thinkingDelta: String, _ textDelta: String, _ totalTokens: Int?, _ sources: [AIGroundingSource]) -> Void
    ) async throws {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw GeminiClientError.missingAPIKey }

        let base = normalizedBaseURL(baseURL)
        let cleanModel = modelId.hasPrefix("models/") ? String(modelId.dropFirst(7)) : modelId
        guard var comps = URLComponents(string: "\(base)/v1beta/models/\(cleanModel):streamGenerateContent") else {
            throw GeminiClientError.invalidURL
        }
        comps.queryItems = [
            URLQueryItem(name: "alt", value: "sse"),
            URLQueryItem(name: "key", value: key)
        ]
        guard let url = comps.url else { throw GeminiClientError.invalidURL }

        var contents: [[String: Any]] = []
        for msg in historyMessages {
            let role = msg.role == .user ? "user" : "model"
            var parts: [[String: Any]] = []
            for att in msg.attachments {
                for extracted in FileContentExtractor.extractParts(for: att) {
                    switch extracted {
                    case .text(let t):
                        parts.append(["text": t])
                    case .inlineData(let mime, let b64):
                        parts.append([
                            "inlineData": [
                                "mimeType": mime,
                                "data": b64
                            ]
                        ])
                    }
                }
            }
            if !msg.content.isEmpty {
                parts.append(["text": msg.content])
            }
            if !parts.isEmpty {
                contents.append(["role": role, "parts": parts])
            }
        }

        var genConfig: [String: Any] = [:]
        let lowerModel = cleanModel.lowercased()
        if lowerModel.contains("gemini-3") || lowerModel.contains("gemini-4") {
            genConfig["thinkingConfig"] = [
                "includeThoughts": true,
                "thinkingLevel": thinkingLevel.geminiThinkingLevel
            ]
        } else if lowerModel.contains("2.5") || lowerModel.contains("thinking") {
            genConfig["thinkingConfig"] = [
                "includeThoughts": true,
                "thinkingBudget": thinkingLevel.geminiThinkingBudget
            ]
        }

        var body: [String: Any] = [
            "contents": contents
        ]
        if !genConfig.isEmpty {
            body["generationConfig"] = genConfig
        }
        if webSearchEnabled {
            body["tools"] = [["google_search": [:]]]
        }
        let sysTrimmed = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sysTrimmed.isEmpty {
            body["systemInstruction"] = [
                "parts": [["text": sysTrimmed]]
            ]
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = TimeInterval(max(15, min(600, timeoutSeconds)))
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let session = makeSession(proxyURL: proxyURL, timeoutSeconds: timeoutSeconds)
        let (bytes, resp) = try await session.bytes(for: req)
        guard let http = resp as? HTTPURLResponse else { throw GeminiClientError.invalidResponse }

        if !(200..<300).contains(http.statusCode) {
            var errData = Data()
            for try await b in bytes {
                errData.append(b)
                if errData.count > 16_384 { break }
            }
            let msg = extractAPIErrorMessage(from: errData) ?? String(data: errData, encoding: .utf8) ?? ""
            throw GeminiClientError.httpError(http.statusCode, msg)
        }

        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let jsonStr = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if jsonStr.isEmpty || jsonStr == "[DONE]" { continue }
            guard let jsonData = jsonStr.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                continue
            }

            var thinkingChunk = ""
            var textChunk = ""
            var sourcesChunk: [AIGroundingSource] = []
            if let candidates = obj["candidates"] as? [[String: Any]],
               let first = candidates.first {
                if let content = first["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]] {
                    for p in parts {
                        guard let text = p["text"] as? String, !text.isEmpty else { continue }
                        let isThought = (p["thought"] as? Bool) == true
                        if isThought {
                            thinkingChunk += text
                        } else {
                            textChunk += text
                        }
                    }
                }
                if let grounding = first["groundingMetadata"] as? [String: Any],
                   let chunks = grounding["groundingChunks"] as? [[String: Any]] {
                    for ch in chunks {
                        if let web = ch["web"] as? [String: Any],
                           let uri = web["uri"] as? String, !uri.isEmpty {
                            let title = (web["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                            sourcesChunk.append(AIGroundingSource(title: (title?.isEmpty == false ? title! : uri), url: uri))
                        }
                    }
                }
            }

            var totalTokens: Int?
            if let usage = obj["usageMetadata"] as? [String: Any],
               let total = usage["totalTokenCount"] as? Int {
                totalTokens = total
            }

            if !thinkingChunk.isEmpty || !textChunk.isEmpty || totalTokens != nil || !sourcesChunk.isEmpty {
                await onDelta(thinkingChunk, textChunk, totalTokens, sourcesChunk)
            }
        }
    }

    private static func extractAPIErrorMessage(from data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let err = obj["error"] as? [String: Any],
              let msg = err["message"] as? String else {
            return nil
        }
        return msg
    }

    static func generateFollowUpQuestions(
        apiKey: String,
        baseURL: String,
        proxyURL: String,
        timeoutSeconds: Int,
        modelId: String,
        userPrompt: String,
        assistantReply: String
    ) async -> [String] {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !assistantReply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        let base = normalizedBaseURL(baseURL)
        let cleanModel = modelId.hasPrefix("models/") ? String(modelId.dropFirst(7)) : modelId
        guard var comps = URLComponents(string: "\(base)/v1beta/models/\(cleanModel):streamGenerateContent") else {
            return []
        }
        comps.queryItems = [
            URLQueryItem(name: "alt", value: "sse"),
            URLQueryItem(name: "key", value: key)
        ]
        guard let url = comps.url else { return [] }

        let prompt = """
        根据以下对话，站在用户视角预测下一步最可能继续追问的 3 个简短具体问题（每条不超过 22 个字，直接输出 JSON 字符串数组，例如 ["问题1", "问题2", "问题3"]，不要输出任何其他解释）：

        用户问题：\(String(userPrompt.prefix(400)))

        AI 回复摘要：\(String(assistantReply.prefix(1500)))
        """

        var genConfig: [String: Any] = [
            "temperature": 0.4
        ]
        let lowerModel = cleanModel.lowercased()
        if lowerModel.contains("gemini-3") || lowerModel.contains("gemini-4") {
            genConfig["thinkingConfig"] = [
                "includeThoughts": false,
                "thinkingLevel": "low"
            ]
        } else if lowerModel.contains("2.5") || lowerModel.contains("thinking") {
            genConfig["thinkingConfig"] = [
                "includeThoughts": false,
                "thinkingBudget": lowerModel.contains("pro") ? 128 : 0
            ]
        }

        let body: [String: Any] = [
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": prompt]]
                ]
            ],
            "generationConfig": genConfig
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else { return [] }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = bodyData
        let reqTimeout = TimeInterval(min(30, max(12, timeoutSeconds)))
        req.timeoutInterval = reqTimeout

        let session = makeSession(proxyURL: proxyURL, timeoutSeconds: Int(reqTimeout))
        do {
            let (bytes, resp) = try await session.bytes(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return []
            }
            var rawText = ""
            for try await line in bytes.lines {
                try Task.checkCancellation()
                guard line.hasPrefix("data:") else { continue }
                let jsonStr = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if jsonStr.isEmpty || jsonStr == "[DONE]" { continue }
                guard let jsonData = jsonStr.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                      let candidates = obj["candidates"] as? [[String: Any]],
                      let content = candidates.first?["content"] as? [String: Any],
                      let parts = content["parts"] as? [[String: Any]] else {
                    continue
                }
                for part in parts {
                    if (part["thought"] as? Bool) == true { continue }
                    if let t = part["text"] as? String {
                        rawText += t
                    }
                }
            }
            return GeminiResponseParser.parseFollowUpJSONArray(from: rawText)
        } catch {
            return []
        }
    }

    static func testProxyConnectivity(
        proxyURL: String,
        targetURLString: String = "https://www.google.com",
        timeoutSeconds: Int = 10
    ) async throws -> (statusCode: Int, latencyMs: Int) {
        guard let url = URL(string: targetURLString) else {
            throw NSError(domain: "ProxyTest", code: -1, userInfo: [NSLocalizedDescriptionKey: "测试地址无效"])
        }
        let clamped = max(5, min(30, timeoutSeconds))
        let session = makeSession(proxyURL: proxyURL, timeoutSeconds: clamped)
        defer { session.finishTasksAndInvalidate() }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: TimeInterval(clamped))
        req.httpMethod = "HEAD"
        let start = Date()
        do {
            let (_, response) = try await session.data(for: req)
            let ms = Int((Date().timeIntervalSince(start) * 1000).rounded())
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...399).contains(code) else {
                throw NSError(domain: "ProxyTest", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"])
            }
            return (code, max(1, ms))
        } catch {
            // Some proxies reject HEAD; retry once with GET before reporting failure.
            var getReq = req
            getReq.httpMethod = "GET"
            let (_, response) = try await session.data(for: getReq)
            let ms = Int((Date().timeIntervalSince(start) * 1000).rounded())
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...399).contains(code) else {
                throw NSError(domain: "ProxyTest", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"])
            }
            return (code, max(1, ms))
        }
    }
}
