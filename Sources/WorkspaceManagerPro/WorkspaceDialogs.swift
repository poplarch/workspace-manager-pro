import AppKit
import SwiftUI
import WorkspaceManagerCore

struct HelpDialogView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let pal = state.palette
        VStack(spacing: 0) {
            // Header (matches SettingsDialogView / UpdateDialogView)
            HStack(spacing: 12) {
                Image(systemName: "questionmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .background(Color(hex: "#3B82F6"))
                    .cornerRadius(9)

                VStack(alignment: .leading, spacing: 2) {
                    Text("快捷键与使用说明")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textStrong))
                    Text("按住 ⌘ 可查看界面快捷键角标")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: pal.textSec))
                }
                Spacer()
                Text("v\(APP_VERSION)")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(hex: pal.accentText))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: pal.accentTint))
                    .cornerRadius(6)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    helpGroup("全局与窗口", [
                        ("唤醒 / 隐藏主窗口", state.repo.config.globalHotkey),
                        ("呼出快捷提问浮窗", state.ai.config.quickChatHotkey),
                        ("关闭浮层 / 清空 / 隐藏", "Esc"),
                        ("双击顶栏空白处", "最大化 / 还原"),
                        ("设置 / 帮助 / 退出", "⌘, · ⌘? · ⌘Q")
                    ], pal: pal)

                    helpGroup("导航与检索", [
                        ("切换工作区 / 历史 / AI", "⌃Tab / ⇧⌘1·2·3"),
                        ("快速切换前 9 项", "⌘1 ~ ⌘9"),
                        ("全局搜索 AI 会话", "⌘K"),
                        ("页内搜索 / 正文查找", "⌘F"),
                        ("新建 / 侧栏 / 聚焦列表", "⌘N · ⌘B · ⌘L")
                    ], pal: pal)

                    helpGroup("工作区与文件", [
                        ("打开选中 / 全部打开", "↩"),
                        ("快速预览 / 在访达显示", "Space · ⌘↩"),
                        ("复制文件 / 复制路径", "⌘C · ⇧⌘C"),
                        ("添加文件 / 粘贴路径", "⌘O · ⌘V"),
                        ("重命名（工作区 / 原文件）", "⌥↩"),
                        ("移除记录（⌘Z 撤销）", "⌫"),
                        ("拖动排序 / 跨区移入", "拖放 / ⌥+拖放"),
                        ("自适应列宽", "双击列分隔线")
                    ], pal: pal)

                    helpGroup("最近历史语法", [
                        ("拼音 / 首字母", "tjbg · tijian"),
                        ("组合与排除", "空格=与 · |=或 · !排除"),
                        ("按扩展名 / 路径", "ext:pdf · path:目录"),
                        ("跨全部工作区", "all:关键词"),
                        ("存为工作区 / 恢复上次", "⌘S · ⇧⌘R")
                    ], pal: pal)

                    helpGroup("AI 助手", [
                        ("发送 / 换行", "↩ · ⇧↩"),
                        ("粘贴截图或拖放文件", "⌘V / 拖放"),
                        ("悬停侧栏会话", "查看详情卡片"),
                        ("提问圆点导航", "左侧悬停预览"),
                        ("误删会话恢复", "最近删除 / ⌘Z")
                    ], pal: pal)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1)

            HStack(spacing: 10) {
                Button("查看更新日志") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        state.showChangelogSheet = true
                    }
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))

                Button("反馈问题…") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        state.showFeedbackSheet = true
                    }
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                Spacer()
                Button("关闭") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(hex: pal.bgCard))
        }
        .frame(width: 600, height: 540)
        .background(Color(hex: pal.isDark ? pal.bgCard : "#FAFAFB"))
        .preferredColorScheme(pal.isDark ? .dark : .light)
    }

    @ViewBuilder
    private func helpGroup(_ title: String, _ rows: [(String, String)], pal: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(hex: pal.textSec))
                .padding(.leading, 4)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                    if idx > 0 {
                        Rectangle()
                            .fill(Color(hex: pal.divider))
                            .frame(height: 1)
                            .padding(.leading, 14)
                    }
                    HStack(spacing: 12) {
                        Text(row.0)
                            .font(.system(size: 13))
                            .foregroundStyle(Color(hex: pal.textStrong))
                        Spacer(minLength: 12)
                        Text(row.1)
                            .font(.system(size: 11.5, weight: .medium).monospaced())
                            .foregroundStyle(Color(hex: pal.textSec))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color(hex: pal.bgWin))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                            .cornerRadius(5)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                }
            }
            .background(Color(hex: pal.bgCard))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
            .cornerRadius(10)
        }
    }
}

