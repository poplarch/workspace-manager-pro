import Foundation

public enum RecentHistoryService {
    private static let excludeParts = [
        "/Library/", "/.", "/build/", "/dist/", "/.venv/", "/node_modules/", "/__pycache__/", ".iconset/"
    ]
    private static let spotlightTimeout: TimeInterval = 8

    /// Spotlight only. Keeps the newest `maxScan` regular files by modification time.
    /// A newer path is kept even when it appears after the first `maxScan` lines.
    public static func assemble(
        spotlightLines: [String],
        maxScan: Int,
        isFile: (String) -> Bool,
        modificationTime: (String) -> TimeInterval
    ) -> [String] {
        var best: [(path: String, time: TimeInterval)] = []
        var seen = Set<String>()
        for rawLine in spotlightLines {
            let path = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard accept(path), seen.insert(path).inserted, isFile(path) else { continue }
            consider(path, time: modificationTime(path), best: &best, limit: maxScan)
        }
        return best.sorted { $0.time > $1.time }.map(\.path)
    }

    public static func scanRecentFiles(maxScan: Int = 40) -> [String] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = [
            "-onlyin", home,
            "(kMDItemLastUsedDate >= $time.today(-30) || kMDItemFSContentChangeDate >= $time.today(-14)) && kMDItemContentTypeTree == 'public.content'"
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
            return []
        }

        var best: [(path: String, time: TimeInterval)] = []
        var seen = Set<String>()
        var remainder = Data()
        let deadline = Date().addingTimeInterval(spotlightTimeout)
        while Date() < deadline {
            let (chunk, ended) = buffer.pull()
            if !chunk.isEmpty {
                remainder.append(chunk)
                consume(&remainder, into: &best, seen: &seen, maxScan: maxScan, fm: fm)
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
            consume(&remainder, into: &best, seen: &seen, maxScan: maxScan, fm: fm)
        }
        return best.sorted { $0.time > $1.time }.map(\.path)
    }

    private static func consume(
        _ buffer: inout Data,
        into best: inout [(path: String, time: TimeInterval)],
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
            guard accept(path), seen.insert(path).inserted else { continue }
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  (attrs[.type] as? FileAttributeType) == .typeRegular,
                  let modified = attrs[.modificationDate] as? Date else { continue }
            consider(path, time: modified.timeIntervalSince1970, best: &best, limit: maxScan)
        }
    }

    private static func accept(_ path: String) -> Bool {
        if path.isEmpty || excludeParts.contains(where: { path.contains($0) }) { return false }
        let name = (path as NSString).lastPathComponent
        return !name.hasPrefix("~") && !name.hasPrefix(".")
    }

    private static func consider(
        _ path: String,
        time: TimeInterval,
        best: inout [(path: String, time: TimeInterval)],
        limit: Int
    ) {
        guard limit > 0 else { return }
        if best.count < limit {
            best.append((path, time))
            return
        }
        guard let oldest = best.enumerated().min(by: { $0.element.time < $1.element.time }),
              time > oldest.element.time else { return }
        best[oldest.offset] = (path, time)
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
