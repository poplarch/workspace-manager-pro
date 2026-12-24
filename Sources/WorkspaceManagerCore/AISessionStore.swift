import Foundation

public final class AISessionStore {
    public let baseDir: URL
    public let configURL: URL

    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return enc
    }()

    private let decoder = JSONDecoder()

    public init(sessionDir: URL) {
        self.baseDir = sessionDir.appendingPathComponent("ai_sessions", isDirectory: true)
        self.configURL = baseDir.appendingPathComponent("ai_config.json")
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
    }

    public func loadConfig() -> AIConfig {
        guard let data = try? Data(contentsOf: configURL),
              let cfg = try? decoder.decode(AIConfig.self, from: data) else {
            return AIConfig()
        }
        return cfg
    }

    public func saveConfig(_ config: AIConfig) {
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        if let data = try? encoder.encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    public func loadSessions() -> [AIChatSession] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: baseDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var sessions: [AIChatSession] = []
        for url in files where url.pathExtension.lowercased() == "json" && url.lastPathComponent != "ai_config.json" {
            if let data = try? Data(contentsOf: url),
               let session = try? decoder.decode(AIChatSession.self, from: data) {
                sessions.append(session)
            }
        }
        return sessions.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            return a.updatedAt > b.updatedAt
        }
    }

    /// Writes one session file. Returns false without changing an existing file when the write fails.
    @discardableResult
    public func saveSession(_ session: AIChatSession) -> Bool {
        let url = baseDir.appendingPathComponent("\(session.id.uuidString).json")
        guard let data = try? encoder.encode(session) else { return false }
        do {
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    public func deleteSession(id: UUID) {
        let url = baseDir.appendingPathComponent("\(id.uuidString).json")
        try? FileManager.default.removeItem(at: url)
    }
}
