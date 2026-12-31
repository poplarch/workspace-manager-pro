import Foundation
import WorkspaceManagerCore

enum ACPProtocolTests {
    static func run() throws {
        try testBackwardCompatibleDecoding()
        testArgumentsAndEnvironmentParsing()
        testExecutableResolution()
        testFramingAndNoiseSkipping()
        testPayloadParsing()
        testErrorClassification()
        try testRequestBuilders()
        testBootstrapContextFormatter()
        testAlertPolicy()
        testToolStatusAndTimeoutPolicy()
        try testStdioEndToEndMockSession()
    }

    private static func testBackwardCompatibleDecoding() throws {
        let oldConfigJSON = #"{"baseURL":"https://generativelanguage.googleapis.com","provider":"gemini"}"#
        let cfg = try JSONDecoder().decode(AIConfig.self, from: Data(oldConfigJSON.utf8))
        expectEqual(cfg.geminiConnectionMode, .acp, "legacy AIConfig defaults to ACP mode")
        expect(cfg.acpConfig.sandboxEnabled, "legacy AIConfig defaults sandbox enabled")
        expectEqual(cfg.acpConfig.idleTimeoutSeconds, 900, "legacy AIConfig defaults 15m idle timeout")
        expectEqual(cfg.acpConfig.argumentsText, "acp\n--stdio", "legacy AIConfig defaults acp stdio args")
        expectEqual(cfg.acpModelId, "", "legacy AIConfig defaults acpModelId empty")
        expectEqual(cfg.cachedACPModels.count, 0, "legacy AIConfig defaults cachedACPModels empty")
        expectEqual(cfg.acpTierName, "", "legacy AIConfig defaults acpTierName empty")
        expectEqual(ThinkingLevel.low.acpValue, "low", "ThinkingLevel.low maps to low")
        expectEqual(ThinkingLevel.medium.acpValue, "medium", "ThinkingLevel.medium maps to medium")
        expectEqual(ThinkingLevel.high.acpValue, "high", "ThinkingLevel.high maps to high")
        expectEqual(ThinkingLevel.xhigh.acpValue, "xhigh", "ThinkingLevel.xhigh maps to xhigh")
        expectEqual(ThinkingLevel.xhigh.displayName, "极高", "ThinkingLevel.xhigh display name")
        expectEqual(ThinkingLevel.xhigh.clamped(to: [.low, .medium, .high]), .high, "xhigh clamps down to high")
        expectEqual(ThinkingLevel.high.clamped(to: [.low, .medium, .high, .xhigh]), .high, "high stays high when supported")
        let oldModelJSON = #"{"id":"gemini-4-carbon","name":"Gemini Carbon"}"#
        let oldModel = try JSONDecoder().decode(ACPModelOption.self, from: Data(oldModelJSON.utf8))
        expectEqual(oldModel.supportedThinkingLevels, [.low, .medium, .high], "legacy ACPModelOption defaults to standard levels")

        let sid = UUID()
        let oldSessionJSON = #"{"id":"\#(sid.uuidString)","title":"旧会话"}"#
        let session = try JSONDecoder().decode(AIChatSession.self, from: Data(oldSessionJSON.utf8))
        expect(session.acpSessionId == nil, "legacy AIChatSession defaults acpSessionId to nil")

        let clampedJSON = #"{"idleTimeoutSeconds":5}"#
        let clamped = try JSONDecoder().decode(ACPAgentConfig.self, from: Data(clampedJSON.utf8))
        expectEqual(clamped.idleTimeoutSeconds, 60, "idle timeout clamped to minimum 60s")
        print("  [PASS] acp_backward_compatible_decoding")
    }

