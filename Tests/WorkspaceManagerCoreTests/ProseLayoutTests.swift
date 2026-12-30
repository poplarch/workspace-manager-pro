import AppKit
import Foundation
import WorkspaceManagerCore

enum ProseLayoutTests {
    static func run() throws {
        let light = ThemePalette.githubLight
        let dark = ThemePalette.ideaDark

        testNestedListBeforeTableNoOverflow(palette: light)
        testLongTechnicalArticleBeforeFooter(palette: light)
        testFullArticleWithHeadingsQuoteDividerAndLists(palette: light)
        testNestedListBeforeMermaid(palette: light)
        testMultiLineCalloutProse(palette: light)
        testWidthResponsivenessAndCache(palette: light)
        testInlineFormattingAndNoCJKFauxItalic(light: light, dark: dark)
        testSearchHighlightActiveAndNormal(palette: light)
        testEmptyAndEdgeCases(palette: light)
        testDecorationRectsStayInBoundsAndDoNotOverlap(palette: light)
        testMarkdownBareURLRange()
    }

    private static func assertNoClipping(
        markdown: String,
        palette: ThemePalette,
        fontSize: CGFloat = 15,
        widths: [CGFloat] = [360, 560, 680, 900],
        label: String
    ) -> MarkdownProseLayoutEngine.BuildOutput {
        let blocks = MarkdownParser.parseBlocks(markdown)
        let built = MarkdownProseLayoutEngine.build(
            blocks: blocks,
            palette: palette,
            fontSize: fontSize,
            baseColorHex: palette.isDark ? palette.text : "#333A42"
        )
        let len = built.attributed.length
        for r in built.decorations.quoteRanges {
            expect(r.location >= 0 && NSMaxRange(r) <= len, "\(label): quote range in bounds")
        }
        for r in built.decorations.dividerRanges {
            expect(r.location >= 0 && NSMaxRange(r) <= len, "\(label): divider range in bounds")
        }
        for r in built.decorations.h1Ranges {
            expect(r.location >= 0 && NSMaxRange(r) <= len, "\(label): h1 range in bounds")
        }
        for w in widths {
            let m = MarkdownProseLayoutEngine.computeLayoutMetrics(
                attributed: built.attributed,
                width: w,
                decorations: built.decorations
            )
            expect(m.height > 0, "\(label) w=\(w): positive height")
            expect(m.height >= m.maxGlyphBottom, "\(label) w=\(w): height (\(m.height)) >= maxGlyphBottom (\(m.maxGlyphBottom))")
            expect(m.height >= m.maxDecorationBottom, "\(label) w=\(w): height (\(m.height)) >= maxDecorationBottom (\(m.maxDecorationBottom))")
            let cached = MarkdownProseLayoutEngine.measureHeight(
                attributed: built.attributed,
                width: w,
                decorations: built.decorations
            )
            expectEqual(cached, m.height, "\(label) w=\(w): measureHeight matches computeLayoutMetrics")
        }
        return built
    }

    private static func testNestedListBeforeTableNoOverflow(palette: ThemePalette) {
        let md = """
        - 核心目的：保护服务自身（被调用方），防止突发的合法流量超过系统上限。
        - 触发依据：只看进入的流量指标（如 QPS、并发连接数、带宽）。

        **2. 熔断 (Circuit Breaking) —— 家庭电路的“空气开关”**

        - 直觉类比：家里电器短路导致电流异常时，空气开关会自动跳闸切断电源。
        - 核心目的：保护调用方及上游链路，主动切断请求并“快速失败 (Fail-Fast)”。
        - 三种核心状态：
          1. **闭合 (Closed)**：正常放行请求，持续统计失败率。
          2. **打开 (Open)**：达到故障阈值后跳闸，在冷却期内直接拒绝请求。
          3. **半开 (Half-Open)**：冷却期结束后，放行少量探测请求去试探下游；若恢复正常则切换回闭合，否则继续保持打开。
        """
        _ = assertNoClipping(markdown: md, palette: palette, label: "nested_list_before_table")
        print("  [PASS] prose_nested_list_before_table")
    }

