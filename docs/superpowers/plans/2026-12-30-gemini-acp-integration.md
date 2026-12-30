# Gemini ACP（无头协议）接入实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为 `WorkspaceManagerPro` 的 Gemini 通道接入标准 ACP（Agent Client Protocol over `stdio`）本地子进程后端，采用「单常驻进程复用 + 空闲回收 + 崩溃自愈」策略优先复用用户 Google AI Pro 订阅额度，并保留已配置的 API Key 作为弹窗确认后的补充重试通道。

**Architecture:** 复用现有 `AIProvider.gemini`，在 `AIConfig` 中新增可选的 `ACPAgentConfig`（参考 PopAgent，支持自定义可执行文件路径、参数、环境变量与沙箱开关）和连接优先级设置。纯协议编解码与错误分类放在 `WorkspaceManagerCore`（便于单测）；子进程管理、JSON-RPC 多路复用、空闲回收与自愈放在 `WorkspaceManagerPro` 的 `GeminiACPClient` actor 中，由 `AIController` 按 `generation + messageId` 驱动主界面和 Quick Chat。

**Tech Stack:** Swift 5.9+, SwiftUI (macOS 13.0+), Foundation `Process`/`Pipe`, JSON-RPC 2.0 over stdio, `WorkspaceManagerCoreTestRunner`

## Global Constraints

- macOS 13.0+ 部署目标不变，不新增第三方 Swift Package 依赖。
- 构建与测试命令始终使用 `--build-system native`（`swift build --build-system native && swift run --build-system native WorkspaceManagerCoreTestRunner`）。
- 坚持**不碰认证凭据**：绝不读取、解析、缓存或转发 `~/.gemini/` 下的任何 OAuth token 文件，不传 `--override_user_agent_name`，不默认传 `--dangerously-skip-permissions`。
- `AIConfig` 与 `AIChatSession` 的所有新增持久化字段必须使用 `decodeIfPresent` 提供默认值，确保旧版会话 JSON 与配置文件无缝加载。
- 严格遵循 `wmp-gemini-ai` 流式隔离规则：单调递增 `generation` + 目标 `messageId`，取消时保留已输出文本并落盘；隐藏主窗口不中断主会话流，隐藏 Quick Chat 取消快速流。
- **绝不静默切换付费通道**：ACP 遭遇额度上限或错误时，只弹窗提示；**仅当 `apiKey` 非空时**弹窗才展示「改用 API Key 重试」按钮。
- `WorkspaceManagerCoreTestRunner` 不调用 `SecItem`，不依赖真实外网或真实 `agy` 登录态，协议与进程交互均使用内存编解码或本地假脚本验证。
- 界面延续 v1.2.8 简洁设计规范：分组卡片、统一 `26pt` 控件高度、SF Symbols、`foregroundStyle`、文案简洁无冗余说明。

## Review Focus

- **GUI App 启动时 `PATH` 缺失 `/opt/homebrew/bin`**：从 Finder / Spotlight 启动时自动探测必须显式检查 `/opt/homebrew/bin/agy` 与 `/usr/local/bin/agy`，而非仅依赖进程 `PATH`。
- **JSON-RPC 半包/粘包与非 JSON 噪声行**：`stdout` 逐块到达时可能把一条 JSON 拆成多段，也可能夹杂空行或非 JSON 诊断日志；解析器必须按换行缓冲并安全跳过非 JSON 行而不崩溃或中断流。
- **并发流取消或子进程崩溃后的残留状态**：单常驻进程同时服务主会话与 Quick Chat 时，一个 `sessionId` 取消或进程意外退出必须精准结束受影响的请求并触发下次发送时的自愈重建，不能卡死 `isStreaming` 或污染其他会话。
- **未配置 API Key 时的额度弹窗**：当 ACP 触发额度上限/限流且 `apiKey` 为空时，弹窗**不得**出现「改用 API Key 重试」按钮，只提示额度已满及后续建议（稍后重试或前往设置配置 API Key）。
- **ACP 请求权限回调的安全默认**：若 `agy acp` 发出工具权限请求（写文件、删除、执行命令），不得静默放行；默认拒绝高危操作或交由用户确认，确保工作区原文件安全。

---

## File Structure

