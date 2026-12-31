import Foundation

// MARK: - Callout Kinds

public enum CalloutKind: String, Equatable {
    case note = "NOTE"
    case tip = "TIP"
    case important = "IMPORTANT"
    case warning = "WARNING"
    case caution = "CAUTION"

    public var defaultTitle: String {
        switch self {
        case .note: return "说明"
        case .tip: return "提示"
        case .important: return "重要"
        case .warning: return "警告"
        case .caution: return "注意"
        }
    }

    public var icon: String {
        switch self {
        case .note: return "info.circle.fill"
        case .tip: return "lightbulb.fill"
        case .important: return "exclamationmark.bubble.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .caution: return "xmark.octagon.fill"
        }
    }

    public func accentHex(isDark: Bool) -> String {
        switch self {
        case .note: return isDark ? "#58A6FF" : "#0969DA"
        case .tip: return isDark ? "#3FB950" : "#1A7F37"
        case .important: return isDark ? "#A371F7" : "#8250DF"
        case .warning: return isDark ? "#D29922" : "#9A6700"
        case .caution: return isDark ? "#F85149" : "#CF222E"
        }
    }
}

// MARK: - Streaming Media Link Parser

public enum MediaProvider: String, Equatable, Hashable {
    case youtube = "YouTube"
    case bilibili = "Bilibili"
}

public struct ParsedMediaLink: Equatable, Hashable {
    public let provider: MediaProvider
    public let videoId: String
    public let originalURL: String
    public let title: String

    public init(provider: MediaProvider, videoId: String, originalURL: String, title: String) {
        self.provider = provider
        self.videoId = videoId
        self.originalURL = originalURL
        self.title = title
    }

    public var thumbnailURL: String? {
        switch provider {
        case .youtube:
            return "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
        case .bilibili:
            return nil
        }
    }

    public var embedURL: String {
        switch provider {
        case .youtube:
            return "https://www.youtube.com/embed/\(videoId)?autoplay=1&playsinline=1&rel=0"
        case .bilibili:
            return "https://player.bilibili.com/player.html?bvid=\(videoId)&high_quality=1&autoplay=1"
        }
    }
}

public enum MediaLinkParser {
    public static func parse(urlString: String, title: String? = nil) -> ParsedMediaLink? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let host = url.host?.lowercased() else { return nil }

        // YouTube
        if host.contains("youtube.com") || host == "youtu.be" {
            var vid: String?
            if host == "youtu.be" {
                vid = url.pathComponents.dropFirst().first
            } else if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                      let v = comps.queryItems?.first(where: { $0.name == "v" })?.value {
                vid = v
            } else {
                let parts = url.pathComponents
                if let idx = parts.firstIndex(where: { $0 == "shorts" || $0 == "embed" }), idx + 1 < parts.count {
                    vid = parts[idx + 1]
                }
            }
            if let vid = vid, !vid.isEmpty {
                return ParsedMediaLink(
                    provider: .youtube,
                    videoId: vid,
                    originalURL: trimmed,
                    title: (title?.isEmpty == false) ? title! : "YouTube 视频 (\(vid))"
                )
            }
        }

        // Bilibili
        if host.contains("bilibili.com") {
            let parts = url.pathComponents
            if let bvid = parts.first(where: { $0.hasPrefix("BV") && $0.count >= 10 }) {
                return ParsedMediaLink(
                    provider: .bilibili,
                    videoId: bvid,
                    originalURL: trimmed,
                    title: (title?.isEmpty == false) ? title! : "Bilibili 视频 (\(bvid))"
                )
            }
        }

