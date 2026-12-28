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
    @Published var sessionSearchText: String = ""
    @Published var archiveExpanded: Bool = false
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
    @StateObject var local = AIAssistantLocalState()

    @FocusState var composerFocused: Bool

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
                .help(session?.provider == .grok ? "开启后 Grok 使用 web_search，关闭则不联网" : "开启后 Gemini 使用 Google 搜索，关闭则不联网")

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
                .id(ai.activeSessionId)
                .onAppear {
                    local.lastRenderedSessionId = ai.activeSessionId
                    local.lastMessageCount = session?.messages.count ?? 0
                    restoreOrScrollToBottom(sessionId: ai.activeSessionId, proxy: proxy)
                }
                .onChange(of: ai.activeSessionId) { newId in
                    local.lastRenderedSessionId = newId
                    local.lastMessageCount = ai.activeSession?.messages.count ?? 0
                    if local.activeQuestionIndex != nil { local.activeQuestionIndex = nil }
                    if local.hoveredQuestionIndex != nil { local.hoveredQuestionIndex = nil }
                    if local.hoveredGroupId != nil { local.hoveredGroupId = nil }
                    if local.showJumpControls { local.showJumpControls = false }
                    if ai.activeSession?.messages.isEmpty ?? true {
                        local.pendingBottomAnchorSessionId = nil
                        pinChatScroll(to: 0)
                    }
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
            sv.contentView.scroll(to: NSPoint(x: 0, y: target))
            sv.reflectScrolledClipView(sv.contentView)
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
            if local.autoScrollEnabled { local.autoScrollEnabled = false }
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
                if local.autoScrollEnabled { local.autoScrollEnabled = false }
                let maxY = max(0, docView.bounds.height - sv.contentView.bounds.height)
                let targetY = min(maxY, max(0, saved.y))
                sv.contentView.scroll(to: NSPoint(x: 0, y: targetY))
                sv.reflectScrolledClipView(sv.contentView)
            } else if local.pendingBottomAnchorSessionId == sid {
                if local.autoScrollEnabled { local.autoScrollEnabled = false }
                proxy.scrollTo("AI_BOTTOM", anchor: .bottom)
            }
            DispatchQueue.main.async {
                local.isRestoringScroll = false
            }
        }
    }
}
