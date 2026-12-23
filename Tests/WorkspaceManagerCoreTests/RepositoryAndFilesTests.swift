import Foundation
import WorkspaceManagerCore

enum RepositoryAndFilesTests {
    static func run() throws {
        try withTempDir { tmp in
            // 1. Repository INI, Sessions, Pin, Notes, Restore Order
            let repo = WorkspaceRepository(customBaseDir: tmp)
            repo.config.fontSize = 16
            repo.config.themeMode = "schedule"
            repo.config.darkStartHour = 19
            repo.config.darkEndHour = 7
            repo.saveConfig()

            let reloaded = WorkspaceRepository(customBaseDir: tmp)
            expectEqual(reloaded.config.fontSize, 16, "INI fontSize reload")
            expectEqual(reloaded.config.themeMode, "schedule", "INI themeMode reload")
            expectEqual(reloaded.config.darkStartHour, 19, "INI darkStartHour reload")

            let doc = tmp.appendingPathComponent("a.docx")
            let pdf = tmp.appendingPathComponent("b.pdf")
            let txt = tmp.appendingPathComponent("notes.txt")
            let md = tmp.appendingPathComponent("readme.md")
            let png = tmp.appendingPathComponent("shot.png")
            try Data("1".utf8).write(to: doc)
            try Data("2".utf8).write(to: pdf)
            try Data("hello world".utf8).write(to: txt)
            try Data("# Title\nBody".utf8).write(to: md)
            try Data([0x89, 0x50, 0x4E, 0x47]).write(to: png)

            let wsURL = reloaded.wsURL("测试工作区")
            reloaded.saveFileList(url: wsURL, paths: [
                "\"\(doc.path)\"",
                "file://\(pdf.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pdf.path)"
            ])
            let loaded = reloaded.loadFileList(url: wsURL)
            expectEqual(loaded, [doc.path, pdf.path], "Sessions load quotes & file://")

            reloaded.togglePin("测试工作区")
            expect(reloaded.isPinned("测试工作区"), "pin toggle on")
            reloaded.togglePin("测试工作区")
            expect(!reloaded.isPinned("测试工作区"), "pin toggle off")

            reloaded.setNotes(paths: [doc.path], note: "核心文档")
            expectEqual(reloaded.getNote(for: doc.path), "核心文档", "file_notes persistence")

            let (ordered, counts) = reloaded.buildOrderedRestoreList(paths: [pdf.path, doc.path])
            expectEqual(ordered, [doc.path, pdf.path], "DOC before PDF restore order")
            expectEqual(counts["DOC"], 1, "restore DOC count")
            expectEqual(counts["PDF"], 1, "restore PDF count")
            print("  [PASS] repository_ini_sessions_notes")

            // 2. FileContentExtractor
            let missingParts = FileContentExtractor.extractParts(for: AIAttachment(path: tmp.appendingPathComponent("missing.txt").path))
            if case .text(let msg) = missingParts.first {
                expect(msg.contains("文件不存在"), "missing file message")
            } else {
                expect(false, "expected text part for missing file")
            }

            let dirParts = FileContentExtractor.extractParts(for: AIAttachment(path: tmp.path))
            if case .text(let msg) = dirParts.first {
                expect(msg.contains("文件夹"), "directory listing header")
                expect(msg.contains("notes.txt"), "directory listing contains file")
            } else {
                expect(false, "expected text part for directory")
            }

            let txtParts = FileContentExtractor.extractParts(for: AIAttachment(path: txt.path))
            if case .text(let body) = txtParts.first {
                expect(body.contains("hello world"), "plain text extracted")
            } else {
                expect(false, "expected text part for txt")
            }

            let pngParts = FileContentExtractor.extractParts(for: AIAttachment(path: png.path))
            expectEqual(pngParts.count, 2, "image extraction returns label + inlineData")
            if case .inlineData(let mime, let b64) = pngParts.last {
                expectEqual(mime, "image/png", "png mimeType")
                expect(!b64.isEmpty, "png base64 non-empty")
            } else {
                expect(false, "expected inlineData for png")
            }

            let pdfParts = FileContentExtractor.extractParts(for: AIAttachment(path: pdf.path))
            if case .inlineData(let mime, _) = pdfParts.last {
                expectEqual(mime, "application/pdf", "pdf mimeType")
            } else {
                expect(false, "expected inlineData for small pdf")
            }
            print("  [PASS] file_content_extractor")
        }
    }
}
