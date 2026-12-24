import SwiftUI
import WorkspaceManagerCore

private final class SettingsDraft: ObservableObject {
    @Published var selectedPage: Int = 0
    @Published var fontSize: Int
    @Published var themeMode: String
    @Published var darkStartHour: Int
    @Published var darkEndHour: Int
    @Published var hideAfterLaunch: Bool
    @Published var minimizeOnClose: Bool
    @Published var autoSaveInterval: Int
    @Published var maxScanFiles: Int
    @Published var restoreWpsCount: Int
    @Published var restoreEtCount: Int
    @Published var restoreWppCount: Int
    @Published var restorePdfCount: Int
    @Published var globalHotkey: String
    @Published var logLevel: String
    @Published var aiApiKey: String
    @Published var aiGrokAPIKey: String
    @Published var aiProvider: AIProvider
    @Published var aiGrokModelId: String
    @Published var aiGrokThinkingLevel: ThinkingLevel
    @Published var aiBaseURL: String
    @Published var aiProxyURL: String
    @Published var aiTimeoutSeconds: Int
    @Published var aiDefaultModel: String
    @Published var aiThinkingLevel: ThinkingLevel
    @Published var aiQuickHotkey: String
    @Published var aiQuickHideOnBlur: Bool
    @Published var aiAutoFollowUp: Bool
    @Published var aiSystemPrompt: String
    @Published var aiTestStatus: String = ""
    @Published var aiTesting: Bool = false

    init(config c: AppConfig, aiConfig: AIConfig, apiKey: String, grokAPIKey: String) {
        self.fontSize = c.fontSize
        self.themeMode = c.themeMode
        self.darkStartHour = c.darkStartHour
        self.darkEndHour = c.darkEndHour
        self.hideAfterLaunch = c.hideAfterLaunch
        self.minimizeOnClose = c.minimizeOnClose
        self.autoSaveInterval = c.autoSaveInterval
        self.maxScanFiles = c.maxScanFiles
        self.restoreWpsCount = c.restoreWpsCount
        self.restoreEtCount = c.restoreEtCount
        self.restoreWppCount = c.restoreWppCount
        self.restorePdfCount = c.restorePdfCount
        self.globalHotkey = c.globalHotkey
        self.logLevel = c.logLevel
        self.aiApiKey = apiKey
        self.aiGrokAPIKey = grokAPIKey
        self.aiProvider = aiConfig.provider
        self.aiGrokModelId = aiConfig.grokModelId
        self.aiGrokThinkingLevel = aiConfig.grokThinkingLevel
        self.aiBaseURL = aiConfig.baseURL
        self.aiProxyURL = aiConfig.proxyURL
        self.aiTimeoutSeconds = aiConfig.timeoutSeconds
        self.aiDefaultModel = aiConfig.defaultModelId
        self.aiThinkingLevel = aiConfig.thinkingLevel
        self.aiQuickHotkey = aiConfig.quickChatHotkey
        self.aiQuickHideOnBlur = aiConfig.quickChatHideOnBlur
        self.aiAutoFollowUp = aiConfig.autoFollowUpEnabled
        self.aiSystemPrompt = aiConfig.systemPrompt
    }
}

struct SettingsDialogView: View {
    @ObservedObject var state: AppState
    @ObservedObject var ai: AIController
    @Environment(\.dismiss) private var dismiss
    @StateObject private var draft: SettingsDraft

    init(state: AppState) {
        self.state = state
        let controller = state.ai
        self.ai = controller
        _draft = StateObject(wrappedValue: SettingsDraft(config: state.repo.config, aiConfig: controller.config, apiKey: controller.apiKey, grokAPIKey: controller.grokAPIKey))
    }

