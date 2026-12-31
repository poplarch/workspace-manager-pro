import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

final class AIAssistantLocalState: ObservableObject {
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
    @Published var archiveExpanded: Bool = false
    @Published var showDeletedSessionsSheet: Bool = false
    @Published var activeQuestionIndex: Int? = nil
    @Published var hoveredQuestionIndex: Int? = nil
    @Published var hoveredGroupId: String? = nil
    @Published var isAtTop: Bool = true
    @Published var isAtBottom: Bool = true
    @Published var showJumpControls: Bool = false
    @Published var isHoveringJumpButtons: Bool = false
    @Published var hoveredJumpButton: String? = nil
    @Published var activeFindMatchIndex: Int = 0
    var pendingScrollToActiveFindMatch: Bool = false
    var lastActiveFindMatchAnchor: ActiveFindMatchAnchor? = nil
    var jumpHideWorkItem: DispatchWorkItem? = nil
    var groupHoverHideWorkItem: DispatchWorkItem? = nil
    var questionMinYById: [UUID: CGFloat] = [:]
    var lastProgrammaticJumpAt: TimeInterval = 0
    /// Process-lifetime in-memory scroll positions per session.
    /// Survives switching sessions and tabs during one app run; resets on restart so existing sessions open at bottom.
    static var sessionScrollMemory: [UUID: SessionScrollPosition] = [:]

    var pendingBottomAnchorSessionId: UUID? = nil
    var pendingRestoreSessionId: UUID? = nil
    var pendingRestoreAction: SessionScrollRestoreAction? = nil
    var pendingRestoreStartedAt: TimeInterval = 0
    var pendingAnchorExpireWorkItem: DispatchWorkItem? = nil
    var lastRenderedSessionId: UUID? = nil
    var lastMessageCount: Int = 0
    var isRestoringScroll: Bool = false
    weak var activeScrollView: NSScrollView? = nil
    var activeScrollViewSessionId: UUID? = nil

    func cancelPendingRestore() {
        pendingBottomAnchorSessionId = nil
        pendingRestoreSessionId = nil
        pendingRestoreAction = nil
        pendingAnchorExpireWorkItem?.cancel()
        pendingAnchorExpireWorkItem = nil
        isRestoringScroll = false
    }
}

struct AIAssistantView: View {
    @ObservedObject var state: AppState
    @ObservedObject var ai: AIController
    @StateObject var local = AIAssistantLocalState()

