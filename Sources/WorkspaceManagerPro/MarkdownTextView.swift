import AppKit
import SwiftUI
import WorkspaceManagerCore

// MarkdownBlock is provided by WorkspaceManagerCore.

private enum MarkdownRenderSegment: Identifiable {
    case prose(id: Int, blocks: [MarkdownBlock])
    case code(id: Int, language: String, code: String)
    case mathBlock(id: Int, latex: String)
    case callout(id: Int, kind: CalloutKind, title: String?, lines: [String])
    case details(id: Int, summary: String, body: String)
    case table(id: Int, headers: [String], rows: [[String]])
    case image(id: Int, alt: String, url: String)
    case media(id: Int, media: ParsedMediaLink)

    var id: Int {
        switch self {
        case .prose(let id, _),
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

private final class MarkdownInteractionState: ObservableObject {
    @Published var activeFootnoteId: String? = nil
}

struct MarkdownTextView: View {
    let text: String
    let palette: ThemePalette
    var fontSize: CGFloat = 14
    var textColorHex: String? = nil

    @StateObject private var interaction = MarkdownInteractionState()

    var body: some View {
        let parsed = MarkdownParser.parseDocument(text)
        let segments = Self.groupSegments(parsed.blocks)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(segments) { seg in
                renderSegment(seg)
            }

            if !parsed.footnotes.isEmpty {
                footnotesSection(parsed.footnotes)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "mdfootnote", let fid = url.host ?? url.path.split(separator: "/").last.map(String.init) {
                let decoded = fid.removingPercentEncoding ?? fid
                withAnimation(.easeInOut(duration: 0.15)) {
                    interaction.activeFootnoteId = (interaction.activeFootnoteId == decoded) ? nil : decoded
                }
                return .handled
            }
            if let media = MediaLinkParser.parse(urlString: url.absoluteString) {
                MediaPlayerPanelController.shared.play(media: media)
                return .handled
            }
            if url.scheme == "http" || url.scheme == "https" {
                NSWorkspace.shared.open(url)
                return .handled
            }
            return .systemAction
        })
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

        func flushProse() {
            guard let first = proseBuffer.first else { return }
            segments.append(.prose(id: first.id, blocks: proseBuffer))
            proseBuffer.removeAll(keepingCapacity: true)
        }

        for b in blocks {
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
            case .heading, .quote, .taskItem, .listItem, .divider, .paragraph:
                proseBuffer.append(b)
            }
        }
        flushProse()
        return segments
    }

    @ViewBuilder
    private func renderSegment(_ segment: MarkdownRenderSegment) -> some View {
        let baseColor = Color(hex: textColorHex ?? palette.text)
        switch segment {
        case .prose(_, let blocks):
            let combined = buildProseAttributedString(blocks, baseColor: baseColor)
            Text(combined)
                .lineSpacing(7)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .code(_, let lang, let code):
            if lang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "mermaid" {
                MermaidDiagramCardView(code: code, palette: palette, fontSize: fontSize)
            } else {
                CodeBlockCardView(language: lang, code: code, palette: palette, fontSize: fontSize)
            }

        case .mathBlock(_, let latex):
            MathBlockCardView(latex: latex, palette: palette, fontSize: fontSize)

        case .callout(_, let kind, let title, let lines):
            CalloutBlockView(kind: kind, title: title, lines: lines, palette: palette, fontSize: fontSize)

        case .details(_, let summary, let body):
            CollapsibleMarkdownBlockView(summary: summary, bodyMarkdown: body, palette: palette, fontSize: fontSize)

        case .table(_, let headers, let rows):
            renderTable(headers: headers, rows: rows, baseColor: baseColor)

        case .image(_, let alt, let url):
            MarkdownImageBlockView(alt: alt, url: url, palette: palette, fontSize: fontSize)

        case .media(_, let media):
            MediaPreviewCardView(media: media, palette: palette, fontSize: fontSize)
        }
    }

    private func renderTable(headers: [String], rows: [[String]], baseColor: Color) -> some View {
        let colCount = max(headers.count, rows.map(\.count).max() ?? 0)
        let cellFontSize = max(11.5, fontSize - 1)
        let colWidths = computeTableColumnWidths(
            colCount: colCount,
            headers: headers,
            rows: rows,
            fontSize: cellFontSize
        )
        let totalWidth = colWidths.reduce(0, +)

        return ScrollView(.horizontal, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                if colCount > 0 {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(0..<colCount, id: \.self) { cIdx in
                            let h = cIdx < headers.count ? headers[cIdx] : ""
                            tableCellText(
                                h,
                                size: cellFontSize,
                                weight: .semibold,
                                color: Color(hex: palette.textStrong)
                            )
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(width: colWidths[cIdx], alignment: .leading)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .background(Color(hex: palette.text).opacity(0.04))

                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                        Rectangle()
                            .fill(Color(hex: palette.divider))
                            .frame(width: totalWidth, height: 1)
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(0..<colCount, id: \.self) { cIdx in
                                let cell = cIdx < row.count ? row[cIdx] : ""
                                tableCellText(
                                    cell,
                                    size: cellFontSize,
                                    weight: .regular,
                                    color: baseColor
                                )
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .frame(width: colWidths[cIdx], alignment: .leading)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .background(rIdx % 2 == 1 ? Color(hex: palette.text).opacity(0.025) : Color.clear)
                    }
                }
            }
            .frame(width: totalWidth, alignment: .leading)
            .overlay(
                GeometryReader { geo in
                    Path { path in
                        var x: CGFloat = 0
                        for cIdx in 0..<max(0, colWidths.count - 1) {
                            x += colWidths[cIdx]
                            path.move(to: CGPoint(x: x, y: 0))
                            path.addLine(to: CGPoint(x: x, y: geo.size.height))
                        }
                    }
                    .stroke(Color(hex: palette.divider), lineWidth: 1)
                }
                .allowsHitTesting(false)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(hex: palette.borderLight), lineWidth: 1)
            )
            .padding(.vertical, 2)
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

    private func tableCellText(_ raw: String, size: CGFloat, weight: Font.Weight, color: Color) -> some View {
        let normalized = Self.normalizeHTMLBreaks(raw)
        let attr = parseInlineAttributedString(
            normalized,
            size: size,
            bold: weight == .semibold || weight == .bold,
            italic: false,
            strike: false,
            baseColor: color
        )
        return Text(attr)
            .lineSpacing(4)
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
        let horizontalPadding: CGFloat = 26
        let minColWidth: CGFloat = 72
        let maxColWidth: CGFloat
        switch colCount {
        case 1...2: maxColWidth = 380
        case 3: maxColWidth = 280
        case 4: maxColWidth = 250
        default: maxColWidth = 240
        }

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
            widths[c] = min(maxColWidth, maxW)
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
            if italic { font = font.italic() }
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
                    codeSeg.font = .system(size: max(11, size - 1), design: .monospaced)
                    codeSeg.foregroundColor = Color(hex: palette.accentText)
                    codeSeg.backgroundColor = Color(hex: palette.bgCard)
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

    // MARK: - Block Parser (delegated to WorkspaceManagerCore.MarkdownParser)

    fileprivate static func parseBlocks(_ raw: String) -> [MarkdownBlock] {
        MarkdownParser.parseBlocks(raw)
    }
}

enum MarkdownClipboardHelper {
    static func copyMarkdown(_ markdown: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
    }

    static func copyRichText(_ markdown: String, fontSize: CGFloat = 14) {
        let attr = buildNSAttributedString(markdown, fontSize: fontSize)
        let pb = NSPasteboard.general
        pb.clearContents()
        if let rtf = try? attr.data(
            from: NSRange(location: 0, length: attr.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        ) {
            pb.setData(rtf, forType: .rtf)
        }
        pb.setString(attr.string, forType: .string)
    }

    private static func buildNSAttributedString(_ raw: String, fontSize: CGFloat) -> NSAttributedString {
        let blocks = MarkdownTextView.parseBlocks(raw)
        let out = NSMutableAttributedString()
        let baseColor = NSColor(srgbRed: 0.12, green: 0.14, blue: 0.16, alpha: 1.0)
        let mutedColor = NSColor(srgbRed: 0.42, green: 0.46, blue: 0.50, alpha: 1.0)
        let codeBg = NSColor(srgbRed: 0.95, green: 0.96, blue: 0.97, alpha: 1.0)
        let linkColor = NSColor(srgbRed: 0.04, green: 0.41, blue: 0.85, alpha: 1.0)

        for (idx, b) in blocks.enumerated() {
            if idx > 0 {
                out.append(NSAttributedString(string: "\n\n"))
            }
            switch b {
            case .heading(_, let level, let title):
                let delta: CGFloat = level == 1 ? 5 : (level == 2 ? 3 : 1.5)
                out.append(inlineNS(title, size: fontSize + delta, bold: true, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .paragraph(_, let text):
                out.append(inlineNS(text, size: fontSize, bold: false, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .taskItem(_, let checked, let text, let indent):
                let pad = String(repeating: "  ", count: indent)
                out.append(NSAttributedString(string: "\(pad)\(checked ? "☑" : "☐") ", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
                    .foregroundColor: mutedColor
                ]))
                out.append(inlineNS(text, size: fontSize, bold: false, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .listItem(_, let marker, let text, let indent):
                let pad = String(repeating: "  ", count: indent)
                out.append(NSAttributedString(string: "\(pad)\(marker) ", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
                    .foregroundColor: mutedColor
                ]))
                out.append(inlineNS(text, size: fontSize, bold: false, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .callout(_, let kind, let title, let lines):
                let head = "[\(title ?? kind.defaultTitle)] "
                out.append(NSAttributedString(string: head, attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                    .foregroundColor: linkColor
                ]))
                out.append(inlineNS(lines.joined(separator: "\n"), size: fontSize, bold: false, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .details(_, let summary, let body):
                out.append(NSAttributedString(string: "\(summary)\n", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                    .foregroundColor: baseColor
                ]))
                out.append(inlineNS(body, size: fontSize, bold: false, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .mathBlock(_, let latex):
                out.append(NSAttributedString(string: latex, attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: max(11.5, fontSize - 1), weight: .regular),
                    .foregroundColor: baseColor,
                    .backgroundColor: codeBg
                ]))
            case .quote(_, let lines):
                out.append(inlineNS(lines.joined(separator: "\n"), size: fontSize, bold: false, color: mutedColor, codeBg: codeBg, linkColor: linkColor))
            case .code(_, _, let code):
                out.append(NSAttributedString(string: code, attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: max(11.5, fontSize - 1), weight: .regular),
                    .foregroundColor: baseColor,
                    .backgroundColor: codeBg
                ]))
            case .table(_, let headers, let rows):
                let allRows = [headers] + rows
                let cleanCell: (String) -> String = { cell in
                    cell.replacingOccurrences(of: #"<br\s*/?>"#, with: " ", options: [.regularExpression, .caseInsensitive])
                }
                let text = allRows.map { $0.map(cleanCell).joined(separator: "\t") }.joined(separator: "\n")
                out.append(NSAttributedString(string: text, attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize),
                    .foregroundColor: baseColor
                ]))
            case .image(_, let alt, let url):
                let label = alt.isEmpty ? url : "\(alt) (\(url))"
                out.append(NSAttributedString(string: label, attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize),
                    .foregroundColor: linkColor
                ]))
            case .media(_, let media):
                out.append(NSAttributedString(string: "\(media.title) (\(media.originalURL))", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize),
                    .foregroundColor: linkColor
                ]))
            case .divider:
                out.append(NSAttributedString(string: "---", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize),
                    .foregroundColor: mutedColor
                ]))
            }
        }
        return out
    }

    private static func inlineNS(
        _ raw: String,
        size: CGFloat,
        bold: Bool,
        color: NSColor,
        codeBg: NSColor,
        linkColor: NSColor
    ) -> NSAttributedString {
        let out = NSMutableAttributedString()
        var idx = raw.startIndex
        var buf = ""

        func flush() {
            guard !buf.isEmpty else { return }
            let font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
            out.append(NSAttributedString(string: buf, attributes: [.font: font, .foregroundColor: color]))
            buf.removeAll(keepingCapacity: true)
        }

        while idx < raw.endIndex {
            let ch = raw[idx]
            if ch == "`" {
                let after = raw.index(after: idx)
                if let close = raw[after...].firstIndex(of: "`"), close > after {
                    flush()
                    let code = String(raw[after..<close])
                    out.append(NSAttributedString(string: code, attributes: [
                        .font: NSFont.monospacedSystemFont(ofSize: max(11, size - 1), weight: .regular),
                        .foregroundColor: color,
                        .backgroundColor: codeBg
                    ]))
                    idx = raw.index(after: close)
                    continue
                }
            }
            if let urlRange = markdownBareURLRange(in: raw, from: idx), let url = URL(string: String(raw[urlRange])) {
                flush()
                let font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
                out.append(NSAttributedString(string: String(raw[urlRange]), attributes: [
                    .font: font,
                    .foregroundColor: linkColor,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .link: url
                ]))
                idx = urlRange.upperBound
                continue
            }
            if ch == "[", let closeB = raw[raw.index(after: idx)...].firstIndex(of: "]") {
                let afterB = raw.index(after: closeB)
                if afterB < raw.endIndex, raw[afterB] == "(",
                   let closeP = raw[raw.index(after: afterB)...].firstIndex(of: ")") {
                    let title = String(raw[raw.index(after: idx)..<closeB])
                    let urlStr = String(raw[raw.index(after: afterB)..<closeP]).trimmingCharacters(in: .whitespaces)
                    if let url = URL(string: urlStr), !title.isEmpty {
                        flush()
                        out.append(NSAttributedString(string: title, attributes: [
                            .font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular),
                            .foregroundColor: linkColor,
                            .link: url
                        ]))
                        idx = raw.index(after: closeP)
                        continue
                    }
                }
            }
            if (ch == "*" || ch == "_"),
               let second = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
               second < raw.endIndex, raw[second] == ch {
                let delim = String([ch, ch])
                let after = raw.index(after: second)
                if after < raw.endIndex, let close = raw[after...].range(of: delim), close.lowerBound > after {
                    flush()
                    let inner = String(raw[after..<close.lowerBound])
                    out.append(inlineNS(inner, size: size, bold: true, color: color, codeBg: codeBg, linkColor: linkColor))
                    idx = close.upperBound
                    continue
                }
            }
            buf.append(ch)
            idx = raw.index(after: idx)
        }
        flush()
        return out
    }
}