private final class ChangelogViewState: ObservableObject {
    @Published var expandedIds: Set<String> = ChangelogCollapsePolicy.defaultExpandedIds(for: CHANGELOG_ENTRIES)
    @Published var showAllVersions: Bool = false

    func toggle(_ id: String) {
        if expandedIds.contains(id) {
            expandedIds.remove(id)
        } else {
            expandedIds.insert(id)
        }
    }

    func toggleAll(for entries: [ChangelogEntry]) {
        if ChangelogCollapsePolicy.allExpanded(entries: entries, expandedIds: expandedIds) {
            expandedIds = ChangelogCollapsePolicy.defaultExpandedIds(for: CHANGELOG_ENTRIES)
        } else {
            showAllVersions = true
            expandedIds = Set(CHANGELOG_ENTRIES.map(\.id))
        }
    }
}

struct ChangelogDialogView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewState = ChangelogViewState()

    var body: some View {
        let pal = state.palette
        let visibleEntries = ChangelogCollapsePolicy.visibleEntries(
            from: CHANGELOG_ENTRIES,
            showAll: viewState.showAllVersions
        )
        let hiddenOlder = ChangelogCollapsePolicy.hiddenOlderCount(
            totalCount: CHANGELOG_ENTRIES.count,
            showAll: viewState.showAllVersions
        )
        let isAllExpanded = ChangelogCollapsePolicy.allExpanded(
            entries: visibleEntries,
            expandedIds: viewState.expandedIds
        )

        VStack(spacing: 0) {
            // Header (matches SettingsDialogView / UpdateDialogView)
            HStack(spacing: 12) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .background(Color(hex: "#8B5CF6"))
                    .cornerRadius(9)

                VStack(alignment: .leading, spacing: 2) {
                    Text("更新日志")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textStrong))
                    Text("工作区管理器 Pro · v\(APP_VERSION) · 共 \(CHANGELOG_ENTRIES.count) 个版本")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(Color(hex: pal.textSec))
                }
                Spacer()
                if ChangelogCollapsePolicy.shouldShowExpandAllToggle(totalCount: CHANGELOG_ENTRIES.count) {
                    Button(isAllExpanded ? "仅看最新" : "全部展开") {
                        withAnimation(.easeOut(duration: 0.16)) {
                            viewState.toggleAll(for: visibleEntries)
                        }
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(visibleEntries.enumerated()), id: \.element.id) { idx, entry in
                        let isExpanded = viewState.expandedIds.contains(entry.id)
                        VStack(alignment: .leading, spacing: 0) {
                            Button {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    viewState.toggle(entry.id)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Color(hex: pal.textMuted))
                                        .frame(width: 12, alignment: .center)
                                    Text("v\(entry.version)")
                                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(Color(hex: pal.textStrong))
                                    if idx == 0 {
                                        Text("当前")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(Color(hex: pal.isDark ? "#34D399" : "#059669"))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Color(hex: pal.isDark ? "#064E3B" : "#ECFDF5"))
                                            .cornerRadius(4)
                                    }
                                    if !isExpanded {
                                        Text("\(entry.items.count) 项更新")
                                            .font(.system(size: 11).monospacedDigit())
                                            .foregroundStyle(Color(hex: pal.textMuted))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Color(hex: pal.bgWin))
                                            .cornerRadius(4)
                                    }
                                    Spacer()
                                    Text(entry.date)
                                        .font(.system(size: 11.5).monospacedDigit())
                                        .foregroundStyle(Color(hex: pal.textMuted))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, isExpanded ? 11 : 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if isExpanded {
                                Rectangle()
                                    .fill(Color(hex: pal.divider))
                                    .frame(height: 1)
                                    .padding(.horizontal, 14)

                                VStack(alignment: .leading, spacing: 7) {
                                    ForEach(entry.items, id: \.self) { item in
                                        changelogItemRow(item, pal: pal)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.top, 10)
                                .padding(.bottom, 13)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: pal.bgCard))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                        .cornerRadius(10)
                    }

                    if hiddenOlder > 0 {
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) {
                                viewState.showAllVersions = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 11.5))
                                Text("展开更早的 \(hiddenOlder) 个版本")
                                    .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                            }
                            .foregroundStyle(Color(hex: pal.textSec))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(hex: pal.bgCard))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                            .cornerRadius(10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1)

            HStack(spacing: 10) {
                Button("前往 Releases") {
                    NSWorkspace.shared.open(GitHubReleaseParser.releasesPageURL)
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                Spacer()
                Button("关闭") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(hex: pal.bgCard))
        }
        .frame(width: 620, height: 540)
        .background(Color(hex: pal.isDark ? pal.bgCard : "#FAFAFB"))
        .preferredColorScheme(pal.isDark ? .dark : .light)
    }

    @ViewBuilder
    private func changelogItemRow(_ raw: String, pal: ThemePalette) -> some View {
        let parts = UXDisplayHelpers.splitChangelogLead(raw)
        HStack(alignment: .top, spacing: 7) {
            Circle()
                .fill(Color(hex: pal.accent).opacity(0.65))
                .frame(width: 4.5, height: 4.5)
                .padding(.top, 6.5)

            Text(formattedChangelogText(lead: parts.lead, body: parts.body, pal: pal))
                .font(.system(size: 12.5))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func formattedChangelogText(lead: String?, body: String, pal: ThemePalette) -> AttributedString {
        var result = AttributedString()
        if let lead {
            var leadAttr = AttributedString("\(lead)：")
            leadAttr.font = .system(size: 12.5, weight: .semibold)
            leadAttr.foregroundColor = Color(hex: pal.textStrong)
            result.append(leadAttr)
        }
        for seg in UXDisplayHelpers.parseInlineCodeSegments(body) {
            switch seg {
            case .plain(let s):
                var attr = AttributedString(s)
                attr.font = .system(size: 12.5)
                attr.foregroundColor = Color(hex: pal.text)
                result.append(attr)
            case .code(let c):
                var attr = AttributedString(c)
                attr.font = .system(size: 11.5, design: .monospaced)
                attr.foregroundColor = Color(hex: pal.isDark ? "#CBD5E1" : "#475467")
                attr.backgroundColor = Color(hex: pal.text).opacity(pal.isDark ? 0.12 : 0.055)
                result.append(attr)
            }
        }
        return result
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
        VStack(spacing: 0) {
            dialogHeader(
                symbol: "note.text",
                badgeHex: "#F59E0B",
                title: targets.count > 1 ? "批量编辑备注（\(targets.count) 项）" : "编辑文件备注",
                subtitle: "留空保存可清除备注，支持拼音和关键词检索",
                pal: pal
            )

            TextField("例如：已读、已完成、待归档...", text: $draft.text)
                .textFieldStyle(.plain)
                .clearInputOnEscape($draft.text)
                .font(.system(size: 13))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Color(hex: pal.bgCard))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.border), lineWidth: 1))
                .cornerRadius(8)
                .onSubmit { save() }
                .padding(.horizontal, 22)
                .padding(.bottom, 18)

            dialogFooter(pal: pal) {
                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                    .keyboardShortcut(.cancelAction)
                Button("保存") { save() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))
            }
        }
        .frame(width: 440)
        .background(Color(hex: pal.isDark ? pal.bgCard : "#FAFAFB"))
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
                return "来自最近历史选中的 \(selCount) 项文件"
            }
            if !state.histFilterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "来自最近历史筛选出的 \(state.filteredHistoryEntries.count) 项文件"
            }
            return "来自最近历史全部 \(state.filteredHistoryEntries.count) 项文件"
        } else {
            let wsName = state.selectedWorkspaceName.isEmpty ? "当前工作区" : state.selectedWorkspaceName
            let selCount = state.filteredWsEntries.filter { state.selectedWsPaths.contains($0.path) }.count
            if selCount > 0 {
                return "来自「\(wsName)」选中的 \(selCount) 项文件"
            }
            if !state.wsFilterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "来自「\(wsName)」筛选出的 \(state.filteredWsEntries.count) 项文件"
            }
            return "来自「\(wsName)」全部 \(state.filteredWsEntries.count) 项文件"
        }
    }

    var body: some View {
        let pal = state.palette
        VStack(spacing: 0) {
            dialogHeader(
                symbol: "folder.badge.plus",
                badgeHex: "#3B82F6",
                title: state.activeTab == .history ? "存为新工作区" : "另存为新工作区",
                subtitle: sourceSummary,
                pal: pal
            )

            TextField("输入新工作区名称...", text: $draft.name)
                .textFieldStyle(.plain)
                .clearInputOnEscape($draft.name)
                .font(.system(size: 13))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Color(hex: pal.bgCard))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.border), lineWidth: 1))
                .cornerRadius(8)
                .onSubmit { save() }
                .padding(.horizontal, 22)
                .padding(.bottom, 18)

            dialogFooter(pal: pal) {
                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                    .keyboardShortcut(.cancelAction)
                Button("保存") { save() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                    .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .frame(width: 420)
        .background(Color(hex: pal.isDark ? pal.bgCard : "#FAFAFB"))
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
        VStack(spacing: 0) {
            dialogHeader(
                symbol: "pencil",
                badgeHex: "#0EA5E9",
                title: "重命名工作区",
                subtitle: target.isEmpty ? "输入新的工作区名称" : "当前名称：\(target)",
                pal: pal
            )

            TextField("输入新工作区名称...", text: $draft.name)
                .textFieldStyle(.plain)
                .clearInputOnEscape($draft.name)
                .font(.system(size: 13))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Color(hex: pal.bgCard))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.border), lineWidth: 1))
                .cornerRadius(8)
                .onSubmit { save(target: target) }
                .padding(.horizontal, 22)
                .padding(.bottom, 18)

            dialogFooter(pal: pal) {
                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                    .keyboardShortcut(.cancelAction)
                Button("确认") { save(target: target) }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                    .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .frame(width: 400)
        .background(Color(hex: pal.isDark ? pal.bgCard : "#FAFAFB"))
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
        VStack(spacing: 0) {
            dialogHeader(
                symbol: "doc.badge.gearshape.fill",
                badgeHex: "#64748B",
                title: "重命名磁盘原文件",
                subtitle: "将同步更新所有引用此文件的工作区",
                pal: pal
            )

            VStack(alignment: .leading, spacing: 8) {
                TextField("输入新文件名...", text: $draft.name)
                    .focused($fieldFocused)
                    .textFieldStyle(.plain)
                    .clearInputOnEscape($draft.name)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Color(hex: pal.bgCard))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.border), lineWidth: 1))
                    .cornerRadius(8)
                    .onSubmit { save(oldPath: targetPath) }

                if !parentDir.isEmpty {
                    Text(parentDir)
                        .font(.system(size: 11).monospaced())
                        .foregroundStyle(Color(hex: pal.textMuted))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: pal.bgCard))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                        .cornerRadius(6)
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 18)

            dialogFooter(pal: pal) {
                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                    .keyboardShortcut(.cancelAction)
                Button("确认重命名") { save(oldPath: targetPath) }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                    .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.name.trimmingCharacters(in: .whitespacesAndNewlines) == oldName)
            }
        }
        .frame(width: 440)
        .background(Color(hex: pal.isDark ? pal.bgCard : "#FAFAFB"))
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

@ViewBuilder
private func dialogHeader(
    symbol: String,
    badgeHex: String,
    title: String,
    subtitle: String,
    pal: ThemePalette
) -> some View {
    HStack(spacing: 12) {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: 36, height: 36)
            .background(Color(hex: badgeHex))
            .cornerRadius(9)

        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(hex: pal.textStrong))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: pal.textSec))
                .lineLimit(2)
        }
        Spacer(minLength: 0)
    }
    .padding(.horizontal, 22)
    .padding(.top, 20)
    .padding(.bottom, 14)
}

@ViewBuilder
private func dialogFooter<Content: View>(
    pal: ThemePalette,
    @ViewBuilder content: () -> Content
) -> some View {
    VStack(spacing: 0) {
        Rectangle()
            .fill(Color(hex: pal.divider))
            .frame(height: 1)

        HStack(spacing: 8) {
            Spacer(minLength: 0)
            content()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(hex: pal.bgCard))
    }
}