        return nil
    }

    public static func extractAll(from text: String) -> [ParsedMediaLink] {
        var results: [ParsedMediaLink] = []
        var seenIds = Set<String>()

        func appendUnique(_ media: ParsedMediaLink?) {
            guard let m = media else { return }
            let key = "\(m.provider)-\(m.videoId)"
            if !seenIds.contains(key) {
                seenIds.insert(key)
                results.append(m)
            }
        }

        if let linkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\((https?://[^)\s]+)\)"#) {
            let ns = text as NSString
            let matches = linkRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                if m.numberOfRanges >= 3 {
                    let title = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                    let urlStr = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
                    appendUnique(parse(urlString: urlStr, title: title))
                }
            }
        }

        if let urlRegex = try? NSRegularExpression(pattern: #"https?://[^\s\)\]>\"']+"#) {
            let ns = text as NSString
            let matches = urlRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let urlStr = ns.substring(with: m.range).trimmingCharacters(in: CharacterSet(charactersIn: ".,;!?"))
                appendUnique(parse(urlString: urlStr))
            }
        }

        return results
    }
}

// MARK: - Inline LaTeX Formatter

public enum InlineLaTeXFormatter {
    private static let replacements: [(String, String)] = [
        ("\\Leftrightarrow", "⇔"), ("\\Rightarrow", "⇒"), ("\\Leftarrow", "⇐"),
        ("\\leftrightarrow", "↔"), ("\\rightarrow", "→"), ("\\leftarrow", "←"),
        ("\\to", "→"), ("\\approx", "≈"), ("\\equiv", "≡"), ("\\neq", "≠"),
        ("\\ne", "≠"), ("\\leq", "≤"), ("\\le", "≤"), ("\\geq", "≥"), ("\\ge", "≥"),
        ("\\times", "×"), ("\\cdot", "·"), ("\\pm", "±"), ("\\mp", "∓"), ("\\div", "÷"),
        ("\\infty", "∞"), ("\\partial", "∂"), ("\\nabla", "∇"),
        ("\\sum", "∑"), ("\\prod", "∏"), ("\\int", "∫"),
        ("\\forall", "∀"), ("\\exists", "∃"), ("\\notin", "∉"), ("\\in", "∈"),
        ("\\subseteq", "⊆"), ("\\subset", "⊂"), ("\\supseteq", "⊇"), ("\\supset", "⊃"),
        ("\\cup", "∪"), ("\\cap", "∩"), ("\\emptyset", "∅"),
        ("\\Delta", "Δ"), ("\\Sigma", "Σ"), ("\\Omega", "Ω"), ("\\Theta", "Θ"),
        ("\\Lambda", "Λ"), ("\\Phi", "Φ"), ("\\Psi", "Ψ"), ("\\Gamma", "Γ"),
        ("\\alpha", "α"), ("\\beta", "β"), ("\\gamma", "γ"), ("\\delta", "δ"),
        ("\\epsilon", "ε"), ("\\varepsilon", "ε"), ("\\zeta", "ζ"), ("\\eta", "η"),
        ("\\theta", "θ"), ("\\iota", "ι"), ("\\kappa", "κ"), ("\\lambda", "λ"),
        ("\\mu", "μ"), ("\\nu", "ν"), ("\\xi", "ξ"), ("\\pi", "π"),
        ("\\rho", "ρ"), ("\\sigma", "σ"), ("\\tau", "τ"), ("\\phi", "φ"),
        ("\\chi", "χ"), ("\\psi", "ψ"), ("\\omega", "ω"),
        ("\\log", "log"), ("\\ln", "ln"), ("\\sin", "sin"), ("\\cos", "cos"), ("\\tan", "tan"),
        ("\\max", "max"), ("\\min", "min"), ("\\lim", "lim"),
        ("\\quad", " "), ("\\,", " "), ("\\;", " "), ("\\!", "")
    ]

