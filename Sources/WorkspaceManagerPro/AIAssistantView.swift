import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

private final class AIAssistantLocalState: ObservableObject {
    @Published var showWorkspacePicker: Bool = false
    @Published var showModelPopover: Bool = false
    @Published var modelSearchText: String = ""
    @Published var wsPickerSearch: String = ""
    @Published var isDropTargeted: Bool = false
    @Published var dragStartWidth: CGFloat? = nil
    @Published var wideReadingMode: Bool = false
    @Published var autoScrollEnabled: Bool = false
    @Published var composerHeight: CGFloat = 24
    @Published var sessionSearchText: String = ""
    var lastRenderedSessionId: UUID? = nil
    var lastMessageCount: Int = 0
    var scrollOffsetBySession: [UUID: (y: CGFloat, atBottom: Bool)] = [:]
    var isRestoringScroll: Bool = false
    weak var activeScrollView: NSScrollView? = nil
}

struct AIAssistantView: View {
    @ObservedObject var state: AppState
    @ObservedObject var ai: AIController
    @StateObject private var local = AIAssistantLocalState()

    @FocusState private var composerFocused: Bool

    init(state: AppState) {
        self.state = state
        self.ai = state.ai
    }

    var body: some View {
        let pal = state.palette
        HStack(spacing: 0) {
            if state.aiSidebarVisible {
                aiSidebarCard(pal: pal)
                    .frame(width: state.sidebarWidth)

                Rectangle()
                    .fill(Color.clear)
                    .frame(width: 10)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if hovering {
                            NSCursor.resizeLeftRight.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                if local.dragStartWidth == nil {
                                    local.dragStartWidth = state.sidebarWidth
                                }
                                let base = local.dragStartWidth ?? state.sidebarWidth
                                let next = max(180, min(480, base + value.translation.width))
                                state.sidebarWidth = next
                            }
                            .onEnded { _ in
                                local.dragStartWidth = nil
                                state.saveWindowGeometry()
                            }
                    )
            }

            aiDetailCard(pal: pal)
                .frame(minWidth: 460, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Color(hex: pal.bgWin))
        .onChange(of: state.aiComposerFocusTrigger) { _ in
            DispatchQueue.main.async { composerFocused = true }
        }
    }

    // MARK: - Left Session Sidebar

