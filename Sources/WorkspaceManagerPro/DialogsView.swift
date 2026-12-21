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

    init(config c: AppConfig) {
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
    }
}

struct SettingsDialogView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var draft: SettingsDraft

    init(state: AppState) {
        self.state = state
        _draft = StateObject(wrappedValue: SettingsDraft(config: state.repo.config))
    }

    var body: some View {
        let pal = state.palette
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    navCategoryRow(idx: 0, icon: "paintbrush", title: "外观与主题", pal: pal)
                    navCategoryRow(idx: 1, icon: "folder", title: "会话与恢复", pal: pal)
                    navCategoryRow(idx: 2, icon: "gearshape", title: "系统与热键", pal: pal)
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
                        } else {
                            systemPage(pal: pal)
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
        .frame(width: 720, height: 430)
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
                .frame(width: 196)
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
        let conflict = HotkeyHelper.checkConflict(draft.globalHotkey)
        settingsCard(title: "系统与热键", subtitle: "配置全局呼出热键、关闭行为与可观测性运行日志级别", pal: pal) {
            settingRow(
                title: "全局唤醒快捷键",
                desc: "支持组合键或留空禁用",
                tip: "默认 Ctrl+Cmd+W，可输入如 Ctrl+Cmd+W、Option+Space，或输入「禁用」关闭全局热键。",
                pal: pal
            ) {
                VStack(alignment: .trailing, spacing: 4) {
                    TextField("Ctrl+Cmd+W", text: $draft.globalHotkey)
                        .textFieldStyle(.plain)
                        .font(.system(size: max(12, state.fontSize - 1)))
                        .padding(.horizontal, 10)
                        .frame(width: 168, height: 30)
                        .background(Color(hex: pal.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                        .cornerRadius(6)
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
                .frame(width: 210)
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
                        ("关闭预览/重命名、清空过滤或隐藏主窗口", "Esc"),
                        ("打开设置选项", "⌘,"),
                        ("查看使用帮助", "⌘?"),
                        ("完全退出软件", "⌘Q")
                    ], pal: pal)

                    helpGroup("2. 导航与全键盘检索", [
                        ("切换「工作区管理 / 最近历史」", "⌃Tab / ⇧⌘1 / ⇧⌘2"),
                        ("快速切换第 1~9 个工作区（按住 ⌘ 显示提示）", "⌘1 ~ ⌘9"),
                        ("新建工作区（聚焦输入框）", "⌘N"),
                        ("聚焦当前页搜索 / 过滤框", "⌘F"),
                        ("在文件列表中直接打字即时过滤", "直接打字"),
                        ("折叠 / 展开左侧工作区栏", "⌘B"),
                        ("快速聚焦文件列表（无选中时自动选首行）", "⌘L"),
                        ("在工作区列表中上下切换工作区", "↑ / ↓"),
                        ("刷新当前列表", "⌘R")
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
        let now = Date()
        let dfDay = DateFormatter()
        dfDay.dateFormat = "MMdd"
        let mmdd = dfDay.string(from: now)
        let dfTime = DateFormatter()
        dfTime.dateFormat = "HHmm"
        let hhmm = dfTime.string(from: now)

        func sanitize(_ raw: String) -> String {
            let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
            return raw.components(separatedBy: invalid).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func dedup(_ base: String) -> String {
            let clean = sanitize(base)
            guard !clean.isEmpty else { return "历史归档-\(mmdd)-\(hhmm)" }
            if !state.workspaces.contains(where: { $0.name == clean }) {
                return clean
            }
            return "\(clean)-\(hhmm)"
        }

        let selected = state.filteredHistoryEntries.filter { state.selectedHistoryPaths.contains($0.path) }
        let targets = selected.isEmpty ? state.filteredHistoryEntries : selected

        let q = state.histFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            let tokens = q.split { $0 == " " || $0 == "|" }.map(String.init)
            for tok in tokens {
                if tok.hasPrefix("!") { continue }
                if tok.lowercased().hasPrefix("ext:") {
                    let ext = sanitize(String(tok.dropFirst(4)).split(separator: ",").first.map(String.init) ?? "")
                    if !ext.isEmpty {
                        return dedup("\(String(ext.prefix(10)))归档-\(mmdd)")
                    }
                } else {
                    let rawTok = tok.lowercased().hasPrefix("path:") ? String(tok.dropFirst(5)) : tok
                    let cleanTok = sanitize(rawTok)
                    if !cleanTok.isEmpty {
                        return dedup("\(String(cleanTok.prefix(12)))-\(mmdd)")
                    }
                }
            }
        }

        if targets.count == 1, let only = targets.first {
            let stem = sanitize((only.name as NSString).deletingPathExtension)
            if !stem.isEmpty {
                return dedup(String(stem.prefix(18)))
            }
        }

        if !targets.isEmpty {
            let genericFolders: Set<String> = ["downloads", "desktop", "documents", "下载", "桌面", "文稿", "users", ""]
            var folderCounts: [String: Int] = [:]
            for entry in targets {
                let parent = ((entry.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
                if !genericFolders.contains(parent.lowercased()) {
                    folderCounts[parent, default: 0] += 1
                }
            }
            if let top = folderCounts.max(by: { $0.value < $1.value }),
               top.value * 10 >= targets.count * 7 {
                let cleanFolder = sanitize(top.key)
                if !cleanFolder.isEmpty {
                    return dedup("\(String(cleanFolder.prefix(14)))-\(mmdd)")
                }
            }

            if let first = targets.first {
                let stem = sanitize((first.name as NSString).deletingPathExtension)
                let shortStem = String(stem.prefix(8))
                if !shortStem.isEmpty {
                    return dedup("\(shortStem)等\(targets.count)项-\(mmdd)")
                }
            }
        }

        return "历史归档-\(mmdd)-\(hhmm)"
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
