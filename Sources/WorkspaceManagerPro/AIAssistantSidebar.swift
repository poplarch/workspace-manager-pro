import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

extension AIAssistantView {
    @ViewBuilder
    func aiSidebarCard(pal: ThemePalette) -> some View {
        let activeSessions = ai.sessions.filter { !$0.isArchived }
        let archivedSessions = ai.sessions.filter { $0.isArchived }
        let anyActivePinned = activeSessions.contains(where: \.isPinned)
        let expandArchived = local.archiveExpanded

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("AI 会话")
                    .font(.system(size: max(12, state.fontSize - 1), weight: .semibold))
                    .foregroundColor(Color(hex: pal.textSec))
                Spacer()
                if state.showCommandHints {
                    sessionShortcutKeycap("⌘K", pal: pal)
                }
                Button {
                    state.openAIGlobalSearch()
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Color(hex: pal.icon))
                }
                .buttonStyle(.plain)
                .help("搜索会话 (⌘K)")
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
                .help("新建会话 (⌘N)")
            }

            ScrollViewReader { sidebarProxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 2) {
                        if activeSessions.isEmpty && archivedSessions.isEmpty {
                            Text("暂无会话")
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
                                .overlay {
                                    ArchiveHeaderButton {
                                        local.archiveExpanded.toggle()
                                        ai.showArchivedSessions = local.archiveExpanded
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                                .help(expandArchived ? "收起已归档" : "展开已归档")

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
                .onChange(of: ai.highlightedSessionId) { id in
                    guard let id else { return }
                    sidebarProxy.scrollTo(id)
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

            if !ai.deletedSessions.isEmpty {
                RecentlyDeletedSidebarButton(
                    count: ai.deletedSessions.count,
                    fontSize: max(11.5, state.fontSize - 1.5),
                    pal: pal
                ) {
                    ai.purgeExpiredDeletedSessions()
                    local.showDeletedSessionsSheet = true
                }
            }
        }
        .sheet(isPresented: $local.showDeletedSessionsSheet) {
            RecentlyDeletedSessionsSheet(state: state, ai: ai, pal: pal)
        }
        .padding(12)
        .background(Color(hex: pal.bgCard))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: pal.borderLight), lineWidth: 1)
        )
        .cornerRadius(12)
    }

    @ViewBuilder
    func sessionRow(_ session: AIChatSession, index: Int?, pal: ThemePalette, reservePinSlot: Bool) -> some View {
        let isSelected = (ai.highlightedSessionId ?? ai.activeSessionId) == session.id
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
        .overlay(
            SidebarHoverAnchorOverlay(
                content: Self.hoverContent(for: session),
                palette: pal,
                sidebarWidth: state.sidebarWidth,
                enabled: ai.renamingSessionId == nil && !local.showDeletedSessionsSheet
            )
        )
        .onTapGesture {
            SidebarHoverCardPresenter.shared.hideImmediately()
            ai.selectSession(session.id)
            composerFocused = false
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
        .overlay(
            RightClickMenuOverlay {
                let menu = NSMenu()
                if !session.isArchived {
                    menu.addItem(ActionMenuItem(session.isPinned ? "取消置顶" : "置顶", symbol: session.isPinned ? "pin.slash" : "pin") {
                        ai.togglePinSession(session.id)
                    })
                }
                menu.addItem(ActionMenuItem("重命名…", symbol: "pencil") {
                    ai.beginRenameSession(session.id)
                })
                menu.addItem(ActionMenuItem(session.isArchived ? "取消归档" : "归档", symbol: session.isArchived ? "tray.and.arrow.up" : "archivebox") {
                    ai.toggleArchiveSession(session.id)
                })
                if !session.messages.isEmpty {
                    menu.addItem(.separator())
                    menu.addItem(ActionMenuItem("导出为 Markdown…", symbol: "doc.plaintext") {
                        SessionExportService.exportMarkdown(session: session, state: state)
                    })
                    menu.addItem(ActionMenuItem("导出为 PDF…", symbol: "doc.richtext") {
                        SessionExportService.exportPDF(session: session, state: state)
                    })
                }
                menu.addItem(.separator())
                menu.addItem(ActionMenuItem("删除会话", symbol: "trash") {
                    let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    let name = title.isEmpty ? "该会话" : "「\(title)」"
                    let movedToTrash = ai.deleteSession(session.id)
                    if movedToTrash {
                        state.statusMessage = "已将\(name)移入最近删除，按 ⌘Z 可立即恢复"
                    }
                })
                return menu
            }
        )
    }

    // MARK: - Right Chat Detail Card

    static func hoverContent(for session: AIChatSession) -> SidebarHoverContent {
        let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var meta: [SidebarHoverMetaItem] = []
        if !session.messages.isEmpty {
            let rounds = max(1, session.messages.count / 2)
            meta.append(SidebarHoverMetaItem(symbol: "bubble.left.and.text.bubble.right", text: "\(rounds) 轮对话"))
        } else {
            meta.append(SidebarHoverMetaItem(symbol: "bubble.left", text: "暂无消息"))
        }
        let attCount = session.pendingAttachments.count + session.messages.reduce(0) { $0 + $1.attachments.count }
        if attCount > 0 {
            meta.append(SidebarHoverMetaItem(symbol: "paperclip", text: "\(attCount) 个附件"))
        }
        let modelName = session.modelId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !modelName.isEmpty {
            meta.append(SidebarHoverMetaItem(symbol: "sparkles", text: "\(session.provider.displayName) · \(modelName)"))
        }
        meta.append(SidebarHoverMetaItem(symbol: "clock", text: "更新于 \(HoverTimestampFormatter.format(session.updatedAt))"))
        if session.isPinned {
            meta.append(SidebarHoverMetaItem(symbol: "pin.fill", text: "已置顶"))
        } else if session.isArchived {
            meta.append(SidebarHoverMetaItem(symbol: "archivebox", text: "已归档"))
        }
        return SidebarHoverContent(
            id: "ai.\(session.id.uuidString)",
            title: title.isEmpty ? "新对话" : title,
            metadata: meta
        )
    }

    @ViewBuilder
    func sessionShortcutKeycap(_ label: String, pal: ThemePalette) -> some View {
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

}

private struct ArchiveHeaderButton: NSViewRepresentable {
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action) }

    func makeNSView(context: Context) -> NSButton {
        let button = ArchiveHeaderNSButton()
        button.setButtonType(.momentaryChange)
        button.isBordered = false
        button.title = ""
        button.bezelStyle = .shadowlessSquare
        button.target = context.coordinator
        button.action = #selector(Coordinator.click)
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.action = action
    }

    final class Coordinator: NSObject {
        var action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func click() { action() }
    }
}

