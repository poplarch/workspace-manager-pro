import SwiftUI

enum CodeSyntaxHighlighter {
    private struct GitHubPalette {
        let base: Color
        let keyword: Color
        let string: Color
        let comment: Color
        let number: Color
        let function: Color
        let type: Color
        let property: Color

        init(isDark: Bool) {
            if isDark {
                base = Color(hex: "#E6EDF3")
                keyword = Color(hex: "#FF7B72")
                string = Color(hex: "#A5D6FF")
                comment = Color(hex: "#8B949E")
                number = Color(hex: "#79C0FF")
                function = Color(hex: "#D2A8FF")
                type = Color(hex: "#FFA657")
                property = Color(hex: "#79C0FF")
            } else {
                base = Color(hex: "#24292F")
                keyword = Color(hex: "#CF222E")
                string = Color(hex: "#0A3069")
                comment = Color(hex: "#6E7781")
                number = Color(hex: "#0550AE")
                function = Color(hex: "#8250DF")
                type = Color(hex: "#953800")
                property = Color(hex: "#0550AE")
            }
        }
    }

    private enum LangFamily {
        case sql, shell, python, json, yaml, cLike, generic
    }

    private final class CachedHighlight: NSObject {
        let code: String
        let attributed: AttributedString
        init(code: String, attributed: AttributedString) {
            self.code = code
            self.attributed = attributed
        }
    }

    private static let highlightCache: NSCache<NSString, CachedHighlight> = {
        let cache = NSCache<NSString, CachedHighlight>()
        cache.countLimit = 128
        return cache
    }()

    static func highlight(_ code: String, language: String, fontSize: CGFloat, isDark: Bool) -> AttributedString {
        let norm = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cacheKey = "\(norm)|\(Int((fontSize * 10).rounded()))|\(isDark ? 1 : 0)|\(code.count)|\(code.hashValue)" as NSString
        if let cached = highlightCache.object(forKey: cacheKey), cached.code == code {
            return cached.attributed
        }
        let result = highlightUncached(code, normLanguage: norm, fontSize: fontSize, isDark: isDark)
        highlightCache.setObject(CachedHighlight(code: code, attributed: result), forKey: cacheKey)
        return result
    }

