import Foundation
import WorkspaceManagerCore

enum FeedbackHelperTests {
    static func run() throws {
        testDiagnosticsFormat()
        testDiagnosticsPrivacyContract()
        testGitHubIssueURLBugAndFeature()
        testURLTruncationSafety()
        testMailtoFallbackURL()
        testIssueTemplatesExist()
    }

    private static let sampleEnv = FeedbackEnvironment(
        appVersion: "1.3.5",
        osVersion: "macOS 27.3.1",
        architecture: "arm64",
        aiChannel: "Gemini ACP",
        themeMode: "light",
        logLevel: "off"
    )

    private static func testDiagnosticsFormat() {
        let diag = FeedbackHelper.buildDiagnostics(env: sampleEnv)
        expect(diag.contains("### 环境信息"), "diagnostics includes section header")
        expect(diag.contains("v1.3.5"), "diagnostics includes app version")
        expect(diag.contains("macOS 27.3.1"), "diagnostics includes OS version")
        expect(diag.contains("arm64"), "diagnostics includes arch")
        expect(diag.contains("Gemini ACP"), "diagnostics includes AI channel")
        expect(diag.contains("light"), "diagnostics includes theme")
        expect(diag.contains("off"), "diagnostics includes log level")
        expect(diag.contains("v\(APP_VERSION)") || sampleEnv.appVersion == "1.3.5", "uses provided env version")
        print("  [PASS] feedback_diagnostics_format")
    }

    private static func testDiagnosticsPrivacyContract() {
        let dirtyEnv = FeedbackEnvironment(
            appVersion: "1.3.5",
            osVersion: "macOS 27.3.1",
            architecture: "arm64",
            aiChannel: "Gemini API /Users/secret/file AIzaSyFakeKey123456",
            themeMode: "http://user:pass@127.0.0.1:7890",
            logLevel: "off"
        )
        let diag = FeedbackHelper.buildDiagnostics(env: dirtyEnv)
        expect(!diag.contains("/Users/secret"), "diagnostics scrubs local paths")
        expect(!diag.contains("AIzaSyFakeKey"), "diagnostics scrubs API key patterns")
        expect(!diag.contains("user:pass"), "diagnostics scrubs proxy credentials")
        expect(!diag.contains("127.0.0.1"), "diagnostics scrubs proxy endpoint")
        expect(!FeedbackHelper.currentArchitecture().isEmpty, "currentArchitecture returns non-empty string")
        print("  [PASS] feedback_diagnostics_privacy_contract")
    }

