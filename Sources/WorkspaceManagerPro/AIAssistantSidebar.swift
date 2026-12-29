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
                .help("全局搜索 AI 会话 (⌘K)")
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
                Divider()
                Button {
                    ai.purgeExpiredDeletedSessions()
                    local.showDeletedSessionsSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: pal.textSec))
                        Text("最近删除 (\(ai.deletedSessions.count))")
                            .font(.system(size: max(11.5, state.fontSize - 1.5), weight: .medium))
                            .foregroundColor(Color(hex: pal.textSec))
                        Spacer()
                        Text("7天保留")
                            .font(.system(size: max(10, state.fontSize - 3)))
                            .foregroundColor(Color(hex: pal.textMuted))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color(hex: pal.bgElevated).opacity(0.6))
                    .cornerRadius(6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("查看最近删除的会话（支持 ⌘Z 恢复，7天后自动清理）")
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
                    let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    let name = title.isEmpty ? "该对话" : "「\(title)」"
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

private struct RecentlyDeletedSessionsSheet: View {
    @ObservedObject var state: AppState
    @ObservedObject var ai: AIController
    let pal: ThemePalette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(Color(hex: pal.accent))
                VStack(alignment: .leading, spacing: 2) {
                    Text("最近删除的会话 (\(ai.deletedSessions.count))")
                        .font(.system(size: state.fontSize + 2, weight: .semibold))
                        .foregroundColor(Color(hex: pal.textStrong))
                    Text("删除的会话将在 7 天后自动永久清理，期间可随时恢复或按 ⌘Z 撤销删除")
                        .font(.system(size: max(11, state.fontSize - 2.5)))
                        .foregroundColor(Color(hex: pal.textSec))
                }
                Spacer()
            }

            Divider().background(Color(hex: pal.divider))

            if ai.deletedSessions.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 24))
                        .foregroundColor(Color(hex: pal.textMuted))
                    Text("最近删除列表为空")
                        .font(.system(size: state.fontSize))
                        .foregroundColor(Color(hex: pal.textSec))
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 8) {
                        ForEach(ai.deletedSessions) { session in
                            deletedRow(session)
                        }
                    }
                    .padding(2)
                }
                .frame(minHeight: 220, maxHeight: 340)
            }

            Divider().background(Color(hex: pal.divider))

            HStack {
                if !ai.deletedSessions.isEmpty {
                    Button("清空全部") {
                        let alert = NSAlert()
                        alert.messageText = "清空最近删除"
                        alert.informativeText = "确定要彻底删除全部 \(ai.deletedSessions.count) 个会话吗？此操作无法撤销。"
                        alert.alertStyle = .warning
                        alert.addButton(withTitle: "取消")
                        alert.addButton(withTitle: "清空全部")
                        guard alert.runModal() == .alertSecondButtonReturn else { return }
                        ai.emptyDeletedSessions()
                        state.statusMessage = "已清空最近删除的会话"
                        dismiss()
                    }
                    .buttonStyle(DangerButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1)))
                }
                Spacer()
                Button("关闭") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: max(12, state.fontSize - 1)))
            }
        }
        .padding(18)
        .frame(width: 560)
        .background(Color(hex: pal.bgWin))
        .preferredColorScheme(pal.isDark ? .dark : .light)
    }

    @ViewBuilder
    private func deletedRow(_ session: AIChatSession) -> some View {
        let now = Date().timeIntervalSince1970
        let daysLeft = AISessionTrashHelper.remainingDays(deletedAt: session.deletedAt ?? now, now: now)
        let turns = max(1, session.messages.count / 2)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title.isEmpty ? "新对话" : session.title)
                    .font(.system(size: state.fontSize, weight: .medium))
                    .foregroundColor(Color(hex: pal.textStrong))
                    .lineLimit(1)
                Text("\(turns) 轮对话 · 剩余 \(daysLeft) 天自动清理")
                    .font(.system(size: max(11, state.fontSize - 2.5)))
                    .foregroundColor(Color(hex: pal.textSec))
            }
            Spacer()
            Button("恢复") {
                if let restored = ai.restoreDeletedSession(session.id) {
                    state.statusMessage = "已恢复会话「\(restored.title)」"
                    if ai.deletedSessions.isEmpty {
                        dismiss()
                    }
                }
            }
            .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(11.5, state.fontSize - 2)))

            Button("彻底删除") {
                let alert = NSAlert()
                alert.messageText = "彻底删除会话"
                let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let name = title.isEmpty ? "该会话" : "「\(title)」"
                alert.informativeText = "确定要彻底删除\(name)吗？此操作无法撤销。"
                alert.alertStyle = .warning
                alert.addButton(withTitle: "取消")
                alert.addButton(withTitle: "彻底删除")
                guard alert.runModal() == .alertSecondButtonReturn else { return }
                ai.permanentlyDeleteSession(session.id)
                if ai.deletedSessions.isEmpty {
                    dismiss()
                }
            }
            .buttonStyle(CardButtonStyle(palette: pal, fontSize: max(11.5, state.fontSize - 2)))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(hex: pal.bgCard))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.borderLight), lineWidth: 1))
        .cornerRadius(8)
    }
}