    var body: some View {
        let pal = state.palette
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    navCategoryRow(idx: 0, icon: "paintbrush", title: "外观与主题", pal: pal)
                    navCategoryRow(idx: 1, icon: "folder", title: "会话与恢复", pal: pal)
                    navCategoryRow(idx: 2, icon: "gearshape", title: "系统与热键", pal: pal)
                    navCategoryRow(idx: 3, icon: "sparkles", title: "AI 与模型", pal: pal)
                    Spacer()
                }
                .padding(10)
                .frame(width: 176)
                .background(Color(hex: pal.bgCard))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                .cornerRadius(10)

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 12) {
                        if draft.selectedPage == 0 {
                            appearancePage(pal: pal)
                        } else if draft.selectedPage == 1 {
                            sessionPage(pal: pal)
                        } else if draft.selectedPage == 2 {
                            systemPage(pal: pal)
                        } else {
                            aiPage(pal: pal)
                        }
                    }
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1)))
                Button("保存设置") { saveAndClose() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1)))
            }
        }
        .padding(18)
        .frame(width: 900, height: 540)
        .background(Color(hex: pal.bgWin))
        .preferredColorScheme(pal.isDark ? .dark : .light)
    }

    @ViewBuilder
    private func navCategoryRow(idx: Int, icon: String, title: String, pal: ThemePalette) -> some View {
        let active = draft.selectedPage == idx
        let fs = state.fontSize
        Button {
            draft.selectedPage = idx
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: max(12, fs - 1)))
                    .foregroundColor(Color(hex: active ? pal.textStrong : pal.icon))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: max(12, fs - 1), weight: active ? .semibold : .regular))
                    .foregroundColor(Color(hex: active ? pal.textStrong : pal.text))
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(active ? Color(hex: pal.accentTint) : Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(active ? Color(hex: pal.accent).opacity(pal.isDark ? 0.45 : 0.30) : Color.clear, lineWidth: 1)
            )
            .cornerRadius(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func settingsCard<Content: View>(title: String, subtitle: String, pal: ThemePalette, @ViewBuilder content: () -> Content) -> some View {
        let fs = state.fontSize
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: fs + 2, weight: .semibold))
                .foregroundColor(Color(hex: pal.textStrong))
            Text(subtitle)
                .font(.system(size: max(11, fs - 2)))
                .foregroundColor(Color(hex: pal.textSec))
                .padding(.bottom, 8)

            VStack(alignment: .leading, spacing: 14) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: pal.bgCard))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
            .cornerRadius(10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func appearancePage(pal: ThemePalette) -> some View {
        settingsCard(title: "外观与主题", subtitle: "自定义界面字号、GitHub 浅色与 JetBrains IDEA 深色主题及窗口行为", pal: pal) {
            settingRow(title: "界面字号 (px)", desc: "调整界面文字与表格行高 (12 ~ 20)", pal: pal) {
                NumericStepperView(value: $draft.fontSize, range: 12...20, palette: pal, fontSize: state.fontSize)
            }

            Divider().background(Color(hex: pal.divider))

            settingRow(title: "界面主题", desc: "支持跟随系统或按时间段自动切换", pal: pal) {
                Picker("", selection: $draft.themeMode) {
                    ForEach(ThemeMode.allCases) { m in
                        Text(m.displayName).tag(m.rawValue)
                    }
                }
                .labelsHidden()
            }

            if draft.themeMode == "schedule" {
                Divider().background(Color(hex: pal.divider))
                settingRow(title: "深色时间段 (24 小时制)", desc: "每日定时自动切换为深色主题", pal: pal) {
                    HStack(spacing: 6) {
                        NumericStepperView(value: $draft.darkStartHour, range: 0...23, palette: pal, fontSize: state.fontSize)
                        Text("至")
                            .font(.system(size: max(12, state.fontSize - 1)))
                            .foregroundColor(Color(hex: pal.textSec))
                        NumericStepperView(value: $draft.darkEndHour, range: 0...23, palette: pal, fontSize: state.fontSize)
                    }
                }
            }

            Divider().background(Color(hex: pal.divider))

            Toggle("启动工作区后自动隐藏主窗口", isOn: $draft.hideAfterLaunch)
                .font(.system(size: max(12, state.fontSize - 1)))
                .foregroundColor(Color(hex: pal.text))
        }
    }

    @ViewBuilder
    private func sessionPage(pal: ThemePalette) -> some View {
        settingsCard(title: "会话与恢复", subtitle: "调整近期历史扫描上限、静默备份频率与分类限流数量", pal: pal) {
            settingRow(title: "自动快照频率 (分钟)", desc: "定时备份近期活动文档列表到 AutoSave.txt", pal: pal) {
                NumericStepperView(value: $draft.autoSaveInterval, range: 1...60, palette: pal, fontSize: state.fontSize)
            }
            Divider().background(Color(hex: pal.divider))
            settingRow(title: "最近历史扫描上限", desc: "Spotlight 近期文档最大展示条目数", pal: pal) {
                NumericStepperView(value: $draft.maxScanFiles, range: 10...200, palette: pal, fontSize: state.fontSize)
            }
            Divider().background(Color(hex: pal.divider))
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("分类限流恢复数量")
                        .font(.system(size: max(12, state.fontSize - 1), weight: .semibold))
                        .foregroundColor(Color(hex: pal.text))
                    Text("⚡ 恢复会话时各类型最多打开数量 (Word / Excel / PPT / PDF)")
                        .font(.system(size: max(11, state.fontSize - 2.5)))
                        .foregroundColor(Color(hex: pal.textSec))
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 16) {
                    restoreLimitItem(label: "Word (DOC)", value: $draft.restoreWpsCount, pal: pal)
                    restoreLimitItem(label: "Excel (XLS)", value: $draft.restoreEtCount, pal: pal)
                    restoreLimitItem(label: "PPT", value: $draft.restoreWppCount, pal: pal)
                    restoreLimitItem(label: "PDF", value: $draft.restorePdfCount, pal: pal)
                }
            }
        }
    }

    @ViewBuilder
    private func systemPage(pal: ThemePalette) -> some View {
        let conflict = HotkeyHelper.checkConflict(draft.globalHotkey, otherHotkey: draft.aiQuickHotkey)
        settingsCard(title: "系统与热键", subtitle: "配置全局呼出热键、关闭行为与可观测性运行日志级别", pal: pal) {
            settingRow(
                title: "全局唤醒快捷键",
                desc: "点击右侧框后直接按下组合键录制",
                tip: "默认 Ctrl+Cmd+W。点击录制框后直接按下组合键（如 ⌥Space 或 ⌘⇧Space），按 Backspace 或点击 × 可清空禁用。",
                pal: pal
            ) {
                VStack(alignment: .trailing, spacing: 4) {
                    ShortcutRecorderField(
                        shortcut: $draft.globalHotkey,
                        placeholder: "点击录制 (如 Ctrl+Cmd+W)",
                        pal: pal,
                        fontSize: state.fontSize
                    )
                    if conflict.level != "ok" {
                        Text(conflict.message)
                            .font(.system(size: max(10.5, state.fontSize - 3)))
                            .foregroundColor(Color(hex: conflict.level == "error" ? pal.danger : pal.textSec))
                    }
                }
            }

            Divider().background(Color(hex: pal.divider))

            Toggle("点击窗口关闭按钮时最小化到菜单栏（不退出应用）", isOn: $draft.minimizeOnClose)
                .font(.system(size: max(12, state.fontSize - 1)))
                .foregroundColor(Color(hex: pal.text))

            Divider().background(Color(hex: pal.divider))

            settingRow(
                title: "运行日志级别",
                desc: "默认 Silent 不生成日志文件",
                tip: "排查问题时可切换为 Info 或 Debug（日志保存在应用数据目录的 workspace_manager.log）。",
                pal: pal
            ) {
                Picker("", selection: $draft.logLevel) {
                    ForEach(LogLevel.allCases) { lvl in
                        Text(lvl.displayName).tag(lvl.rawValue)
                    }
                }
                .labelsHidden()
            }
        }
    }

    @ViewBuilder
    private func aiPage(pal: ThemePalette) -> some View {
        let aiConflict = HotkeyHelper.checkConflict(draft.aiQuickHotkey, otherHotkey: draft.globalHotkey)
        settingsCard(
            title: "当前供应商",
            subtitle: draft.aiProvider == .grok
                ? "Grok 密钥只写入钥匙串账户 grok_api_key。已有对话保持自己的供应商。"
                : "Gemini 密钥保存在登录钥匙串。已有对话保持自己的供应商。",
            pal: pal
        ) {
            settingRow(title: "默认供应商", desc: "新建对话和 Quick Chat 使用的接口。", pal: pal) {
                Picker("", selection: $draft.aiProvider) {
                    ForEach(AIProvider.allCases, id: \.self) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .labelsHidden()
                .onChange(of: draft.aiProvider) { _ in
                    draft.aiTestStatus = ""
                }
            }

            Divider().background(Color(hex: pal.divider))

            if draft.aiProvider == .grok {
                settingRow(title: "Grok 账号", desc: "使用 SuperGrok 或 X Premium 订阅，不走 API 充值。", pal: pal) {
                    VStack(alignment: .trailing, spacing: 6) {
                        if ai.grokSignedIn {
                            HStack(spacing: 8) {
                                Text(ai.grokAccountLabel.isEmpty ? "已登录" : ai.grokAccountLabel)
                                    .font(.system(size: max(12, state.fontSize - 1)))
                                    .foregroundColor(Color(hex: pal.textStrong))
                                    .lineLimit(1)
                                Button("退出登录") {
                                    let account = ai.grokAccountLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                                    let who = account.isEmpty || account == "已登录" ? "当前 Grok 账号" : account
                                    let alert = NSAlert()
                                    alert.messageText = "退出 Grok 登录"
                                    alert.informativeText = "确定退出 \(who) 吗？退出后对话会改用 API Key；没有 Key 时将无法继续使用 Grok。"
                                    alert.alertStyle = .warning
                                    alert.addButton(withTitle: "取消")
                                    alert.addButton(withTitle: "退出登录")
                                    guard alert.runModal() == .alertSecondButtonReturn else { return }
                                    ai.signOutOfGrok()
                                }
                                .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(11, state.fontSize - 2)))
                            }
                        } else {
                            Button(ai.grokLoginBusy ? "登录中..." : "用 Grok 账号登录") {
                                ai.signInToGrok()
                            }
                            .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(11, state.fontSize - 2)))
                            .disabled(ai.grokLoginBusy)
                        }
                        if !ai.grokLoginHint.isEmpty {
                            Text(ai.grokLoginHint)
                                .font(.system(size: max(11, state.fontSize - 2)))
                                .foregroundColor(Color(hex: pal.textSec))
                                .multilineTextAlignment(.trailing)
                                .textSelection(.enabled)
                                .frame(width: 280, alignment: .trailing)
                        }
                    }
                }

                Divider().background(Color(hex: pal.divider))

                settingRow(title: "Grok API Key", desc: "没有订阅登录时才使用，按量计费。只写入钥匙串。", pal: pal) {
                    VStack(alignment: .trailing, spacing: 6) {
                        HStack(spacing: 6) {
                            SecureField("xai-...", text: $draft.aiGrokAPIKey)
                                .textFieldStyle(.plain)
                                .clearInputOnEscape($draft.aiGrokAPIKey)
                                .font(.system(size: max(12, state.fontSize - 1)))
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .background(Color(hex: pal.bgElevated))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                                .cornerRadius(6)
                            Button("测试") {
                                let key = draft.aiGrokAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                                let proxy = draft.aiProxyURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                let timeout = draft.aiTimeoutSeconds
                                guard !key.isEmpty else {
                                    draft.aiTestStatus = "请先输入 API Key"
                                    return
                                }
                                draft.aiTesting = true
                                draft.aiTestStatus = ""
                                Task {
                                    do {
                                        let ids = try await GrokClient.fetchModels(
                                            apiKey: key,
                                            proxyURL: proxy,
                                            timeoutSeconds: timeout
                                        )
                                        await MainActor.run {
                                            ai.applyFetchedGrokModels(ids)
                                            if !ids.contains(draft.aiGrokModelId), let first = ids.first {
                                                draft.aiGrokModelId = first
                                            }
                                            draft.aiTesting = false
                                            draft.aiTestStatus = "连接成功，已同步 \(ids.count) 个可用模型"
                                        }
                                    } catch {
                                        await MainActor.run {
                                            draft.aiTesting = false
                                            draft.aiTestStatus = "连接失败：\(error.localizedDescription)"
                                        }
                                    }
                                }
                            }
                            .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(11, state.fontSize - 2)))
                            .disabled(draft.aiTesting)
                        }
                        .frame(width: 280, alignment: .trailing)
                        if !draft.aiTestStatus.isEmpty {
                            Text(draft.aiTestStatus)
                                .font(.system(size: max(11, state.fontSize - 2.5)))
                                .foregroundColor(Color(hex: draft.aiTestStatus.hasPrefix("连接成功") ? pal.accent : pal.danger))
                                .multilineTextAlignment(.trailing)
                                .frame(width: 280, alignment: .trailing)
                        }
                    }
                    .frame(width: 280, alignment: .trailing)
                }
            } else {
                settingRow(title: "Gemini API Key", desc: "保存在登录钥匙串的 gemini_api_key，不写入会话或配置。", pal: pal) {
                    VStack(alignment: .trailing, spacing: 6) {
                        HStack(spacing: 6) {
                            SecureField("AIza...", text: $draft.aiApiKey)
                                .clearInputOnEscape($draft.aiApiKey)
                                .textFieldStyle(.plain)
                                .font(.system(size: max(12, state.fontSize - 1)))
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .background(Color(hex: pal.bgElevated))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                                .cornerRadius(6)
                            if draft.aiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button("导入") {
                                    let imported = KeychainHelper.importFromLegacyKeychain()
                                    if !imported.isEmpty {
                                        draft.aiApiKey = imported
                                        draft.aiTestStatus = "已从旧钥匙串导入，点击「保存设置」即可使用"
                                    } else {
                                        draft.aiTestStatus = "未在旧钥匙串中找到已保存的 API Key"
                                    }
                                }
                                .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(11, state.fontSize - 2)))
                                .help("从旧钥匙串导入")
                            }
                            Button("测试") {
                                let key = draft.aiApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                                let base = draft.aiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                let proxy = draft.aiProxyURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                let timeout = draft.aiTimeoutSeconds
                                guard !key.isEmpty else {
                                    draft.aiTestStatus = "请先输入 API Key"
                                    return
                                }
                                draft.aiTesting = true
                                draft.aiTestStatus = ""
                                Task {
                                    do {
                                        let models = try await GeminiClient.fetchAvailableModels(
                                            apiKey: key,
                                            baseURL: base,
                                            proxyURL: proxy,
                                            timeoutSeconds: timeout
                                        )
                                        await MainActor.run {
                                            ai.applyFetchedModels(models)
                                            draft.aiTesting = false
                                            draft.aiTestStatus = "连接成功，已同步 \(models.count) 个可用模型"
                                        }
                                    } catch {
                                        await MainActor.run {
                                            draft.aiTesting = false
                                            draft.aiTestStatus = "连接失败：\(error.localizedDescription)"
                                        }
                                    }
                                }
                            }
                            .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(11, state.fontSize - 2)))
                            .disabled(draft.aiTesting)
                        }
                        .frame(width: 280, alignment: .trailing)
                        if !draft.aiTestStatus.isEmpty {
                            Text(draft.aiTestStatus)
                                .font(.system(size: max(11, state.fontSize - 2.5)))
                                .foregroundColor(Color(hex: draft.aiTestStatus.hasPrefix("连接成功") ? pal.accent : pal.danger))
                                .multilineTextAlignment(.trailing)
                                .frame(width: 280, alignment: .trailing)
                        }
                    }
                    .frame(width: 280, alignment: .trailing)
                }

                Divider().background(Color(hex: pal.divider))

                settingRow(
                    title: "API Base URL",
                    desc: "Gemini 官方地址，也可填兼容网关。",
                    pal: pal
                ) {
                    TextField("https://generativelanguage.googleapis.com", text: $draft.aiBaseURL)
                        .textFieldStyle(.plain)
                        .clearInputOnEscape($draft.aiBaseURL)
                        .font(.system(size: max(12, state.fontSize - 1)))
                        .padding(.horizontal, 10)
                        .frame(width: 280, height: 30)
                        .background(Color(hex: pal.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                        .cornerRadius(6)
                }

                Divider().background(Color(hex: pal.divider))

                Toggle("AI 回复后自动提炼下一步追问建议（点击填入可编辑）", isOn: $draft.aiAutoFollowUp)
                    .font(.system(size: max(12, state.fontSize - 1)))
                    .foregroundColor(Color(hex: pal.text))
            }
        }

        settingsCard(
            title: "所有供应商共用",
            subtitle: "下面两项不随 Gemini / Grok 切换，两边的请求都使用这里的值。",
            pal: pal
        ) {
            settingRow(
                title: "AI 专用代理 (HTTP / SOCKS5)",
                desc: "Gemini 和 Grok 的请求都走这里，留空则跟随系统代理。",
                tip: "例如 http://127.0.0.1:7890 或 socks5://127.0.0.1:7890，也可直接填 127.0.0.1:7890。",
                pal: pal
            ) {
                TextField("如 http://127.0.0.1:7890", text: $draft.aiProxyURL)
                    .textFieldStyle(.plain)
                    .clearInputOnEscape($draft.aiProxyURL)
                    .font(.system(size: max(12, state.fontSize - 1)))
                    .padding(.horizontal, 10)
                    .frame(width: 280, height: 30)
                    .background(Color(hex: pal.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                    .cornerRadius(6)
            }

            Divider().background(Color(hex: pal.divider))

            settingRow(
                title: "请求超时 (秒)",
                desc: "长回复或大文件分析建议 120 ~ 300 秒。",
                pal: pal
            ) {
                NumericStepperView(value: $draft.aiTimeoutSeconds, range: 30...600, palette: pal, fontSize: state.fontSize)
            }
        }

        settingsCard(
            title: "Quick Chat 与提示词",
            subtitle: "与供应商无关，主窗口和快速提问共用。",
            pal: pal
        ) {
            settingRow(
                title: "Quick Chat 全局热键",
                desc: "点击右侧框后直接按下组合键录制（默认 Ctrl+Alt+Space）",
                tip: "随时随地呼出独立 Quick Chat 浮窗，不弹主窗口。按 Backspace 或点击 × 可禁用。",
                pal: pal
            ) {
                VStack(alignment: .trailing, spacing: 4) {
                    ShortcutRecorderField(
                        shortcut: $draft.aiQuickHotkey,
                        placeholder: "点击录制 (如 Ctrl+Alt+Space)",
                        pal: pal,
                        fontSize: state.fontSize
                    )
                    if aiConflict.level != "ok" {
                        Text(aiConflict.message)
                            .font(.system(size: max(10.5, state.fontSize - 3)))
                            .foregroundColor(Color(hex: aiConflict.level == "error" ? pal.danger : pal.textSec))
                    }
                }
            }

            Divider().background(Color(hex: pal.divider))

            Toggle("呼出 Quick Chat 后失去焦点自动隐藏（类 Alfred / Spotlight 体验）", isOn: $draft.aiQuickHideOnBlur)
                .font(.system(size: max(12, state.fontSize - 1)))
                .foregroundColor(Color(hex: pal.text))

            Divider().background(Color(hex: pal.divider))

            VStack(alignment: .leading, spacing: 6) {
                Text("系统提示词 (System Prompt)")
                    .font(.system(size: max(12, state.fontSize - 1), weight: .semibold))
                    .foregroundColor(Color(hex: pal.text))
                TextEditor(text: $draft.aiSystemPrompt)
                    .font(.system(size: max(11.5, state.fontSize - 2)))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 88)
                    .background(Color(hex: pal.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                    .cornerRadius(6)
            }
        }
    }

    @ViewBuilder
    private func restoreLimitItem(label: String, value: Binding<Int>, pal: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: max(11, state.fontSize - 2.5), weight: .medium))
                .foregroundColor(Color(hex: pal.textSec))
                .fixedSize()
            NumericStepperView(value: value, range: 0...20, palette: pal, fontSize: state.fontSize)
        }
    }

    @ViewBuilder
    private func settingRow<Right: View>(title: String, desc: String, tip: String? = nil, pal: ThemePalette, @ViewBuilder right: () -> Right) -> some View {
        let fs = state.fontSize
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: max(12, fs - 1), weight: .semibold))
                        .foregroundColor(Color(hex: pal.text))
                    if let tip = tip {
                        HelpTipButton(tip: tip, palette: pal, fontSize: fs)
                    }
                }
                Text(desc)
                    .font(.system(size: max(11, fs - 2.5)))
                    .foregroundColor(Color(hex: pal.textSec))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            right()
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: 280, alignment: .trailing)
        }
    }

    private func saveAndClose() {
        let maxScanChanged = state.repo.config.maxScanFiles != draft.maxScanFiles
        var c = state.repo.config
        c.fontSize = draft.fontSize
        c.themeMode = draft.themeMode
        c.darkStartHour = draft.darkStartHour
        c.darkEndHour = draft.darkEndHour
        c.hideAfterLaunch = draft.hideAfterLaunch
        c.minimizeOnClose = draft.minimizeOnClose
        c.autoSaveInterval = draft.autoSaveInterval
        c.maxScanFiles = draft.maxScanFiles
        c.restoreWpsCount = draft.restoreWpsCount
        c.restoreEtCount = draft.restoreEtCount
        c.restoreWppCount = draft.restoreWppCount
        c.restorePdfCount = draft.restorePdfCount
        c.globalHotkey = draft.globalHotkey.trimmingCharacters(in: .whitespacesAndNewlines)
        c.logLevel = draft.logLevel
        state.repo.config = c
        state.repo.saveConfig()
        AppLogger.shared.configure(dataDir: state.repo.baseDir, levelName: c.logLevel)
        state.refreshTheme()
        state.reconfigureTimers()
        state.registerGlobalHotkey()
        ai.updateCredentialsAndConfig(
            apiKey: draft.aiApiKey,
            baseURL: draft.aiBaseURL,
            proxyURL: draft.aiProxyURL,
            timeoutSeconds: draft.aiTimeoutSeconds,
            defaultModel: draft.aiDefaultModel,
            thinking: draft.aiThinkingLevel,
            quickHotkey: draft.aiQuickHotkey,
            quickHideOnBlur: draft.aiQuickHideOnBlur,
            autoFollowUpEnabled: draft.aiAutoFollowUp,
            systemPrompt: draft.aiSystemPrompt,
            provider: draft.aiProvider,
            grokModelId: draft.aiGrokModelId,
            grokThinkingLevel: draft.aiGrokThinkingLevel,
            grokAPIKey: draft.aiGrokAPIKey
        )
        state.registerQuickChatHotkey()
        state.statusBarController?.rebuildMenu()
        if maxScanChanged {
            state.refreshHistoryTab()
        }
        state.objectWillChange.send()
        dismiss()
    }
}