    private static func highlightUncached(_ code: String, normLanguage norm: String, fontSize: CGFloat, isDark: Bool) -> AttributedString {
        let pal = GitHubPalette(isDark: isDark)
        let family = langFamily(for: norm)
        let keywords = keywordSet(for: norm, family: family)
        let caseInsensitive = (family == .sql)
        let font = Font.system(size: fontSize, design: .monospaced)
        let boldFont = Font.system(size: fontSize, weight: .semibold, design: .monospaced)

        var result = AttributedString()
        var idx = code.startIndex
        var plainBuf = ""

        func appendColored(_ text: String, color: Color, bold: Bool = false) {
            guard !text.isEmpty else { return }
            var seg = AttributedString(text)
            seg.font = bold ? boldFont : font
            seg.foregroundColor = color
            result.append(seg)
        }

        func flushPlain() {
            guard !plainBuf.isEmpty else { return }
            appendColored(plainBuf, color: pal.base)
            plainBuf.removeAll(keepingCapacity: true)
        }

        while idx < code.endIndex {
            let ch = code[idx]
            let nextIdx = code.index(after: idx)

            // Line comments: // ...
            if ch == "/", nextIdx < code.endIndex, code[nextIdx] == "/" {
                flushPlain()
                let end = code[idx...].firstIndex(of: "\n") ?? code.endIndex
                appendColored(String(code[idx..<end]), color: pal.comment)
                idx = end
                continue
            }

            // Block comments: /* ... */
            if ch == "/", nextIdx < code.endIndex, code[nextIdx] == "*" {
                flushPlain()
                let afterOpen = code.index(after: nextIdx)
                let end = code[afterOpen...].range(of: "*/")?.upperBound ?? code.endIndex
                appendColored(String(code[idx..<end]), color: pal.comment)
                idx = end
                continue
            }

            // SQL -- comment
            if family == .sql, ch == "-", nextIdx < code.endIndex, code[nextIdx] == "-" {
                flushPlain()
                let end = code[idx...].firstIndex(of: "\n") ?? code.endIndex
                appendColored(String(code[idx..<end]), color: pal.comment)
                idx = end
                continue
            }

            // Hash comment: # ... (Python, Shell, YAML, SQL)
            if ch == "#", (family == .python || family == .shell || family == .yaml || family == .sql || family == .generic) {
                flushPlain()
                let end = code[idx...].firstIndex(of: "\n") ?? code.endIndex
                appendColored(String(code[idx..<end]), color: pal.comment)
                idx = end
                continue
            }

            // Strings: "...", '...', `...`
            if ch == "\"" || ch == "'" || ch == "`" {
                flushPlain()
                var cur = nextIdx
                while cur < code.endIndex {
                    let c = code[cur]
                    if c == "\\" {
                        let escNext = code.index(after: cur)
                        cur = escNext < code.endIndex ? code.index(after: escNext) : code.endIndex
                        continue
                    }
                    if c == ch {
                        cur = code.index(after: cur)
                        break
                    }
                    if c == "\n", family != .cLike && family != .python && family != .generic {
                        break
                    }
                    cur = code.index(after: cur)
                }
                let literal = String(code[idx..<cur])
                var strColor = pal.string
                if family == .json {
                    var look = cur
                    while look < code.endIndex && (code[look] == " " || code[look] == "\t") {
                        look = code.index(after: look)
                    }
                    if look < code.endIndex && code[look] == ":" {
                        strColor = pal.property
                    }
                }
                appendColored(literal, color: strColor)
                idx = cur
                continue
            }

            // Numbers (when not part of an identifier)
            if ch.isNumber {
                let prevIsIdent = idx > code.startIndex && isIdentChar(code[code.index(before: idx)])
                if !prevIsIdent {
                    flushPlain()
                    var cur = nextIdx
                    while cur < code.endIndex && (code[cur].isNumber || code[cur] == "." || code[cur] == "_" || code[cur] == "x" || code[cur] == "X" || (code[cur] >= "a" && code[cur] <= "f") || (code[cur] >= "A" && code[cur] <= "F")) {
                        cur = code.index(after: cur)
                    }
                    appendColored(String(code[idx..<cur]), color: pal.number)
                    idx = cur
                    continue
                }
            }

            // Identifiers / Keywords / Types / Functions
            if isIdentStart(ch) {
                flushPlain()
                var cur = nextIdx
                while cur < code.endIndex && isIdentChar(code[cur]) {
                    cur = code.index(after: cur)
                }
                let word = String(code[idx..<cur])
                let lookup = caseInsensitive ? word.uppercased() : word

                if word.allSatisfy({ $0.isASCII }), keywords.contains(lookup) {
                    appendColored(word, color: pal.keyword, bold: true)
                } else if cur < code.endIndex && code[cur] == "(" {
                    appendColored(word, color: pal.function)
                } else if cur < code.endIndex && code[cur] == "." {
                    appendColored(word, color: pal.type)
                } else if family == .sql, Self.sqlBuiltins.contains(lookup) {
                    appendColored(word, color: pal.number)
                } else if word.allSatisfy({ $0.isASCII }), let first = word.first, first.isUppercase, word.contains(where: { $0.isLowercase }) {
                    appendColored(word, color: pal.type)
                } else {
                    appendColored(word, color: pal.base)
                }
                idx = cur
                continue
            }

            if ch == "," || ch == ";" || ch == "(" || ch == ")" || ch == "=" || ch == "." {
                flushPlain()
                appendColored(String(ch), color: pal.comment)
                idx = nextIdx
                continue
            }

            plainBuf.append(ch)
            idx = nextIdx
        }

        flushPlain()
        return result
    }

    private static func isIdentStart(_ ch: Character) -> Bool {
        ch == "_" || ch.isLetter
    }

    private static func isIdentChar(_ ch: Character) -> Bool {
        ch == "_" || ch.isLetter || ch.isNumber
    }

    private static let sqlBuiltins: Set<String> = [
        "SECOND", "MINUTE", "HOUR", "DAY", "WEEK", "MONTH", "YEAR",
        "INT", "INTEGER", "BIGINT", "VARCHAR", "TEXT", "DATETIME", "TIMESTAMP", "BOOLEAN"
    ]

