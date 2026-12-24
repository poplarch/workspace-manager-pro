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

            let utf16URL = reloaded.sessionDir.appendingPathComponent("utf16.txt")
            var utf16 = Data([0xFF, 0xFE])
            for unit in "/tmp/alpha.txt\n".utf16 {
                utf16.append(UInt8(unit & 0xFF))
                utf16.append(UInt8(unit >> 8))
            }
            try utf16.write(to: utf16URL)
            expectEqual(reloaded.loadFileList(url: utf16URL), ["/tmp/alpha.txt"], "UTF-16 LE session list")

            let gbEnc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            ))
            let gbURL = reloaded.sessionDir.appendingPathComponent("gb.txt")
            let gbText = "/tmp/周报.txt\n"
            let gbData = gbText.data(using: gbEnc)
            expect(gbData != nil, "GB18030 fixture encodes")
            try gbData!.write(to: gbURL)
            expectEqual(reloaded.loadFileList(url: gbURL), ["/tmp/周报.txt"], "GB18030 session list")

            expectEqual(
                reloaded.loadFileList(url: tmp.appendingPathComponent("missing-session.txt")),
                [],
                "missing session file loads as an empty list"
            )
            expectEqual(
                reloaded.inspectFileList(url: tmp.appendingPathComponent("missing-session.txt")),
                .missing,
                "inspect distinguishes a missing session file"
            )

            let emptyURL = reloaded.sessionDir.appendingPathComponent("empty.txt")
            try Data().write(to: emptyURL)
            expectEqual(
                reloaded.inspectFileList(url: emptyURL),
                .paths([]),
                "an existing empty file is an empty path list, not missing"
            )

            let notAFile = tmp.appendingPathComponent("not-a-list")
            try FileManager.default.createDirectory(at: notAFile, withIntermediateDirectories: true)
            expectEqual(
                reloaded.inspectFileList(url: notAFile),
                .unreadable,
                "a directory is unreadable, not an empty workspace"
            )

            let protected = reloaded.sessionDir.appendingPathComponent("protected.txt")
            let protectedBody = Data("/tmp/keep.txt\n".utf8)
            try protectedBody.write(to: protected)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: protected.path)
            expectEqual(
                reloaded.inspectFileList(url: protected),
                .unreadable,
                "unreadable session file is not reported as empty"
            )
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: protected.path)
            expectEqual(try Data(contentsOf: protected), protectedBody, "inspect does not modify the session file")

            if case .paths(let inspected) = reloaded.inspectFileList(url: wsURL) {
                expectEqual(inspected, [doc.path, pdf.path], "inspect returns the same paths as a readable list")
            } else {
                expect(false, "readable session file should load as paths")
            }

            try Data("/tmp/recent.txt\n".utf8).write(to: reloaded.autosaveFile)
            reloaded.saveFileList(url: reloaded.wsURL("Keep"), paths: ["/tmp/keep.txt"])
            let listed = reloaded.listWorkspaces().map(\.name)
            expect(listed.contains("Keep"), "real workspace is listed")
            expect(!listed.contains("AutoSave"), "AutoSave.txt is not a workspace")

            let portable = tmp.appendingPathComponent("portable-app")
            try FileManager.default.createDirectory(at: portable, withIntermediateDirectories: true)
            try Data().write(to: portable.appendingPathComponent("portable.flag"))
            expectEqual(resolveDataDir(appDir: portable).path, portable.path, "portable.flag selects the app directory")

            let beside = tmp.appendingPathComponent("beside-app")
            try FileManager.default.createDirectory(at: beside.appendingPathComponent("Sessions"), withIntermediateDirectories: true)
            expectEqual(resolveDataDir(appDir: beside).path, beside.path, "writable Sessions directory selects the app directory")

            let plain = tmp.appendingPathComponent("plain-app")
            try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
            let fallback = resolveDataDir(appDir: plain)
            expect(fallback.path != plain.path, "without portable data, resolveDataDir leaves the app directory")
            expect(fallback.lastPathComponent == "WorkspaceManagerPro", "fallback directory is WorkspaceManagerPro")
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