    private static let superscripts: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
        "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
        "+": "⁺", "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾",
        "n": "ⁿ", "i": "ⁱ"
    ]

    private static let subscripts: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄",
        "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
        "+": "₊", "-": "₋", "=": "₌", "(": "₍", ")": "₎",
        "i": "ᵢ", "j": "ⱼ", "k": "ₖ", "n": "ₙ", "x": "ₓ"
    ]

    public static func formatInline(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for (cmd, sym) in replacements {
            s = s.replacingOccurrences(of: cmd, with: sym)
        }
        while let r = s.range(of: #"\\frac\{([^{}]+)\}\{([^{}]+)\}"#, options: .regularExpression) {
            let sub = String(s[r])
            if let firstOpen = sub.firstIndex(of: "{"),
               let firstClose = sub[firstOpen...].firstIndex(of: "}"),
               let secondOpen = sub[firstClose...].firstIndex(of: "{"),
               let secondClose = sub[secondOpen...].firstIndex(of: "}") {
                let num = String(sub[sub.index(after: firstOpen)..<firstClose])
                let den = String(sub[sub.index(after: secondOpen)..<secondClose])
                s.replaceSubrange(r, with: "(\(num))/(\(den))")
            } else {
                break
            }
        }
        while let r = s.range(of: #"\\sqrt\{([^{}]+)\}"#, options: .regularExpression) {
            let sub = String(s[r])
            if let open = sub.firstIndex(of: "{"), let close = sub.lastIndex(of: "}") {
                let inner = String(sub[sub.index(after: open)..<close])
                s.replaceSubrange(r, with: "√(\(inner))")
            } else {
                break
            }
        }
        while let r = s.range(of: #"\\(?:text|mathrm|mathbf|mathit|operatorname)\{([^{}]+)\}"#, options: .regularExpression) {
            let sub = String(s[r])
            if let open = sub.firstIndex(of: "{"), let close = sub.lastIndex(of: "}") {
                let inner = String(sub[sub.index(after: open)..<close])
                s.replaceSubrange(r, with: inner)
            } else {
                break
            }
        }
        s = replaceScript(in: s, marker: "^", map: superscripts)
        s = replaceScript(in: s, marker: "_", map: subscripts)
        return s
    }

    private static func replaceScript(in input: String, marker: Character, map: [Character: Character]) -> String {
        var out = ""
        var idx = input.startIndex
        while idx < input.endIndex {
            let ch = input[idx]
            if ch == marker {
                let next = input.index(after: idx)
                if next < input.endIndex, input[next] == "{" {
                    let contentStart = input.index(after: next)
                    if let close = input[contentStart...].firstIndex(of: "}") {
                        let inner = String(input[contentStart..<close])
                        if !inner.isEmpty, inner.allSatisfy({ map[$0] != nil }) {
                            out.append(contentsOf: inner.compactMap { map[$0] })
                            idx = input.index(after: close)
                            continue
                        }
                    }
                } else if next < input.endIndex, let mapped = map[input[next]] {
                    out.append(mapped)
                    idx = input.index(after: next)
                    continue
                }
            }
            out.append(ch)
            idx = input.index(after: idx)
        }
        return out
    }
}

// MARK: - Markdown Block Parser

public enum MarkdownBlock: Identifiable, Equatable {
    case heading(id: Int, level: Int, text: String)
    case code(id: Int, language: String, code: String)
    case mathBlock(id: Int, latex: String)
    case callout(id: Int, kind: CalloutKind, title: String?, lines: [String])
    case details(id: Int, summary: String, body: String)
    case quote(id: Int, lines: [String])
    case taskItem(id: Int, checked: Bool, text: String, indent: Int)
    case listItem(id: Int, marker: String, text: String, indent: Int)
    case divider(id: Int)
    case table(id: Int, headers: [String], rows: [[String]])
    case image(id: Int, alt: String, url: String)
    case media(id: Int, media: ParsedMediaLink)
    case paragraph(id: Int, text: String)

    public var id: Int {
        switch self {
        case .heading(let id, _, _),
             .code(let id, _, _),
             .mathBlock(let id, _),
             .callout(let id, _, _, _),
             .details(let id, _, _),
             .quote(let id, _),
             .taskItem(let id, _, _, _),
             .listItem(let id, _, _, _),
             .divider(let id),
             .table(let id, _, _),
             .image(let id, _, _),
             .media(let id, _),
             .paragraph(let id, _):
            return id
        }
    }
}

public struct ParsedMarkdownDocument: Equatable {
    public struct Footnote: Equatable {
        public let id: String
        public let text: String
        public init(id: String, text: String) {
            self.id = id
            self.text = text
        }
    }

