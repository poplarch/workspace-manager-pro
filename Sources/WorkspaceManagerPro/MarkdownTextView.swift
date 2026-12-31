import AppKit
import SwiftUI
import WorkspaceManagerCore

// MarkdownBlock is provided by WorkspaceManagerCore.

private enum MarkdownRenderSegment: Identifiable {
    case prose(id: Int, blocks: [MarkdownBlock], isAtStart: Bool)
    case code(id: Int, language: String, code: String)
    case mathBlock(id: Int, latex: String)
    case callout(id: Int, kind: CalloutKind, title: String?, lines: [String])
    case details(id: Int, summary: String, body: String)
    case table(id: Int, headers: [String], rows: [[String]])
    case image(id: Int, alt: String, url: String)
    case media(id: Int, media: ParsedMediaLink)

    var id: Int {
        switch self {
        case .prose(let id, _, _),
             .code(let id, _, _),
             .mathBlock(let id, _),
             .callout(let id, _, _, _),
             .details(let id, _, _),
             .table(let id, _, _),
             .image(let id, _, _),
             .media(let id, _):
            return id
        }
    }
}

private final class TableCardState: ObservableObject {
    @Published var forceActualWidth: Bool = false
}

private struct MarkdownTableCardView<Content: View>: View {
    let canToggleActualWidth: Bool
    let usesHorizontalScroll: (Bool) -> Bool
    let palette: ThemePalette
    let fontSize: CGFloat
    @ViewBuilder let content: (Bool) -> Content

    @StateObject private var state = TableCardState()