    private static func langFamily(for lang: String) -> LangFamily {
        switch lang {
        case "sql", "mysql", "postgres", "postgresql", "sqlite", "tsql", "plsql":
            return .sql
        case "sh", "bash", "zsh", "shell", "console":
            return .shell
        case "py", "python", "python3":
            return .python
        case "json", "jsonc":
            return .json
        case "yaml", "yml", "toml", "ini", "conf":
            return .yaml
        case "swift", "js", "javascript", "ts", "typescript", "jsx", "tsx", "go", "golang", "rust", "rs", "java", "kt", "kotlin", "c", "cpp", "c++", "h", "hpp", "objc", "cs", "csharp", "php", "dart":
            return .cLike
        default:
            return .generic
        }
    }

    private static func keywordSet(for lang: String, family: LangFamily) -> Set<String> {
        switch family {
        case .sql:
            return [
                "SELECT", "FROM", "WHERE", "AS", "JOIN", "INNER", "LEFT", "RIGHT", "FULL", "OUTER", "CROSS",
                "ON", "USING", "GROUP", "BY", "ORDER", "ASC", "DESC", "HAVING", "LIMIT", "OFFSET",
                "INSERT", "INTO", "VALUES", "UPDATE", "SET", "DELETE", "REPLACE", "TRUNCATE",
                "CREATE", "ALTER", "DROP", "TABLE", "VIEW", "INDEX", "DATABASE", "SCHEMA", "TRIGGER",
                "IF", "EXISTS", "NOT", "NULL", "AND", "OR", "IN", "IS", "LIKE", "ILIKE", "BETWEEN",
                "UNION", "ALL", "DISTINCT", "CASE", "WHEN", "THEN", "ELSE", "END", "PRIMARY", "KEY",
                "FOREIGN", "REFERENCES", "DEFAULT", "AUTO_INCREMENT", "SHOW", "EXPLAIN", "DESCRIBE",
                "USE", "KILL", "LOCK", "UNLOCK", "BEGIN", "COMMIT", "ROLLBACK", "TRANSACTION",
                "TRUE", "FALSE", "COUNT", "SUM", "AVG", "MIN", "MAX", "COALESCE", "NOW"
            ]
        case .shell:
            return [
                "if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done", "case", "esac",
                "in", "function", "return", "exit", "export", "local", "readonly", "set", "unset",
                "echo", "printf", "cd", "ls", "grep", "rg", "awk", "sed", "cat", "curl", "git", "sudo", "open"
            ]
        case .python:
            return [
                "False", "None", "True", "and", "as", "assert", "async", "await", "break", "class",
                "continue", "def", "del", "elif", "else", "except", "finally", "for", "from", "global",
                "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass", "raise",
                "return", "try", "while", "with", "yield", "self"
            ]
        case .json:
            return ["true", "false", "null"]
        case .yaml:
            return ["true", "false", "null", "yes", "no"]
        case .cLike:
            if lang == "swift" {
                return [
                    "import", "struct", "class", "enum", "protocol", "extension", "func", "var", "let",
                    "if", "else", "switch", "case", "default", "for", "while", "repeat", "in", "where",
                    "return", "break", "continue", "guard", "defer", "do", "try", "catch", "throw", "throws",
                    "async", "await", "actor", "public", "private", "internal", "fileprivate", "open",
                    "static", "final", "override", "mutating", "weak", "unowned", "self", "Self", "super",
                    "nil", "true", "false", "init", "deinit", "typealias", "associatedtype", "some", "any"
                ]
            }
            return [
                "import", "export", "from", "package", "function", "func", "fn", "def", "var", "let", "const",
                "if", "else", "switch", "case", "default", "for", "while", "do", "break", "continue", "return",
                "try", "catch", "finally", "throw", "throws", "new", "class", "struct", "enum", "interface",
                "implements", "extends", "public", "private", "protected", "static", "final", "void",
                "async", "await", "yield", "true", "false", "null", "nil", "undefined", "this", "self", "super",
                "type", "mut", "pub", "use", "mod", "impl", "match", "go", "defer", "chan", "select"
            ]
        case .generic:
            return [
                "if", "else", "for", "while", "return", "func", "function", "class", "struct",
                "var", "let", "const", "import", "from", "true", "false", "null", "nil", "SELECT", "FROM", "WHERE"
            ]
        }
    }
}