    @ViewBuilder
    private func aiSidebarCard(pal: ThemePalette) -> some View {
        let query = local.sessionSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeSessions = ai.sessions.filter { !$0.isArchived && sessionMatchesQuery($0, query: query) }
        let archivedSessions = ai.sessions.filter { $0.isArchived && sessionMatchesQuery($0, query: query) }
        let anyActivePinned = activeSessions.contains(where: \.isPinned)
        let expandArchived = ai.showArchivedSessions || (!query.isEmpty && !archivedSessions.isEmpty) || (ai.activeSession?.isArchived == true)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("AI 会话")
                    .font(.system(size: max(12, state.fontSize - 1), weight: .semibold))
                    .foregroundColor(Color(hex: pal.textSec))
                Spacer()
                if state.showCommandHints {
                    sessionShortcutKeycap("⌘N", pal: pal)
                }
                Button {
                    _ = ai.createNewSession()
                    composerFocused = true
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Color(hex: pal.icon))
                }
                .buttonStyle(.plain)
                .help("新建对话 (⌘N)")
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: pal.textMuted))
                TextField("搜索会话标题或内容...", text: $local.sessionSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: max(11.5, state.fontSize - 1.5)))
                    .foregroundColor(Color(hex: pal.text))
                if !local.sessionSearchText.isEmpty {
                    Button {
                        local.sessionSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: pal.textMuted))
                    }
                    .buttonStyle(.plain)
                    .help("清空搜索")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(hex: pal.bgElevated))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
            .cornerRadius(6)

            ScrollViewReader { sidebarProxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 2) {
                        if activeSessions.isEmpty && archivedSessions.isEmpty {
                            Text(query.isEmpty ? "暂无会话" : "未找到匹配的会话")
                                .font(.system(size: max(11.5, state.fontSize - 1.5)))
                                .foregroundColor(Color(hex: pal.textMuted))
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 20)
                        } else {
                            ForEach(Array(activeSessions.enumerated()), id: \.element.id) { idx, session in
                                sessionRow(session, index: idx, pal: pal, reservePinSlot: anyActivePinned)
                                    .id(session.id)
                            }

                            if !archivedSessions.isEmpty {
                                Divider()
                                    .padding(.vertical, 6)

                                Button {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        ai.showArchivedSessions.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: expandArchived ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(Color(hex: pal.textMuted))
                                            .frame(width: 12)
                                        Image(systemName: "archivebox")
                                            .font(.system(size: 11))
                                            .foregroundColor(Color(hex: pal.textSec))
                                        Text("已归档 (\(archivedSessions.count))")
                                            .font(.system(size: max(11.5, state.fontSize - 1.5), weight: .medium))
                                            .foregroundColor(Color(hex: pal.textSec))
                                        Spacer()
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if expandArchived {
                                    ForEach(archivedSessions) { session in
                                        sessionRow(session, index: nil, pal: pal, reservePinSlot: false)
                                            .opacity(0.88)
                                            .id(session.id)
                                    }
                                }
                            }
                        }
                    }
                    .padding(2)
                }
                .onChange(of: ai.activeSessionId) { newId in
                    guard let id = newId else { return }
                    withAnimation(.easeOut(duration: 0.12)) {
                        sidebarProxy.scrollTo(id)
                    }
                }
            }
            .frame(minHeight: 0, maxHeight: .infinity)
            .clipped()
        }
        .padding(12)
        .background(Color(hex: pal.bgCard))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: pal.borderLight), lineWidth: 1)
        )
        .cornerRadius(12)
    }

    private func sessionMatchesQuery(_ session: AIChatSession, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        if session.title.localizedCaseInsensitiveContains(query) { return true }
        if session.pendingAttachments.contains(where: { $0.name.localizedCaseInsensitiveContains(query) }) {
            return true
        }
        return session.messages.contains { msg in
            msg.content.localizedCaseInsensitiveContains(query)
                || msg.attachments.contains(where: { $0.name.localizedCaseInsensitiveContains(query) })
        }
    }

    @ViewBuilder
    private func sessionRow(_ session: AIChatSession, index: Int?, pal: ThemePalette, reservePinSlot: Bool) -> some View {
        let isSelected = ai.activeSessionId == session.id
        HStack(spacing: 6) {
            if ai.renamingSessionId == session.id {
                InlineSessionRenameField(
                    text: $ai.renamingSessionTitle,
                    fontSize: state.fontSize - 1,
                    textColorHex: pal.textStrong,
                    onCommit: { ai.commitRenameSession() },
                    onCancel: { ai.cancelRenameSession() }
                )
                .frame(height: max(20, state.fontSize + 6))
                .padding(.horizontal, 4)
                .background(Color(hex: pal.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(hex: pal.focusBorder), lineWidth: 1))
                .cornerRadius(4)
            } else {
                Text(session.title)
                    .font(.system(size: state.fontSize - 0.5, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(Color(hex: isSelected ? pal.textStrong : pal.text))
                    .lineLimit(1)
                    .truncationMode(.tail)
                let attCount = session.pendingAttachments.count + session.messages.reduce(0) { $0 + $1.attachments.count }
                if attCount > 0 {
                    Image(systemName: "paperclip")
                        .font(.system(size: 10))
                        .foregroundColor(Color(hex: pal.textMuted))
                }
            }
            Spacer(minLength: 4)
            if state.showCommandHints, let idx = index, idx < 9 {
                sessionShortcutKeycap("⌘\(idx + 1)", pal: pal)
            } else {
                HStack(spacing: 4) {
                    Text(Self.formatRelativeTime(session.updatedAt))
                        .font(.system(size: max(10, state.fontSize - 3.5)).monospacedDigit())
                        .foregroundColor(Color(hex: pal.textMuted))
                    if !session.messages.isEmpty {
                        Text("· \(max(1, session.messages.count / 2))")
                            .font(.system(size: max(10, state.fontSize - 3.5), weight: .semibold).monospacedDigit())
                            .foregroundColor(Color(hex: pal.textSec))
                    }
                    if reservePinSlot {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10))
                            .foregroundColor(Color(hex: pal.icon))
                            .opacity(session.isPinned ? 1 : 0)
                            .frame(width: 12, alignment: .center)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Color(hex: pal.accentTint) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isSelected ? Color(hex: pal.accent).opacity(pal.isDark ? 0.45 : 0.30) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .help(session.title)
        .onTapGesture {
            ai.selectSession(session.id)
            composerFocused = false
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
        .overlay(
            RightClickMenuOverlay {
                let menu = NSMenu()
                if !session.isArchived {
                    menu.addItem(ActionMenuItem(session.isPinned ? "取消置顶" : "置顶会话", symbol: session.isPinned ? "pin.slash" : "pin") {
                        ai.togglePinSession(session.id)
                    })
                }
                menu.addItem(ActionMenuItem("重命名...", symbol: "pencil") {
                    ai.beginRenameSession(session.id)
                })
                menu.addItem(ActionMenuItem(session.isArchived ? "取消归档" : "归档会话", symbol: session.isArchived ? "tray.and.arrow.up" : "archivebox") {
                    ai.toggleArchiveSession(session.id)
                })
                menu.addItem(.separator())
                menu.addItem(ActionMenuItem("删除对话", symbol: "trash") {
                    ai.deleteSession(session.id)
                })
                return menu
            }
        )
    }

    // MARK: - Right Chat Detail Card

    @ViewBuilder
    private func aiDetailCard(pal: ThemePalette) -> some View {
        let session = ai.activeSession
        let currentModelId = session?.modelId ?? ai.config.defaultModelId
        let currentThinking = session?.thinkingLevel ?? ai.config.thinkingLevel

        VStack(spacing: 0) {
            // Header bar: Model selector (frequency sorted) + Thinking level + Quick actions
            HStack(spacing: 10) {
                Button {
                    local.showModelPopover.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color(hex: pal.accent))
                        Text(ai.availableModels.first(where: { $0.id == currentModelId })?.displayName ?? currentModelId)
                            .font(.system(size: max(12, state.fontSize - 1), weight: .semibold))
                            .foregroundColor(Color(hex: pal.textStrong))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Color(hex: pal.textSec))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(hex: pal.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $local.showModelPopover, arrowEdge: .bottom) {
                    modelPickerPopover(currentModelId: currentModelId, pal: pal)
                }

                // Thinking Level Segmented Control (低 / 中 / 高)
                HStack(spacing: 2) {
                    Text("思考")
                        .font(.system(size: max(11, state.fontSize - 2)))
                        .foregroundColor(Color(hex: pal.textSec))
                        .padding(.horizontal, 6)
                    ForEach(ThinkingLevel.allCases) { lvl in
                        let active = currentThinking == lvl
                        Button(lvl.displayName) {
                            ai.setThinkingLevel(lvl)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: max(11, state.fontSize - 2), weight: active ? .semibold : .regular))
                        .foregroundColor(Color(hex: active ? pal.accentText : pal.textSec))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(active ? Color(hex: pal.accentTint) : Color.clear)
                        .cornerRadius(5)
                    }
                }
                .padding(2)
                .background(Color(hex: pal.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                .cornerRadius(6)

                Button {
                    ai.setWebSearchEnabled(!ai.config.webSearchEnabled)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                            .font(.system(size: 11))
                        Text("联网搜索")
                            .font(.system(size: max(11, state.fontSize - 2), weight: ai.config.webSearchEnabled ? .semibold : .regular))
                    }
                    .foregroundColor(Color(hex: ai.config.webSearchEnabled ? pal.accentText : pal.textSec))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color(hex: ai.config.webSearchEnabled ? pal.accentTint : pal.bgElevated))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(hex: ai.config.webSearchEnabled ? pal.accent : pal.borderLight).opacity(ai.config.webSearchEnabled ? 0.5 : 1), lineWidth: 1)
                    )
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help("开启或关闭 Google 联网搜索 (Grounding)")

                Spacer()

                Button {
                    local.wideReadingMode.toggle()
                } label: {
                    Image(systemName: local.wideReadingMode ? "arrow.right.and.line.vertical.and.arrow.left" : "arrow.left.and.line.vertical.and.arrow.right")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: local.wideReadingMode ? pal.accentText : pal.textSec))
                        .frame(width: 26, height: 26)
                        .background(Color(hex: local.wideReadingMode ? pal.accentTint : pal.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help(local.wideReadingMode ? "切换为居中舒适阅读宽度 (700px)" : "切换为全宽显示")

                Button("快捷浮窗") {
                    state.quickChatController?.toggle()
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(11.5, state.fontSize - 2), height: 26))
                .help("打开独立 Quick Chat 浮窗 (\(ai.config.quickChatHotkey))")

                if let s = session, !s.messages.isEmpty {
                    Button("清空") {
                        ai.clearCurrentSessionMessages()
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(11.5, state.fontSize - 2), height: 26))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Rectangle().fill(Color(hex: pal.divider)).frame(height: 1)

            // Message Stream
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    ScrollView(.vertical, showsIndicators: true) {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            VStack(alignment: .leading, spacing: 14) {
                                if let s = session, !s.messages.isEmpty {
                                    let lastId = s.messages.last?.id
                                    ForEach(s.messages) { msg in
                                        messageRow(msg, isLastMessage: msg.id == lastId, pal: pal)
                                            .id(msg.id)
                                    }
                                } else {
                                    emptyChatPlaceholder(pal: pal)
                                }

                                if let err = ai.errorMessage {
                                    HStack(spacing: 8) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .foregroundColor(Color(hex: pal.danger))
                                        Text(err)
                                            .font(.system(size: max(12, state.fontSize - 1)))
                                            .foregroundColor(Color(hex: pal.danger))
                                            .textSelection(.enabled)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color(hex: pal.dangerBg))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.dangerBorder), lineWidth: 1))
                                    .cornerRadius(8)
                                }
                                Color.clear.frame(height: 1).id("AI_BOTTOM")
                            }
                            .frame(maxWidth: local.wideReadingMode ? .infinity : 700, alignment: .leading)
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                        .background(
                            ScrollPositionBridge(
                                onAttachScrollView: { sv in
                                    local.activeScrollView = sv
                                },
                                onScrollChanged: { y, atBottom in
                                    guard !local.isRestoringScroll else { return }
                                    if let sid = local.lastRenderedSessionId ?? ai.activeSessionId {
                                        local.scrollOffsetBySession[sid] = (y, atBottom)
                                    }
                                },
                                onScrollUp: {
                                    if ai.isStreaming && local.autoScrollEnabled {
                                        local.autoScrollEnabled = false
                                    }
                                }
                            )
                        )
                    }

                    if let s = session, s.messages.count >= 2 {
                        Button {
                            local.autoScrollEnabled = true
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo("AI_BOTTOM", anchor: .bottom)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 12))
                                if ai.isStreaming && !local.autoScrollEnabled {
                                    Text("恢复跟随")
                                        .font(.system(size: 11, weight: .medium))
                                }
                            }
                            .foregroundColor(Color(hex: (ai.isStreaming && !local.autoScrollEnabled) ? pal.accentText : pal.textSec))
                            .padding(.horizontal, (ai.isStreaming && !local.autoScrollEnabled) ? 10 : 7)
                            .padding(.vertical, 6)
                            .background(Color(hex: pal.bgCard).opacity(0.95))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: pal.border), lineWidth: 1))
                            .cornerRadius(14)
                            .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(14)
                        .help("回到底部并跟随生成")
                    }
                }
                .onAppear {
                    local.lastRenderedSessionId = ai.activeSessionId
                    local.lastMessageCount = session?.messages.count ?? 0
                }
                .onChange(of: ai.activeSessionId) { newId in
                    local.lastRenderedSessionId = newId
                    local.lastMessageCount = ai.activeSession?.messages.count ?? 0
                    guard let newId = newId else { return }
                    local.isRestoringScroll = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                        if let saved = local.scrollOffsetBySession[newId], !saved.atBottom,
                           let sv = local.activeScrollView,
                           let docView = sv.documentView {
                            local.autoScrollEnabled = false
                            let maxY = max(0, docView.bounds.height - sv.contentView.bounds.height)
                            let targetY = min(maxY, max(0, saved.y))
                            sv.contentView.scroll(to: NSPoint(x: 0, y: targetY))
                            sv.reflectScrolledClipView(sv.contentView)
                        } else {
                            local.autoScrollEnabled = false
                            proxy.scrollTo("AI_BOTTOM", anchor: .bottom)
                        }
                        DispatchQueue.main.async {
                            local.isRestoringScroll = false
                        }
                    }
                }
                .onChange(of: session?.messages.last?.content) { _ in
                    if local.autoScrollEnabled {
                        proxy.scrollTo("AI_BOTTOM", anchor: .bottom)
                    }
                }
                .onChange(of: session?.messages.count) { newCount in
                    let count = newCount ?? 0
                    let oldCount = local.lastMessageCount
                    local.lastMessageCount = count
                    if local.lastRenderedSessionId == ai.activeSessionId, count > oldCount {
                        local.autoScrollEnabled = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            guard let userMsgId = ai.activeSession?.messages.last(where: { $0.role == .user })?.id else { return }
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(userMsgId, anchor: .top)
                            }
                        }
                    }
                }
            }
            .background(Color(hex: pal.isDark ? pal.bgWin : "#F4F5F6"))
            .frame(minHeight: 0, maxHeight: .infinity)
            .clipped()

            Rectangle().fill(Color(hex: pal.divider)).frame(height: 1)

            // Composer Area
            composerArea(session: session, pal: pal)
        }
        .background(Color(hex: pal.bgCard))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: local.isDropTargeted ? pal.accent : pal.borderLight), lineWidth: local.isDropTargeted ? 1.5 : 1)
        )
        .cornerRadius(12)
        .onDrop(of: [UTType.fileURL], isTargeted: $local.isDropTargeted) { providers in
            handleFileDrop(providers: providers)
            return true
        }
    }

    @ViewBuilder
    private func emptyChatPlaceholder(pal: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("工作区 AI 分析助手")
                .font(.system(size: state.fontSize + 2, weight: .semibold))
                .foregroundColor(Color(hex: pal.textStrong))
            Text("• 在工作区或最近历史右键「发送到 AI 分析」，或直接拖放文件到此处。\n• 点击下方「+ 工作区文件」可快速追加当前工作区里的多个文档。\n• 使用全局热键 \(ai.config.quickChatHotkey) 可随时呼出独立 Quick Chat 浮窗替代 Alfred。")
                .font(.system(size: max(12, state.fontSize - 1)))
                .foregroundColor(Color(hex: pal.textSec))
                .lineSpacing(4)
            if ai.apiKey.isEmpty {
                Button("前往设置配置 Gemini API Key") {
                    state.showSettingsSheet = true
                }
                .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1), height: 28))
                .padding(.top, 4)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: pal.bgElevated))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
        .cornerRadius(10)
    }

    @ViewBuilder
    private func messageRow(_ msg: AIMessage, isLastMessage: Bool, pal: ThemePalette) -> some View {
        if msg.role == .user {
            VStack(alignment: .trailing, spacing: 6) {
                if !msg.attachments.isEmpty {
                    FlowWrapChips(attachments: msg.attachments, pal: pal, fontSize: state.fontSize, removable: false) { _ in }
                }
                Text(msg.content)
                    .font(.system(size: state.fontSize))
                    .foregroundColor(Color(hex: pal.textStrong))
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(hex: pal.accentTint))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color(hex: pal.accent).opacity(pal.isDark ? 0.45 : 0.30), lineWidth: 1)
                    )
                    .cornerRadius(10)
                    .overlay(
                        RightClickMenuOverlay {
                            let menu = NSMenu()
                            menu.addItem(ActionMenuItem("复制提问", symbol: "doc.on.doc") {
                                MarkdownClipboardHelper.copyMarkdown(msg.content)
                            })
                            if !ai.isStreaming {
                                menu.addItem(.separator())
                                menu.addItem(ActionMenuItem("删除此条记录", symbol: "trash") {
                                    ai.deleteMessage(msg.id)
                                })
                            }
                            return menu
                        }
                    )
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if !msg.thinking.isEmpty {
                    let isThinkingLive = isLastMessage && ai.isStreaming && msg.content.isEmpty
                    let thinkTitle = isThinkingLive
                        ? "思考中（\(msg.thinking.count) 字）..."
                        : "思考过程（\(msg.thinking.count) 字）"
                    DisclosureGroup(thinkTitle) {
                        MarkdownTextView(
                            text: msg.thinking,
                            palette: pal,
                            fontSize: max(11.5, state.fontSize - 2),
                            textColorHex: pal.textSec
                        )
                        .padding(.top, 4)
                    }
                    .font(.system(size: max(11.5, state.fontSize - 2), weight: .medium))
                    .foregroundColor(Color(hex: isThinkingLive ? pal.accentText : pal.textSec))
                    .padding(8)
                    .background(Color(hex: pal.bgElevated))
                    .cornerRadius(8)
                }

                if msg.content.isEmpty && ai.isStreaming {
                    Text("正在生成回答...")
                        .font(.system(size: state.fontSize))
                        .foregroundColor(Color(hex: pal.textSec))
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if msg.content.isEmpty && !ai.isStreaming {
                    HStack(spacing: 10) {
                        Text("已停止生成")
                            .font(.system(size: max(12, state.fontSize - 1)))
                            .foregroundColor(Color(hex: pal.textMuted))
                        Spacer()
                        if isLastMessage {
                            Button {
                                ai.regenerateLastResponse()
                            } label: {
                                Label("重新生成", systemImage: "arrow.clockwise")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(Color(hex: pal.accentText))
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            ai.deleteMessage(msg.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                                .font(.system(size: 11.5))
                                .foregroundColor(Color(hex: pal.danger))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    MarkdownTextView(
                        text: msg.content,
                        palette: pal,
                        fontSize: state.fontSize,
                        textColorHex: pal.isDark ? nil : "#2B3038"
                    )
                }

                if !msg.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("参考来源")
                            .font(.system(size: max(10.5, state.fontSize - 3), weight: .semibold))
                            .foregroundColor(Color(hex: pal.textSec))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(msg.sources) { src in
                                    if let url = URL(string: src.url) {
                                        Link(destination: url) {
                                            HStack(spacing: 4) {
                                                Image(systemName: "globe")
                                                    .font(.system(size: 10))
                                                Text(src.title)
                                                    .lineLimit(1)
                                            }
                                            .font(.system(size: max(10.5, state.fontSize - 3)))
                                            .foregroundColor(Color(hex: pal.accentText))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color(hex: pal.accentTint))
                                            .cornerRadius(5)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, 2)
                }

                if !msg.content.isEmpty {
                    HStack(spacing: 10) {
                        if !msg.modelId.isEmpty {
                            Text(msg.modelId)
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: pal.textMuted))
                        }
                        if let ms = msg.durationMs {
                            Text(String(format: "%.1fs", Double(ms) / 1000.0))
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundColor(Color(hex: pal.textMuted))
                        }
                        if let tok = msg.tokenCount {
                            Text("\(tok) tokens")
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundColor(Color(hex: pal.textMuted))
                        }
                        Spacer()
                        if isLastMessage && !ai.isStreaming {
                            Button {
                                ai.regenerateLastResponse()
                            } label: {
                                Label("重新生成", systemImage: "arrow.clockwise")
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(hex: pal.textSec))
                            }
                            .buttonStyle(.plain)
                            .help("使用当前模型、思考深度与联网配置重新生成")
                        }

                        CopyActionButton(
                            title: "复制 Markdown",
                            copiedTitle: "已复制",
                            icon: "doc.on.doc",
                            palette: pal,
                            fontSize: 11
                        ) {
                            MarkdownClipboardHelper.copyMarkdown(msg.content)
                        }

                        CopyActionButton(
                            title: "复制富文本",
                            copiedTitle: "已复制富文本",
                            icon: "doc.richtext",
                            palette: pal,
                            fontSize: 11
                        ) {
                            MarkdownClipboardHelper.copyRichText(msg.content, fontSize: state.fontSize)
                        }
                        .help("带标题、加粗、列表样式粘贴到 Word / 飞书 / 备忘录")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: pal.isDark ? pal.bgCard : "#FBFBF8"))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
            .cornerRadius(10)
            .overlay(
                RightClickMenuOverlay {
                    let menu = NSMenu()
                    if !msg.content.isEmpty {
                        menu.addItem(ActionMenuItem("复制 Markdown", symbol: "doc.on.doc") {
                            MarkdownClipboardHelper.copyMarkdown(msg.content)
                        })
                        menu.addItem(ActionMenuItem("复制富文本", symbol: "doc.richtext") {
                            MarkdownClipboardHelper.copyRichText(msg.content, fontSize: state.fontSize)
                        })
                    }
                    if !ai.isStreaming {
                        if menu.items.count > 0 { menu.addItem(.separator()) }
                        if isLastMessage {
                            menu.addItem(ActionMenuItem("重新生成", symbol: "arrow.clockwise") {
                                ai.regenerateLastResponse()
                            })
                        }
                        menu.addItem(ActionMenuItem("删除此条记录", symbol: "trash") {
                            ai.deleteMessage(msg.id)
                        })
                    }
                    return menu
                }
            )

            if isLastMessage && !ai.isStreaming {
                if ai.isGeneratingFollowUps {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.7)
                        Text("正在生成猜你想问...")
                            .font(.system(size: max(11, state.fontSize - 2.5)))
                            .foregroundColor(Color(hex: pal.textMuted))
                    }
                    .padding(.top, 2)
                } else if !ai.followUpSuggestions.isEmpty {
                    FollowUpSuggestionsBar(
                        suggestions: ai.followUpSuggestions,
                        pal: pal,
                        fontSize: state.fontSize
                    ) { question, sendNow in
                        ai.applySuggestedQuestion(question, toQuickChat: false, sendImmediately: sendNow)
                        if !sendNow {
                            composerFocused = true
                            state.aiComposerFocusTrigger += 1
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    // MARK: - Composer

    @ViewBuilder
    private func composerArea(session: AIChatSession?, pal: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let s = session, !s.pendingAttachments.isEmpty {
                FlowWrapChips(attachments: s.pendingAttachments, pal: pal, fontSize: state.fontSize, removable: true) { att in
                    ai.removeAttachment(att.id)
                }
            }

            // Quick prompts & Workspace File Append
            HStack(spacing: 6) {
                Button {
                    local.wsPickerSearch = ""
                    local.showWorkspacePicker.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus.circle.fill")
                        Text("工作区文件")
                    }
                    .font(.system(size: max(11.5, state.fontSize - 2), weight: .medium))
                    .foregroundColor(Color(hex: pal.accentText))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: pal.accentTint))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $local.showWorkspacePicker, arrowEdge: .top) {
                    workspaceFilePickerPopover(pal: pal)
                }
                .help("从当前工作区快速追加文件到对话")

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
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: pal.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                    .cornerRadius(6)
                    .disabled(ai.isStreaming)
                    .help(action.sendsImmediately ? "直接发送：\(action.prompt)" : "填入提问模板：\(action.prompt)")
                }
                Spacer()
            }

            HStack(alignment: .bottom, spacing: 8) {
                MultilineChatInputView(
                    text: $ai.composerText,
                    measuredHeight: $local.composerHeight,
                    placeholder: "输入问题（↩ 发送 · ⇧↩ 换行 · 支持 ⌘V 粘贴图片/文件或拖入附件）...",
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

    private struct QuickPromptAction: Identifiable {
        let id: String
        let prompt: String
        let sendsImmediately: Bool
    }

    private func contextualQuickActions(for session: AIChatSession?) -> [QuickPromptAction] {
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
    private func modelPickerPopover(currentModelId: String, pal: ThemePalette) -> some View {
        let filtered = ai.availableModels.filter { m in
            let q = local.modelSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return m.displayName.lowercased().contains(q) || m.id.lowercased().contains(q)
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("选择 Gemini 模型（按使用频率排序）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(hex: pal.textSec))
                Spacer()
                Button("刷新") {
                    Task {
                        _ = try? await ai.refreshRemoteModels()
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundColor(Color(hex: pal.accentText))
            }

            TextField("搜索模型...", text: $local.modelSearchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Color(hex: pal.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(filtered) { m in
                        let selected = m.id == currentModelId
                        HStack(spacing: 6) {
                            Text(m.displayName)
                                .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                .foregroundColor(Color(hex: pal.textStrong))
                                .lineLimit(1)
                            Spacer()
                            if m.usageCount > 0 {
                                Text("\(m.usageCount)次")
                                    .font(.system(size: 10.5).monospacedDigit())
                                    .foregroundColor(Color(hex: pal.textMuted))
                            }
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Color(hex: pal.accent))
                            }
                            Button {
                                ai.togglePinModel(m.id)
                            } label: {
                                Image(systemName: m.isPinned ? "star.fill" : "star")
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(hex: m.isPinned ? pal.accent : pal.textMuted))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(selected ? Color(hex: pal.accentTint) : Color.clear)
                        .cornerRadius(5)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            ai.selectModel(m.id)
                            local.showModelPopover = false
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
    private func workspaceFilePickerPopover(pal: ThemePalette) -> some View {
        let entries = state.wsEntries.filter { entry in
            let q = local.wsPickerSearch.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return true }
            return entry.matches(query: q)
        }
        let attachedSet = Set(ai.activeSession?.pendingAttachments.map { $0.path } ?? [])

        VStack(alignment: .leading, spacing: 8) {
            Text("从工作区「\(state.selectedWorkspaceName)」快速追加")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: pal.textStrong))

            TextField("过滤文件名 / 拼音...", text: $local.wsPickerSearch)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Color(hex: pal.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))

            if entries.isEmpty {
                Text("暂无可选文件")
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: pal.textSec))
                    .padding(.vertical, 12)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(entries) { entry in
                            let already = attachedSet.contains(entry.path)
                            HStack(spacing: 6) {
                                Image(systemName: already ? "checkmark.circle.fill" : "plus.circle")
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(hex: already ? pal.accent : pal.icon))
                                Text(entry.name)
                                    .font(.system(size: 12.5))
                                    .foregroundColor(Color(hex: pal.text))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(entry.sizeStr)
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundColor(Color(hex: pal.textMuted))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(already ? Color(hex: pal.accentTint).opacity(0.6) : Color.clear)
                            .cornerRadius(5)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if already {
                                    if let att = ai.activeSession?.pendingAttachments.first(where: { $0.path == entry.path }) {
                                        ai.removeAttachment(att.id)
                                    }
                                } else {
                                    ai.appendAttachments([entry.path])
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
        .padding(12)
        .frame(width: 340)
        .background(Color(hex: pal.bgCard))
    }

    private func handleFileDrop(providers: [NSItemProvider]) {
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

    private func sessionShortcutKeycap(_ label: String, pal: ThemePalette) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundColor(Color(hex: pal.accentText))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Color(hex: pal.bgCard))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color(hex: pal.accent).opacity(0.45), lineWidth: 1)
            )
            .cornerRadius(4)
    }

    private static func formatRelativeTime(_ ts: TimeInterval) -> String {
        let diff = Date().timeIntervalSince1970 - ts
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(Int(diff / 60))分前" }
        let cal = Calendar.current
        let date = Date(timeIntervalSince1970: ts)
        let fmt = DateFormatter()
        if cal.isDateInToday(date) {
            fmt.dateFormat = "HH:mm"
            return fmt.string(from: date)
        }
        if cal.isDateInYesterday(date) {
            return "昨天"
        }
        fmt.dateFormat = "MM-dd"
        return fmt.string(from: date)
    }
}

struct FollowUpSuggestionsBar: View {
    let suggestions: [String]
    let pal: ThemePalette
    let fontSize: CGFloat
    let onSelect: (String, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Color(hex: pal.accent))
                Text("猜你想问（点击填入可编辑 · ⌘点击直接发送）")
                    .font(.system(size: max(10.5, fontSize - 3), weight: .medium))
                    .foregroundColor(Color(hex: pal.textMuted))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(suggestions, id: \.self) { question in
                        Button {
                            let sendNow = NSApp.currentEvent?.modifierFlags.contains(.command) == true
                            onSelect(question, sendNow)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.turn.down.right")
                                    .font(.system(size: 10))
                                    .foregroundColor(Color(hex: pal.accent))
                                Text(question)
                                    .font(.system(size: max(11.5, fontSize - 2)))
                                    .foregroundColor(Color(hex: pal.text))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(hex: pal.bgCard))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color(hex: pal.accent).opacity(pal.isDark ? 0.38 : 0.25), lineWidth: 1)
                            )
                            .cornerRadius(14)
                        }
                        .buttonStyle(.plain)
                        .help("点击填入输入框编辑：\(question)")
                    }
                }
            }
        }
    }
}

