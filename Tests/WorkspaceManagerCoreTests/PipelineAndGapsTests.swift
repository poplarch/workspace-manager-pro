import AppKit
import Foundation
import WorkspaceManagerCore

enum PipelineAndGapsTests {
    static func run() throws {
        unitContracts()
        try repositoryEdges()
        try extractorEdges()
        try userPipeline()
        print("  [PASS] pipeline_and_gaps")
    }

    private static func unitContracts() {
        expectEqual(FileTypeGroup.from(extension: ".DOCX"), .doc, "doc group")
        expectEqual(FileTypeGroup.from(extension: "xlsx"), .xls, "xls group")
        expectEqual(FileTypeGroup.from(extension: "pptx"), .ppt, "ppt group")
        expectEqual(FileTypeGroup.from(extension: "pdf"), .pdf, "pdf group")
        expectEqual(FileTypeGroup.from(extension: "heic"), .img, "image group")
        expectEqual(FileTypeGroup.from(extension: "swift"), .code, "code group")
        expectEqual(FileTypeGroup.from(extension: "7z"), .zip, "archive group")
        expectEqual(FileTypeGroup.from(extension: "unknown"), .other, "other group")
        expectEqual(formatFileSize(1024 * 1024 * 1024), "1.00 GB", "formatFileSize GB")

        expectEqual(cleanImportedPath("\u{feff}  /tmp/a.txt  "), "/tmp/a.txt", "strip BOM and space")
        expectEqual(cleanImportedPath("'/tmp/a.txt'"), "/tmp/a.txt", "strip single quotes")
        expectEqual(cleanImportedPath("file:///tmp/a%20b.txt"), "/tmp/a b.txt", "decode file URL")
        expectEqual(WorkspaceRepository.noteKey(""), "", "empty note key")
        expectEqual(WorkspaceRepository.noteKey("file:///tmp/a.txt"), "/tmp/a.txt", "note key cleans file URL")

        let missing = FileEntry.fromPath("/tmp/wm_missing_\(UUID().uuidString).txt")
        expectEqual(missing.exists, false, "missing file does not exist")
        expectEqual(missing.timeStr, "文件不存在", "missing file time label")
        expect(missing.matches(query: ""), "matches follows a positive score")
        var tagged = missing
        tagged.sourceWorkspace = "工作区"
        expect(tagged.id.contains("工作区::"), "entry id keeps the workspace")

        let emptyPy = PinyinHelper.tokens(for: "")
        expectEqual(emptyPy.full, "", "empty pinyin full")
        expectEqual(emptyPy.initials, "", "empty pinyin initials")
        expectEqual(PinyinHelper.tokens(for: "ABC").initials, "", "ASCII has no initials")
        let cached = PinyinHelper.tokens(for: "ABC")
        expectEqual(cached.full, "abc", "ASCII pinyin cache returns the same full form")
        let chinese = PinyinHelper.tokens(for: "项目")
        expect(chinese.full.contains("xiangmu"), "mandarin full pinyin")
        expect(!chinese.initials.isEmpty, "mandarin initials")

        expect(ThemePalette.forTheme("DARK").isDark, "dark palette")
        expect(!ThemePalette.forTheme("light").isDark, "unknown or light palette is the light theme")
        let color = NSColor(hex: "#336699")
        let rgb = color.usingColorSpace(.sRGB)!
        expect(abs(rgb.redComponent - 0x33 / 255.0) < 0.01, "hex red channel")

        expectEqual(ThinkingLevel.high.displayName, "高", "thinking display name")
        expectEqual(ThinkingLevel.high.geminiThinkingLevel, "HIGH", "thinking level token")
        expectEqual(ThinkingLevel.low.geminiThinkingBudget, 1024, "low thinking budget")
        expectEqual(ThinkingLevel.medium.geminiThinkingBudget, 8192, "medium thinking budget")
        expectEqual(ThinkingLevel.high.geminiThinkingBudget, 24576, "high thinking budget")
        expectEqual(AIModelOption.defaultModels.count, 2, "bundled model options")

        let attachment = AIAttachment(path: "/tmp/wm_missing_\(UUID().uuidString).bin")
        expectEqual(attachment.exists, false, "missing attachment")
        expectEqual(attachment.sizeStr, "缺失", "missing attachment size")
    }