    private static func testArgumentsAndEnvironmentParsing() {
        let args = ACPConfigParser.parsedArguments(from: """
          acp

          --add-dir
          /Users/demo/project
        """)
        expectEqual(args, ["acp", "--add-dir", "/Users/demo/project"], "parsed args trim and skip blanks")

        var config = ACPAgentConfig.defaultAGY
        config.sandboxEnabled = true
        let eff = ACPConfigParser.effectiveArguments(from: config, addDirs: ["/tmp/a", "/tmp/a", "/tmp/b"])
        expectEqual(eff, ["acp", "--stdio", "--sandbox", "--add-dir", "/tmp/a", "--add-dir", "/tmp/b"], "effective args append sandbox and deduped dirs")

        let env = ACPConfigParser.parsedEnvironment(from: """
        # comment line
        HTTP_PROXY=http://127.0.0.1:7890
        TOKEN=abc=def==

        INVALID_LINE
        =emptykey
        """)
        expectEqual(env.count, 2, "parsed env ignores comments and malformed lines")
        expectEqual(env["HTTP_PROXY"], "http://127.0.0.1:7890", "parsed env proxy")
        expectEqual(env["TOKEN"], "abc=def==", "parsed env preserves equals in value")
        print("  [PASS] acp_args_and_env_parsing")
    }

    private static func testExecutableResolution() {
        let brewHit = ACPConfigParser.resolveExecutablePath(
            configured: "",
            fileExists: { $0 == "/opt/homebrew/bin/agy" },
            envPath: "",
            homeDirectory: "/Users/test"
        )
        expectEqual(brewHit, "/opt/homebrew/bin/agy", "auto-detect hits homebrew even when PATH empty")

        let pathHit = ACPConfigParser.resolveExecutablePath(
            configured: "",
            fileExists: { $0 == "/custom/bin/agy" },
            envPath: "/other:/custom/bin",
            homeDirectory: "/Users/test"
        )
        expectEqual(pathHit, "/custom/bin/agy", "auto-detect falls back to PATH")

        let invalidExplicit = ACPConfigParser.resolveExecutablePath(
            configured: "/nonexistent/agy",
            fileExists: { $0 == "/opt/homebrew/bin/agy" },
            envPath: "/opt/homebrew/bin",
            homeDirectory: "/Users/test"
        )
        expect(invalidExplicit == nil, "invalid explicit path must not silently fall back")

        let validExplicit = ACPConfigParser.resolveExecutablePath(
            configured: "/my/custom/agent",
            fileExists: { $0 == "/my/custom/agent" },
            envPath: "",
            homeDirectory: "/Users/test"
        )
        expectEqual(validExplicit, "/my/custom/agent", "valid explicit path returned")
        print("  [PASS] acp_executable_resolution")
    }

    private static func testFramingAndNoiseSkipping() {
        var parser = ACPMessageParser()
        let chunk1 = Data("warning: noisy log line\n{\"jsonrpc\":\"2.0\",\"id\":1,".utf8)
        let chunk2 = Data("\"result\":{\"protocolVersion\":1}}\n{\"jsonrpc\":\"2.0\",\"method\":\"session/update\",\"params\":{}}\n".utf8)
        let msgs1 = parser.append(chunk1)
        expectEqual(msgs1.count, 0, "incomplete JSON line buffered and noise skipped")
        let msgs2 = parser.append(chunk2)
        expectEqual(msgs2.count, 2, "two complete JSON lines emitted across chunk boundary")
        expect(msgs2[0].isResponse, "first message classified as response")
        expectEqual(msgs2[0].id, 1, "response id preserved")
        expect(msgs2[1].isNotification, "second message classified as notification")
        expectEqual(msgs2[1].method, "session/update", "notification method preserved")

        let reqChunk = Data("{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"session/request_permission\",\"params\":{}}".utf8)
        expectEqual(parser.append(reqChunk).count, 0, "tail without newline stays buffered")
        let flushed = parser.flush()
        expectEqual(flushed.count, 1, "flush emits final line")
        expect(flushed[0].isRequest, "request classified correctly")
        print("  [PASS] acp_framing_and_noise_skipping")
    }

