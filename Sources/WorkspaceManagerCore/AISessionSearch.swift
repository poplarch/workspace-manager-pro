import Foundation

public struct AISessionSearchHit: Identifiable, Equatable {
    public let id: UUID
    public let session: AIChatSession
    public let titleMatched: Bool
    public let matchedMessageId: UUID?
    public let snippet: String?
    public let matchCount: Int

    public init(
        session: AIChatSession,
        titleMatched: Bool,
        matchedMessageId: UUID?,
        snippet: String?,
        matchCount: Int
    ) {
        self.id = session.id
        self.session = session
        self.titleMatched = titleMatched
        self.matchedMessageId = matchedMessageId
        self.snippet = snippet
        self.matchCount = matchCount
    }
}

public struct AISessionMessageMatch: Identifiable, Equatable {
    public let id: String
    public let messageId: UUID
    public let occurrenceIndexInMessage: Int

    public init(messageId: UUID, occurrenceIndexInMessage: Int) {
        self.id = "\(messageId.uuidString)-\(occurrenceIndexInMessage)"
        self.messageId = messageId
        self.occurrenceIndexInMessage = occurrenceIndexInMessage
    }
}

public enum AISessionSearchHelper {
    public static func searchSessions(
        _ sessions: [AIChatSession],
        query rawQuery: String,
        limit: Int = 40
    ) -> [AISessionSearchHit] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            return Array(sessions.prefix(limit)).map {
                AISessionSearchHit(
                    session: $0,
                    titleMatched: false,
                    matchedMessageId: nil,
                    snippet: nil,
                    matchCount: 0
                )
            }
        }

        var hits: [AISessionSearchHit] = []
        for session in sessions {
            let titleMatched = session.title.localizedCaseInsensitiveContains(query)
            var count = titleMatched ? 1 : 0
            var bestMsgId: UUID?
            var bestSnippet: String?

            // Search newest messages first so the snippet reflects the most recent match
            for msg in session.messages.reversed() {
                let cCount = occurrenceCount(of: query, in: msg.content)
                if cCount > 0 {
                    count += cCount
                    if bestMsgId == nil {
                        bestMsgId = msg.id
                        bestSnippet = makeSnippet(from: msg.content, query: query)
                    }
                } else {
                    for att in msg.attachments where att.name.localizedCaseInsensitiveContains(query) {
                        count += 1
                        if bestMsgId == nil {
                            bestMsgId = msg.id
                            bestSnippet = "附件：\(att.name)"
                        }
                    }
                }
            }

            if bestSnippet == nil {
                for att in session.pendingAttachments where att.name.localizedCaseInsensitiveContains(query) {
                    count += 1
                    if bestSnippet == nil {
                        bestSnippet = "待发送附件：\(att.name)"
                    }
                }
            }

            guard titleMatched || count > 0 else { continue }
            hits.append(AISessionSearchHit(
                session: session,
                titleMatched: titleMatched,
                matchedMessageId: bestMsgId,
                snippet: bestSnippet,
                matchCount: count
            ))
        }

        hits.sort { a, b in
            if a.titleMatched != b.titleMatched { return a.titleMatched }
            if a.session.isArchived != b.session.isArchived { return !a.session.isArchived }
            if a.matchCount != b.matchCount { return a.matchCount > b.matchCount }
            return a.session.updatedAt > b.session.updatedAt
        }
        return Array(hits.prefix(limit))
    }

    public static func findMessageMatches(
        in messages: [AIMessage],
        query rawQuery: String
    ) -> [AISessionMessageMatch] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        var matches: [AISessionMessageMatch] = []
        for msg in messages {
            let count = occurrenceCount(of: query, in: msg.content)
            guard count > 0 else { continue }
            for idx in 0..<count {
                matches.append(AISessionMessageMatch(messageId: msg.id, occurrenceIndexInMessage: idx))
            }
        }
        return matches
    }

    public static func occurrenceCount(of query: String, in text: String) -> Int {
        guard !query.isEmpty, !text.isEmpty else { return 0 }
        var count = 0
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<text.endIndex) {
            count += 1
            searchStart = range.upperBound
        }
        return count
    }

    public static func makeSnippet(from text: String, query: String, maxLength: Int = 92) -> String {
        let singleLine = text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
        guard !singleLine.isEmpty else { return "" }
        guard let matchRange = singleLine.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else {
            return String(singleLine.prefix(maxLength))
        }

        let matchOffset = singleLine.distance(from: singleLine.startIndex, to: matchRange.lowerBound)
        let lead = min(24, matchOffset)
        let startIdx = singleLine.index(matchRange.lowerBound, offsetBy: -lead)
        let remaining = singleLine.distance(from: startIdx, to: singleLine.endIndex)
        let take = min(maxLength, remaining)
        let endIdx = singleLine.index(startIdx, offsetBy: take)

        var snippet = String(singleLine[startIdx..<endIdx])
        if startIdx > singleLine.startIndex {
            snippet = "…" + snippet
        }
        if endIdx < singleLine.endIndex {
            snippet += "…"
        }
        return snippet
    }
}
