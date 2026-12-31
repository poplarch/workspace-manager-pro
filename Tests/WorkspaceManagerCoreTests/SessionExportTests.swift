import Foundation
import PDFKit
import WorkspaceManagerCore

enum SessionExportTests {
    static func run() throws {
        testSuggestedFilename()
        testURLAndHTMLEscaping()
        testExportMarkdown()
        testExportHTML()
        testPDFBookmarksGeneration()
        try testPDFBookmarkInjection()
        testMarkdownHeadingAlignment()
        testSourceHygieneContract()
    }

    private static func testSuggestedFilename() {
        expectEqual(
            AISessionExporter.suggestedFilename(title: "2026 体检报告分析", format: .markdown),
            "2026 体检报告分析.md",
            "clean Chinese title preserved"
        )
        expectEqual(
            AISessionExporter.suggestedFilename(title: "a/b\\c:d*e?f\"g<h>i|j", format: .pdf),
            "a-b-c-d-e-f-g-h-i-j.pdf",
            "illegal filename characters sanitized"
        )
        expectEqual(
            AISessionExporter.suggestedFilename(title: "   ...  \n\t ", format: .markdown),
            "AI会话.md",
            "blank/dot-only title falls back to AI会话"
        )
        let longTitle = String(repeating: "测", count: 90)
        let longName = AISessionExporter.suggestedFilename(title: longTitle, format: .pdf)
        expect(longName.hasSuffix(".pdf"), "long filename keeps extension")
        expect(longName.dropLast(4).count <= 60, "long filename stem capped at 60 chars")
        print("  [PASS] export_suggested_filename")
    }

    private static func testURLAndHTMLEscaping() {
        expectEqual(
            AISessionExporter.escapeHTML("<script>alert(\"x\" & 'y')</script>"),
            "&lt;script&gt;alert(&quot;x&quot; &amp; &#39;y&#39;)&lt;/script&gt;",
            "escapeHTML escapes all special HTML characters"
        )
        expectEqual(AISessionExporter.sanitizeURL("https://example.com/a?b=1"), "https://example.com/a?b=1", "https allowed")
        expectEqual(AISessionExporter.sanitizeURL("http://example.com"), "http://example.com", "http allowed")
        expect(AISessionExporter.sanitizeURL("javascript:alert(1)") == nil, "javascript scheme blocked")
        expect(AISessionExporter.sanitizeURL("data:text/html,hi") == nil, "data scheme blocked")
        expect(AISessionExporter.sanitizeURL("file:///etc/passwd") == nil, "file scheme blocked")
        print("  [PASS] export_url_and_html_escaping")
    }

    private static func makeSampleSession() -> AIChatSession {
        let userMsg = AIMessage(
            role: .user,
            content: "帮我总结体检报告",
            attachments: [
                AIAttachment(path: "/Users/demo/Secret/2026体检.pdf", name: "2026体检.pdf", sizeStr: "3.2 MB", isDirectory: false, exists: true)
            ],
            timestamp: 1_798_688_000
        )
        let rawReply = """
        # 核心结论

        血脂指标需要重点关注，参考公式 $E = mc^2$ 与 `<script>bad()</script>`。

        ```mermaid
        flowchart LR
            A["饮食"] --> B["指标改善"]
        ```

        | 维度 | 指标 | 现状 | 3个月目标 | 长期目标 |
        | --- | --- | --- | --- | --- |
        | 血脂 | TG | 2.19 | < 1.50 | < 1.20 |

        > [!WARNING]
        > 需要定期复查

        $$
        x^2 + y^2 = z^2
        $$

        - [x] 控制糖分
        - [ ] 每周运动

        <details><summary>更多细节</summary>补充内容</details>

        参见脚注[^1]。

        [^1]: 体检指南 2026
        """
        let assistantMsg = AIMessage(
            role: .assistant,
            content: rawReply,
            thinking: "SECRET_INTERNAL_THINKING_DO_NOT_EXPORT",
            sources: [
                AIGroundingSource(title: "健康指南", url: "https://example.com/health"),
                AIGroundingSource(title: "恶意链接", url: "javascript:alert(1)")
            ],
            modelId: "gemini-helium",
            timestamp: 1_798_688_052,
            durationMs: 52_600
        )
        let emptyPlaceholder = AIMessage(role: .assistant, content: "", thinking: "ORPHAN_THINKING")
        return AIChatSession(
            title: "2026 体检报告分析",
            updatedAt: 1_798_688_052,
            messages: [userMsg, assistantMsg, emptyPlaceholder]
        )
    }