    public let blocks: [MarkdownBlock]
    public let footnotes: [Footnote]

    public init(blocks: [MarkdownBlock], footnotes: [Footnote]) {
        self.blocks = blocks
        self.footnotes = footnotes
    }
}

public enum MarkdownParser {
    private final class CachedDocument: NSObject {
        let document: ParsedMarkdownDocument
        init(_ document: ParsedMarkdownDocument) {
            self.document = document
        }
    }

    private static let documentCache: NSCache<NSString, CachedDocument> = {
        let cache = NSCache<NSString, CachedDocument>()
        cache.countLimit = 128
        return cache
    }()

    public static func parseBlocks(_ raw: String) -> [MarkdownBlock] {
        parseDocument(raw).blocks
    }

    public static func parseDocument(_ raw: String) -> ParsedMarkdownDocument {
        let cacheKey = raw as NSString
        if let cached = documentCache.object(forKey: cacheKey) {
            return cached.document
        }
        let doc = parseDocumentUncached(raw)
        documentCache.setObject(CachedDocument(doc), forKey: cacheKey)
        return doc
    }

    private static func parseDocumentUncached(_ raw: String) -> ParsedMarkdownDocument {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var footnotes: [ParsedMarkdownDocument.Footnote] = []
        var footnoteSeen = Set<String>()
        var nextId = 0
        var i = 0

        func makeId() -> Int {
            defer { nextId += 1 }
            return nextId
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Footnote definition [^id]: text
            if let (fid, fText) = parseFootnoteDefinition(trimmed) {
                var fullText = fText
                i += 1
                while i < lines.count {
                    let nextLine = lines[i]
                    if nextLine.hasPrefix("    ") || nextLine.hasPrefix("\t") {
                        let cont = nextLine.trimmingCharacters(in: .whitespaces)
                        if !cont.isEmpty {
                            fullText += (fullText.isEmpty ? "" : " ") + cont
                        }
                        i += 1
                    } else {
                        break
                    }
                }
                if !footnoteSeen.contains(fid) {
                    footnoteSeen.insert(fid)
                    footnotes.append(.init(id: fid, text: fullText))
                }
                continue
            }

            // Block LaTeX $$ ... $$ or \[ ... \]
            if trimmed.hasPrefix("$$") {
                if trimmed.count > 4 && trimmed.hasSuffix("$$") {
                    let inner = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                    blocks.append(.mathBlock(id: makeId(), latex: inner))
                    i += 1
                    continue
                }
                var mathLines: [String] = []
                let firstRest = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !firstRest.isEmpty { mathLines.append(firstRest) }
                i += 1
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasSuffix("$$") {
                        let beforeEnd = String(t.dropLast(2)).trimmingCharacters(in: .whitespaces)
                        if !beforeEnd.isEmpty { mathLines.append(beforeEnd) }
                        i += 1
                        break
                    }
                    mathLines.append(lines[i])
                    i += 1
                }
                blocks.append(.mathBlock(id: makeId(), latex: mathLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
                continue
            }

            if trimmed.hasPrefix("\\[") {
                if trimmed.count > 4 && trimmed.hasSuffix("\\]") {
                    let inner = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                    blocks.append(.mathBlock(id: makeId(), latex: inner))
                    i += 1
                    continue
                }
                var mathLines: [String] = []
                let firstRest = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !firstRest.isEmpty { mathLines.append(firstRest) }
                i += 1
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasSuffix("\\]") {
                        let beforeEnd = String(t.dropLast(2)).trimmingCharacters(in: .whitespaces)
                        if !beforeEnd.isEmpty { mathLines.append(beforeEnd) }
                        i += 1
                        break
                    }
                    mathLines.append(lines[i])
                    i += 1
                }
                blocks.append(.mathBlock(id: makeId(), latex: mathLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
                continue
            }

            // Collapsible <details> ... </details>
            if trimmed.lowercased().hasPrefix("<details") {
                var rawBlockLines: [String] = [line]
                let lowerFirst = trimmed.lowercased()
                if !lowerFirst.contains("</details>") {
                    i += 1
                    while i < lines.count {
                        rawBlockLines.append(lines[i])
                        if lines[i].lowercased().contains("</details>") {
                            i += 1
                            break
                        }
                        i += 1
                    }
                } else {
                    i += 1
                }
                let (summary, body) = parseDetailsBlock(rawBlockLines.joined(separator: "\n"))
                blocks.append(.details(id: makeId(), summary: summary, body: body))
                continue
            }

            // Fenced code block ```
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count {
                    if lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.code(id: makeId(), language: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            // Divider --- or *** or ___
            if isDividerLine(trimmed) {
                blocks.append(.divider(id: makeId()))
                i += 1
                continue
            }

            // Heading # ... ####
            if let (level, title) = parseHeading(trimmed) {
                blocks.append(.heading(id: makeId(), level: level, text: title))
                i += 1
                continue
            }

            // Table: header |...| followed by separator |---|
            if trimmed.contains("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                let headers = splitTableRow(trimmed)
                i += 2
                var rows: [[String]] = []
                while i < lines.count {
                    let rowTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    if rowTrimmed.isEmpty || !rowTrimmed.contains("|") { break }
                    rows.append(splitTableRow(rowTrimmed))
                    i += 1
                }
                blocks.append(.table(id: makeId(), headers: headers, rows: rows))
                continue
            }

            // Blockquote > or Callout > [!NOTE]
            if trimmed.hasPrefix(">") {
                var qLines: [String] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    guard t.hasPrefix(">") else { break }
                    var content = String(t.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    qLines.append(content)
                    i += 1
                }
                if let first = qLines.first, let (kind, customTitle) = parseCalloutHeader(first) {
                    let bodyLines = Array(qLines.dropFirst())
                    blocks.append(.callout(id: makeId(), kind: kind, title: customTitle, lines: bodyLines))
                } else {
                    blocks.append(.quote(id: makeId(), lines: qLines))
                }
                continue
            }

            // GFM Task item (- [ ] / - [x])
            if let (checked, content, indent) = parseTaskItem(line) {
                let baseCols = leadingIndentColumns(line)
                let (continuation, nextIdx) = collectListContinuationLines(
                    lines: lines,
                    startIndex: i + 1,
                    baseColumns: baseCols
                )
                let fullContent = continuation.isEmpty ? content : ([content] + continuation).joined(separator: "\n")
                blocks.append(.taskItem(id: makeId(), checked: checked, text: fullContent, indent: indent))
                for media in MediaLinkParser.extractAll(from: fullContent) {
                    blocks.append(.media(id: makeId(), media: media))
                }
                i = nextIdx
                continue
            }

            // List item (-, *, +, or 1.)
            if let (marker, content, indent) = parseListItem(line) {
                let baseCols = leadingIndentColumns(line)
                let (continuation, nextIdx) = collectListContinuationLines(
                    lines: lines,
                    startIndex: i + 1,
                    baseColumns: baseCols
                )
                let fullContent = continuation.isEmpty ? content : ([content] + continuation).joined(separator: "\n")
                blocks.append(.listItem(id: makeId(), marker: marker, text: fullContent, indent: indent))
                for media in MediaLinkParser.extractAll(from: fullContent) {
                    blocks.append(.media(id: makeId(), media: media))
                }
                i = nextIdx
                continue
            }

            // Standalone Markdown image ![alt](url)
            if let (alt, url) = parseStandaloneImage(trimmed) {
                blocks.append(.image(id: makeId(), alt: alt, url: url))
                i += 1
                continue
            }

            // Standalone streaming media link (YouTube / Bilibili)
            if let media = parseStandaloneMedia(trimmed) {
                blocks.append(.media(id: makeId(), media: media))
                i += 1
                continue
            }

            // Paragraph (collect consecutive plain lines)
            var paraLines: [String] = [line]
            i += 1
            while i < lines.count {
                let next = lines[i]
                let nextTrim = next.trimmingCharacters(in: .whitespaces)
                if nextTrim.isEmpty || nextTrim.hasPrefix("```") || nextTrim.hasPrefix(">")
                    || nextTrim.hasPrefix("$$") || nextTrim.hasPrefix("\\[")
                    || nextTrim.lowercased().hasPrefix("<details")
                    || parseFootnoteDefinition(nextTrim) != nil
                    || parseHeading(nextTrim) != nil || parseTaskItem(next) != nil || parseListItem(next) != nil
                    || parseStandaloneImage(nextTrim) != nil || parseStandaloneMedia(nextTrim) != nil
                    || (nextTrim.contains("|") && i + 1 < lines.count && isTableSeparator(lines[i + 1])) {
                    break
                }
                paraLines.append(next)
                i += 1
            }
            let paraText = paraLines.joined(separator: "\n")
            blocks.append(.paragraph(id: makeId(), text: paraText))
            for media in MediaLinkParser.extractAll(from: paraText) {
                blocks.append(.media(id: makeId(), media: media))
            }
        }

        return ParsedMarkdownDocument(blocks: blocks, footnotes: footnotes)
    }

    private static func isDividerLine(_ trimmed: String) -> Bool {
        trimmed.count >= 3 && (trimmed.allSatisfy { $0 == "-" } || trimmed.allSatisfy { $0 == "*" } || trimmed.allSatisfy { $0 == "_" })
    }

    private static func leadingIndentColumns(_ line: String) -> Int {
        var cols = 0
        for ch in line {
            if ch == " " {
                cols += 1
            } else if ch == "\t" {
                cols += 4 - (cols % 4)
            } else {
                break
            }
        }
        return cols
    }

    private static func isListContinuationBoundary(
        line: String,
        trimmed: String,
        lines: [String],
        index: Int
    ) -> Bool {
        if trimmed.hasPrefix("```") || trimmed.hasPrefix(">")
            || trimmed.hasPrefix("$$") || trimmed.hasPrefix("\\[")
            || trimmed.lowercased().hasPrefix("<details")
            || isDividerLine(trimmed)
            || parseFootnoteDefinition(trimmed) != nil
            || parseHeading(trimmed) != nil
            || parseTaskItem(line) != nil
            || parseListItem(line) != nil
            || parseStandaloneImage(trimmed) != nil
            || parseStandaloneMedia(trimmed) != nil
            || (trimmed.contains("|") && index + 1 < lines.count && isTableSeparator(lines[index + 1])) {
            return true
        }
        return false
    }

    private static func collectListContinuationLines(
        lines: [String],
        startIndex: Int,
        baseColumns: Int
    ) -> (lines: [String], nextIndex: Int) {
        let minContinuationCols = baseColumns + 2
        var collected: [String] = []
        var idx = startIndex
        while idx < lines.count {
            let next = lines[idx]
            let nextTrim = next.trimmingCharacters(in: .whitespaces)
            if nextTrim.isEmpty {
                var peek = idx + 1
                while peek < lines.count && lines[peek].trimmingCharacters(in: .whitespaces).isEmpty {
                    peek += 1
                }
                if peek < lines.count {
                    let afterBlank = lines[peek]
                    let afterBlankTrim = afterBlank.trimmingCharacters(in: .whitespaces)
                    if leadingIndentColumns(afterBlank) >= minContinuationCols,
                       !isListContinuationBoundary(line: afterBlank, trimmed: afterBlankTrim, lines: lines, index: peek) {
                        collected.append("")
                        collected.append(afterBlankTrim)
                        idx = peek + 1
                        continue
                    }
                }
                break
            }
            if leadingIndentColumns(next) < minContinuationCols {
                break
            }
            if isListContinuationBoundary(line: next, trimmed: nextTrim, lines: lines, index: idx) {
                break
            }
            collected.append(nextTrim)
            idx += 1
        }
        return (collected, idx)
    }

    public static func parseTaskItem(_ line: String) -> (Bool, String, Int)? {
        let leadingSpaces = line.prefix { $0 == " " || $0 == "\t" }.count
        let indent = leadingSpaces / 2
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") else {
            return nil
        }
        let rest = String(trimmed.dropFirst(2))
        if rest.hasPrefix("[ ] ") {
            return (false, String(rest.dropFirst(4)), indent)
        }
        if rest == "[ ]" {
            return (false, "", indent)
        }
        if rest.hasPrefix("[x] ") || rest.hasPrefix("[X] ") {
            return (true, String(rest.dropFirst(4)), indent)
        }
        if rest == "[x]" || rest == "[X]" {
            return (true, "", indent)
        }
        return nil
    }

    public static func parseCalloutHeader(_ firstLine: String) -> (CalloutKind, String?)? {
        let t = firstLine.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("[!"), let close = t.firstIndex(of: "]") else { return nil }
        let typeStart = t.index(t.startIndex, offsetBy: 2)
        guard typeStart < close else { return nil }
        let rawType = String(t[typeStart..<close]).uppercased()
        guard let kind = CalloutKind(rawValue: rawType) else { return nil }
        let after = String(t[t.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        return (kind, after.isEmpty ? nil : after)
    }

    public static func parseDetailsBlock(_ raw: String) -> (String, String) {
        var inner = raw
        if let openEnd = inner.range(of: ">", options: [], range: inner.startIndex..<inner.endIndex) {
            inner = String(inner[openEnd.upperBound...])
        }
        if let closeStart = inner.range(of: "</details>", options: [.caseInsensitive, .backwards]) {
            inner = String(inner[..<closeStart.lowerBound])
        }
        var summary = "展开详情"
        if let sumStart = inner.range(of: "<summary>", options: .caseInsensitive),
           let sumEnd = inner.range(of: "</summary>", options: .caseInsensitive, range: sumStart.upperBound..<inner.endIndex) {
            summary = String(inner[sumStart.upperBound..<sumEnd.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            inner.removeSubrange(sumStart.lowerBound..<sumEnd.upperBound)
        }
        return (summary, inner.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func parseFootnoteDefinition(_ trimmed: String) -> (String, String)? {
        guard trimmed.hasPrefix("[^"),
              let close = trimmed.range(of: "]:") else {
            return nil
        }
        let idStart = trimmed.index(trimmed.startIndex, offsetBy: 2)
        guard idStart < close.lowerBound else { return nil }
        let fid = String(trimmed[idStart..<close.lowerBound]).trimmingCharacters(in: .whitespaces)
        guard !fid.isEmpty, !fid.contains(" ") else { return nil }
        let text = String(trimmed[close.upperBound...]).trimmingCharacters(in: .whitespaces)
        return (fid, text)
    }

    public static func parseStandaloneImage(_ trimmed: String) -> (String, String)? {
        guard trimmed.hasPrefix("!["), trimmed.hasSuffix(")"),
              let closeBracket = trimmed.range(of: "](") else {
            return nil
        }
        let altStart = trimmed.index(trimmed.startIndex, offsetBy: 2)
        guard altStart <= closeBracket.lowerBound else { return nil }
        let alt = String(trimmed[altStart..<closeBracket.lowerBound]).trimmingCharacters(in: .whitespaces)
        let urlStart = closeBracket.upperBound
        let urlEnd = trimmed.index(before: trimmed.endIndex)
        guard urlStart < urlEnd else { return nil }
        let url = String(trimmed[urlStart..<urlEnd]).trimmingCharacters(in: .whitespaces)
        guard !url.isEmpty, !url.contains(" ") else { return nil }
        return (alt, url)
    }

    public static func parseStandaloneMedia(_ trimmed: String) -> ParsedMediaLink? {
        if trimmed.hasPrefix("["), trimmed.hasSuffix(")"), let sep = trimmed.range(of: "](") {
            let titleStart = trimmed.index(after: trimmed.startIndex)
            let urlStart = sep.upperBound
            let urlEnd = trimmed.index(before: trimmed.endIndex)
            guard titleStart <= sep.lowerBound, urlStart < urlEnd else { return nil }
            let title = String(trimmed[titleStart..<sep.lowerBound]).trimmingCharacters(in: .whitespaces)
            let url = String(trimmed[urlStart..<urlEnd]).trimmingCharacters(in: .whitespaces)
            return MediaLinkParser.parse(urlString: url, title: title)
        }
        if !trimmed.contains(" "), (trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://")) {
            return MediaLinkParser.parse(urlString: trimmed)
        }
        return nil
    }

    public static func parseHeading(_ trimmed: String) -> (Int, String)? {
        var level = 0
        for ch in trimmed {
            if ch == "#" { level += 1 } else { break }
        }
        guard level >= 1 && level <= 6 else { return nil }
        let rest = trimmed.dropFirst(level)
        guard rest.first == " " else { return nil }
        return (level, String(rest.dropFirst()).trimmingCharacters(in: .whitespaces))
    }

    public static func parseListItem(_ line: String) -> (String, String, Int)? {
        let leadingSpaces = line.prefix { $0 == " " || $0 == "\t" }.count
        let indent = leadingSpaces / 2
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            return ("•", String(trimmed.dropFirst(2)), indent)
        }
        if let dotIdx = trimmed.firstIndex(of: "."),
           dotIdx > trimmed.startIndex,
           trimmed[..<dotIdx].allSatisfy({ $0.isNumber }) {
            let afterDot = trimmed.index(after: dotIdx)
            if afterDot < trimmed.endIndex, trimmed[afterDot] == " " {
                let num = String(trimmed[..<dotIdx]) + "."
                let content = String(trimmed[trimmed.index(after: afterDot)...])
                return (num, content, indent)
            }
        }
        return nil
    }

    public static func isTableSeparator(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.contains("|"), t.contains("-") else { return false }
        let allowed = CharacterSet(charactersIn: "|-: ")
        return t.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    public static func splitTableRow(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") && !s.hasSuffix("\\|") { s.removeLast() }
        var cells: [String] = []
        var current = ""
        var i = s.startIndex
        while i < s.endIndex {
            let ch = s[i]
            if ch == "\\" {
                let next = s.index(after: i)
                if next < s.endIndex && s[next] == "|" {
                    current.append("|")
                    i = s.index(after: next)
                    continue
                }
            }
            if ch == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current.removeAll(keepingCapacity: true)
                i = s.index(after: i)
                continue
            }
            current.append(ch)
            i = s.index(after: i)
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }
}

// MARK: - Gemini Response & Follow-Up Helpers

public enum GeminiResponseParser {
    public static func cleanModelId(_ modelId: String) -> String {
        modelId.hasPrefix("models/") ? String(modelId.dropFirst(7)) : modelId
    }

    public static func parseFollowUpJSONArray(from raw: String) -> [String] {
        var candidates: [String] = []
        if let start = raw.firstIndex(of: "["),
           let end = raw.lastIndex(of: "]"),
           start <= end {
            let slice = String(raw[start...end])
            if let data = slice.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: data) as? [String] {
                candidates = arr
            }
        }
        if candidates.isEmpty {
            candidates = raw
                .components(separatedBy: .newlines)
                .map { line in
                    var s = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let r = s.range(of: #"^(\d+[\.\)、]|[-*•])\s*"#, options: .regularExpression) {
                        s = String(s[r.upperBound...])
                    }
                    return s.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”`, "))
                }
                .filter { !$0.isEmpty && $0.count <= 40 }
        }
        var result: [String] = []
        for item in candidates {
            let clean = item.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty && !result.contains(clean) {
                result.append(clean)
            }
            if result.count >= 3 { break }
        }
        return result
    }
}

public enum FollowUpInputHelper {
    public static func nextInputText(
        currentInput: String,
        suggestion: String,
        availableSuggestions: [String]
    ) -> String? {
        let clean = suggestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let existing = currentInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if existing == clean {
            return nil
        }
        let isSwitchingSuggestion = existing.isEmpty || availableSuggestions.contains(existing)
        if isSwitchingSuggestion {
            return clean
        }
        return currentInput.hasSuffix("\n") ? currentInput + clean : currentInput + "\n" + clean
    }
}
