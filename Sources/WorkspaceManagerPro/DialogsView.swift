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

        settingsCard(title: "软件更新", subtitle: "自动检测 GitHub Releases 新版本并支持一键下载覆盖安装", pal: pal) {
            Toggle("启动时自动检查 GitHub Releases 新版本", isOn: Binding(
                get: { state.updateController.autoCheckEnabled },
                set: { state.updateController.autoCheckEnabled = $0 }
            ))
            .font(.system(size: max(12, state.fontSize - 1)))
            .foregroundColor(Color(hex: pal.text))

            Divider().background(Color(hex: pal.divider))

            settingRow(
                title: "当前版本 v\(state.updateController.currentVersion)",
                desc: "发现新版本时可一键下载 .dmg 并覆盖当前应用后自动重启",
                pal: pal
            ) {
                Button("立即检查更新") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        state.updateController.checkForUpdatesManually(openSheet: true)
                    }
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1)))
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