    private static func testLongTechnicalArticleBeforeFooter(palette: ThemePalette) {
        let md = """
        **3. 熔断的工程落地要点**

        - **基础前提：先配超时 (Timeout) 与重试预算 (Retry Budget)**
          - 没有超时就没有熔断：如果下游挂起且调用方未设置合理的超时时间，连接池会直接耗尽。
          - 严控重试放大效应：无限制重试会把 `1x` 流量放大成 `3x~9x`，必须限制重试次数或引入全链路重试预算。
        - **防止“低流量误熔断”**：配置熔断规则时，除了错误率阈值（如 `> 50%`），必须设置最小请求数。
        - **同时监控“慢调用”而非仅看报错**：耗时从 `50ms` 飙升到 `5s` 同样需要触发熔断。
        - **设计有意义的降级逻辑 (Fallback)**：返回本地静态兜底值、读取过期可用缓存、跳过非核心推荐模块。

        **4. 动态化与可观测性**
        """
        _ = assertNoClipping(markdown: md, palette: palette, label: "long_article_before_footer")
        print("  [PASS] prose_long_article_before_footer")
    }

    private static func testFullArticleWithHeadingsQuoteDividerAndLists(palette: ThemePalette) {
        let md = """
        # 管理下半生

        先做一个小说明：德鲁克最经典的关于“下半生”的论述，出自《自我管理》(*Managing Oneself*) 的压轴章节。

        > 核心哲学：没有任何事，比“把根本不该做的事做得极有效率”更没用。
        > 第二行续写，验证多行引用块连续竖条与内边距。

        ---

        ## 一、它的核心精华（4 个底层观点）

        ### 1. 人的寿命，第一次超过了组织的寿命

        过去的人活到 50 多岁就退休了；但现在知识工作者健康工作的时间很容易延续到 65~70 岁。

        - **第二职业**：彻底换一个领域或组织类型。
        - **平行职业**：保住主业提供安全感和现金流，同时经营第二件擅长且有意义的事。
        - [x] 已梳理本周核心目标
        - [ ] 推进跨团队评审
        """
        let built = assertNoClipping(markdown: md, palette: palette, label: "full_article")
        expectEqual(built.decorations.h1Ranges.count, 1, "h1 decoration range recorded")
        expectEqual(built.decorations.quoteRanges.count, 1, "quote decoration range recorded")
        expectEqual(built.decorations.dividerRanges.count, 1, "divider decoration range recorded")
        print("  [PASS] prose_full_article_decorations")
    }

    private static func testNestedListBeforeMermaid(palette: ThemePalette) {
        let md = """
        **2. 消费阶段（每次支付）**

        - 用户被扫模式：
          1. 用户打开付款码时，App 与银联二维码交易处理系统 (`QCUP 052`) 交互，实时获取一次性动态付款码。
          2. 商户扫码上送交易后，银联转接系统完成付款码解析与去标记化 (`De-tokenization`)，将真实卡号填入 `F2`。
        - 用户主扫模式：
        """
        _ = assertNoClipping(markdown: md, palette: palette, label: "nested_list_before_mermaid")
        print("  [PASS] prose_nested_list_before_mermaid")
    }

    private static func testMultiLineCalloutProse(palette: ThemePalette) {
        let md = "如果是做发卡侧 `8583` 开发/联调：正常一笔二维码消费直接看单笔消费请求即可，前置不需要你先为这笔消费单独配合一笔“申请 Token”的 `8583` 交易；但在测试环境验证前，需要确保测试卡号已完成绑卡/标记化开通。"
        _ = assertNoClipping(markdown: md, palette: palette, fontSize: 13.5, widths: [300, 480, 640], label: "callout_body")
        print("  [PASS] prose_multiline_callout_body")
    }