    private static func testExportMarkdown() {
        let session = makeSampleSession()
        let md = AISessionExporter.exportMarkdown(session: session)
        expect(md.hasPrefix("# 2026 体检报告分析"), "markdown starts with session title heading")
        expect(md.contains("## 目录"), "markdown includes cross-platform clickable TOC")
        expect(md.contains("(#q1)"), "TOC links to explicit anchor #q1")
        expect(md.contains("<a id=\"q1\"></a>"), "question emits explicit anchor #q1")
        expect(md.contains("## 提问 1："), "question is a level-2 heading for outline sidebars")
        expect(md.contains("**助手**"), "assistant attribution avoids cluttering heading outline")
        expect(!md.contains("## 助手"), "assistant attribution is not a level-2 heading")
        expect(md.contains("### 核心结论"), "assistant H1 aligns cleanly to H3 under ## 提问 1")
        expect(md.contains("52.6s"), "includes duration metadata")
        expect(md.contains("gemini-helium"), "includes model id metadata")
        expect(md.contains("2026体检.pdf"), "includes attachment name")
        expect(!md.contains("/Users/demo/Secret/2026体检.pdf"), "omits local absolute path by default")
        expect(!md.contains("SECRET_INTERNAL_THINKING_DO_NOT_EXPORT"), "never exports assistant thinking")
        expect(!md.contains("ORPHAN_THINKING"), "never exports empty placeholder thinking")
        expect(md.contains("```mermaid"), "preserves mermaid code block verbatim")
        expect(md.contains("| 维度 | 指标 | 现状 | 3个月目标 | 长期目标 |"), "preserves markdown table verbatim")
        expect(md.contains("[健康指南](https://example.com/health)"), "includes valid source link")
        expect(!md.contains("javascript:alert(1)"), "filters unsafe source link")

        let mdWithPaths = AISessionExporter.exportMarkdown(session: session, includeLocalPaths: true)
        expect(mdWithPaths.contains("/Users/demo/Secret/2026体检.pdf"), "includes local path when explicitly requested")
        print("  [PASS] export_markdown")
    }

