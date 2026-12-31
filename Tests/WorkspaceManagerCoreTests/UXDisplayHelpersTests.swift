import Foundation
import WorkspaceManagerCore

enum UXDisplayHelpersTests {
    static func run() throws {
        // 1. Changelog inline backtick parser (no ugly raw backticks in Changelog UI)
        let parsed = UXDisplayHelpers.parseInlineCodeSegments("引入 `MarkdownProseLayoutEngine` + `SelectableMarkdownProseView` 引擎")
        expectEqual(parsed, [
            .plain("引入 "),
            .code("MarkdownProseLayoutEngine"),
            .plain(" + "),
            .code("SelectableMarkdownProseView"),
            .plain(" 引擎")
        ], "splits inline code segments cleanly")

        let unmatched = UXDisplayHelpers.parseInlineCodeSegments("保留未闭合 `token 文本")
        expectEqual(unmatched, [.plain("保留未闭合 `token 文本")], "keeps unmatched backtick as plain text")

        let empty = UXDisplayHelpers.parseInlineCodeSegments("")
        expectEqual(empty, [], "empty string produces no segments")

        let emptyTicks = UXDisplayHelpers.parseInlineCodeSegments("测试 `` 内容")
        expectEqual(emptyTicks, [.plain("测试 `` 内容")], "empty backticks stay literal")
        print("  [PASS] ux_changelog_inline_code_parser")

        // 2. Changelog lead/body splitter (editorial release notes)
        let split = UXDisplayHelpers.splitChangelogLead("中文阅读排版全面升级：引入 TextKit 1 引擎")
        expectEqual(split.lead, "中文阅读排版全面升级", "extracts lead before Chinese colon")
        expectEqual(split.body, "引入 TextKit 1 引擎", "extracts body after Chinese colon")

        let noLead = UXDisplayHelpers.splitChangelogLead("修复若干界面细节问题")
        expectEqual(noLead.lead, nil, "no colon yields nil lead")
        expectEqual(noLead.body, "修复若干界面细节问题", "keeps full text as body")

        let longPrefix = UXDisplayHelpers.splitChangelogLead("这是一个非常非常长超过二十个字的前缀句子不应该被当做短标题来拆分成加粗头部：正文内容")
        expectEqual(longPrefix.lead, nil, "overly long prefix is not treated as lead")
        print("  [PASS] ux_changelog_lead_splitter")

        // 3. Workspace concise labels (makes shortcut-only mental model self-evident)
        expectEqual(UXDisplayHelpers.workspaceMetaText(fileCount: 0), "仅快捷方式 · 暂无文件", "zero-file workspace meta")
        expectEqual(UXDisplayHelpers.workspaceMetaText(fileCount: 2), "仅快捷方式 · 2 个文件", "non-empty workspace meta")
        expectEqual(UXDisplayHelpers.openWorkspaceButtonTitle(fileCount: 0), "全部打开", "zero-file open CTA")
        expectEqual(UXDisplayHelpers.openWorkspaceButtonTitle(fileCount: 2), "全部打开 (2)", "counted open CTA")
        print("  [PASS] ux_workspace_copy")

        // 4. History search syntax chips & selection bar rules
        expectEqual(UXDisplayHelpers.historySyntaxChips.count, 4, "exposes 4 concise syntax chips")
        expectEqual(UXDisplayHelpers.appendSyntaxToken(query: "", token: "ext:pdf"), "ext:pdf", "appends cleanly to empty query")
        expectEqual(UXDisplayHelpers.appendSyntaxToken(query: "报告", token: "ext:pdf"), "报告 ext:pdf", "inserts single space between tokens")
        expectEqual(UXDisplayHelpers.appendSyntaxToken(query: "报告 ", token: "!2024"), "报告 !2024", "avoids duplicate space")
        expectEqual(UXDisplayHelpers.appendSyntaxToken(query: "报告", token: " "), "报告 ", "trailing space token works")

        expect(!UXDisplayHelpers.shouldShowHistorySelectionBar(selectedCount: 0), "selection bar hidden when nothing selected")
        expect(UXDisplayHelpers.shouldShowHistorySelectionBar(selectedCount: 1), "selection bar shown for single selection")
        expectEqual(UXDisplayHelpers.historySelectionSummary(selectedCount: 3), "已选 3 项", "selection summary text")
        print("  [PASS] ux_history_chips_and_selection_bar")

        // 5. Model source badges (subscription vs API transparency)
        expectEqual(
            UXDisplayHelpers.modelSourceBadge(provider: .gemini, geminiMode: .acp, acpReady: true, grokSignedIn: false),
            "订阅",
            "Gemini ACP shows subscription badge"
        )
        expectEqual(
            UXDisplayHelpers.modelSourceBadge(provider: .gemini, geminiMode: .apiKey, acpReady: false, grokSignedIn: false),
            "API",
            "Gemini API key shows API badge"
        )
        expectEqual(
            UXDisplayHelpers.modelSourceBadge(provider: .grok, geminiMode: .acp, acpReady: false, grokSignedIn: true),
            "订阅",
            "Grok OAuth shows subscription badge"
        )
        expectEqual(
            UXDisplayHelpers.modelSourceBadge(provider: .grok, geminiMode: .acp, acpReady: false, grokSignedIn: false),
            "API",
            "Grok API key shows API badge"
        )
        print("  [PASS] ux_model_source_badges")

        // 6. Concise placeholder guardrails (no walls of text inside input placeholders)
        for (name, text) in [
            ("historySearch", UXDisplayHelpers.historySearchPlaceholder),
            ("wsFilter", UXDisplayHelpers.workspaceFilterPlaceholder),
            ("aiComposer", UXDisplayHelpers.aiComposerPlaceholder),
            ("quickChat", UXDisplayHelpers.quickChatPlaceholder)
        ] {
            expect(text.count <= 20, "\(name) placeholder stays concise (\(text.count) chars): \(text)")
            expect(!text.contains("支持拼音"), "\(name) omits verbose syntax wall")
        }
        print("  [PASS] ux_concise_placeholders")

        // 7. Quick start onboarding card visibility
        expect(UXDisplayHelpers.shouldShowQuickStartGuide(workspaceCount: 0, currentFileCount: 0), "shows quick start when brand new")
        expect(!UXDisplayHelpers.shouldShowQuickStartGuide(workspaceCount: 1, currentFileCount: 0), "shows standard dropzone once workspace exists")
        expect(!UXDisplayHelpers.shouldShowQuickStartGuide(workspaceCount: 1, currentFileCount: 2), "hidden when populated")
        print("  [PASS] ux_quick_start_visibility")

        // 8. Environment proxy detection (display-only suggestion)
        let noneProxy = UXDisplayHelpers.detectEnvironmentProxy(from: [:])
        expect(noneProxy == nil, "returns nil when no proxy env var set")

        let blankProxy = UXDisplayHelpers.detectEnvironmentProxy(from: ["HTTPS_PROXY": "   ", "http_proxy": "http://127.0.0.1:7890"])
        expectEqual(blankProxy?.key, "http_proxy", "skips blank env var and falls through")
        expectEqual(blankProxy?.value, "http://127.0.0.1:7890", "returns trimmed proxy URL")

        let priorityProxy = UXDisplayHelpers.detectEnvironmentProxy(from: [
            "ALL_PROXY": "socks5://127.0.0.1:1080",
            "HTTP_PROXY": "http://127.0.0.1:7890",
            "HTTPS_PROXY": "http://127.0.0.1:8888"
        ])
        expectEqual(priorityProxy?.key, "HTTPS_PROXY", "prefers HTTPS_PROXY over HTTP_PROXY and ALL_PROXY")
        expectEqual(priorityProxy?.value, "http://127.0.0.1:8888", "extracts HTTPS_PROXY value")
        print("  [PASS] ux_detect_environment_proxy")

        // 9. Non-empty changelog entries still cleanly renderable
        for entry in CHANGELOG_ENTRIES {
            for item in entry.items {
                let segs = UXDisplayHelpers.parseInlineCodeSegments(item)
                expect(!segs.isEmpty, "changelog item parses cleanly for v\(entry.version)")
            }
        }
        print("  [PASS] ux_all_changelog_entries_parseable")

        // 10. Collapsible Changelog progressive-disclosure policy (future-proof for long histories)
        let fakeEntries = (1...18).map { ChangelogEntry(version: "1.\($0).0", date: "2026-12-\(String(format: "%02d", min(28, $0)))", items: ["item"]) }.reversed().map { $0 }
        let defaultIds = ChangelogCollapsePolicy.defaultExpandedIds(for: fakeEntries)
        expectEqual(defaultIds, Set(["1.18.0", "1.17.0"]), "expands only latest 2 versions by default")
        expectEqual(ChangelogCollapsePolicy.visibleEntries(from: fakeEntries, showAll: false).count, 12, "caps initial visible list at 12")
        expectEqual(ChangelogCollapsePolicy.hiddenOlderCount(totalCount: 18, showAll: false), 6, "reports 6 hidden older versions")
        expectEqual(ChangelogCollapsePolicy.visibleEntries(from: fakeEntries, showAll: true).count, 18, "shows all versions when expanded")
        expectEqual(ChangelogCollapsePolicy.hiddenOlderCount(totalCount: 18, showAll: true), 0, "zero hidden when showing all")
        expect(ChangelogCollapsePolicy.shouldShowExpandAllToggle(totalCount: 18), "shows toggle when > 2 versions")
        expect(!ChangelogCollapsePolicy.shouldShowExpandAllToggle(totalCount: 2), "hides toggle when <= 2 versions")
        expect(!ChangelogCollapsePolicy.allExpanded(entries: fakeEntries, expandedIds: defaultIds), "default subset is not allExpanded")
        expect(ChangelogCollapsePolicy.allExpanded(entries: fakeEntries, expandedIds: Set(fakeEntries.map(\.id))), "full set is allExpanded")
        print("  [PASS] ux_changelog_collapse_policy")
    }
}