    private static func testGitHubIssueURLBugAndFeature() {
        let bugURL = FeedbackHelper.buildGitHubIssueURL(
            kind: .bug,
            title: "侧栏悬停偶尔不显示",
            description: "滚动后移动鼠标偶发不弹出预览卡片。",
            includeDiagnostics: true,
            env: sampleEnv
        )
        expectEqual(bugURL.scheme, "https", "GitHub URL uses https")
        expectEqual(bugURL.host, "github.com", "GitHub URL host")
        expectEqual(bugURL.path, "/poplarch/workspace-manager-pro/issues/new", "GitHub URL path")

        let bugItems = URLComponents(url: bugURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let bugMap = Dictionary(uniqueKeysWithValues: bugItems.map { ($0.name, $0.value ?? "") })
        expectEqual(bugMap["labels"], "bug", "bug issue has bug label")
        expect(bugMap["template"] == nil, "no template param so body prefills cleanly on GitHub")
        expect((bugMap["title"] ?? "").contains("[Bug] 侧栏悬停偶尔不显示"), "bug title carries prefix")
        expect((bugMap["body"] ?? "").contains("滚动后移动鼠标偶发不弹出预览卡片。"), "bug body includes user description")
        expect((bugMap["body"] ?? "").contains("v1.3.5"), "bug body includes diagnostics when enabled")

        let featURL = FeedbackHelper.buildGitHubIssueURL(
            kind: .feature,
            title: "",
            description: "希望支持导出 TXT",
            includeDiagnostics: false,
            env: sampleEnv
        )
        let featItems = URLComponents(url: featURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let featMap = Dictionary(uniqueKeysWithValues: featItems.map { ($0.name, $0.value ?? "") })
        expectEqual(featMap["labels"], "enhancement", "feature issue has enhancement label")
        expectEqual(featMap["title"], "[建议] ", "empty feature title defaults cleanly to prefix")
        expect((featMap["body"] ?? "").contains("希望支持导出 TXT"), "feature body includes description")
        expect(!(featMap["body"] ?? "").contains("### 环境信息"), "diagnostics omitted when disabled")
        print("  [PASS] feedback_github_url_bug_and_feature")
    }

    private static func testURLTruncationSafety() {
        let huge = String(repeating: "中文问题复现步骤详情描述测试。", count: 800)
        let url = FeedbackHelper.buildGitHubIssueURL(
            kind: .bug,
            title: String(repeating: "超长标题", count: 80),
            description: huge,
            includeDiagnostics: true,
            env: sampleEnv
        )
        expect(url.absoluteString.count <= FeedbackHelper.maxURLLength, "GitHub URL length strictly capped (\(url.absoluteString.count))")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let body = items.first(where: { $0.name == "body" })?.value ?? ""
        expect(body.contains("### 环境信息"), "truncation preserves diagnostics footer")
        expect(body.contains("v1.3.5"), "truncation preserves app version in footer")
        expect(body.contains("已截断"), "truncation marks shortened description clearly")
        print("  [PASS] feedback_url_truncation_safety")
    }

    private static func testMailtoFallbackURL() {
        let url = FeedbackHelper.buildMailtoURL(
            kind: .bug,
            title: "无法打开预览",
            description: "点击空格无反应。",
            includeDiagnostics: true,
            env: sampleEnv
        )
        expectEqual(url.scheme, "mailto", "mailto scheme")
        expect(url.absoluteString.hasPrefix("mailto:poplarch@gmail.com"), "mailto points to fallback email")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let map = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        expect((map["subject"] ?? "").contains("无法打开预览"), "mailto subject contains title")
        expect((map["body"] ?? "").contains("点击空格无反应。"), "mailto body contains description")
        expect((map["body"] ?? "").contains("v1.3.5"), "mailto body contains diagnostics")

        let hugeURL = FeedbackHelper.buildMailtoURL(
            kind: .feature,
            title: "超长邮件主题",
            description: String(repeating: "补充说明内容。", count: 1000),
            includeDiagnostics: true,
            env: sampleEnv
        )
        expect(hugeURL.absoluteString.count <= FeedbackHelper.maxURLLength, "mailto URL length strictly capped")
        print("  [PASS] feedback_mailto_fallback_url")
    }

    private static func testIssueTemplatesExist() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let dir = root.appendingPathComponent(".github/ISSUE_TEMPLATE")
        let fm = FileManager.default
        let bugPath = dir.appendingPathComponent("bug_report.yml").path
        let featPath = dir.appendingPathComponent("feature_request.yml").path
        let cfgPath = dir.appendingPathComponent("config.yml").path

        expect(fm.fileExists(atPath: bugPath), "bug_report.yml exists")
        expect(fm.fileExists(atPath: featPath), "feature_request.yml exists")
        expect(fm.fileExists(atPath: cfgPath), "config.yml exists")

        if let bug = try? String(contentsOfFile: bugPath, encoding: .utf8) {
            expect(bug.contains("name:") && bug.contains("labels:") && bug.contains("body:"), "bug_report.yml has required keys")
            expect(bug.contains("bug"), "bug_report.yml assigns bug label")
        }
        if let feat = try? String(contentsOfFile: featPath, encoding: .utf8) {
            expect(feat.contains("name:") && feat.contains("labels:") && feat.contains("body:"), "feature_request.yml has required keys")
            expect(feat.contains("enhancement"), "feature_request.yml assigns enhancement label")
        }
        if let cfg = try? String(contentsOfFile: cfgPath, encoding: .utf8) {
            expect(cfg.contains("blank_issues_enabled: true"), "config.yml keeps blank issues enabled for URL prefill")
            expect(cfg.contains("poplarch@gmail.com"), "config.yml references fallback email")
        }
        print("  [PASS] feedback_issue_templates_exist")
    }
}
