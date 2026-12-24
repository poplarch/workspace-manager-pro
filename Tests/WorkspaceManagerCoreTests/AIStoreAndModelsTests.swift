import Foundation
import WorkspaceManagerCore

enum AIStoreAndModelsTests {
    static func run() throws {
        try withTempDir { tmp in
            let store = AISessionStore(sessionDir: tmp)

            // 1. AIConfig persistence & legacy system prompt detection
            var cfg = AIConfig()
            cfg.defaultModelId = "gemini-4-hydrogen"
            cfg.autoFollowUpEnabled = true
            cfg.quickChatHotkey = "Ctrl+Alt+Space"
            store.saveConfig(cfg)

            let loadedCfg = store.loadConfig()
            expectEqual(loadedCfg.defaultModelId, "gemini-4-hydrogen", "AIConfig modelId reload")
            expectEqual(loadedCfg.autoFollowUpEnabled, true, "AIConfig autoFollowUpEnabled reload")
            expect(AIConfig.legacyDefaultSystemPrompts.contains(AIConfig.legacyDefaultSystemPrompt), "legacy prompt tracked")
            expect(AIConfig.defaultSystemPrompt.contains("Mermaid"), "default prompt advertises Mermaid")
            expect(AIConfig.defaultSystemPrompt.contains("LaTeX"), "default prompt advertises LaTeX")

            // 2. AIChatSession persistence including followUpSuggestions & archive
            let msg1 = AIMessage(role: .user, content: "解释 TCP 状态机")
            let msg2 = AIMessage(role: .assistant, content: "核心状态如下...", thinking: "思考中", modelId: "gemini-4-hydrogen")
            let session = AIChatSession(
                title: "TCP 状态机分析",
                modelId: "gemini-4-hydrogen",
                isPinned: true,
                isArchived: false,
                messages: [msg1, msg2],
                followUpSuggestions: ["TIME_WAIT 为什么要等 2MSL?", "QUIC 如何简化状态机?"]
            )
            store.saveSession(session)

            let sessions = store.loadSessions()
            expectEqual(sessions.count, 1, "loadSessions count")
            expectEqual(sessions[0].title, "TCP 状态机分析", "session title reload")
            expectEqual(sessions[0].isPinned, true, "session pin reload")
            expectEqual(sessions[0].followUpSuggestions.count, 2, "followUpSuggestions persisted")
            expectEqual(sessions[0].followUpSuggestions[0], "TIME_WAIT 为什么要等 2MSL?", "followUpSuggestions[0]")

            // Backward-compatible JSON decode without followUpSuggestions/isArchived keys
            let legacyJSON = """
            {"id":"\(UUID().uuidString)","title":"旧会话","messages":[]}
            """
            let decodedLegacy = try JSONDecoder().decode(AIChatSession.self, from: Data(legacyJSON.utf8))
            expectEqual(decodedLegacy.followUpSuggestions, [], "legacy decode defaults followUpSuggestions to empty")
            expectEqual(decodedLegacy.isArchived, false, "legacy decode defaults isArchived to false")

            let brokenURL = store.baseDir.appendingPathComponent("\(UUID().uuidString).json")
            try Data("{not-json".utf8).write(to: brokenURL)
            let withBroken = store.loadSessions()
            expectEqual(withBroken.count, 1, "one corrupt session file does not drop the others")
            expectEqual(withBroken[0].id, session.id, "the readable session is the one returned")

            store.deleteSession(id: session.id)
            expectEqual(store.loadSessions().count, 0, "deleteSession removes file")
            expect(FileManager.default.fileExists(atPath: brokenURL.path), "deleteSession does not remove an unrelated json file")
            print("  [PASS] ai_session_store_and_models")
        }

        // 3. GeminiResponseParser
        expectEqual(GeminiResponseParser.cleanModelId("models/gemini-2.5-pro"), "gemini-2.5-pro", "strip models/ prefix")
        expectEqual(GeminiResponseParser.cleanModelId("gemini-4-hydrogen"), "gemini-4-hydrogen", "keep clean model id")

        let jsonArrayRaw = """
        ```json
        ["问题 A", "问题 B", "问题 C", "问题 D"]
        ```
        """
        expectEqual(
            GeminiResponseParser.parseFollowUpJSONArray(from: jsonArrayRaw),
            ["问题 A", "问题 B", "问题 C"],
            "parseFollowUpJSONArray caps at 3"
        )

        let numberedFallback = """
        1. 为什么会触发 TIME_WAIT？
        2. 如何调整内核参数？
        2. 如何调整内核参数？
        3. 与 CLOSE_WAIT 的区别？
        """
        expectEqual(
            GeminiResponseParser.parseFollowUpJSONArray(from: numberedFallback),
            ["为什么会触发 TIME_WAIT？", "如何调整内核参数？", "与 CLOSE_WAIT 的区别？"],
            "numbered fallback deduplicates and extracts 3"
        )
        print("  [PASS] gemini_response_parser")

        // 4. FollowUpInputHelper (smart replace vs append vs no-op)
        let suggestions = ["问题1", "问题2", "问题3"]
        expectEqual(
            FollowUpInputHelper.nextInputText(currentInput: "", suggestion: "问题1", availableSuggestions: suggestions),
            "问题1",
            "empty input inserts suggestion"
        )
        expectEqual(
            FollowUpInputHelper.nextInputText(currentInput: "问题1", suggestion: "问题1", availableSuggestions: suggestions),
            nil,
            "clicking same suggestion is no-op"
        )
        expectEqual(
            FollowUpInputHelper.nextInputText(currentInput: "问题1", suggestion: "问题2", availableSuggestions: suggestions),
            "问题2",
            "switching between suggestions replaces instead of stacking"
        )
        expectEqual(
            FollowUpInputHelper.nextInputText(currentInput: "结合日志分析：", suggestion: "问题2", availableSuggestions: suggestions),
            "结合日志分析：\n问题2",
            "user custom draft appends on newline"
        )
        print("  [PASS] follow_up_input_helper")

        // 5. Encrypted local API key storage (0600 permissions, zero Keychain prompt)
        try withTempDir { tmp in
            expectEqual(KeychainHelper.loadAPIKey(storageDir: tmp), "", "initial API key is empty")
            expectEqual(KeychainHelper.saveAPIKey("AIzaTestKey_123456", storageDir: tmp), true, "saveAPIKey succeeds")
            expectEqual(KeychainHelper.loadAPIKey(storageDir: tmp), "AIzaTestKey_123456", "loadAPIKey decrypts saved key")
            let attrs = try FileManager.default.attributesOfItem(atPath: tmp.appendingPathComponent(".api_key.enc").path)
            let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
            expectEqual(perms, 0o600, "encrypted key file has 0600 permissions")
            expectEqual(KeychainHelper.saveAPIKey("AIzaUpdated_999", storageDir: tmp), true, "overwrite API key succeeds")
            expectEqual(KeychainHelper.loadAPIKey(storageDir: tmp), "AIzaUpdated_999", "loadAPIKey returns updated key")
            expectEqual(KeychainHelper.saveAPIKey("   ", storageDir: tmp), true, "empty key deletes stored file")
            expectEqual(KeychainHelper.loadAPIKey(storageDir: tmp), "", "deleted API key loads empty")
        }
        print("  [PASS] encrypted_api_key_storage")
    }
}
