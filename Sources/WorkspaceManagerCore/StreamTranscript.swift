import Foundation

/// Applies one streaming reply without writing into a newer turn.
public enum StreamTranscript {
    @discardableResult
    public static func applyDelta(
        messages: inout [AIMessage],
        assistantId: UUID,
        generation: Int,
        currentGeneration: Int,
        thoughtDelta: String,
        textDelta: String
    ) -> Bool {
        guard generation == currentGeneration else { return false }
        guard let idx = messages.firstIndex(where: { $0.id == assistantId && $0.role == .assistant }) else { return false }
        if !thoughtDelta.isEmpty {
            messages[idx].thinking += thoughtDelta
        }
        if !textDelta.isEmpty {
            messages[idx].content += textDelta
        }
        return true
    }

    /// Removes this assistant bubble when it is still empty. Returns whether the session should be saved.
    @discardableResult
    public static func settle(
        messages: inout [AIMessage],
        assistantId: UUID
    ) -> Bool {
        guard let idx = messages.firstIndex(where: { $0.id == assistantId && $0.role == .assistant }) else {
            return false
        }
        if messages[idx].content.isEmpty && messages[idx].thinking.isEmpty {
            messages.remove(at: idx)
        }
        return true
    }

    public static func shouldClearStreamHandle(generation: Int, currentGeneration: Int) -> Bool {
        generation == currentGeneration
    }
}

public enum ConversationHandoff {
    public static func outboundMessages(messages: [AIMessage], summary: String, coveredCount: Int) -> [AIMessage] {
        let clean = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let covered = min(max(0, coveredCount), messages.count)
        guard !clean.isEmpty, covered > 0 else { return messages }
        let brief = AIMessage(
            role: .user,
            content: "以下是此前对话的摘要，请据此继续，不要复述摘要本身：\n\(clean)"
        )
        return [brief] + Array(messages.dropFirst(covered))
    }

    public static func plainTranscript(_ messages: [AIMessage]) -> String {
        messages.compactMap { message in
            let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let who = message.role == .user ? "用户" : "助手"
            return "\(who)：\(text)"
        }.joined(separator: "\n\n")
    }
}