    var body: some View {
        let actual = state.forceActualWidth && canToggleActualWidth
        VStack(alignment: .trailing, spacing: 4) {
            if canToggleActualWidth {
                Button {
                    state.forceActualWidth.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: actual ? "arrow.down.right.and.arrow.up.left" : "1.square")
                            .font(.system(size: 10))
                        Text(actual ? "适应宽度" : "1:1 原宽")
                    }
                    .font(.system(size: max(10.5, fontSize - 3)))
                    .foregroundColor(Color(hex: actual ? palette.accentText : palette.textSec))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(hex: actual ? palette.accentTint : palette.bgCard))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(Color(hex: palette.borderLight), lineWidth: 1)
                    )
                    .cornerRadius(5)
                }
                .buttonStyle(.plain)
                .help(actual ? "自适应页面宽度" : "按 1:1 原宽横向滚动")
            }

            if usesHorizontalScroll(actual) {
                ScrollView(.horizontal, showsIndicators: true) {
                    content(actual)
                }
            } else {
                content(actual)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private final class MarkdownInteractionState: ObservableObject {
    @Published var activeFootnoteId: String? = nil
    @Published var contentWidth: CGFloat = 700
}

struct ActiveFindMatchAnchor: Equatable {
    let messageId: UUID
    let occurrenceIndex: Int
    let y: CGFloat
}

struct ActiveFindMatchYPreferenceKey: PreferenceKey {
    static var defaultValue: ActiveFindMatchAnchor? = nil
    static func reduce(value: inout ActiveFindMatchAnchor?, nextValue: () -> ActiveFindMatchAnchor?) {
        if let next = nextValue() {
            value = next
        }
    }
}

struct MarkdownTextView: View {
    let text: String
    let palette: ThemePalette
    var fontSize: CGFloat = 14
    var textColorHex: String? = nil
    var searchQuery: String = ""
    var activeOccurrenceIndex: Int? = nil
    var messageId: UUID? = nil
    var isStreaming: Bool = false

    @StateObject private var interaction = MarkdownInteractionState()

    var body: some View {
        let parsed = MarkdownParser.parseDocument(text)
        let segments = Self.groupSegments(parsed.blocks)
        let baseColor = Color(hex: textColorHex ?? palette.text)
        let activeSegmentTargets = computeActiveSegmentTargets(
            segments: segments,
            baseColor: baseColor
        )
        VStack(alignment: .leading, spacing: ChineseTypography.blockSpacing) {
            ForEach(segments) { seg in
                renderSegment(seg, activeOccurrenceInSegment: activeSegmentTargets[seg.id])
            }

            if !parsed.footnotes.isEmpty {
                footnotesSection(parsed.footnotes)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        let w = geo.size.width
                        if w > 100 && abs(interaction.contentWidth - w) > 8 {
                            interaction.contentWidth = w
                        }
                    }
                    .onChange(of: geo.size.width) { w in
                        if w > 100 && abs(interaction.contentWidth - w) > 8 {
                            interaction.contentWidth = w
                        }
                    }
            }
        )
        .environment(\.openURL, OpenURLAction { url in
            handleOpenURL(url) ? .handled : .systemAction
        })
    }

    @discardableResult
    private func handleOpenURL(_ url: URL) -> Bool {
        if url.scheme == "mdfootnote", let fid = url.host ?? url.path.split(separator: "/").last.map(String.init) {
            let decoded = fid.removingPercentEncoding ?? fid
            withAnimation(.easeInOut(duration: 0.15)) {
                interaction.activeFootnoteId = (interaction.activeFootnoteId == decoded) ? nil : decoded
            }
            return true
        }
        if let media = MediaLinkParser.parse(urlString: url.absoluteString) {
            MediaPlayerPanelController.shared.play(media: media)
            return true
        }
        if url.scheme == "http" || url.scheme == "https" {
            WebPreviewPanelController.shared.show(url: url, palette: palette)
            return true
        }
        return false
    }

    @ViewBuilder
    private func footnotesSection(_ footnotes: [ParsedMarkdownDocument.Footnote]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle()
                .fill(Color(hex: palette.divider))
                .frame(height: 1)
                .padding(.top, 2)

            Text("参考脚注")
                .font(.system(size: max(10.5, fontSize - 3), weight: .semibold))
                .foregroundColor(Color(hex: palette.textMuted))

            ForEach(footnotes, id: \.id) { fn in
                let isActive = interaction.activeFootnoteId == fn.id
                HStack(alignment: .top, spacing: 6) {
                    Text("[\(fn.id)]")
                        .font(.system(size: max(11, fontSize - 2.5), weight: .semibold, design: .monospaced))
                        .foregroundColor(Color(hex: isActive ? palette.accentText : palette.textSec))
                    Text(parseInlineAttributedString(
                        fn.text,
                        size: max(11.5, fontSize - 2),
                        bold: false,
                        italic: false,
                        strike: false,
                        baseColor: Color(hex: isActive ? palette.textStrong : palette.textSec)
                    ))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, isActive ? 8 : 0)
                .padding(.vertical, isActive ? 5 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isActive ? Color(hex: palette.accentTint) : Color.clear)
                .cornerRadius(6)
            }
        }
    }

    private static func groupSegments(_ blocks: [MarkdownBlock]) -> [MarkdownRenderSegment] {
        var segments: [MarkdownRenderSegment] = []
        var proseBuffer: [MarkdownBlock] = []
        var proseStartIndex: Int = 0

        func flushProse() {
            guard let first = proseBuffer.first else { return }
            segments.append(.prose(id: first.id, blocks: proseBuffer, isAtStart: proseStartIndex == 0))
            proseBuffer.removeAll(keepingCapacity: true)
        }

        for (index, b) in blocks.enumerated() {
            switch b {
            case .code(let id, let lang, let code):
                flushProse()
                segments.append(.code(id: id, language: lang, code: code))
            case .mathBlock(let id, let latex):
                flushProse()
                segments.append(.mathBlock(id: id, latex: latex))
            case .callout(let id, let kind, let title, let lines):
                flushProse()
                segments.append(.callout(id: id, kind: kind, title: title, lines: lines))
            case .details(let id, let summary, let body):
                flushProse()
                segments.append(.details(id: id, summary: summary, body: body))
            case .table(let id, let headers, let rows):
                flushProse()
                segments.append(.table(id: id, headers: headers, rows: rows))
            case .image(let id, let alt, let url):
                flushProse()
                segments.append(.image(id: id, alt: alt, url: url))
            case .media(let id, let media):
                flushProse()
                segments.append(.media(id: id, media: media))
            case .heading, .quote, .divider, .listItem, .taskItem, .paragraph:
                if proseBuffer.isEmpty {
                    proseStartIndex = index
                }
                proseBuffer.append(b)
            }
        }
        flushProse()
        return segments
    }

    @ViewBuilder
    private func renderSegment(_ segment: MarkdownRenderSegment, activeOccurrenceInSegment: Int?) -> some View {
        let baseColorHex = textColorHex ?? palette.text
        let baseColor = Color(hex: baseColorHex)
        switch segment {
        case .prose(_, let blocks, let isAtStart):
            let built = MarkdownProseLayoutEngine.build(
                blocks: blocks,
                palette: palette,
                fontSize: fontSize,
                baseColorHex: baseColorHex,
                searchQuery: searchQuery,
                activeOccurrenceIndex: activeOccurrenceInSegment,
                isAtMessageStart: isAtStart
            )
            SelectableMarkdownProseView(
                attributedString: built.attributed,
                decorations: built.decorations,
                palette: palette,
                onOpenURL: { url in
                    if !handleOpenURL(url) {
                        NSWorkspace.shared.open(url)
                    }
                }
            )
            .clipped()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(activeAnchorReader(
                activeInSegment: activeOccurrenceInSegment,
                inText: built.plainText
            ))

        case .code(_, let lang, let code):
            if lang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "mermaid" {
                MermaidDiagramCardView(
                    code: code,
                    palette: palette,
                    fontSize: fontSize,
                    availableWidth: max(200, interaction.contentWidth - 16),
                    isStreaming: isStreaming
                )
            } else {
                CodeBlockCardView(
                    language: lang,
                    code: code,
                    palette: palette,
                    fontSize: fontSize,
                    searchQuery: searchQuery,
                    activeOccurrenceIndex: activeOccurrenceInSegment
                )
                .background(activeAnchorReader(
                    activeInSegment: activeOccurrenceInSegment,
                    inText: code
                ))
            }

        case .mathBlock(_, let latex):
            MathBlockCardView(latex: latex, palette: palette, fontSize: fontSize)

        case .callout(_, let kind, let title, let lines):
            let titleCount = title.map { AISessionSearchHelper.occurrenceCount(of: searchQuery.trimmingCharacters(in: .whitespacesAndNewlines), in: $0) } ?? 0
            let bodyActive = activeOccurrenceInSegment.flatMap { $0 >= titleCount ? $0 - titleCount : nil }
            let bodyText = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            CalloutBlockView(
                kind: kind,
                title: title,
                lines: lines,
                palette: palette,
                fontSize: fontSize,
                searchQuery: searchQuery,
                activeOccurrenceIndex: bodyActive
            )
            .background(activeAnchorReader(
                activeInSegment: activeOccurrenceInSegment,
                inText: bodyText
            ))

        case .details(_, let summary, let body):
            let summaryCount = AISessionSearchHelper.occurrenceCount(of: searchQuery.trimmingCharacters(in: .whitespacesAndNewlines), in: summary)
            let bodyActive = activeOccurrenceInSegment.flatMap { $0 >= summaryCount ? $0 - summaryCount : nil }
            CollapsibleMarkdownBlockView(
                summary: summary,
                bodyMarkdown: body,
                palette: palette,
                fontSize: fontSize,
                searchQuery: searchQuery,
                activeOccurrenceIndex: bodyActive
            )
            .background(activeAnchorReader(
                activeInSegment: activeOccurrenceInSegment,
                inText: summary + "\n" + body
            ))

        case .table(_, let headers, let rows):
            renderTable(
                headers: headers,
                rows: rows,
                baseColor: baseColor,
                activeOccurrenceInTable: activeOccurrenceInSegment
            )
            .background(activeAnchorReader(
                activeInSegment: activeOccurrenceInSegment,
                inText: (headers + rows.flatMap { $0 }).joined(separator: "\n")
            ))

        case .image(_, let alt, let url):
            MarkdownImageBlockView(alt: alt, url: url, palette: palette, fontSize: fontSize)

        case .media(_, let media):
            MediaPreviewCardView(media: media, palette: palette, fontSize: fontSize)
        }
    }

    private func computeActiveSegmentTargets(
        segments: [MarkdownRenderSegment],
        baseColor: Color
    ) -> [Int: Int] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let target = activeOccurrenceIndex, !query.isEmpty else { return [:] }
        var offset = 0
        var map: [Int: Int] = [:]
        for seg in segments {
            let count: Int
            switch seg {
            case .prose(_, let blocks, let isAtStart):
                let built = MarkdownProseLayoutEngine.build(
                    blocks: blocks,
                    palette: palette,
                    fontSize: fontSize,
                    baseColorHex: textColorHex ?? palette.text,
                    searchQuery: "",
                    activeOccurrenceIndex: nil,
                    isAtMessageStart: isAtStart
                )
                count = AISessionSearchHelper.occurrenceCount(of: query, in: built.plainText)
            case .code(_, let lang, let code):
                if lang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "mermaid" {
                    count = 0
                } else {
                    count = AISessionSearchHelper.occurrenceCount(of: query, in: code)
                }
            case .callout(_, _, let title, let lines):
                let titleCount = title.map { AISessionSearchHelper.occurrenceCount(of: query, in: $0) } ?? 0
                let bodyText = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                count = titleCount + AISessionSearchHelper.occurrenceCount(of: query, in: bodyText)
            case .details(_, let summary, let body):
                count = AISessionSearchHelper.occurrenceCount(of: query, in: summary)
                    + AISessionSearchHelper.occurrenceCount(of: query, in: body)
            case .table(_, let headers, let rows):
                var t = 0
                for h in headers { t += AISessionSearchHelper.occurrenceCount(of: query, in: Self.normalizeHTMLBreaks(h)) }
                for r in rows {
                    for cell in r { t += AISessionSearchHelper.occurrenceCount(of: query, in: Self.normalizeHTMLBreaks(cell)) }
                }
                count = t
            case .mathBlock, .image, .media:
                count = 0
            }
            if target >= offset && target < offset + count {
                map[seg.id] = target - offset
                break
            }
            offset += count
        }
        return map
    }

    private func renderTable(
        headers: [String],
        rows: [[String]],
        baseColor: Color,
        activeOccurrenceInTable: Int?
    ) -> some View {
        let colCount = max(headers.count, rows.map(\.count).max() ?? 0)
        let cellFontSize = max(11.5, fontSize - 1)
        let safeContainer = max(320, interaction.contentWidth)
        let rawColWidths = computeTableColumnWidths(
            colCount: colCount,
            headers: headers,
            rows: rows,
            fontSize: cellFontSize
        )
        let fitPlan = ChineseTypography.planTableDisplay(
            preferredWidths: rawColWidths,
            containerWidth: safeContainer,
            forceActualWidth: false
        )
        let actualPlan = ChineseTypography.planTableDisplay(
            preferredWidths: rawColWidths,
            containerWidth: safeContainer,
            forceActualWidth: true
        )
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let cellActiveMap: (header: [Int: Int], cells: [String: Int]) = {
            guard let target = activeOccurrenceInTable, !trimmedQuery.isEmpty else { return ([:], [:]) }
            var offset = 0
            for cIdx in 0..<colCount {
                let h = cIdx < headers.count ? Self.normalizeHTMLBreaks(headers[cIdx]) : ""
                let c = AISessionSearchHelper.occurrenceCount(of: trimmedQuery, in: h)
                if target >= offset && target < offset + c {
                    return ([cIdx: target - offset], [:])
                }
                offset += c
            }
            for (rIdx, row) in rows.enumerated() {
                for cIdx in 0..<colCount {
                    let cell = cIdx < row.count ? Self.normalizeHTMLBreaks(row[cIdx]) : ""
                    let c = AISessionSearchHelper.occurrenceCount(of: trimmedQuery, in: cell)
                    if target >= offset && target < offset + c {
                        return ([:], ["\(rIdx):\(cIdx)": target - offset])
                    }
                    offset += c
                }
            }
            return ([:], [:])
        }()

        return MarkdownTableCardView(
            canToggleActualWidth: fitPlan.canToggleActualWidth,
            usesHorizontalScroll: { isActual in
                (isActual ? actualPlan : fitPlan).usesHorizontalScroll
            },
            palette: palette,
            fontSize: fontSize
        ) { isActual in
            let plan = isActual ? actualPlan : fitPlan
            let colWidths = plan.columnWidths
            let totalWidth = colWidths.reduce(0, +)
            let hPad = plan.cellHorizontalPadding

            VStack(alignment: .leading, spacing: 0) {
                if colCount > 0 {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(0..<colCount, id: \.self) { cIdx in
                            let h = cIdx < headers.count ? headers[cIdx] : ""
                            tableCellText(
                                h,
                                size: cellFontSize,
                                weight: .semibold,
                                color: Color(hex: palette.textStrong),
                                activeOccurrenceIndex: cellActiveMap.header[cIdx]
                            )
                            .padding(.horizontal, hPad)
                            .padding(.vertical, 9)
                            .frame(width: colWidths[cIdx], alignment: .leading)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .background(Color(hex: palette.text).opacity(palette.isDark ? 0.06 : 0.045))

                    Rectangle()
                        .fill(Color(hex: palette.divider))
                        .frame(width: totalWidth, height: 1.5)

                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                        if rIdx > 0 {
                            Rectangle()
                                .fill(Color(hex: palette.divider).opacity(0.55))
                                .frame(width: totalWidth, height: 1)
                        }
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(0..<colCount, id: \.self) { cIdx in
                                let cell = cIdx < row.count ? row[cIdx] : ""
                                tableCellText(
                                    cell,
                                    size: cellFontSize,
                                    weight: .regular,
                                    color: baseColor,
                                    activeOccurrenceIndex: cellActiveMap.cells["\(rIdx):\(cIdx)"]
                                )
                                .padding(.horizontal, hPad)
                                .padding(.vertical, 9)
                                .frame(width: colWidths[cIdx], alignment: .leading)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .background(rIdx % 2 == 1 ? Color(hex: palette.text).opacity(palette.isDark ? 0.025 : 0.018) : Color.clear)
                    }
                }
            }
            .frame(width: totalWidth, alignment: .leading)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(hex: palette.borderLight), lineWidth: 1)
            )
            .padding(.vertical, 4)
        }
    }

    private static func normalizeHTMLBreaks(_ raw: String) -> String {
        guard raw.contains("<") else { return raw }
        var out = ""
        out.reserveCapacity(raw.count)
        var i = raw.startIndex
        var inInlineCode = false
        while i < raw.endIndex {
            let ch = raw[i]
            if ch == "`" {
                inInlineCode.toggle()
                out.append(ch)
                i = raw.index(after: i)
                continue
            }
            if !inInlineCode && ch == "<" {
                let rem = raw[i...]
                if let match = rem.range(of: #"^<br\s*/?>"#, options: [.regularExpression, .caseInsensitive]) {
                    out.append("\n")
                    i = match.upperBound
                    continue
                }
            }
            out.append(ch)
            i = raw.index(after: i)
        }
        return out
    }

    private func tableCellText(
        _ raw: String,
        size: CGFloat,
        weight: Font.Weight,
        color: Color,
        activeOccurrenceIndex: Int? = nil
    ) -> some View {
        let normalized = Self.normalizeHTMLBreaks(raw)
        let baseAttr = parseInlineAttributedString(
            normalized,
            size: size,
            bold: weight == .semibold || weight == .bold,
            italic: false,
            strike: false,
            baseColor: color
        )
        let attr = Self.applySearchHighlight(
            baseAttr,
            query: searchQuery,
            isDark: palette.isDark,
            activeOccurrenceIndex: activeOccurrenceIndex
        )
        return Text(attr)
            .lineSpacing(max(4, ChineseTypography.lineSpacing(for: size) - 2))
            .tracking(0.15)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func computeTableColumnWidths(
        colCount: Int,
        headers: [String],
        rows: [[String]],
        fontSize: CGFloat
    ) -> [CGFloat] {
        guard colCount > 0 else { return [] }
        let headerFont = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let bodyFont = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        let horizontalPadding: CGFloat = colCount >= 5 ? 24 : 30
        let minColWidth: CGFloat = colCount >= 5 ? 60 : 88

        func maxLineWidth(_ s: String, font: NSFont) -> CGFloat {
            let cleaned = Self.normalizeHTMLBreaks(s)
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "~~", with: "")
                .replacingOccurrences(of: "`", with: "")
            var best: CGFloat = 0
            for line in cleaned.components(separatedBy: "\n") {
                let w = ceil((line as NSString).size(withAttributes: [.font: font]).width)
                if w > best { best = w }
            }
            return best + horizontalPadding
        }

        var widths = [CGFloat](repeating: minColWidth, count: colCount)
        for c in 0..<colCount {
            var maxW = minColWidth
            if c < headers.count {
                maxW = max(maxW, maxLineWidth(headers[c], font: headerFont))
            }
            for row in rows where c < row.count {
                maxW = max(maxW, maxLineWidth(row[c], font: bodyFont))
            }
            let isLongCol = maxW > 260
            widths[c] = ChineseTypography.tableColumnWidth(preferredWidth: maxW, isLongTextColumn: isLongCol, minWidth: minColWidth)
        }
        return widths
    }

    private final class CachedProseBox: NSObject {
        let key: String
        let attributed: AttributedString

        init(key: String, attributed: AttributedString) {
            self.key = key
            self.attributed = attributed
        }
    }

    private static let proseCache: NSCache<NSString, CachedProseBox> = {
        let c = NSCache<NSString, CachedProseBox>()
        c.countLimit = 400
        return c
    }()

    private func proseCacheKey(_ blocks: [MarkdownBlock]) -> String {
        var parts: [String] = []
        parts.reserveCapacity(blocks.count + 4)
        parts.append("\(palette.isDark ? 1 : 0)|\(palette.text)|\(palette.accent)|\(textColorHex ?? "")|\(fontSize)")
        for block in blocks {
            switch block {
            case .heading(_, let level, let content):
                parts.append("h\(level):\(content)")
            case .paragraph(_, let content):
                parts.append("p:\(content)")
            case .taskItem(_, let checked, let content, let indent):
                parts.append("t\(checked ? 1 : 0)_\(indent):\(content)")
            case .listItem(_, let marker, let content, let indent):
                parts.append("l\(marker)_\(indent):\(content)")
            case .quote(_, let lines):
                parts.append("q:\(lines.joined(separator: "\n"))")
            case .divider:
                parts.append("d")
            case .code, .mathBlock, .callout, .details, .table, .image, .media:
                break
            }
        }
        return parts.joined(separator: "\u{1F}")
    }

    private func buildProseAttributedString(_ blocks: [MarkdownBlock], baseColor: Color) -> AttributedString {
        let fullKey = proseCacheKey(blocks)
        let cacheKey = "\(fullKey.count)|\(fullKey.hashValue)" as NSString
        if let cached = Self.proseCache.object(forKey: cacheKey), cached.key == fullKey {
            return cached.attributed
        }

        var combined = AttributedString()
        for (idx, block) in blocks.enumerated() {
            if idx > 0 {
                let prev = blocks[idx - 1]
                var sep = AttributedString("\n\n")
                switch (prev, block) {
                case (_, .heading):
                    sep.font = .system(size: 11)
                case (.listItem, .listItem), (.taskItem, .taskItem), (.listItem, .taskItem), (.taskItem, .listItem):
                    sep.font = .system(size: 2)
                case (.quote, .quote):
                    sep = AttributedString("\n")
                    sep.font = .system(size: fontSize)
                default:
                    sep.font = .system(size: 7)
                }
                combined.append(sep)
            }

            switch block {
            case .heading(_, let level, let content):
                let sizeDelta: CGFloat = level == 1 ? 5.5 : (level == 2 ? 3.5 : (level == 3 ? 2 : 0.5))
                combined.append(parseInlineAttributedString(
                    content,
                    size: fontSize + sizeDelta,
                    bold: true,
                    italic: false,
                    strike: false,
                    baseColor: Color(hex: palette.textStrong)
                ))

            case .paragraph(_, let content):
                combined.append(parseInlineAttributedString(
                    content,
                    size: fontSize,
                    bold: false,
                    italic: false,
                    strike: false,
                    baseColor: baseColor
                ))

            case .taskItem(_, let checked, let content, let indent):
                let pad = String(repeating: "    ", count: indent)
                var box = AttributedString("\(pad)\(checked ? "☑" : "☐")  ")
                box.font = .system(size: fontSize, weight: .medium)
                box.foregroundColor = Color(hex: checked ? palette.accentText : palette.textMuted)
                combined.append(box)
                combined.append(parseInlineAttributedString(
                    content,
                    size: fontSize,
                    bold: false,
                    italic: false,
                    strike: checked,
                    baseColor: checked ? Color(hex: palette.textMuted) : baseColor
                ))

            case .listItem(_, let marker, let content, let indent):
                let pad = String(repeating: "    ", count: indent)
                let displayMarker = (indent > 0 && marker == "•") ? "◦" : marker
                var prefix = AttributedString("\(pad)\(displayMarker)  ")
                prefix.font = .system(size: fontSize, weight: .semibold)
                prefix.foregroundColor = Color(hex: palette.textSec)
                combined.append(prefix)
                combined.append(parseInlineAttributedString(
                    content,
                    size: fontSize,
                    bold: false,
                    italic: false,
                    strike: false,
                    baseColor: baseColor
                ))

            case .quote(_, let lines):
                for (qIdx, qLine) in lines.enumerated() {
                    if qIdx > 0 {
                        combined.append(AttributedString("\n"))
                    }
                    var bar = AttributedString("┃ ")
                    bar.font = .system(size: fontSize, weight: .bold)
                    bar.foregroundColor = Color(hex: palette.accent)
                    combined.append(bar)
                    combined.append(parseInlineAttributedString(
                        qLine,
                        size: fontSize,
                        bold: false,
                        italic: false,
                        strike: false,
                        baseColor: Color(hex: palette.textSec)
                    ))
                }

            case .divider:
                var div = AttributedString("────────────────────────")
                div.font = .system(size: max(10, fontSize - 3))
                div.foregroundColor = Color(hex: palette.divider)
                combined.append(div)

            case .code, .mathBlock, .callout, .details, .table, .image, .media:
                break
            }
        }
        Self.proseCache.setObject(CachedProseBox(key: fullKey, attributed: combined), forKey: cacheKey)
        return combined
    }

    private func inlineText(_ raw: String, size: CGFloat, weight: Font.Weight, color: Color) -> some View {
        let attr = parseInlineAttributedString(
            raw,
            size: size,
            bold: weight == .semibold || weight == .bold,
            italic: false,
            strike: false,
            baseColor: color
        )
        return Text(attr)
            .lineSpacing(7)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func parseInlineAttributedString(
        _ rawInput: String,
        size: CGFloat,
        bold: Bool,
        italic: Bool,
        strike: Bool,
        baseColor: Color
    ) -> AttributedString {
        let raw = Self.normalizeHTMLBreaks(rawInput)
        var result = AttributedString()
        var idx = raw.startIndex
        var buffer = ""

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            var seg = AttributedString(buffer)
            var font = Font.system(size: size, weight: bold ? .semibold : .regular)
            // Avoid synthetic oblique on CJK text (PingFang SC has no true italic face).
            if ChineseTypography.shouldApplyItalic(to: buffer, requestedItalic: italic) {
                font = font.italic()
            }
            seg.font = font
            seg.foregroundColor = bold ? Color(hex: palette.textStrong) : baseColor
            if strike { seg.strikethroughStyle = .single }
            result.append(seg)
            buffer.removeAll(keepingCapacity: true)
        }

        while idx < raw.endIndex {
            let ch = raw[idx]

            // Escaped character
            if ch == "\\", let next = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex), next < raw.endIndex {
                buffer.append(raw[next])
                idx = raw.index(after: next)
                continue
            }

            // Inline code `...`
            if ch == "`" {
                let afterOpen = raw.index(after: idx)
                if let closeIdx = raw[afterOpen...].firstIndex(of: "`"), closeIdx > afterOpen {
                    flushBuffer()
                    var codeSeg = AttributedString(String(raw[afterOpen..<closeIdx]))
                    codeSeg.font = .system(size: ChineseTypography.inlineCodeFontSize(for: size), design: .monospaced)
                    // Calm neutral ink keeps blue strictly reserved for clickable links.
                    codeSeg.foregroundColor = Color(hex: palette.isDark ? "#CBD5E1" : "#475467")
                    codeSeg.backgroundColor = Color(hex: palette.text).opacity(palette.isDark ? 0.10 : 0.04)
                    result.append(codeSeg)
                    idx = raw.index(after: closeIdx)
                    continue
                }
            }

            // Inline image ![alt](url) -> clean clickable link without stray '!'
            if ch == "!",
               let nextIdx = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
               nextIdx < raw.endIndex,
               raw[nextIdx] == "[" {
                let afterOpen = raw.index(after: nextIdx)
                if let closeBracket = raw[afterOpen...].firstIndex(of: "]"),
                   raw.index(after: closeBracket) < raw.endIndex,
                   raw[raw.index(after: closeBracket)] == "(" {
                    let urlStart = raw.index(after: raw.index(after: closeBracket))
                    if let closeParen = raw[urlStart...].firstIndex(of: ")") {
                        let alt = String(raw[afterOpen..<closeBracket]).trimmingCharacters(in: .whitespaces)
                        let urlStr = String(raw[urlStart..<closeParen]).trimmingCharacters(in: .whitespaces)
                        if let url = URL(string: urlStr) {
                            flushBuffer()
                            let label = alt.isEmpty ? "查看图片" : "图片: \(alt)"
                            var imgLink = AttributedString(label)
                            imgLink.font = .system(size: size, weight: bold ? .semibold : .regular)
                            imgLink.foregroundColor = Color(hex: palette.accent)
                            imgLink.link = url
                            result.append(imgLink)
                            idx = raw.index(after: closeParen)
                            continue
                        }
                    }
                }
            }

            // Footnote reference [^id]
            if ch == "[",
               let nextIdx = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
               nextIdx < raw.endIndex,
               raw[nextIdx] == "^" {
                let idStart = raw.index(after: nextIdx)
                if let closeBracket = raw[idStart...].firstIndex(of: "]"),
                   closeBracket > idStart {
                    let afterClose = raw.index(after: closeBracket)
                    // Make sure it's not a definition `[^id]:`
                    if afterClose == raw.endIndex || raw[afterClose] != ":" {
                        let fid = String(raw[idStart..<closeBracket]).trimmingCharacters(in: .whitespaces)
                        if !fid.isEmpty, !fid.contains(" ") {
                            flushBuffer()
                            var fnSeg = AttributedString("[\(fid)]")
                            fnSeg.font = .system(size: max(10, size - 2.5), weight: .semibold, design: .monospaced)
                            fnSeg.foregroundColor = Color(hex: palette.accentText)
                            if let encoded = fid.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed),
                               let url = URL(string: "mdfootnote://\(encoded)") {
                                fnSeg.link = url
                            }
                            result.append(fnSeg)
                            idx = afterClose
                            continue
                        }
                    }
                }
            }

            // Inline LaTeX \( ... \)
            if ch == "\\",
               let nextIdx = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
               nextIdx < raw.endIndex,
               raw[nextIdx] == "(" {
                let mathStart = raw.index(after: nextIdx)
                if let closeRange = raw[mathStart...].range(of: "\\)"),
                   closeRange.lowerBound > mathStart {
                    let rawLatex = String(raw[mathStart..<closeRange.lowerBound])
                    let formatted = InlineLaTeXFormatter.formatInline(rawLatex)
                    flushBuffer()
                    var mathSeg = AttributedString(formatted)
                    mathSeg.font = Font.system(size: size, design: .serif).italic()
                    mathSeg.foregroundColor = Color(hex: palette.textStrong)
                    result.append(mathSeg)
                    idx = closeRange.upperBound
                    continue
                }
            }

            // Inline LaTeX $...$ (avoid currency like "$100" by requiring closing '$' without leading/trailing space)
            if ch == "$" {
                let afterOpen = raw.index(after: idx)
                if afterOpen < raw.endIndex,
                   raw[afterOpen] != "$",
                   raw[afterOpen] != " ",
                   let closeIdx = raw[afterOpen...].firstIndex(of: "$"),
                   closeIdx > afterOpen {
                    let beforeClose = raw.index(before: closeIdx)
                    if raw[beforeClose] != " " && raw[beforeClose] != "\\" {
                        let rawLatex = String(raw[afterOpen..<closeIdx])
                        if !rawLatex.contains("\n") {
                            let formatted = InlineLaTeXFormatter.formatInline(rawLatex)
                            flushBuffer()
                            var mathSeg = AttributedString(formatted)
                            mathSeg.font = Font.system(size: size, design: .serif).italic()
                            mathSeg.foregroundColor = Color(hex: palette.textStrong)
                            result.append(mathSeg)
                            idx = raw.index(after: closeIdx)
                            continue
                        }
                    }
                }
            }

            // Bare http(s) URL
            if let urlRange = markdownBareURLRange(in: raw, from: idx) {
                let urlStr = String(raw[urlRange])
                if let url = URL(string: urlStr) {
                    flushBuffer()
                    var linkSeg = AttributedString(urlStr)
                    var font = Font.system(size: size, weight: bold ? .semibold : .regular)
                    if italic { font = font.italic() }
                    linkSeg.font = font
                    linkSeg.foregroundColor = Color(hex: palette.accent)
                    linkSeg.link = url
                    result.append(linkSeg)
                    idx = urlRange.upperBound
                    continue
                }
            }

            // Link [title](url)
            if ch == "[" {
                let afterOpen = raw.index(after: idx)
                if let closeBracket = raw[afterOpen...].firstIndex(of: "]"),
                   raw.index(after: closeBracket) < raw.endIndex,
                   raw[raw.index(after: closeBracket)] == "(" {
                    let urlStart = raw.index(after: raw.index(after: closeBracket))
                    if let closeParen = raw[urlStart...].firstIndex(of: ")") {
                        let title = String(raw[afterOpen..<closeBracket])
                        let urlStr = String(raw[urlStart..<closeParen]).trimmingCharacters(in: .whitespaces)
                        if let url = URL(string: urlStr), !title.isEmpty {
                            flushBuffer()
                            var linkSeg = parseInlineAttributedString(
                                title,
                                size: size,
                                bold: bold,
                                italic: italic,
                                strike: strike,
                                baseColor: Color(hex: palette.accent)
                            )
                            linkSeg.link = url
                            result.append(linkSeg)
                            idx = raw.index(after: closeParen)
                            continue
                        }
                    }
                }
            }

            // Bold **...** or __...__
            if (ch == "*" || ch == "_"),
               let second = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
               second < raw.endIndex,
               raw[second] == ch {
                let delim = String([ch, ch])
                let afterOpen = raw.index(after: second)
                if afterOpen < raw.endIndex,
                   let closeRange = raw[afterOpen...].range(of: delim),
                   closeRange.lowerBound > afterOpen {
                    flushBuffer()
                    let inner = String(raw[afterOpen..<closeRange.lowerBound])
                    result.append(parseInlineAttributedString(
                        inner,
                        size: size,
                        bold: true,
                        italic: italic,
                        strike: strike,
                        baseColor: baseColor
                    ))
                    idx = closeRange.upperBound
                    continue
                }
            }

            // Strikethrough ~~...~~
            if ch == "~",
               let second = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
               second < raw.endIndex,
               raw[second] == "~" {
                let afterOpen = raw.index(after: second)
                if afterOpen < raw.endIndex,
                   let closeRange = raw[afterOpen...].range(of: "~~"),
                   closeRange.lowerBound > afterOpen {
                    flushBuffer()
                    let inner = String(raw[afterOpen..<closeRange.lowerBound])
                    result.append(parseInlineAttributedString(
                        inner,
                        size: size,
                        bold: bold,
                        italic: italic,
                        strike: true,
                        baseColor: baseColor
                    ))
                    idx = closeRange.upperBound
                    continue
                }
            }

            // Italic *...* (single asterisk without leading space)
            if ch == "*" {
                let afterOpen = raw.index(after: idx)
                if afterOpen < raw.endIndex,
                   raw[afterOpen] != " ",
                   raw[afterOpen] != "*",
                   let closeIdx = raw[afterOpen...].firstIndex(of: "*"),
                   closeIdx > afterOpen {
                    flushBuffer()
                    let inner = String(raw[afterOpen..<closeIdx])
                    result.append(parseInlineAttributedString(
                        inner,
                        size: size,
                        bold: bold,
                        italic: true,
                        strike: strike,
                        baseColor: baseColor
                    ))
                    idx = raw.index(after: closeIdx)
                    continue
                }
            }

            buffer.append(ch)
            idx = raw.index(after: idx)
        }

        flushBuffer()
        return result
    }

    static func applySearchHighlight(
        _ attr: AttributedString,
        query rawQuery: String,
        isDark: Bool,
        activeOccurrenceIndex: Int? = nil
    ) -> AttributedString {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return attr }
        let plain = String(attr.characters)
        guard !plain.isEmpty else { return attr }

        var out = attr
        let normalBg = Color(hex: isDark ? "#CA8A04" : "#FDE047").opacity(isDark ? 0.36 : 0.45)
        let activeBg = Color(hex: isDark ? "#EA580C" : "#F97316")
        var searchStart = plain.startIndex
        var matchIndex = 0
        while searchStart < plain.endIndex,
              let range = plain.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<plain.endIndex) {
            if let attrStart = AttributedString.Index(range.lowerBound, within: out),
               let attrEnd = AttributedString.Index(range.upperBound, within: out),
               attrStart < attrEnd {
                if matchIndex == activeOccurrenceIndex {
                    out[attrStart..<attrEnd].backgroundColor = activeBg
                    out[attrStart..<attrEnd].foregroundColor = .white
                } else {
                    out[attrStart..<attrEnd].backgroundColor = normalBg
                }
            }
            matchIndex += 1
            searchStart = range.upperBound
        }
        return out
    }

    @ViewBuilder
    private func activeAnchorReader(activeInSegment: Int?, inText text: String) -> some View {
        if let msgId = messageId,
           let globalOcc = activeOccurrenceIndex,
           let localOcc = activeInSegment {
            let frac = Self.occurrenceFraction(of: searchQuery, in: text, occurrenceIndex: localOcc) ?? 0.5
            GeometryReader { geo in
                let frame = geo.frame(in: .named("AI_CHAT_VSTACK"))
                Color.clear.preference(
                    key: ActiveFindMatchYPreferenceKey.self,
                    value: ActiveFindMatchAnchor(
                        messageId: msgId,
                        occurrenceIndex: globalOcc,
                        y: frame.minY + frame.height * frac
                    )
                )
            }
        }
    }

    static func occurrenceFraction(of rawQuery: String, in text: String, occurrenceIndex: Int) -> CGFloat? {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !text.isEmpty, occurrenceIndex >= 0 else { return nil }
        var searchStart = text.startIndex
        var idx = 0
        while searchStart < text.endIndex,
              let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<text.endIndex) {
            if idx == occurrenceIndex {
                let offset = text.distance(from: text.startIndex, to: range.lowerBound)
                let total = max(1, text.count)
                return CGFloat(offset) / CGFloat(total)
            }
            idx += 1
            searchStart = range.upperBound
        }
        return nil
    }

    // MARK: - Block Parser (delegated to WorkspaceManagerCore.MarkdownParser)

    static func parseBlocks(_ raw: String) -> [MarkdownBlock] {
        MarkdownParser.parseBlocks(raw)
    }
}