private final class HelpTipState: ObservableObject {
    @Published var isPresented: Bool = false
}

private struct HelpTipButton: View {
    let tip: String
    let palette: ThemePalette
    let fontSize: CGFloat
    @StateObject private var pop = HelpTipState()

    var body: some View {
        Button {
            pop.isPresented.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: max(11.5, fontSize - 2)))
                .foregroundColor(Color(hex: pop.isPresented ? palette.accent : palette.textMuted))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tip)
        .popover(isPresented: $pop.isPresented, arrowEdge: .bottom) {
            Text(tip)
                .font(.system(size: max(11.5, fontSize - 2)))
                .foregroundColor(Color(hex: palette.text))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 260, alignment: .leading)
                .padding(12)
                .background(Color(hex: palette.bgCard))
        }
    }
}

private final class NumericInputState: ObservableObject {
    @Published var text: String = ""
}

struct NumericStepperView: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let palette: ThemePalette
    var fontSize: CGFloat = 14
    @StateObject private var input = NumericInputState()
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            Button("−") {
                commitText()
                if value > range.lowerBound {
                    value -= 1
                    input.text = String(value)
                }
            }
            .buttonStyle(.plain)
            .frame(width: 26, height: 28)

            TextField("", text: $input.text)
                .textFieldStyle(.plain)
                .clearInputOnEscape($input.text)
                .font(.system(size: max(12, fontSize - 1), weight: .medium).monospacedDigit())
                .multilineTextAlignment(.center)
                .frame(width: 36, height: 28)
                .focused($isFocused)
                .onChange(of: input.text) { newVal in
                    let digits = newVal.filter { $0.isNumber }
                    if digits != newVal {
                        input.text = digits
                    }
                    if let n = Int(digits), range.contains(n) {
                        value = n
                    }
                }
                .onSubmit {
                    commitText()
                }
                .onChange(of: isFocused) { focused in
                    if !focused {
                        commitText()
                    }
                }

            Button("+") {
                commitText()
                if value < range.upperBound {
                    value += 1
                    input.text = String(value)
                }
            }
            .buttonStyle(.plain)
            .frame(width: 26, height: 28)
        }
        .foregroundColor(Color(hex: palette.text))
        .background(Color(hex: palette.bgElevated))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(hex: isFocused ? palette.focusBorder : palette.border), lineWidth: 1)
        )
        .cornerRadius(6)
        .onAppear {
            input.text = String(value)
        }
        .onChange(of: value) { newVal in
            if !isFocused {
                input.text = String(newVal)
            }
        }
    }

    private func commitText() {
        if let n = Int(input.text) {
            let clamped = min(range.upperBound, max(range.lowerBound, n))
            value = clamped
            input.text = String(clamped)
        } else {
            input.text = String(value)
        }
    }
}

