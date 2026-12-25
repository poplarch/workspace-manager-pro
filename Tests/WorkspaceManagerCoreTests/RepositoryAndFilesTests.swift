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

        try withTempDir { tmp in
            let repo = WorkspaceRepository(customBaseDir: tmp)
            for bad in ["../escaped", "a/b", "a\\b", ".", "..", "foo/../../x"] {
                expectEqual(repo.createWorkspaceList(named: bad), false, "reject workspace name \(bad)")
            }
            let escaped = repo.baseDir.appendingPathComponent("escaped.txt")
            expect(!FileManager.default.fileExists(atPath: escaped.path), "rejected name does not write outside Sessions")
            expect(!FileManager.default.fileExists(atPath: repo.sessionDir.appendingPathComponent("a").path), "rejected slash name does not create a subdirectory")
            expect(repo.listWorkspaces().isEmpty, "rejected names do not create workspaces")

            expectEqual(repo.createWorkspaceList(named: "  正常  "), true, "create trims a valid name")
            expectEqual(
                repo.inspectFileList(url: repo.wsURL("正常")),
                .paths([]),
                "new workspace file is an empty path list"
            )

            repo.togglePin("正常")
            expectEqual(repo.renameWorkspaceList(from: "正常", to: "新名"), .renamed, "rename moves the list file")
            expect(repo.isPinned("新名"), "rename updates the pin after the file moves")
            expect(!repo.isPinned("正常"), "rename drops the old pin")
            expect(FileManager.default.fileExists(atPath: repo.wsURL("新名").path), "new list file exists")
            expect(!FileManager.default.fileExists(atPath: repo.wsURL("正常").path), "old list file is gone")

            let iniBefore = try Data(contentsOf: repo.iniFile)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: repo.sessionDir.path)
            let failed = repo.renameWorkspaceList(from: "新名", to: "写不进")
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: repo.sessionDir.path)
            expectEqual(failed, .failed, "unwritable Sessions directory fails the rename")
            expectEqual(try Data(contentsOf: repo.iniFile), iniBefore, "failed rename does not rewrite ini")
            expect(repo.isPinned("新名"), "failed rename keeps the old pin")
            expect(!repo.isPinned("写不进"), "failed rename does not pin the new name")
            expect(FileManager.default.fileExists(atPath: repo.wsURL("新名").path), "failed rename leaves the list file")
            expect(!FileManager.default.fileExists(atPath: repo.wsURL("写不进").path), "failed rename creates no new list file")

            let blank = WorkspaceCommands.create(repo: repo, name: "   ")
            expectEqual(blank, WorkspaceNameCommand(), "blank create does nothing")

            let rejected = WorkspaceCommands.create(repo: repo, name: "a/b")
            expectEqual(rejected.statusMessage, "工作区名称无效", "create reports an invalid name")
            expectEqual(rejected.refreshList, false, "invalid create does not refresh")
            expectEqual(rejected.selectName, nil, "invalid create does not select")

            let created = WorkspaceCommands.create(repo: repo, name: "  甲  ")
            expectEqual(created.statusMessage, "已创建工作区 [甲]", "create reports the trimmed name")
            expectEqual(created.selectName, "甲", "create selects the new workspace")
            expectEqual(created.refreshList, true, "create refreshes the list")

            _ = WorkspaceCommands.create(repo: repo, name: "乙")
            let blocked = WorkspaceCommands.rename(repo: repo, oldName: "甲", newName: "乙", selectedName: "甲")
            expectEqual(blocked.statusMessage, "工作区 [乙] 已存在", "rename reports an existing name")
            expectEqual(blocked.refreshList, false, "existing name does not refresh")
            expectEqual(blocked.selectName, nil, "existing name does not change selection")
            expect(FileManager.default.fileExists(atPath: repo.wsURL("甲").path), "blocked rename keeps the source")

            let same = WorkspaceCommands.rename(repo: repo, oldName: "甲", newName: "甲", selectedName: "甲")
            expectEqual(same, WorkspaceNameCommand(), "same name is a no-op")

            let moved = WorkspaceCommands.rename(repo: repo, oldName: "甲", newName: "丙", selectedName: "乙")
            expectEqual(moved.statusMessage, "已重命名工作区为 [丙]", "rename reports success")
            expectEqual(moved.refreshList, true, "successful rename refreshes")
            expectEqual(moved.selectName, nil, "rename does not steal selection from another workspace")

            let selectedMove = WorkspaceCommands.rename(repo: repo, oldName: "丙", newName: "丁", selectedName: "丙")
            expectEqual(selectedMove.selectName, "丁", "rename selects the new name when it was selected")
            expectEqual(selectedMove.statusMessage, "已重命名工作区为 [丁]", "selected rename reports the new name")

            let iniBeforeCommand = try Data(contentsOf: repo.iniFile)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: repo.sessionDir.path)
            let commandFailed = WorkspaceCommands.rename(repo: repo, oldName: "丁", newName: "戊", selectedName: "丁")
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: repo.sessionDir.path)
            expectEqual(commandFailed.statusMessage, "重命名工作区失败", "failed rename reports failure")
            expectEqual(commandFailed.refreshList, false, "failed rename does not refresh")
            expectEqual(commandFailed.selectName, nil, "failed rename does not change selection")
            expectEqual(try Data(contentsOf: repo.iniFile), iniBeforeCommand, "failed command does not rewrite ini")
            expect(FileManager.default.fileExists(atPath: repo.wsURL("丁").path), "failed command leaves the selected workspace file")
            print("  [PASS] workspace_name_and_rename")
        }

        try withTempDir { tmp in
            let sessions = tmp.appendingPathComponent("Sessions", isDirectory: true)
            try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
            let list = sessions.appendingPathComponent("保持.txt")
            let listBody = Data("/tmp/keep.txt\n".utf8)
            try listBody.write(to: list)
            let notes = tmp.appendingPathComponent("file_notes.json")
            let notesBody = Data("{\"keep\":\"yes\"}".utf8)
            try notesBody.write(to: notes)
            let brokenDir = sessions.appendingPathComponent("ai_sessions", isDirectory: true)
            try FileManager.default.createDirectory(at: brokenDir, withIntermediateDirectories: true)
            try Data("{bad".utf8).write(to: brokenDir.appendingPathComponent("broken.json"))

            _ = WorkspaceRepository(customBaseDir: tmp)
            expectEqual(try Data(contentsOf: list), listBody, "manifest creation does not change a workspace list")
            expectEqual(try Data(contentsOf: notes), notesBody, "manifest creation does not change notes")
            let manifestURL = tmp.appendingPathComponent("manifest.json")
            expect(FileManager.default.fileExists(atPath: manifestURL.path), "manifest is at the data root")
            expect(
                !FileManager.default.fileExists(atPath: sessions.appendingPathComponent("manifest.json").path),
                "manifest is not inside Sessions"
            )
            let manifest = try JSONDecoder().decode(WorkspaceDataManifest.self, from: Data(contentsOf: manifestURL))
            expectEqual(manifest.schemaVersion, 1, "schema version is 1")
            expectEqual(manifest.appVersion, APP_VERSION, "manifest records the app version")
            expectEqual(
                WorkspaceRepository(customBaseDir: tmp).listWorkspaces().map(\.name),
                ["保持"],
                "manifest is not listed as a workspace"
            )
            let manifestBody = try Data(contentsOf: manifestURL)
            _ = WorkspaceRepository(customBaseDir: tmp)
            expectEqual(try Data(contentsOf: list), listBody, "opening again does not change the workspace list")
            expectEqual(try Data(contentsOf: manifestURL), manifestBody, "an existing manifest is left unchanged")
            print("  [PASS] data_manifest")
        }

        expectEqual(WorkspaceLoad.decision(load: .missing, loadToken: 1, currentToken: 1), .discard, "missing list is not applied")
        expectEqual(WorkspaceLoad.decision(load: .unreadable, loadToken: 1, currentToken: 1), .discard, "unreadable list is not applied")
        expectEqual(WorkspaceLoad.decision(load: .paths(["/tmp/a"]), loadToken: 1, currentToken: 2), .discard, "stale load token is discarded")
        expectEqual(WorkspaceLoad.decision(load: .paths(["/tmp/a"]), loadToken: 2, currentToken: 2), .apply(["/tmp/a"]), "current readable load is applied")
        expectEqual(WorkspaceLoad.decision(load: .paths([]), loadToken: 3, currentToken: 3), .apply([]), "a readable empty file is a real empty list")
        try withTempDir { tmp in
            let repo = WorkspaceRepository(customBaseDir: tmp)
            let url = repo.wsURL("保持")
            let body = Data("/tmp/keep.txt\n".utf8)
            try body.write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
            let load = repo.inspectFileList(url: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
            expectEqual(load, .unreadable, "protected workspace list is unreadable")
            expectEqual(WorkspaceLoad.decision(load: load, loadToken: 1, currentToken: 1), .discard, "unreadable load is not saved as empty")
            expectEqual(try Data(contentsOf: url), body, "discarding a failed load does not rewrite the file")
        }
        print("  [PASS] workspace_load_decision")

        try withTempDir { tmp in
            let repo = WorkspaceRepository(customBaseDir: tmp)
            let docs = tmp.appendingPathComponent("docs", isDirectory: true)
            try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
            let source = docs.appendingPathComponent("旧文件.txt")
            try Data("body".utf8).write(to: source)
            let oldPath = source.path
            repo.saveFileList(url: repo.wsURL("甲"), paths: [oldPath, docs.appendingPathComponent("其他.txt").path])
            repo.saveFileList(url: repo.wsURL("乙"), paths: [oldPath])
            repo.setNotes(paths: [oldPath], note: "备注")

            let occupied = docs.appendingPathComponent("已存在.txt")
            try Data("taken".utf8).write(to: occupied)
            let listsBefore = (
                try Data(contentsOf: repo.wsURL("甲")),
                try Data(contentsOf: repo.wsURL("乙"))
            )
            let notesBefore = try Data(contentsOf: repo.notesFile)
            expectEqual(
                UserFileGateway.renameDiskFile(repo: repo, oldPath: oldPath, newFileName: "已存在.txt"),
                .destinationExists,
                "rename refuses an existing destination"
            )
            expectEqual(try Data(contentsOf: repo.wsURL("甲")), listsBefore.0, "blocked rename leaves the first list")
            expectEqual(try Data(contentsOf: repo.wsURL("乙")), listsBefore.1, "blocked rename leaves the second list")
            expectEqual(try Data(contentsOf: repo.notesFile), notesBefore, "blocked rename leaves notes")
            expect(FileManager.default.fileExists(atPath: oldPath), "blocked rename leaves the original file")
            expectEqual(try String(contentsOf: occupied, encoding: .utf8), "taken", "blocked rename leaves the destination file")

            let renamed = UserFileGateway.renameDiskFile(repo: repo, oldPath: oldPath, newFileName: "新文件.txt")
            let newPath = docs.appendingPathComponent("新文件.txt").path
            expectEqual(renamed, .renamed(newPath: newPath), "rename returns the new path")
            expect(!FileManager.default.fileExists(atPath: oldPath), "renamed file is gone from the old path")
            expectEqual(try String(contentsOf: URL(fileURLWithPath: newPath), encoding: .utf8), "body", "renamed file keeps its contents")
            expectEqual(repo.loadFileList(url: repo.wsURL("甲")), [newPath, docs.appendingPathComponent("其他.txt").path], "first list uses the new path")
            expectEqual(repo.loadFileList(url: repo.wsURL("乙")), [newPath], "second list uses the new path")
            expectEqual(repo.getNote(for: newPath), "备注", "note follows the new path")
            expectEqual(repo.getNote(for: oldPath), "", "old note key is gone")

            let previous = [oldPath]
            repo.saveFileList(url: repo.wsURL("甲"), paths: previous)
            try Data("keep".utf8).write(to: source)
            let removal = WorkspaceListEdits.removal(order: previous, selected: [oldPath])
            expectEqual(removal.removed, [oldPath], "list removal records the path")
            repo.saveFileList(url: repo.wsURL("甲"), paths: removal.remaining)
            expect(FileManager.default.fileExists(atPath: oldPath), "removing a list row leaves the file")
            expectEqual(repo.loadFileList(url: repo.wsURL("甲")), [], "removed path is gone from the list")
            repo.saveFileList(url: repo.wsURL("甲"), paths: previous)
            expectEqual(repo.loadFileList(url: repo.wsURL("甲")), [oldPath], "undo puts the path back")
            expect(FileManager.default.fileExists(atPath: oldPath), "undo does not need to recreate the file")
            print("  [PASS] user_file_gateway")
        }

        try withTempDir { tmp in
            let repo = WorkspaceRepository(customBaseDir: tmp)
            let docs = tmp.appendingPathComponent("docs", isDirectory: true)
            try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
            let source = docs.appendingPathComponent("shared.txt")
            try Data("shared".utf8).write(to: source)
            let path = source.path
            let keepA = docs.appendingPathComponent("keep-a.txt").path
            let keepB = docs.appendingPathComponent("keep-b.txt").path
            repo.saveFileList(url: repo.wsURL("甲"), paths: [path, keepA])
            repo.saveFileList(url: repo.wsURL("乙"), paths: [path, keepB])
            repo.setNotes(paths: [path], note: "待删")

            let moved = UserFileGateway.trashEverywhere(repo: repo, paths: [path], trasher: RelocatingTrash())
            expectEqual(moved.trashed, [path], "fake trash reports the path")
            expectEqual(moved.failures, [], "fake trash has no failure")
            expectEqual(moved.lists, .updated, "both lists update")
            expect(!FileManager.default.fileExists(atPath: path), "trashed file leaves its original path")
            expectEqual(repo.loadFileList(url: repo.wsURL("甲")), [keepA], "first workspace drops only the trashed path")
            expectEqual(repo.loadFileList(url: repo.wsURL("乙")), [keepB], "second workspace drops only the trashed path")
            expectEqual(repo.getNote(for: path), "", "trashed path note is removed")
            let undo = moved.undo
            expectEqual(undo?.files.map(\.originalPath), [path], "undo remembers the original path")
            let names = Set(undo?.lists.map(\.fileName) ?? [])
            expectEqual(names, Set(["甲.txt", "乙.txt"]), "undo remembers every changed list")
            let problems = UserFileGateway.restoreTrashed(repo: repo, record: undo!)
            expectEqual(problems, [], "putting the file back reports no problem")
            expectEqual(try String(contentsOf: source, encoding: .utf8), "shared", "the file is back at its original path")
            expect(!FileManager.default.fileExists(atPath: undo!.files[0].trashPath), "the trash copy is removed")
            expectEqual(repo.loadFileList(url: repo.wsURL("甲")), [path, keepA], "the first list is restored")
            expectEqual(repo.loadFileList(url: repo.wsURL("乙")), [path, keepB], "the second list is restored")
            expectEqual(repo.getNote(for: path), "待删", "the note is restored")
            repo.saveFileList(url: repo.wsURL("甲"), paths: [keepA])
            repo.saveFileList(url: repo.wsURL("乙"), paths: [keepB])

            let again = docs.appendingPathComponent("again.txt")
            try Data("again".utf8).write(to: again)
            let againPath = again.path
            repo.saveFileList(url: repo.wsURL("1"), paths: [againPath, keepA])
            repo.saveFileList(url: repo.wsURL("2"), paths: [againPath, keepB])
            repo.setNotes(paths: [againPath], note: "留下")
            let secondURL = repo.wsURL("2")
            let secondBefore = try Data(contentsOf: secondURL)
            let partial = UserFileGateway.trashEverywhere(
                repo: repo,
                paths: [againPath],
                trasher: RelocatingTrash(),
                saveList: { url, paths in
                    if url.lastPathComponent == "2.txt" { return false }
                    return repo.saveFileList(url: url, paths: paths)
                }
            )
            expectEqual(partial.trashed, [againPath], "the file is trashed before the list write")
            expect(!FileManager.default.fileExists(atPath: againPath), "failed list write does not restore the file")
            if case .failed = partial.lists {
            } else {
                expect(false, "second list write failure is reported")
            }
            expectEqual(repo.loadFileList(url: repo.wsURL("1")), [keepA], "first list keeps its other path")
            expectEqual(try Data(contentsOf: secondURL), secondBefore, "failed list is not replaced, including not emptied")
            expectEqual(repo.getNote(for: againPath), "留下", "notes stay until every list write succeeds")
            print("  [PASS] trash_updates_every_list")
        }
    }
}

private struct RelocatingTrash: UserFileTrashing {
    func fileExists(atPath path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    func trashItem(at url: URL) throws {
        _ = try trashItemReportingLocation(at: url)
    }

    func trashItemReportingLocation(at url: URL) throws -> URL? {
        let destination = url.deletingLastPathComponent().appendingPathComponent("trashed-" + url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}
