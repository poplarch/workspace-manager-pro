import Foundation

public final class AppLogger {
    public static let shared = AppLogger()
    private let lock = NSLock()
    private var level: LogLevel = .silent
    private var logFileURL: URL?

    private static let formatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return df
    }()

    public func configure(dataDir: URL, levelName: String) {
        lock.lock()
        defer { lock.unlock() }
        let norm = LogLevel(rawValue: levelName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? .silent
        self.level = norm
        if norm == .silent {
            self.logFileURL = nil
            return
        }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        self.logFileURL = dataDir.appendingPathComponent("workspace_manager.log")
    }

    public func log(_ msgLevel: LogLevel, _ message: String) {
        lock.lock()
        defer { lock.unlock() }
        guard level != .silent, let url = logFileURL else { return }
        let rank: (LogLevel) -> Int = { l in
            switch l {
            case .silent: return 99
            case .error: return 3
            case .info: return 2
            case .debug: return 1
            }
        }
        guard rank(msgLevel) >= rank(level) else { return }
        let line = "\(Self.formatter.string(from: Date())) [\(msgLevel.rawValue.uppercased())] \(message)\n"
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: url.path) {
                if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                   let sz = attrs[.size] as? NSNumber,
                   sz.int64Value > 1024 * 1024 {
                    let backup = url.deletingLastPathComponent().appendingPathComponent("workspace_manager.log.1")
                    try? FileManager.default.removeItem(at: backup)
                    try? FileManager.default.moveItem(at: url, to: backup)
                }
                if let handle = try? FileHandle(forWritingTo: url) {
                    defer { try? handle.close() }
                    _ = try? handle.seekToEnd()
                    try? handle.write(contentsOf: data)
                    return
                }
            }
            try? data.write(to: url)
        }
    }

    public func error(_ m: String) { log(.error, m) }
    public func info(_ m: String) { log(.info, m) }
    public func debug(_ m: String) { log(.debug, m) }
}

public func resolveDataDir(appDir: URL? = nil) -> URL {
    let fm = FileManager.default
    if let appDir = appDir {
        let portableFlag = appDir.appendingPathComponent("portable.flag")
        let localSessions = appDir.appendingPathComponent("Sessions")
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: portableFlag.path)
            || (fm.fileExists(atPath: localSessions.path, isDirectory: &isDir) && isDir.boolValue && fm.isWritableFile(atPath: appDir.path)) {
            return appDir
        }
    }
    let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
    return appSupport.appendingPathComponent("WorkspaceManagerPro", isDirectory: true)
}

public func resolveEffectiveTheme(
    mode: String,
    darkStart: Int = 19,
    darkEnd: Int = 7,
    systemIsDark: () -> Bool = { false },
    nowHour: Int? = nil
) -> String {
    let m = mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if m == "dark" { return "dark" }
    if m == "light" { return "light" }
    if m == "schedule" {
        let rawHr = nowHour ?? Calendar.current.component(.hour, from: Date())
        let hr = ((rawHr % 24) + 24) % 24
        let s = ((darkStart % 24) + 24) % 24
        let e = ((darkEnd % 24) + 24) % 24
        if s > e {
            return (hr >= s || hr < e) ? "dark" : "light"
        }
        if s < e {
            return (hr >= s && hr < e) ? "dark" : "light"
        }
        return "light"
    }
    return systemIsDark() ? "dark" : "light"
}

public struct WorkspaceDataManifest: Codable, Equatable {
    public var schemaVersion: Int
    public var appVersion: String

    public init(schemaVersion: Int, appVersion: String) {
        self.schemaVersion = schemaVersion
        self.appVersion = appVersion
    }
}

public final class WorkspaceRepository {
    public let baseDir: URL
    public let sessionDir: URL
    public let autosaveFile: URL
    public let iniFile: URL
    public let notesFile: URL

    public var config = AppConfig()
    public var fileNotes: [String: String] = [:]