    @FocusState var composerFocused: Bool
    @FocusState var findFieldFocused: Bool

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
    private func aiDetailCard(pal: ThemePalette) -> some View {
        let session = ai.activeSession
        let currentModelId = (session?.provider ?? ai.config.provider) == .grok
            ? (session?.modelId ?? ai.config.grokModelId)
            : ai.activeGeminiModelId(for: session)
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
                    .frame(height: 26)
                    .background(Color(hex: pal.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $local.showModelPopover, arrowEdge: .bottom) {
                    modelPickerPopover(currentModelId: currentModelId, pal: pal)
                }

                let activeProvider = session?.provider ?? ai.config.provider
                let thinkingChoices = ai.supportedThinkingLevels(for: activeProvider, modelId: currentModelId)
                if !thinkingChoices.isEmpty {
                    let effectiveThinking = currentThinking.clamped(to: thinkingChoices)
                    // Thinking Level Segmented Control (auto-adapted to model capabilities)
                    HStack(spacing: 2) {
                        Text("思考")
                            .font(.system(size: max(11, state.fontSize - 2)))
                            .foregroundColor(Color(hex: pal.textSec))
                            .padding(.horizontal, 6)
                        ForEach(thinkingChoices) { lvl in
                            let active = effectiveThinking == lvl
                            Button(lvl.displayName) {
                                ai.setThinkingLevel(lvl)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: max(11, state.fontSize - 2), weight: active ? .semibold : .regular))
                            .foregroundColor(Color(hex: active ? pal.accentText : pal.textSec))
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .background(active ? Color(hex: pal.accentTint) : Color.clear)
                            .cornerRadius(4)
                        }
                    }
                    .padding(.horizontal, 3)
                    .frame(height: 26)
                    .background(Color(hex: pal.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                    .cornerRadius(6)
                }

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
                    .frame(height: 26)
                    .background(Color(hex: ai.config.webSearchEnabled ? pal.accentTint : pal.bgElevated))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(hex: ai.config.webSearchEnabled ? pal.accent : pal.borderLight).opacity(ai.config.webSearchEnabled ? 0.5 : 1), lineWidth: 1)
                    )
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help("联网搜索开关")

                Spacer()

                Button {
                    if state.aiFindBarVisible {
                        state.aiFindBarVisible = false
                    } else {
                        state.aiFindBarVisible = true
                        state.aiFindFocusTrigger += 1
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: state.aiFindBarVisible ? pal.accentText : pal.textSec))
                        .frame(width: 26, height: 26)
                        .background(Color(hex: state.aiFindBarVisible ? pal.accentTint : pal.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help("查找正文 (⌘F)")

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
                .help(local.wideReadingMode ? "切换为居中阅读" : "切换为全宽阅读")

                Button {
                    state.quickChatController?.toggle()
                } label: {
                    Label("浮窗", systemImage: "macwindow.on.rectangle")
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(11.5, state.fontSize - 2), height: 26))
                .help("快捷提问浮窗 (\(ai.config.quickChatHotkey))")

                if let s = session, !s.messages.isEmpty {
                    Menu {
                        Button {
                            SessionExportService.exportMarkdown(session: s, state: state)
                        } label: {
                            Label("导出为 Markdown…", systemImage: "doc.plaintext")
                        }
                        Button {
                            SessionExportService.exportPDF(session: s, state: state)
                        } label: {
                            Label("导出为 PDF…", systemImage: "doc.richtext")
                        }
                        Divider()
                        Button(role: .destructive) {
                            ai.clearCurrentSessionMessages()
                        } label: {
                            Label("清空当前对话", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(hex: pal.textSec))
                            .frame(width: 26, height: 26)
                            .background(Color(hex: pal.bgElevated))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                            .cornerRadius(6)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("更多操作")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if !ai.handoffStatus.isEmpty {
                Text(ai.handoffStatus)
                    .font(.system(size: max(11, state.fontSize - 2)))
                    .foregroundColor(Color(hex: pal.textSec))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            } else if !ai.handoffNotice.isEmpty {
                Text(ai.handoffNotice)
                    .font(.system(size: max(11, state.fontSize - 2)))
                    .foregroundColor(Color(hex: pal.textSec))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }

            Rectangle().fill(Color(hex: pal.divider)).frame(height: 1)

            // Message Stream
            ScrollViewReader { proxy in
                let questionTurns = buildQuestionTurns(from: session)
                let railEntries = buildQuestionRailEntries(from: questionTurns)
                let activeFindQuery = state.aiFindBarVisible ? state.aiFindQuery.trimmingCharacters(in: .whitespacesAndNewlines) : ""
                let findMatches = state.aiFindBarVisible ? AISessionSearchHelper.findMessageMatches(in: session?.messages ?? [], query: activeFindQuery) : []
                let clampedFindIndex = findMatches.isEmpty ? 0 : min(max(0, local.activeFindMatchIndex), findMatches.count - 1)
                let activeFindMessageId: UUID? = findMatches.isEmpty ? nil : findMatches[clampedFindIndex].messageId
                let activeFindOccurrenceIndex: Int? = findMatches.isEmpty ? nil : findMatches[clampedFindIndex].occurrenceIndexInMessage

                VStack(spacing: 0) {
                    if state.aiFindBarVisible {
                        aiFindBar(
                            matches: findMatches,
                            activeIndex: clampedFindIndex,
                            proxy: proxy,
                            pal: pal
                        )
                    }

                    ZStack {
                        ScrollView(.vertical, showsIndicators: true) {
                            HStack(spacing: 0) {
                                Spacer(minLength: 0)
                                VStack(alignment: .leading, spacing: 14) {
                                    Color.clear.frame(height: 1).id("AI_TOP")

                                    if let s = session, !s.messages.isEmpty {
                                        let lastId = s.messages.last?.id
                                        ForEach(s.messages) { msg in
                                            messageRow(
                                                msg,
                                                isLastMessage: msg.id == lastId,
                                                pal: pal,
                                                searchQuery: activeFindQuery,
                                                isFindActive: msg.id == activeFindMessageId,
                                                activeOccurrenceIndex: msg.id == activeFindMessageId ? activeFindOccurrenceIndex : nil
                                            )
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
                            .onPreferenceChange(ActiveFindMatchYPreferenceKey.self) { anchor in
                                local.lastActiveFindMatchAnchor = anchor
                                guard local.pendingScrollToActiveFindMatch,
                                      let anchor,
                                      anchor.messageId == activeFindMessageId,
                                      anchor.occurrenceIndex == activeFindOccurrenceIndex else { return }
                                local.pendingScrollToActiveFindMatch = false
                                scrollToExactFindMatchY(anchor.y)
                            }
                            .frame(maxWidth: local.wideReadingMode ? .infinity : ChineseTypography.comfortableReadingWidth, alignment: .leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, questionTurns.count >= 2 ? 32 : 16)
                        .padding(.trailing, 16)
                        .padding(.vertical, 16)
                        .background(
                            ScrollPositionBridge(
                                onAttachScrollView: { sv in
                                    local.activeScrollView = sv
                                    local.activeScrollViewSessionId = ai.activeSessionId
                                    applyPendingRestoreIfNeeded(on: sv, fallbackProxy: proxy)
                                },
                                onScrollChanged: { _, _ in },
                                onScrollUp: {
                                    if ai.isStreaming && local.autoScrollEnabled {
                                        local.autoScrollEnabled = false
                                    }
                                },
                                onDocumentHeightChanged: {
                                    guard let sv = local.activeScrollView,
                                          let sid = ai.activeSessionId,
                                          local.pendingRestoreSessionId == sid || local.pendingBottomAnchorSessionId == sid else {
                                        return
                                    }
                                    applyPendingRestoreIfNeeded(on: sv, fallbackProxy: proxy)
                                    DispatchQueue.main.async {
                                        guard local.pendingRestoreSessionId == sid || local.pendingBottomAnchorSessionId == sid,
                                              let activeSV = local.activeScrollView else { return }
                                        applyPendingRestoreIfNeeded(on: activeSV, fallbackProxy: proxy)
                                    }
                                    // Extend idle grace window within hard cap so chained Mermaid/KaTeX renders stay pinned.
                                    let isBottom = (local.pendingRestoreAction == .scrollToBottom) || (local.pendingBottomAnchorSessionId == sid)
                                    schedulePendingRestoreExpiry(sessionId: sid, isBottomAnchor: isBottom)
                                },
                                onScrollChangedWithView: { sv, y, atBottom in
                                    guard sv === local.activeScrollView else { return }
                                    let atTop = y <= 24
                                    if local.isAtTop != atTop { local.isAtTop = atTop }
                                    if local.isAtBottom != atBottom { local.isAtBottom = atBottom }
                                    guard SessionScrollPolicy.shouldRecordScroll(
                                        isRestoring: local.isRestoringScroll,
                                        hasPendingRestore: local.pendingRestoreSessionId != nil || local.pendingBottomAnchorSessionId != nil,
                                        matchesActiveScrollView: sv === local.activeScrollView
                                    ) else {
                                        return
                                    }
                                    triggerJumpControlsAutoHide()
                                    syncActiveQuestionOnScroll(
                                        scrollY: y,
                                        atBottom: atBottom,
                                        turns: questionTurns
                                    )
                                    if let sid = local.lastRenderedSessionId ?? ai.activeSessionId {
                                        AIAssistantLocalState.sessionScrollMemory[sid] = SessionScrollPosition(y: y, atBottom: atBottom)
                                    }
                                },
                                onUserScroll: {
                                    local.cancelPendingRestore()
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
                                            local.cancelPendingRestore()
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
                                            local.cancelPendingRestore()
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
                                        .help(needsResumeFollow ? "回到底部并继续跟随" : "回到底部")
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
                }
                .id(ai.activeSessionId)
                .onAppear {
                    local.lastRenderedSessionId = ai.activeSessionId
                    local.lastMessageCount = session?.messages.count ?? 0
                    local.lastActiveFindMatchAnchor = nil
                    if let jumpId = state.aiJumpToMessageId {
                        jumpToSearchMessage(jumpId, matches: findMatches, proxy: proxy)
                    } else {
                        restoreOrScrollToBottom(sessionId: ai.activeSessionId, proxy: proxy)
                    }
                    if state.aiFindBarVisible {
                        DispatchQueue.main.async { findFieldFocused = true }
                    }
                }
                .onChange(of: ai.activeSessionId) { newId in
                    local.lastRenderedSessionId = newId
                    local.lastMessageCount = ai.activeSession?.messages.count ?? 0
                    local.lastActiveFindMatchAnchor = nil
                    if local.activeQuestionIndex != nil { local.activeQuestionIndex = nil }
                    if local.hoveredQuestionIndex != nil { local.hoveredQuestionIndex = nil }
                    if local.hoveredGroupId != nil { local.hoveredGroupId = nil }
                    if local.showJumpControls { local.showJumpControls = false }
                    if let jumpId = state.aiJumpToMessageId {
                        jumpToSearchMessage(jumpId, matches: findMatches, proxy: proxy)
                    } else {
                        if ai.activeSession?.messages.isEmpty ?? true {
                            local.cancelPendingRestore()
                            pinChatScroll(to: 0)
                        } else if local.pendingRestoreSessionId != newId {
                            restoreOrScrollToBottom(sessionId: newId, proxy: proxy)
                        }
                    }
                }
                .onChange(of: state.aiJumpToMessageId) { jumpId in
                    if let jumpId {
                        jumpToSearchMessage(jumpId, matches: findMatches, proxy: proxy)
                    }
                }
                .onChange(of: state.aiFindFocusTrigger) { _ in
                    DispatchQueue.main.async { findFieldFocused = true }
                }
                .onChange(of: state.aiFindBarVisible) { visible in
                    if visible {
                        DispatchQueue.main.async { findFieldFocused = true }
                    }
                }
                .onChange(of: state.aiFindQuery) { _ in
                    local.activeFindMatchIndex = 0
                    if state.aiFindBarVisible, state.aiJumpToMessageId == nil {
                        let q = state.aiFindQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        let updatedMatches = AISessionSearchHelper.findMessageMatches(in: ai.activeSession?.messages ?? [], query: q)
                        if let first = updatedMatches.first {
                            local.cancelPendingRestore()
                            local.autoScrollEnabled = false
                            local.pendingScrollToActiveFindMatch = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                                if local.pendingScrollToActiveFindMatch {
                                    if let anchor = local.lastActiveFindMatchAnchor,
                                       anchor.messageId == first.messageId,
                                       anchor.occurrenceIndex == first.occurrenceIndexInMessage {
                                        local.pendingScrollToActiveFindMatch = false
                                        scrollToExactFindMatchY(anchor.y)
                                    } else {
                                        withAnimation(.easeOut(duration: 0.16)) {
                                            proxy.scrollTo(first.messageId, anchor: .center)
                                        }
                                    }
                                }
                            }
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
                        if oldCount == 0 {
                            local.pendingBottomAnchorSessionId = nil
                            pinChatScroll(to: 0)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                pinChatScroll(to: 0)
                            }
                        } else {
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

    private func pinChatScroll(to y: CGFloat) {
        DispatchQueue.main.async {
            guard let sv = local.activeScrollView, let doc = sv.documentView else { return }
            let maxY = max(0, doc.bounds.height - sv.contentView.bounds.height)
            let target = min(max(0, y), maxY)
            NSAnimationContext.beginGrouping()
            NSAnimationContext.current.duration = 0
            sv.contentView.scroll(to: NSPoint(x: 0, y: target))
            sv.reflectScrolledClipView(sv.contentView)
            NSAnimationContext.endGrouping()
        }
    }

    private func applyPendingRestoreIfNeeded(on sv: NSScrollView, fallbackProxy: ScrollViewProxy? = nil) {
        guard let doc = sv.documentView,
              let action = local.pendingRestoreAction ?? (local.pendingBottomAnchorSessionId != nil ? .scrollToBottom : nil) else {
            return
        }
        let docH = doc.bounds.height
        let vpH = sv.contentView.bounds.height
        guard docH > 1, vpH > 1 else {
            if case .scrollToBottom = action, let proxy = fallbackProxy {
                var tx = Transaction(animation: nil)
                tx.disablesAnimations = true
                withTransaction(tx) { proxy.scrollTo("AI_BOTTOM", anchor: .bottom) }
            }
            return
        }
        let targetY: CGFloat
        switch action {
        case .scrollToBottom:
            targetY = max(0, docH - vpH)
        case .scrollToOffset(let savedY):
            targetY = SessionScrollPolicy.clampedOffset(
                targetY: savedY,
                documentHeight: docH,
                viewportHeight: vpH
            )
        }
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        sv.contentView.scroll(to: NSPoint(x: 0, y: targetY))
        sv.reflectScrolledClipView(sv.contentView)
        NSAnimationContext.endGrouping()
    }

    private func restoreOrScrollToBottom(sessionId: UUID?, proxy: ScrollViewProxy) {
        guard let sid = sessionId else { return }
        local.cancelPendingRestore()
        // Only drop stale NSScrollView if it belonged to a different session; if the new session's
        // ScrollPositionBridge already attached synchronously before onAppear, reuse and scroll it now.
        if local.activeScrollViewSessionId != sid {
            local.activeScrollView = nil
            local.activeScrollViewSessionId = nil
        }
        if ai.activeSession?.messages.isEmpty ?? true {
            local.isRestoringScroll = false
            return
        }
        let saved = AIAssistantLocalState.sessionScrollMemory[sid]
        let action = SessionScrollPolicy.restoreAction(for: saved)
        local.isRestoringScroll = true
        local.pendingRestoreSessionId = sid
        local.pendingRestoreAction = action
        local.pendingRestoreStartedAt = Date().timeIntervalSince1970
        local.pendingBottomAnchorSessionId = (action == .scrollToBottom) ? sid : nil
        if local.autoScrollEnabled { local.autoScrollEnabled = false }

        if let sv = local.activeScrollView, local.activeScrollViewSessionId == sid {
            applyPendingRestoreIfNeeded(on: sv, fallbackProxy: proxy)
        } else if action == .scrollToBottom {
            var tx = Transaction(animation: nil)
            tx.disablesAnimations = true
            withTransaction(tx) {
                proxy.scrollTo("AI_BOTTOM", anchor: .bottom)
            }
        }

        schedulePendingRestoreExpiry(sessionId: sid, isBottomAnchor: action == .scrollToBottom)
    }

    private func schedulePendingRestoreExpiry(sessionId sid: UUID, isBottomAnchor: Bool) {
        local.pendingAnchorExpireWorkItem?.cancel()
        let elapsed = Date().timeIntervalSince1970 - local.pendingRestoreStartedAt
        guard let delay = SessionScrollPolicy.nextRestoreExpiryDelay(elapsed: elapsed, isBottomAnchor: isBottomAnchor) else {
            finishPendingRestore(sessionId: sid)
            return
        }
        let expireWork = DispatchWorkItem { [weak local] in
            guard let local, local.pendingRestoreSessionId == sid else { return }
            if let sv = local.activeScrollView, let doc = sv.documentView {
                // Re-apply once right before unlocking so late Mermaid/KaTeX layouts land cleanly.
                let docH = doc.bounds.height
                let vpH = sv.contentView.bounds.height
                if docH > 1, vpH > 1, let act = local.pendingRestoreAction {
                    let y: CGFloat
                    switch act {
                    case .scrollToBottom: y = max(0, docH - vpH)
                    case .scrollToOffset(let savedY):
                        y = SessionScrollPolicy.clampedOffset(targetY: savedY, documentHeight: docH, viewportHeight: vpH)
                    }
                    NSAnimationContext.beginGrouping()
                    NSAnimationContext.current.duration = 0
                    sv.contentView.scroll(to: NSPoint(x: 0, y: y))
                    sv.reflectScrolledClipView(sv.contentView)
                    NSAnimationContext.endGrouping()
                }
            }
            local.pendingRestoreSessionId = nil
            local.pendingRestoreAction = nil
            local.pendingBottomAnchorSessionId = nil
            local.isRestoringScroll = false
        }
        local.pendingAnchorExpireWorkItem = expireWork
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: expireWork)
    }

    private func finishPendingRestore(sessionId sid: UUID) {
        guard local.pendingRestoreSessionId == sid else { return }
        local.pendingRestoreSessionId = nil
        local.pendingRestoreAction = nil
        local.pendingBottomAnchorSessionId = nil
        local.isRestoringScroll = false
    }

    @ViewBuilder
    private func aiFindBar(
        matches: [AISessionMessageMatch],
        activeIndex: Int,
        proxy: ScrollViewProxy,
        pal: ThemePalette
    ) -> some View {
        let trimmed = state.aiFindQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: pal.textMuted))
                TextField("在当前会话中搜索...", text: $state.aiFindQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: max(12, state.fontSize - 1)))
                    .foregroundColor(Color(hex: pal.textStrong))
                    .focused($findFieldFocused)
                    .onSubmit {
                        stepFindMatch(delta: 1, matches: matches, proxy: proxy)
                    }
                if !state.aiFindQuery.isEmpty {
                    Button {
                        state.aiFindQuery = ""
                        local.activeFindMatchIndex = 0
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(Color(hex: pal.textMuted))
                    }
                    .buttonStyle(.plain)
                    .help("清空")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(hex: pal.bgElevated))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(hex: findFieldFocused ? pal.accent : pal.borderLight), lineWidth: findFieldFocused ? 1.5 : 1)
            )
            .cornerRadius(8)

            if !trimmed.isEmpty {
                Text(matches.isEmpty ? "0/0" : "\(activeIndex + 1)/\(matches.count)")
                    .font(.system(size: max(11.5, state.fontSize - 1.5), weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(Color(hex: matches.isEmpty ? pal.danger : pal.textSec))
                    .frame(minWidth: 38, alignment: .trailing)
            }

            HStack(spacing: 2) {
                Button {
                    stepFindMatch(delta: -1, matches: matches, proxy: proxy)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(hex: matches.isEmpty ? pal.textMuted : pal.textSec))
                        .frame(width: 24, height: 24)
                        .background(Color(hex: pal.bgElevated))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .disabled(matches.isEmpty)
                .help("上一个匹配")

                Button {
                    stepFindMatch(delta: 1, matches: matches, proxy: proxy)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(hex: matches.isEmpty ? pal.textMuted : pal.textSec))
                        .frame(width: 24, height: 24)
                        .background(Color(hex: pal.bgElevated))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .disabled(matches.isEmpty)
                .help("下一个匹配 (↩)")
            }

            Button {
                state.aiFindBarVisible = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: pal.textSec))
                    .frame(width: 24, height: 24)
                    .background(Color(hex: pal.bgElevated))
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help("关闭搜索栏 (Esc)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(hex: pal.bgCard))
        .overlay(
            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1),
            alignment: .bottom
        )
    }

    private func stepFindMatch(delta: Int, matches: [AISessionMessageMatch], proxy: ScrollViewProxy) {
        guard !matches.isEmpty else { return }
        let count = matches.count
        let current = min(max(0, local.activeFindMatchIndex), count - 1)
        let next = (current + delta + count) % count
        local.activeFindMatchIndex = next
        local.cancelPendingRestore()
        local.autoScrollEnabled = false
        local.pendingScrollToActiveFindMatch = true
        let target = matches[next]
        if let anchor = local.lastActiveFindMatchAnchor,
           anchor.messageId == target.messageId,
           anchor.occurrenceIndex == target.occurrenceIndexInMessage {
            local.pendingScrollToActiveFindMatch = false
            scrollToExactFindMatchY(anchor.y)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                if local.pendingScrollToActiveFindMatch {
                    if let anchor = local.lastActiveFindMatchAnchor,
                       anchor.messageId == target.messageId,
                       anchor.occurrenceIndex == target.occurrenceIndexInMessage {
                        local.pendingScrollToActiveFindMatch = false
                        scrollToExactFindMatchY(anchor.y)
                    } else {
                        withAnimation(.easeOut(duration: 0.16)) {
                            proxy.scrollTo(target.messageId, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func jumpToSearchMessage(_ jumpId: UUID, matches: [AISessionMessageMatch], proxy: ScrollViewProxy) {
        local.cancelPendingRestore()
        local.autoScrollEnabled = false
        let targetIdx = matches.firstIndex(where: { $0.messageId == jumpId }) ?? 0
        local.activeFindMatchIndex = targetIdx
        local.pendingScrollToActiveFindMatch = true
        let targetOcc = targetIdx < matches.count ? matches[targetIdx].occurrenceIndexInMessage : 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            if let anchor = local.lastActiveFindMatchAnchor,
               anchor.messageId == jumpId,
               anchor.occurrenceIndex == targetOcc {
                local.pendingScrollToActiveFindMatch = false
                scrollToExactFindMatchY(anchor.y)
            } else {
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(jumpId, anchor: .center)
                }
            }
            if state.aiJumpToMessageId == jumpId {
                state.aiJumpToMessageId = nil
            }
        }
    }

    private func scrollToExactFindMatchY(_ matchY: CGFloat, retryCount: Int = 0) {
        DispatchQueue.main.async {
            guard let sv = local.activeScrollView, let doc = sv.documentView else {
                if retryCount < 4 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                        scrollToExactFindMatchY(matchY, retryCount: retryCount + 1)
                    }
                }
                return
            }
            let visibleHeight = sv.contentView.bounds.height
            let maxY = max(0, doc.bounds.height - visibleHeight)
            let desiredY = min(max(0, matchY - visibleHeight * 0.38), maxY)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                sv.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: desiredY))
            }
            sv.reflectScrolledClipView(sv.contentView)
        }
    }
}
