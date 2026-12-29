import SwiftUI
import WorkspaceManagerCore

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
                        ("关闭网页预览；输入框先清空；再隐藏主窗口", "Esc"),
                        ("打开设置选项", "⌘,"),
                        ("查看使用帮助", "⌘?"),
                        ("完全退出软件", "⌘Q")
                    ], pal: pal)

                    helpGroup("2. 导航与全键盘检索", [
                        ("切换「工作区管理 / 最近历史 / AI 助手」", "⌃Tab / ⇧⌘1 / ⇧⌘2 / ⇧⌘3"),
                        ("快速切换第 1~9 个工作区 / AI 会话（按住 ⌘ 显示角标）", "⌘1 ~ ⌘9"),
                        ("新建工作区 / 新建 AI 对话", "⌘N"),
                        ("全局搜索 AI 会话（支持 ↑/↓/悬停、Enter 定位、Esc 关闭）", "⌘K"),
                        ("聚焦当前页搜索 / AI 会话正文查找（1/N 定位与高亮）", "⌘F"),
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
                        ("从工作区移除记录（不删原文件，⌘Z 撤销）", "⌫"),
                        ("移到废纸篓（所有工作区同步移除，⌘Z 可还原）", "右键"),
                        ("撤销调序或排序保存", "⌘Z"),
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
                        ("AI 会话回收站与安全删除", "删除直接进「最近删除」（保留 7 天），支持 ⌘Z 立即撤销"),
                        ("应用内自动更新", "菜单栏检查更新 → 发现新版本可一键下载覆盖安装"),
                        ("切换 Gemini / Grok、模型与思考深度", "对话栏胶囊"),
                        ("右侧网页预览（默认手机版，可切桌面版）", "点击链接"),
                        ("在系统浏览器打开当前预览", "预览栏 Safari 图标"),
                        ("跨供应商交接已有对话", "切换时选择附上摘要或直接切换"),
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