    private static func testWidthResponsivenessAndCache(palette: ThemePalette) {
        let md = String(repeating: "中文长文章在较窄宽度下必然换行更多，因此测量高度必须严格大于宽栏高度。", count: 6)
        let built = MarkdownProseLayoutEngine.build(
            blocks: MarkdownParser.parseBlocks(md),
            palette: palette,
            fontSize: 15,
            baseColorHex: "#333A42"
        )
        let hNarrow = MarkdownProseLayoutEngine.measureHeight(attributed: built.attributed, width: 320, decorations: built.decorations)
        let hMedium = MarkdownProseLayoutEngine.measureHeight(attributed: built.attributed, width: 640, decorations: built.decorations)
        let hWide = MarkdownProseLayoutEngine.measureHeight(attributed: built.attributed, width: 960, decorations: built.decorations)
        expect(hNarrow > hMedium && hMedium > hWide, "narrower width strictly increases height (\(hNarrow) > \(hMedium) > \(hWide))")

        let hMediumAgain = MarkdownProseLayoutEngine.measureHeight(attributed: built.attributed, width: 640, decorations: built.decorations)
        expectEqual(hMedium, hMediumAgain, "cached height is deterministic")

        // Verify fontSize change does not collide in cache
        let builtLarge = MarkdownProseLayoutEngine.build(
            blocks: MarkdownParser.parseBlocks(md),
            palette: palette,
            fontSize: 18,
            baseColorHex: "#333A42"
        )
        let hLarge = MarkdownProseLayoutEngine.measureHeight(attributed: builtLarge.attributed, width: 640, decorations: builtLarge.decorations)
        expect(hLarge > hMedium, "larger font size produces strictly taller cached height")
        print("  [PASS] prose_width_responsiveness_and_cache")
    }

    private static func testInlineFormattingAndNoCJKFauxItalic(light: ThemePalette, dark: ThemePalette) {
        let md = "这段 *中文斜体应该保持直立*，而 *Craft* 应保持斜体；还有 `code_var`、[链接](https://example.com)、~~删除线~~、$E=mc^2$、脚注[^1] 和 A<br>B。"
        let builtLight = MarkdownProseLayoutEngine.build(
            blocks: MarkdownParser.parseBlocks(md),
            palette: light,
            fontSize: 15,
            baseColorHex: "#333A42"
        )
        let str = builtLight.plainText
        expect(str.contains("中文斜体应该保持直立"), "CJK italic text preserved")
        expect(str.contains("A\nB"), "HTML <br> normalized to newline")

        // Verify CJK italic run does NOT have italic trait
        let cjkRange = (str as NSString).range(of: "中文斜体应该保持直立")
        if let cjkFont = builtLight.attributed.attribute(.font, at: cjkRange.location, effectiveRange: nil) as? NSFont {
            let traits = NSFontManager.shared.traits(of: cjkFont)
            expect(!traits.contains(.italicFontMask), "CJK italic disabled to avoid faux oblique")
        }

        // Verify inline code uses calm neutral ink (NOT bright link blue) and NO boxy full-height backgroundColor
        let codeRange = (str as NSString).range(of: "code_var")
        let codeColor = builtLight.attributed.attribute(.foregroundColor, at: codeRange.location, effectiveRange: nil) as? NSColor
        let linkColor = NSColor.wmpFromHex(light.accent)
        expect(codeColor != linkColor, "inline code color is distinct from link blue")
        let rawCodeBg = builtLight.attributed.attribute(.backgroundColor, at: codeRange.location, effectiveRange: nil)
        expect(rawCodeBg == nil, "inline code must NOT use full-height NSBackgroundColor (uses tight rounded pill in drawBackground)")
        expect(!builtLight.decorations.inlineCodeRanges.isEmpty, "inline code range recorded for rounded pill drawing")
        for r in builtLight.decorations.inlineCodeRanges {
            expect(r.location >= 0 && NSMaxRange(r) <= builtLight.attributed.length, "inlineCode range in bounds")
        }

        let builtDark = MarkdownProseLayoutEngine.build(
            blocks: MarkdownParser.parseBlocks(md),
            palette: dark,
            fontSize: 15,
            baseColorHex: dark.text
        )
        expect(builtDark.attributed.length > 0, "dark mode prose builds cleanly")
        let codeDark = builtDark.attributed.attribute(.foregroundColor, at: (builtDark.plainText as NSString).range(of: "code_var").location, effectiveRange: nil) as? NSColor
        expect(codeDark != codeColor, "dark and light inline code colors adapt properly")
        print("  [PASS] prose_inline_formatting_and_no_cjk_italic")
    }