struct FlowWrapChips: View {
    let attachments: [AIAttachment]
    let pal: ThemePalette
    let fontSize: CGFloat
    let removable: Bool
    let onRemove: (AIAttachment) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachments) { att in
                    let isImg = att.exists && AttachmentThumbnailHelper.isImageFile(att.path)
                    let thumb = isImg ? AttachmentThumbnailHelper.thumbnail(for: att.path, maxPixelSize: 96) : nil

                    HStack(spacing: 6) {
                        Button {
                            AttachmentPreviewPanelController.shared.preview(attachment: att)
                        } label: {
                            HStack(spacing: 7) {
                                if let thumb = thumb {
                                    Image(nsImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 34, height: 34)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5)
                                                .stroke(Color(hex: pal.borderLight), lineWidth: 1)
                                        )
                                } else if att.exists {
                                    Image(nsImage: AttachmentThumbnailHelper.fileIcon(for: att.path))
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 24, height: 24)
                                } else {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 14))
                                        .foregroundColor(Color(hex: pal.danger))
                                        .frame(width: 24, height: 24)
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(att.name)
                                        .font(.system(size: max(11, fontSize - 2), weight: .medium))
                                        .foregroundColor(Color(hex: att.exists ? pal.text : pal.danger))
                                        .lineLimit(1)
                                        .frame(maxWidth: isImg ? 120 : 150, alignment: .leading)
                                    Text(att.exists ? (att.isDirectory ? "文件夹" : att.sizeStr) : "文件不存在")
                                        .font(.system(size: 10))
                                        .foregroundColor(Color(hex: att.exists ? pal.textMuted : pal.danger))
                                        .lineLimit(1)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!att.exists)

                        if removable {
                            Button {
                                onRemove(att)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(hex: pal.textMuted))
                            }
                            .buttonStyle(.plain)
                            .help("移除附件")
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(hex: pal.badgeBg))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                    .cornerRadius(8)
                    .help(att.exists ? "点击预览：\(att.name)\n\(att.path)" : "文件不存在：\(att.path)")
                }
            }
        }
    }
}

