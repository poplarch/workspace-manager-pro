import Foundation
import WorkspaceManagerCore

enum CoreUtilsTests {
    static func run() throws {
        // 1. Format size
        expectEqual(formatFileSize(0), "0 B", "formatFileSize zero")
        expectEqual(formatFileSize(512), "512 B", "formatFileSize bytes")
        expectEqual(formatFileSize(2048), "2.0 KB", "formatFileSize KB")
        expectEqual(formatFileSize(1024 * 1024 * 3), "3.00 MB", "formatFileSize MB")
        print("  [PASS] formatFileSize")

        // 2. Pinyin & Everything-style search
        try withTempDir { tmp in
            let f1 = tmp.appendingPathComponent("项目周报.docx")
            let f2 = tmp.appendingPathComponent("财务报表.xlsx")
            let f3 = tmp.appendingPathComponent("design_spec.md")
            let pdfPath = tmp.appendingPathComponent("报告.pdf").path
            try Data("hello".utf8).write(to: f1)
            try Data("world".utf8).write(to: f2)
            try Data("# spec".utf8).write(to: f3)
            try Data("%PDF-1.1".utf8).write(to: URL(fileURLWithPath: pdfPath))

            let e1 = FileEntry.fromPath(f1.path, note: "已完成")
            let e2 = FileEntry.fromPath(f2.path, note: "待审核")
            let e3 = FileEntry.fromPath(f3.path, note: "")

            expect(e1.matchScore(query: "") > 0, "empty query matches")
            expect(e1.matchScore(query: "xmzb") > 0, "pinyin initials")
            expect(e1.matchScore(query: "xiangmu") > 0, "full pinyin")
            expect(e1.matchScore(query: "yiwancheng") > 0, "note pinyin")
            expect(e1.matchScore(query: "ext:docx") > 0, "ext:docx match")
            expectEqual(e2.matchScore(query: "ext:docx"), 0, "ext:docx non-match")
            expect(e2.matchScore(query: "ext:xlsx,csv") > 0, "ext multi match")
            expect(e1.matchScore(query: "周报 !财务") > 0, "NOT operator")
            expectEqual(e2.matchScore(query: "报表 !财务"), 0, "NOT operator excludes")
            expect(e2.matchScore(query: "周报|财务") > 0, "OR operator")
            expect(e3.matchScore(query: "design") > 0, "ASCII substring match")
            expect(e1.matchScore(query: "项目周报") > e1.matchScore(query: "xmzb"), "exact name outranks initials")

            expect(e1.matchScore(query: "项目 周报") > 0, "AND matches when every plain token hits")
            expectEqual(e1.matchScore(query: "项目 不存在词"), 0, "AND fails when one plain token misses")
            expect(e1.matchScore(query: "周报|财务") > 0, "OR without spaces matches either side")
            expect(e2.matchScore(query: "周报|财务") > 0, "OR without spaces matches the other side")
            expectEqual(e1.matchScore(query: "周报 | 财务"), 0, "spaced pipe is AND, not OR")
            expectEqual(e2.matchScore(query: "周报 | 财务"), 0, "spaced pipe does not match the other side either")
            expect(e1.matchScore(query: "!ext:pdf") > 0, "NOT ext:pdf keeps docx")
            expectEqual(FileEntry.fromPath(pdfPath, note: "").matchScore(query: "!ext:pdf"), 0, "NOT ext:pdf excludes pdf")
            expect(e1.matchScore(query: "ext:") > 0, "empty ext: is a pass, current contract")
            expect(e3.matchScore(query: "path:") > 0, "empty path: is a pass, current contract")

            let folder = tmp.appendingPathComponent("资料夹")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let dirEntry = FileEntry.fromPath(folder.path)
            expectEqual(dirEntry.matchScore(query: "ext:pdf"), 0, "directory does not match ext:pdf")

            let nestedDir = tmp.appendingPathComponent("archive")
            try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
            let nested = nestedDir.appendingPathComponent("notes.md")
            try Data("n".utf8).write(to: nested)
            let nestedEntry = FileEntry.fromPath(nested.path)
            expectEqual(nestedEntry.matchScore(query: "archive"), 0, "plain term does not search the path")
            expect(nestedEntry.matchScore(query: "path:archive") > 0, "path: searches pathBlob")
            expect(nestedEntry.matchScore(query: "archive/notes") > 0, "token containing a slash searches the path")

            let again = FileEntry.fromPath(f1.path, note: "已完成")
            expect(!e1.timeStr.isEmpty, "fromPath timeStr is non-empty")
            expectEqual(again.timeStr, e1.timeStr, "fromPath timeStr is stable for the same path")
        }
        print("  [PASS] pinyin_and_everything_search")

        // 3. Theme schedule resolution
        expectEqual(resolveEffectiveTheme(mode: "dark"), "dark", "explicit dark")
        expectEqual(resolveEffectiveTheme(mode: "light"), "light", "explicit light")
        expectEqual(resolveEffectiveTheme(mode: "schedule", darkStart: 19, darkEnd: 7, nowHour: 22), "dark", "overnight schedule night 22")
        expectEqual(resolveEffectiveTheme(mode: "schedule", darkStart: 19, darkEnd: 7, nowHour: 3), "dark", "overnight schedule night 3")
        expectEqual(resolveEffectiveTheme(mode: "schedule", darkStart: 19, darkEnd: 7, nowHour: 12), "light", "overnight schedule day 12")
        expectEqual(resolveEffectiveTheme(mode: "schedule", darkStart: 8, darkEnd: 18, nowHour: 10), "dark", "same-day schedule inside")
        expectEqual(resolveEffectiveTheme(mode: "schedule", darkStart: 8, darkEnd: 18, nowHour: 20), "light", "same-day schedule outside")
        print("  [PASS] theme_schedule")

        // 4. Version & History workspace name suggester
        expectEqual(APP_VERSION, "1.1.2", "APP_VERSION is 1.1.2")
        expectEqual(CHANGELOG_ENTRIES.first?.version, "1.1.2", "Latest changelog is 1.1.2")
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let df = DateFormatter()
        df.dateFormat = "MMdd"
        let mmdd = df.string(from: fixedDate)
        expectEqual(
            HistoryWorkspaceNameSuggester.suggest(
                filterText: "ext:pdf",
                targetPaths: ["/tmp/a.pdf"],
                existingWorkspaceNames: [],
                now: fixedDate
            ),
            "pdf归档-\(mmdd)",
            "ext filter workspace name"
        )
        expectEqual(
            HistoryWorkspaceNameSuggester.suggest(
                filterText: "",
                targetPaths: ["/Users/test/Desktop/架构设计方案.docx"],
                existingWorkspaceNames: ["架构设计方案"],
                now: fixedDate
            ).hasPrefix("架构设计方案-"),
            true,
            "dedup single file workspace name"
        )
        expectEqual(
            HistoryWorkspaceNameSuggester.suggest(
                filterText: "",
                targetPaths: ["/work/Sprint12/a.md", "/work/Sprint12/b.md", "/work/Sprint12/c.md"],
                existingWorkspaceNames: [],
                now: fixedDate
            ),
            "Sprint12-\(mmdd)",
            "dominant folder workspace name"
        )
        print("  [PASS] history_workspace_name_suggester")
    }
}