    private static func testPayloadParsing() {
        let initObj: [String: Any] = [
            "result": [
                "protocolVersion": 1,
                "agentInfo": ["name": "Antigravity ACP Server", "version": "1.6.4"]
            ]
        ]
        let server = ACPPayloadParser.parseInitializeResult(initObj)
        expectEqual(server?.name, "Antigravity ACP Server", "parses agentInfo name")
        expectEqual(server?.version, "1.6.4", "parses agentInfo version")

        let legacyInitObj: [String: Any] = [
            "result": [
                "protocolVersion": 1,
                "serverInfo": ["name": "Custom ACP", "version": "2.0.0"]
            ]
        ]
        expectEqual(ACPPayloadParser.parseInitializeResult(legacyInitObj)?.name, "Custom ACP", "falls back to serverInfo")

        let newSessObj: [String: Any] = [
            "result": [
                "sessionId": "sess-123",
                "models": [
                    "currentModelId": "gemini-4-neon-high",
                    "availableModels": [
                        ["modelId": "gemini-4-neon-low"],
                        ["modelId": "gemini-4-neon-medium"],
                        ["modelId": "gemini-4-neon-high"],
                        ["modelId": "gemini-4-neon-xhigh"],
                        ["modelId": "gemini-4-carbon-low"],
                        ["modelId": "gemini-4-carbon-medium"],
                        ["modelId": "gemini-4-carbon-high"],
                        ["modelId": "gemini-pro-orchestrator"]
                    ]
                ],
                "configOptions": [
                    [
                        "id": "model",
                        "category": "model",
                        "currentValue": "gemini-4-neon",
                        "options": [
                            ["value": "gemini-4-neon", "name": "Gemini Neon"],
                            ["value": "gemini-4-carbon", "name": "Gemini Carbon"],
                            ["value": "gemini-pro-orchestrator", "name": "Orchestrator"]
                        ]
                    ],
                    [
                        "id": "thought_level",
                        "category": "thought_level",
                        "currentValue": "high",
                        "options": [
                            ["value": "low", "name": "Low"],
                            ["value": "medium", "name": "Medium"],
                            ["value": "high", "name": "High"],
                            ["value": "xhigh", "name": "Extra"]
                        ]
                    ]
                ],
                "_meta": ["antigravity": ["tier": ["name": "Google AI Pro"]]]
            ]
        ]
        let sess = ACPPayloadParser.parseNewSessionResult(newSessObj)
        expectEqual(sess?.sessionId, "sess-123", "parses sessionId")
        expectEqual(sess?.tierName, "Google AI Pro", "parses tier name")
        expectEqual(sess?.availableModelIds.count, 8, "parses available models")
        expectEqual(sess?.currentConfigModelId, "gemini-4-neon", "parses current config model")
        expectEqual(sess?.configModels.count, 3, "parses config model list")
        expectEqual(sess?.configModels[0].name, "Gemini Neon", "parses config model display name")
        expectEqual(sess?.configModels[0].supportedThinkingLevels, [.low, .medium, .high, .xhigh], "neon gets 4 levels")
        expectEqual(sess?.configModels[1].supportedThinkingLevels, [.low, .medium, .high], "carbon gets 3 levels")
        expectEqual(sess?.configModels[2].supportedThinkingLevels, [], "orchestrator has no thinking selector")
        expectEqual(sess?.currentThoughtLevel, "high", "parses current thought level")
        expectEqual(sess?.supportedThoughtLevels, ["low", "medium", "high", "xhigh"], "parses thought levels")
        let liveCfgResp: [String: Any] = [
            "result": [
                "configOptions": [
                    [
                        "id": "thought_level",
                        "category": "thought_level",
                        "options": [["value": "low"], ["value": "medium"], ["value": "high"], ["value": "xhigh"]]
                    ]
                ]
            ]
        ]
        expectEqual(ACPPayloadParser.parseConfigOptionsThoughtLevels(liveCfgResp), [.low, .medium, .high, .xhigh], "parses live thought_level configOptions")

        let nestedTextUpdate: [String: Any] = [
            "method": "session/update",
            "params": [
                "sessionId": "sess-123",
                "update": ["sessionUpdate": "agent_message_chunk", "content": ["type": "text", "text": "你好"]]
            ]
        ]
        let textChunk = ACPPayloadParser.parseSessionUpdate(nestedTextUpdate)
        expectEqual(textChunk?.textDelta, "你好", "parses nested text chunk")
        expectEqual(textChunk?.thoughtDelta, "", "text chunk has empty thought")

        let flatThoughtUpdate: [String: Any] = [
            "method": "session/update",
            "params": [
                "sessionId": "sess-123",
                "update": ["type": "agent_thought_chunk", "text": "推理中"]
            ]
        ]
        let thoughtChunk = ACPPayloadParser.parseSessionUpdate(flatThoughtUpdate)
        expectEqual(thoughtChunk?.thoughtDelta, "推理中", "parses flat thought chunk")
        expectEqual(thoughtChunk?.textDelta, "", "thought chunk has empty text")
        print("  [PASS] acp_payload_parsing")
    }

