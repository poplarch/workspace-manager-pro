import Foundation

public enum RecentHistoryService {
    private static let excludeParts = [
        "/Library/", "/.", "/build/", "/dist/", "/.venv/", "/node_modules/", "/__pycache__/", ".iconset/"
    ]

    public static func scanRecentFiles(maxScan: Int = 40) -> [String] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var results: [String] = []
        var seen = Set<String>()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = [
            "-onlyin", home,
            "(kMDItemLastUsedDate >= $time.today(-30) || kMDItemFSContentChangeDate >= $time.today(-14)) && kMDItemContentTypeTree == 'public.content'"
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            if let out = String(data: data, encoding: .utf8) {
                for rawLine in out.components(separatedBy: .newlines) {
                    let p = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                    if p.isEmpty || excludeParts.contains(where: { p.contains($0) }) { continue }
                    let name = (p as NSString).lastPathComponent
                    if name.hasPrefix("~") || name.hasPrefix(".") { continue }
                    var isDir: ObjCBool = false
                    if !seen.contains(p), fm.fileExists(atPath: p, isDirectory: &isDir), !isDir.boolValue {
                        seen.insert(p)
                        results.append(p)
                        if results.count >= maxScan * 2 { break }
                    }
                }
            }
        } catch {
            AppLogger.shared.error("mdfind scan failed: \(error.localizedDescription)")
        }

        if results.count < maxScan {
            for folder in ["Desktop", "Documents", "Downloads"] {
                let dir = (home as NSString).appendingPathComponent(folder)
                guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
                for item in items where !item.hasPrefix(".") && !item.hasPrefix("~") {
                    let full = (dir as NSString).appendingPathComponent(item)
                    var isDir: ObjCBool = false
                    if !seen.contains(full), fm.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue {
                        seen.insert(full)
                        results.append(full)
                    }
                }
            }
        }

        let sorted = results.sorted { a, b in
            let ma = (try? fm.attributesOfItem(atPath: a)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let mb = (try? fm.attributesOfItem(atPath: b)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return ma > mb
        }
        return Array(sorted.prefix(maxScan))
    }
}
