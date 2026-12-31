import Foundation
import WorkspaceManagerCore

enum SettingsLayoutTests {
    static func run() throws {
        // 1. All 6 Option-A tabs: concise titles, unique SF Symbols, valid indices
        let tabs = SettingsTab.allCases
        expectEqual(tabs.count, 6, "Option A exposes exactly 6 focused single-screen tabs")
        expectEqual(tabs.map(\.rawValue), [0, 1, 2, 3, 4, 5], "tab rawValues are contiguous 0...5")
        let expectedTitles = ["通用", "工作区", "热键", "模型", "账号与密钥", "网络与提示"]
        expectEqual(tabs.map(\.title), expectedTitles, "tab titles match Glosslet-inspired IA")
        expectEqual(Set(tabs.map(\.symbol)).count, 6, "each tab has a distinct monochrome SF Symbol")
        for tab in tabs {
            expect(tab.title.count <= 5, "tab title stays short for top icon bar: \(tab.title)")
            expect(!tab.subtitle.isEmpty && tab.subtitle.count <= 24, "tab subtitle stays concise: \(tab.subtitle)")
        }
        print("  [PASS] settings_tabs_contract")

        // 2. Initial page resolution & bounds clamping
        expectEqual(SettingsTab.resolvedTab(from: nil), .general, "nil defaults to general")
        expectEqual(SettingsTab.resolvedTab(from: -5), .general, "negative falls back to general")
        expectEqual(SettingsTab.resolvedTab(from: 99), .general, "out-of-range falls back to general")
        expectEqual(SettingsTab.resolvedTab(from: SettingsTab.accounts.rawValue), .accounts, "deep-link lands on accounts tab")
        expectEqual(SettingsTab.resolvedTab(from: SettingsTab.models.rawValue), .models, "deep-link lands on models tab")
        print("  [PASS] settings_tab_resolution")

        // 3. Thinking-level summary formatting (matches dynamic ACP / API levels)
        expectEqual(SettingsLayoutPolicy.formatThinkingSummary([]), "—", "empty levels render em dash")
        expectEqual(SettingsLayoutPolicy.formatThinkingSummary([.low, .medium, .high]), "低 / 中 / 高", "standard 3 levels")
        expectEqual(SettingsLayoutPolicy.formatThinkingSummary([.low, .medium, .high, .xhigh]), "低 / 中 / 高 / 极高", "4 levels including xhigh")
        print("  [PASS] settings_thinking_summary_formatting")

        // 4. Model table row aggregation (ACP subscription + Grok OAuth)
        let acpModels = [
            ACPModelOption(id: "gemini-helium", name: "Gemini Helium", supportedThinkingLevels: [.low, .medium, .high, .xhigh]),
            ACPModelOption(id: "gemini-orchestrator", name: "Orchestrator", supportedThinkingLevels: [])
        ]
        let apiModels = [
            AIModelOption(id: "gemini-2.5-pro", displayName: "Gemini 2.5 Pro")
        ]
        let grokIDs = ["grok-4", "grok-3-mini"]

        let acpRows = SettingsLayoutPolicy.buildModelRows(
            defaultProvider: .gemini,
            defaultGeminiModelId: "gemini-helium",
            defaultGrokModelId: "grok-4",
            geminiMode: .acp,
            geminiACPReady: true,
            geminiAPIKeyReady: true,
            grokSignedIn: true,
            grokAPIKeyReady: false,
            acpModels: acpModels,
            apiModels: apiModels,
            grokModelIDs: grokIDs
        )
        expectEqual(acpRows.count, 4, "combines 2 ACP models + 2 Grok models without mixing Gemini API list")
        expectEqual(acpRows[0].sourceLabel, "订阅", "ACP model tagged as 订阅")
        expectEqual(acpRows[0].thinkingSummary, "低 / 中 / 高 / 极高", "ACP Helium preserves 4 thinking tiers")
        expect(acpRows[0].isDefault, "default Gemini ACP model checked")
        expectEqual(acpRows[1].thinkingSummary, "—", "Orchestrator without thinking renders —")
        expect(!acpRows[1].isDefault, "non-default ACP model unchecked")
        expectEqual(acpRows[2].provider, .grok, "Grok row provider matches")
        expectEqual(acpRows[2].sourceLabel, "订阅", "Grok OAuth tagged as 订阅")
        expect(!acpRows[2].isDefault, "Grok row unchecked when Gemini is default provider")
        print("  [PASS] settings_model_rows_acp_and_grok")

        // 5. Fallback to Gemini API Key models when in apiKey mode or ACP unavailable
        let apiRows = SettingsLayoutPolicy.buildModelRows(
            defaultProvider: .grok,
            defaultGeminiModelId: "gemini-2.5-pro",
            defaultGrokModelId: "grok-4",
            geminiMode: .apiKey,
            geminiACPReady: true,
            geminiAPIKeyReady: true,
            grokSignedIn: false,
            grokAPIKeyReady: true,
            acpModels: acpModels,
            apiModels: apiModels,
            grokModelIDs: grokIDs
        )
        expectEqual(apiRows.count, 3, "shows Gemini API model + 2 Grok API models")
        expectEqual(apiRows[0].sourceLabel, "API", "Gemini API key mode tagged as API")
        expectEqual(apiRows[0].modelId, "gemini-2.5-pro", "uses apiModels when mode is apiKey")
        expect(!apiRows[0].isDefault, "Gemini unchecked when Grok is default provider")
        expectEqual(apiRows[1].sourceLabel, "API", "Grok API-only mode tagged as API")
        expect(apiRows[1].isDefault, "grok-4 checked as default")
        print("  [PASS] settings_model_rows_api_fallback")

        // 6. Empty state when neither provider is configured + deduplication guard
        let emptyRows = SettingsLayoutPolicy.buildModelRows(
            defaultProvider: .gemini,
            defaultGeminiModelId: "gemini-helium",
            defaultGrokModelId: "grok-4",
            geminiMode: .acp,
            geminiACPReady: false,
            geminiAPIKeyReady: false,
            grokSignedIn: false,
            grokAPIKeyReady: false,
            acpModels: acpModels,
            apiModels: apiModels,
            grokModelIDs: grokIDs
        )
        expect(emptyRows.isEmpty, "no configured providers yields empty table for guided empty state")

        let dupRows = SettingsLayoutPolicy.buildModelRows(
            defaultProvider: .grok,
            defaultGeminiModelId: "",
            defaultGrokModelId: "grok-4",
            geminiMode: .apiKey,
            geminiACPReady: false,
            geminiAPIKeyReady: false,
            grokSignedIn: true,
            grokAPIKeyReady: false,
            acpModels: [],
            apiModels: [],
            grokModelIDs: ["grok-4", "grok-4", "grok-3"]
        )
        expectEqual(dupRows.count, 2, "deduplicates repeated model IDs")
        print("  [PASS] settings_model_rows_empty_and_dedup")

        // 7. Provider filter & Set-as-Default enablement guard
        expectEqual(SettingsLayoutPolicy.filterModelRows(acpRows, filter: .all).count, 4, "all shows every model")
        expectEqual(SettingsLayoutPolicy.filterModelRows(acpRows, filter: .gemini).count, 2, "gemini filter isolates Gemini")
        expectEqual(SettingsLayoutPolicy.filterModelRows(acpRows, filter: .grok).count, 2, "grok filter isolates Grok")
        expect(!SettingsLayoutPolicy.canSetAsDefault(selectedRow: nil), "disabled when nothing selected")
        expect(!SettingsLayoutPolicy.canSetAsDefault(selectedRow: acpRows[0]), "disabled when already default")
        expect(SettingsLayoutPolicy.canSetAsDefault(selectedRow: acpRows[1]), "enabled when selecting non-default row")
        expect(SettingsLayoutPolicy.canSetAsDefault(selectedRow: acpRows[2]), "enabled when switching default provider")
        print("  [PASS] settings_model_filter_and_default_guard")

        // 8. Window geometry stays roomy for table without becoming bloated
        expect(SettingsLayoutPolicy.windowWidth >= 720 && SettingsLayoutPolicy.windowWidth <= 840, "balanced width for full model table")
        expect(SettingsLayoutPolicy.windowHeight >= 480 && SettingsLayoutPolicy.windowHeight <= 580, "compact single-screen height")
        print("  [PASS] settings_window_dimensions")

        // 9. Strict proxy URL parsing & explicit route status copy (prevents silent fallback to TUN)
        expectEqual(SettingsLayoutPolicy.parseProxyURL(""), .systemDefault, "empty uses system default / TUN")
        expectEqual(SettingsLayoutPolicy.parseProxyURL("   "), .systemDefault, "whitespace uses system default / TUN")

        let httpProxy = SettingsLayoutPolicy.parseProxyURL("http://127.0.0.1:8118")
        expectEqual(httpProxy, .proxy(scheme: "http", host: "127.0.0.1", port: 8118, displayEndpoint: "127.0.0.1:8118"), "parses explicit http proxy")

        let bareHostPort = SettingsLayoutPolicy.parseProxyURL("127.0.0.1:7890")
        expectEqual(bareHostPort, .proxy(scheme: "http", host: "127.0.0.1", port: 7890, displayEndpoint: "127.0.0.1:7890"), "normalizes bare host:port as http proxy")

        let socksProxy = SettingsLayoutPolicy.parseProxyURL("socks5://127.0.0.1")
        expectEqual(socksProxy, .proxy(scheme: "socks5", host: "127.0.0.1", port: 1080, displayEndpoint: "127.0.0.1:1080"), "defaults socks5 port to 1080")

        if case .invalid = SettingsLayoutPolicy.parseProxyURL("http://") {
            expect(true, "rejects http:// without host")
        } else {
            expect(false, "http:// without host must be rejected instead of falling back to TUN")
        }
        if case .invalid = SettingsLayoutPolicy.parseProxyURL("ftp://127.0.0.1:21") {
            expect(true, "rejects unsupported scheme")
        } else {
            expect(false, "unsupported proxy scheme must be rejected")
        }
        if case .invalid = SettingsLayoutPolicy.parseProxyURL("http://127.0.0.1:99999") {
            expect(true, "rejects out-of-range port")
        } else {
            expect(false, "out-of-range port must be rejected")
        }
        if case .invalid = SettingsLayoutPolicy.parseProxyURL("not a proxy") {
            expect(true, "rejects whitespace inside proxy")
        } else {
            expect(false, "whitespace inside proxy must be rejected")
        }

        expectEqual(
            SettingsLayoutPolicy.formatProxyTestSuccess(proxy: httpProxy, statusCode: 200, latencyMs: 180),
            "代理可用 (127.0.0.1:8118 · HTTP 200 · 180 ms)",
            "explicitly labels configured proxy route"
        )
        expectEqual(
            SettingsLayoutPolicy.formatProxyTestSuccess(proxy: .systemDefault, statusCode: 200, latencyMs: 620),
            "系统网络可用 (HTTP 200 · 620 ms)",
            "explicitly labels system/TUN route"
        )
        print("  [PASS] settings_proxy_validation_and_label")
    }
}