struct HelpDialogView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let pal = state.palette
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("快捷键与使用说明")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(hex: pal.textStrong))
                Spacer()
                Text("v\(APP_VERSION)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(hex: pal.badgeText))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color(hex: pal.badgeBg))
                    .cornerRadius(8)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    helpGroup("1. 全局与窗口控制", [
                        ("全局唤醒 / 隐藏主窗口", state.repo.config.globalHotkey),
                        ("全局呼出 Quick Chat (AI 快速提问)", state.ai.config.quickChatHotkey),
                        ("关闭预览/重命名、清空过滤或隐藏主窗口", "Esc"),
                        ("打开设置选项", "⌘,"),
                        ("查看使用帮助", "⌘?"),
                        ("完全退出软件", "⌘Q")
                    ], pal: pal)

                    helpGroup("2. 导航与全键盘检索", [
                        ("切换「工作区管理 / 最近历史 / AI 助手」", "⌃Tab / ⇧⌘1 / ⇧⌘2 / ⇧⌘3"),
                        ("快速切换第 1~9 个工作区 / AI 会话（按住 ⌘ 显示角标）", "⌘1 ~ ⌘9"),
                        ("新建工作区 / 新建 AI 对话", "⌘N"),
                        ("聚焦当前页搜索 / 过滤框", "⌘F"),
                        ("在文件列表中直接打字即时过滤", "直接打字"),
                        ("折叠 / 展开左侧栏（工作区 / AI 会话）", "⌘B"),
                        ("快速聚焦文件列表（无选中时自动选首行）", "⌘L"),
                        ("上下切换工作区 / AI 会话（AI 输入框可用 ⌥⌘↑/↓）", "↑ / ↓"),
                        ("刷新当前列表 / 刷新 AI 模型", "⌘R")
                    ], pal: pal)

                    helpGroup("3. 工作区与文件操作", [
                        ("重命名当前工作区 / 单选磁盘原文件", "⌥↩"),
                        ("添加文件或文件夹到工作区", "⌘O"),
                        ("上移 / 下移选中文件顺序", "⌥↑ / ⌥↓"),
                        ("跨工作区移动 / 复制文件（拖拽）", "拖放 / ⌥+拖放"),
                        ("打开选中文件 / 启动工作区", "↩"),
                        ("原生 Quick Look 快速预览", "Space"),
                        ("在访达中定位选中文件", "⌘↩"),
                        ("从工作区移除记录（不删原文件）", "⌫"),
                        ("撤销移除、调序或排序保存", "⌘Z")
                    ], pal: pal)

                    helpGroup("4. 会话恢复与剪贴板", [
                        ("将当前选中或过滤文件保存为新工作区", "⌘S"),
                        ("按分类限流恢复最近会话", "⇧⌘R"),
                        ("全选当前列表", "⌘A"),
                        ("复制选中文件对象 / 复制文件路径", "⌘C / ⌘⇧C"),
                        ("粘贴路径或文件到当前工作区", "⌘V")
                    ], pal: pal)

                    helpGroup("5. Everything 风格检索语法", [
                        ("拼音 / 首字母", "直接输入全拼或首字母（如 tjbg / tijian）"),
                        ("多条件组合", "空格 = 与，| = 或，! = 排除（如 pdf !2024）"),
                        ("按扩展名筛选", "ext:pdf 或 ext:doc,wps"),
                        ("按完整路径筛选", "path:目录名 或输入 /"),
                        ("跨全部工作区检索", "all:关键词（或当前工作区 0 命中时一键查看）")
                    ], pal: pal)

                    helpGroup("6. AI 助手与富媒体渲染", [
                        ("主窗口发送 / 换行", "↩ 发送 / ⇧↩ 或 ⌥↩ 换行"),
                        ("Quick Chat 浮窗发送 / 关闭", "↩ 发送 / Esc 关闭"),
                        ("添加图片或文件附件", "⌘V 粘贴 / 拖放至会话任意区域 / +工作区文件"),
                        ("管理大量已选附件", "+工作区文件 → 已附加(N) / 清空或筛选移除"),
                        ("长会话快捷导航与首尾直达", "左侧提问圆点轨道（悬停预览/按天折叠）· 右下角顶/底跳转"),
                        ("切换模型 / 思考深度 / 联网搜索", "顶部模型下拉 / 低·中·高 / 联网开关"),
                        ("猜你想问续问建议", "点击填入编辑（非默认时追加），⌘点击直接发送"),
                        ("API Key 安全存储", "Gemini 与 Grok 密钥都在登录钥匙串；不写入会话或配置"),
                        ("富媒体 Markdown", "KaTeX 公式、Mermaid 图表（支持放大窗口）、语法高亮、Callout、脚注与视频浮窗")
                    ], pal: pal)
                }
            }

            HStack {
                Button("查看更新日志") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        state.showChangelogSheet = true
                    }
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 13))
                Spacer()
                Button("关闭") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 13))
            }
        }
        .padding(18)
        .frame(width: 560, height: 460)
        .background(Color(hex: pal.bgWin))
        .preferredColorScheme(pal.isDark ? .dark : .light)
    }

    @ViewBuilder
    private func helpGroup(_ title: String, _ rows: [(String, String)], pal: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(hex: pal.textStrong))
            VStack(spacing: 4) {
                ForEach(rows, id: \.0) { r in
                    HStack {
                        Text(r.0)
                            .font(.system(size: 12.5))
                            .foregroundColor(Color(hex: pal.text))
                        Spacer()
                        Text(r.1)
                            .font(.system(size: 12, weight: .medium).monospaced())
                            .foregroundColor(Color(hex: pal.textSec))
                    }
                    .padding(.vertical, 3)
                }
            }
            .padding(12)
            .background(Color(hex: pal.bgCard))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.borderLight), lineWidth: 1))
            .cornerRadius(8)
        }
    }
}

