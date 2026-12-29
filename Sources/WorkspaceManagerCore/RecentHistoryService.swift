import CoreServices
import Foundation

public enum HistoryFileCategory: String, CaseIterable, Identifiable {
    case documents
    case media
    case code
    case all

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .documents: return "文档"
        case .media: return "媒体"
        case .code: return "代码"
        case .all: return "全部"
        }
    }

    public var summary: String {
        switch self {
        case .documents: return "Word / Excel / PPT / WPS / PDF / 电子书 / MD / TXT"
        case .media: return "图片 / 设计稿 / 音频 / 视频"
        case .code: return "源码 / 脚本 / 配置 / 日志"
        case .all: return "全部 Spotlight 近期文件"
        }
    }

    private static let documentExtensions: Set<String> = [
        "doc", "docx", "xls", "xlsx", "xlsm", "csv", "tsv", "ppt", "pptx",
        "wps", "et", "dps", "rtf", "odt", "ods", "odp",
        "pages", "numbers", "key",
        "pdf", "epub", "mobi", "azw3",
        "md", "markdown", "txt", "org", "xmind", "mind"
    ]

    private static let mediaExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "bmp", "tiff", "tif", "svg", "ico",
        "psd", "ai", "sketch", "fig",
        "mp4", "mov", "mkv", "avi", "webm", "m4v",
        "mp3", "m4a", "wav", "flac", "aac", "ogg"
    ]

    private static let codeExtensions: Set<String> = [
        "java", "kt", "scala", "go", "py", "js", "jsx", "ts", "tsx", "mjs", "cjs",
        "lua", "swift", "c", "cc", "cpp", "cxx", "h", "hpp", "m", "mm",
        "rs", "rb", "php", "cs", "sql", "sh", "bash", "zsh", "ps1", "bat",
        "html", "htm", "css", "scss", "less", "vue", "svelte",
        "json", "json5", "yaml", "yml", "xml", "toml", "ini", "cfg", "conf",
        "env", "properties", "plist", "log", "diff", "patch", "graphql", "proto", "gradle"
    ]

    private static let codeFileNames: Set<String> = [
        "dockerfile", "makefile", "gemfile", "rakefile", "podfile", "cartfile"
    ]

    public func matches(path: String) -> Bool {
        if self == .all { return true }
        let fileName = (path as NSString).lastPathComponent
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch self {
        case .documents:
            return Self.documentExtensions.contains(ext)
        case .media:
            return Self.mediaExtensions.contains(ext)
        case .code:
            if Self.codeFileNames.contains(fileName.lowercased()) { return true }
            return Self.codeExtensions.contains(ext)
        case .all:
            return true
        }
    }
}

public struct RecentFileItem: Equatable {
    public let path: String
    public let lastUsedAt: TimeInterval?
    public let modifiedAt: TimeInterval
    public let activityAt: TimeInterval

    public init(path: String, lastUsedAt: TimeInterval?, modifiedAt: TimeInterval) {
        self.path = path
        self.lastUsedAt = lastUsedAt
        self.modifiedAt = modifiedAt
        self.activityAt = max(lastUsedAt ?? 0, modifiedAt)
    }
}

public enum RecentHistoryService {
    private static let excludeParts = [
        "/Library/", "/.", "/build/", "/dist/", "/.venv/", "/node_modules/", "/__pycache__/", ".iconset/"
    ]
    private static let spotlightTimeout: TimeInterval = 8
    /// Escalating (lastUsedDays, modifiedDays) windows.
    /// Stops as soon as `maxScan` valid unique files are collected.
    public static let fallbackWindows: [(lastUsedDays: Int, modifiedDays: Int)] = [
        (30, 14),
        (90, 90),
        (180, 180),
        (365, 365)
    ]

