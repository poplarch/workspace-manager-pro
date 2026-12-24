import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

private final class AIAssistantLocalState: ObservableObject {
    @Published var showWorkspacePicker: Bool = false
    @Published var showModelPopover: Bool = false
    @Published var modelPickerProvider: AIProvider = .gemini
    @Published var modelSearchText: String = ""
    @Published var wsPickerSearch: String = ""
    @Published var wsPickerSource: String = "__ALL__"
    @Published var isDropTargeted: Bool = false
    @Published var dragStartWidth: CGFloat? = nil
    @Published var wideReadingMode: Bool = false
    @Published var autoScrollEnabled: Bool = false
    @Published var composerHeight: CGFloat = 24
    @Published var sessionSearchText: String = ""
    @Published var activeQuestionIndex: Int? = nil
    @Published var hoveredQuestionIndex: Int? = nil
    @Published var hoveredGroupId: String? = nil
    @Published var isAtTop: Bool = true
    @Published var isAtBottom: Bool = true
    @Published var showJumpControls: Bool = false
    @Published var isHoveringJumpButtons: Bool = false
    @Published var hoveredJumpButton: String? = nil
    var jumpHideWorkItem: DispatchWorkItem? = nil
    var groupHoverHideWorkItem: DispatchWorkItem? = nil
    var questionMinYById: [UUID: CGFloat] = [:]
    var lastProgrammaticJumpAt: TimeInterval = 0
    var pendingBottomAnchorSessionId: UUID? = nil
    var pendingAnchorExpireWorkItem: DispatchWorkItem? = nil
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
                    .clearInputOnEscape($local.sessionSearchText)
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
                    let current = ai.activeSession?.provider ?? ai.config.provider
                    local.modelPickerProvider = ai.chatModelChoices.contains(where: { $0.provider == current }) ? current : (ai.geminiReady ? .gemini : .grok)
                    local.showModelPopover.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color(hex: pal.accent))
                        Text(ai.chatModelChoices.first(where: { $0.provider == (session?.provider ?? ai.config.provider) && $0.modelId == currentModelId })?.displayName ?? currentModelId)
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
                .help(local.wideReadingMode ? "切换为居中舒适阅读宽度 (860px)" : "切换为全宽显示")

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
                let questionTurns = buildQuestionTurns(from: session)
                let railEntries = buildQuestionRailEntries(from: questionTurns)
                ZStack {
                    ScrollView(.vertical, showsIndicators: true) {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            VStack(alignment: .leading, spacing: 14) {
                                Color.clear.frame(height: 1).id("AI_TOP")

                                if let s = session, !s.messages.isEmpty {
                                    let lastId = s.messages.last?.id
                                    ForEach(s.messages) { msg in
                                        messageRow(msg, isLastMessage: msg.id == lastId, pal: pal)
                                            .id(msg.id)
                                            .background(
                                                Group {
                                                    if msg.role == .user {
                                                        GeometryReader { geo in
                                                            Color.clear.preference(
                                                                key: QuestionOffsetsPreferenceKey.self,
                                                                value: [msg.id: geo.frame(in: .named("AI_CHAT_VSTACK")).minY]
                                                            )
                                                        }
                                                    }
                                                }
                                            )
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
                            .coordinateSpace(name: "AI_CHAT_VSTACK")
                            .onPreferenceChange(QuestionOffsetsPreferenceKey.self) { offsets in
                                local.questionMinYById = offsets
                            }
                            .frame(maxWidth: local.wideReadingMode ? .infinity : 860, alignment: .leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, questionTurns.count >= 2 ? 32 : 16)
                        .padding(.trailing, 16)
                        .padding(.vertical, 16)
                        .background(
                            ScrollPositionBridge(
                                onAttachScrollView: { sv in
                                    local.activeScrollView = sv
                                },
                                onScrollChanged: { y, atBottom in
                                    let atTop = y <= 24
                                    if local.isAtTop != atTop { local.isAtTop = atTop }
                                    if local.isAtBottom != atBottom { local.isAtBottom = atBottom }
                                    guard !local.isRestoringScroll else { return }
                                    triggerJumpControlsAutoHide()
                                    syncActiveQuestionOnScroll(
                                        scrollY: y,
                                        atBottom: atBottom,
                                        turns: questionTurns
                                    )
                                    if let sid = local.lastRenderedSessionId ?? ai.activeSessionId {
                                        local.scrollOffsetBySession[sid] = (y, atBottom)
                                    }
                                },
                                onScrollUp: {
                                    local.pendingBottomAnchorSessionId = nil
                                    local.pendingAnchorExpireWorkItem?.cancel()
                                    if ai.isStreaming && local.autoScrollEnabled {
                                        local.autoScrollEnabled = false
                                    }
                                },
                                onDocumentHeightChanged: {
                                    if let sid = ai.activeSessionId,
                                       local.pendingBottomAnchorSessionId == sid {
                                        DispatchQueue.main.async {
                                            guard ai.activeSessionId == sid,
                                                  local.pendingBottomAnchorSessionId == sid else { return }
                                            proxy.scrollTo("AI_BOTTOM", anchor: .bottom)
                                        }
                                    }
                                }
                            )
                        )
                    }

                    // Left-edge Question Minimap Rail + Hover Preview Card
                    if questionTurns.count >= 2 {
                        HStack(alignment: .center, spacing: 8) {
                            questionMinimapRail(turns: questionTurns, entries: railEntries, proxy: proxy, pal: pal)
                            if let hoveredIdx = local.hoveredQuestionIndex,
                               hoveredIdx >= 0, hoveredIdx < questionTurns.count {
                                questionPreviewCard(
                                    turn: questionTurns[hoveredIdx],
                                    total: questionTurns.count,
                                    pal: pal
                                )
                                .transition(.opacity)
                            } else if let gid = local.hoveredGroupId,
                                      let group = railEntries.compactMap({ entry -> QuestionGroupItem? in
                                          if case .group(let g) = entry, g.id == gid { return g }
                                          return nil
                                      }).first {
                                questionGroupPreviewCard(
                                    group: group,
                                    proxy: proxy,
                                    pal: pal
                                )
                                .transition(.opacity)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }

                    // Bottom-trailing Auto-Hiding Jump Buttons (non-intrusive)
                    if let s = session, s.messages.count >= 2 {
                        let showTopBtn = !local.isAtTop && (local.showJumpControls || local.isHoveringJumpButtons)
                        let needsResumeFollow = ai.isStreaming && !local.autoScrollEnabled
                        let showBottomBtn = (!local.isAtBottom && (local.showJumpControls || local.isHoveringJumpButtons)) || needsResumeFollow

                        if showTopBtn || showBottomBtn {
                            VStack(alignment: .trailing, spacing: 8) {
                                if showTopBtn {
                                    HStack(spacing: 6) {
                                        if local.hoveredJumpButton == "top" {
                                            Text("回到顶部")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundColor(Color(hex: pal.textStrong))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Color(hex: pal.bgCard).opacity(0.96))
                                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                                                .cornerRadius(6)
                                                .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
                                                .allowsHitTesting(false)
                                                .transition(.opacity)
                                        }
                                        Button {
                                            local.autoScrollEnabled = false
                                            local.pendingBottomAnchorSessionId = nil
                                            local.pendingAnchorExpireWorkItem?.cancel()
                                            withAnimation(.easeOut(duration: 0.2)) {
                                                proxy.scrollTo("AI_TOP", anchor: .top)
                                            }
                                        } label: {
                                            Image(systemName: "arrow.up.to.line")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundColor(Color(hex: local.hoveredJumpButton == "top" ? pal.accentText : pal.textSec))
                                                .frame(width: 28, height: 28)
                                                .background(Color(hex: pal.bgCard).opacity(0.94))
                                                .overlay(Circle().stroke(Color(hex: local.hoveredJumpButton == "top" ? pal.accent : pal.border), lineWidth: 1))
                                                .clipShape(Circle())
                                                .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
                                        }
                                        .buttonStyle(.plain)
                                        .onHover { hovering in
                                            local.hoveredJumpButton = hovering ? "top" : (local.hoveredJumpButton == "top" ? nil : local.hoveredJumpButton)
                                        }
                                        .help("回到顶部")
                                    }
                                }

                                if showBottomBtn {
                                    HStack(spacing: 6) {
                                        if local.hoveredJumpButton == "bottom" && !needsResumeFollow {
                                            Text("回到底部")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundColor(Color(hex: pal.textStrong))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Color(hex: pal.bgCard).opacity(0.96))
                                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                                                .cornerRadius(6)
                                                .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
                                                .allowsHitTesting(false)
                                                .transition(.opacity)
                                        }
                                        Button {
                                            local.autoScrollEnabled = true
                                            withAnimation(.easeOut(duration: 0.2)) {
                                                proxy.scrollTo("AI_BOTTOM", anchor: .bottom)
                                            }
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "arrow.down.to.line")
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                if needsResumeFollow {
                                                    Text("恢复跟随")
                                                        .font(.system(size: 11, weight: .medium))
                                                }
                                            }
                                            .foregroundColor(Color(hex: (needsResumeFollow || local.hoveredJumpButton == "bottom") ? pal.accentText : pal.textSec))
                                            .padding(.horizontal, needsResumeFollow ? 10 : 0)
                                            .frame(minWidth: 28, minHeight: 28)
                                            .background(Color(hex: pal.bgCard).opacity(0.94))
                                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: local.hoveredJumpButton == "bottom" ? pal.accent : pal.border), lineWidth: 1))
                                            .cornerRadius(14)
                                            .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
                                        }
                                        .buttonStyle(.plain)
                                        .onHover { hovering in
                                            local.hoveredJumpButton = hovering ? "bottom" : (local.hoveredJumpButton == "bottom" ? nil : local.hoveredJumpButton)
                                        }
                                        .help(needsResumeFollow ? "回到底部并恢复跟随生成" : "回到底部")
                                    }
                                }
                            }
                            .onHover { hovering in
                                local.isHoveringJumpButtons = hovering
                                if !hovering {
                                    local.hoveredJumpButton = nil
                                    triggerJumpControlsAutoHide()
                                }
                            }
                            .padding(.trailing, 24)
                            .padding(.bottom, 16)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .transition(.opacity)
                        }
                    }
                }
                .onAppear {
                    local.lastRenderedSessionId = ai.activeSessionId
                    local.lastMessageCount = session?.messages.count ?? 0
                    restoreOrScrollToBottom(sessionId: ai.activeSessionId, proxy: proxy)
                }
                .onChange(of: ai.activeSessionId) { newId in
                    local.lastRenderedSessionId = newId
                    local.lastMessageCount = ai.activeSession?.messages.count ?? 0
                    local.activeQuestionIndex = nil
                    local.hoveredQuestionIndex = nil
                    local.hoveredGroupId = nil
                    local.showJumpControls = false
                    restoreOrScrollToBottom(sessionId: newId, proxy: proxy)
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

    private func restoreOrScrollToBottom(sessionId: UUID?, proxy: ScrollViewProxy) {
        guard let sid = sessionId else { return }
        local.isRestoringScroll = true
        local.pendingAnchorExpireWorkItem?.cancel()
        let saved = local.scrollOffsetBySession[sid]
        let shouldAnchorBottom = (saved == nil || saved?.atBottom == true)
        local.pendingBottomAnchorSessionId = shouldAnchorBottom ? sid : nil

        if shouldAnchorBottom {
            local.autoScrollEnabled = false
            proxy.scrollTo("AI_BOTTOM", anchor: .bottom)
            let expireWork = DispatchWorkItem { [weak local] in
                if local?.pendingBottomAnchorSessionId == sid {
                    local?.pendingBottomAnchorSessionId = nil
                }
            }
            local.pendingAnchorExpireWorkItem = expireWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0, execute: expireWork)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            if let saved = local.scrollOffsetBySession[sid], !saved.atBottom,
               local.pendingBottomAnchorSessionId != sid,
               let sv = local.activeScrollView,
               let docView = sv.documentView {
                local.autoScrollEnabled = false
                let maxY = max(0, docView.bounds.height - sv.contentView.bounds.height)
                let targetY = min(maxY, max(0, saved.y))
                sv.contentView.scroll(to: NSPoint(x: 0, y: targetY))
                sv.reflectScrolledClipView(sv.contentView)
            } else if local.pendingBottomAnchorSessionId == sid {
                local.autoScrollEnabled = false
                proxy.scrollTo("AI_BOTTOM", anchor: .bottom)
            }
            DispatchQueue.main.async {
                local.isRestoringScroll = false
            }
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
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: pal.accentTint))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $local.showWorkspacePicker, arrowEdge: .top) {
                    workspaceFilePickerPopover(pal: pal)
                }
                .help("从任意工作区或本地快速追加文件到对话")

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
                        Button {
                            local.modelPickerProvider = provider
                        } label: {
                            Text(provider.displayName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color(hex: selected ? pal.accentText : pal.textSec))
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
                                Text("\(choice.usageCount)次")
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
                            ai.selectChatModel(provider: choice.provider, modelId: choice.modelId)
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
    private func wsPickerFileRow(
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
    private func wsPickerTabPill(id: String, title: String, pal: ThemePalette) -> some View {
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

    private struct QuestionTurnItem: Identifiable {
        let id: UUID
        let index: Int
        let question: String
        let answerSnippet: String
        let timestamp: TimeInterval
    }

    private struct QuestionGroupItem: Identifiable {
        let id: String
        let title: String
        let timeRange: String
        let turns: [QuestionTurnItem]
    }

    private enum QuestionRailEntry: Identifiable {
        case group(QuestionGroupItem)
        case dot(QuestionTurnItem)

        var id: String {
            switch self {
            case .group(let g): return "grp-\(g.id)"
            case .dot(let t): return "dot-\(t.id.uuidString)"
            }
        }
    }

    private static func plainTextSummary(from raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        // Replace fenced code blocks with a concise marker
        text = text.replacingOccurrences(
            of: "```[\\s\\S]*?```",
            with: " [代码] ",
            options: .regularExpression
        )
        // Images ![alt](url) -> alt or [图片]
        text = text.replacingOccurrences(
            of: "!\\[([^\\]]*)\\]\\([^)]+\\)",
            with: "$1",
            options: .regularExpression
        )
        // Markdown links [label](url) -> label
        text = text.replacingOccurrences(
            of: "\\[([^\\]]+)\\]\\([^)]+\\)",
            with: "$1",
            options: .regularExpression
        )

        let lines = text.components(separatedBy: .newlines).map { line -> String in
            var s = line.trimmingCharacters(in: .whitespaces)
            // Strip heading markers (### ), blockquote (> ), task/list prefixes
            s = s.replacingOccurrences(
                of: "^(#{1,6}\\s+|>{1,3}\\s*|[-*+]\\s+\\[[ xX]\\]\\s+|[-*+]\\s+|\\d+\\.\\s+)",
                with: "",
                options: .regularExpression
            )
            return s
        }

        text = lines.filter { !$0.isEmpty }.joined(separator: " ")
        // Strip inline emphasis, strikethrough, and inline code backticks
        text = text.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "~~", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "\\*([^*]+)\\*", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text
    }

    private func triggerJumpControlsAutoHide() {
        local.jumpHideWorkItem?.cancel()
        if !local.showJumpControls {
            local.showJumpControls = true
        }
        let work = DispatchWorkItem { [weak local] in
            guard let local = local, !local.isHoveringJumpButtons else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                local.showJumpControls = false
            }
        }
        local.jumpHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    private func scheduleGroupHoverClear(groupId: String) {
        local.groupHoverHideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak local] in
            guard let local = local else { return }
            if local.hoveredGroupId == groupId {
                local.hoveredGroupId = nil
            }
        }
        local.groupHoverHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    private func buildQuestionTurns(from session: AIChatSession?) -> [QuestionTurnItem] {
        guard let messages = session?.messages, !messages.isEmpty else { return [] }
        var result: [QuestionTurnItem] = []
        for (idx, msg) in messages.enumerated() where msg.role == .user {
            let qText = Self.plainTextSummary(from: msg.content)
            var snippet = ""
            if idx + 1 < messages.count, messages[idx + 1].role == .assistant {
                snippet = Self.plainTextSummary(from: messages[idx + 1].content)
            }
            result.append(QuestionTurnItem(
                id: msg.id,
                index: result.count,
                question: qText.isEmpty ? "（附件提问）" : qText,
                answerSnippet: snippet,
                timestamp: msg.timestamp
            ))
        }
        return result
    }

    private static let groupDayFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "M月d日 EEEE"
        return fmt
    }()

    private func buildQuestionRailEntries(from turns: [QuestionTurnItem]) -> [QuestionRailEntry] {
        guard turns.count > 10 else {
            return turns.map { .dot($0) }
        }
        let recentKeepCount = 8
        let splitIndex = max(0, turns.count - recentKeepCount)
        let olderTurns = Array(turns[..<splitIndex])
        let recentTurns = Array(turns[splitIndex...])

        let cal = Calendar.current
        var entries: [QuestionRailEntry] = []

        // Group older turns by calendar day so multi-day sessions collapse cleanly
        var currentDayStart: Date? = nil
        var bucket: [QuestionTurnItem] = []

        func flushBucket() {
            guard !bucket.isEmpty else { return }
            if bucket.count == 1 {
                entries.append(.dot(bucket[0]))
            } else {
                let firstTs = bucket.first!.timestamp
                let lastTs = bucket.last!.timestamp
                let firstDate = Date(timeIntervalSince1970: firstTs)
                let lastDate = Date(timeIntervalSince1970: lastTs)
                let dayTitle = Self.groupDayFormatter.string(from: firstDate)
                let t1 = Self.todayTimeFormatter.string(from: firstDate)
                let t2 = Self.todayTimeFormatter.string(from: lastDate)
                let rangeText = t1 == t2 ? t1 : "\(t1) – \(t2)"
                entries.append(.group(QuestionGroupItem(
                    id: "\(bucket.first!.index)-\(bucket.last!.index)",
                    title: dayTitle,
                    timeRange: rangeText,
                    turns: bucket
                )))
            }
            bucket.removeAll(keepingCapacity: true)
        }

        for turn in olderTurns {
            let dayStart = cal.startOfDay(for: Date(timeIntervalSince1970: turn.timestamp))
            if currentDayStart == nil || currentDayStart == dayStart {
                currentDayStart = dayStart
                bucket.append(turn)
            } else {
                flushBucket()
                currentDayStart = dayStart
                bucket.append(turn)
            }
        }
        flushBucket()

        for turn in recentTurns {
            entries.append(.dot(turn))
        }
        return entries
    }

    private func jumpToQuestion(_ turn: QuestionTurnItem, proxy: ScrollViewProxy) {
        local.autoScrollEnabled = false
        local.pendingBottomAnchorSessionId = nil
        local.pendingAnchorExpireWorkItem?.cancel()
        local.activeQuestionIndex = turn.index
        local.lastProgrammaticJumpAt = Date().timeIntervalSince1970
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo(turn.id, anchor: .top)
        }
    }

    private func syncActiveQuestionOnScroll(scrollY: CGFloat, atBottom: Bool, turns: [QuestionTurnItem]) {
        guard !turns.isEmpty else { return }
        // Avoid fighting with a recent explicit dot/stepper click animation
        if Date().timeIntervalSince1970 - local.lastProgrammaticJumpAt < 0.35 {
            return
        }
        let nextIndex: Int
        if atBottom {
            nextIndex = turns.count - 1
        } else {
            let refY = scrollY + 100
            var matched = 0
            for turn in turns {
                if let minY = local.questionMinYById[turn.id], (minY + 16) <= refY {
                    matched = turn.index
                }
            }
            nextIndex = matched
        }
        if local.activeQuestionIndex != nextIndex {
            local.activeQuestionIndex = nextIndex
        }
    }

    @ViewBuilder
    private func questionMinimapRail(
        turns: [QuestionTurnItem],
        entries: [QuestionRailEntry],
        proxy: ScrollViewProxy,
        pal: ThemePalette
    ) -> some View {
        let estimatedHeight = entries.reduce(CGFloat(0)) { sum, entry in
            switch entry {
            case .group: return sum + 26
            case .dot: return sum + 12
            }
        }
        let railListHeight = min(280, max(24, estimatedHeight))
        VStack(spacing: 4) {
            Button {
                let current = local.activeQuestionIndex ?? (turns.count - 1)
                let targetIdx = max(0, current - 1)
                jumpToQuestion(turns[targetIdx], proxy: proxy)
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(Color(hex: pal.textMuted))
                    .frame(width: 18, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("上一个提问")

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(entries) { entry in
                        switch entry {
                        case .group(let group):
                            let isGroupActive = group.turns.contains { $0.index == local.activeQuestionIndex }
                            let isGroupHovered = local.hoveredGroupId == group.id
                            Button {
                                if let first = group.turns.first {
                                    jumpToQuestion(first, proxy: proxy)
                                }
                            } label: {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(
                                        isGroupActive
                                            ? Color(hex: pal.textStrong)
                                            : (isGroupHovered ? Color(hex: pal.accent) : Color(hex: pal.textMuted).opacity(0.42))
                                    )
                                    .frame(width: isGroupHovered ? 7 : 6, height: 20)
                                    .frame(width: 18, height: 24)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                if hovering {
                                    local.groupHoverHideWorkItem?.cancel()
                                    local.hoveredQuestionIndex = nil
                                    local.hoveredGroupId = group.id
                                } else {
                                    scheduleGroupHoverClear(groupId: group.id)
                                }
                            }

                        case .dot(let turn):
                            let isActive = local.activeQuestionIndex == turn.index
                            let isHovered = local.hoveredQuestionIndex == turn.index
                            Button {
                                jumpToQuestion(turn, proxy: proxy)
                            } label: {
                                Circle()
                                    .fill(
                                        isActive
                                            ? Color(hex: pal.textStrong)
                                            : (isHovered ? Color(hex: pal.accent) : Color(hex: pal.textMuted).opacity(0.45))
                                    )
                                    .frame(width: isActive ? 7 : (isHovered ? 6.5 : 5), height: isActive ? 7 : (isHovered ? 6.5 : 5))
                                    .frame(width: 18, height: 10)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                if hovering {
                                    local.groupHoverHideWorkItem?.cancel()
                                    local.hoveredGroupId = nil
                                    local.hoveredQuestionIndex = turn.index
                                } else if local.hoveredQuestionIndex == turn.index {
                                    local.hoveredQuestionIndex = nil
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(width: 18, height: railListHeight)

            Button {
                let current = local.activeQuestionIndex ?? -1
                let targetIdx = min(turns.count - 1, current + 1)
                jumpToQuestion(turns[targetIdx], proxy: proxy)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(Color(hex: pal.textMuted))
                    .frame(width: 18, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("下一个提问")
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 1)
        .background(Color(hex: pal.bgCard).opacity(0.82))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
        .cornerRadius(10)
        .shadow(color: Color.black.opacity(0.05), radius: 3, y: 1)
    }

    @ViewBuilder
    private func questionGroupPreviewCard(
        group: QuestionGroupItem,
        proxy: ScrollViewProxy,
        pal: ThemePalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(group.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(hex: pal.textStrong))

            Text("\(group.timeRange) · \(group.turns.count) 轮")
                .font(.system(size: 11))
                .foregroundColor(Color(hex: pal.textMuted))

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(group.turns) { turn in
                        Button {
                            jumpToQuestion(turn, proxy: proxy)
                            local.hoveredGroupId = nil
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(Self.todayTimeFormatter.string(from: Date(timeIntervalSince1970: turn.timestamp)))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(Color(hex: pal.textMuted))
                                    .frame(width: 36, alignment: .leading)
                                Text(turn.question)
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(hex: local.activeQuestionIndex == turn.index ? pal.accentText : pal.text))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.vertical, 3)
                            .padding(.horizontal, 5)
                            .background(Color(hex: local.activeQuestionIndex == turn.index ? pal.accentTint : pal.bgCard).opacity(local.activeQuestionIndex == turn.index ? 0.7 : 0))
                            .cornerRadius(5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 220)
        }
        .padding(12)
        .frame(width: 310, alignment: .leading)
        .background(Color(hex: pal.bgCard))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.border), lineWidth: 1))
        .cornerRadius(10)
        .shadow(color: Color.black.opacity(0.12), radius: 10, y: 4)
        .onHover { hovering in
            if hovering {
                local.groupHoverHideWorkItem?.cancel()
            } else {
                scheduleGroupHoverClear(groupId: group.id)
            }
        }
    }

    @ViewBuilder
    private func questionPreviewCard(turn: QuestionTurnItem, total: Int, pal: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(turn.question)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(Color(hex: pal.textStrong))
                .lineLimit(2)

            if !turn.answerSnippet.isEmpty {
                Text(turn.answerSnippet)
                    .font(.system(size: 11.5))
                    .foregroundColor(Color(hex: pal.textSec))
                    .lineLimit(2)
            }

            HStack {
                Text("第 \(turn.index + 1) / \(total) 轮")
                Spacer()
                Text(Self.formatQuestionTimestamp(turn.timestamp))
            }
            .font(.system(size: 10.5))
            .foregroundColor(Color(hex: pal.textMuted))
        }
        .padding(10)
        .frame(width: 260, alignment: .leading)
        .background(Color(hex: pal.bgCard))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.border), lineWidth: 1))
        .cornerRadius(10)
        .shadow(color: Color.black.opacity(0.12), radius: 10, y: 4)
        .allowsHitTesting(false)
    }

    private static let questionTimestampFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy年M月d日 HH:mm"
        return fmt
    }()

    private static func formatQuestionTimestamp(_ ts: TimeInterval) -> String {
        questionTimestampFormatter.string(from: Date(timeIntervalSince1970: ts))
    }

    private static let todayTimeFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt
    }()

    private static let monthDayFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MM-dd"
        return fmt
    }()

    private static func formatRelativeTime(_ ts: TimeInterval) -> String {
        let diff = Date().timeIntervalSince1970 - ts
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(Int(diff / 60))分前" }
        let cal = Calendar.current
        let date = Date(timeIntervalSince1970: ts)
        if cal.isDateInToday(date) {
            return todayTimeFormatter.string(from: date)
        }
        if cal.isDateInYesterday(date) {
            return "昨天"
        }
        return monthDayFormatter.string(from: date)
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
                                        .truncationMode(.middle)
                                        .frame(maxWidth: isImg ? 130 : 175, alignment: .leading)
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

private struct QuestionOffsetsPreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGFloat] = [:]
    static func reduce(value: inout [UUID: CGFloat], nextValue: () -> [UUID: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct ScrollPositionBridge: NSViewRepresentable {
    let onAttachScrollView: (NSScrollView) -> Void
    let onScrollChanged: (CGFloat, Bool) -> Void
    let onScrollUp: () -> Void
    let onDocumentHeightChanged: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = ScrollDetectNSView()
        view.onAttachScrollView = onAttachScrollView
        view.onScrollChanged = onScrollChanged
        view.onScrollUp = onScrollUp
        view.onDocumentHeightChanged = onDocumentHeightChanged
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let v = nsView as? ScrollDetectNSView else { return }
        v.onAttachScrollView = onAttachScrollView
        v.onScrollChanged = onScrollChanged
        v.onScrollUp = onScrollUp
        v.onDocumentHeightChanged = onDocumentHeightChanged
    }

    private final class ScrollDetectNSView: NSView {
        var onAttachScrollView: ((NSScrollView) -> Void)?
        var onScrollChanged: ((CGFloat, Bool) -> Void)?
        var onScrollUp: (() -> Void)?
        var onDocumentHeightChanged: (() -> Void)?
        private var wheelMonitor: Any?
        private var boundsObserver: NSObjectProtocol?
        private var docFrameObserver: NSObjectProtocol?
        private var lastDocHeight: CGFloat = 0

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
                    DispatchQueue.main.async {
                        self.onScrollChanged?(y, atBottom)
                    }
                }
            }
            if docFrameObserver == nil, let docView = sv.documentView {
                docView.postsFrameChangedNotifications = true
                lastDocHeight = docView.bounds.height
                docFrameObserver = NotificationCenter.default.addObserver(
                    forName: NSView.frameDidChangeNotification,
                    object: docView,
                    queue: .main
                ) { [weak self, weak docView] _ in
                    guard let self = self, let docView = docView else { return }
                    let h = docView.bounds.height
                    if abs(h - self.lastDocHeight) > 1 {
                        self.lastDocHeight = h
                        DispatchQueue.main.async {
                            self.onDocumentHeightChanged?()
                        }
                    }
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
            if let obs = docFrameObserver {
                NotificationCenter.default.removeObserver(obs)
                docFrameObserver = nil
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
                guard !textView.hasMarkedText() else { return false }
                if !textView.string.isEmpty {
                    textView.string = ""
                    parent.text = ""
                    return true
                }
                didFinish = true
                parent.onCancel()
                return true
            }
            return false
        }
    }
}