    private static func testErrorClassification() {
        expectEqual(ACPErrorClassifier.classify(code: 429, message: "Too many requests"), .quotaExceeded, "429 is quotaExceeded")
        expectEqual(ACPErrorClassifier.classify(code: nil, message: "RESOURCE_EXHAUSTED: quota reached"), .quotaExceeded, "resource exhausted is quotaExceeded")
        expectEqual(ACPErrorClassifier.classify(code: nil, message: "5-hour limit reached"), .quotaExceeded, "limit reached is quotaExceeded")
        expectEqual(ACPErrorClassifier.classify(code: nil, message: "rate_limit exceeded"), .quotaExceeded, "rate_limit is quotaExceeded")
        expectEqual(ACPErrorClassifier.classify(code: nil, message: "You have exhausted your capacity"), .quotaExceeded, "exhausted is quotaExceeded")
        expectEqual(ACPErrorClassifier.classify(code: 401, message: "unauthorized"), .authRequired, "401 is authRequired")
        expectEqual(ACPErrorClassifier.classify(code: nil, message: "Please log in first"), .authRequired, "login prompt is authRequired")
        expectEqual(ACPErrorClassifier.classify(code: nil, message: "Session not found: abc"), .sessionNotFound, "session not found")
        expectEqual(ACPErrorClassifier.classify(code: nil, message: "broken pipe"), .processTerminated, "broken pipe")
        expectEqual(ACPErrorClassifier.classify(code: -32603, message: "internal failure"), .protocolError, "generic error")
        print("  [PASS] acp_error_classification")
    }

    private static func testRequestBuilders() throws {
        let initData = try ACPRequestBuilder.initialize(id: 1, clientVersion: "1.2.8")
        expect(initData.last == 0x0A, "request ends with newline")
        let initObj = try JSONSerialization.jsonObject(with: initData) as? [String: Any]
        expectEqual(initObj?["method"] as? String, "initialize", "initialize method")

        let promptData = try ACPRequestBuilder.prompt(id: 3, sessionId: "s1", text: "总结一下", attachmentPaths: ["/tmp/a.pdf"])
        let promptObj = try JSONSerialization.jsonObject(with: promptData) as? [String: Any]
        let params = promptObj?["params"] as? [String: Any]
        let blocks = params?["prompt"] as? [[String: Any]]
        let bodyText = blocks?.first?["text"] as? String ?? ""
        expect(bodyText.contains("/tmp/a.pdf"), "prompt includes attachment path")

        let denyData = try ACPRequestBuilder.permissionCancelledResponse(id: 9)
        let denyObj = try JSONSerialization.jsonObject(with: denyData) as? [String: Any]
        let outcome = ((denyObj?["result"] as? [String: Any])?["outcome"] as? [String: Any])?["outcome"] as? String
        expectEqual(outcome, "cancelled", "permission request safely defaults to cancelled")

        let cfgData = try ACPRequestBuilder.setConfigOption(id: 12, sessionId: "s1", configId: "model", value: "gemini-4-neon")
        let cfgObj = try JSONSerialization.jsonObject(with: cfgData) as? [String: Any]
        expectEqual(cfgObj?["method"] as? String, "session/set_config_option", "set_config_option method")
        let cfgParams = cfgObj?["params"] as? [String: Any]
        expectEqual(cfgParams?["configId"] as? String, "model", "configId preserved")
        expectEqual(cfgParams?["value"] as? String, "gemini-4-neon", "value preserved")
        print("  [PASS] acp_request_builders")
    }