    private static func repositoryEdges() throws {
        try withTempDir { tmp in
            let notesURL = tmp.appendingPathComponent("file_notes.json")
            try Data("not-json".utf8).write(to: notesURL)
            let broken = WorkspaceRepository(customBaseDir: tmp)
            expectEqual(broken.getNote(for: "/tmp/a"), "", "corrupt notes load as empty memory")
            expectEqual(try String(contentsOf: notesURL, encoding: .utf8), "not-json", "corrupt notes are not rewritten")

            let repo = WorkspaceRepository(customBaseDir: tmp.appendingPathComponent("repo"))
            let oldPath = tmp.appendingPathComponent("old.txt").path
            let newPath = tmp.appendingPathComponent("new.txt").path
            repo.setNotes(paths: [oldPath], note: "核心文档")
            repo.renameNote(oldPath: oldPath, newPath: newPath)
            expectEqual(repo.getNote(for: newPath), "核心文档", "renameNote moves the note")
            expectEqual(repo.getNote(for: oldPath), "", "renameNote removes the old key")
            repo.setNotes(paths: [newPath], note: "   ")
            expectEqual(repo.getNote(for: newPath), "", "blank note deletes the key")

            expectEqual(repo.togglePin("甲"), true, "pin returns true when added")
            repo.renamePinned(oldName: "甲", newName: "乙")
            expect(repo.isPinned("乙"), "renamePinned keeps the pin")
            expect(!repo.isPinned("甲"), "renamePinned drops the old name")
            repo.removePinned("乙")
            expect(!repo.isPinned("乙"), "removePinned")

            repo.setWorkspaceOrder(["A", "A", "", "B"])
            repo.prependWorkspaceOrder("C")
            repo.renameWorkspaceOrder(oldName: "A", newName: "A2")
            repo.removeWorkspaceOrder("B")
            let reloaded = WorkspaceRepository(customBaseDir: repo.baseDir)
            expectEqual(reloaded.config.workspaceOrder, ["C", "A2"], "workspace order round trip")

            let ini = """
            # comment
            ; also
            [Settings]
            fontsize = 18
            unknownkey = ignore-me
            """
            try ini.write(to: reloaded.iniFile, atomically: true, encoding: .utf8)
            let fromINI = WorkspaceRepository(customBaseDir: repo.baseDir)
            expectEqual(fromINI.config.fontSize, 18, "INI ignores comments and unknown keys")

            AppLogger.shared.configure(dataDir: tmp, levelName: "silent")
            AppLogger.shared.info("should-not-write")
            let logURL = tmp.appendingPathComponent("workspace_manager.log")
            expect(!FileManager.default.fileExists(atPath: logURL.path), "silent logger does not create a file")
            AppLogger.shared.configure(dataDir: tmp, levelName: "info")
            AppLogger.shared.info("hello-log")
            AppLogger.shared.debug("hidden-debug")
            let logText = try String(contentsOf: logURL, encoding: .utf8)
            expect(logText.contains("hello-log"), "info log is written")
            expect(!logText.contains("hidden-debug"), "debug is dropped at info level")
            AppLogger.shared.configure(dataDir: tmp, levelName: "silent")
        }
    }

    private static func extractorEdges() throws {
        try withTempDir { tmp in
            let binary = tmp.appendingPathComponent("blob.bin")
            try Data([0xFF, 0x00, 0xFE]).write(to: binary)
            let parts = FileContentExtractor.extractParts(for: AIAttachment(path: binary.path))
            if case .text(let msg) = parts.first {
                expect(msg.contains("暂不支持"), "non-text binary is not sent as text")
            } else {
                expect(false, "binary extraction returns text")
            }

            let long = tmp.appendingPathComponent("long.txt")
            try String(repeating: "a", count: 60_001).write(to: long, atomically: true, encoding: .utf8)
            let longParts = FileContentExtractor.extractParts(for: AIAttachment(path: long.path))
            if case .text(let body) = longParts.first {
                expect(body.contains("已截断"), "long text is truncated")
            } else {
                expect(false, "long text extraction returns text")
            }

            let rtf = tmp.appendingPathComponent("note.rtf")
            try Data("{\\rtf1 hello-rtf}".utf8).write(to: rtf)
            let rtfParts = FileContentExtractor.extractParts(for: AIAttachment(path: rtf.path))
            if case .text(let body) = rtfParts.first {
                expect(body.contains("hello-rtf"), "rtf goes through textutil")
            } else {
                expect(false, "rtf extraction returns text")
            }
        }
    }

    /// Data-plane path a user hits: workspace list, note, search, attachment extract, AI session reload.
    /// This does not open the GUI, the network, or the login keychain.
    private static func userPipeline() throws {
        try withTempDir { tmp in
            let repo = WorkspaceRepository(customBaseDir: tmp)
            let doc = tmp.appendingPathComponent("项目周报.docx")
            try Data("body".utf8).write(to: doc)
            let ws = repo.wsURL("流水线")
            repo.saveFileList(url: ws, paths: [doc.path])
            repo.setNotes(paths: [doc.path], note: "已完成")

            let again = WorkspaceRepository(customBaseDir: tmp)
            let paths = again.loadFileList(url: again.wsURL("流水线"))
            expectEqual(paths, [doc.path], "pipeline reloads the workspace list")
            let entry = FileEntry.fromPath(paths[0], note: again.getNote(for: paths[0]))
            expect(entry.matchScore(query: "xmzb") > 0, "pipeline search still matches initials")
            expect(entry.matchScore(query: "yiwancheng") > 0, "pipeline search still matches the note")

            let extracted = FileContentExtractor.extractParts(for: AIAttachment(path: doc.path))
            if case .text(let body) = extracted.first {
                expect(body.contains("body"), "pipeline extracts the attached file")
            } else {
                expect(false, "pipeline extraction returns text")
            }

            let store = AISessionStore(sessionDir: tmp.appendingPathComponent("Sessions"))
            let session = AIChatSession(
                title: "流水线对话",
                messages: [AIMessage(role: .user, content: "总结", attachments: [AIAttachment(path: doc.path)])]
            )
            store.saveSession(session)
            let loaded = store.loadSessions()
            expectEqual(loaded.count, 1, "pipeline reloads the AI session")
            expectEqual(loaded[0].messages[0].attachments[0].path, doc.path, "pipeline keeps the attachment path")
            expect(FileManager.default.fileExists(atPath: doc.path), "pipeline does not delete the original file")
        }
    }
}