private final class ArchiveHeaderNSButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class DeletedSidebarHoverState: ObservableObject {
    @Published var isHovering: Bool = false
}

private struct RecentlyDeletedSidebarButton: View {
    let count: Int
    let fontSize: CGFloat
    let pal: ThemePalette
    let action: () -> Void
    @StateObject private var hover = DeletedSidebarHoverState()

    var body: some View {
        VStack(spacing: 4) {
            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1)

            Button(action: action) {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: hover.isHovering ? pal.textSec : pal.textMuted))
                        .frame(width: 12)
                    Text("最近删除")
                        .font(.system(size: fontSize, weight: .medium))
                        .foregroundStyle(Color(hex: hover.isHovering ? pal.textStrong : pal.textSec))
                    Spacer(minLength: 4)
                    Text("\(count)")
                        .font(.system(size: max(10, fontSize - 1.5), weight: .medium).monospacedDigit())
                        .foregroundStyle(Color(hex: pal.textSec))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color(hex: pal.bgElevated)))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textMuted).opacity(hover.isHovering ? 0.95 : 0.65))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(hover.isHovering ? Color(hex: pal.bgHover) : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    hover.isHovering = hovering
                }
            }
            .help("最近删除（7 天内可恢复）")
            .accessibilityLabel("最近删除，\(count) 项")
        }
    }
}

private struct RecentlyDeletedSessionsSheet: View {
    @ObservedObject var state: AppState
    @ObservedObject var ai: AIController
    let pal: ThemePalette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Header (matches SettingsDialogView / UpdateDialogView / HelpDialogView)
            HStack(spacing: 12) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .background(Color(hex: "#EF4444"))
                    .cornerRadius(9)