| 操作 | 文件 | 职责 |
| --- | --- | --- |
| Create | `Sources/WorkspaceManagerCore/ACPProtocol.swift` | ACP 配置模型（`ACPAgentConfig`、`GeminiConnectionMode`）、JSON-RPC 2.0 编解码、换行分帧解析、额度上限/未安装错误分类、默认 `agy` 路径探测与参数/环境变量解析 |
| Modify | `Sources/WorkspaceManagerCore/AIModels.swift` | 在 `AIConfig` 新增 `geminiConnectionMode`、`acpConfig`（默认 ACP 优先）；在 `AIChatSession` 新增可选 `acpSessionId: String?`（`decodeIfPresent`） |
| Create | `Sources/WorkspaceManagerPro/GeminiACPClient.swift` | 单常驻 `agy acp` 子进程 `actor`：`initialize` 握手、`session/new`、`session/prompt`、`session/update` 流式分派、取消通知、`15 分钟`空闲回收、崩溃自愈、退出清理、`testConnection` |
| Modify | `Sources/WorkspaceManagerPro/AIController.swift` | 路由 `AIProvider.gemini` 至 ACP 或 API Key；管理 `acpSessionId` 绑定与失效重建；暴露 `acpAlert` 状态供弹窗触发「前往设置」或（仅在有 Key 时）「改用 API Key 重试」；提供 `shutdownACP()` |
| Modify | `Sources/WorkspaceManagerPro/WorkspaceManagerApp.swift` | 在 `applicationWillTerminate` 中调用 `state.ai.shutdownACP()` 回收常驻子进程 |
| Modify | `Sources/WorkspaceManagerPro/DialogsView.swift` | 在「设置 → AI 与模型」Gemini 区块新增连接方式分段切换（`ACP 本地代理` / `API Key 直连`）、PopAgent 风格自定义 ACP 配置（路径探测/选择、参数、环境变量、沙箱开关）、`测试连接`、`终端登录` 按钮，并保留备用 API Key 输入框 |
| Modify | `Sources/WorkspaceManagerPro/MainWindowView.swift` | 挂载统一的 ACP 提示弹窗（额度上限 + 仅已配置 Key 时提供「改用 API Key 重试」；未安装时提供「前往设置」） |
| Create | `Tests/WorkspaceManagerCoreTests/ACPProtocolTests.swift` | `ACPProtocol` 编解码、分帧、错误分类、路径探测、配置向后兼容测试 |
| Modify | `Tests/WorkspaceManagerCoreTests/main.swift` | 注册并运行 `ACPProtocolTests`（保持与现有测试运行器风格一致） |

---

### Task 1: ACP 协议层与配置模型 (`WorkspaceManagerCore`)

**Files:**
- Create: `Sources/WorkspaceManagerCore/ACPProtocol.swift`
- Modify: `Sources/WorkspaceManagerCore/AIModels.swift`
- Create: `Tests/WorkspaceManagerCoreTests/ACPProtocolTests.swift`
- Modify: `Tests/WorkspaceManagerCoreTests/main.swift`

**Interfaces:**
- Produces:
  - `public enum GeminiConnectionMode: String, Codable, CaseIterable, Identifiable` (`.acp`, `.apiKey`)
  - `public struct ACPAgentConfig: Codable, Equatable` (`name: String`, `executablePath: String`, `argumentsText: String`, `environmentText: String`, `sandboxEnabled: Bool`, `idleTimeoutSeconds: Int`)
  - `public enum ACPConfigParser` (`parsedArguments(from: String) -> [String]`, `parsedEnvironment(from: String) -> [String: String]`, `resolveExecutablePath(configured: String, fileExists: (String) -> Bool, envPath: String?) -> String?`)
  - `public struct ACPMessageParser` (`mutating func append(_ data: Data) -> [ACPIncomingMessage]`)
  - `public enum ACPErrorClassifier` (`enum Kind { case executableNotFound, authRequired, quotaExceeded, sessionNotFound, protocolError, processTerminated }`, `static func classify(code: Int?, message: String) -> Kind`)
  - `public enum ACPRequestBuilder` (`initialize(id:)`, `newSession(id:cwd:mcpServers:)`, `prompt(id:sessionId:text:resourcePaths:)`, `cancel(sessionId:)`, `permissionDeniedResponse(id:)`)

