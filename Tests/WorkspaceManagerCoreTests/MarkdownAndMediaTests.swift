import Foundation
import WorkspaceManagerCore

enum MarkdownAndMediaTests {
    static func run() throws {
        // 1. Full Markdown block parsing
        let md = """
        # 架构总览

        正文包含行内公式 $E = mc^2$ 和脚注引用[^1]。

        $$
        \\sum_{i=1}^{n} x_i = S
        $$

        > [!WARNING] 注意事项
        > 请检查 `TIME_WAIT` 状态。

        <details>
        <summary>查看完整配置</summary>
        port = 8080
        </details>

        - [ ] 待办一
        - [x] 已完成二
        - [TCP 状态讲解](https://www.youtube.com/watch?v=SJFIJPQrqKM)

        ![架构图](https://example.com/arch.png)

        | 模块 | 状态 |
        | --- | --- |
        | Core | 正常 |

        ```mermaid
        flowchart TD
          A --> B
        ```

        [^1]: 这是参考说明
            第二行续写
        """

        let doc = MarkdownParser.parseDocument(md)
        expectEqual(doc.footnotes.count, 1, "footnote definition parsed")
        expectEqual(doc.footnotes[0].id, "1", "footnote id")
        expect(doc.footnotes[0].text.contains("第二行续写"), "multi-line footnote joined")

        expect(doc.blocks.contains { if case .heading(_, 1, "架构总览") = $0 { return true }; return false }, "heading parsed")
        expect(doc.blocks.contains { if case .mathBlock(_, let l) = $0 { return l.contains("\\sum") }; return false }, "mathBlock parsed")
        expect(doc.blocks.contains {
            if case .callout(_, .warning, let title, let lines) = $0 {
                return title == "注意事项" && lines.count == 1
            }
            return false
        }, "callout block parsed")
        expect(doc.blocks.contains {
            if case .details(_, let summary, let body) = $0 {
                return summary == "查看完整配置" && body == "port = 8080"
            }
            return false
        }, "details block parsed")
        expect(doc.blocks.contains { if case .taskItem(_, false, "待办一", 0) = $0 { return true }; return false }, "unchecked taskItem")
        expect(doc.blocks.contains { if case .taskItem(_, true, "已完成二", 0) = $0 { return true }; return false }, "checked taskItem")
        expect(doc.blocks.contains {
            if case .media(_, let media) = $0 {
                return media.provider == .youtube && media.videoId == "SJFIJPQrqKM"
            }
            return false
        }, "youtube media extracted from list item")
        expect(doc.blocks.contains { if case .image(_, "架构图", "https://example.com/arch.png") = $0 { return true }; return false }, "standalone image parsed")
        expect(doc.blocks.contains { if case .table(_, ["模块", "状态"], [["Core", "正常"]]) = $0 { return true }; return false }, "table parsed")
        expect(doc.blocks.contains { if case .code(_, "mermaid", _) = $0 { return true }; return false }, "mermaid code block parsed")
        print("  [PASS] markdown_document_parser")

        // 2. MediaLinkParser
        let yt1 = MediaLinkParser.parse(urlString: "https://youtu.be/UpUd5zEUUgI", title: "Demo")
        expectEqual(yt1?.provider, .youtube, "youtu.be provider")
        expectEqual(yt1?.videoId, "UpUd5zEUUgI", "youtu.be videoId")
        expectEqual(yt1?.title, "Demo", "youtu.be title")

        let yt2 = MediaLinkParser.parse(urlString: "https://www.youtube.com/shorts/abc123xyz")
        expectEqual(yt2?.videoId, "abc123xyz", "youtube shorts")

        let bili = MediaLinkParser.parse(urlString: "https://www.bilibili.com/video/BV1xx411c7mD/")
        expectEqual(bili?.provider, .bilibili, "bilibili provider")
        expectEqual(bili?.videoId, "BV1xx411c7mD", "bilibili BV id")

        let dupText = "看 [视频](https://www.youtube.com/watch?v=SJFIJPQrqKM) 和 https://youtu.be/SJFIJPQrqKM"
        expectEqual(MediaLinkParser.extractAll(from: dupText).count, 1, "extractAll deduplicates same videoId")
        print("  [PASS] media_link_parser")

        // 3. InlineLaTeXFormatter
        expectEqual(InlineLaTeXFormatter.formatInline("\\alpha + \\beta \\le \\infty"), "α + β ≤ ∞", "greek and relation symbols")
        expectEqual(InlineLaTeXFormatter.formatInline("x^2 + y_i"), "x² + yᵢ", "superscript and subscript")
        expectEqual(InlineLaTeXFormatter.formatInline("\\frac{a}{b} + \\sqrt{x}"), "(a)/(b) + √(x)", "frac and sqrt")
        print("  [PASS] inline_latex_formatter")

        // 4. Parser cache consistency
        let cachedDoc = MarkdownParser.parseDocument(md)
        expectEqual(cachedDoc, doc, "cached parseDocument matches uncached result")
        print("  [PASS] markdown_cache_consistency")

        // 5. Table row splitting with escaped pipes
        let cells = MarkdownParser.splitTableRow("| 61.1<br>证件 | a \\| b | `c` |")
        expectEqual(cells, ["61.1<br>证件", "a | b", "`c`"], "splitTableRow preserves escaped pipes")
        print("  [PASS] table_row_escaped_pipes")
    }
}
