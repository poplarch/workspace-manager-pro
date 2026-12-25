import Foundation

public enum GrokSSELine: Equatable {
    case ignore
    case done
    case delta(String)
    case reasoning(String)
    case failed(String)
}

public enum GrokTransport {
    public static let chatCompletionsURL = URL(string: "https://api.x.ai/v1/chat/completions")!
    public static let apiResponsesURL = URL(string: "https://api.x.ai/v1/responses")!
    public static let subscriptionResponsesURL = URL(string: "https://cli-chat-proxy.grok.com/v1/responses")!
    public static let subscriptionModelsURL = URL(string: "https://cli-chat-proxy.grok.com/v1/models")!
    public static let defaultModelId = "grok-4.7"

    public struct TranscriptMessage: Equatable {
        public var role: String
        public var content: String
    }

    public static func authorizationValue(_ token: String) -> String {
        "Bearer \(token.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    public static func parseLine(_ line: String) -> GrokSSELine {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return .ignore }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload.isEmpty { return .ignore }
        if payload == "[DONE]" { return .done }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .ignore
        }
        if let message = errorMessage(in: obj) {
            return .failed(message)
        }
        guard let choices = obj["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any] else {
            return .ignore
        }
        if let content = delta["content"] as? String, !content.isEmpty {
            return .delta(content)
        }
        if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty {
            return .reasoning(reasoning)
        }
        return .ignore
    }

    public static func errorMessage(from body: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let message = errorMessage(in: obj) else {
            return ""
        }
        return message
    }

    public static func transcript(systemPrompt: String, history: [AIMessage]) -> [TranscriptMessage] {
        var messages: [TranscriptMessage] = []
        let system = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !system.isEmpty {
            messages.append(TranscriptMessage(role: "system", content: system))
        }
        for message in history {
            let role = message.role == .user ? "user" : "assistant"
            var content = ""
            for attachment in message.attachments {
                for part in FileContentExtractor.extractParts(for: attachment) {
                    switch part {
                    case .text(let text):
                        if !content.isEmpty { content += "\n" }
                        content += text
                    case .inlineData(let mime, let base64):
                        if !content.isEmpty { content += "\n" }
                        content += "[附件 \(mime) base64-chars=\(base64.count)]"
                    }
                }
            }
            if !message.content.isEmpty {
                if !content.isEmpty { content += "\n" }
                content += message.content
            }
            guard !content.isEmpty else { continue }
            messages.append(TranscriptMessage(role: role, content: content))
        }
        return messages
    }

    public enum ContentStyle {
        case chat
        case responses
    }

    public static func containsInlineFile(_ history: [AIMessage]) -> Bool {
        history.contains { message in
            message.attachments.contains { attachment in
                FileContentExtractor.extractParts(for: attachment).contains {
                    if case .inlineData = $0 { return true }
                    return false
                }
            }
        }
    }

    public static func wireMessages(
        systemPrompt: String,
        history: [AIMessage],
        style: ContentStyle
    ) -> [[String: Any]] {
        var messages: [[String: Any]] = []
        let system = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !system.isEmpty {
            messages.append(["role": "system", "content": system])
        }
        for message in history {
            let role = message.role == .user ? "user" : "assistant"
            let content = contentValue(for: message, style: style)
            if let text = content as? String, text.isEmpty { continue }
            if let parts = content as? [[String: Any]], parts.isEmpty { continue }
            messages.append(["role": role, "content": content])
        }
        return messages
    }

    public static func sources(in obj: [String: Any]) -> [AIGroundingSource] {
        var found: [AIGroundingSource] = []
        func add(url: String?, title: String?) {
            let clean = url?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard clean.hasPrefix("http://") || clean.hasPrefix("https://") else { return }
            guard !found.contains(where: { $0.url == clean }) else { return }
            let name = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            found.append(AIGroundingSource(title: name.isEmpty ? clean : name, url: clean))
        }
        if let citations = obj["citations"] as? [String] {
            citations.forEach { add(url: $0, title: nil) }
        }
        if let annotations = obj["annotations"] as? [[String: Any]] {
            for annotation in annotations {
                add(url: (annotation["url"] as? String) ?? (annotation["uri"] as? String), title: annotation["title"] as? String)
            }
        }
        if let annotation = obj["annotation"] as? [String: Any] {
            add(url: (annotation["url"] as? String) ?? (annotation["uri"] as? String), title: annotation["title"] as? String)
        }
        if let response = obj["response"] as? [String: Any] {
            for source in sources(in: response) { add(url: source.url, title: source.title) }
        }
        if let output = obj["output"] as? [[String: Any]] {
            for item in output {
                for source in sources(in: item) { add(url: source.url, title: source.title) }
                if let content = item["content"] as? [[String: Any]] {
                    for part in content {
                        for source in sources(in: part) { add(url: source.url, title: source.title) }
                    }
                }
            }
        }
        return found
    }

    public static func totalTokens(in obj: [String: Any]) -> Int? {
        if let usage = obj["usage"] as? [String: Any] {
            if let total = usage["total_tokens"] as? Int { return total }
            let input = (usage["input_tokens"] as? Int) ?? (usage["prompt_tokens"] as? Int) ?? 0
            let output = (usage["output_tokens"] as? Int) ?? (usage["completion_tokens"] as? Int) ?? 0
            if input + output > 0 { return input + output }
        }
        if let response = obj["response"] as? [String: Any] {
            return totalTokens(in: response)
        }
        return nil
    }

    public static func outputText(from body: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return "" }
        if let text = obj["output_text"] as? String { return text }
        var collected = ""
        if let output = obj["output"] as? [[String: Any]] {
            for item in output {
                if let text = item["text"] as? String { collected += text }
                if let content = item["content"] as? [[String: Any]] {
                    for part in content {
                        if let text = part["text"] as? String { collected += text }
                    }
                }
            }
        }
        if !collected.isEmpty { return collected }
        if let choices = obj["choices"] as? [[String: Any]],
           let message = choices.first?["message"] as? [String: Any],
           let text = message["content"] as? String {
            return text
        }
        return ""
    }

    public static func followUpBody(model: String, prompt: String) throws -> Data {
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = [
            "model": cleanModel.isEmpty ? defaultModelId : cleanModel,
            "stream": false,
            "reasoning": ["effort": "low"],
            "input": [["role": "user", "content": prompt]]
        ]
        return try JSONSerialization.data(withJSONObject: body)
    }

    private static func contentValue(for message: AIMessage, style: ContentStyle) -> Any {
        var texts: [String] = []
        var files: [(name: String, mime: String, base64: String)] = []
        for attachment in message.attachments {
            for part in FileContentExtractor.extractParts(for: attachment) {
                switch part {
                case .text(let text):
                    if !text.isEmpty { texts.append(text) }
                case .inlineData(let mime, let base64):
                    files.append((attachment.name, mime, base64))
                }
            }
        }
        if !message.content.isEmpty { texts.append(message.content) }
        let joined = texts.joined(separator: "\n")
        guard !files.isEmpty else { return joined }
        var parts: [[String: Any]] = []
        if !joined.isEmpty {
            switch style {
            case .chat:
                parts.append(["type": "text", "text": joined])
            case .responses:
                parts.append(["type": "input_text", "text": joined])
            }
        }
        for file in files {
            let dataURL = "data:\(file.mime);base64,\(file.base64)"
            if file.mime.hasPrefix("image/") {
                switch style {
                case .chat:
                    parts.append(["type": "image_url", "image_url": ["url": dataURL]])
                case .responses:
                    parts.append(["type": "input_image", "image_url": dataURL, "detail": "high"])
                }
            } else if style == .responses {
                parts.append([
                    "type": "input_file",
                    "filename": file.name,
                    "file_data": dataURL
                ])
            }
        }
        return parts
    }

    public static func requestBody(
        model: String,
        systemPrompt: String,
        history: [AIMessage],
        reasoning: ThinkingLevel = .medium
    ) throws -> Data {
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let messages = wireMessages(systemPrompt: systemPrompt, history: history, style: .chat)
        let body: [String: Any] = [
            "model": cleanModel.isEmpty ? defaultModelId : cleanModel,
            "stream": true,
            "stream_options": ["include_usage": true],
            "reasoning_effort": reasoning.rawValue,
            "messages": messages
        ]
        return try JSONSerialization.data(withJSONObject: body)
    }

    public static func responsesBody(
        model: String,
        systemPrompt: String,
        history: [AIMessage],
        reasoning: ThinkingLevel = .medium,
        webSearch: Bool = false
    ) throws -> Data {
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = wireMessages(systemPrompt: systemPrompt, history: history, style: .responses)
        var body: [String: Any] = [
            "model": cleanModel.isEmpty ? defaultModelId : cleanModel,
            "stream": true,
            "reasoning": ["effort": reasoning.rawValue],
            "input": input
        ]
        if webSearch {
            body["tools"] = [["type": "web_search"]]
        }
        return try JSONSerialization.data(withJSONObject: body)
    }

    public static func subscriptionHeaders(accessToken: String) -> [String: String] {
        [
            "Authorization": authorizationValue(accessToken),
            "Content-Type": "application/json",
            "Accept": "text/event-stream",
            "X-XAI-Token-Auth": "xai-grok-cli",
            "x-grok-client-identifier": "grok-shell",
            "x-grok-client-version": "1.0.116"
        ]
    }

    public static func chatModelIDs(from body: Data) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let rows = root["data"] as? [[String: Any]] else {
            return []
        }
        var ids: [String] = []
        for row in rows {
            guard let id = (row["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else { continue }
            let lower = id.lowercased()
            if lower.contains("imagine") || lower.contains("image") || lower.contains("video") || lower.contains("tts") || lower.contains("embedding") {
                continue
            }
            if !ids.contains(id) { ids.append(id) }
        }
        return ids
    }

    public static func collect(lines: [String], stopAfterDeltas: Int? = nil) -> (text: String, stopped: Bool, error: String?) {
        var text = ""
        var deltas = 0
        for line in lines {
            switch parseLine(line) {
            case .ignore:
                continue
            case .done:
                return (text, false, nil)
            case .failed(let message):
                return (text, false, message)
            case .reasoning:
                continue
            case .delta(let chunk):
                deltas += 1
                text += chunk
                if let stopAfterDeltas, deltas >= stopAfterDeltas {
                    return (text, true, nil)
                }
            }
        }
        return (text, false, nil)
    }

    private static func errorMessage(in obj: [String: Any]) -> String? {
        if let text = obj["error"] as? String {
            let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return message.isEmpty ? nil : message
        }
        guard let err = obj["error"] as? [String: Any] else { return nil }
        let message = (err["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return message.isEmpty ? nil : message
    }
}

public struct GrokEventDecoder: Equatable {
    public var eventName: String = ""
    public var pendingTokens: Int?
    public var pendingSources: [AIGroundingSource] = []

    public init() {}

    public mutating func feed(_ line: String) -> GrokSSELine {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            eventName = ""
            return .ignore
        }
        if trimmed.hasPrefix("event:") {
            eventName = trimmed.dropFirst(6).trimmingCharacters(in: .whitespaces)
            return .ignore
        }
        guard trimmed.hasPrefix("data:") else { return .ignore }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload.isEmpty { return .ignore }
        if payload == "[DONE]" { return .done }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .ignore
        }
        if let message = Self.errorText(in: obj) {
            return .failed(message)
        }
        let sources = GrokTransport.sources(in: obj)
        if !sources.isEmpty { pendingSources = sources }
        if let tokens = GrokTransport.totalTokens(in: obj) { pendingTokens = tokens }
        let type = (obj["type"] as? String) ?? eventName
        if type == "response.reasoning_summary_text.delta" || type.contains("reasoning_summary_text.delta") {
            guard let text = obj["delta"] as? String, !text.isEmpty else { return .ignore }
            return .reasoning(text)
        }
        if type.contains("reasoning") { return .ignore }
        if type == "response.output_text.delta" || type.contains("output_text.delta") {
            guard let text = obj["delta"] as? String, !text.isEmpty else { return .ignore }
            return .delta(text)
        }
        return GrokTransport.parseLine(line)
    }

    private static func errorText(in obj: [String: Any]) -> String? {
        if let err = obj["error"] as? [String: Any] {
            let message = (err["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return message.isEmpty ? nil : message
        }
        if (obj["type"] as? String) == "error" {
            let message = (obj["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return message.isEmpty ? nil : message
        }
        return nil
    }
}