- [ ] **Step 1: 编写失败测试 `Tests/WorkspaceManagerCoreTests/ACPProtocolTests.swift` 并注册到 `main.swift`**
  - 覆盖以下断言：
    1. `AIConfig` 解码旧版无 `geminiConnectionMode` / `acpConfig` 字段的 JSON 时，默认 `.acp` 与 `sandboxEnabled == true`、`idleTimeoutSeconds == 900`。
    2. `AIChatSession` 解码旧版无 `acpSessionId` 字段的 JSON 时，`acpSessionId == nil`。
    3. `ACPConfigParser.parsedArguments` 正确按行拆分并跳过空行与首尾空白，保留 `--add-dir` 与后续路径为独立元素。
    4. `ACPConfigParser.parsedEnvironment` 正确解析 `KEY=VALUE`（含值内带 `=` 的情况）、忽略空行与 `#` 注释。
    5. `ACPConfigParser.resolveExecutablePath` 在 `envPath` 为空时仍能命中 `/opt/homebrew/bin/agy`；用户显式配置的失效路径返回 `nil`（不静默偷换成别的路径）。
    6. `ACPMessageParser` 正确处理跨 chunk 拆分的半包 JSON、粘包多行 JSON，并跳过非 JSON 噪声行。
    7. `ACPErrorClassifier.classify` 将 `429` / `RESOURCE_EXHAUSTED` / `"quota"` / `"rate limit"` 归类为 `.quotaExceeded`；将 `"not logged in"` / `"auth"` / `"401"` 归类为 `.authRequired`；将 `"session not found"` 归类为 `.sessionNotFound`。
    8. `ACPRequestBuilder.permissionDeniedResponse` 生成合法 JSON-RPC 2.0 拒绝响应结构。

- [ ] **Step 2: 运行测试确认失败**
  Run: `cd /Users/yangfan/antigravity/WorkspaceManagerMac && swift run --build-system native WorkspaceManagerCoreTestRunner`
  Expected: FAIL（`ACPProtocol` 类型未定义）

- [ ] **Step 3: 实现 `Sources/WorkspaceManagerCore/ACPProtocol.swift` 并扩展 `AIModels.swift`**
  - 在 `AIModels.swift` 的 `AIConfig` 中新增 `geminiConnectionMode: GeminiConnectionMode = .acp` 和 `acpConfig: ACPAgentConfig = .defaultAGY`，均使用 `decodeIfPresent`。
  - 在 `AIChatSession` 中新增 `acpSessionId: String? = nil`，使用 `decodeIfPresent`。
  - `ACPAgentConfig.defaultAGY` 默认：`name = "Antigravity CLI (agy)"`，`executablePath = ""`（空串表示自动探测），`argumentsText = "acp\n--stdio"`，`environmentText = ""`，`sandboxEnabled = true`，`idleTimeoutSeconds = 900`。

- [ ] **Step 4: 运行测试确认通过**
  Run: `cd /Users/yangfan/antigravity/WorkspaceManagerMac && swift run --build-system native WorkspaceManagerCoreTestRunner`
  Expected: `ALL 7 TEST SUITES PASSED!`

- [ ] **Step 5: 提交 Task 1（待用户批准实施后执行）**

---

### Task 2: 单常驻进程客户端 (`GeminiACPClient`)

**Files:**
- Create: `Sources/WorkspaceManagerPro/GeminiACPClient.swift`

**Interfaces:**
- Consumes: `ACPAgentConfig`, `ACPConfigParser`, `ACPMessageParser`, `ACPErrorClassifier`, `ACPRequestBuilder`
- Produces:
  - `enum GeminiACPClientError: LocalizedError` (`.executableNotFound(configured: String)`, `.authRequired(String)`, `.quotaExceeded(String)`, `.sessionNotFound`, `.cancelled`, `.message(String)`)
  - `struct ACPHandshakeResult: Sendable` (`serverName: String`, `serverVersion: String`, `protocolVersion: Int`, `executablePath: String`)
  - `actor GeminiACPClient`:
    - `static let shared = GeminiACPClient()`
    - `func testConnection(config: ACPAgentConfig, proxyURL: String) async throws -> ACPHandshakeResult`
    - `func streamPrompt(config: ACPAgentConfig, proxyURL: String, sessionKey: String, existingACPSessionId: String?, cwd: String, addDirs: [String], text: String, attachmentPaths: [String], onSessionCreated: @escaping @MainActor (String) -> Void, onDelta: @escaping @MainActor (_ thinkingDelta: String, _ textDelta: String) -> Void) async throws`
    - `func cancel(sessionKey: String) async`
    - `func shutdown() async`

- [ ] **Step 1: 实现单常驻子进程启动与 `initialize` 握手**
  - 先用 `ACPConfigParser.resolveExecutablePath` 解析路径；找不到直接抛 `GeminiACPClientError.executableNotFound`。
  - 构造环境变量：继承当前进程环境 + 自动补全 `/opt/homebrew/bin:/usr/local/bin` 至 `PATH` + 叠加 `proxyURL`（若配置且未显式覆盖）+ 叠加 `config.environmentText` 解析结果。
  - 若 `sandboxEnabled == true` 且参数中不含 `--sandbox`，追加 `--sandbox`。
  - 配置变更检测：保存上次启动的 `(resolvedPath, args, env)` 指纹；配置变化且无活跃流时自动重启应用新配置。