    private static func testBootstrapContextFormatter() {
        let single = ACPContextFormatter.bootstrapPrompt(from: [
            AIMessage(role: .user, content: "直接提问", attachments: [AIAttachment(path: "/tmp/doc.md")])
        ])
        expectEqual(single.text, "直接提问", "single message stays unmodified")
        expectEqual(single.attachmentPaths, ["/tmp/doc.md"], "single message preserves attachments")

        let multi = ACPContextFormatter.bootstrapPrompt(from: [
            AIMessage(role: .user, content: "第一问"),
            AIMessage(role: .assistant, content: "第一答"),
            AIMessage(role: .user, content: "继续解释")
        ])
        expect(multi.text.contains("第一问"), "bootstrap includes prior user message")
        expect(multi.text.contains("第一答"), "bootstrap includes prior assistant message")
        expect(multi.text.contains("继续解释"), "bootstrap includes latest question")
        print("  [PASS] acp_bootstrap_context_formatter")
    }

    private static func testAlertPolicy() {
        let quotaWithKey = ACPAlertPolicy.resolve(kind: .quotaExceeded, hasAPIKey: true)
        expectEqual(quotaWithKey?.canRetryWithAPIKey, true, "quota with key allows retry")
        expectEqual(quotaWithKey?.primaryButtonTitle, "改用 API Key 重试", "quota with key button title")

        let quotaNoKey = ACPAlertPolicy.resolve(kind: .quotaExceeded, hasAPIKey: false)
        expectEqual(quotaNoKey?.canRetryWithAPIKey, false, "quota without key MUST NOT allow API Key retry")
        expectEqual(quotaNoKey?.primaryButtonTitle, "前往设置", "quota without key points to settings")

        let missingExe = ACPAlertPolicy.resolve(kind: .executableNotFound, hasAPIKey: true)
        expectEqual(missingExe?.canRetryWithAPIKey, false, "missing executable never silently offers API retry")
        expectEqual(missingExe?.primaryButtonTitle, "前往设置", "missing executable points to settings")

        let authReq = ACPAlertPolicy.resolve(kind: .authRequired, hasAPIKey: true)
        expectEqual(authReq?.canRetryWithAPIKey, false, "auth required never offers API retry")
        expectEqual(authReq?.primaryButtonTitle, "打开终端登录", "auth required opens terminal login")

        let generic = ACPAlertPolicy.resolve(kind: .protocolError, hasAPIKey: true)
        expect(generic == nil, "generic protocol error does not pop modal")
        print("  [PASS] acp_alert_policy")
    }

