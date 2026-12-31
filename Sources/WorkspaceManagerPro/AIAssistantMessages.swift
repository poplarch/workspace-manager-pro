import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

extension AIAssistantView {
    @ViewBuilder
    func emptyChatPlaceholder(pal: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 34, height: 34)
                    .background(Color(hex: "#8B5CF6"))
                    .cornerRadius(9)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI 助手")
                        .font(.system(size: state.fontSize + 2, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textStrong))
                    Text("拖放文件、粘贴截图，或随时按 \(ai.config.quickChatHotkey) 呼出浮窗")
                        .font(.system(size: max(12, state.fontSize - 1.5)))
                        .foregroundStyle(Color(hex: pal.textSec))
                }
                Spacer()
            }

            if !ai.geminiReady && !ai.grokReady {
                HStack(spacing: 8) {
                    Button {
                        state.settingsInitialPage = SettingsTab.accounts.rawValue
                        state.showSettingsSheet = true
                    } label: {
                        Label("配置 AI（推荐订阅）", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1), height: 28))
                }
            } else {
                HStack(spacing: 8) {
                    aiCapabilityChip(icon: "paperclip", text: "拖入文档/图片", pal: pal)
                    aiCapabilityChip(icon: "magnifyingglass", text: "⌘K 搜索历史对话", pal: pal)
                    aiCapabilityChip(icon: "macwindow.on.rectangle", text: "快捷浮窗", pal: pal)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: pal.bgCard))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: pal.borderLight), lineWidth: 1))
        .cornerRadius(12)
    }

    @ViewBuilder
    private func aiCapabilityChip(icon: String, text: String, pal: ThemePalette) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 11.5))
            .foregroundStyle(Color(hex: pal.textSec))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color(hex: pal.bgElevated))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
            .cornerRadius(6)
    }

    func messageRow(
        _ msg: AIMessage,
        isLastMessage: Bool,
        pal: ThemePalette,
        searchQuery: String = "",
        isFindActive: Bool = false,
        activeOccurrenceIndex: Int? = nil
    ) -> some View {
        AIMessageRow(
            msg: msg,
            isLastMessage: isLastMessage,
            isStreaming: ai.isStreaming,
            acpLiveStatus: isLastMessage && ai.isStreaming ? ai.acpLiveStatus : "",
            isGeneratingFollowUps: ai.isGeneratingFollowUps,
            followUpSuggestions: ai.followUpSuggestions,
            fontSize: state.fontSize,
            pal: pal,
            searchQuery: searchQuery,
            isFindActive: isFindActive,
            activeOccurrenceIndex: activeOccurrenceIndex,
            onDelete: { ai.deleteMessage($0) },
            onRegenerate: { ai.regenerateLastResponse() },
            onApplySuggestion: { question, sendNow in
                ai.applySuggestedQuestion(question, toQuickChat: false, sendImmediately: sendNow)
                if !sendNow {
                    composerFocused = true
                    state.aiComposerFocusTrigger += 1
                }
            }
        )
        .equatable()
    }
}


private struct AIMessageRow: View, Equatable {
    let msg: AIMessage
    let isLastMessage: Bool
    let isStreaming: Bool
    let acpLiveStatus: String
    let isGeneratingFollowUps: Bool
    let followUpSuggestions: [String]
    let fontSize: CGFloat
    let pal: ThemePalette
    let searchQuery: String
    let isFindActive: Bool
    let activeOccurrenceIndex: Int?
    let onDelete: (UUID) -> Void
    let onRegenerate: () -> Void
    let onApplySuggestion: (String, Bool) -> Void