private func markdownBareURLRange(in raw: String, from idx: String.Index) -> Range<String.Index>? {
        let rest = raw[idx...]
        guard rest.hasPrefix("https://") || rest.hasPrefix("http://") else { return nil }
        var end = idx
        while end < raw.endIndex {
            let ch = raw[end]
            if ch.isWhitespace || "<>\"'，。；、）)】".contains(ch) { break }
            end = raw.index(after: end)
        }
        while end > idx {
            let prev = raw.index(before: end)
            if ".,;:!?".contains(raw[prev]) {
                end = prev
            } else {
                break
            }
        }
        guard end > idx else { return nil }
        let urlStr = String(raw[idx..<end])
        guard let url = URL(string: urlStr), url.host != nil else { return nil }
        return idx..<end
}

private final class CopyFeedbackState: ObservableObject {
    @Published var copied: Bool = false
}

struct CopyActionButton: View {
    let title: String
    let copiedTitle: String
    let icon: String
    let palette: ThemePalette
    var fontSize: CGFloat = 11
    let action: () -> Void

    @StateObject private var local = CopyFeedbackState()

    var body: some View {
        Button {
            action()
            local.copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                local.copied = false
            }
        } label: {
            Label(local.copied ? copiedTitle : title, systemImage: local.copied ? "checkmark" : icon)
                .font(.system(size: fontSize, weight: local.copied ? .semibold : .regular))
                .foregroundColor(Color(hex: local.copied ? palette.accentText : palette.textSec))
        }
        .buttonStyle(.plain)
    }
}