                VStack(alignment: .leading, spacing: 2) {
                    Text("最近删除")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textStrong))
                    Text("7 天后自动清理，按 ⌘Z 可立即撤销")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: pal.textSec))
                }
                Spacer()
                if !ai.deletedSessions.isEmpty {
                    Text("\(ai.deletedSessions.count) 项")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color(hex: pal.textSec))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(hex: pal.bgWin))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                        .cornerRadius(6)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Group {
                if ai.deletedSessions.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 22))
                            .foregroundStyle(Color(hex: pal.textMuted))
                        Text("暂无已删除会话")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(hex: pal.textSec))
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .background(Color(hex: pal.bgCard))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                    .cornerRadius(10)
                } else if ai.deletedSessions.count <= 5 {
                    deletedSessionsCardContent
                        .background(Color(hex: pal.bgCard))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                        .cornerRadius(10)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        deletedSessionsCardContent
                    }
                    .frame(height: 300)
                    .background(Color(hex: pal.bgCard))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                    .cornerRadius(10)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1)

            HStack(spacing: 10) {
                if !ai.deletedSessions.isEmpty {
                    Button("清空全部") {
                        AppAlertPresenter.confirm(
                            palette: pal,
                            tone: .destructive,
                            symbol: "trash.fill",
                            title: "清空最近删除",
                            message: "确定要彻底删除全部 \(ai.deletedSessions.count) 个会话吗？此操作无法撤销。",
                            confirmTitle: "清空全部",
                            isDestructive: true,
                            onConfirm: {
                                ai.emptyDeletedSessions()
                                state.statusMessage = "已清空最近删除的会话"
                                dismiss()
                            }
                        )
                    }
                    .buttonStyle(DangerButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                }
                Spacer()
                Button("关闭") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(hex: pal.bgCard))
        }
        .frame(width: 560)
        .background(Color(hex: pal.isDark ? pal.bgCard : "#FAFAFB"))
        .preferredColorScheme(pal.isDark ? .dark : .light)
    }

    private var deletedSessionsCardContent: some View {
        VStack(spacing: 0) {
            ForEach(Array(ai.deletedSessions.enumerated()), id: \.element.id) { idx, session in
                if idx > 0 {
                    Rectangle()
                        .fill(Color(hex: pal.divider))
                        .frame(height: 1)
                        .padding(.leading, 14)
                }
                DeletedSessionRowView(
                    session: session,
                    pal: pal,
                    onRestore: {
                        if let restored = ai.restoreDeletedSession(session.id) {
                            state.statusMessage = "已恢复会话「\(restored.title)」"
                            if ai.deletedSessions.isEmpty {
                                dismiss()
                            }
                        }
                    },
                    onPermanentDelete: {
                        let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let name = title.isEmpty ? "该会话" : "「\(title)」"
                        AppAlertPresenter.confirm(
                            palette: pal,
                            tone: .destructive,
                            symbol: "trash.fill",
                            title: "彻底删除会话",
                            message: "确定要彻底删除该会话吗？此操作无法撤销。",
                            detail: name,
                            confirmTitle: "彻底删除",
                            isDestructive: true,
                            onConfirm: {
                                ai.permanentlyDeleteSession(session.id)
                                if ai.deletedSessions.isEmpty {
                                    dismiss()
                                }
                            }
                        )
                    }
                )
            }
        }
    }
}

private final class DeletedRowHoverState: ObservableObject {
    @Published var isHoveringRow: Bool = false
    @Published var isHoveringDelete: Bool = false
}

private struct DeletedSessionRowView: View {
    let session: AIChatSession
    let pal: ThemePalette
    let onRestore: () -> Void
    let onPermanentDelete: () -> Void
    @StateObject private var hover = DeletedRowHoverState()

    var body: some View {
        let now = Date().timeIntervalSince1970
        let daysLeft = AISessionTrashHelper.remainingDays(deletedAt: session.deletedAt ?? now, now: now)
        let turns = max(1, session.messages.count / 2)
        let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.isEmpty ? "新对话" : title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(hex: pal.textStrong))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text("\(turns) 轮对话 · 剩 \(daysLeft) 天")
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(Color(hex: pal.textSec))
            }
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                Button("恢复", action: onRestore)
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))

                Button(action: onPermanentDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(hex: hover.isHoveringDelete ? pal.danger : pal.textMuted))
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(hover.isHoveringDelete ? Color(hex: pal.dangerHover) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.12)) {
                        hover.isHoveringDelete = hovering
                    }
                }
                .help("彻底删除")
                .accessibilityLabel("彻底删除")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(hover.isHoveringRow ? Color(hex: pal.bgHover).opacity(0.45) : Color.clear)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hover.isHoveringRow = hovering
            }
        }
    }
}