private struct ScrollPositionBridge: NSViewRepresentable {
    let onAttachScrollView: (NSScrollView) -> Void
    let onScrollChanged: (CGFloat, Bool) -> Void
    let onScrollUp: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = ScrollDetectNSView()
        view.onAttachScrollView = onAttachScrollView
        view.onScrollChanged = onScrollChanged
        view.onScrollUp = onScrollUp
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let v = nsView as? ScrollDetectNSView else { return }
        v.onAttachScrollView = onAttachScrollView
        v.onScrollChanged = onScrollChanged
        v.onScrollUp = onScrollUp
    }

    private final class ScrollDetectNSView: NSView {
        var onAttachScrollView: ((NSScrollView) -> Void)?
        var onScrollChanged: ((CGFloat, Bool) -> Void)?
        var onScrollUp: (() -> Void)?
        private var wheelMonitor: Any?
        private var boundsObserver: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                DispatchQueue.main.async { [weak self] in
                    self?.attachScrollViewIfNeeded()
                }
                if wheelMonitor == nil {
                    wheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] ev in
                        guard let self = self,
                              let win = self.window,
                              ev.window === win,
                              ev.scrollingDeltaY > 2 else {
                            return ev
                        }
                        let pt = self.convert(ev.locationInWindow, from: nil)
                        if self.bounds.contains(pt) {
                            DispatchQueue.main.async {
                                self.onScrollUp?()
                            }
                        }
                        return ev
                    }
                }
            } else {
                cleanup()
            }
        }

        private func attachScrollViewIfNeeded() {
            guard let sv = enclosingScrollView else { return }
            onAttachScrollView?(sv)
            if boundsObserver == nil {
                sv.contentView.postsBoundsChangedNotifications = true
                boundsObserver = NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification,
                    object: sv.contentView,
                    queue: .main
                ) { [weak self, weak sv] _ in
                    guard let self = self, let sv = sv, let docView = sv.documentView else { return }
                    let y = sv.contentView.bounds.origin.y
                    let maxY = max(0, docView.bounds.height - sv.contentView.bounds.height)
                    let atBottom = (maxY - y) <= 24
                    self.onScrollChanged?(y, atBottom)
                }
            }
        }

        private func cleanup() {
            if let m = wheelMonitor {
                NSEvent.removeMonitor(m)
                wheelMonitor = nil
            }
            if let obs = boundsObserver {
                NotificationCenter.default.removeObserver(obs)
                boundsObserver = nil
            }
        }

        deinit {
            cleanup()
        }
    }
}