struct ChangelogDialogView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let pal = state.palette
        VStack(alignment: .leading, spacing: 12) {
            Text("更新日志")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Color(hex: pal.textStrong))

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(CHANGELOG_ENTRIES) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("v\(entry.version)")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(Color(hex: pal.accentText))
                                Text(entry.date)
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(hex: pal.textSec))
                            }
                            ForEach(entry.items, id: \.self) { item in
                                Text("• \(item)")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(Color(hex: pal.text))
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: pal.bgCard))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                        .cornerRadius(8)
                    }
                }
            }

            HStack {
                Spacer()
                Button("关闭") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 13))
            }
        }
        .padding(18)
        .frame(width: 600, height: 460)
        .background(Color(hex: pal.bgWin))
        .preferredColorScheme(pal.isDark ? .dark : .light)
    }
}

private final class NoteDraft: ObservableObject {
    @Published var text: String = ""
}

struct NoteEditorDialogView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var draft = NoteDraft()

    var body: some View {
        let pal = state.palette
        let targets = state.noteEditorTargetPaths ?? []
        VStack(alignment: .leading, spacing: 12) {
            Text(targets.count > 1 ? "批量编辑备注（已选 \(targets.count) 项）" : "编辑文件备注")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Color(hex: pal.textStrong))

            Text("留空保存即可清除备注；支持通过文件名过滤框按拼音或关键字检索。")
                .font(.system(size: 12))
                .foregroundColor(Color(hex: pal.textSec))

            TextField("例如：已读、已完成、待归档...", text: $draft.text)
                .textFieldStyle(.plain)
                .clearInputOnEscape($draft.text)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(Color(hex: pal.bgCard))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                .onSubmit { save() }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 13))
                Button("保存") { save() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 13))
            }
        }
        .padding(18)
        .frame(width: 420)
        .background(Color(hex: pal.bgWin))
        .preferredColorScheme(pal.isDark ? .dark : .light)
        .onAppear {
            draft.text = state.noteEditorInitialText
        }
    }

    private func save() {
        if let targets = state.noteEditorTargetPaths {
            state.saveNotes(for: targets, note: draft.text)
        }
        dismiss()
    }
}