    public init(appDir: URL? = nil, customBaseDir: URL? = nil) {
        let fm = FileManager.default
        self.baseDir = customBaseDir ?? resolveDataDir(appDir: appDir)
        try? fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        self.sessionDir = baseDir.appendingPathComponent("Sessions", isDirectory: true)
        try? fm.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        self.autosaveFile = sessionDir.appendingPathComponent("AutoSave.txt")
        self.iniFile = baseDir.appendingPathComponent("workspace_manager_config.ini")
        self.notesFile = baseDir.appendingPathComponent("file_notes.json")
        ensureDataManifest()

        loadConfig()
        loadFileNotes()
        AppLogger.shared.configure(dataDir: baseDir, levelName: config.logLevel)
    }

    /// Adds `manifest.json` beside Sessions. Never rewrites an existing manifest or any workspace file.
    private func ensureDataManifest() {
        let url = baseDir.appendingPathComponent("manifest.json")
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        let manifest = WorkspaceDataManifest(schemaVersion: 1, appVersion: APP_VERSION)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(manifest) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: - File Notes

    public static func noteKey(_ path: String) -> String {
        let clean = cleanImportedPath(path)
        guard !clean.isEmpty else { return "" }
        return (clean as NSString).standardizingPath
    }

    public func loadFileNotes() {
        guard let data = try? Data(contentsOf: notesFile),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            fileNotes = [:]
            return
        }
        var out: [String: String] = [:]
        for (k, v) in obj {
            let val = String(describing: v).trimmingCharacters(in: .whitespacesAndNewlines)
            if !k.isEmpty && !val.isEmpty {
                out[k] = val
            }
        }
        fileNotes = out
    }

