import AppKit
import SwiftUI
import WorkspaceManagerCore

final class AIGlobalSearchLocalState: ObservableObject {
    @Published var query: String = ""
    @Published var selectedIndex: Int = 0
    var shouldScrollToSelection: Bool = false
    var keyMonitor: Any? = nil
}

struct AIGlobalSearchOverlay: View {
    @ObservedObject var state: AppState
    @ObservedObject var ai: AIController
    @StateObject private var local = AIGlobalSearchLocalState()
    @FocusState private var searchFocused: Bool

    var body: some View {
        let pal = state.palette
        let hits = AISessionSearchHelper.searchSessions(ai.sessions, query: local.query, limit: 40)

        ZStack(alignment: .top) {
            Color.black.opacity(pal.isDark ? 0.48 : 0.22)
                .ignoresSafeArea()
                .onTapGesture {
                    close()
                }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Color(hex: pal.accent))

                    TextField("搜索所有 AI 会话标题、正文或附件...", text: $local.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: state.fontSize + 0.5))
                        .foregroundColor(Color(hex: pal.textStrong))
                        .focused($searchFocused)
                        .onSubmit {
                            openHit(at: local.selectedIndex, hits: hits)
                        }

                    if !local.query.isEmpty {
                        Button {
                            local.query = ""
                            local.selectedIndex = 0
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundColor(Color(hex: pal.textMuted))
                        }
                        .buttonStyle(.plain)
                        .help("清空搜索")
                    }

                    Text("Esc")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundColor(Color(hex: pal.textMuted))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(hex: pal.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                        .cornerRadius(4)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color(hex: pal.bgCard))

                Divider().background(Color(hex: pal.divider))

                if hits.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 22))
                            .foregroundColor(Color(hex: pal.textMuted))
                        Text("未找到与「\(local.query)」相关的会话")
                            .font(.system(size: state.fontSize - 0.5))
                            .foregroundColor(Color(hex: pal.textSec))
                    }
                    .frame(maxWidth: .infinity, minHeight: 140)
                    .background(Color(hex: pal.bgCard))
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVStack(alignment: .leading, spacing: 2) {
                                ForEach(Array(hits.enumerated()), id: \.element.id) { idx, hit in
                                    hitRow(hit: hit, isSelected: idx == local.selectedIndex, pal: pal)
                                        .id(hit.id)
                                        .onHover { hovering in
                                            if hovering && local.selectedIndex != idx {
                                                local.shouldScrollToSelection = false
                                                local.selectedIndex = idx
                                            }
                                        }
                                        .onTapGesture {
                                            openHit(hit)
                                        }
                                }
                            }
                            .padding(6)
                        }
                        .frame(maxHeight: 380)
                        .background(Color(hex: pal.bgCard))
                        .onChange(of: local.selectedIndex) { newIdx in
                            guard local.shouldScrollToSelection else { return }
                            local.shouldScrollToSelection = false
                            guard newIdx >= 0, newIdx < hits.count else { return }
                            proxy.scrollTo(hits[newIdx].id)
                        }
                    }
                }
            }
            .frame(width: 640)
            .background(Color(hex: pal.bgCard))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color(hex: pal.border), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(pal.isDark ? 0.5 : 0.16), radius: 24, x: 0, y: 10)
            .padding(.top, 64)
        }
        .onAppear {
            local.selectedIndex = 0
            DispatchQueue.main.async {
                searchFocused = true
            }
            installArrowMonitor()
        }
        .onDisappear {
            removeArrowMonitor()
        }
        .onChange(of: local.query) { _ in
            local.selectedIndex = 0
        }
    }

    @ViewBuilder
    private func hitRow(hit: AISessionSearchHit, isSelected: Bool, pal: ThemePalette) -> some View {
        let titleAttr = highlightedText(
            hit.session.title.isEmpty ? "新对话" : hit.session.title,
            size: state.fontSize,
            weight: .medium,
            colorHex: isSelected ? pal.textStrong : pal.text,
            isDark: pal.isDark
        )
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "bubble.left")
                .font(.system(size: 12))
                .foregroundColor(Color(hex: isSelected ? pal.accent : pal.textMuted))
                .padding(.top, 3)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(titleAttr)
                        .lineLimit(1)
                    if hit.session.isArchived {
                        Text("已归档")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(Color(hex: pal.textSec))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(hex: pal.bgElevated))
                            .cornerRadius(4)
                    }
                    if hit.matchCount > 0 {
                        Text("\(hit.matchCount) 处")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundColor(Color(hex: pal.accentText))
                    }
                }

                if let snippet = hit.snippet, !snippet.isEmpty {
                    let snippetAttr = highlightedText(
                        snippet,
                        size: max(11.5, state.fontSize - 2),
                        weight: .regular,
                        colorHex: pal.textSec,
                        isDark: pal.isDark
                    )
                    Text(snippetAttr)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 8)

            Text(AIAssistantView.formatRelativeTime(hit.session.updatedAt))
                .font(.system(size: max(10.5, state.fontSize - 3)).monospacedDigit())
                .foregroundColor(Color(hex: pal.textMuted))
                .padding(.top, 2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color(hex: pal.accentTint) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isSelected ? Color(hex: pal.accent).opacity(pal.isDark ? 0.45 : 0.30) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
    }

    private func highlightedText(
        _ raw: String,
        size: CGFloat,
        weight: Font.Weight,
        colorHex: String,
        isDark: Bool
    ) -> AttributedString {
        var base = AttributedString(raw)
        base.font = .system(size: size, weight: weight)
        base.foregroundColor = Color(hex: colorHex)
        return MarkdownTextView.applySearchHighlight(base, query: local.query, isDark: isDark)
    }

    private func openHit(at index: Int, hits: [AISessionSearchHit]) {
        guard index >= 0, index < hits.count else { return }
        openHit(hits[index])
    }

    private func openHit(_ hit: AISessionSearchHit) {
        let trimmed = local.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if state.activeTab != .ai {
            state.switchTab(.ai)
        }
        ai.selectSession(hit.session.id)
        let firstMatchMsgId = trimmed.isEmpty
            ? hit.matchedMessageId
            : (AISessionSearchHelper.findMessageMatches(in: hit.session.messages, query: trimmed).first?.messageId ?? hit.matchedMessageId)
        if let msgId = firstMatchMsgId {
            state.aiJumpToMessageId = msgId
        }
        if !trimmed.isEmpty && firstMatchMsgId != nil {
            state.aiFindQuery = trimmed
            state.aiFindBarVisible = true
        }
        close()
    }

    private func close() {
        state.showAIGlobalSearch = false
    }

    private func installArrowMonitor() {
        guard local.keyMonitor == nil else { return }
        local.keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard state.showAIGlobalSearch else { return event }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if mods.isEmpty && (event.keyCode == 126 || event.keyCode == 125) {
                let hits = AISessionSearchHelper.searchSessions(ai.sessions, query: local.query, limit: 40)
                guard !hits.isEmpty else { return nil }
                local.shouldScrollToSelection = true
                if event.keyCode == 126 {
                    local.selectedIndex = max(0, local.selectedIndex - 1)
                } else {
                    local.selectedIndex = min(hits.count - 1, local.selectedIndex + 1)
                }
                return nil
            }
            return event
        }
    }

    private func removeArrowMonitor() {
        if let m = local.keyMonitor {
            NSEvent.removeMonitor(m)
            local.keyMonitor = nil
        }
    }
}