private final class SaveWsDraft: ObservableObject {
    @Published var name: String = ""
}

struct SaveHistoryWorkspaceDialogView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var draft = SaveWsDraft()

    private var sourceSummary: String {
        if state.activeTab == .history {
            let selCount = state.filteredHistoryEntries.filter { state.selectedHistoryPaths.contains($0.path) }.count
            if selCount > 0 {
                return "来源：最近历史中选中的 \(selCount) 项文件"
            }
            if !state.histFilterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "来源：最近历史过滤出的 \(state.filteredHistoryEntries.count) 项文件"
            }
            return "来源：当前最近历史全部 \(state.filteredHistoryEntries.count) 项文件"
        } else {
            let wsName = state.selectedWorkspaceName.isEmpty ? "当前工作区" : state.selectedWorkspaceName
            let selCount = state.filteredWsEntries.filter { state.selectedWsPaths.contains($0.path) }.count
            if selCount > 0 {
                return "来源：工作区「\(wsName)」中选中的 \(selCount) 项文件"
            }
            if !state.wsFilterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "来源：工作区「\(wsName)」过滤出的 \(state.filteredWsEntries.count) 项文件"
            }
            return "来源：工作区「\(wsName)」的全部 \(state.filteredWsEntries.count) 项文件"
        }
    }

    var body: some View {
        let pal = state.palette
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(state.activeTab == .history ? "保存为新工作区" : "另存为新工作区")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(hex: pal.textStrong))

                Text(sourceSummary)
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: pal.textSec))
            }

            TextField("输入新工作区名称...", text: $draft.name)
                .textFieldStyle(.plain)
                .clearInputOnEscape($draft.name)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(Color(hex: pal.bgCard))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                .onSubmit { save() }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 13))
                Button("保存") { save() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 13))
                    .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 400)
        .background(Color(hex: pal.bgWin))
        .preferredColorScheme(pal.isDark ? .dark : .light)
        .onAppear {
            if state.activeTab == .history {
                draft.name = suggestedHistoryWorkspaceName()
            } else {
                let df = DateFormatter()
                df.dateFormat = "MMdd-HHmm"
                let base = state.selectedWorkspaceName.isEmpty ? "工作区" : state.selectedWorkspaceName
                let copyCandidate = "\(base)-副本"
                let exists = state.workspaces.contains { $0.name == copyCandidate }
                draft.name = exists ? "\(base)-\(df.string(from: Date()))" : copyCandidate
            }
        }
    }

    private func suggestedHistoryWorkspaceName() -> String {
        let selected = state.filteredHistoryEntries.filter { state.selectedHistoryPaths.contains($0.path) }
        let targets = selected.isEmpty ? state.filteredHistoryEntries : selected
        return HistoryWorkspaceNameSuggester.suggest(
            filterText: state.histFilterText,
            targetPaths: targets.map { $0.path },
            existingWorkspaceNames: Set(state.workspaces.map { $0.name })
        )
    }

    private func save() {
        state.saveHistoryAsNewWorkspace(name: draft.name)
        dismiss()
    }
}