    private static func testExportHTML() {
        let session = makeSampleSession()
        let html = AISessionExporter.exportHTML(
            session: session,
            mermaidScriptTag: "<script>/*mmd*/</script>",
            katexStyleTag: "<style>/*katex*/</style>",
            katexScriptTag: "<script>/*katex*/</script>"
        )
        expect(html.contains("<!doctype html>"), "emits full HTML5 document")
        expect(html.contains("@page"), "defines print @page rule")
        expect(html.contains("A4"), "targets A4 page size")
        expect(html.contains("break-inside: avoid"), "prevents split diagrams/rows across pages")
        expect(html.contains("background: #FFFFFF"), "forces light print background")
        expect(html.contains("padding: 56px 64px 64px 64px"), "gives generous editorial whitespace margins around continuous PDF")
        expect(html.contains("line-height: 1.75"), "uses relaxed CJK editorial line-height")
        expect(html.contains("@media print"), "resets outer padding for physical A4 printing")
        expect(html.contains("wmp-doc-footer"), "includes subtle editorial document footer")
        expect(!html.contains("SECRET_INTERNAL_THINKING_DO_NOT_EXPORT"), "never exports thinking in PDF HTML")
        expect(!html.contains("ORPHAN_THINKING"), "never exports empty placeholder thinking in PDF HTML")
        expect(!html.contains("/Users/demo/Secret/2026体检.pdf"), "does not leak local absolute paths into PDF HTML")
        expect(html.contains("2026体检.pdf"), "includes attachment name in PDF HTML")
        expect(!html.contains("<script>bad()</script>"), "escapes raw script tags in inline code/prose")
        expect(html.contains("class=\"wmp-mermaid\""), "emits mermaid container")
        expect(html.contains("data-code-b64="), "base64-encodes mermaid payload safely")
        expect(html.contains("class=\"wmp-math-block\""), "emits display math container")
        expect(html.contains("class=\"wmp-math-inline\""), "emits inline math container")
        expect(html.contains("<table>"), "renders markdown table")
        expect(html.contains("width: 100%"), "table fits printable page width")
        expect(html.contains("wmp-callout"), "renders callout block")
        expect(html.contains("class=\"wmp-task\""), "renders task checkbox")
        expect(html.contains("体检指南 2026"), "renders footnotes")
        expect(html.contains("https://example.com/health"), "renders safe source link")
        expect(!html.contains("javascript:alert(1)"), "blocks unsafe links in HTML")
        expect(html.contains("'d' + id"), "cleans up leaked mermaid error DOM nodes")
        expect(html.contains("window.__wmpPrepareExport"), "exposes async prepare hook for PDF renderer")
        expect(html.contains("提问 1"), "renders sequential question label for deterministic PDF bookmarking")
        expect(html.contains("wmp-keep-together"), "keeps headings bonded with their following Mermaid chart to prevent orphaned titles")
        expect(html.contains("plotColorPalette"), "sets high-contrast xyChart color palette for PDF charts")
        expect(html.contains("replace(/&lt;/g"), "decodes Mermaid v11 double-escaped HTML entities in chart legends")

        // Consecutive xychart-beta blocks pair side-by-side in a 2-column grid
        let pairMD = """
        ### 体型变化

        ```mermaid
        xychart-beta
          title "腰围"
          x-axis ["2024", "2025"]
          bar "腰围" [86, 84]
        ```

        ```mermaid
        xychart-beta
          title "体脂率"
          x-axis ["2024", "2025"]
          line "体脂率" [24, 23]
        ```
        """
        let pairSession = AIChatSession(title: "Pair", updatedAt: 1_798_688_000, messages: [AIMessage(role: .assistant, content: pairMD)])
        let pairHTML = AISessionExporter.exportHTML(session: pairSession, mermaidScriptTag: "", katexStyleTag: "", katexScriptTag: "")
        expect(pairHTML.contains("wmp-chart-grid"), "pairs consecutive xychart-beta charts side-by-side")
        expect(pairHTML.contains("wmp-xychart"), "tags xychart cards for compact print height")
        print("  [PASS] export_html")
    }

