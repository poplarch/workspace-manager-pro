import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

extension AIAssistantView {
    struct QuestionTurnItem: Identifiable {
        let id: UUID
        let index: Int
        let question: String
        let answerSnippet: String
        let timestamp: TimeInterval
    }

    struct QuestionGroupItem: Identifiable {
        let id: String
        let title: String
        let timeRange: String
        let turns: [QuestionTurnItem]
    }

    enum QuestionRailEntry: Identifiable {
        case group(QuestionGroupItem)
        case dot(QuestionTurnItem)

        var id: String {
            switch self {
            case .group(let g): return "grp-\(g.id)"
            case .dot(let t): return "dot-\(t.id.uuidString)"
            }
        }
    }

    static func plainTextSummary(from raw: String) -> String {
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

    func triggerJumpControlsAutoHide() {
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

    func scheduleGroupHoverClear(groupId: String) {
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

    func buildQuestionTurns(from session: AIChatSession?) -> [QuestionTurnItem] {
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

    static let groupDayFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "M月d日 EEEE"
        return fmt
    }()

    func buildQuestionRailEntries(from turns: [QuestionTurnItem]) -> [QuestionRailEntry] {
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

    func jumpToQuestion(_ turn: QuestionTurnItem, proxy: ScrollViewProxy) {
        local.autoScrollEnabled = false
        local.pendingBottomAnchorSessionId = nil
        local.pendingAnchorExpireWorkItem?.cancel()
        local.activeQuestionIndex = turn.index
        local.lastProgrammaticJumpAt = Date().timeIntervalSince1970
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo(turn.id, anchor: .top)
        }
    }

    func syncActiveQuestionOnScroll(scrollY: CGFloat, atBottom: Bool, turns: [QuestionTurnItem]) {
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
    func questionMinimapRail(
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
    func questionGroupPreviewCard(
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
    func questionPreviewCard(turn: QuestionTurnItem, total: Int, pal: ThemePalette) -> some View {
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

    static let questionTimestampFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy年M月d日 HH:mm"
        return fmt
    }()

    static func formatQuestionTimestamp(_ ts: TimeInterval) -> String {
        questionTimestampFormatter.string(from: Date(timeIntervalSince1970: ts))
    }

    static let todayTimeFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt
    }()

    static let monthDayFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MM-dd"
        return fmt
    }()

    static func formatRelativeTime(_ ts: TimeInterval) -> String {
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

struct QuestionOffsetsPreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGFloat] = [:]
    static func reduce(value: inout [UUID: CGFloat], nextValue: () -> [UUID: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