    /// Spotlight only. Keeps the newest `maxScan` regular files by modification time.
    /// A newer path is kept even when it appears after the first `maxScan` lines.
    public static func assemble(
        spotlightLines: [String],
        maxScan: Int,
        isFile: (String) -> Bool,
        modificationTime: (String) -> TimeInterval
    ) -> [String] {
        var best: [RecentFileItem] = []
        var seen = Set<String>()
        for rawLine in spotlightLines {
            let path = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard accept(path), seen.insert(path).inserted, isFile(path) else { continue }
            let item = RecentFileItem(path: path, lastUsedAt: nil, modifiedAt: modificationTime(path))
            consider(item, best: &best, limit: maxScan)
        }
        return best.sorted { $0.activityAt > $1.activityAt }.map(\.path)
    }

    /// Walks escalating time windows and stops once `maxScan` valid unique files are collected.
    /// Filters by `category` before counting toward `maxScan`.
    /// Ranks items by `activityAt = max(lastUsedAt ?? 0, modifiedAt)`.
    public static func assembleWithFallback(
        windows: [(lastUsedDays: Int, modifiedDays: Int)] = fallbackWindows,
        maxScan: Int,
        category: HistoryFileCategory = .all,
        fetchLines: (_ lastUsedDays: Int, _ modifiedDays: Int) -> [String],
        isFile: (String) -> Bool,
        modificationTime: (String) -> TimeInterval,
        lastUsedTime: (String) -> TimeInterval?
    ) -> [RecentFileItem] {
        guard maxScan > 0 else { return [] }
        var best: [RecentFileItem] = []
        var seen = Set<String>()
        for window in windows {
            let lines = fetchLines(window.lastUsedDays, window.modifiedDays)
            for rawLine in lines {
                let path = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard accept(path, category: category), seen.insert(path).inserted, isFile(path) else { continue }
                let item = RecentFileItem(
                    path: path,
                    lastUsedAt: lastUsedTime(path),
                    modifiedAt: modificationTime(path)
                )
                consider(item, best: &best, limit: maxScan)
            }
            if best.count >= maxScan {
                break
            }
        }
        return best.sorted { $0.activityAt > $1.activityAt }
    }

    public static func scanRecentFiles(maxScan: Int = 40, category: HistoryFileCategory = .documents) -> [String] {
        scanRecentItems(maxScan: maxScan, category: category).map(\.path)
    }

    public static func scanRecentItems(maxScan: Int = 40, category: HistoryFileCategory = .documents) -> [RecentFileItem] {
        guard maxScan > 0 else { return [] }
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var best: [RecentFileItem] = []
        var seen = Set<String>()

        for window in fallbackWindows {
            scanWindow(
                home: home,
                lastUsedDays: window.lastUsedDays,
                modifiedDays: window.modifiedDays,
                category: category,
                into: &best,
                seen: &seen,
                maxScan: maxScan,
                fm: fm
            )
            if best.count >= maxScan {
                break
            }
        }
        return best.sorted { $0.activityAt > $1.activityAt }
    }