    private static func testPDFBookmarksGeneration() {
        expectEqual(
            AISessionExporter.bookmarkTitle(from: "第一行\n\n  第二行\t内容", maxLength: 30),
            "第一行 第二行 内容",
            "collapses newlines and repeated spaces"
        )
        let longPrompt = String(repeating: "健", count: 50)
        let truncated = AISessionExporter.bookmarkTitle(from: longPrompt, maxLength: 20)
        expect(truncated.hasSuffix("…"), "truncated bookmark uses typographic ellipsis")
        expectEqual(truncated.count, 21, "truncated bookmark respects maxLength + ellipsis")
        expectEqual(
            AISessionExporter.bookmarkTitle(from: "   \n ", fallbackName: "2026体检.pdf"),
            "附件：2026体检.pdf",
            "empty prompt falls back to attachment name"
        )
        expectEqual(
            AISessionExporter.bookmarkTitle(from: "   ", fallbackName: nil),
            "附件提问",
            "empty prompt without attachment falls back cleanly"
        )

        let u1 = AIMessage(role: .user, content: "分析三年体检报告")
        let a1 = AIMessage(role: .assistant, content: "好的，这是分析")
        let uEmpty = AIMessage(role: .user, content: "   ")
        let u2 = AIMessage(role: .user, content: "请用图表展示目标")
        let sess = AIChatSession(title: "测试", updatedAt: 1_798_688_000, messages: [u1, a1, uEmpty, u2])
        let bookmarks = AISessionExporter.buildBookmarks(for: sess)
        expectEqual(bookmarks.count, 2, "only non-empty user prompts become bookmarks")
        expectEqual(bookmarks[0].marker, "提问 1", "first bookmark marker")
        expectEqual(bookmarks[1].marker, "提问 2", "second bookmark marker")
        expect(bookmarks[0].title.contains("1. 分析三年体检报告"), "first bookmark title numbered cleanly")
        expect(bookmarks[1].title.contains("2. 请用图表展示目标"), "second bookmark title numbered cleanly")
        print("  [PASS] export_pdf_bookmarks_generation")
    }

    private static func testPDFBookmarkInjection() throws {
        try withTempDir { dir in
            let pdfURL = dir.appendingPathComponent("sample.pdf")
            var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
            let maybeCtx = CGContext(pdfURL as CFURL, mediaBox: &mediaBox, nil)
            expect(maybeCtx != nil, "creates CGContext PDF for bookmark test")
            guard let ctx = maybeCtx else { return }
            let pages = [
                "Question 1 Alpha Body",
                "Question 2 Beta Body",
                "Question 3 Gamma Body"
            ]
            for text in pages {
                ctx.beginPDFPage(nil)
                let attr = NSAttributedString(string: text)
                let line = CTLineCreateWithAttributedString(attr)
                ctx.textPosition = CGPoint(x: 50, y: 760)
                CTLineDraw(line, ctx)
                ctx.endPDFPage()
            }
            ctx.closePDF()

            let bookmarks = [
                PDFBookmarkItem(index: 1, marker: "Question 1", title: "1. 体检报告核心结论"),
                PDFBookmarkItem(index: 2, marker: "Question 2", title: "2. 用图表展示调整目标"),
                PDFBookmarkItem(index: 3, marker: "Question 3", title: "3. 一科多查挂号策略")
            ]
            let injectedCount = AISessionExporter.injectPDFBookmarks(pdfURL: pdfURL, bookmarks: bookmarks)
            expectEqual(injectedCount, 3, "injects all 3 bookmarks")

            let maybeDoc = PDFDocument(url: pdfURL)
            expect(maybeDoc != nil, "reopens PDF after bookmark injection")
            let root = maybeDoc?.outlineRoot
            expect(root != nil, "reopened PDF contains outlineRoot")
            guard let reopened = maybeDoc, let outline = root else { return }
            expectEqual(outline.numberOfChildren, 3, "PDF outline has 3 top-level bookmarks")
            for idx in 0..<3 {
                let child = outline.child(at: idx)
                expectEqual(child?.label, bookmarks[idx].title, "bookmark \(idx) label preserved")
                let destPage = child?.destination?.page
                let destIdx = destPage.map { reopened.index(for: $0) }
                expectEqual(destIdx, idx, "bookmark \(idx) jumps to exact page \(idx)")
            }
        }
        print("  [PASS] export_pdf_bookmark_injection")
    }