    static func == (lhs: AIMessageRow, rhs: AIMessageRow) -> Bool {
        lhs.msg == rhs.msg
            && lhs.isLastMessage == rhs.isLastMessage
            && lhs.isStreaming == rhs.isStreaming
            && lhs.acpLiveStatus == rhs.acpLiveStatus
            && lhs.isGeneratingFollowUps == rhs.isGeneratingFollowUps
            && lhs.followUpSuggestions == rhs.followUpSuggestions
            && lhs.fontSize == rhs.fontSize
            && lhs.pal == rhs.pal
            && lhs.searchQuery == rhs.searchQuery
            && lhs.isFindActive == rhs.isFindActive
            && lhs.activeOccurrenceIndex == rhs.activeOccurrenceIndex
    }

    var body: some View {
        if msg.role == .user {
            VStack(alignment: .trailing, spacing: 6) {
                if !msg.attachments.isEmpty {
                    FlowWrapChips(attachments: msg.attachments, pal: pal, fontSize: fontSize, removable: false) { _ in }
                }
                let userAttr: AttributedString = {
                    var attr = AttributedString(msg.content)
                    attr.font = .system(size: fontSize)
                    attr.foregroundColor = Color(hex: pal.textStrong)
                    return MarkdownTextView.applySearchHighlight(
                        attr,
                        query: searchQuery,
                        isDark: pal.isDark,
                        activeOccurrenceIndex: activeOccurrenceIndex
                    )
                }()
                Text(userAttr)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(hex: pal.accentTint))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(
                                isFindActive ? Color(hex: "#F59E0B") : Color(hex: pal.accent).opacity(pal.isDark ? 0.45 : 0.30),
                                lineWidth: isFindActive ? 1.5 : 1
                            )
                    )
                    .cornerRadius(10)
                    .background(
                        Group {
                            if isFindActive, let occ = activeOccurrenceIndex {
                                let frac = MarkdownTextView.occurrenceFraction(of: searchQuery, in: msg.content, occurrenceIndex: occ) ?? 0.5
                                GeometryReader { geo in
                                    let frame = geo.frame(in: .named("AI_CHAT_VSTACK"))
                                    Color.clear.preference(
                                        key: ActiveFindMatchYPreferenceKey.self,
                                        value: ActiveFindMatchAnchor(
                                            messageId: msg.id,
                                            occurrenceIndex: occ,
                                            y: frame.minY + frame.height * frac
                                        )
                                    )
                                }
                            }
                        }
                    )
                    .overlay(
                        RightClickMenuOverlay {
                            let menu = NSMenu()
                            menu.addItem(ActionMenuItem("复制", symbol: "doc.on.doc") {
                                MarkdownClipboardHelper.copyMarkdown(msg.content)
                            })
                            if !isStreaming {
                                menu.addItem(.separator())
                                menu.addItem(ActionMenuItem("删除消息", symbol: "trash") {
                                    onDelete(msg.id)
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
                    let grokSummary = msg.modelId.lowercased().contains("grok")
                    let isThinkingLive = isLastMessage && isStreaming && msg.content.isEmpty
                    let thinkTitle = isThinkingLive
                        ? "\(grokSummary ? "思考摘要" : "思考中")（\(msg.thinking.count) 字）…"
                        : "\(grokSummary ? "思考摘要" : "思考过程")（\(msg.thinking.count) 字）"
                    DisclosureGroup(thinkTitle) {
                        MarkdownTextView(
                            text: msg.thinking,
                            palette: pal,
                            fontSize: max(11.5, fontSize - 2),
                            textColorHex: pal.textSec,
                            isStreaming: isThinkingLive
                        )
                        .padding(.top, 4)
                    }
                    .font(.system(size: max(11.5, fontSize - 2), weight: .medium))
                    .foregroundColor(Color(hex: isThinkingLive ? pal.accentText : pal.textSec))
                    .padding(8)
                    .background(Color(hex: pal.bgElevated))
                    .cornerRadius(8)
                }

                if msg.content.isEmpty && isStreaming {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("正在生成回答…")
                            .font(.system(size: fontSize))
                            .foregroundColor(Color(hex: pal.textSec))
                        if !acpLiveStatus.isEmpty {
                            Text(acpLiveStatus)
                                .font(.system(size: max(11.5, fontSize - 2)))
                                .foregroundColor(Color(hex: pal.textMuted))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if msg.content.isEmpty && !isStreaming {
                    HStack(spacing: 10) {
                        Text("已停止生成")
                            .font(.system(size: max(12, fontSize - 1)))
                            .foregroundColor(Color(hex: pal.textMuted))
                        Spacer()
                        if isLastMessage {
                            Button {
                                onRegenerate()
                            } label: {
                                Label("重新生成", systemImage: "arrow.clockwise")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(Color(hex: pal.accentText))
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            onDelete(msg.id)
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
                        fontSize: fontSize,
                        textColorHex: pal.isDark ? nil : "#333A42",
                        searchQuery: searchQuery,
                        activeOccurrenceIndex: activeOccurrenceIndex,
                        messageId: msg.id,
                        isStreaming: isLastMessage && isStreaming
                    )
                }

                if !msg.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("参考来源")
                            .font(.system(size: max(10.5, fontSize - 3), weight: .semibold))
                            .foregroundColor(Color(hex: pal.textSec))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(msg.sources) { src in
                                    if let url = URL(string: src.url) {
                                        Button {
                                            WebPreviewPanelController.shared.show(url: url, palette: pal)
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "globe")
                                                    .font(.system(size: 10))
                                                Text(src.title)
                                                    .lineLimit(1)
                                            }
                                            .font(.system(size: max(10.5, fontSize - 3)))
                                            .foregroundColor(Color(hex: pal.accentText))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color(hex: pal.accentTint))
                                            .cornerRadius(5)
                                        }
                                        .buttonStyle(.plain)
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
                        if isLastMessage && !isStreaming {
                            Button {
                                onRegenerate()
                            } label: {
                                Label("重新生成", systemImage: "arrow.clockwise")
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(hex: pal.textSec))
                            }
                            .buttonStyle(.plain)
                            .help("按当前设置重新回答")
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
                            MarkdownClipboardHelper.copyRichText(msg.content, fontSize: fontSize)
                        }
                        .help("复制为富文本，可直接贴到 Word 或飞书")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: pal.isDark ? pal.bgCard : "#FBFBF8"))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(isFindActive ? Color(hex: "#F59E0B") : Color(hex: pal.borderLight), lineWidth: isFindActive ? 1.5 : 1))
            .cornerRadius(10)
            .overlay(
                RightClickMenuOverlay {
                    let menu = NSMenu()
                    if !msg.content.isEmpty {
                        menu.addItem(ActionMenuItem("复制 Markdown", symbol: "doc.on.doc") {
                            MarkdownClipboardHelper.copyMarkdown(msg.content)
                        })
                        menu.addItem(ActionMenuItem("复制富文本", symbol: "doc.richtext") {
                            MarkdownClipboardHelper.copyRichText(msg.content, fontSize: fontSize)
                        })
                    }
                    if !isStreaming {
                        if menu.items.count > 0 { menu.addItem(.separator()) }
                        if isLastMessage {
                            menu.addItem(ActionMenuItem("重新生成", symbol: "arrow.clockwise") {
                                onRegenerate()
                            })
                        }
                        menu.addItem(ActionMenuItem("删除消息", symbol: "trash") {
                            onDelete(msg.id)
                        })
                    }
                    return menu
                }
            )

            if isLastMessage && !isStreaming {
                if isGeneratingFollowUps {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.7)
                        Text("正在生成猜你想问…")
                            .font(.system(size: max(11, fontSize - 2.5)))
                            .foregroundColor(Color(hex: pal.textMuted))
                    }
                    .padding(.top, 2)
                } else if !followUpSuggestions.isEmpty {
                    FollowUpSuggestionsBar(
                        suggestions: followUpSuggestions,
                        pal: pal,
                        fontSize: fontSize
                    ) { question, sendNow in
                        onApplySuggestion(question, sendNow)
                    }
                    .padding(.top, 2)
                }
            }
        }
    }
}