- [ ] **Step 2: 实现多路复用、流式分派、权限默认拒绝与取消**
  - 使用 `pendingRequests: [Int: CheckedContinuation<ACPJSONObject, Error>]` 管理 RPC 响应。
  - 使用 `activeStreams: [String: StreamContext]` 按 `acpSessionId` 路由 `session/update` 通知中的 `agent_message_chunk` 和 thought chunk。
  - 收到来自 `agy` 的反向权限请求时，立即回复 `ACPRequestBuilder.permissionDeniedResponse(id:)`，防止无提示写/删/执行命令。
  - `cancel(sessionKey:)` 发送 `session/cancel` 通知，若 3 秒内未结束则终止受影响流；如进程彻底无响应则调用 `restartAfterCrash()`。

- [ ] **Step 3: 实现空闲回收与崩溃自愈**
  - 每次流结束且 `activeStreams.isEmpty` 时重置空闲计时器（`config.idleTimeoutSeconds`，默认 `900s`），到期后优雅关闭 `stdin` 并 `terminate()` 进程。
  - `terminationHandler` 触发时失败所有在飞请求并清空进程引用；下次 `streamPrompt` 调用自动重新拉起并握手。

- [ ] **Step 4: 用本地模拟 stdio 验证协议握手与取消**
  - 编译确认零错误，并使用临时可执行 stub 脚本验证 `initialize` → `session/new` → `session/prompt` 分片流式输出与异常退出恢复（不提交临时脚本）。
  - Run: `cd /Users/yangfan/antigravity/WorkspaceManagerMac && swift build --build-system native`
  - Expected: `Build complete!`

---

### Task 3: `AIController` 路由、弹窗决策与生命周期回收

**Files:**
- Modify: `Sources/WorkspaceManagerPro/AIController.swift`
- Modify: `Sources/WorkspaceManagerPro/WorkspaceManagerApp.swift`

**Interfaces:**
- Consumes: `GeminiACPClient`, `GeminiACPClientError`, `GeminiConnectionMode`, `ACPAgentConfig`
- Produces:
  - `struct ACPNoticePrompt: Identifiable` (`id: UUID`, `title: String`, `message: String`, `kind: Kind` [`.quotaExceeded`, `.executableNotFound`, `.authRequired`], `canRetryWithAPIKey: Bool`, `retryAction: () -> Void`)
  - `@Published var activeACPNotice: ACPNoticePrompt?`
  - `func retryLastWithAPIKey(notice: ACPNoticePrompt)`
  - `func openACPTerminalLogin()`（调用 `Terminal.app` 运行 `<executable> acp --login`）
  - `func shutdownACP()`

- [ ] **Step 1: 在 `openProviderStream` 中接入 Gemini ACP 分支**
  - 当 `provider == .gemini && config.geminiConnectionMode == .acp` 时调用 `GeminiACPClient.shared.streamPrompt`。
  - 附件策略：提取 `attachmentPaths` 所在目录作为 `addDirs`（去重、存在性校验），文本中附加明确的文件路径列表；若用户发送的是空 `acpSessionId` 且已有历史消息（例如刚从 API Key / Grok 切来），将已有历史压成清晰对话上下文随首轮 prompt 发送。
  - 若 `acpSessionId` 已失效（`.sessionNotFound`），自动清空并重试一次 `session/new`。

- [ ] **Step 2: 严格实现「不静默扣费」弹窗触发规则**
  - 捕获 `GeminiACPClientError.quotaExceeded(let detail)`:
    - 检查 `let hasKey = !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty`。
    - 弹出 `activeACPNotice`，`kind = .quotaExceeded`，`canRetryWithAPIKey = hasKey`。
    - 若用户点击「改用 API Key 重试」，**仅复用当前这次请求**走 `GeminiClient` 直连重试，不修改用户的默认连接方式，也不重复追加用户气泡。
  - 捕获 `GeminiACPClientError.executableNotFound`:
    - 弹出 `activeACPNotice`，`kind = .executableNotFound`，`canRetryWithAPIKey = false`，引导「前往设置」。
  - 捕获 `GeminiACPClientError.authRequired`:
    - 弹出 `activeACPNotice`，`kind = .authRequired`，`canRetryWithAPIKey = false`，引导执行终端登录（`agy acp --login`）。

