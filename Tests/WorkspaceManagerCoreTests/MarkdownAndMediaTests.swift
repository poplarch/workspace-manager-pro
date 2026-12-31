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

        // 6. ChineseTypography rules
        expect(ChineseTypography.containsCJK("你好"), "detects Han ideographs")
        expect(ChineseTypography.containsCJK("「引号」"), "detects CJK punctuation")
        expect(!ChineseTypography.containsCJK("Hello World 123"), "pure Latin is not CJK")

        expect(!ChineseTypography.shouldApplyItalic(to: "这段中文不应该斜体", requestedItalic: true), "disables faux-italic on CJK")
        expect(!ChineseTypography.shouldApplyItalic(to: "Mixed 中文 text", requestedItalic: true), "disables faux-italic on mixed CJK-Latin")
        expect(ChineseTypography.shouldApplyItalic(to: "Craft", requestedItalic: true), "keeps true italic on pure Latin")
        expect(!ChineseTypography.shouldApplyItalic(to: "Craft", requestedItalic: false), "respects requestedItalic false")

        expectEqual(ChineseTypography.lineSpacing(for: 16), 8, "16px font gets 8pt lineSpacing (~1.7x)")
        expectEqual(ChineseTypography.tracking(for: 16), 0.25, "body tracking for CJK breathing room")
        expectEqual(ChineseTypography.comfortableReadingWidth, 740, "golden reading measure")

        let firstH2 = ChineseTypography.headingSpacing(level: 2, isFirstBlock: true)
        expectEqual(firstH2.top, 0, "first heading has no extra top margin")
        let innerH2 = ChineseTypography.headingSpacing(level: 2, isFirstBlock: false)
        expect(innerH2.top > innerH2.bottom * 4, "heading follows Gestalt top-heavy spacing")

        expect(ChineseTypography.isOrderedMarker("1."), "numeric ordered marker")
        expect(ChineseTypography.isOrderedMarker("12."), "multi-digit ordered marker")
        expect(!ChineseTypography.isOrderedMarker("•"), "bullet is not ordered")
        expect(ChineseTypography.markerColumnWidth(for: "12.", fontSize: 16) > ChineseTypography.markerColumnWidth(for: "•", fontSize: 16), "numeric marker reserves wider column")

        expectEqual(ChineseTypography.tableColumnWidth(preferredWidth: 500, isLongTextColumn: true), 420, "long table column capped at 420")
        expectEqual(ChineseTypography.tableColumnWidth(preferredWidth: 500, isLongTextColumn: false), 280, "regular table column capped at 280")
        expectEqual(ChineseTypography.tableColumnWidth(preferredWidth: 40, isLongTextColumn: false), 88, "minimum table column floor 88")

        let fitted = ChineseTypography.fittedTableColumnWidths(
            preferredWidths: [190, 170, 420],
            containerWidth: 680,
            allowHorizontalScroll: false
        )
        expect(fitted.reduce(0, +) <= 680, "3-col table must fit inside card width without clipping")
        expect(fitted.allSatisfy { $0 >= 84 }, "compressed columns keep readable minimum floor")
        expect(fitted[2] > fitted[0] && fitted[2] > fitted[1], "longest prose column stays widest")

        let untouched = ChineseTypography.fittedTableColumnWidths(
            preferredWidths: [120, 140, 200],
            containerWidth: 680,
            allowHorizontalScroll: false
        )
        expectEqual(untouched, [120, 140, 200], "fitting table keeps preferred widths")

        let wideScroll = ChineseTypography.fittedTableColumnWidths(
            preferredWidths: [200, 200, 200, 200, 200],
            containerWidth: 680,
            allowHorizontalScroll: true
        )
        expectEqual(wideScroll, [200, 200, 200, 200, 200], "5+ col scrollable table preserves widths")

        expectEqual(ChineseTypography.blockSpacing, 12, "calm block spacing")
        expectEqual(ChineseTypography.listItemSpacing, 8, "breathing list spacing")
        expectEqual(ChineseTypography.inlineCodeFontSize(for: 16), 14, "inline code scales optically to 0.88em")

        // Diagram inline fit rules: never crop, never upscale
        let smallFit = ChineseTypography.fittedDiagramSize(
            naturalSize: CGSize(width: 400, height: 220),
            maxWidth: 680,
            maxHeight: 620
        )
        expectEqual(smallFit.size, CGSize(width: 400, height: 220), "small diagram keeps natural size")
        expectEqual(smallFit.scale, 1.0, "small diagram is never upscaled")
        expect(!ChineseTypography.shouldOfferActualSizeToggle(fitScale: smallFit.scale), "no 1:1 toggle needed for unscaled diagram")

        let wideFit = ChineseTypography.fittedDiagramSize(
            naturalSize: CGSize(width: 1360, height: 340),
            maxWidth: 680,
            maxHeight: 620
        )
        expectEqual(wideFit.size, CGSize(width: 680, height: 170), "wide diagram fits card width cleanly")
        expect(wideFit.scale == 0.5, "wide diagram scales proportionally")
        expect(ChineseTypography.shouldOfferActualSizeToggle(fitScale: wideFit.scale), "offers 1:1 toggle when shrunk noticeably")

        let tallFit = ChineseTypography.fittedDiagramSize(
            naturalSize: CGSize(width: 760, height: 1240),
            maxWidth: 680,
            maxHeight: 620
        )
        expectEqual(tallFit.size, CGSize(width: 380, height: 620), "tall diagram fits maxHeight without clipping top/bottom")
        expect(tallFit.scale == 0.5, "tall diagram preserves aspect ratio")
        expect(ChineseTypography.shouldOfferActualSizeToggle(fitScale: tallFit.scale), "offers 1:1 toggle for tall shrunk diagram")

        // Adaptive Markdown table fitting with optional 1:1 width toggle
        let smallTable = ChineseTypography.planTableDisplay(
            preferredWidths: [100, 140, 180],
            containerWidth: 684,
            forceActualWidth: false
        )
        expect(!smallTable.usesHorizontalScroll, "small 3-col table never scrolls")
        expect(!smallTable.canToggleActualWidth, "small 3-col table hides 1:1 toggle")
        expectEqual(smallTable.cellHorizontalPadding, 14, "comfortable padding for uncrowded table")
        expect(smallTable.columnWidths.reduce(0, +) <= 684, "small table stays within container")

        let fiveCol = ChineseTypography.planTableDisplay(
            preferredWidths: [66, 130, 140, 210, 230],
            containerWidth: 684,
            forceActualWidth: false
        )
        expect(!fiveCol.usesHorizontalScroll, "5-col table defaults to adaptive page fit without horizontal drag")
        expect(fiveCol.canToggleActualWidth, "compressed 5-col table offers 1:1 width toggle")
        expect(fiveCol.columnWidths.reduce(0, +) <= 684, "fitted 5-col table fits strictly inside containerWidth")
        expectEqual(fiveCol.cellHorizontalPadding, 10, "compact padding for compressed table")

        let fiveColActual = ChineseTypography.planTableDisplay(
            preferredWidths: [66, 130, 140, 210, 230],
            containerWidth: 684,
            forceActualWidth: true
        )
        expect(fiveColActual.usesHorizontalScroll, "1:1 mode enables horizontal scrolling")
        expect(fiveColActual.canToggleActualWidth, "1:1 mode keeps toggle to switch back to fit")
        expectEqual(fiveColActual.columnWidths, [66, 130, 140, 210, 230], "1:1 mode preserves natural column widths")

        let eightCol = ChineseTypography.planTableDisplay(
            preferredWidths: [90, 120, 140, 150, 160, 170, 180, 190],
            containerWidth: 684,
            forceActualWidth: false
        )
        expect(!eightCol.usesHorizontalScroll, "wide 8-col table defaults to fit mode")
        expect(eightCol.canToggleActualWidth, "wide 8-col table offers 1:1 toggle")
        expect(eightCol.columnWidths.reduce(0, +) <= 684, "wide 8-col table fits strictly inside containerWidth")

        print("  [PASS] chinese_typography_rules")
    }
}
