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
            expectEqual(store.saveSession(session), true, "saveSession reports success")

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

            let sessionURL = store.baseDir.appendingPathComponent("\(session.id.uuidString).json")
            let before = try Data(contentsOf: sessionURL)
            var changed = session
            changed.title = "不应该写进去"
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: store.baseDir.path)
            let failed = store.saveSession(changed)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.baseDir.path)
            expectEqual(failed, false, "unwritable session directory reports failure")
            expectEqual(try Data(contentsOf: sessionURL), before, "failed save leaves the session bytes unchanged")
            expectEqual(
                store.loadSessions().first { $0.id == session.id }?.title,
                "TCP 状态机分析",
                "failed save does not change the loaded title"
            )

            store.deleteSession(id: session.id)
            expectEqual(store.loadSessions().count, 0, "deleteSession removes file")
            expect(FileManager.default.fileExists(atPath: brokenURL.path), "deleteSession does not remove an unrelated json file")

            let now: TimeInterval = 1_800_000_000
            let active = AIChatSession(title: "Active")
            let recentDeleted = AIChatSession(title: "Recent Trash", deletedAt: now - 2 * 86400)
            let expiredDeleted = AIChatSession(title: "Expired Trash", deletedAt: now - 8 * 86400)
            let part = AISessionTrashHelper.partition([active, recentDeleted, expiredDeleted], now: now)
            expectEqual(part.active.map(\.title), ["Active"], "active sessions partitioned")
            expectEqual(part.trashed.map(\.title), ["Recent Trash"], "trashed sessions within 7 days")
            expectEqual(part.expired.map(\.title), ["Expired Trash"], "expired sessions over 7 days")
            expectEqual(AISessionTrashHelper.remainingDays(deletedAt: now - 2 * 86400, now: now), 5, "remaining days computed")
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

        try withTempDir { tmp in
            let secret = "file-secret-value"
            expectEqual(KeychainHelper.saveAPIKey(secret, storageDir: tmp), true, "fixture key file is written")
            let encURL = tmp.appendingPathComponent(".api_key.enc")
            let masterURL = tmp.appendingPathComponent(".api_key.key")
            let encBefore = try Data(contentsOf: encURL)
            let masterBefore = try Data(contentsOf: masterURL)

            let failing = MemoryGeminiSecretStore()
            failing.rejectWrites = true
            let kept = SecretStore.loadGeminiAPIKey(storageDir: tmp, keychain: failing)
            expectEqual(kept, secret, "a failed keychain write still returns the file key")
            expectEqual(try Data(contentsOf: encURL), encBefore, "failed keychain write keeps the encrypted file")
            expectEqual(try Data(contentsOf: masterURL), masterBefore, "failed keychain write keeps the master key")
            expectEqual(failing.value, nil, "a rejected write does not store a value")

            let store = MemoryGeminiSecretStore()
            let migrated = SecretStore.loadGeminiAPIKey(storageDir: tmp, keychain: store)
            expectEqual(migrated, secret, "read-back matches the file key")
            expectEqual(store.value, secret, "the fake keychain stores the same key")
            expectEqual(try Data(contentsOf: encURL), encBefore, "successful migration keeps the encrypted file")
            expectEqual(try Data(contentsOf: masterURL), masterBefore, "successful migration keeps the master key")

            let present = MemoryGeminiSecretStore()
            present.value = "keychain-secret-value"
            var fileReads = 0
            let loaded = SecretStore.loadGeminiAPIKey(storageDir: tmp, keychain: present) {
                fileReads += 1
                return "should-not-be-read"
            }
            expectEqual(loaded, "keychain-secret-value", "an existing keychain value is used")
            expectEqual(fileReads, 0, "an existing keychain value does not read the key files")
            expectEqual(try Data(contentsOf: encURL), encBefore, "skipping the files leaves them unchanged")
        }
        print("  [PASS] gemini_secret_store")

        try withTempDir { tmp in
            let keeper = tmp.appendingPathComponent("file_notes.json")
            try Data("{\"keep\":true}".utf8).write(to: keeper)
            expectEqual(KeychainHelper.saveAPIKey("matched-secret", storageDir: tmp), true, "matched fixture is written")
            let matched = MemoryGeminiSecretStore()
            matched.value = "matched-secret"
            expectEqual(SecretStore.retireGeminiKeyFiles(storageDir: tmp, keychain: matched), true, "matching read-back retires the key files")
            expect(!FileManager.default.fileExists(atPath: tmp.appendingPathComponent(".api_key.enc").path), "encrypted file is deleted")
            expect(!FileManager.default.fileExists(atPath: tmp.appendingPathComponent(".api_key.key").path), "master key file is deleted")
            expect(FileManager.default.fileExists(atPath: keeper.path), "retire does not delete other files")

            expectEqual(KeychainHelper.saveAPIKey("file-secret", storageDir: tmp), true, "mismatched fixture is written")
            let mismatched = MemoryGeminiSecretStore()
            mismatched.value = "other-secret"
            expectEqual(SecretStore.retireGeminiKeyFiles(storageDir: tmp, keychain: mismatched), false, "a mismatch does not retire the files")
            expect(FileManager.default.fileExists(atPath: tmp.appendingPathComponent(".api_key.enc").path), "mismatch keeps the encrypted file")
            expect(FileManager.default.fileExists(atPath: tmp.appendingPathComponent(".api_key.key").path), "mismatch keeps the master key")

            let absent = MemoryGeminiSecretStore()
            expectEqual(SecretStore.retireGeminiKeyFiles(storageDir: tmp, keychain: absent), false, "no keychain value does not retire the files")
            expect(FileManager.default.fileExists(atPath: tmp.appendingPathComponent(".api_key.enc").path), "missing keychain value keeps the encrypted file")
            expect(FileManager.default.fileExists(atPath: tmp.appendingPathComponent(".api_key.key").path), "missing keychain value keeps the master key")
        }
        print("  [PASS] gemini_key_file_retire")

        let legacySession = """
        {"id":"\(UUID().uuidString)","title":"无供应商","messages":[]}
        """
        let decodedSession = try JSONDecoder().decode(AIChatSession.self, from: Data(legacySession.utf8))
        expectEqual(decodedSession.provider, .gemini, "a session without provider stays Gemini")
        let legacyConfig = """
        {"defaultModelId":"gemini-3-flash-preview"}
        """
        let decodedConfig = try JSONDecoder().decode(AIConfig.self, from: Data(legacyConfig.utf8))
        expectEqual(decodedConfig.provider, .gemini, "a config without provider stays Gemini")
        expectEqual(decodedConfig.grokModelId, GrokTransport.defaultModelId, "missing grok model uses the current default")

        try withTempDir { tmp in
            let note = tmp.appendingPathComponent("note.txt")
            try Data("附件正文".utf8).write(to: note)
            let attachment = AIAttachment(path: note.path)
            let history = [
                AIMessage(role: .user, content: "第一问", attachments: [attachment]),
                AIMessage(role: .assistant, content: "第一答"),
                AIMessage(role: .user, content: "第二问")
            ]
            let transcript = GrokTransport.transcript(systemPrompt: "系统", history: history)
            expectEqual(transcript.map(\.role), ["system", "user", "assistant", "user"], "Grok sends the full history")
            expect(transcript[1].content.contains("附件正文"), "attachment text is mapped into the user message")
            expect(transcript[1].content.contains("第一问"), "the first user text is kept")
            expectEqual(transcript[2].content, "第一答", "the assistant turn is kept")
            expectEqual(transcript[3].content, "第二问", "the later user turn is kept")

            let token = "secret-token"
            let body = try GrokTransport.requestBody(model: "grok-custom-model", systemPrompt: "系统", history: history)
            let json = String(decoding: body, as: UTF8.self)
            expect(json.contains("grok-custom-model"), "the configured model id is sent")
            expect(json.contains("\"reasoning_effort\":\"medium\""), "Grok reasoning is separate from the request model")
            let listed = GrokTransport.chatModelIDs(from: Data("""
            {"data":[{"id":"grok-4.7"},{"id":"grok-imagine-image"},{"id":"grok-3"}]}
            """.utf8))
            expectEqual(listed, ["grok-4.7", "grok-3"], "chat models stay, image models are left out")
            let oldConfig = try JSONDecoder().decode(AIConfig.self, from: Data("{\"defaultModelId\":\"gemini-3-flash-preview\"}".utf8))
            expectEqual(oldConfig.grokThinkingLevel, .medium, "missing Grok thinking stays at its own default")
            expectEqual(oldConfig.thinkingLevel, .medium, "Gemini thinking is unchanged")
            expect(!json.contains("google_search"), "Gemini search tools are not sent to Grok")
            expect(!json.contains("web_search"), "Grok chat completions stay offline unless search is enabled")
            expect(!json.contains(token), "the API key is not in the request body")
            expect(!GrokTransport.chatCompletionsURL.absoluteString.contains(token), "the API key is not in the URL")
            expectEqual(GrokTransport.authorizationValue(token), "Bearer \(token)", "the key is sent as a bearer token")
            expect(!FileManager.default.fileExists(atPath: tmp.appendingPathComponent(".api_key.key").path), "Grok does not create an AES key file")
            expect(!FileManager.default.fileExists(atPath: tmp.appendingPathComponent(".api_key.enc").path), "Grok does not create an encrypted key file")
        }

        let lines = [
            "data: {\"choices\":[{\"delta\":{\"content\":\"一\"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\"二\"}}]}",
            "data: [DONE]",
            "data: {\"choices\":[{\"delta\":{\"content\":\"三\"}}]}"
        ]
        let finished = GrokTransport.collect(lines: lines)
        expectEqual(finished.text, "一二", "deltas accumulate until DONE")
        expectEqual(finished.stopped, false, "DONE is a normal end")
        expectEqual(finished.error, nil, "DONE is not an error")
        let stopped = GrokTransport.collect(lines: lines, stopAfterDeltas: 1)
        expectEqual(stopped.text, "一", "stopping keeps only the deltas already applied")
        expectEqual(stopped.stopped, true, "a stop is recorded")
        let failed = GrokTransport.collect(lines: [
            "data: {\"choices\":[{\"delta\":{\"content\":\"部分\"}}]}",
            "data: {\"error\":{\"message\":\"bad request\"}}"
        ])
        expectEqual(failed.text, "部分", "an error keeps text already received")
        expectEqual(failed.error, "bad request", "the SSE error message is kept")
        let httpError = GrokTransport.errorMessage(from: Data("{\"error\":{\"message\":\"bad request\"}}".utf8))
        expectEqual(httpError, "bad request", "an HTTP error body is parsed")
        expect(!httpError.contains("secret-token"), "the error text does not include an API key")
        print("  [PASS] grok_transport")
        try grokOAuth()
        streamTranscript()
    }

    private static func grokOAuth() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let fresh = GrokOAuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: now.timeIntervalSince1970 + 3600, accountLabel: "a@x.ai")
        let soon = GrokOAuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: now.timeIntervalSince1970 + 60, accountLabel: "a@x.ai")
        expectEqual(GrokOAuth.choose(session: fresh, apiKey: "xai-key", now: now), .subscription(accessToken: "access"), "a live login is used instead of the API key")
        expectEqual(GrokOAuth.choose(session: soon, apiKey: "xai-key", now: now), .refresh(soon), "a token inside the refresh window is not sent")
        expectEqual(GrokOAuth.choose(session: nil, apiKey: " xai-key ", now: now), .apiKey("xai-key"), "without a login the API key is used")
        expectEqual(GrokOAuth.choose(session: nil, apiKey: " ", now: now), .missing, "neither login nor key is a missing credential")

        let device = GrokOAuth.parseDeviceChallenge(Data("""
        {"device_code":"dev","user_code":"ABCD-EFGH","verification_uri":"https://auth.x.ai/device","verification_uri_complete":"https://auth.x.ai/device?user_code=ABCD-EFGH","expires_in":900,"interval":5}
        """.utf8))
        expectEqual(device?.userCode, "ABCD-EFGH", "the device code is shown to the user")
        expectEqual(device?.verificationURL.scheme, "https", "the login page must be https")
        expectEqual(GrokOAuth.parseDeviceChallenge(Data(#"{"device_code":"d","user_code":"C","verification_uri":"http://evil.test","expires_in":60}"#.utf8)), nil, "a non-https login page is rejected")

        let pending = GrokOAuth.parseTokenPoll(Data("{\"error\":\"authorization_pending\"}".utf8), statusCode: 400, now: now)
        expectEqual(pending, .pending, "waiting for the browser is not a failure")
        let approved = GrokOAuth.parseTokenPoll(Data("{\"access_token\":\"new-access\",\"refresh_token\":\"new-refresh\",\"expires_in\":3600}".utf8), statusCode: 200, now: now)
        guard case .approved(let session) = approved else {
            expect(false, "a token response becomes a session")
            return
        }
        expectEqual(session.accessToken, "new-access", "the access token is stored")
        expectEqual(session.expiresAt, now.timeIntervalSince1970 + 3600, "expiry is counted from now")
        let kept = GrokOAuth.parseTokenPoll(Data("{\"access_token\":\"rotated\",\"expires_in\":3600}".utf8), statusCode: 200, now: now, previous: fresh)
        guard case .approved(let rotated) = kept else {
            expect(false, "a refresh without a new refresh token keeps the old one")
            return
        }
        expectEqual(rotated.refreshToken, "refresh", "the previous refresh token is kept")
        let roundTrip = GrokOAuthSession.decode(session.encoded())
        expectEqual(roundTrip?.accessToken, "new-access", "the session survives keychain storage")

        let verifier = "verifier-value"
        let challenge = GrokOAuth.codeChallenge(verifier: verifier)
        expect(!challenge.contains("+"), "the PKCE challenge is base64url")
        expect(!challenge.contains("/"), "the PKCE challenge does not use standard base64")
        let authorize = GrokOAuth.browserAuthorizeURL(challenge: challenge, state: "state-1")
        expect(authorize?.absoluteString.contains("client_id=\(GrokOAuth.clientID)") == true, "the browser login uses the Grok CLI client")
        expect(authorize?.absoluteString.contains("redirect_uri=") == true, "the browser login returns to the local callback")
        let callback = URL(string: "http://127.0.0.1:56121/callback?code=abc&state=state-1")!
        expectEqual(GrokOAuth.callbackCode(url: callback, expectedState: "state-1"), "abc", "a matching callback yields the code")
        expectEqual(GrokOAuth.callbackCode(url: callback, expectedState: "other"), nil, "a mismatched state is ignored")

        let responses = try GrokTransport.responsesBody(model: "grok-4.7", systemPrompt: "系统", history: [AIMessage(role: .user, content: "你好")])
        let responsesJSON = String(decoding: responses, as: UTF8.self)
        expect(responsesJSON.contains("\"input\""), "subscription chat uses the responses input")
        expect(responsesJSON.contains("grok-4.7"), "the selected model is sent")
        expect(!responsesJSON.contains("web_search"), "Grok search stays off until the capsule is enabled")
        expect(!responsesJSON.contains("google_search"), "Grok does not use Gemini's search tool")
        let searching = try GrokTransport.responsesBody(model: "grok-4.7", systemPrompt: "系统", history: [AIMessage(role: .user, content: "你好")], webSearch: true)
        let searchingJSON = String(decoding: searching, as: UTF8.self)
        expect(searchingJSON.contains("\"type\":\"web_search\""), "enabled Grok search uses the web_search tool")
        expect(!searchingJSON.contains("google_search"), "enabled Grok search still does not use Gemini's tool")
        let imageURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("grok-shot-\(UUID().uuidString).png")
        let pdfURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("grok-note-\(UUID().uuidString).pdf")
        try Data("png".utf8).write(to: imageURL)
        try Data("%PDF".utf8).write(to: pdfURL)
        defer {
            try? FileManager.default.removeItem(at: imageURL)
            try? FileManager.default.removeItem(at: pdfURL)
        }
        let imageHistory = [AIMessage(role: .user, content: "看图", attachments: [AIAttachment(path: imageURL.path)])]
        let imageBody = try GrokTransport.responsesBody(model: "grok-4.7", systemPrompt: "", history: imageHistory)
        let imageJSON = String(decoding: imageBody, as: UTF8.self)
        expect(imageJSON.contains("input_image"), "Grok receives the image itself")
        expect(imageJSON.contains("data:image/png;base64,") || imageJSON.contains("data:image\\/png;base64,"), "the image is a data URL")
        expect(!imageJSON.contains("base64-chars"), "the image is not replaced by a size placeholder")
        let pdfHistory = [AIMessage(role: .user, content: "看文件", attachments: [AIAttachment(path: pdfURL.path)])]
        let pdfJSON = String(decoding: try GrokTransport.responsesBody(model: "grok-4.7", systemPrompt: "", history: pdfHistory), as: UTF8.self)
        expect(pdfJSON.contains("input_file"), "Grok receives the PDF itself")
        expect(pdfJSON.contains("data:application/pdf;base64,") || pdfJSON.contains("data:application\\/pdf;base64,"), "the PDF is a data URL")
        let cited = GrokTransport.outputText(from: Data(#"{"output_text":"[\"下一步\"]"}"#.utf8))
        expectEqual(GeminiResponseParser.parseFollowUpJSONArray(from: cited), ["下一步"], "a Grok follow-up answer parses as questions")
        expect(!responsesJSON.contains("new-access"), "the access token is not placed in the body")
        expect(GrokTransport.subscriptionResponsesURL.host == "cli-chat-proxy.grok.com", "subscription chat does not use the metered API host")
        expect(GrokTransport.subscriptionHeaders(accessToken: "new-access")["Authorization"] == "Bearer new-access", "the subscription token is a bearer token")
        expectEqual(GrokTransport.subscriptionHeaders(accessToken: "new-access")["x-grok-client-version"], "1.0.116", "the subscription proxy requires a current Grok CLI version")
        let outdated = GrokTransport.errorMessage(from: Data(#"{"error":"Your Grok CLI version (0.2.93) is outdated."}"#.utf8))
        expect(outdated.contains("outdated"), "a string error body is shown")

        var decoder = GrokEventDecoder()
        let completed = "data: {\"type\":\"response.completed\",\"response\":{\"citations\":[\"https://a.example/doc\"],\"usage\":{\"input_tokens\":20,\"output_tokens\":22}}}"
        expectEqual(decoder.feed(completed), .ignore, "a citation event is not answer text")
        expectEqual(decoder.pendingSources.map(\.url), ["https://a.example/doc"], "Grok citations become sources")
        expectEqual(decoder.pendingTokens, 42, "Grok usage is the token total")
        expectEqual(decoder.feed("event: response.output_text.delta"), .ignore, "the event name is remembered")
        expectEqual(decoder.feed("data: {\"type\":\"response.output_text.delta\",\"delta\":\"你好\"}"), .delta("你好"), "a responses delta is text")
        expectEqual(decoder.feed("data: {\"type\":\"response.reasoning_summary_text.delta\",\"delta\":\"思考\"}"), .reasoning("思考"), "a reasoning summary is kept out of the answer")
        expectEqual(decoder.feed("data: {\"type\":\"response.reasoning_text.delta\",\"delta\":\"原始\"}"), .ignore, "raw reasoning is not shown")
        expectEqual(GrokTransport.parseLine("data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"摘要\"}}]}"), .reasoning("摘要"), "chat reasoning stays separate from the answer")
        expectEqual(decoder.feed("data: [DONE]"), .done, "responses streams still end on DONE")
        let label = GrokOAuth.accountLabel(fromUserInfo: Data("{\"email\":\"a@x.ai\"}".utf8))
        expectEqual(label, "a@x.ai", "the signed-in email is the account label")
        let bundle = MemoryGeminiSecretStore()
        let gemini = MemoryGeminiSecretStore()
        let grokKey = MemoryGeminiSecretStore()
        let oauth = MemoryGeminiSecretStore()
        gemini.value = "gemini-key"
        grokKey.value = "xai-key"
        oauth.value = fresh.encoded()
        let migrated = SecretStore.loadLaunchSecrets(bundle: bundle, gemini: gemini, grokKey: grokKey, oauth: oauth)
        expectEqual(migrated.geminiAPIKey, "gemini-key", "the first launch copies the Gemini key into one item")
        expectEqual(migrated.grokOAuth?.accessToken, "access", "the first launch copies the Grok login into that item")
        expectEqual(gemini.reads, 1, "migration reads each old item once")
        gemini.reads = 0
        grokKey.reads = 0
        oauth.reads = 0
        let again = SecretStore.loadLaunchSecrets(bundle: bundle, gemini: gemini, grokKey: grokKey, oauth: oauth)
        expectEqual(again.grokAPIKey, "xai-key", "later launches use the bundled item")
        expectEqual(gemini.reads, 0, "later launches do not open the old Gemini item")
        expectEqual(grokKey.reads, 0, "later launches do not open the old Grok key")
        expectEqual(oauth.reads, 0, "later launches do not open the old Grok login")
        print("  [PASS] grok_oauth")
    }

    private static func streamTranscript() {
        let earlier = [
            AIMessage(role: .user, content: "第一问"),
            AIMessage(role: .assistant, content: "第一答"),
            AIMessage(role: .user, content: "继续")
        ]
        let handed = ConversationHandoff.outboundMessages(messages: earlier, summary: "已决定用方案 A", coveredCount: 2)
        expectEqual(handed.count, 2, "a summary replaces the covered turns and keeps the rest")
        expect(handed[0].content.contains("方案 A"), "the summary is what the next model receives")
        expectEqual(handed[1].content, "继续", "turns after the handoff stay intact")
        expectEqual(ConversationHandoff.outboundMessages(messages: earlier, summary: " ", coveredCount: 2).count, 3, "a blank summary sends the original turns")
        let oldSession = try? JSONDecoder().decode(AIChatSession.self, from: Data(#"{"id":"00000000-0000-0000-0000-000000000001","title":"旧"}"#.utf8))
        expectEqual(oldSession?.handoffSummary ?? "missing", "", "an old session has no handoff summary")

        let oldAssistant = UUID()
        let newAssistant = UUID()
        var messages = [
            AIMessage(role: .user, content: "第一问"),
            AIMessage(id: oldAssistant, role: .assistant, content: ""),
            AIMessage(role: .user, content: "第二问"),
            AIMessage(id: newAssistant, role: .assistant, content: "")
        ]
        expect(
            StreamTranscript.applyDelta(
                messages: &messages,
                assistantId: oldAssistant,
                generation: 1,
                currentGeneration: 1,
                thoughtDelta: "",
                textDelta: "旧回答"
            ),
            "current generation writes its own assistant"
        )
        expect(
            !StreamTranscript.applyDelta(
                messages: &messages,
                assistantId: oldAssistant,
                generation: 1,
                currentGeneration: 2,
                thoughtDelta: "",
                textDelta: "串流"
            ),
            "an older generation cannot write after the next send"
        )
        expectEqual(messages[1].content, "旧回答", "the first answer stays unchanged")
        expectEqual(messages[3].content, "", "the new answer is not appended to by the old stream")

        var failed = [
            AIMessage(role: .user, content: "只有这一问"),
            AIMessage(id: oldAssistant, role: .assistant, content: "", thinking: "")
        ]
        expect(StreamTranscript.settle(messages: &failed, assistantId: oldAssistant), "an errored turn is saved")
        expectEqual(failed.map(\.role), [.user], "error removes the empty assistant and leaves one user")

        var partial = [
            AIMessage(role: .user, content: "问题"),
            AIMessage(id: oldAssistant, role: .assistant, content: "已经写了", thinking: "")
        ]
        expect(StreamTranscript.settle(messages: &partial, assistantId: oldAssistant), "cancel saves a partial answer")
        expectEqual(partial.count, 2, "partial assistant text is kept")
        expectEqual(partial[1].content, "已经写了", "cancel does not erase generated text")

        expectEqual(StreamTranscript.shouldClearStreamHandle(generation: 1, currentGeneration: 2), false, "an old task cannot clear the new stream")
        expectEqual(StreamTranscript.shouldClearStreamHandle(generation: 2, currentGeneration: 2), true, "the current task can clear its own stream")
        print("  [PASS] stream_transcript")
    }
}

private final class MemoryGeminiSecretStore: GeminiSecretStoring {
    var value: String?
    var rejectWrites = false
    var reads = 0

    func read() -> String? {
        reads += 1
        return value
    }

    func write(_ secret: String) -> Bool {
        if rejectWrites { return false }
        value = secret
        return true
    }

    func delete() -> Bool {
        value = nil
        return true
    }
}
