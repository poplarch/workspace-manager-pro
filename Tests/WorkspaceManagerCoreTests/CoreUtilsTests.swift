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
        expectEqual(APP_VERSION, "1.2.10", "APP_VERSION is 1.2.10")
        expectEqual(CHANGELOG_ENTRIES.first?.version, "1.2.10", "Latest changelog is 1.2.10")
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

        // 5. SemanticVersion & GitHubReleaseParser
        expectEqual(SemanticVersion.isNewer("v1.2.5", than: "1.2.4"), true, "patch bump newer")
        expectEqual(SemanticVersion.isNewer("1.3.0", than: "v1.2.9"), true, "minor bump newer")
        expectEqual(SemanticVersion.isNewer("2.0", than: "1.9.9"), true, "major bump newer")
        expectEqual(SemanticVersion.isNewer("v1.2.4", than: "1.2.4"), false, "same version not newer")
        expectEqual(SemanticVersion.isNewer("1.2.3", than: "1.2.4"), false, "older version not newer")

        let releaseJSON = """
        {
          "tag_name": "v1.2.5",
          "name": "v1.2.5 Release",
          "body": "- 修复问题\\n- 新增自动更新",
          "published_at": "2026-12-29T06:00:00Z",
          "html_url": "https://github.com/poplarch/workspace-manager-pro/releases/tag/v1.2.5",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "WorkspaceManagerPro-v1.2.5-macOS-universal.dmg",
              "size": 6916438,
              "browser_download_url": "https://github.com/poplarch/workspace-manager-pro/releases/download/v1.2.5/WorkspaceManagerPro-v1.2.5-macOS-universal.dmg"
            }
          ]
        }
        """
        let parsedRel = try GitHubReleaseParser.parseLatestRelease(data: Data(releaseJSON.utf8))
        expectEqual(parsedRel.version, "1.2.5", "parsed release version")
        expectEqual(parsedRel.dmgAssetName, "WorkspaceManagerPro-v1.2.5-macOS-universal.dmg", "parsed dmg asset name")
        expectEqual(parsedRel.dmgSizeBytes, 6916438, "parsed dmg size")
        print("  [PASS] updater_version_and_release_parser")

        try allPrefixFilter()
    }

    private static func allPrefixFilter() throws {
        try withTempDir { tmp in
            let weekly = tmp.appendingPathComponent("项目周报.docx")
            let finance = tmp.appendingPathComponent("财务报表.xlsx")
            let pdf = tmp.appendingPathComponent("报告.pdf")
            try Data("a".utf8).write(to: weekly)
            try Data("b".utf8).write(to: finance)
            try Data("c".utf8).write(to: pdf)
            var current = FileEntry.fromPath(weekly.path)
            current.sourceWorkspace = "甲"
            var other = FileEntry.fromPath(finance.path)
            other.sourceWorkspace = "乙"
            var pdfEntry = FileEntry.fromPath(pdf.path)
            pdfEntry.sourceWorkspace = "乙"
            let currentEntries = [current]
            let everyone = [current, other, pdfEntry]

            func matching(_ query: String, in entries: [FileEntry]) -> [FileEntry] {
                guard !query.isEmpty else { return entries }
                return entries.filter { $0.matches(query: query) }
            }

            let localHit = WorkspaceFilter.apply(
                query: "周报",
                currentEntries: currentEntries,
                otherWorkspaceMatches: { _ in
                    expect(false, "local hit must not scan other workspaces")
                    return []
                },
                allWorkspaceMatches: { _ in
                    expect(false, "local hit is not a global search")
                    return []
                }
            )
            expectEqual(localHit.isGlobalSearch, false, "plain query stays in the current workspace")
            expectEqual(localHit.fallbackCount, 0, "local hit has no fallback")
            expectEqual(localHit.entries.map(\.name), ["项目周报.docx"], "local hit keeps the current file")

            var otherQuery = ""
            let localMiss = WorkspaceFilter.apply(
                query: "财务",
                currentEntries: currentEntries,
                otherWorkspaceMatches: { query in
                    otherQuery = query
                    return matching(query, in: everyone.filter { $0.sourceWorkspace != "甲" })
                },
                allWorkspaceMatches: { _ in
                    expect(false, "fallback must not switch to the global list")
                    return []
                }
            )
            expectEqual(otherQuery, "财务", "fallback uses the original query")
            expectEqual(localMiss.isGlobalSearch, false, "fallback does not activate global search")
            expectEqual(localMiss.entries, [], "fallback does not replace the current list")
            expectEqual(localMiss.fallbackCount, 1, "fallback only counts the other workspace")

            var globalQuery = ""
            let global = WorkspaceFilter.apply(
                query: "  ALL:财务  ",
                currentEntries: currentEntries,
                otherWorkspaceMatches: { _ in
                    expect(false, "all: must not use the fallback scan")
                    return []
                },
                allWorkspaceMatches: { query in
                    globalQuery = query
                    return matching(query, in: everyone)
                }
            )
            expectEqual(globalQuery, "财务", "all: is stripped once and trimmed")
            expectEqual(global.isGlobalSearch, true, "all: is a global search")
            expectEqual(global.fallbackCount, 0, "global search clears the fallback count")
            expectEqual(global.entries.map(\.name), ["财务报表.xlsx"], "all: returns matches from every workspace")

            var nestedQuery = ""
            _ = WorkspaceFilter.apply(
                query: "all:all:pdf",
                currentEntries: currentEntries,
                otherWorkspaceMatches: { _ in [] },
                allWorkspaceMatches: { query in
                    nestedQuery = query
                    return matching(query, in: everyone)
                }
            )
            expectEqual(nestedQuery, "all:pdf", "a second all: is left for the normal scorer")
            expectEqual(
                everyone.filter { $0.matches(query: "all:pdf") }.count,
                0,
                "all:pdf is not an extension query"
            )

            var spacedQuery = ""
            let spaced = WorkspaceFilter.apply(
                query: "all:周报 | 财务",
                currentEntries: currentEntries,
                otherWorkspaceMatches: { _ in [] },
                allWorkspaceMatches: { query in
                    spacedQuery = query
                    return matching(query, in: everyone)
                }
            )
            expectEqual(spacedQuery, "周报 | 财务", "spaces around the pipe stay in the subquery")
            expectEqual(spaced.entries, [], "spaced pipe stays AND inside all:")

            let either = WorkspaceFilter.apply(
                query: "all:周报|财务",
                currentEntries: currentEntries,
                otherWorkspaceMatches: { _ in [] },
                allWorkspaceMatches: { query in matching(query, in: everyone) }
            )
            expectEqual(
                either.entries.map(\.name),
                ["项目周报.docx", "财务报表.xlsx"],
                "all: keeps OR when the pipe has no spaces"
            )
        }
        print("  [PASS] all_prefix_filter")
        historyScanContracts()
    }

    private static func historyScanContracts() {
        let older = ["/work/a.txt", "/work/b.txt", "/work/c.txt", "/work/d.txt", "/work/newest.txt"]
        let times = [
            "/work/a.txt": 10.0,
            "/work/b.txt": 40.0,
            "/work/c.txt": 30.0,
            "/work/d.txt": 20.0,
            "/work/newest.txt": 100.0
        ]
        let ranked = RecentHistoryService.assemble(
            spotlightLines: older,
            maxScan: 2,
            isFile: { _ in true },
            modificationTime: { times[$0] ?? 0 }
        )
        expect(ranked.contains("/work/newest.txt"), "a newer file is kept even when it arrives late")
        expectEqual(ranked, ["/work/newest.txt", "/work/b.txt"], "only the configured number of newest files are kept")
        expect(
            !RecentHistoryService.assemble(
                spotlightLines: ["/Users/a/Library/secret.txt", "/ok/file.txt"],
                maxScan: 5,
                isFile: { _ in true },
                modificationTime: { _ in 1 }
            ).contains("/Users/a/Library/secret.txt"),
            "Library paths stay excluded"
        )

        expectEqual(HistoryScanGeneration.shouldPublish(scan: 1, current: 2), false, "an older scan is not published")
        expectEqual(HistoryScanGeneration.shouldPublish(scan: 2, current: 2), true, "the latest scan is published")

        // Fallback window expansion & max(lastUsedAt, modifiedAt) ranking
        var fetchedWindows: [Int] = []
        let fallbackItems = RecentHistoryService.assembleWithFallback(
            windows: [(30, 14), (90, 90), (180, 180)],
            maxScan: 3,
            fetchLines: { lastUsedDays, _ in
                fetchedWindows.append(lastUsedDays)
                switch lastUsedDays {
                case 30: return ["/work/old_mod_new_open.epub", "/work/recent_mod.txt"]
                case 90: return ["/work/recent_mod.txt", "/work/older.pdf"]
                case 180: return ["/work/should_not_fetch.txt"]
                default: return []
                }
            },
            isFile: { _ in true },
            modificationTime: { path in
                switch path {
                case "/work/old_mod_new_open.epub": return 10.0
                case "/work/recent_mod.txt": return 50.0
                case "/work/older.pdf": return 40.0
                default: return 0
                }
            },
            lastUsedTime: { path in
                switch path {
                case "/work/old_mod_new_open.epub": return 90.0
                case "/work/recent_mod.txt": return nil
                case "/work/older.pdf": return 20.0
                default: return nil
                }
            }
        )
        expectEqual(fetchedWindows, [30, 90], "stops expanding once maxScan is reached")
        expectEqual(
            fallbackItems.map(\.path),
            ["/work/old_mod_new_open.epub", "/work/recent_mod.txt", "/work/older.pdf"],
            "ranks by max(lastUsedAt, modifiedAt) and falls back to modifiedAt when lastUsedAt is nil"
        )
        expectEqual(fallbackItems[0].activityAt, 90.0, "activityAt uses newer lastUsedAt")
        expectEqual(fallbackItems[1].activityAt, 50.0, "activityAt falls back to modifiedAt")
        expectEqual(fallbackItems[2].activityAt, 40.0, "activityAt keeps newer modifiedAt over older lastUsedAt")

        try? withTempDir { tmp in
            let sample = tmp.appendingPathComponent("note.txt")
            try Data("hi".utf8).write(to: sample)
            let overrideTs: TimeInterval = 1_700_000_000
            let defaultEntry = FileEntry.fromPath(sample.path)
            let activityEntry = FileEntry.fromPath(sample.path, displayTimeOverride: overrideTs)
            expectEqual(activityEntry.mtime, overrideTs, "displayTimeOverride sets history mtime")
            expect(defaultEntry.timeStr != activityEntry.timeStr, "default workspace entry keeps file modification time")
        }

        // HistoryFileCategory classification & filter-before-limit contract
        expect(HistoryFileCategory.documents.matches(path: "/Users/a/report.pdf"), "pdf is document")
        expect(HistoryFileCategory.documents.matches(path: "/Users/a/spec.docx"), "docx is document")
        expect(HistoryFileCategory.documents.matches(path: "/Users/a/book.epub"), "epub is document")
        expect(HistoryFileCategory.documents.matches(path: "/Users/a/notes.md"), "md is document")
        expect(HistoryFileCategory.documents.matches(path: "/Users/a/todo.txt"), "txt is document")
        expect(!HistoryFileCategory.documents.matches(path: "/Users/a/Main.java"), "java excluded from documents")
        expect(!HistoryFileCategory.documents.matches(path: "/Users/a/config.yaml"), "yaml excluded from documents")
        expect(HistoryFileCategory.media.matches(path: "/Users/a/photo.heic"), "heic is media")
        expect(HistoryFileCategory.media.matches(path: "/Users/a/clip.mp4"), "mp4 is media")
        expect(HistoryFileCategory.code.matches(path: "/Users/a/app.yaml"), "yaml is code/config")
        expect(HistoryFileCategory.code.matches(path: "/Users/a/server.log"), "log is code/config")
        expect(HistoryFileCategory.code.matches(path: "/Users/a/Dockerfile"), "Dockerfile is code")
        expect(HistoryFileCategory.all.matches(path: "/Users/a/anything.bin"), "all accepts everything")

        let docFiltered = RecentHistoryService.assembleWithFallback(
            windows: [(30, 14)],
            maxScan: 2,
            category: .documents,
            fetchLines: { _, _ in ["/work/A.java", "/work/cfg.yaml", "/work/a.pdf", "/work/b.docx"] },
            isFile: { _ in true },
            modificationTime: { _ in 10.0 },
            lastUsedTime: { _ in nil }
        )
        expectEqual(docFiltered.map(\.path), ["/work/a.pdf", "/work/b.docx"], "category filters before counting toward maxScan")

        let allBuckets = RecentHistoryService.assembleAllCategories(
            spotlightLines: ["/work/a.java", "/work/b.yaml", "/work/c.pdf", "/work/d.png", "/work/e.docx", "/work/f.mp4"],
            maxScan: 2,
            isFile: { _ in true },
            modificationTime: { path in
                switch path {
                case "/work/a.java": return 60
                case "/work/b.yaml": return 50
                case "/work/c.pdf": return 40
                case "/work/d.png": return 30
                case "/work/e.docx": return 20
                case "/work/f.mp4": return 10
                default: return 0
                }
            },
            lastUsedTime: { _ in nil }
        )
        expectEqual(allBuckets[.documents]?.map(\.path), ["/work/c.pdf", "/work/e.docx"], "documents bucket holds top docs")
        expectEqual(allBuckets[.media]?.map(\.path), ["/work/d.png", "/work/f.mp4"], "media bucket holds top media")
        expectEqual(allBuckets[.code]?.map(\.path), ["/work/a.java", "/work/b.yaml"], "code bucket holds top code/config")
        expectEqual(allBuckets[.all]?.map(\.path), ["/work/a.java", "/work/b.yaml"], "all bucket holds overall top items")

        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["5"]
        let timed = BoundedProcess.run(sleeper, timeout: 0.15)
        expectEqual(timed, .timedOut, "a hung process is timed out")
        expectEqual(sleeper.isRunning, false, "timed out process is no longer running")

        let echo = Process()
        echo.executableURL = URL(fileURLWithPath: "/bin/echo")
        echo.arguments = ["hello-scan"]
        guard case .exited(let status, let output) = BoundedProcess.run(echo, timeout: 2) else {
            expect(false, "echo should exit")
            return
        }
        expectEqual(status, 0, "echo exits successfully")
        expectEqual(String(data: output, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), "hello-scan", "echo output is kept")
        print("  [PASS] history_scan_contracts")

        expectEqual(BatchOpen.confirmation(validCount: 9, skipBatchConfirm: true), .alreadyConfirmed, "an already confirmed restore does not ask again")
        expectEqual(BatchOpen.confirmation(validCount: 9, skipBatchConfirm: false), .needsConfirmation, "more than 8 files need confirmation")
        expectEqual(BatchOpen.confirmation(validCount: 8, skipBatchConfirm: false), .proceed, "8 files do not need the batch confirm")
        expectEqual(BatchOpen.confirmation(validCount: 8, skipBatchConfirm: true), .proceed, "8 files do not record a skipped confirm")
        print("  [PASS] batch_open_confirm")

        // AISessionSearchHelper contracts
        let msg1 = AIMessage(role: .user, content: "如何修复 Fake-IP 环回问题？")
        let msg2 = AIMessage(role: .assistant, content: "请在 dns.fake-ip-filter 中排除机场域名，并检查 fake 参数。")
        let msg3 = AIMessage(role: .user, content: "ISO 8583 报文解析说明")
        let s1 = AIChatSession(title: "Clash 规则排查", isArchived: false, messages: [msg1, msg2])
        let s2 = AIChatSession(title: "Fake-IP 专项", isArchived: true, messages: [msg3])

        let hits = AISessionSearchHelper.searchSessions([s1, s2], query: "fake")
        expectEqual(hits.count, 2, "searchSessions finds both title and content matches")
        expectEqual(hits.first?.session.id, s2.id, "title match ranks ahead of content-only match")
        expectEqual(hits.last?.matchedMessageId, msg2.id, "content match picks newest matching message")
        expectEqual(hits.last?.matchCount, 3, "counts all occurrences in session messages")
        expect(hits.last?.snippet?.contains("fake") == true, "snippet includes matched keyword")

        let msgMatches = AISessionSearchHelper.findMessageMatches(in: [msg1, msg2], query: "fake")
        expectEqual(msgMatches.count, 3, "findMessageMatches returns one entry per occurrence")
        expectEqual(msgMatches[0].messageId, msg1.id, "first match in msg1")
        expectEqual(msgMatches[1].messageId, msg2.id, "second match in msg2")
        expectEqual(msgMatches[2].messageId, msg2.id, "third match in msg2")
        print("  [PASS] ai_session_search")
    }
}
