import AppKit
import SwiftUI
import WorkspaceManagerCore

private final class SettingsDraft: ObservableObject {
    @Published var selectedTab: SettingsTab = .general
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
    @Published var aiGeminiConnectionMode: GeminiConnectionMode
    @Published var aiACPName: String
    @Published var aiACPExecutablePath: String
    @Published var aiACPArgumentsText: String
    @Published var aiACPEnvironmentText: String
    @Published var aiACPSandboxEnabled: Bool
    @Published var aiACPTestStatus: String = ""
    @Published var aiACPTesting: Bool = false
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
    @Published var aiProxyTestStatus: String = ""
    @Published var aiProxyTestOK: Bool = false
    @Published var aiProxyTesting: Bool = false

    // Models table state (Glosslet-inspired single-screen overview)
    @Published var modelFilter: SettingsModelFilter = .all
    @Published var selectedModelRowId: String? = nil
    @Published var modelSyncBusy: Bool = false
    @Published var modelSyncStatus: String = ""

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
        self.aiGeminiConnectionMode = aiConfig.geminiConnectionMode
        self.aiACPName = aiConfig.acpConfig.name
        self.aiACPExecutablePath = aiConfig.acpConfig.executablePath
        self.aiACPArgumentsText = aiConfig.acpConfig.argumentsText
        self.aiACPEnvironmentText = aiConfig.acpConfig.environmentText
        self.aiACPSandboxEnabled = aiConfig.acpConfig.sandboxEnabled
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
        VStack(spacing: 0) {
            // Glosslet-inspired monochrome top icon tab bar (frees full horizontal space)
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    ForEach(SettingsTab.allCases) { tab in
                        topIconTabButton(tab, pal: pal)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .background(Color(hex: pal.bgCard))

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1)

            // Focused single-screen page content
            Group {
                if draft.selectedTab == .models {
                    modelsPage(pal: pal)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 18)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 14) {
                            switch draft.selectedTab {
                            case .general: generalPage(pal: pal)
                            case .workspace: workspacePage(pal: pal)
                            case .hotkeys: hotkeysPage(pal: pal)
                            case .models: EmptyView()
                            case .accounts: accountsPage(pal: pal)
                            case .network: networkPage(pal: pal)
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: pal.isDark ? pal.bgCard : "#FAFAFB"))

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1)

            // Unified footer action bar
            HStack(spacing: 10) {
                Text("工作区管理器 Pro · v\(APP_VERSION)")
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(Color(hex: pal.textMuted))
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                    .keyboardShortcut(.cancelAction)
                Button("保存设置") { saveAndClose() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(hex: pal.bgCard))
        }
        .frame(width: SettingsLayoutPolicy.windowWidth, height: SettingsLayoutPolicy.windowHeight)
        .background(Color(hex: pal.bgWin))
        .onAppear {
            if let page = state.settingsInitialPage {
                draft.selectedTab = SettingsTab.resolvedTab(from: page)
                state.settingsInitialPage = nil
            }
            // Clear AppKit's automatic initial focus on the first numeric TextField (界面字号)
            // so opening Settings looks calm and Esc dismisses the sheet immediately.
            DispatchQueue.main.async {
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
        .preferredColorScheme(pal.isDark ? .dark : .light)
    }

    @ViewBuilder
    private func topIconTabButton(_ tab: SettingsTab, pal: ThemePalette) -> some View {
        let active = draft.selectedTab == tab
        Button {
            draft.selectedTab = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 17, weight: active ? .semibold : .regular))
                    .foregroundStyle(Color(hex: active ? pal.accentText : pal.textSec))
                    .frame(height: 20)
                Text(tab.title)
                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                    .foregroundStyle(Color(hex: active ? pal.accentText : pal.textSec))
                    .lineLimit(1)
            }
            .frame(minWidth: 82, minHeight: 50)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(active ? Color(hex: pal.accentTint) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
    }

    // MARK: - Shared Grouped Section Helpers