private final class CodeBlockLocalState: ObservableObject {
    @Published var wrapLines: Bool = false
}

private struct CodeBlockCardView: View {
    let language: String
    let code: String
    let palette: ThemePalette
    let fontSize: CGFloat

    @StateObject private var local = CodeBlockLocalState()

    var body: some View {
        let highlighted = CodeSyntaxHighlighter.highlight(
            code,
            language: language,
            fontSize: max(11.5, fontSize - 1.5),
            isDark: palette.isDark
        )
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(language.isEmpty ? "code" : language)
                    .font(.system(size: max(10.5, fontSize - 3), weight: .medium, design: .monospaced))
                    .foregroundColor(Color(hex: palette.textMuted))
                Spacer()
                Button {
                    local.wrapLines.toggle()
                } label: {
                    Label(local.wrapLines ? "不换行" : "换行", systemImage: "arrow.turn.down.left")
                        .font(.system(size: max(10.5, fontSize - 3)))
                        .foregroundColor(Color(hex: local.wrapLines ? palette.accentText : palette.textSec))
                }
                .buttonStyle(.plain)
                .help("切换代码自动换行与横向滚动")

                CopyActionButton(
                    title: "复制",
                    copiedTitle: "已复制",
                    icon: "doc.on.doc",
                    palette: palette,
                    fontSize: max(10.5, fontSize - 3)
                ) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(hex: palette.bgCard))

            Rectangle()
                .fill(Color(hex: palette.divider))
                .frame(height: 1)

            if local.wrapLines {
                Text(highlighted)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(highlighted)
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(Color(hex: palette.isDark ? "#161B22" : "#F6F8FA"))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: palette.borderLight), lineWidth: 1))
        .cornerRadius(7)
    }
}