    private static func testSearchHighlightActiveAndNormal(palette: ThemePalette) {
        let md = "第一处 限流 出现，第二处 限流 出现，第三处 限流 出现。"
        let built = MarkdownProseLayoutEngine.build(
            blocks: MarkdownParser.parseBlocks(md),
            palette: palette,
            fontSize: 15,
            baseColorHex: "#333A42",
            searchQuery: "限流",
            activeOccurrenceIndex: 1
        )
        let ns = built.plainText as NSString
        let r0 = ns.range(of: "限流")
        let r1 = ns.range(of: "限流", range: NSRange(location: NSMaxRange(r0), length: ns.length - NSMaxRange(r0)))
        let fg1 = built.attributed.attribute(.foregroundColor, at: r1.location, effectiveRange: nil) as? NSColor
        let bg0 = built.attributed.attribute(.backgroundColor, at: r0.location, effectiveRange: nil) as? NSColor
        let bg1 = built.attributed.attribute(.backgroundColor, at: r1.location, effectiveRange: nil) as? NSColor
        expect(bg0 != nil && bg1 != nil, "both normal and active search matches highlighted")
        expect(bg0 != bg1, "active search match uses distinct orange background")
        expectEqual(fg1, NSColor.white, "active search match uses white text")
        print("  [PASS] prose_search_highlight")
    }

    private static func testEmptyAndEdgeCases(palette: ThemePalette) {
        let empty = MarkdownProseLayoutEngine.build(blocks: [], palette: palette, fontSize: 15, baseColorHex: "#333A42")
        expectEqual(empty.attributed.length, 0, "empty blocks produce empty attributed string")
        expectEqual(MarkdownProseLayoutEngine.measureHeight(attributed: empty.attributed, width: 640, decorations: empty.decorations), 0, "empty height is 0")

        let emojiAndURL = "🚀 欢迎访问 https://example.com/very/long/path/without/spaces/abcdefghijklmnopqrstuvwxyz1234567890 测试！"
        _ = assertNoClipping(markdown: emojiAndURL, palette: palette, widths: [280, 500], label: "emoji_and_long_url")
        print("  [PASS] prose_empty_and_edge_cases")
    }

    private static func testDecorationRectsStayInBoundsAndDoNotOverlap(palette: ThemePalette) {
        let md = """
        # 章节标题

        > 第一段引用文字，用来验证背景框不与上方 H1 底线或下方分割线重叠。

        ---

        收尾正文段落。
        """
        let built = MarkdownProseLayoutEngine.build(
            blocks: MarkdownParser.parseBlocks(md),
            palette: palette,
            fontSize: 15,
            baseColorHex: "#333A42"
        )
        let metrics = MarkdownProseLayoutEngine.computeLayoutMetrics(
            attributed: built.attributed,
            width: 600,
            decorations: built.decorations
        )
        expectEqual(metrics.h1LineRects.count, 1, "one H1 hairline")
        expectEqual(metrics.quoteRects.count, 1, "one quote rect")
        expectEqual(metrics.dividerRects.count, 1, "one divider rect")
        expect(!metrics.h1LineRects[0].intersects(metrics.quoteRects[0]), "H1 hairline does not intersect quote box")
        expect(!metrics.quoteRects[0].intersects(metrics.dividerRects[0]), "quote box does not intersect divider line")
        expect(metrics.height >= metrics.maxDecorationBottom, "total height encloses all decorations")
        print("  [PASS] prose_decoration_non_overlap")
    }

    private static func testMarkdownBareURLRange() {
        let s = "参考 https://antigravity.google/docs/models.md，或者 http://localhost:8080。"
        let r1 = markdownBareURLRange(in: s, from: s.range(of: "https://")!.lowerBound)
        expectEqual(r1.map { String(s[$0]) }, "https://antigravity.google/docs/models.md", "strips trailing Chinese comma")
        let r2 = markdownBareURLRange(in: s, from: s.range(of: "http://")!.lowerBound)
        expectEqual(r2.map { String(s[$0]) }, "http://localhost:8080", "strips trailing Chinese period")
        expect(markdownBareURLRange(in: "plain text", from: "plain text".startIndex) == nil, "non-URL returns nil")
        print("  [PASS] markdown_bare_url_range")
    }
}