struct RenameWorkspaceDialogView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var draft = SaveWsDraft()

    var body: some View {
        let pal = state.palette
        let target = state.renameWorkspaceTarget ?? ""
        VStack(alignment: .leading, spacing: 12) {
            Text("重命名工作区")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Color(hex: pal.textStrong))

            TextField("输入新工作区名称...", text: $draft.name)
                .textFieldStyle(.plain)
                .clearInputOnEscape($draft.name)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(Color(hex: pal.bgCard))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                .cornerRadius(6)
                .onSubmit { save(target: target) }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 13))
                Button("确认") { save(target: target) }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 13))
            }
        }
        .padding(18)
        .frame(width: 380)
        .background(Color(hex: pal.bgWin))
        .preferredColorScheme(pal.isDark ? .dark : .light)
        .onAppear {
            draft.name = target
        }
    }

    private func save(target: String) {
        if !target.isEmpty {
            state.renameWorkspace(oldName: target, newName: draft.name)
        }
        dismiss()
    }
}

struct RenameDiskFileDialogView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var draft = SaveWsDraft()
    @FocusState private var fieldFocused: Bool

    var body: some View {
        let pal = state.palette
        let targetPath = state.renameDiskFileTarget ?? ""
        let oldName = (targetPath as NSString).lastPathComponent
        let parentDir = (targetPath as NSString).deletingLastPathComponent
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("重命名磁盘原文件")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(hex: pal.textStrong))

                Text("将同步更新所有引用此文件的工作区；所在目录：\(parentDir)")
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: pal.textSec))
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            TextField("输入新文件名...", text: $draft.name)
                .focused($fieldFocused)
                .textFieldStyle(.plain)
                .clearInputOnEscape($draft.name)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(Color(hex: pal.bgCard))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                .cornerRadius(6)
                .onSubmit { save(oldPath: targetPath) }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 13))
                Button("确认重命名") { save(oldPath: targetPath) }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 13))
                    .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.name.trimmingCharacters(in: .whitespacesAndNewlines) == oldName)
            }
        }
        .padding(18)
        .frame(width: 420)
        .background(Color(hex: pal.bgWin))
        .preferredColorScheme(pal.isDark ? .dark : .light)
        .onAppear {
            draft.name = oldName
            DispatchQueue.main.async {
                fieldFocused = true
            }
        }
    }

    private func save(oldPath: String) {
        if !oldPath.isEmpty {
            state.renameDiskFile(oldPath: oldPath, newFileName: draft.name)
        }
        dismiss()
    }
}