- [ ] **Step 3: 同步取消链路与 App 退出清理**
  - `stopStreaming()` / `stopQuickChat()` 在 ACP 模式下同步触发 `Task { await GeminiACPClient.shared.cancel(sessionKey: ...) }`。
  - `WorkspaceManagerApp.swift` 的 `applicationWillTerminate` 调用 `state.ai.shutdownACP()`。

- [ ] **Step 4: 编译与全量测试**
  - Run: `cd /Users/yangfan/antigravity/WorkspaceManagerMac && swift build --build-system native && swift run --build-system native WorkspaceManagerCoreTestRunner`
  - Expected: `Build complete!` 且全部测试套件 PASS。

---

### Task 4: 设置页 PopAgent 风格 ACP 配置与主界面弹窗

**Files:**
- Modify: `Sources/WorkspaceManagerPro/DialogsView.swift`
- Modify: `Sources/WorkspaceManagerPro/MainWindowView.swift`

- [ ] **Step 1: 在 `DialogsView.swift` 的 `aiPage` 升级 Gemini 区块**
  - 新增「连接方式」分段切换：`ACP（推荐）` / `API Key`。
  - 选中 `ACP` 时展示分组卡片（风格与 v1.2.8 设置页一致，控件高度统一 `26pt`）：
    1. **可执行文件**：显示当前路径或 `自动探测`，带 `NSOpenPanel`「选择…」按钮与状态圆点徽章（已检测到 / 未找到）。
    2. **连接操作**：「测试连接」（执行 `initialize` 握手，成功显示服务名与版本；未找到提示路径调整）+ 「终端登录」（打开 Terminal 执行 `agy acp --login`）。
    3. **沙箱模式**：Switch 开关（默认开启，附加 `--sandbox`）。
    4. **高级配置（`DisclosureGroup` 折叠）**：启动参数多行文本框（默认 `acp\n--stdio`）+ 环境变量多行文本框（`KEY=VALUE`）。
  - 下方始终保留 **Gemini API Key（备用）** 输入行，供额度耗尽时在弹窗中按需重试。

- [ ] **Step 2: 在 `MainWindowView.swift` 挂载 `activeACPNotice` 弹窗**
  - 使用 `.alert(item: $state.ai.activeACPNotice)`：
    - `.quotaExceeded` 且 `canRetryWithAPIKey == true`：按钮「改用 API Key 重试」+「知道了」。
    - `.quotaExceeded` 且 `canRetryWithAPIKey == false`：按钮「前往设置」+「知道了」（**绝不出现改用 API Key 重试**）。
    - `.executableNotFound`：按钮「前往设置」+「取消」。
    - `.authRequired`：按钮「打开终端登录」+「取消」。

- [ ] **Step 3: 编译、测试并手动核验关键路径**
  - Run: `cd /Users/yangfan/antigravity/WorkspaceManagerMac && swift build --build-system native && swift run --build-system native WorkspaceManagerCoreTestRunner`
  - Expected: `Build complete!` 且全部测试套件 PASS。
  - 手动验证项（由用户本机实测确认）：
    1. 默认无 `agy` 路径时自动探测到 `/opt/homebrew/bin/agy`，点击「测试连接」显示版本号 `1.6.4`。
    2. 改为不存在路径时弹窗提示未找到，点击「前往设置」直达配置页。
    3. Quick Chat 连续两次追问复用同一常驻进程，响应顺畅；关闭浮窗立即取消流。
    4. 退出 App 后 `ps aux | grep agy` 无本应用拉起的残留子进程。

---

## Self-Review

- **Spec coverage**：覆盖了方案 A（单常驻 + 空闲回收 + 崩溃自愈）、PopAgent 风格自定义路径/参数/环境变量、额度上限弹窗（仅已配置 API Key 时才展示重试按钮）、未安装时引导前往设置、默认安全拒绝权限请求、不触碰 OAuth Token。
- **Type consistency**：`GeminiConnectionMode`、`ACPAgentConfig`、`ACPConfigParser`、`ACPMessageParser`、`ACPErrorClassifier`、`ACPRequestBuilder`、`GeminiACPClient`、`ACPNoticePrompt` 在所有任务中签名一致。
- **Scope note**：先保持 `followUpQuestions` 在 ACP 模式下跳过或仅在有 API Key 时不自动调用（避免为生成「猜你想问」偷偷消耗订阅额度或 API 费），这一点在 Task 3 实现时默认关闭 ACP 下的后台猜你想问额外请求。