    /// Scans the full 365-day window once and buckets the top `maxScan` items for every category in parallel,
    /// avoiding repeated overlapping `mdfind` launches when switching category pills.
    public static func scanAllCategories(maxScan: Int = 40) -> [HistoryFileCategory: [RecentFileItem]] {
        guard maxScan > 0 else {
            return Dictionary(uniqueKeysWithValues: HistoryFileCategory.allCases.map { ($0, []) })
        }
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var buckets: [HistoryFileCategory: [RecentFileItem]] = Dictionary(
            uniqueKeysWithValues: HistoryFileCategory.allCases.map { ($0, []) }
        )
        var seen = Set<String>()
        let maxWindow = fallbackWindows.last ?? (365, 365)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = [
            "-onlyin", home,
            "(kMDItemLastUsedDate >= $time.today(-\(maxWindow.lastUsedDays)) || kMDItemFSContentChangeDate >= $time.today(-\(maxWindow.modifiedDays))) && kMDItemContentTypeTree == 'public.content'"
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let handle = pipe.fileHandleForReading
        let buffer = SpotlightBuffer()
        handle.readabilityHandler = { source in
            let data = source.availableData
            if data.isEmpty {
                buffer.markEnded()
                source.readabilityHandler = nil
            } else {
                buffer.append(data)
            }
        }
        do {
            try process.run()
        } catch {
            handle.readabilityHandler = nil
            return buckets
        }

        var remainder = Data()
        let deadline = Date().addingTimeInterval(spotlightTimeout)
        while Date() < deadline {
            let (chunk, ended) = buffer.pull()
            if !chunk.isEmpty {
                remainder.append(chunk)
                consumeAllCategories(&remainder, into: &buckets, seen: &seen, maxScan: maxScan, fm: fm)
            }
            if ended { break }
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
        }
        handle.readabilityHandler = nil
        let (tail, _) = buffer.pull()
        if !tail.isEmpty {
            remainder.append(tail)
        }
        if !remainder.isEmpty {
            remainder.append(0x0A)
            consumeAllCategories(&remainder, into: &buckets, seen: &seen, maxScan: maxScan, fm: fm)
        }
        for category in HistoryFileCategory.allCases {
            buckets[category]?.sort { $0.activityAt > $1.activityAt }
        }
        return buckets
    }

    public static func assembleAllCategories(
        spotlightLines: [String],
        maxScan: Int,
        isFile: (String) -> Bool,
        modificationTime: (String) -> TimeInterval,
        lastUsedTime: (String) -> TimeInterval?
    ) -> [HistoryFileCategory: [RecentFileItem]] {
        var buckets: [HistoryFileCategory: [RecentFileItem]] = Dictionary(
            uniqueKeysWithValues: HistoryFileCategory.allCases.map { ($0, []) }
        )
        guard maxScan > 0 else { return buckets }
        var seen = Set<String>()
        for rawLine in spotlightLines {
            let path = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard accept(path, category: .all), seen.insert(path).inserted, isFile(path) else { continue }
            let item = RecentFileItem(
                path: path,
                lastUsedAt: lastUsedTime(path),
                modifiedAt: modificationTime(path)
            )
            addToBuckets(item, buckets: &buckets, limit: maxScan)
        }
        for category in HistoryFileCategory.allCases {
            buckets[category]?.sort { $0.activityAt > $1.activityAt }
        }
        return buckets
    }

    private static func consumeAllCategories(
        _ buffer: inout Data,
        into buckets: inout [HistoryFileCategory: [RecentFileItem]],
        seen: inout Set<String>,
        maxScan: Int,
        fm: FileManager
    ) {
        let newline: UInt8 = 0x0A
        while let split = buffer.firstIndex(of: newline) {
            let lineData = buffer[..<split]
            buffer.removeSubrange(...split)
            guard let line = String(data: lineData, encoding: .utf8) else { continue }
            let path = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard accept(path, category: .all), seen.insert(path).inserted else { continue }
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  (attrs[.type] as? FileAttributeType) == .typeRegular,
                  let modified = attrs[.modificationDate] as? Date else { continue }
            let lastUsed = spotlightLastUsedDate(atPath: path)
            let item = RecentFileItem(
                path: path,
                lastUsedAt: lastUsed,
                modifiedAt: modified.timeIntervalSince1970
            )
            addToBuckets(item, buckets: &buckets, limit: maxScan)
        }
    }

    private static func addToBuckets(
        _ item: RecentFileItem,
        buckets: inout [HistoryFileCategory: [RecentFileItem]],
        limit: Int
    ) {
        for category in HistoryFileCategory.allCases where category.matches(path: item.path) {
            var list = buckets[category] ?? []
            consider(item, best: &list, limit: limit)
            buckets[category] = list
        }
    }

    private static func scanWindow(
        home: String,
        lastUsedDays: Int,
        modifiedDays: Int,
        category: HistoryFileCategory,
        into best: inout [RecentFileItem],
        seen: inout Set<String>,
        maxScan: Int,
        fm: FileManager
    ) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = [
            "-onlyin", home,
            "(kMDItemLastUsedDate >= $time.today(-\(lastUsedDays)) || kMDItemFSContentChangeDate >= $time.today(-\(modifiedDays))) && kMDItemContentTypeTree == 'public.content'"
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let handle = pipe.fileHandleForReading
        let buffer = SpotlightBuffer()
        handle.readabilityHandler = { source in
            let data = source.availableData
            if data.isEmpty {
                buffer.markEnded()
                source.readabilityHandler = nil
            } else {
                buffer.append(data)
            }
        }
        do {
            try process.run()
        } catch {
            handle.readabilityHandler = nil
            return
        }

        var remainder = Data()
        let deadline = Date().addingTimeInterval(spotlightTimeout)
        while Date() < deadline {
            let (chunk, ended) = buffer.pull()
            if !chunk.isEmpty {
                remainder.append(chunk)
                consume(&remainder, into: &best, seen: &seen, maxScan: maxScan, category: category, fm: fm)
            }
            if ended { break }
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
        }
        handle.readabilityHandler = nil
        let (tail, _) = buffer.pull()
        if !tail.isEmpty {
            remainder.append(tail)
        }
        if !remainder.isEmpty {
            remainder.append(0x0A)
            consume(&remainder, into: &best, seen: &seen, maxScan: maxScan, category: category, fm: fm)
        }
    }

    private static func consume(
        _ buffer: inout Data,
        into best: inout [RecentFileItem],
        seen: inout Set<String>,
        maxScan: Int,
        category: HistoryFileCategory,
        fm: FileManager
    ) {
        let newline: UInt8 = 0x0A
        while let split = buffer.firstIndex(of: newline) {
            let lineData = buffer[..<split]
            buffer.removeSubrange(...split)
            guard let line = String(data: lineData, encoding: .utf8) else { continue }
            let path = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard accept(path, category: category), seen.insert(path).inserted else { continue }
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  (attrs[.type] as? FileAttributeType) == .typeRegular,
                  let modified = attrs[.modificationDate] as? Date else { continue }
            let lastUsed = spotlightLastUsedDate(atPath: path)
            let item = RecentFileItem(
                path: path,
                lastUsedAt: lastUsed,
                modifiedAt: modified.timeIntervalSince1970
            )
            consider(item, best: &best, limit: maxScan)
        }
    }

    private static func spotlightLastUsedDate(atPath path: String) -> TimeInterval? {
        guard let item = MDItemCreate(kCFAllocatorDefault, path as CFString),
              let date = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date else {
            return nil
        }
        return date.timeIntervalSince1970
    }

    private static func accept(_ path: String, category: HistoryFileCategory = .all) -> Bool {
        if path.isEmpty || excludeParts.contains(where: { path.contains($0) }) { return false }
        let name = (path as NSString).lastPathComponent
        guard !name.hasPrefix("~") && !name.hasPrefix(".") else { return false }
        return category.matches(path: path)
    }

    private static func consider(
        _ item: RecentFileItem,
        best: inout [RecentFileItem],
        limit: Int
    ) {
        guard limit > 0 else { return }
        if best.count < limit {
            best.append(item)
            return
        }
        guard let oldest = best.enumerated().min(by: { $0.element.activityAt < $1.element.activityAt }),
              item.activityAt > oldest.element.activityAt else { return }
        best[oldest.offset] = item
    }
}

private final class SpotlightBuffer {
    private let lock = NSLock()
    private var pending = Data()
    private var ended = false

    func append(_ data: Data) {
        lock.lock()
        pending.append(data)
        lock.unlock()
    }

    func markEnded() {
        lock.lock()
        ended = true
        lock.unlock()
    }

    func pull() -> (Data, Bool) {
        lock.lock()
        let chunk = pending
        let isEnded = ended
        pending.removeAll(keepingCapacity: true)
        lock.unlock()
        return (chunk, isEnded)
    }
}
