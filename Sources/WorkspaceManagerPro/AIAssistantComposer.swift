import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

extension AIAssistantView {
    @ViewBuilder
    func composerArea(session: AIChatSession?, pal: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let s = session, !s.pendingAttachments.isEmpty {
                if s.pendingAttachments.count >= 2 {
                    HStack(spacing: 8) {
                        Label("待发送附件 (\(s.pendingAttachments.count))", systemImage: "paperclip")
                            .font(.system(size: max(11, state.fontSize - 2.5), weight: .medium))
                            .foregroundColor(Color(hex: pal.textSec))
                        Spacer()
                        if s.pendingAttachments.count >= 3 {
                            Button("筛选移除") {
                                local.wsPickerSearch = ""
                                local.wsPickerSource = "__ATTACHED__"
                                local.showWorkspacePicker = true
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: max(11, state.fontSize - 2.5), weight: .medium))
                            .foregroundColor(Color(hex: pal.accentText))
                        }
                        Button("清空附件") {
                            ai.clearPendingAttachments()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: max(11, state.fontSize - 2.5), weight: .medium))
                        .foregroundColor(Color(hex: pal.danger))
                    }
                }
                FlowWrapChips(attachments: s.pendingAttachments, pal: pal, fontSize: state.fontSize, removable: true) { att in
                    ai.removeAttachment(att.id)
                }
            }

            // Quick prompts & Workspace File Append
            HStack(spacing: 6) {
                Button {
                    local.wsPickerSearch = ""
                    local.wsPickerSource = state.selectedWorkspaceName.isEmpty ? "__ALL__" : state.selectedWorkspaceName
                    local.showWorkspacePicker.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus.circle.fill")
                        Text("工作区文件")
                    }
                    .font(.system(size: max(11.5, state.fontSize - 2), weight: .medium))
                    .foregroundColor(Color(hex: pal.accentText))
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .background(Color(hex: pal.accentTint))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $local.showWorkspacePicker, arrowEdge: .top) {
                    workspaceFilePickerPopover(pal: pal)
                }
                .help("添加工作区文件")

                let actions = contextualQuickActions(for: session)
                ForEach(actions) { action in
                    Button(action.id) {
                        if action.sendsImmediately {
                            ai.sendCurrentMessage(overrideText: action.prompt)
                        } else {
                            ai.composerText = action.prompt
                            composerFocused = true
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: max(11.5, state.fontSize - 2)))
                    .foregroundColor(Color(hex: pal.textSec))
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .background(Color(hex: pal.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                    .cornerRadius(6)
                    .disabled(ai.isStreaming)
                    .help(action.sendsImmediately ? "发送：\(action.prompt)" : "填入：\(action.prompt)")
                }
                Spacer()
            }

            HStack(alignment: .bottom, spacing: 8) {
                MultilineChatInputView(
                    text: $ai.composerText,
                    measuredHeight: $local.composerHeight,
                    placeholder: UXDisplayHelpers.aiComposerPlaceholder,
                    fontSize: state.fontSize,
                    textColorHex: pal.textStrong,
                    placeholderColorHex: pal.textMuted,
                    minHeight: 24,
                    maxHeight: 112,
                    focusTrigger: state.aiComposerFocusTrigger,
                    onSubmit: {
                        ai.sendCurrentMessage()
                    },
                    onPasteFiles: { paths in
                        ai.appendAttachments(paths)
                    }
                )
                .frame(height: local.composerHeight)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(hex: pal.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.border), lineWidth: 1))
                .cornerRadius(8)

                if ai.isStreaming {
                    Button("停止") {
                        ai.stopStreaming()
                    }
                    .buttonStyle(DangerButtonStyle(palette: pal, fontSize: state.fontSize, height: 36))
                } else {
                    Button("发送") {
                        ai.sendCurrentMessage()
                    }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: state.fontSize, height: 36))
                }
            }
        }
        .padding(12)
    }

    struct QuickPromptAction: Identifiable {
        let id: String
        let prompt: String
        let sendsImmediately: Bool
    }

    func contextualQuickActions(for session: AIChatSession?) -> [QuickPromptAction] {
        let pending = session?.pendingAttachments ?? []
        let hasMessages = !(session?.messages.isEmpty ?? true)

        if pending.contains(where: { AttachmentThumbnailHelper.isImageFile($0.path) }) {
            return [
                QuickPromptAction(
                    id: "排查图中问题",
                    prompt: "请分析这张截图的内容；如果是报错或异常界面，请定位原因并给出具体排查与解决步骤。",
                    sendsImmediately: true
                ),
                QuickPromptAction(
                    id: "提取文字 (OCR)",
                    prompt: "请准确识别并提取图片中的全部文字、代码或表格内容，保持原有结构输出。",
                    sendsImmediately: true
                ),
                QuickPromptAction(
                    id: "概括图片重点",
                    prompt: "请概括这张图片表达的核心信息与关键数据。",
                    sendsImmediately: true
                )
            ]
        }

        if pending.count >= 2 {
            return [
                QuickPromptAction(
                    id: "对比差异与关联",
                    prompt: "请对比分析这几份附件的核心差异、一致点以及相互关联。",
                    sendsImmediately: true
                ),
                QuickPromptAction(
                    id: "总结核心要点",
                    prompt: "请结合我提供的多份附件，提炼核心要点与关键结论，按文档或主题分点列出。",
                    sendsImmediately: true
                ),
                QuickPromptAction(
                    id: "提炼待办与风险",
                    prompt: "请从上述附件中梳理出具体的待办事项、关键节点及潜在风险。",
                    sendsImmediately: true
                )
            ]
        }

        if let single = pending.first {
            let ext = (single.name as NSString).pathExtension.lowercased()
            let codeExts: Set<String> = [
                "swift", "py", "js", "ts", "tsx", "jsx", "sql", "sh", "zsh",
                "json", "yaml", "yml", "toml", "xml", "go", "java", "kt",
                "c", "cpp", "h", "hpp", "rs", "rb", "php", "css", "html"
            ]
            if codeExts.contains(ext) {
                return [
                    QuickPromptAction(
                        id: "解释代码逻辑",
                        prompt: "请解释上述代码或配置的核心逻辑、关键流程与设计意图。",
                        sendsImmediately: true
                    ),
                    QuickPromptAction(
                        id: "排查潜在 Bug",
                        prompt: "请审查上述代码或配置，指出潜在 Bug、边界问题与优化建议。",
                        sendsImmediately: true
                    ),
                    QuickPromptAction(
                        id: "生成中文注释",
                        prompt: "请为上述代码生成清晰的中文注释与关键用法说明。",
                        sendsImmediately: true
                    )
                ]
            }
            return [
                QuickPromptAction(
                    id: "总结核心要点",
                    prompt: "请通读上述文档，提炼核心要点、关键结论与核心数据。",
                    sendsImmediately: true
                ),
                QuickPromptAction(
                    id: "提炼待办与风险",
                    prompt: "请从上述文档中提炼可执行的待办事项（Action Items）与需要注意的风险点。",
                    sendsImmediately: true
                ),
                QuickPromptAction(
                    id: "整理汇报提纲",
                    prompt: "请将上述文档内容整理成结构清晰的汇报提纲，方便直接用于周报或项目汇报。",
                    sendsImmediately: true
                )
            ]
        }

        if hasMessages {
            return [
                QuickPromptAction(
                    id: "浓缩核心结论",
                    prompt: "请把上面的结论浓缩成 3 句话以内的核心摘要，方便直接转发。",
                    sendsImmediately: true
                ),
                QuickPromptAction(
                    id: "中英互译",
                    prompt: "请将上述内容准确翻译为英文（若原文为英文则翻译为中文），保留专业术语。",
                    sendsImmediately: true
                ),
                QuickPromptAction(
                    id: "下一步行动建议",
                    prompt: "基于以上讨论，请给出最值得优先落地的 3 个下一步行动建议。",
                    sendsImmediately: true
                )
            ]
        }

        return [
            QuickPromptAction(
                id: "润色改写",
                prompt: "请帮我润色以下内容，使其表达更清晰专业：\n",
                sendsImmediately: false
            ),
            QuickPromptAction(
                id: "中英互译",
                prompt: "请将以下内容准确翻译为英文（若为英文则翻译为中文）：\n",
                sendsImmediately: false
            ),
            QuickPromptAction(
                id: "排查报错",
                prompt: "我遇到了以下报错或问题，请帮我分析原因并给出解决步骤：\n",
                sendsImmediately: false
            )
        ]
    }

    // MARK: - Popovers

    @ViewBuilder
    func modelPickerPopover(currentModelId: String, pal: ThemePalette) -> some View {
        let sessionProvider = ai.activeSession?.provider ?? ai.config.provider
        let query = local.modelSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = ai.chatModelChoices.filter { choice in
            guard choice.provider == local.modelPickerProvider else { return false }
            if query.isEmpty { return true }
            return choice.displayName.lowercased().contains(query) || choice.modelId.lowercased().contains(query)
        }
        let providers = AIProvider.allCases.filter { provider in
            ai.chatModelChoices.contains(where: { $0.provider == provider })
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    ForEach(providers, id: \.self) { provider in
                        let selected = provider == local.modelPickerProvider
                        let badge = UXDisplayHelpers.modelSourceBadge(
                            provider: provider,
                            geminiMode: ai.config.geminiConnectionMode,
                            acpReady: ai.geminiACPReady,
                            grokSignedIn: ai.grokSignedIn
                        )
                        Button {
                            local.modelPickerProvider = provider
                        } label: {
                            HStack(spacing: 4) {
                                Text(provider.displayName)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(badge)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .opacity(0.8)
                            }
                            .foregroundStyle(Color(hex: selected ? pal.accentText : pal.textSec))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(hex: selected ? pal.accentTint : pal.bgElevated))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color(hex: selected ? pal.accent : pal.border), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer()
                Button("刷新") {
                    Task {
                        await ai.refreshSignedInModelLists()
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundColor(Color(hex: pal.accentText))
                .disabled(!ai.geminiReady && !ai.grokReady)
            }

            TextField("搜索模型...", text: $local.modelSearchText)
                .textFieldStyle(.plain)
                .clearInputOnEscape($local.modelSearchText)
                .font(.system(size: 12.5))
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Color(hex: pal.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(filtered) { choice in
                        let selected = choice.modelId == currentModelId && choice.provider == sessionProvider
                        HStack(spacing: 6) {
                            Text(choice.displayName)
                                .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                .foregroundColor(Color(hex: pal.textStrong))
                                .lineLimit(1)
                            Spacer()
                            if choice.usageCount > 0 {
                                Text("\(choice.usageCount) 次")
                                    .font(.system(size: 10.5).monospacedDigit())
                                    .foregroundColor(Color(hex: pal.textMuted))
                            }
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Color(hex: pal.accent))
                            }
                            Button {
                                ai.togglePinModel(choice.modelId)
                            } label: {
                                Image(systemName: choice.isPinned ? "star.fill" : "star")
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(hex: choice.isPinned ? pal.accent : pal.textMuted))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(selected ? Color(hex: pal.accentTint) : Color.clear)
                        .cornerRadius(5)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            let crossing = choice.provider != sessionProvider
                            let hasTalk = ai.activeSession?.messages.contains {
                                !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            } ?? false
                            if crossing && hasTalk && ai.handoffStatus.isEmpty && !ai.isStreaming {
                                let target = choice.provider.displayName
                                let provider = choice.provider
                                let modelId = choice.modelId
                                local.showModelPopover = false
                                AppAlertPresenter.show(
                                    palette: pal,
                                    config: AppAlertConfig(
                                        tone: .accent,
                                        symbol: "arrow.triangle.branch",
                                        title: "切换到 \(target)",
                                        message: "可直接带上全文切换，或先压成摘要再交给 \(target)；原文仍保留在当前对话中。",
                                        width: 460,
                                        buttons: [
                                            AppAlertButton("取消", role: .cancel),
                                            AppAlertButton("直接切换", role: .secondary) {
                                                ai.selectChatModel(provider: provider, modelId: modelId)
                                            },
                                            AppAlertButton("摘要并切换", role: .primary) {
                                                ai.handoffCurrentSession(to: provider, modelId: modelId)
                                            }
                                        ]
                                    )
                                )
                            } else {
                                ai.selectChatModel(provider: choice.provider, modelId: choice.modelId)
                                local.showModelPopover = false
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 240)
        }
        .padding(12)
        .frame(width: 320)
        .background(Color(hex: pal.bgCard))
    }

    @ViewBuilder
    func workspaceFilePickerPopover(pal: ThemePalette) -> some View {
        let pending = ai.activeSession?.pendingAttachments ?? []
        let attachedSet = Set(pending.map(\.path))
        let isAllMode = local.wsPickerSource == "__ALL__"
        let isAttachedMode = local.wsPickerSource == "__ATTACHED__"
        let q = local.wsPickerSearch.trimmingCharacters(in: .whitespacesAndNewlines)

        let entries: [FileEntry] = {
            if isAttachedMode {
                let allAttached = pending.map { FileEntry.fromPath($0.path, note: state.repo.getNote(for: $0.path)) }
                guard !q.isEmpty else { return allAttached }
                return allAttached.filter { $0.matches(query: q) }
            }
            return state.workspacePickerEntries(
                sourceWorkspace: isAllMode ? nil : local.wsPickerSource,
                query: q
            )
        }()
        let unattachedPaths = entries.map(\.path).filter { !attachedSet.contains($0) }
        let listHeight = min(352, max(176, CGFloat(entries.count) * 44 + 8))

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("从工作区添加文件")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(hex: pal.textStrong))
                Spacer()
                if !pending.isEmpty {
                    Text("已附加 \(pending.count) 项")
                        .font(.system(size: 11.5))
                        .foregroundColor(Color(hex: pal.textSec))
                    Button("清空已选") {
                        ai.clearPendingAttachments()
                        if isAttachedMode {
                            local.wsPickerSource = state.selectedWorkspaceName.isEmpty ? "__ALL__" : state.selectedWorkspaceName
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Color(hex: pal.danger))
                }
            }

            // Workspace selector: quick pills + scrollable Menu when there are many workspaces
            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        wsPickerTabPill(id: "__ALL__", title: "全部工作区", pal: pal)
                        if !pending.isEmpty {
                            wsPickerTabPill(id: "__ATTACHED__", title: "已附加 (\(pending.count))", pal: pal)
                        }
                        let inlineLimit = state.workspaces.count > 4 ? 3 : state.workspaces.count
                        ForEach(Array(state.workspaces.prefix(inlineLimit))) { ws in
                            wsPickerTabPill(id: ws.name, title: ws.name, pal: pal)
                        }
                    }
                    .padding(.vertical, 1)
                }

                if state.workspaces.count > 4 {
                    Menu {
                        ForEach(state.workspaces) { ws in
                            Button {
                                local.wsPickerSource = ws.name
                            } label: {
                                if local.wsPickerSource == ws.name {
                                    Label(ws.name, systemImage: "checkmark")
                                } else if ws.isPinned {
                                    Label(ws.name, systemImage: "pin")
                                } else {
                                    Text(ws.name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text("更多(\(state.workspaces.count))")
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(hex: pal.textSec))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(hex: pal.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                        .cornerRadius(6)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            TextField("过滤文件名 / 工作区 / 拼音 / ext:pdf...", text: $local.wsPickerSearch)
                .textFieldStyle(.plain)
                .clearInputOnEscape($local.wsPickerSearch)
                .font(.system(size: 12.5))
                .padding(.horizontal, 9)
                .frame(height: 30)
                .background(Color(hex: pal.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))

            if entries.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: isAttachedMode ? "paperclip" : "doc.text.magnifyingglass")
                        .font(.system(size: 20))
                        .foregroundColor(Color(hex: pal.textMuted))
                    Text(isAttachedMode ? "暂无匹配的已附加文件" : "暂无可选文件")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: pal.textSec))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 150)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(entries) { entry in
                            wsPickerFileRow(
                                entry: entry,
                                isAllMode: isAllMode,
                                alreadyAttached: attachedSet.contains(entry.path),
                                pending: pending,
                                pal: pal
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: listHeight)
            }

            Divider()

            HStack(spacing: 8) {
                if !isAttachedMode {
                    Button("追加全部 (\(unattachedPaths.count))") {
                        ai.appendAttachments(unattachedPaths)
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 11.5))
                    .disabled(unattachedPaths.isEmpty)
                } else {
                    Button("移除当前筛选 (\(entries.count))") {
                        let removeSet = Set(entries.map(\.path))
                        for att in pending where removeSet.contains(att.path) {
                            ai.removeAttachment(att.id)
                        }
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 11.5))
                    .disabled(entries.isEmpty)
                }

                Spacer()

                Button("从访达选择...") {
                    local.showWorkspacePicker = false
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = true
                    panel.allowsMultipleSelection = true
                    panel.prompt = "添加到对话"
                    if panel.runModal() == .OK {
                        ai.appendAttachments(panel.urls.map(\.path))
                    }
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 11.5))
            }
        }
        .padding(14)
        .frame(width: 460)
        .background(Color(hex: pal.bgCard))
    }

    @ViewBuilder
    func wsPickerFileRow(
        entry: FileEntry,
        isAllMode: Bool,
        alreadyAttached: Bool,
        pending: [AIAttachment],
        pal: ThemePalette
    ) -> some View {
        let parentName = ((entry.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        HStack(spacing: 8) {
            Image(systemName: alreadyAttached ? "checkmark.circle.fill" : "plus.circle")
                .font(.system(size: 13))
                .foregroundColor(Color(hex: alreadyAttached ? pal.accent : pal.icon))
            Image(nsImage: AttachmentThumbnailHelper.fileIcon(for: entry.path))
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(Color(hex: pal.textStrong))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    if isAllMode && !entry.sourceWorkspace.isEmpty {
                        Text(entry.sourceWorkspace)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(Color(hex: pal.accentText))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(hex: pal.accentTint))
                            .cornerRadius(3)
                    } else if !parentName.isEmpty {
                        Text(parentName)
                            .font(.system(size: 10.5))
                            .foregroundColor(Color(hex: pal.textMuted))
                            .lineLimit(1)
                    }
                    if !entry.note.isEmpty {
                        Text("· \(entry.note)")
                            .font(.system(size: 10.5))
                            .foregroundColor(Color(hex: pal.textSec))
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.sizeStr)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundColor(Color(hex: pal.textSec))
                if !entry.timeStr.isEmpty {
                    Text(String(entry.timeStr.prefix(10)))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundColor(Color(hex: pal.textMuted))
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(alreadyAttached ? Color(hex: pal.accentTint).opacity(0.6) : Color.clear)
        .cornerRadius(6)
        .contentShape(Rectangle())
        .onTapGesture {
            if alreadyAttached {
                if let att = pending.first(where: { $0.path == entry.path }) {
                    ai.removeAttachment(att.id)
                }
            } else {
                ai.appendAttachments([entry.path])
            }
        }
    }

    @ViewBuilder
    func wsPickerTabPill(id: String, title: String, pal: ThemePalette) -> some View {
        let active = local.wsPickerSource == id
        Button(title) {
            local.wsPickerSource = id
        }
        .buttonStyle(.plain)
        .font(.system(size: 11.5, weight: active ? .semibold : .regular))
        .foregroundColor(Color(hex: active ? pal.accentText : pal.textSec))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Color(hex: active ? pal.accentTint : pal.bgElevated))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(hex: active ? pal.accent : pal.borderLight).opacity(active ? 0.5 : 1), lineWidth: 1)
        )
        .cornerRadius(6)
    }

    func handleFileDrop(providers: [NSItemProvider]) {
        let lock = NSLock()
        var collected: [String] = []
        let group = DispatchGroup()
        for prov in providers {
            if prov.canLoadObject(ofClass: URL.self) {
                group.enter()
                _ = prov.loadObject(ofClass: URL.self) { url, _ in
                    defer { group.leave() }
                    if let p = url?.path, !p.isEmpty {
                        lock.lock(); collected.append(p); lock.unlock()
                    }
                }
            }
        }
        group.notify(queue: .main) {
            if !collected.isEmpty {
                ai.appendAttachments(collected)
            }
        }
    }

}