    @ViewBuilder
    private func settingsSection<Content: View>(
        title: String? = nil,
        footer: String? = nil,
        pal: ThemePalette,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: pal.textSec))
                    .padding(.leading, 4)
            }

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: pal.bgCard))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
            .cornerRadius(10)

            if let footer = footer, !footer.isEmpty {
                Text(footer)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: pal.textMuted))
                    .padding(.horizontal, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func rowDivider(pal: ThemePalette) -> some View {
        Rectangle()
            .fill(Color(hex: pal.divider))
            .frame(height: 1)
            .padding(.leading, 14)
    }

    // MARK: - Tab 0: 通用

    @ViewBuilder
    private func generalPage(pal: ThemePalette) -> some View {
        settingsSection(title: "外观与窗口", pal: pal) {
            settingRow(title: "界面字号", desc: "调整列表文字和行高", pal: pal) {
                HStack(spacing: 6) {
                    NumericStepperView(value: $draft.fontSize, range: 12...20, palette: pal)
                    Text("pt")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: pal.textMuted))
                }
            }

            rowDivider(pal: pal)

            settingRow(title: "界面主题", desc: "浅色、深色、跟随系统或定时", pal: pal) {
                Picker("界面主题", selection: $draft.themeMode) {
                    ForEach(ThemeMode.allCases) { m in
                        Text(m.displayName).tag(m.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 164)
            }

            if draft.themeMode == "schedule" {
                rowDivider(pal: pal)
                settingRow(title: "深色时间段", desc: "每天自动启用深色模式", pal: pal) {
                    HStack(spacing: 6) {
                        NumericStepperView(value: $draft.darkStartHour, range: 0...23, palette: pal, fieldWidth: 34)
                        Text("时至")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: pal.textSec))
                        NumericStepperView(value: $draft.darkEndHour, range: 0...23, palette: pal, fieldWidth: 34)
                        Text("时")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: pal.textSec))
                    }
                }
            }

            rowDivider(pal: pal)

            toggleRow(
                title: "启动后自动隐藏主窗口",
                desc: "启动后驻留菜单栏，按热键唤醒",
                isOn: $draft.hideAfterLaunch,
                pal: pal
            )

            rowDivider(pal: pal)

            toggleRow(
                title: "关闭窗口时最小化到菜单栏",
                desc: "点关闭按钮不退出，保留热键",
                isOn: $draft.minimizeOnClose,
                pal: pal
            )
        }

        settingsSection(title: "诊断与更新", pal: pal) {
            settingRow(
                title: "运行日志级别",
                desc: "默认关闭，排查问题时再开启",
                tip: "日志保存在应用数据目录的 workspace_manager.log。",
                pal: pal
            ) {
                Picker("运行日志级别", selection: $draft.logLevel) {
                    ForEach(LogLevel.allCases) { lvl in
                        Text(lvl.displayName).tag(lvl.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 196)
            }

            rowDivider(pal: pal)

            toggleRow(
                title: "启动时自动检查更新",
                desc: "打开应用时自动检测新版本",
                isOn: Binding(
                    get: { state.updateController.autoCheckEnabled },
                    set: { state.updateController.autoCheckEnabled = $0 }
                ),
                pal: pal
            )

            rowDivider(pal: pal)

            settingRow(
                title: "当前版本 v\(state.updateController.currentVersion)",
                desc: "检查并下载最新版本",
                pal: pal
            ) {
                Button("检查更新") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        state.updateController.checkForUpdatesManually(openSheet: true)
                    }
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
            }

            rowDivider(pal: pal)

            settingRow(
                title: "反馈与建议",
                desc: "跳转 GitHub Issue 或发送邮件（\(FeedbackHelper.fallbackEmail)）",
                pal: pal
            ) {
                Button("反馈问题…") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        state.showFeedbackSheet = true
                    }
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
            }
        }
    }

    // MARK: - Tab 1: 工作区

    @ViewBuilder
    private func workspacePage(pal: ThemePalette) -> some View {
        settingsSection(title: "历史与备份", pal: pal) {
            settingRow(title: "自动快照频率", desc: "定期记录最近打开的文件", pal: pal) {
                HStack(spacing: 6) {
                    NumericStepperView(value: $draft.autoSaveInterval, range: 1...60, palette: pal)
                    Text("分钟")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: pal.textMuted))
                        .frame(width: 28, alignment: .leading)
                }
            }

            rowDivider(pal: pal)

            settingRow(title: "最近历史扫描上限", desc: "每个分类最多显示的条数", pal: pal) {
                HStack(spacing: 6) {
                    NumericStepperView(value: $draft.maxScanFiles, range: 10...200, palette: pal, fieldWidth: 46)
                    Text("项")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: pal.textMuted))
                        .frame(width: 28, alignment: .leading)
                }
            }
        }

        settingsSection(
            title: "分类恢复上限",
            footer: "点击「恢复上次」时，每类文件最多打开的数量（0 为跳过）。",
            pal: pal
        ) {
            HStack(spacing: 12) {
                restoreLimitItem(label: "Word (DOC)", value: $draft.restoreWpsCount, pal: pal)
                restoreLimitItem(label: "Excel (XLS)", value: $draft.restoreEtCount, pal: pal)
                restoreLimitItem(label: "PPT", value: $draft.restoreWppCount, pal: pal)
                restoreLimitItem(label: "PDF", value: $draft.restorePdfCount, pal: pal)
            }
            .padding(18)
        }
    }

    // MARK: - Tab 2: 热键

    @ViewBuilder
    private func hotkeysPage(pal: ThemePalette) -> some View {
        let conflict = HotkeyHelper.checkConflict(draft.globalHotkey, otherHotkey: draft.aiQuickHotkey)
        settingsSection(
            title: "全局快捷键",
            footer: "点击右侧录制框直接按下组合键，按 Backspace 清空禁用。",
            pal: pal
        ) {
            settingRow(
                title: "唤醒主窗口快捷键",
                desc: "任意界面一键呼出或隐藏",
                tip: "默认 Ctrl+Cmd+W。点击录制框按下组合键，按 Backspace 清空禁用。",
                pal: pal
            ) {
                VStack(alignment: .trailing, spacing: 4) {
                    ShortcutRecorderField(
                        shortcut: $draft.globalHotkey,
                        placeholder: "点击录制",
                        pal: pal
                    )
                    if conflict.level != "ok" {
                        Text(conflict.message)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: conflict.level == "error" ? pal.danger : pal.textSec))
                    }
                }
            }

            rowDivider(pal: pal)

            settingRow(
                title: "快捷提问浮窗热键",
                desc: "不切回主窗口，随时提问",
                tip: "默认 Ctrl+Alt+Space。按 Backspace 清空禁用。",
                pal: pal
            ) {
                ShortcutRecorderField(
                    shortcut: $draft.aiQuickHotkey,
                    placeholder: "点击录制",
                    pal: pal
                )
            }

            rowDivider(pal: pal)

            toggleRow(
                title: "浮窗失焦时自动隐藏",
                desc: "点击其他应用时自动收起",
                isOn: $draft.aiQuickHideOnBlur,
                pal: pal
            )
        }
    }

    // MARK: - Tab 3: 模型 (Glosslet-inspired clean full-width table)

    @ViewBuilder
    private func modelsPage(pal: ThemePalette) -> some View {
        let allRows = SettingsLayoutPolicy.buildModelRows(
            defaultProvider: draft.aiProvider,
            defaultGeminiModelId: draft.aiDefaultModel,
            defaultGrokModelId: draft.aiGrokModelId,
            geminiMode: draft.aiGeminiConnectionMode,
            geminiACPReady: ACPConfigParser.resolveExecutablePath(configured: draft.aiACPExecutablePath) != nil,
            geminiAPIKeyReady: !draft.aiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            grokSignedIn: ai.grokSignedIn,
            grokAPIKeyReady: !draft.aiGrokAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            acpModels: ai.acpModels,
            apiModels: ai.availableModels,
            grokModelIDs: ai.grokModelIDs
        )
        let rows = SettingsLayoutPolicy.filterModelRows(allRows, filter: draft.modelFilter)
        let selectedRow = rows.first { $0.id == draft.selectedModelRowId }

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("可用模型（\(rows.count)）")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(hex: pal.textSec))
                Spacer()
                Picker("筛选服务商", selection: $draft.modelFilter) {
                    ForEach(SettingsModelFilter.allCases) { f in
                        Text(f.title).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)
            }

            // Full-width table card
            VStack(spacing: 0) {
                // Header
                HStack(spacing: 0) {
                    modelHeaderCell("模型", width: 170, alignment: .leading, pal: pal)
                    modelHeaderDivider(pal: pal)
                    modelHeaderCell("来源", width: 62, alignment: .center, pal: pal)
                    modelHeaderDivider(pal: pal)
                    modelHeaderCell("思考档位", width: 132, alignment: .leading, pal: pal)
                    modelHeaderDivider(pal: pal)
                    modelHeaderCell("服务商", width: 72, alignment: .leading, pal: pal)
                    modelHeaderDivider(pal: pal)
                    modelHeaderCell("模型 ID", width: nil, alignment: .leading, pal: pal)
                    modelHeaderDivider(pal: pal)
                    modelHeaderCell("默认", width: 52, alignment: .center, pal: pal)
                }
                .frame(height: 30)
                .background(Color(hex: pal.isDark ? pal.bgElevated : "#F6F7F9"))

                Rectangle()
                    .fill(Color(hex: pal.divider))
                    .frame(height: 1)

                if rows.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "cpu")
                            .font(.system(size: 24))
                            .foregroundStyle(Color(hex: pal.textMuted))
                        Text(allRows.isEmpty ? "尚未配置可用的 AI 服务" : "当前筛选下暂无模型")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(hex: pal.textSec))
                        if allRows.isEmpty {
                            Button("前往「账号与密钥」") {
                                draft.selectedTab = .accounts
                            }
                            .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                                let isSelected = draft.selectedModelRowId == row.id
                                modelTableRow(row, isEven: idx % 2 == 0, isSelected: isSelected, pal: pal)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        draft.selectedModelRowId = row.id
                                    }
                                    .simultaneousGesture(
                                        TapGesture(count: 2).onEnded {
                                            applyDefaultModel(row)
                                        }
                                    )
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color(hex: pal.bgCard))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
            .cornerRadius(10)

            // Bottom toolbar under table (Glosslet rhythm)
            HStack(spacing: 8) {
                Button("设为默认") {
                    if let selectedRow {
                        applyDefaultModel(selectedRow)
                    }
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                .disabled(!SettingsLayoutPolicy.canSetAsDefault(selectedRow: selectedRow))

                if !draft.modelSyncStatus.isEmpty {
                    Text(draft.modelSyncStatus)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: pal.textSec))
                        .lineLimit(1)
                }

                Spacer()

                Button(draft.modelSyncBusy ? "同步中…" : "同步模型") {
                    draft.modelSyncBusy = true
                    draft.modelSyncStatus = ""
                    Task {
                        await ai.refreshSignedInModelLists()
                        await MainActor.run {
                            draft.modelSyncBusy = false
                            let count = ai.chatModelChoices.count
                            draft.modelSyncStatus = "已同步 \(count) 个模型"
                        }
                    }
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                .disabled(draft.modelSyncBusy)
            }

            Text("默认模型仅用于新会话与快捷浮窗，双击行也可快速设为默认。")
                .font(.system(size: 11))
                .foregroundStyle(Color(hex: pal.textMuted))
                .padding(.leading, 2)
        }
    }

    private func applyDefaultModel(_ row: SettingsModelTableRow) {
        draft.aiProvider = row.provider
        if row.provider == .gemini {
            draft.aiDefaultModel = row.modelId
        } else {
            draft.aiGrokModelId = row.modelId
        }
        draft.selectedModelRowId = row.id
        draft.modelSyncStatus = "已设为默认：\(row.displayName)"
    }

    @ViewBuilder
    private func modelHeaderCell(_ title: String, width: CGFloat?, alignment: Alignment, pal: ThemePalette) -> some View {
        let cell = Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Color(hex: pal.textSec))
            .lineLimit(1)
            .padding(.horizontal, 10)
        if let width {
            cell.frame(width: width, alignment: alignment)
        } else {
            cell.frame(maxWidth: .infinity, alignment: alignment)
        }
    }

    @ViewBuilder
    private func modelHeaderDivider(pal: ThemePalette) -> some View {
        Rectangle()
            .fill(Color(hex: pal.borderLight))
            .frame(width: 1, height: 14)
    }

    @ViewBuilder
    private func modelTableRow(_ row: SettingsModelTableRow, isEven: Bool, isSelected: Bool, pal: ThemePalette) -> some View {
        let bg: Color = isSelected
            ? Color(hex: pal.accentTint)
            : (isEven ? Color.clear : Color(hex: pal.text).opacity(pal.isDark ? 0.03 : 0.02))

        HStack(spacing: 0) {
            Text(row.displayName)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(Color(hex: pal.textStrong))
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 10)
                .frame(width: 170, alignment: .leading)

            Text(row.sourceLabel)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color(hex: row.sourceLabel == "订阅" ? (pal.isDark ? "#34D399" : "#059669") : pal.textSec))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color(hex: row.sourceLabel == "订阅" ? (pal.isDark ? "#064E3B" : "#ECFDF5") : pal.bgWin))
                .cornerRadius(4)
                .frame(width: 62, alignment: .center)

            Text(row.thinkingSummary)
                .font(.system(size: 11.5))
                .foregroundStyle(Color(hex: row.thinkingSummary == "—" ? pal.textMuted : pal.textSec))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(width: 132, alignment: .leading)

            Text(row.providerLabel)
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: pal.textSec))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(width: 72, alignment: .leading)

            Text(row.modelId)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Color(hex: pal.textMuted))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, alignment: .leading)

            Group {
                if row.isDefault {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color(hex: pal.accentText))
                } else {
                    Color.clear.frame(width: 12, height: 12)
                }
            }
            .frame(width: 52, alignment: .center)
        }
        .frame(height: 34)
        .background(bg)
    }

    // MARK: - Tab 4: 账号与密钥

    @ViewBuilder
    private func accountsPage(pal: ThemePalette) -> some View {
        settingsSection(
            title: "默认服务与凭据",
            footer: "密钥仅存于本机钥匙串，切换默认服务不影响已有会话。",
            pal: pal
        ) {
            settingRow(title: "默认供应商", desc: "新会话和快捷浮窗默认使用", pal: pal) {
                Picker("默认供应商", selection: $draft.aiProvider) {
                    ForEach(AIProvider.allCases, id: \.self) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 168)
                .onChange(of: draft.aiProvider) { _ in
                    draft.aiTestStatus = ""
                }
            }

            rowDivider(pal: pal)

            if draft.aiProvider == .grok {
                grokAccountRows(pal: pal)
            } else {
                geminiAccountRows(pal: pal)
            }
        }
    }

    @ViewBuilder
    private func grokAccountRows(pal: ThemePalette) -> some View {
        settingRow(title: "Grok 账号", desc: "使用订阅账号登录", pal: pal) {
            VStack(alignment: .trailing, spacing: 6) {
                if ai.grokSignedIn {
                    HStack(spacing: 8) {
                        Text(ai.grokAccountLabel.isEmpty ? "已登录" : ai.grokAccountLabel)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color(hex: pal.textStrong))
                            .lineLimit(1)
                        Button("退出登录") {
                            let account = ai.grokAccountLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                            let who = account.isEmpty || account == "已登录" ? "当前 Grok 账号" : account
                            AppAlertPresenter.confirm(
                                palette: pal,
                                tone: .destructive,
                                symbol: "rectangle.portrait.and.arrow.right",
                                title: "退出 Grok 登录",
                                message: "退出 \(who) 后，对话将改用 API Key；未配置 Key 时将无法继续使用 Grok。",
                                confirmTitle: "退出登录",
                                isDestructive: true,
                                onConfirm: {
                                    ai.signOutOfGrok()
                                }
                            )
                        }
                        .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                    }
                } else {
                    Button(ai.grokLoginBusy ? "登录中…" : "用 Grok 账号登录") {
                        ai.signInToGrok()
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                    .disabled(ai.grokLoginBusy)
                }
                if !ai.grokLoginHint.isEmpty {
                    Text(ai.grokLoginHint)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: pal.textSec))
                        .multilineTextAlignment(.trailing)
                        .textSelection(.enabled)
                }
            }
        }

        rowDivider(pal: pal)

        settingRow(title: "Grok API Key", desc: "按量计费接口密钥（可选）", pal: pal) {
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 6) {
                    SecureField("xai-...", text: $draft.aiGrokAPIKey)
                        .textFieldStyle(.plain)
                        .clearInputOnEscape($draft.aiGrokAPIKey)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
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
                                let ids = try await GrokClient.fetchModels(apiKey: key, proxyURL: proxy, timeoutSeconds: timeout)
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
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                    .disabled(draft.aiTesting)
                }
                .frame(width: 316)
                if !draft.aiTestStatus.isEmpty {
                    Text(draft.aiTestStatus)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: draft.aiTestStatus.hasPrefix("连接成功") ? pal.accent : pal.danger))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 316, alignment: .trailing)
                }
            }
        }
    }

    @ViewBuilder
    private func geminiAccountRows(pal: ThemePalette) -> some View {
        settingRow(title: "连接方式", desc: "ACP 复用本机 Google 订阅", pal: pal) {
            Picker("连接方式", selection: $draft.aiGeminiConnectionMode) {
                ForEach(GeminiConnectionMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)
        }

        if draft.aiGeminiConnectionMode == .acp {
            rowDivider(pal: pal)

            let resolvedACP = ACPConfigParser.resolveExecutablePath(configured: draft.aiACPExecutablePath)
            settingRow(title: "ACP 名称", desc: "界面上显示的名称", pal: pal) {
                TextField("Antigravity CLI (agy)", text: $draft.aiACPName)
                    .textFieldStyle(.plain)
                    .clearInputOnEscape($draft.aiACPName)
                    .font(.system(size: 12))
                    .padding(.horizontal, 10)
                    .frame(width: 316, height: 26)
                    .background(Color(hex: pal.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                    .cornerRadius(6)
            }

            rowDivider(pal: pal)

            settingRow(
                title: "可执行文件",
                desc: resolvedACP.map { "已检测到：\($0)" } ?? "未检测到，请安装 agy 或手动指定",
                pal: pal
            ) {
                HStack(spacing: 6) {
                    TextField("留空自动探测 agy", text: $draft.aiACPExecutablePath)
                        .textFieldStyle(.plain)
                        .clearInputOnEscape($draft.aiACPExecutablePath)
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(Color(hex: pal.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                        .cornerRadius(6)
                    Button("选择…") {
                        let panel = NSOpenPanel()
                        panel.title = "选择 ACP 可执行文件"
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = false
                        panel.allowsMultipleSelection = false
                        panel.showsHiddenFiles = true
                        if panel.runModal() == .OK, let url = panel.url {
                            draft.aiACPExecutablePath = url.path
                            draft.aiACPTestStatus = ""
                        }
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                }
                .frame(width: 316)
            }

            rowDivider(pal: pal)

            settingRow(title: "连接与登录", desc: "登录 Google 账号或测试连通性", pal: pal) {
                VStack(alignment: .trailing, spacing: 5) {
                    HStack(spacing: 6) {
                        Button("终端登录") {
                            ai.openACPTerminalLogin(configuredPath: draft.aiACPExecutablePath)
                        }
                        .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                        .disabled(resolvedACP == nil)

                        Button(draft.aiACPTesting ? "检测中…" : "测试连接") {
                            let cfg = ACPAgentConfig(
                                name: draft.aiACPName.trimmingCharacters(in: .whitespacesAndNewlines),
                                executablePath: draft.aiACPExecutablePath,
                                argumentsText: draft.aiACPArgumentsText,
                                environmentText: draft.aiACPEnvironmentText,
                                sandboxEnabled: draft.aiACPSandboxEnabled,
                                idleTimeoutSeconds: ai.config.acpConfig.idleTimeoutSeconds
                            )
                            let proxy = draft.aiProxyURL.trimmingCharacters(in: .whitespacesAndNewlines)
                            draft.aiACPTesting = true
                            draft.aiACPTestStatus = ""
                            Task {
                                do {
                                    let res = try await GeminiACPClient.shared.testConnection(config: cfg, proxyURL: proxy)
                                    await MainActor.run {
                                        draft.aiACPTesting = false
                                        if let sInfo = res.sessionInfo {
                                            ai.applyFetchedACPModels(sInfo)
                                            let tierSuffix = sInfo.tierName.map { " · \($0)" } ?? ""
                                            let countSuffix = sInfo.configModels.isEmpty ? "" : " · 已同步 \(sInfo.configModels.count) 个模型"
                                            draft.aiACPTestStatus = "连接成功 · \(res.serverName) \(res.serverVersion)\(tierSuffix)\(countSuffix)"
                                        } else {
                                            draft.aiACPTestStatus = "连接成功 · \(res.serverName) \(res.serverVersion)"
                                        }
                                    }
                                } catch {
                                    await MainActor.run {
                                        draft.aiACPTesting = false
                                        let kind = ACPErrorClassifier.classify(code: nil, message: error.localizedDescription)
                                        if kind == .authRequired {
                                            draft.aiACPTestStatus = "尚未登录 Google 账号"
                                            let configuredPath = draft.aiACPExecutablePath
                                            AppAlertPresenter.confirm(
                                                palette: pal,
                                                tone: .info,
                                                symbol: "terminal.fill",
                                                title: "ACP 尚未登录",
                                                message: "是否打开终端执行 agy acp --login 完成 Google 账号登录？",
                                                confirmTitle: "打开终端登录",
                                                onConfirm: {
                                                    ai.openACPTerminalLogin(configuredPath: configuredPath)
                                                }
                                            )
                                        } else {
                                            draft.aiACPTestStatus = "连接失败：\(error.localizedDescription)"
                                        }
                                    }
                                }
                            }
                        }
                        .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                        .disabled(draft.aiACPTesting)
                    }
                    if !draft.aiACPTestStatus.isEmpty {
                        Text(draft.aiACPTestStatus)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: draft.aiACPTestStatus.hasPrefix("连接成功") ? pal.accent : pal.danger))
                            .multilineTextAlignment(.trailing)
                            .frame(width: 316, alignment: .trailing)
                    }
                }
            }

            rowDivider(pal: pal)

            toggleRow(
                title: "沙箱模式",
                desc: "限制命令行执行权限（推荐）",
                isOn: $draft.aiACPSandboxEnabled,
                pal: pal
            )

            rowDivider(pal: pal)

            DisclosureGroup("高级参数与环境变量") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("启动参数（每行一个）")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(hex: pal.textSec))
                    TextEditor(text: $draft.aiACPArgumentsText)
                        .font(.system(size: 11.5, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .frame(height: 60)
                        .padding(6)
                        .background(Color(hex: pal.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                        .cornerRadius(6)

                    Text("环境变量（每行 KEY=VALUE，# 开头为注释）")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(hex: pal.textSec))
                    TextEditor(text: $draft.aiACPEnvironmentText)
                        .font(.system(size: 11.5, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .frame(height: 52)
                        .padding(6)
                        .background(Color(hex: pal.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                        .cornerRadius(6)
                }
                .padding(.top, 8)
                .padding(.bottom, 2)
            }
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Color(hex: pal.text))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }

        rowDivider(pal: pal)

        settingRow(
            title: draft.aiGeminiConnectionMode == .acp ? "Gemini API Key（备用）" : "Gemini API Key",
            desc: draft.aiGeminiConnectionMode == .acp ? "仅在订阅超额且经你确认后使用" : "按量计费接口密钥",
            pal: pal
        ) {
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 6) {
                    SecureField("AIza...", text: $draft.aiApiKey)
                        .clearInputOnEscape($draft.aiApiKey)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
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
                        .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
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
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                    .disabled(draft.aiTesting)
                }
                .frame(width: 316)
                if !draft.aiTestStatus.isEmpty {
                    Text(draft.aiTestStatus)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: draft.aiTestStatus.hasPrefix("连接成功") ? pal.accent : pal.danger))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 316, alignment: .trailing)
                }
            }
        }

        rowDivider(pal: pal)

        settingRow(title: "API Base URL", desc: "留空使用官方地址，可填兼容网关", pal: pal) {
            TextField(
                "",
                text: $draft.aiBaseURL,
                prompt: Text(verbatim: "https://generativelanguage.googleapis.com")
                    .foregroundColor(Color(hex: pal.textMuted))
            )
            .textFieldStyle(.plain)
            .clearInputOnEscape($draft.aiBaseURL)
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .frame(width: 316, height: 26)
            .background(Color(hex: pal.bgElevated))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
            .cornerRadius(6)
        }
    }

    // MARK: - Tab 5: 网络与提示

    @ViewBuilder
    private func networkPage(pal: ThemePalette) -> some View {
        let envProxy = UXDisplayHelpers.detectEnvironmentProxy()
        settingsSection(
            title: "网络与超时",
            footer: "同时适用于 Gemini 与 Grok。",
            pal: pal
        ) {
            settingRow(
                title: "专用代理",
                desc: "留空跟随系统代理，支持 HTTP / SOCKS5",
                tip: "例如 http://127.0.0.1:7890；检测到的环境变量仅作提示，点击「填入」后保存才会生效。",
                pal: pal
            ) {
                VStack(alignment: .trailing, spacing: 5) {
                    HStack(spacing: 6) {
                        TextField(
                            "",
                            text: $draft.aiProxyURL,
                            prompt: Text(verbatim: envProxy?.value ?? "http://127.0.0.1:7890")
                                .foregroundColor(Color(hex: pal.textMuted))
                        )
                        .textFieldStyle(.plain)
                        .clearInputOnEscape($draft.aiProxyURL)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(Color(hex: pal.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                        .cornerRadius(6)

                        Button(draft.aiProxyTesting ? "测试中" : "测试") {
                            let proxy = draft.aiProxyURL.trimmingCharacters(in: .whitespacesAndNewlines)
                            draft.aiProxyTesting = true
                            draft.aiProxyTestStatus = ""
                            Task {
                                do {
                                    let res = try await GeminiClient.testProxyConnectivity(proxyURL: proxy)
                                    await MainActor.run {
                                        draft.aiProxyTesting = false
                                        draft.aiProxyTestOK = true
                                        draft.aiProxyTestStatus = SettingsLayoutPolicy.formatProxyTestSuccess(
                                            proxy: res.proxy,
                                            statusCode: res.statusCode,
                                            latencyMs: res.latencyMs
                                        )
                                    }
                                } catch {
                                    await MainActor.run {
                                        draft.aiProxyTesting = false
                                        draft.aiProxyTestOK = false
                                        draft.aiProxyTestStatus = "不可用：\(error.localizedDescription)"
                                    }
                                }
                            }
                        }
                        .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                        .disabled(draft.aiProxyTesting)
                        .help("访问 Google 测试是否可用")
                    }
                    .frame(width: 316)

                    if draft.aiProxyURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       let envProxy {
                        HStack(spacing: 6) {
                            Text("检测到 \(envProxy.key)（未启用）")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(hex: pal.textMuted))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Button("填入") {
                                draft.aiProxyURL = envProxy.value
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(hex: pal.accentText))
                        }
                        .frame(width: 316, alignment: .trailing)
                    }

                    if !draft.aiProxyTestStatus.isEmpty {
                        Text(draft.aiProxyTestStatus)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: draft.aiProxyTestOK ? (pal.isDark ? "#34D399" : "#059669") : pal.danger))
                            .multilineTextAlignment(.trailing)
                            .frame(width: 316, alignment: .trailing)
                    }
                }
            }

            rowDivider(pal: pal)

            settingRow(title: "请求超时", desc: "大文件分析建议 120–300 秒", pal: pal) {
                HStack(spacing: 6) {
                    NumericStepperView(value: $draft.aiTimeoutSeconds, range: 30...600, palette: pal, fieldWidth: 46)
                    Text("秒")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: pal.textMuted))
                }
            }
        }

        settingsSection(title: "对话与提示词", pal: pal) {
            toggleRow(
                title: "自动生成追问建议",
                desc: "回复后自动推荐下一步问题",
                isOn: $draft.aiAutoFollowUp,
                pal: pal
            )

            rowDivider(pal: pal)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("系统提示词")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(hex: pal.textStrong))
                    Spacer()
                    Text("\(draft.aiSystemPrompt.count) 字")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Color(hex: pal.textMuted))
                }
                TextEditor(text: $draft.aiSystemPrompt)
                    .font(.system(size: 12))
                    .lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 150)
                    .background(Color(hex: pal.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                    .cornerRadius(6)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Form Row Components

    @ViewBuilder
    private func restoreLimitItem(label: String, value: Binding<Int>, pal: ThemePalette) -> some View {
        VStack(alignment: .center, spacing: 6) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color(hex: pal.textSec))
                .fixedSize()
            NumericStepperView(value: value, range: 0...20, palette: pal, fieldWidth: 34)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func toggleRow(title: String, desc: String, isOn: Binding<Bool>, pal: ThemePalette) -> some View {
        settingRow(title: title, desc: desc, pal: pal) {
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }

    @ViewBuilder
    private func settingRow<Right: View>(
        title: String,
        desc: String,
        tip: String? = nil,
        pal: ThemePalette,
        @ViewBuilder right: () -> Right
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(hex: pal.textStrong))
                    if let tip = tip {
                        HelpTipButton(tip: tip, palette: pal)
                    }
                }
                Text(desc)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: pal.textSec))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            right()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 46)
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
            grokAPIKey: draft.aiGrokAPIKey,
            geminiConnectionMode: draft.aiGeminiConnectionMode,
            acpConfig: ACPAgentConfig(
                name: draft.aiACPName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Antigravity CLI (agy)" : draft.aiACPName.trimmingCharacters(in: .whitespacesAndNewlines),
                executablePath: draft.aiACPExecutablePath.trimmingCharacters(in: .whitespacesAndNewlines),
                argumentsText: draft.aiACPArgumentsText,
                environmentText: draft.aiACPEnvironmentText,
                sandboxEnabled: draft.aiACPSandboxEnabled,
                idleTimeoutSeconds: ai.config.acpConfig.idleTimeoutSeconds
            )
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
