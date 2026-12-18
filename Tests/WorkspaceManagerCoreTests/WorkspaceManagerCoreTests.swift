import Foundation
import WorkspaceManagerCore

func expect(_ condition: Bool, _ message: String, file: String = #file, line: Int = #line) {
    if !condition {
        fputs("FAIL [\(file):\(line)]: \(message)\n", stderr)
        exit(1)
    }
}

@main
struct TestRunner {
    static func main() throws {
        // 1. Format size
        expect(formatFileSize(512) == "512 B", "formatFileSize bytes")
        expect(formatFileSize(2048) == "2.0 KB", "formatFileSize KB")
        expect(formatFileSize(1024 * 1024 * 3) == "3.00 MB", "formatFileSize MB")
        print("test_format_size ... ok")

        // 2. Pinyin & Everything-style search
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let f1 = tmp.appendingPathComponent("项目周报.docx")
        let f2 = tmp.appendingPathComponent("财务报表.xlsx")
        try Data("hello".utf8).write(to: f1)
        try Data("world".utf8).write(to: f2)

        let e1 = FileEntry.fromPath(f1.path, note: "已完成")
        let e2 = FileEntry.fromPath(f2.path, note: "待审核")

        expect(e1.matchScore(query: "xmzb") > 0, "pinyin initials")
        expect(e1.matchScore(query: "xiangmu") > 0, "full pinyin")
        expect(e1.matchScore(query: "yiwancheng") > 0, "note pinyin")
        expect(e1.matchScore(query: "ext:docx") > 0, "ext:docx match")
        expect(e2.matchScore(query: "ext:docx") == 0, "ext:docx non-match")
        expect(e2.matchScore(query: "ext:xlsx,csv") > 0, "ext multi match")
        expect(e1.matchScore(query: "周报 !财务") > 0, "NOT operator")
        expect(e2.matchScore(query: "周报|财务") > 0, "OR operator")
        print("test_pinyin_and_search ... ok")

        // 3. Repository INI, Sessions, Pin, Notes, Restore Limits
        let repo = WorkspaceRepository(customBaseDir: tmp)
        repo.config.fontSize = 16
        repo.config.themeMode = "schedule"
        repo.config.darkStartHour = 19
        repo.config.darkEndHour = 7
        repo.saveConfig()

        let reloaded = WorkspaceRepository(customBaseDir: tmp)
        expect(reloaded.config.fontSize == 16, "INI fontSize reload")
        expect(reloaded.config.themeMode == "schedule", "INI themeMode reload")

        let doc = tmp.appendingPathComponent("a.docx")
        let pdf = tmp.appendingPathComponent("b.pdf")
        try Data("1".utf8).write(to: doc)
        try Data("2".utf8).write(to: pdf)

        let wsURL = reloaded.wsURL("测试工作区")
        reloaded.saveFileList(url: wsURL, paths: [
            "\"\(doc.path)\"",
            "file://\(pdf.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pdf.path)"
        ])
        let loaded = reloaded.loadFileList(url: wsURL)
        expect(loaded == [doc.path, pdf.path], "Sessions load quotes & file://")

        reloaded.togglePin("测试工作区")
        expect(reloaded.isPinned("测试工作区"), "pin toggle")

        reloaded.setNotes(paths: [doc.path], note: "核心文档")
        expect(reloaded.getNote(for: doc.path) == "核心文档", "file_notes persistence")

        let (ordered, counts) = reloaded.buildOrderedRestoreList(paths: [pdf.path, doc.path])
        expect(ordered == [doc.path, pdf.path], "DOC before PDF restore order")
        expect(counts["DOC"] == 1 && counts["PDF"] == 1, "restore counts")
        print("test_repository_compatibility ... ok")

        // 4. Theme schedule resolution
        expect(resolveEffectiveTheme(mode: "dark") == "dark", "dark")
        expect(resolveEffectiveTheme(mode: "light") == "light", "light")
        expect(resolveEffectiveTheme(mode: "schedule", darkStart: 19, darkEnd: 7, nowHour: 22) == "dark", "schedule night")
        expect(resolveEffectiveTheme(mode: "schedule", darkStart: 19, darkEnd: 7, nowHour: 12) == "light", "schedule day")
        print("test_theme_schedule ... ok")

        print("ALL 4 CORE TEST SUITES PASSED!")
    }
}
