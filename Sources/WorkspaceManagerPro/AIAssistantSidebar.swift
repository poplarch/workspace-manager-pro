import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

extension AIAssistantView {
    @ViewBuilder
    func aiSidebarCard(pal: ThemePalette) -> some View {
        let query = local.sessionSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeSessions = ai.sessions.filter { !$0.isArchived && sessionMatchesQuery($0, query: query) }
        let archivedSessions = ai.sessions.filter { $0.isArchived && sessionMatchesQuery($0, query: query) }
        let anyActivePinned = activeSessions.contains(where: \.isPinned)
        let expandArchived = local.archiveExpanded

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
                                .help(expandArchived ? "收起已归档会话" : "展开已归档会话")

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
                .onChange(of: local.sessionSearchText) { text in
                    let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !q.isEmpty && ai.sessions.contains(where: { $0.isArchived && sessionMatchesQuery($0, query: q) }) {
                        local.archiveExpanded = true
                        ai.showArchivedSessions = true
                    }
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
        }
        .padding(12)
        .background(Color(hex: pal.bgCard))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: pal.borderLight), lineWidth: 1)
        )
        .cornerRadius(12)
    }

    func sessionMatchesQuery(_ session: AIChatSession, query: String) -> Bool {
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
                    if !session.messages.isEmpty {
                        let alert = NSAlert()
                        alert.messageText = "删除对话"
                        let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let name = title.isEmpty ? "这条对话" : "「\(title)」"
                        alert.informativeText = "\(name) 删除后无法恢复。"
                        alert.alertStyle = .warning
                        alert.addButton(withTitle: "取消")
                        alert.addButton(withTitle: "删除")
                        guard alert.runModal() == .alertSecondButtonReturn else { return }
                    }
                    ai.deleteSession(session.id)
                })
                return menu
            }
        )
    }

    // MARK: - Right Chat Detail Card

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