private final class ShortcutRecorderState: ObservableObject {
    @Published var isRecording: Bool = false
}

private struct ShortcutRecorderField: View {
    @Binding var shortcut: String
    let placeholder: String
    let pal: ThemePalette
    let fontSize: CGFloat

    @StateObject private var recorder = ShortcutRecorderState()

    var body: some View {
        ZStack {
            ShortcutRecorderBridge(
                shortcut: $shortcut,
                isRecording: $recorder.isRecording
            )
            HStack(spacing: 6) {
                Image(systemName: recorder.isRecording ? "record.circle" : "keyboard")
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: recorder.isRecording ? pal.accent : pal.icon))
                Text(displayText)
                    .font(.system(size: max(11.5, fontSize - 1.5), weight: .medium))
                    .foregroundColor(Color(hex: recorder.isRecording ? pal.accentText : (shortcut.isEmpty ? pal.textMuted : pal.textStrong)))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .allowsHitTesting(false)
        }
        .frame(width: 200, height: 30)
        .background(Color(hex: pal.bgElevated))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(hex: recorder.isRecording ? pal.focusBorder : pal.border), lineWidth: recorder.isRecording ? 1.5 : 1)
        )
        .cornerRadius(6)
    }

    private var displayText: String {
        if recorder.isRecording {
            return "请按下组合键... (Esc 取消)"
        }
        let trimmed = shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "禁用" || trimmed.lowercased() == "none" {
            return placeholder
        }
        let formatted = HotkeyHelper.formatShortcut(trimmed)
        return formatted == trimmed ? trimmed : "\(formatted)  (\(trimmed))"
    }
}

private struct ShortcutRecorderBridge: NSViewRepresentable {
    @Binding var shortcut: String
    @Binding var isRecording: Bool

    func makeNSView(context: Context) -> ShortcutRecorderNSView {
        let v = ShortcutRecorderNSView()
        v.onRecordingChanged = { rec in
            DispatchQueue.main.async {
                self.isRecording = rec
            }
        }
        v.onShortcutCaptured = { str in
            DispatchQueue.main.async {
                self.shortcut = str
                self.isRecording = false
            }
        }
        return v
    }

    func updateNSView(_ nsView: ShortcutRecorderNSView, context: Context) {}
}

private final class ShortcutRecorderNSView: NSView {
    var onRecordingChanged: ((Bool) -> Void)?
    var onShortcutCaptured: ((String) -> Void)?
    private var isRecording = false
    private var localKeyMonitor: Any?

    override var acceptsFirstResponder: Bool { true }

    deinit {
        stopRecording()
    }

    private func startRecording() {
        guard !isRecording else { return }
        isRecording = true
        GlobalHotkeyManager.suspendAll()
        onRecordingChanged?(true)
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.isRecording else { return event }
            _ = self.handleKeyEvent(event)
            return nil
        }
    }

    private func stopRecording() {
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
        guard isRecording else { return }
        isRecording = false
        GlobalHotkeyManager.resumeAll()
        onRecordingChanged?(false)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            stopRecording()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        startRecording()
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else {
            return super.performKeyEquivalent(with: event)
        }
        return handleKeyEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        if !handleKeyEvent(event) {
            super.keyDown(with: event)
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 { // Esc
            stopRecording()
            window?.makeFirstResponder(nil)
            return true
        }
        if event.keyCode == 51 || event.keyCode == 117 { // Backspace / Delete
            stopRecording()
            onShortcutCaptured?("")
            window?.makeFirstResponder(nil)
            return true
        }
        if let str = HotkeyHelper.formatEventToHotkeyString(event) {
            stopRecording()
            onShortcutCaptured?(str)
            window?.makeFirstResponder(nil)
            return true
        }
        return true
    }
}
