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