private struct InlineSessionRenameField: NSViewRepresentable {
    @Binding var text: String
    let fontSize: CGFloat
    let textColorHex: String
    let onCommit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> RenameNSTextField {
        let tf = RenameNSTextField()
        tf.isBordered = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = NSFont.systemFont(ofSize: fontSize)
        tf.textColor = NSColor(Color(hex: textColorHex))
        tf.stringValue = text
        tf.delegate = context.coordinator
        tf.lineBreakMode = .byTruncatingTail
        return tf
    }

    func updateNSView(_ tf: RenameNSTextField, context: Context) {
        context.coordinator.parent = self
        tf.font = NSFont.systemFont(ofSize: fontSize)
        tf.textColor = NSColor(Color(hex: textColorHex))
        if tf.stringValue != text && tf.currentEditor() == nil {
            tf.stringValue = text
        }
        tf.focusAndSelectAllIfNeeded()
    }

    final class RenameNSTextField: NSTextField {
        private var didAutoSelect = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            focusAndSelectAllIfNeeded()
        }

        func focusAndSelectAllIfNeeded() {
            guard window != nil, !didAutoSelect else { return }
            didAutoSelect = true
            DispatchQueue.main.async { [weak self] in
                guard let self = self, let win = self.window else { return }
                win.makeFirstResponder(self)
                self.currentEditor()?.selectAll(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: InlineSessionRenameField
        var didFinish = false

        init(_ parent: InlineSessionRenameField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            if let tf = obj.object as? NSTextField {
                parent.text = tf.stringValue
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard !didFinish else { return }
            didFinish = true
            parent.onCommit()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                guard !textView.hasMarkedText() else { return false }
                didFinish = true
                parent.onCommit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                didFinish = true
                parent.onCancel()
                return true
            }
            return false
        }
    }
}