    private static func testToolStatusAndTimeoutPolicy() {
        let toolCall: [String: Any] = [
            "method": "session/update",
            "params": [
                "sessionId": "s1",
                "update": [
                    "sessionUpdate": "tool_call",
                    "title": "run_command"
                ]
            ]
        ]
        let toolChunk = ACPPayloadParser.parseSessionUpdate(toolCall)
        expect(toolChunk?.statusMessage?.contains("run_command") == true, "parses tool_call title into statusMessage")
        expectEqual(toolChunk?.textDelta, "", "tool_call does not pollute assistant reply text")
        expectEqual(toolChunk?.thoughtDelta, "", "tool_call does not pollute thought text")

        let toolUpdate: [String: Any] = [
            "method": "session/update",
            "params": [
                "sessionId": "s1",
                "update": [
                    "sessionUpdate": "tool_call_update",
                    "status": "failed"
                ]
            ]
        ]
        let updateChunk = ACPPayloadParser.parseSessionUpdate(toolUpdate)
        expect(updateChunk?.statusMessage != nil, "parses tool_call_update status into statusMessage")

        let permReq: [String: Any] = [
            "id": 99,
            "method": "session/request_permission",
            "params": [
                "toolCall": ["title": "python3 chart.py"]
            ]
        ]
        let notice = ACPPayloadParser.parsePermissionNotice(permReq)
        expect(notice?.contains("python3 chart.py") == true, "permission notice names blocked tool")
        let fallbackNotice = ACPPayloadParser.parsePermissionNotice(["id": 100, "method": "session/request_permission", "params": [:]])
        expect(fallbackNotice?.isEmpty == false, "permission notice always returns fallback copy")

        expectEqual(ACPTimeoutPolicy.stallTimeoutSeconds(configured: 5), 30, "stall timeout clamps low values to 30s")
        expectEqual(ACPTimeoutPolicy.stallTimeoutSeconds(configured: 120), 120, "stall timeout preserves configured value")
        expectEqual(ACPTimeoutPolicy.stallTimeoutSeconds(configured: 9999), 600, "stall timeout clamps high values to 600s")
        let timeoutMsg = ACPTimeoutPolicy.formatTimeoutMessage(seconds: 120, stderrTail: ["line1", "retrying"])
        expect(timeoutMsg.contains("120"), "timeout message reports elapsed seconds")
        expect(timeoutMsg.contains("retrying"), "timeout message appends stderr tail")
        let cleanTimeoutMsg = ACPTimeoutPolicy.formatTimeoutMessage(seconds: 60, stderrTail: [])
        expect(cleanTimeoutMsg.contains("60"), "timeout message works without stderr")

        let hinted = ACPContextFormatter.withCapabilityHint("请用图表展示")
        expect(hinted.contains("请用图表展示"), "capability hint preserves original prompt")
        expect(hinted.lowercased().contains("mermaid"), "capability hint guides model toward mermaid")
        expect(hinted.contains("Python") || hinted.contains("脚本"), "capability hint clarifies scripting is disabled")
        let alreadyHinted = ACPContextFormatter.withCapabilityHint(hinted)
        expectEqual(alreadyHinted, hinted, "capability hint is idempotent")
        print("  [PASS] acp_tool_status_and_timeout_policy")
    }

