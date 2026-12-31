import Foundation
import PDFKit

public struct PDFBookmarkItem: Equatable, Sendable {
    public let index: Int
    public let marker: String
    public let title: String

    public init(index: Int, marker: String, title: String) {
        self.index = index
        self.marker = marker
        self.title = title
    }
}

public enum SessionExportFormat: String, Sendable {
    case markdown
    case pdf

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .pdf: return "pdf"
        }
    }

    public var displayName: String {
        switch self {
        case .markdown: return "Markdown"
        case .pdf: return "PDF"
        }
    }
}

public enum AISessionExporter {
    /// Produces a safe cross-platform filename derived from the session title.
    public static func suggestedFilename(title: String, format: SessionExportFormat) -> String {
        var cleaned = title
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|")
        cleaned = cleaned.unicodeScalars.map { scalar in
            if illegal.contains(scalar) || scalar.value < 0x20 {
                return "-"
            }
            return String(scalar)
        }.joined()
        while cleaned.contains("  ") {
            cleaned = cleaned.replacingOccurrences(of: "  ", with: " ")
        }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        if cleaned.count > 60 {
            cleaned = String(cleaned.prefix(60)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if cleaned.isEmpty {
            cleaned = "AI会话"
        }
        return "\(cleaned).\(format.fileExtension)"
    }

    public static func escapeHTML(_ raw: String) -> String {
        var out = ""
        out.reserveCapacity(raw.count + 16)
        for ch in raw {
            switch ch {
            case "&": out.append("&amp;")
            case "<": out.append("&lt;")
            case ">": out.append("&gt;")
            case "\"": out.append("&quot;")
            case "'": out.append("&#39;")
            default: out.append(ch)
            }
        }
        return out
    }

    public static func sanitizeURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return trimmed
    }

    private static func formatTimestamp(_ epoch: TimeInterval) -> String? {
        guard epoch > 0 else { return nil }
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.string(from: Date(timeIntervalSince1970: epoch))
    }

    private static func formatDuration(_ ms: Int?) -> String? {
        guard let ms, ms > 0 else { return nil }
        return String(format: "%.1fs", Double(ms) / 1000.0)
    }

    private static func printableMessages(in session: AIChatSession) -> [AIMessage] {
        session.messages.filter { msg in
            let hasContent = !msg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let hasAttachments = !msg.attachments.isEmpty
            return hasContent || hasAttachments
        }
    }

    // MARK: - PDF Bookmarks (Outline / TOC)

    /// Collapses a prompt into a concise single-line bookmark label.
    public static func bookmarkTitle(
        from content: String,
        fallbackName: String? = nil,
        maxLength: Int = 38
    ) -> String {
        var single = content
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        while single.contains("  ") {
            single = single.replacingOccurrences(of: "  ", with: " ")
        }
        single = single.trimmingCharacters(in: .whitespacesAndNewlines)
        if single.isEmpty {
            if let name = fallbackName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return "附件：\(name)"
            }
            return "附件提问"
        }
        if single.count > maxLength {
            return String(single.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }
        return single
    }

    /// Generates ordered bookmark descriptors for all printable user prompts in the session.
    public static func buildBookmarks(for session: AIChatSession) -> [PDFBookmarkItem] {
        var items: [PDFBookmarkItem] = []
        var qIndex = 0
        for msg in printableMessages(in: session) where msg.role == .user {
            qIndex += 1
            let marker = "提问 \(qIndex)"
            let summary = bookmarkTitle(from: msg.content, fallbackName: msg.attachments.first?.name)
            items.append(PDFBookmarkItem(index: qIndex, marker: marker, title: "\(qIndex). \(summary)"))
        }
        return items
    }

    /// Locates each question marker sequentially inside a paginated PDF and appends a native
    /// ISO 32000-1 incremental-update `/Outlines` TOC (lossless, macOS 13+, supports Unicode/CJK titles).
    @discardableResult
    public static func injectPDFBookmarks(pdfURL: URL, bookmarks: [PDFBookmarkItem]) -> Int {
        guard !bookmarks.isEmpty,
              let doc = PDFDocument(url: pdfURL),
              doc.pageCount > 0,
              var rawData = try? Data(contentsOf: pdfURL) else {
            return 0
        }

        var resolved: [(pageIndex: Int, y: CGFloat, title: String)] = []
        var cursorPage = 0
        for item in bookmarks {
            let matches = doc.findString(item.marker, withOptions: [.caseInsensitive])
            var chosen: (pageIndex: Int, y: CGFloat)? = nil
            for sel in matches {
                guard let page = sel.pages.first else { continue }
                let pageIndex = doc.index(for: page)
                guard pageIndex >= cursorPage else { continue }
                let bounds = sel.bounds(for: page)
                let media = page.bounds(for: .mediaBox)
                let destY = min(media.maxY, bounds.maxY + 24)
                if let current = chosen {
                    if pageIndex < current.pageIndex || (pageIndex == current.pageIndex && destY > current.y) {
                        chosen = (pageIndex, destY)
                    }
                } else {
                    chosen = (pageIndex, destY)
                }
            }
            guard let target = chosen else { continue }
            cursorPage = target.pageIndex
            resolved.append((pageIndex: target.pageIndex, y: target.y, title: item.title))
        }

        guard !resolved.isEmpty,
              let updatedData = appendPDFOutlinesIncremental(to: rawData, bookmarks: resolved) else {
            return 0
        }
        rawData = updatedData
        do {
            try rawData.write(to: pdfURL, options: .atomic)
            return resolved.count
        } catch {
            return 0
        }
    }

    private static func utf16BEHexPDFString(_ text: String) -> String {
        var bytes: [UInt8] = [0xFE, 0xFF]
        for unit in text.utf16 {
            bytes.append(UInt8((unit >> 8) & 0xFF))
            bytes.append(UInt8(unit & 0xFF))
        }
        let hex = bytes.map { String(format: "%02X", $0) }.joined()
        return "<\(hex)>"
    }

    private static func firstRegexCapture(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return nil }
        let ns = text as NSString
        let matches = re.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last, last.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: last.range(at: 1))
    }

    private static func parseObjectBody(objNum: Int, in pdfText: String) -> String? {
        let pattern = "(?m)(?:^|\\r|\\n)\(objNum)\\s+0\\s+obj\\s*(.*?)\\s*endobj"
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return nil }
        let ns = pdfText as NSString
        let matches = re.matches(in: pdfText, options: [], range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last, last.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: last.range(at: 1))
    }

    private static func collectOrderedPageObjNums(pagesObjNum: Int, in pdfText: String, visited: inout Set<Int>) -> [Int] {
        guard visited.insert(pagesObjNum).inserted,
              let body = parseObjectBody(objNum: pagesObjNum, in: pdfText),
              let kidsStr = firstRegexCapture("/Kids\\s*\\[([^\\]]*)\\]", in: body),
              let re = try? NSRegularExpression(pattern: "(\\d+)\\s+0\\s+R", options: []) else {
            return []
        }
        let ns = kidsStr as NSString
        var out: [Int] = []
        for m in re.matches(in: kidsStr, options: [], range: NSRange(location: 0, length: ns.length)) {
            guard let kidNum = Int(ns.substring(with: m.range(at: 1))) else { continue }
            if let kidBody = parseObjectBody(objNum: kidNum, in: pdfText),
               kidBody.range(of: "/Type\\s*/Pages\\b", options: .regularExpression) != nil {
                out.append(contentsOf: collectOrderedPageObjNums(pagesObjNum: kidNum, in: pdfText, visited: &visited))
            } else {
                out.append(kidNum)
            }
        }
        return out
    }

    private static func appendPDFOutlinesIncremental(
        to original: Data,
        bookmarks: [(pageIndex: Int, y: CGFloat, title: String)]
    ) -> Data? {
        guard let pdfText = String(data: original, encoding: .isoLatin1),
              let startXrefStr = firstRegexCapture("startxref\\s+(\\d+)", in: pdfText),
              let oldStartXref = Int(startXrefStr),
              let trailerBody = firstRegexCapture("trailer\\s*<<(.*?)>>", in: pdfText),
              let sizeStr = firstRegexCapture("/Size\\s+(\\d+)", in: trailerBody),
              let oldSize = Int(sizeStr),
              let rootStr = firstRegexCapture("/Root\\s+(\\d+)\\s+0\\s+R", in: trailerBody),
              let rootObjNum = Int(rootStr),
              let rootBody = parseObjectBody(objNum: rootObjNum, in: pdfText),
              let pagesStr = firstRegexCapture("/Pages\\s+(\\d+)\\s+0\\s+R", in: rootBody),
              let pagesObjNum = Int(pagesStr) else {
            return nil
        }

        var visited = Set<Int>()
        let pageObjNums = collectOrderedPageObjNums(pagesObjNum: pagesObjNum, in: pdfText, visited: &visited)
        guard !pageObjNums.isEmpty else { return nil }

        let infoRef = firstRegexCapture("/Info\\s+(\\d+\\s+0\\s+R)", in: trailerBody)
        let idArr = firstRegexCapture("/ID\\s*(\\[[^\\]]*\\])", in: trailerBody)

        let validBookmarks = bookmarks.filter { $0.pageIndex >= 0 && $0.pageIndex < pageObjNums.count }
        guard !validBookmarks.isEmpty else { return nil }

        let outlinesObjNum = oldSize
        let itemObjNums = (0..<validBookmarks.count).map { oldSize + 1 + $0 }
        let newSize = oldSize + 1 + validBookmarks.count

        // Remove any prior /Outlines or /PageMode entry from the copied /Catalog dict.
        var cleanRoot = rootBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanRoot.hasPrefix("<<") && cleanRoot.hasSuffix(">>") else { return nil }
        cleanRoot = String(cleanRoot.dropFirst(2).dropLast(2))
        cleanRoot = cleanRoot.replacingOccurrences(of: "/Outlines\\s+\\d+\\s+0\\s+R", with: "", options: .regularExpression)
        cleanRoot = cleanRoot.replacingOccurrences(of: "/PageMode\\s+/\\w+", with: "", options: .regularExpression)
        let newRootBody = "<< \(cleanRoot) /Outlines \(outlinesObjNum) 0 R /PageMode /UseOutlines >>"

        var out = original
        if out.last != 0x0A {
            out.append(0x0A)
        }
        func appendASCII(_ s: String) {
            if let d = s.data(using: .isoLatin1) {
                out.append(d)
            }
        }

        var offsets: [Int: Int] = [:]
        offsets[rootObjNum] = out.count
        appendASCII("\(rootObjNum) 0 obj\n\(newRootBody)\nendobj\n")

        let firstId = itemObjNums.first!
        let lastId = itemObjNums.last!
        offsets[outlinesObjNum] = out.count
        appendASCII("\(outlinesObjNum) 0 obj\n<< /Type /Outlines /First \(firstId) 0 R /Last \(lastId) 0 R /Count \(validBookmarks.count) >>\nendobj\n")

        for (i, bm) in validBookmarks.enumerated() {
            let objNum = itemObjNums[i]
            let pageObj = pageObjNums[bm.pageIndex]
            let titleHex = utf16BEHexPDFString(bm.title)
            var dict = "/Title \(titleHex) /Parent \(outlinesObjNum) 0 R"
            if i > 0 { dict += " /Prev \(itemObjNums[i - 1]) 0 R" }
            if i + 1 < validBookmarks.count { dict += " /Next \(itemObjNums[i + 1]) 0 R" }
            let yInt = Int(bm.y.rounded())
            dict += " /Dest [ \(pageObj) 0 R /XYZ null \(yInt) null ]"
            offsets[objNum] = out.count
            appendASCII("\(objNum) 0 obj\n<< \(dict) >>\nendobj\n")
        }

        let newXrefOffset = out.count
        appendASCII("xref\n")
        appendASCII("\(rootObjNum) 1\n")
        appendASCII(String(format: "%010d 00000 n \n", offsets[rootObjNum]!))
        appendASCII("\(outlinesObjNum) \(1 + validBookmarks.count)\n")
        appendASCII(String(format: "%010d 00000 n \n", offsets[outlinesObjNum]!))
        for objNum in itemObjNums {
            appendASCII(String(format: "%010d 00000 n \n", offsets[objNum]!))
        }

        var trailer = "/Size \(newSize) /Root \(rootObjNum) 0 R /Prev \(oldStartXref)"
        if let infoRef { trailer += " /Info \(infoRef)" }
        if let idArr { trailer += " /ID \(idArr)" }
        appendASCII("trailer\n<< \(trailer) >>\nstartxref\n\(newXrefOffset)\n%%EOF\n")
        return out
    }

    // MARK: - Markdown Export

    /// Fence-aware heading alignment so assistant subheadings nest cleanly under `## 提问 N`
    /// without mutating `#` comments inside ``` or ~~~ code blocks.
    public static func alignAssistantHeadings(_ markdown: String, baseLevel: Int = 3) -> String {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        func fenceInfo(for line: String) -> (char: Character, count: Int)? {
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
            let count = trimmed.prefix(while: { $0 == first }).count
            return count >= 3 ? (first, count) : nil
        }

        func headingLevel(for line: String) -> Int? {
            let trimmed = line.drop(while: { $0 == " " })
            guard trimmed.first == "#" else { return nil }
            let hashes = trimmed.prefix(while: { $0 == "#" }).count
            guard (1...6).contains(hashes) else { return nil }
            let rest = trimmed.dropFirst(hashes)
            return rest.first == " " || rest.first == "\t" ? hashes : nil
        }

        var activeFence: (char: Character, count: Int)? = nil
        var minLevel: Int? = nil
        for line in lines {
            if let f = fenceInfo(for: line) {
                if let active = activeFence {
                    if f.char == active.char && f.count >= active.count &&
                        line.drop(while: { $0 == " " || $0 == "\t" }).drop(while: { $0 == f.char }).trimmingCharacters(in: .whitespaces).isEmpty {
                        activeFence = nil
                    }
                } else {
                    activeFence = f
                }
                continue
            }
            if activeFence == nil, let lvl = headingLevel(for: line) {
                minLevel = min(minLevel ?? lvl, lvl)
            }
        }

        guard let lowest = minLevel else { return markdown }
        let shift = max(0, baseLevel - lowest)
        guard shift > 0 else { return markdown }

        activeFence = nil
        var out: [String] = []
        out.reserveCapacity(lines.count)
        for line in lines {
            if let f = fenceInfo(for: line) {
                if let active = activeFence {
                    if f.char == active.char && f.count >= active.count &&
                        line.drop(while: { $0 == " " || $0 == "\t" }).drop(while: { $0 == f.char }).trimmingCharacters(in: .whitespaces).isEmpty {
                        activeFence = nil
                    }
                } else {
                    activeFence = f
                }
                out.append(line)
                continue
            }
            if activeFence == nil, let lvl = headingLevel(for: line) {
                let leadSpaces = String(line.prefix(while: { $0 == " " }))
                let afterHashes = line.drop(while: { $0 == " " }).dropFirst(lvl)
                let newLevel = min(6, lvl + shift)
                out.append(leadSpaces + String(repeating: "#", count: newLevel) + afterHashes)
            } else {
                out.append(line)
            }
        }
        return out.joined(separator: "\n")
    }

    /// Exports the full conversation as clean, navigable Markdown without internal thinking blocks.
    public static func exportMarkdown(
        session: AIChatSession,
        includeLocalPaths: Bool = false
    ) -> String {
        let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "AI 会话" : session.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let messages = printableMessages(in: session)

        var sections: [String] = []
        var headerLines: [String] = ["# \(title)"]
        var metaParts: [String] = []
        if let updated = formatTimestamp(session.updatedAt) {
            metaParts.append("更新：\(updated)")
        }
        metaParts.append("共 \(messages.count) 条消息")
        headerLines.append("")
        headerLines.append("> \(metaParts.joined(separator: " · "))")
        sections.append(headerLines.joined(separator: "\n"))

        // Cross-platform clickable Table of Contents (avoids non-standard [TOC] syntax).
        let bookmarks = buildBookmarks(for: session)
        if !bookmarks.isEmpty {
            var tocLines: [String] = ["## 目录", ""]
            for bm in bookmarks {
                let cleanLabel = bm.title.replacingOccurrences(of: "]", with: "\\]")
                tocLines.append("- [\(cleanLabel)](#q\(bm.index))")
            }
            sections.append(tocLines.joined(separator: "\n"))
        }

        var qIndex = 0
        for msg in messages {
            var lines: [String] = []
            var msgMeta: [String] = []
            if let ts = formatTimestamp(msg.timestamp) {
                msgMeta.append(ts)
            }
            if msg.role == .user {
                qIndex += 1
                let summary = bookmarkTitle(from: msg.content, fallbackName: msg.attachments.first?.name)
                lines.append("<a id=\"q\(qIndex)\"></a>")
                lines.append("## 提问 \(qIndex)：\(summary)")
                if !msgMeta.isEmpty {
                    lines.append("")
                    lines.append("_\(msgMeta.joined(separator: " · "))_")
                }
            } else {
                if !msg.modelId.isEmpty { msgMeta.append(msg.modelId) }
                if let dur = formatDuration(msg.durationMs) { msgMeta.append(dur) }
                if msgMeta.isEmpty {
                    lines.append("**助手**")
                } else {
                    lines.append("**助手** · _\(msgMeta.joined(separator: " · "))_")
                }
            }

            if !msg.attachments.isEmpty {
                lines.append("")
                lines.append("**附件**")
                lines.append("")
                for att in msg.attachments {
                    if includeLocalPaths && !att.path.isEmpty {
                        lines.append("- \(att.name) (`\(att.path)`)")
                    } else {
                        let sizeSuffix = (!att.sizeStr.isEmpty && att.sizeStr != "-") ? "（\(att.sizeStr)）" : ""
                        lines.append("- \(att.name)\(sizeSuffix)")
                    }
                }
            }

            let trimmedContent = msg.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedContent.isEmpty {
                lines.append("")
                if msg.role == .assistant {
                    lines.append(alignAssistantHeadings(trimmedContent, baseLevel: 3))
                } else {
                    lines.append(trimmedContent)
                }
            }

            let safeSources = msg.sources.compactMap { src -> String? in
                guard let safeURL = sanitizeURL(src.url) else { return nil }
                let label = src.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? safeURL : src.title.trimmingCharacters(in: .whitespacesAndNewlines)
                return "- [\(label)](\(safeURL))"
            }
            if !safeSources.isEmpty {
                lines.append("")
                lines.append("**参考来源**")
                lines.append("")
                lines.append(contentsOf: safeSources)
            }

            sections.append(lines.joined(separator: "\n"))
        }

        return sections.joined(separator: "\n\n---\n\n") + "\n"
    }

    // MARK: - Print-Ready HTML Export (for WKWebView.createPDF)

    /// Generates a self-contained, always-light A4 print HTML document without internal thinking blocks.
    public static func exportHTML(
        session: AIChatSession,
        mermaidScriptTag: String,
        katexStyleTag: String,
        katexScriptTag: String
    ) -> String {
        let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "AI 会话" : session.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let messages = printableMessages(in: session)

        var metaParts: [String] = []
        if let updated = formatTimestamp(session.updatedAt) {
            metaParts.append("更新于 \(updated)")
        }
        metaParts.append("共 \(messages.count) 条消息")
        metaParts.append("导出自 工作区管理器 Pro")

        var bodyHTML = """
        <header class="wmp-doc-header">
          <h1>\(escapeHTML(title))</h1>
          <div class="wmp-doc-meta">\(escapeHTML(metaParts.joined(separator: " · ")))</div>
        </header>
        """

        var userQuestionIndex = 0
        for msg in messages {
            let isUser = msg.role == .user
            if isUser { userQuestionIndex += 1 }
            let roleLabel = isUser ? "提问 \(userQuestionIndex)" : "助手"
            var metaItems: [String] = []
            if let ts = formatTimestamp(msg.timestamp) { metaItems.append(ts) }
            if !isUser {
                if !msg.modelId.isEmpty { metaItems.append(msg.modelId) }
                if let dur = formatDuration(msg.durationMs) { metaItems.append(dur) }
            }
            let metaLine = metaItems.isEmpty ? "" : "<span class=\"wmp-msg-meta\">\(escapeHTML(metaItems.joined(separator: " · ")))</span>"

            var attHTML = ""
            if !msg.attachments.isEmpty {
                let chips = msg.attachments.map { att -> String in
                    let suffix = (!att.sizeStr.isEmpty && att.sizeStr != "-") ? " · \(att.sizeStr)" : ""
                    return "<span class=\"wmp-att-chip\">\(escapeHTML(att.name + suffix))</span>"
                }.joined()
                attHTML = "<div class=\"wmp-att-row\">\(chips)</div>"
            }

            let contentHTML = isUser
                ? "<div class=\"wmp-user-text\">\(escapeHTML(msg.content).replacingOccurrences(of: "\n", with: "<br>"))</div>"
                : renderMarkdownDocumentHTML(msg.content)

            var sourcesHTML = ""
            let validSources = msg.sources.compactMap { src -> (String, String)? in
                guard let safe = sanitizeURL(src.url) else { return nil }
                let label = src.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? safe : src.title.trimmingCharacters(in: .whitespacesAndNewlines)
                return (label, safe)
            }
            if !validSources.isEmpty {
                let items = validSources.map { label, safe in
                    "<li><a href=\"\(escapeHTML(safe))\">\(escapeHTML(label))</a></li>"
                }.joined()
                sourcesHTML = "<div class=\"wmp-sources\"><div class=\"wmp-sources-title\">参考来源</div><ul>\(items)</ul></div>"
            }

            bodyHTML += """
            <section class="wmp-msg \(isUser ? "wmp-msg-user" : "wmp-msg-assistant")">
              <div class="wmp-msg-header">
                <span class="wmp-msg-role">\(roleLabel)</span>
                \(metaLine)
              </div>
              \(attHTML)
              <div class="wmp-msg-body">\(contentHTML)</div>
              \(sourcesHTML)
            </section>
            """
        }

        bodyHTML += """
        <footer class="wmp-doc-footer">
          导出自 工作区管理器 Pro · 仅供个人阅读与归档参考
        </footer>
        """

        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <title>\(escapeHTML(title))</title>
        \(katexStyleTag)
        <style>
          @page {
            size: A4;
            margin: 18mm 16mm;
          }
          * { box-sizing: border-box; }
          html, body {
            margin: 0;
            padding: 0;
            background: #FFFFFF;
            color: #24292F;
            font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Hiragino Sans GB", "Helvetica Neue", sans-serif;
            font-size: 13.5px;
            line-height: 1.75;
            letter-spacing: 0.015em;
            -webkit-print-color-adjust: exact;
            print-color-adjust: exact;
          }
          body {
            max-width: 820px;
            margin: 0 auto;
            padding: 56px 64px 64px 64px;
          }
          @media print {
            html, body {
              font-size: 11px;
              line-height: 1.65;
            }
            body {
              max-width: none;
              padding: 0;
            }
            .wmp-doc-header h1 { font-size: 19px; }
            .wmp-msg-body h1 { font-size: 15px; margin: 18px 0 7px 0; }
            .wmp-msg-body h2 { font-size: 13px; margin: 15px 0 6px 0; }
            .wmp-msg-body h3 { font-size: 11.8px; margin: 12px 0 4px 0; }
            table { font-size: 9.8px; }
            th, td { padding: 6px 7px; }
            .wmp-mermaid-card { padding: 10px 12px; margin: 10px 0; }
          }
          .wmp-doc-header {
            padding-bottom: 16px;
            margin-bottom: 24px;
            border-bottom: 1px solid #E2E8F0;
          }
          .wmp-doc-header h1 {
            margin: 0 0 8px 0;
            font-size: 24px;
            font-weight: 700;
            line-height: 1.32;
            letter-spacing: -0.01em;
            color: #111827;
          }
          .wmp-doc-meta {
            font-size: 11.5px;
            color: #64748B;
          }
          .wmp-msg {
            margin-bottom: 24px;
          }
          .wmp-msg-user {
            background: #F4F7FC;
            border: 1px solid #DCE7F5;
            border-left: 3px solid #3B82F6;
            border-radius: 8px;
            padding: 14px 18px;
            break-inside: avoid;
            page-break-inside: avoid;
          }
          .wmp-msg-assistant {
            padding: 4px 0 18px 0;
            border-bottom: 1px solid #EAECEF;
          }
          .wmp-msg-assistant:last-of-type { border-bottom: none; }
          .wmp-msg-header {
            display: flex;
            align-items: baseline;
            gap: 8px;
            margin-bottom: 8px;
          }
          .wmp-msg-role {
            font-size: 12px;
            font-weight: 700;
            color: #1D4ED8;
          }
          .wmp-msg-assistant .wmp-msg-role { color: #111827; }
          .wmp-msg-meta {
            font-size: 11px;
            color: #64748B;
          }
          .wmp-att-row {
            display: flex;
            flex-wrap: wrap;
            gap: 6px;
            margin-bottom: 8px;
          }
          .wmp-att-chip {
            display: inline-block;
            font-size: 11px;
            color: #334155;
            background: #FFFFFF;
            border: 1px solid #CBD5E1;
            border-radius: 5px;
            padding: 2px 8px;
          }
          .wmp-user-text {
            font-size: 13.5px;
            line-height: 1.7;
            color: #1E293B;
          }
          .wmp-msg-body h1, .wmp-msg-body h2, .wmp-msg-body h3, .wmp-msg-body h4 {
            color: #111827;
            line-height: 1.38;
            break-after: avoid;
            page-break-after: avoid;
          }
          .wmp-msg-body h1 { font-size: 19px; margin: 26px 0 10px 0; padding-bottom: 5px; border-bottom: 1px solid #E5E7EB; }
          .wmp-msg-body h2 { font-size: 16px; margin: 22px 0 8px 0; }
          .wmp-msg-body h3 { font-size: 14.5px; margin: 16px 0 6px 0; }
          .wmp-msg-body h4 { font-size: 13.5px; margin: 12px 0 4px 0; }
          .wmp-msg-body p { margin: 8px 0; }
          .wmp-list-item, .wmp-task {
            display: flex;
            align-items: flex-start;
            gap: 8px;
            margin: 6px 0;
          }
          .wmp-marker {
            flex: 0 0 auto;
            min-width: 16px;
            color: #64748B;
            font-weight: 600;
          }
          .wmp-code-inline {
            font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
            font-size: 12px;
            background: #F3F4F6;
            border: 1px solid #E5E7EB;
            border-radius: 4px;
            padding: 1px 5px;
            color: #111827;
          }
          .wmp-code-block {
            margin: 14px 0;
            border: 1px solid #E2E8F0;
            border-radius: 8px;
            background: #F8F9FB;
            overflow: hidden;
            break-inside: avoid;
            page-break-inside: avoid;
          }
          .wmp-code-lang {
            padding: 5px 12px;
            font-size: 10.5px;
            font-weight: 600;
            color: #64748B;
            background: #F1F5F9;
            border-bottom: 1px solid #E2E8F0;
          }
          .wmp-code-block pre {
            margin: 0;
            padding: 12px 14px;
            font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
            font-size: 11.5px;
            line-height: 1.58;
            white-space: pre-wrap;
            word-break: break-word;
            color: #1F2328;
          }
          .wmp-mermaid-card {
            margin: 12px 0;
            padding: 10px 12px;
            border: 1px solid #E2E8F0;
            border-radius: 8px;
            background: #FFFFFF;
            break-inside: avoid;
            page-break-inside: avoid;
            text-align: center;
          }
          .wmp-mermaid-card svg {
            max-width: 100%;
            max-height: 340px;
            width: auto;
            height: auto;
            display: block;
            margin: 0 auto;
          }
          .wmp-mermaid-card.wmp-xychart svg {
            max-height: 235px;
          }
          .wmp-chart-grid {
            display: flex;
            flex-wrap: nowrap;
            gap: 12px;
            margin: 10px 0;
            align-items: stretch;
            break-inside: avoid;
            page-break-inside: avoid;
          }
          .wmp-chart-grid .wmp-mermaid-card {
            flex: 1 1 0;
            min-width: 0;
            margin: 0;
            padding: 8px 10px;
            display: flex;
            align-items: center;
            justify-content: center;
          }
          .wmp-chart-grid .wmp-mermaid-card svg {
            max-height: 215px;
            width: 100%;
            height: auto;
          }
          .wmp-keep-together {
            break-inside: avoid;
            page-break-inside: avoid;
            margin-bottom: 10px;
          }
          .wmp-keep-together > h1:first-child,
          .wmp-keep-together > h2:first-child,
          .wmp-keep-together > h3:first-child,
          .wmp-keep-together > h4:first-child {
            margin-top: 14px;
          }
          .wmp-mermaid-fallback {
            text-align: left;
            font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
            font-size: 11px;
            white-space: pre-wrap;
            background: #F8F9FB;
            padding: 10px 12px;
            border-radius: 6px;
            color: #334155;
            margin: 0;
          }
          .wmp-math-block {
            margin: 14px 0;
            padding: 10px 14px;
            background: #FFFFFF;
            text-align: center;
            break-inside: avoid;
            page-break-inside: avoid;
            overflow: hidden;
          }
          .wmp-quote {
            margin: 12px 0;
            padding: 6px 14px;
            border-left: 3px solid #CBD5E1;
            color: #475569;
            background: #FAFAFB;
            border-radius: 0 6px 6px 0;
            break-inside: avoid;
            page-break-inside: avoid;
          }
          .wmp-callout {
            margin: 14px 0;
            padding: 11px 16px;
            border-left: 3.5px solid #2563EB;
            border-radius: 0 6px 6px 0;
            background: #F8FAFC;
            break-inside: avoid;
            page-break-inside: avoid;
          }
          .wmp-callout-title {
            font-size: 12.5px;
            font-weight: 700;
            margin-bottom: 4px;
          }
          .wmp-details {
            margin: 12px 0;
            padding: 10px 14px;
            border: 1px solid #E2E8F0;
            border-radius: 8px;
            background: #FAFAFB;
            break-inside: avoid;
            page-break-inside: avoid;
          }
          .wmp-details-title {
            font-weight: 600;
            font-size: 12.5px;
            margin-bottom: 4px;
            color: #1F2328;
          }
          table {
            width: 100%;
            border-collapse: collapse;
            margin: 16px 0;
            font-size: 11.8px;
            line-height: 1.55;
            table-layout: auto;
          }
          thead { display: table-header-group; }
          tr {
            break-inside: avoid;
            page-break-inside: avoid;
          }
          th, td {
            border-bottom: 1px solid #E5E7EB;
            padding: 8px 10px;
            text-align: left;
            vertical-align: top;
            word-break: break-word;
            overflow-wrap: anywhere;
          }
          th {
            background: #F4F6F8;
            border-top: 1px solid #CBD5E1;
            border-bottom: 1.5px solid #CBD5E1;
            font-weight: 600;
            color: #111827;
          }
          tbody tr:nth-child(even) td {
            background: #FAFBFC;
          }
          hr {
            border: none;
            border-top: 1px solid #E5E7EB;
            margin: 18px 0;
          }
          a { color: #0969DA; text-decoration: none; word-break: break-all; }
          .wmp-image {
            max-width: 100%;
            height: auto;
            border-radius: 6px;
            margin: 10px 0;
            break-inside: avoid;
          }
          .wmp-footnotes {
            margin-top: 16px;
            padding-top: 10px;
            border-top: 1px solid #EAECEF;
            font-size: 11.5px;
            color: #64748B;
          }
          .wmp-sources {
            margin-top: 14px;
            padding-top: 10px;
            border-top: 1px dashed #D8DEE4;
            font-size: 11.5px;
            color: #64748B;
          }
          .wmp-sources-title { font-weight: 600; margin-bottom: 4px; color: #334155; }
          .wmp-sources ul { margin: 0; padding-left: 18px; }
          .wmp-doc-footer {
            margin-top: 32px;
            padding-top: 12px;
            border-top: 1px solid #E5E7EB;
            font-size: 11px;
            color: #94A3B8;
            text-align: center;
          }
        </style>
        \(mermaidScriptTag)
        \(katexScriptTag)
        </head>
        <body>
        \(bodyHTML)
        <script>
        function wmpB64Decode(str) {
          const bin = atob(str);
          const bytes = new Uint8Array(bin.length);
          for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
          return new TextDecoder('utf-8').decode(bytes);
        }
        window.__wmpPrepareExport = async function() {
          let mermaidTotal = 0;
          let mermaidFailed = 0;
          let mathTotal = 0;

          if (typeof mermaid !== 'undefined') {
            mermaid.initialize({
              startOnLoad: false,
              theme: 'base',
              securityLevel: 'loose',
              flowchart: { curve: 'basis', padding: 10, nodeSpacing: 24, rankSpacing: 32, htmlLabels: true, useMaxWidth: true },
              themeVariables: {
                darkMode: false,
                background: '#FFFFFF',
                fontFamily: '-apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif',
                fontSize: '13px',
                primaryColor: '#EFF6FF',
                primaryTextColor: '#1E293B',
                primaryBorderColor: '#60A5FA',
                secondaryColor: '#F8FAFC',
                secondaryTextColor: '#334155',
                tertiaryColor: '#F1F5F9',
                tertiaryTextColor: '#334155',
                lineColor: '#64748B',
                textColor: '#1E293B',
                labelTextColor: '#334155',
                edgeLabelBackground: '#FFFFFF',
                clusterBkg: '#F8FAFC',
                clusterBorder: '#CBD5E1',
                xyChart: {
                  backgroundColor: '#FFFFFF',
                  titleColor: '#111827',
                  xAxisTitleColor: '#334155',
                  yAxisTitleColor: '#334155',
                  xAxisLabelColor: '#334155',
                  yAxisLabelColor: '#334155',
                  xAxisLineColor: '#94A3B8',
                  yAxisLineColor: '#94A3B8',
                  plotColorPalette: '#2563EB, #DC2626, #059669, #D97706, #7C3AED'
                }
              }
            });
          }

          const mermaidNodes = Array.from(document.querySelectorAll('.wmp-mermaid'));
          for (let i = 0; i < mermaidNodes.length; i++) {
            const node = mermaidNodes[i];
            mermaidTotal += 1;
            const raw = wmpB64Decode(node.getAttribute('data-code-b64') || '');
            if (typeof mermaid === 'undefined') {
              mermaidFailed += 1;
              node.innerHTML = '<pre class="wmp-mermaid-fallback"></pre>';
              node.querySelector('pre').textContent = raw;
              continue;
            }
            const id = 'exp_mmd_' + (i + 1);
            try {
              const res = await mermaid.render(id, raw);
              node.innerHTML = res.svg;
              const svgEl = node.querySelector('svg');
              if (svgEl) {
                svgEl.removeAttribute('height');
                // Mermaid v11 xychart-beta can double-escape '<' / '>' inside quoted legend labels.
                svgEl.querySelectorAll('text, tspan').forEach(el => {
                  const t = el.textContent;
                  if (t && t.includes('&')) {
                    el.textContent = t
                      .replace(/&lt;/g, '<')
                      .replace(/&gt;/g, '>')
                      .replace(/&amp;/g, '&')
                      .replace(/&quot;/g, '"');
                  }
                });
                try {
                  const b = svgEl.getBBox();
                  if (b && b.width > 0 && b.height > 0) {
                    const pad = 10;
                    svgEl.setAttribute('viewBox', `${Math.floor(b.x - pad)} ${Math.floor(b.y - pad)} ${Math.ceil(b.width + pad * 2)} ${Math.ceil(b.height + pad * 2)}`);
                  }
                } catch (_) {}
                svgEl.style.maxWidth = '100%';
                svgEl.style.height = 'auto';
                const card = node.closest('.wmp-mermaid-card');
                const isInGrid = Boolean(node.closest('.wmp-chart-grid'));
                const isXY = raw.trim().toLowerCase().startsWith('xychart');
                if (isXY && card) card.classList.add('wmp-xychart');
                if (isInGrid) {
                  svgEl.style.width = '100%';
                  svgEl.style.maxHeight = '215px';
                } else if (isXY) {
                  svgEl.style.width = 'auto';
                  svgEl.style.maxHeight = '235px';
                } else {
                  svgEl.style.width = 'auto';
                  svgEl.style.maxHeight = '340px';
                }
              }
            } catch (_) {
              mermaidFailed += 1;
              node.innerHTML = '<pre class="wmp-mermaid-fallback"></pre>';
              node.querySelector('pre').textContent = raw;
            } finally {
              const orphan = document.getElementById('d' + id);
              if (orphan && orphan.parentNode) orphan.parentNode.removeChild(orphan);
            }
          }

          const mathBlocks = Array.from(document.querySelectorAll('.wmp-math-block'));
          for (const node of mathBlocks) {
            mathTotal += 1;
            const latex = wmpB64Decode(node.getAttribute('data-latex-b64') || '');
            if (typeof katex !== 'undefined') {
              katex.render(latex, node, { displayMode: true, throwOnError: false, strict: false });
            } else {
              node.textContent = latex;
            }
          }

          const mathInlines = Array.from(document.querySelectorAll('.wmp-math-inline'));
          for (const node of mathInlines) {
            mathTotal += 1;
            const latex = wmpB64Decode(node.getAttribute('data-latex-b64') || '');
            if (typeof katex !== 'undefined') {
              katex.render(latex, node, { displayMode: false, throwOnError: false, strict: false });
            } else {
              node.textContent = latex;
            }
          }

          if (document.fonts && document.fonts.ready) {
            await Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 150))]);
          }
          void document.body.offsetHeight;
          await new Promise(r => setTimeout(r, 30));
          return { ok: true, mermaidTotal, mermaidFailed, mathTotal };
        };
        </script>
        </body>
        </html>
        """
    }

    // MARK: - Block & Inline HTML Rendering

    private static func isMermaidBlock(_ block: MarkdownBlock) -> Bool {
        if case .code(_, let lang, _) = block {
            return lang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "mermaid"
        }
        return false
    }

    private static func isXYChartBlock(_ block: MarkdownBlock) -> Bool {
        if case .code(_, let lang, let code) = block,
           lang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "mermaid" {
            return code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("xychart")
        }
        return false
    }

    private static func renderMermaidCardHTML(_ code: String) -> String {
        let b64 = Data(code.utf8).base64EncodedString()
        let isXY = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("xychart")
        let cls = isXY ? "wmp-mermaid-card wmp-xychart" : "wmp-mermaid-card"
        return "<div class=\"\(cls)\"><div class=\"wmp-mermaid\" data-code-b64=\"\(b64)\"></div></div>"
    }

    private static func renderMarkdownDocumentHTML(_ markdown: String) -> String {
        let doc = MarkdownParser.parseDocument(markdown)
        let blocks = doc.blocks
        var out: [String] = []
        out.reserveCapacity(blocks.count + 2)

        var idx = 0
        while idx < blocks.count {
            // Keep leading heading(s) bonded to their immediately following Mermaid chart (or 2-up chart pair)
            // so headings never get orphaned on the bottom of a PDF page leaving massive whitespace.
            if case .heading = blocks[idx] {
                var end = idx
                while end < blocks.count, case .heading = blocks[end] {
                    end += 1
                }
                if end < blocks.count && isMermaidBlock(blocks[end]) {
                    var groupHTML: [String] = []
                    for hIdx in idx..<end {
                        if case .heading(_, let level, let text) = blocks[hIdx] {
                            let clamped = max(1, min(4, level))
                            groupHTML.append("<h\(clamped)>\(renderInlineHTML(text))</h\(clamped)>")
                        }
                    }
                    if end + 1 < blocks.count && isXYChartBlock(blocks[end]) && isXYChartBlock(blocks[end + 1]),
                       case .code(_, _, let c1) = blocks[end],
                       case .code(_, _, let c2) = blocks[end + 1] {
                        groupHTML.append("<div class=\"wmp-chart-grid\">\(renderMermaidCardHTML(c1))\(renderMermaidCardHTML(c2))</div>")
                        idx = end + 2
                    } else if case .code(_, _, let c1) = blocks[end] {
                        groupHTML.append(renderMermaidCardHTML(c1))
                        idx = end + 1
                    }
                    out.append("<div class=\"wmp-keep-together\">\(groupHTML.joined(separator: "\n"))</div>")
                    continue
                }
            }

            // Pair two consecutive standalone xychart-beta charts side-by-side to cut vertical page waste in half.
            if idx + 1 < blocks.count && isXYChartBlock(blocks[idx]) && isXYChartBlock(blocks[idx + 1]),
               case .code(_, _, let c1) = blocks[idx],
               case .code(_, _, let c2) = blocks[idx + 1] {
                out.append("<div class=\"wmp-chart-grid\">\(renderMermaidCardHTML(c1))\(renderMermaidCardHTML(c2))</div>")
                idx += 2
                continue
            }

            let block = blocks[idx]
            idx += 1
            switch block {
            case .heading(_, let level, let text):
                let clamped = max(1, min(4, level))
                out.append("<h\(clamped)>\(renderInlineHTML(text))</h\(clamped)>")

            case .code(_, let language, let code):
                let lang = language.trimmingCharacters(in: .whitespacesAndNewlines)
                if lang.lowercased() == "mermaid" {
                    out.append(renderMermaidCardHTML(code))
                } else {
                    let label = lang.isEmpty ? "" : "<div class=\"wmp-code-lang\">\(escapeHTML(lang))</div>"
                    out.append("<div class=\"wmp-code-block\">\(label)<pre><code>\(escapeHTML(code))</code></pre></div>")
                }

            case .mathBlock(_, let latex):
                let b64 = Data(latex.utf8).base64EncodedString()
                out.append("<div class=\"wmp-math-block\" data-latex-b64=\"\(b64)\"></div>")

            case .callout(_, let kind, let title, let lines):
                let accent = kind.accentHex(isDark: false)
                let heading = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? kind.defaultTitle
                let body = lines.map { renderInlineHTML($0) }.joined(separator: "<br>")
                out.append("<div class=\"wmp-callout\" style=\"border-left-color:\(accent);\"><div class=\"wmp-callout-title\" style=\"color:\(accent);\">\(escapeHTML(heading))</div><div>\(body)</div></div>")

            case .details(_, let summary, let body):
                out.append("<div class=\"wmp-details\"><div class=\"wmp-details-title\">\(renderInlineHTML(summary))</div><div>\(renderMarkdownDocumentHTML(body))</div></div>")

            case .quote(_, let lines):
                let body = lines.map { renderInlineHTML($0) }.joined(separator: "<br>")
                out.append("<blockquote class=\"wmp-quote\">\(body)</blockquote>")

            case .taskItem(_, let checked, let text, let indent):
                let pad = max(0, indent) * 14
                let mark = checked ? "☑" : "☐"
                out.append("<div class=\"wmp-task\" style=\"padding-left:\(pad)px;\"><span class=\"wmp-marker\">\(mark)</span><div>\(renderInlineHTML(text))</div></div>")

            case .listItem(_, let marker, let text, let indent):
                let pad = max(0, indent) * 14
                let displayMarker = ChineseTypography.isOrderedMarker(marker) ? marker : "•"
                out.append("<div class=\"wmp-list-item\" style=\"padding-left:\(pad)px;\"><span class=\"wmp-marker\">\(escapeHTML(displayMarker))</span><div>\(renderInlineHTML(text))</div></div>")

            case .divider:
                out.append("<hr>")

            case .table(_, let headers, let rows):
                let colCount = max(headers.count, rows.map(\.count).max() ?? 0)
                guard colCount > 0 else { continue }
                var t = "<table><thead><tr>"
                for c in 0..<colCount {
                    let h = c < headers.count ? headers[c] : ""
                    t += "<th>\(renderInlineHTML(h))</th>"
                }
                t += "</tr></thead><tbody>"
                for row in rows {
                    t += "<tr>"
                    for c in 0..<colCount {
                        let cell = c < row.count ? row[c] : ""
                        t += "<td>\(renderInlineHTML(cell))</td>"
                    }
                    t += "</tr>"
                }
                t += "</tbody></table>"
                out.append(t)

            case .image(_, let alt, let url):
                if let safe = sanitizeURL(url) {
                    out.append("<div><img class=\"wmp-image\" src=\"\(escapeHTML(safe))\" alt=\"\(escapeHTML(alt))\"></div>")
                } else {
                    out.append("<p>\(escapeHTML(alt.isEmpty ? url : alt))</p>")
                }

            case .media(_, let media):
                if let safe = sanitizeURL(media.originalURL) {
                    out.append("<p><a href=\"\(escapeHTML(safe))\">[\(escapeHTML(media.provider.rawValue))] \(escapeHTML(media.title))</a></p>")
                } else {
                    out.append("<p>\(escapeHTML(media.title))</p>")
                }

            case .paragraph(_, let text):
                out.append("<p>\(renderInlineHTML(text))</p>")
            }
        }

        if !doc.footnotes.isEmpty {
            let fnItems = doc.footnotes.map { fn in
                "<div><strong>[\(escapeHTML(fn.id))]</strong> \(renderInlineHTML(fn.text))</div>"
            }.joined()
            out.append("<div class=\"wmp-footnotes\">\(fnItems)</div>")
        }

        return out.joined(separator: "\n")
    }

    private static func renderInlineHTML(_ raw: String) -> String {
        // Normalize safe <br> tags outside inline code spans before escaping.
        let s = Array(raw)
        var out = ""
        out.reserveCapacity(s.count + 16)
        var i = 0

        while i < s.count {
            let ch = s[i]

            // Inline code `...`
            if ch == "`" {
                var end = i + 1
                while end < s.count && s[end] != "`" { end += 1 }
                if end < s.count {
                    let code = String(s[(i + 1)..<end])
                    out += "<code class=\"wmp-code-inline\">\(escapeHTML(code))</code>"
                    i = end + 1
                    continue
                }
            }

            // Inline LaTeX $...$
            if ch == "$" && (i + 1 < s.count && s[i + 1] != "$") {
                var end = i + 1
                while end < s.count {
                    if s[end] == "$" && s[end - 1] != "\\" { break }
                    end += 1
                }
                if end < s.count && end > i + 1 {
                    let latex = String(s[(i + 1)..<end]).trimmingCharacters(in: .whitespaces)
                    if !latex.isEmpty {
                        let b64 = Data(latex.utf8).base64EncodedString()
                        out += "<span class=\"wmp-math-inline\" data-latex-b64=\"\(b64)\"></span>"
                        i = end + 1
                        continue
                    }
                }
            }

            // Safe <br> / <br/>
            if ch == "<" {
                let rem = String(s[i..<min(s.count, i + 6)]).lowercased()
                if rem.hasPrefix("<br/>") {
                    out += "<br>"
                    i += 5
                    continue
                } else if rem.hasPrefix("<br />") {
                    out += "<br>"
                    i += 6
                    continue
                } else if rem.hasPrefix("<br>") {
                    out += "<br>"
                    i += 4
                    continue
                }
            }

            // Footnote reference [^id]
            if ch == "[" && i + 2 < s.count && s[i + 1] == "^" {
                var end = i + 2
                while end < s.count && s[end] != "]" { end += 1 }
                if end < s.count && end > i + 2 {
                    let fid = String(s[(i + 2)..<end])
                    out += "<sup>[\(escapeHTML(fid))]</sup>"
                    i = end + 1
                    continue
                }
            }

            // Markdown link [label](url)
            if ch == "[" {
                var labelEnd = i + 1
                while labelEnd < s.count && s[labelEnd] != "]" { labelEnd += 1 }
                if labelEnd + 1 < s.count && s[labelEnd] == "]" && s[labelEnd + 1] == "(" {
                    var urlEnd = labelEnd + 2
                    while urlEnd < s.count && s[urlEnd] != ")" { urlEnd += 1 }
                    if urlEnd < s.count {
                        let label = String(s[(i + 1)..<labelEnd])
                        let urlStr = String(s[(labelEnd + 2)..<urlEnd])
                        if let safe = sanitizeURL(urlStr) {
                            out += "<a href=\"\(escapeHTML(safe))\">\(renderInlineHTML(label))</a>"
                        } else {
                            out += escapeHTML(label)
                        }
                        i = urlEnd + 1
                        continue
                    }
                }
            }

            // Bold **...**
            if ch == "*" && i + 1 < s.count && s[i + 1] == "*" {
                var end = i + 2
                while end + 1 < s.count && !(s[end] == "*" && s[end + 1] == "*") { end += 1 }
                if end + 1 < s.count {
                    let inner = String(s[(i + 2)..<end])
                    out += "<strong>\(renderInlineHTML(inner))</strong>"
                    i = end + 2
                    continue
                }
            }

            // Strikethrough ~~...~~
            if ch == "~" && i + 1 < s.count && s[i + 1] == "~" {
                var end = i + 2
                while end + 1 < s.count && !(s[end] == "~" && s[end + 1] == "~") { end += 1 }
                if end + 1 < s.count {
                    let inner = String(s[(i + 2)..<end])
                    out += "<del>\(renderInlineHTML(inner))</del>"
                    i = end + 2
                    continue
                }
            }

            // Italic *...* (no CJK synthetic italic)
            if ch == "*" {
                var end = i + 1
                while end < s.count && s[end] != "*" { end += 1 }
                if end < s.count && end > i + 1 {
                    let inner = String(s[(i + 1)..<end])
                    if ChineseTypography.shouldApplyItalic(to: inner, requestedItalic: true) {
                        out += "<em>\(renderInlineHTML(inner))</em>"
                    } else {
                        out += renderInlineHTML(inner)
                    }
                    i = end + 1
                    continue
                }
            }

            switch ch {
            case "&": out.append("&amp;")
            case "<": out.append("&lt;")
            case ">": out.append("&gt;")
            case "\"": out.append("&quot;")
            case "'": out.append("&#39;")
            case "\n": out.append("<br>")
            default: out.append(ch)
            }
            i += 1
        }
        return out
    }
}
