import Foundation

/// Search blobs and scoring moved out of file metadata loading.
/// The scores are the compatibility contract: callers must not change them.
enum FileSearch {
    static func nameBlob(name: String) -> String {
        let (namePy, nameInit) = PinyinHelper.tokens(for: name)
        return "\(name.lowercased()) \(namePy) \(nameInit)"
    }

    static func pathBlob(path: String) -> String {
        let (pathPy, pathInit) = PinyinHelper.tokens(for: path)
        return "\(path.lowercased().replacingOccurrences(of: "\\", with: "/")) \(pathPy) \(pathInit)"
    }

    static func noteBlob(_ raw: String) -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "" }
        let (notePy, noteInit) = PinyinHelper.tokens(for: clean)
        return "\(clean.lowercased()) \(notePy) \(noteInit)"
    }

    static func matchScore(
        query: String,
        name: String,
        isDirectory: Bool,
        sizeStr: String,
        nameBlob: String,
        pathBlob: String,
        noteBlob: String
    ) -> Int {
        let kw = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return 1 }
        var total = 0
        for tokenSub in kw.split(whereSeparator: { $0.isWhitespace }) {
            let token = String(tokenSub)
            if token.hasPrefix("!"), token.count > 1 {
                if scoreTerm(String(token.dropFirst()), name: name, isDirectory: isDirectory, sizeStr: sizeStr, nameBlob: nameBlob, pathBlob: pathBlob, noteBlob: noteBlob) > 0 {
                    return 0
                }
                total += 1
            } else if token.contains("|") {
                let alts = token.split(separator: "|").map(String.init).filter { !$0.isEmpty }
                guard !alts.isEmpty else { continue }
                let best = alts.map {
                    scoreTerm($0, name: name, isDirectory: isDirectory, sizeStr: sizeStr, nameBlob: nameBlob, pathBlob: pathBlob, noteBlob: noteBlob)
                }.max() ?? 0
                if best == 0 { return 0 }
                total += best
            } else {
                let sc = scoreTerm(token, name: name, isDirectory: isDirectory, sizeStr: sizeStr, nameBlob: nameBlob, pathBlob: pathBlob, noteBlob: noteBlob)
                if sc == 0 { return 0 }
                total += sc
            }
        }
        return total > 0 ? total : 1
    }

    private static func scoreTerm(
        _ term: String,
        name: String,
        isDirectory: Bool,
        sizeStr: String,
        nameBlob: String,
        pathBlob: String,
        noteBlob: String
    ) -> Int {
        guard !term.isEmpty else { return 1 }
        if term.hasPrefix("ext:") {
            let raw = String(term.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty else { return 1 }
            if isDirectory || sizeStr == "<文件夹>" { return 0 }
            let fileExt = (name as NSString).pathExtension.lowercased()
            guard !fileExt.isEmpty else { return 0 }
            let targets = Set(raw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: ".")) }.filter { !$0.isEmpty })
            return targets.contains(fileExt) ? 90 : 0
        }
        if term.hasPrefix("path:") {
            let sub = String(term.dropFirst(5)).replacingOccurrences(of: "\\", with: "/")
            guard !sub.isEmpty else { return 1 }
            return pathBlob.contains(sub) ? 40 : 0
        }
        if term.contains("/") || term.contains("\\") {
            let sub = term.replacingOccurrences(of: "\\", with: "/")
            return pathBlob.contains(sub) ? 40 : 0
        }

        let nameLow = name.lowercased()
        if nameLow.hasPrefix(term) { return 100 }
        if nameLow.contains(term) { return 80 }
        if nameBlob.contains(term) { return 50 }
        if !noteBlob.isEmpty && noteBlob.contains(term) { return 45 }
        return 0
    }
}
