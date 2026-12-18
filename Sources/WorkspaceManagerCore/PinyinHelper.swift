import Foundation

/// Zero-dependency Mandarin Pinyin & initials converter using CoreFoundation CFStringTransform.
public enum PinyinHelper {
    private static let cacheLock = NSLock()
    private static var cache: [String: (full: String, initials: String)] = [:]

    public static func tokens(for text: String) -> (full: String, initials: String) {
        guard !text.isEmpty else { return ("", "") }

        cacheLock.lock()
        if let hit = cache[text] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        // Fast path: pure ASCII needs no CFStringTransform
        if text.utf8.allSatisfy({ $0 < 128 }) {
            let lower = text.lowercased()
            let result = (lower, "")
            store(text, result)
            return result
        }

        let mutable = NSMutableString(string: text)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        let latin = (mutable as String).lowercased()

        // Extract syllable initials & full joined string
        var full = ""
        var initials = ""
        var inWord = false
        for ch in latin.unicodeScalars {
            if CharacterSet.alphanumerics.contains(ch) {
                let s = String(ch)
                full.append(s)
                if !inWord {
                    initials.append(s)
                    inWord = true
                }
            } else {
                inWord = false
            }
        }

        let result = (full, initials)
        store(text, result)
        return result
    }

    private static func store(_ key: String, _ value: (full: String, initials: String)) {
        cacheLock.lock()
        if cache.count > 4096 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = value
        cacheLock.unlock()
    }
}
