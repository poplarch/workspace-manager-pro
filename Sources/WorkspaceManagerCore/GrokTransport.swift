import Foundation

public enum GrokSSELine: Equatable {
    case ignore
    case done
    case delta(String)
    case failed(String)
}

public enum GrokTransport {
    public static let chatCompletionsURL = URL(string: "https://api.x.ai/v1/chat/completions")!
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
              let delta = choices.first?["delta"] as? [String: Any],
              let content = delta["content"] as? String,
              !content.isEmpty else {
            return .ignore
        }
        return .delta(content)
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

    public static func requestBody(
        model: String,
        systemPrompt: String,
        history: [AIMessage],
        reasoning: ThinkingLevel = .medium
    ) throws -> Data {
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let messages = transcript(systemPrompt: systemPrompt, history: history).map {
            ["role": $0.role, "content": $0.content]
        }
        let body: [String: Any] = [
            "model": cleanModel.isEmpty ? defaultModelId : cleanModel,
            "stream": true,
            "reasoning_effort": reasoning.rawValue,
            "messages": messages
        ]
        return try JSONSerialization.data(withJSONObject: body)
    }

    public static func responsesBody(
        model: String,
        systemPrompt: String,
        history: [AIMessage],
        reasoning: ThinkingLevel = .medium
    ) throws -> Data {
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = transcript(systemPrompt: systemPrompt, history: history).map {
            ["role": $0.role, "content": $0.content]
        }
        let body: [String: Any] = [
            "model": cleanModel.isEmpty ? defaultModelId : cleanModel,
            "stream": true,
            "reasoning": ["effort": reasoning.rawValue],
            "input": input
        ]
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
        let type = (obj["type"] as? String) ?? eventName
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