    public func saveFileNotes() -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: fileNotes, options: [.prettyPrinted, .sortedKeys]) else {
            return false
        }
        do {
            try data.write(to: notesFile)
            return true
        } catch {
            return false
        }
    }

    public func getNote(for path: String) -> String {
        let k = Self.noteKey(path)
        return k.isEmpty ? "" : (fileNotes[k] ?? "")
    }

    public func setNotes(paths: [String], note: String) {
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = false
        for p in paths {
            let k = Self.noteKey(p)
            guard !k.isEmpty else { continue }
            if clean.isEmpty {
                if fileNotes.removeValue(forKey: k) != nil {
                    changed = true
                }
            } else if fileNotes[k] != clean {
                fileNotes[k] = clean
                changed = true
            }
        }
        if changed {
            _ = saveFileNotes()
        }
    }

    public func renameNote(oldPath: String, newPath: String) {
        let oldKey = Self.noteKey(oldPath)
        let newKey = Self.noteKey(newPath)
        if !oldKey.isEmpty, !newKey.isEmpty, let val = fileNotes.removeValue(forKey: oldKey) {
            fileNotes[newKey] = val
            _ = saveFileNotes()
        }
    }

    // MARK: - Config INI (100% compatible with Python configparser)

    public func loadConfig() {
        guard let text = try? String(contentsOf: iniFile, encoding: .utf8) else { return }
        var section = ""
        var sections: [String: [String: String]] = [:]
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                section = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                if sections[section] == nil { sections[section] = [:] }
                continue
            }
            if let eqIdx = line.firstIndex(of: "=") {
                let k = line[..<eqIdx].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)
                sections[section, default: [:]][k] = v
            }
        }

        if let s = sections["Settings"] {
            if let v = s["autosaveinterval"].flatMap(Int.init) { config.autoSaveInterval = v }
            if let v = s["restorewpscount"].flatMap(Int.init) { config.restoreWpsCount = v }
            if let v = s["restoreetcount"].flatMap(Int.init) { config.restoreEtCount = v }
            if let v = s["restorewppcount"].flatMap(Int.init) { config.restoreWppCount = v }
            if let v = s["restorepdfcount"].flatMap(Int.init) { config.restorePdfCount = v }
            if let v = s["maxscanfiles"].flatMap(Int.init) { config.maxScanFiles = v }
            if let v = s["fontsize"].flatMap(Int.init) { config.fontSize = v }
            if let v = s["globalhotkey"], !v.isEmpty { config.globalHotkey = v }
            if let v = s["hideafterlaunch"] { config.hideAfterLaunch = parseBool(v, default: false) }
            if let v = s["minimizeonclose"] { config.minimizeOnClose = parseBool(v, default: true) }
            if let v = s["thememode"], !v.isEmpty { config.themeMode = v }
            if let v = s["darkstarthour"].flatMap(Int.init) { config.darkStartHour = v }
            if let v = s["darkendhour"].flatMap(Int.init) { config.darkEndHour = v }
            if let v = s["loglevel"], !v.isEmpty { config.logLevel = v.lowercased() }
        }
        if let st = sections["State"] {
            if let v = st["lastworkspace"] { config.lastWorkspace = v }
            if let v = st["pinnedworkspaces"] {
                config.pinnedWorkspaces = v.split(separator: "|").map(String.init).filter { !$0.isEmpty }
            }
            if let v = st["workspaceorder"] {
                config.workspaceOrder = v.split(separator: "|").map(String.init).filter { !$0.isEmpty }
            }
        }
        if let ui = sections["UI"] {
            if let v = ui["w"].flatMap(Int.init) { config.winW = v }
            if let v = ui["h"].flatMap(Int.init) { config.winH = v }
            if let v = ui["x"].flatMap(Int.init) { config.winX = v }
            if let v = ui["y"].flatMap(Int.init) { config.winY = v }
            if let v = ui["sidebarwidth"].flatMap(Int.init) { config.sidebarWidth = v }
        }
    }

    private func parseBool(_ s: String, default def: Bool) -> Bool {
        switch s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "yes", "true", "on": return true
        case "0", "no", "false", "off": return false
        default: return def
        }
    }

    public func saveConfig() {
        let lines = [
            "[Settings]",
            "autosaveinterval = \(config.autoSaveInterval)",
            "restorewpscount = \(config.restoreWpsCount)",
            "restoreetcount = \(config.restoreEtCount)",
            "restorewppcount = \(config.restoreWppCount)",
            "restorepdfcount = \(config.restorePdfCount)",
            "maxscanfiles = \(config.maxScanFiles)",
            "fontsize = \(config.fontSize)",
            "globalhotkey = \(config.globalHotkey)",
            "hideafterlaunch = \(config.hideAfterLaunch ? "True" : "False")",
            "minimizeonclose = \(config.minimizeOnClose ? "True" : "False")",
            "thememode = \(config.themeMode)",
            "darkstarthour = \(config.darkStartHour)",
            "darkendhour = \(config.darkEndHour)",
            "loglevel = \(config.logLevel)",
            "",
            "[State]",
            "lastworkspace = \(config.lastWorkspace)",
            "pinnedworkspaces = \(config.pinnedWorkspaces.joined(separator: "|"))",
            "workspaceorder = \(config.workspaceOrder.joined(separator: "|"))",
            "",
            "[UI]",
            "w = \(config.winW)",
            "h = \(config.winH)",
            "x = \(config.winX.map(String.init) ?? "")",
            "y = \(config.winY.map(String.init) ?? "")",
            "sidebarwidth = \(config.sidebarWidth)",
            ""
        ]
        try? lines.joined(separator: "\n").write(to: iniFile, atomically: true, encoding: .utf8)
    }

    // MARK: - Workspace Pin & Order

    public func isPinned(_ name: String) -> Bool {
        config.pinnedWorkspaces.contains(name)
    }

    @discardableResult
    public func togglePin(_ name: String) -> Bool {
        if let idx = config.pinnedWorkspaces.firstIndex(of: name) {
            config.pinnedWorkspaces.remove(at: idx)
            saveConfig()
            return false
        } else {
            config.pinnedWorkspaces.append(name)
            saveConfig()
            return true
        }
    }

    public func renamePinned(oldName: String, newName: String) {
        if config.pinnedWorkspaces.contains(oldName) {
            config.pinnedWorkspaces = config.pinnedWorkspaces.map { $0 == oldName ? newName : $0 }
            saveConfig()
        }
    }

    public func removePinned(_ name: String) {
        if config.pinnedWorkspaces.contains(name) {
            config.pinnedWorkspaces.removeAll { $0 == name }
            saveConfig()
        }
    }

    public func setWorkspaceOrder(_ names: [String]) {
        var seen = Set<String>()
        var cleaned: [String] = []
        for n in names where !n.isEmpty && !seen.contains(n) {
            seen.insert(n)
            cleaned.append(n)
        }
        config.workspaceOrder = cleaned
        saveConfig()
    }

    public func prependWorkspaceOrder(_ name: String) {
        guard !name.isEmpty else { return }
        var order = config.workspaceOrder.filter { $0 != name }
        order.insert(name, at: 0)
        config.workspaceOrder = order
        saveConfig()
    }

    public func renameWorkspaceOrder(oldName: String, newName: String) {
        if config.workspaceOrder.contains(oldName) {
            config.workspaceOrder = config.workspaceOrder.map { $0 == oldName ? newName : $0 }
            saveConfig()
        }
    }

    public func removeWorkspaceOrder(_ name: String) {
        if config.workspaceOrder.contains(name) {
            config.workspaceOrder.removeAll { $0 == name }
            saveConfig()
        }
    }

    public func wsURL(_ name: String) -> URL {
        sessionDir.appendingPathComponent("\(name).txt")
    }

    /// Accepts a workspace display name that cannot escape `sessionDir`.
    public static func acceptedWorkspaceName(_ raw: String) -> String? {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != ".", clean != ".." else { return nil }
        if clean.contains("/") || clean.contains("\\") || clean.contains("\0") { return nil }
        return clean
    }

    /// File URL for a new or renamed workspace list, or nil when the name is unsafe.
    public func workspaceFileURL(named raw: String) -> URL? {
        guard let name = Self.acceptedWorkspaceName(raw) else { return nil }
        let url = sessionDir.appendingPathComponent("\(name).txt", isDirectory: false)
        let root = sessionDir.standardizedFileURL.resolvingSymlinksInPath().path
        let dest = url.standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = root.hasSuffix("/") ? root : root + "/"
        guard dest.hasPrefix(prefix), (dest as NSString).lastPathComponent == "\(name).txt" else { return nil }
        return url
    }

    /// Creates an empty workspace list. An existing valid name is left untouched and still returns true.
    @discardableResult
    public func createWorkspaceList(named raw: String) -> Bool {
        guard let name = Self.acceptedWorkspaceName(raw), let url = workspaceFileURL(named: name) else {
            return false
        }
        if !FileManager.default.fileExists(atPath: url.path) {
            saveFileList(url: url, paths: [])
            prependWorkspaceOrder(name)
        }
        return true
    }

    /// Renames the workspace list file. Pin and order change only after the move succeeds.
    public func renameWorkspaceList(from oldRaw: String, to newRaw: String) -> WorkspaceListRename {
        guard let oldName = Self.acceptedWorkspaceName(oldRaw),
              let newName = Self.acceptedWorkspaceName(newRaw),
              oldName != newName,
              let oldURL = workspaceFileURL(named: oldName),
              let newURL = workspaceFileURL(named: newName) else {
            return .invalidName
        }
        if FileManager.default.fileExists(atPath: newURL.path) {
            return .alreadyExists
        }
        do {
            try FileManager.default.moveItem(at: oldURL, to: newURL)
        } catch {
            return .failed
        }
        renamePinned(oldName: oldName, newName: newName)
        renameWorkspaceOrder(oldName: oldName, newName: newName)
        return .renamed
    }

    public func listWorkspaces() -> [WorkspaceSummary] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: sessionDir.path) else { return [] }
        let pinnedSet = Set(config.pinnedWorkspaces)
        var orderIdx: [String: Int] = [:]
        for (i, n) in config.workspaceOrder.enumerated() {
            orderIdx[n] = i
        }

        var pinned: [WorkspaceSummary] = []
        var normal: [WorkspaceSummary] = []

        for fn in files where fn.hasSuffix(".txt") && fn != "AutoSave.txt" {
            let name = String(fn.dropLast(4))
            let full = sessionDir.appendingPathComponent(fn)
            let mtime = (try? fm.attributesOfItem(atPath: full.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let count = loadFileList(url: full).count
            let item = WorkspaceSummary(name: name, mtime: mtime, isPinned: pinnedSet.contains(name), fileCount: count)
            if item.isPinned {
                pinned.append(item)
            } else {
                normal.append(item)
            }
        }

        let comparator: (WorkspaceSummary, WorkspaceSummary) -> Bool = { a, b in
            let ia = orderIdx[a.name]
            let ib = orderIdx[b.name]
            switch (ia, ib) {
            case let (x?, y?): return x < y
            case (nil, _?): return true
            case (_?, nil): return false
            case (nil, nil): return a.mtime > b.mtime
            }
        }

        pinned.sort(by: comparator)
        normal.sort(by: comparator)
        return pinned + normal
    }

    // MARK: - Sessions/*.txt Load & Save

    public func loadFileList(url: URL) -> [String] {
        switch inspectFileList(url: url) {
        case .paths(let paths):
            return paths
        case .missing, .unreadable:
            return []
        }
    }

    /// Distinguishes a session list that is not on disk from one that cannot be read.
    /// Callers of `loadFileList` still treat both as an empty list until they opt in.
    public func inspectFileList(url: URL) -> SessionFileLoad {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return .missing
        }
        if isDir.boolValue {
            return .unreadable
        }
        guard let raw = try? Data(contentsOf: url) else {
            return .unreadable
        }
        return .paths(Self.decodePathList(raw))
    }

    static func decodePathList(_ raw: Data) -> [String] {
        let text: String
        if raw.starts(with: [0xFF, 0xFE]) || raw.starts(with: [0xFE, 0xFF]) {
            text = String(data: raw, encoding: .utf16) ?? String(decoding: raw, as: UTF8.self)
        } else if let utf8 = String(data: raw, encoding: .utf8) {
            text = utf8
        } else {
            let gbEnc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
            text = String(data: raw, encoding: String.Encoding(rawValue: gbEnc)) ?? String(decoding: raw, as: UTF8.self)
        }

        var result: [String] = []
        for line in text.components(separatedBy: .newlines) {
            let clean = cleanImportedPath(line)
            if !clean.isEmpty {
                result.append(clean)
            }
        }
        return result
    }

    @discardableResult
    public func saveFileList(url: URL, paths: [String]) -> Bool {
        let content = paths.isEmpty ? "" : (paths.joined(separator: "\n") + "\n")
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    public func buildOrderedRestoreList(paths: [String]) -> (ordered: [String], counts: [String: Int]) {
        let limits: [String: Int] = [
            "DOC": config.restoreWpsCount,
            "XLS": config.restoreEtCount,
            "PPT": config.restoreWppCount,
            "PDF": config.restorePdfCount,
            "OTHER": 5
        ]
        var buckets: [String: [String]] = ["DOC": [], "XLS": [], "PPT": [], "PDF": [], "OTHER": []]
        let fm = FileManager.default
        for p in paths where fm.fileExists(atPath: p) {
            let ext = (p as NSString).pathExtension
            let grp = FileTypeGroup.from(extension: ext).rawValue
            let key = ["DOC", "XLS", "PPT", "PDF"].contains(grp) ? grp : "OTHER"
            if buckets[key, default: []].count < limits[key, default: 5] {
                buckets[key, default: []].append(p)
            }
        }
        let ordered = buckets["DOC"]! + buckets["XLS"]! + buckets["PPT"]! + buckets["PDF"]! + buckets["OTHER"]!
        let counts = buckets.mapValues { $0.count }
        return (ordered, counts)
    }
}