    private static func testStdioEndToEndMockSession() throws {
        try withTempDir { dir in
            let scriptURL = dir.appendingPathComponent("mock_acp.py")
            let script = """
            #!/usr/bin/env python3
            import json, sys
            for line in sys.stdin:
                line = line.strip()
                if not line:
                    continue
                msg = json.loads(line)
                mid = msg.get("id")
                method = msg.get("method")
                if method == "initialize":
                    print("noisy diagnostic banner", flush=True)
                    print(json.dumps({
                        "jsonrpc": "2.0",
                        "id": mid,
                        "result": {
                            "protocolVersion": 1,
                            "agentInfo": {"name": "Mock ACP", "version": "9.9.9"}
                        }
                    }), flush=True)
                elif method == "session/new":
                    print(json.dumps({
                        "jsonrpc": "2.0",
                        "id": mid,
                        "result": {
                            "sessionId": "mock-sess-1",
                            "_meta": {"antigravity": {"tier": {"name": "Google AI Pro"}}}
                        }
                    }), flush=True)
                elif method == "session/prompt":
                    text = msg["params"]["prompt"][0]["text"]
                    if "TRIGGER_QUOTA" in text:
                        print(json.dumps({
                            "jsonrpc": "2.0",
                            "id": mid,
                            "error": {"code": 429, "message": "RESOURCE_EXHAUSTED: quota limit reached"}
                        }), flush=True)
                    else:
                        print(json.dumps({
                            "jsonrpc": "2.0",
                            "method": "session/update",
                            "params": {
                                "sessionId": "mock-sess-1",
                                "update": {"sessionUpdate": "agent_thought_chunk", "content": {"type": "text", "text": "思考..."}}
                            }
                        }), flush=True)
                        print(json.dumps({
                            "jsonrpc": "2.0",
                            "id": 99,
                            "method": "session/request_permission",
                            "params": {"tool": "write_file"}
                        }), flush=True)
                        perm_reply = json.loads(sys.stdin.readline())
                        outcome = perm_reply["result"]["outcome"]["outcome"]
                        print(json.dumps({
                            "jsonrpc": "2.0",
                            "method": "session/update",
                            "params": {
                                "sessionId": "mock-sess-1",
                                "update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": f"perm={outcome}"}}
                            }
                        }), flush=True)
                        print(json.dumps({
                            "jsonrpc": "2.0",
                            "id": mid,
                            "result": {"status": "completed"}
                        }), flush=True)
            """
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            proc.arguments = [scriptURL.path]
            let inPipe = Pipe()
            let outPipe = Pipe()
            proc.standardInput = inPipe
            proc.standardOutput = outPipe
            try proc.run()
            defer {
                try? inPipe.fileHandleForWriting.close()
                if proc.isRunning { proc.terminate() }
                proc.waitUntilExit()
            }

            var parser = ACPMessageParser()
            func readUntil(id targetId: Int) -> ([ACPIncomingMessage], ACPIncomingMessage) {
                var collected: [ACPIncomingMessage] = []
                while true {
                    let chunk = outPipe.fileHandleForReading.availableData
                    expect(!chunk.isEmpty, "mock stdout closed unexpectedly before id \(targetId)")
                    let msgs = parser.append(chunk)
                    for m in msgs {
                        if m.isRequest, let reqId = m.id, m.method == "session/request_permission" {
                            let deny = try! ACPRequestBuilder.permissionCancelledResponse(id: reqId)
                            try! inPipe.fileHandleForWriting.write(contentsOf: deny)
                        }
                        if m.isResponse && m.id == targetId {
                            return (collected, m)
                        }
                        collected.append(m)
                    }
                }
            }

            // 1. initialize (with leading noisy non-JSON banner)
            try inPipe.fileHandleForWriting.write(contentsOf: ACPRequestBuilder.initialize(id: 1, clientVersion: "1.2.8"))
            let (_, initResp) = readUntil(id: 1)
            let serverInfo = ACPPayloadParser.parseInitializeResult(initResp.jsonObject ?? [:])
            expectEqual(serverInfo?.name, "Mock ACP", "mock initialize server name")
            expectEqual(serverInfo?.version, "9.9.9", "mock initialize server version")

            // 2. session/new
            try inPipe.fileHandleForWriting.write(contentsOf: ACPRequestBuilder.newSession(id: 2, cwd: dir.path))
            let (_, sessResp) = readUntil(id: 2)
            let sessInfo = ACPPayloadParser.parseNewSessionResult(sessResp.jsonObject ?? [:])
            expectEqual(sessInfo?.sessionId, "mock-sess-1", "mock session id")
            expectEqual(sessInfo?.tierName, "Google AI Pro", "mock tier")

            // 3. session/prompt with thought chunk + permission request (must be cancelled) + text chunk
            try inPipe.fileHandleForWriting.write(contentsOf: ACPRequestBuilder.prompt(id: 3, sessionId: "mock-sess-1", text: "你好"))
            let (events, _) = readUntil(id: 3)
            var thoughts = ""
            var texts = ""
            for e in events where e.isNotification {
                if let c = ACPPayloadParser.parseSessionUpdate(e.jsonObject ?? [:]) {
                    thoughts += c.thoughtDelta
                    texts += c.textDelta
                }
            }
            expectEqual(thoughts, "思考...", "streamed thought captured")
            expectEqual(texts, "perm=cancelled", "permission request denied safely")

            // 4. quota exceeded error classification
            try inPipe.fileHandleForWriting.write(contentsOf: ACPRequestBuilder.prompt(id: 4, sessionId: "mock-sess-1", text: "TRIGGER_QUOTA"))
            let (_, errResp) = readUntil(id: 4)
            let err = ACPPayloadParser.parseError(errResp.jsonObject ?? [:])
            expectEqual(ACPErrorClassifier.classify(code: err?.code, message: err?.message ?? ""), .quotaExceeded, "mock quota error classified")
        }
        print("  [PASS] acp_stdio_end_to_end_mock")
    }
}