    private static func testMarkdownHeadingAlignment() {
        let sample = """
        # 一级标题
        正文内容

        ## 二级标题

        ```python
        # 这是代码注释，不能被改写
        def foo():
            return 1
        ```

        ~~~bash
        # 这也是代码注释，不能被改写
        echo hi
        ~~~

        ##### 五级标题
        ###### 六级标题
        """
        let aligned = AISessionExporter.alignAssistantHeadings(sample, baseLevel: 3)
        expect(aligned.contains("### 一级标题"), "H1 shifts to H3")
        expect(aligned.contains("#### 二级标题"), "H2 shifts to H4")
        expect(aligned.contains("\n# 这是代码注释，不能被改写\n"), "python fence comment preserved verbatim")
        expect(aligned.contains("\n# 这也是代码注释，不能被改写\n"), "tilde fence comment preserved verbatim")
        expect(aligned.contains("###### 五级标题"), "deep heading clamped to H6")
        expect(aligned.contains("###### 六级标题"), "H6 stays clamped at H6")

        let h2Start = "## 一、总体\n\n### 1. 血脂"
        expectEqual(
            AISessionExporter.alignAssistantHeadings(h2Start, baseLevel: 3),
            "### 一、总体\n\n#### 1. 血脂",
            "H2-based reply shifts by +1 to start at H3"
        )

        let h3Start = "### 已是三级\n\n#### 四级"
        expectEqual(
            AISessionExporter.alignAssistantHeadings(h3Start, baseLevel: 3),
            h3Start,
            "H3-based reply stays untouched"
        )
        print("  [PASS] export_markdown_heading_alignment")
    }

    private static func testSourceHygieneContract() {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let proDir = repoRoot.appendingPathComponent("Sources/WorkspaceManagerPro")
        let serviceSource = (try? String(contentsOf: proDir.appendingPathComponent("SessionExportService.swift"), encoding: .utf8)) ?? ""
        expect(!serviceSource.isEmpty, "SessionExportService.swift exists")
        expect(!serviceSource.contains("NSAlert("), "SessionExportService uses AppAlertPresenter")
        expect(serviceSource.contains("workerWindowIdentifier"), "SessionExportService tags temporary window as worker")
        expect(serviceSource.contains("webViewWebContentProcessDidTerminate"), "SessionExportService handles WebContent crash cleanly")
        expect(!serviceSource.contains("DiagramRenderWorker.shared"), "SessionExportService stays isolated from live DiagramRenderWorker")
        expect(serviceSource.contains("printOperation(with:"), "SessionExportService uses NSPrintOperation for true A4 multi-page PDFs")
        expect(serviceSource.contains("verticalPagination = .automatic"), "SessionExportService enables automatic vertical pagination")
        expect(serviceSource.contains("jobSavingURL"), "SessionExportService saves PDF directly without print dialog")
        expect(serviceSource.contains("injectPDFBookmarks"), "SessionExportService injects user-prompt PDF outline bookmarks")
        expect(serviceSource.contains("isReleasedWhenClosed = false"), "SessionExportService must disable isReleasedWhenClosed to prevent ARC double-release crash")
        let workerSource = (try? String(contentsOf: proDir.appendingPathComponent("DiagramRenderWorker.swift"), encoding: .utf8)) ?? ""
        expect(workerSource.contains("isReleasedWhenClosed = false"), "DiagramRenderWorker must disable isReleasedWhenClosed before closing window on reset")

        let sidebarSource = (try? String(contentsOf: proDir.appendingPathComponent("AIAssistantSidebar.swift"), encoding: .utf8)) ?? ""
        expect(sidebarSource.contains("导出为 Markdown…"), "sidebar context menu exposes Markdown export")
        expect(sidebarSource.contains("导出为 PDF…"), "sidebar context menu exposes PDF export")

        let viewSource = (try? String(contentsOf: proDir.appendingPathComponent("AIAssistantView.swift"), encoding: .utf8)) ?? ""
        expect(viewSource.contains("导出为 Markdown…"), "top overflow menu exposes Markdown export")
        expect(viewSource.contains("导出为 PDF…"), "top overflow menu exposes PDF export")
        print("  [PASS] export_source_hygiene_contract")
    }
}
