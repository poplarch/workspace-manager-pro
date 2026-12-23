import Foundation
import PDFKit

public enum ExtractedPart {
    case text(String)
    case inlineData(mimeType: String, base64: String)
}

public enum FileContentExtractor {
    private static let maxTextChars = 60_000
    private static let maxBinaryBytes = 15 * 1024 * 1024

    public static func extractParts(for attachment: AIAttachment) -> [ExtractedPart] {
        let path = attachment.path
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else {
            return [.text("[文件不存在或已移动: \(attachment.name) (\(path))]")]
        }

        if isDir.boolValue {
            let items = (try? fm.contentsOfDirectory(atPath: path))?.prefix(100) ?? []
            let listing = items.joined(separator: "\n")
            return [.text("=== 文件夹: \(attachment.name) (\(path)) ===\n\(listing.isEmpty ? "(空文件夹)" : listing)")]
        }

        let ext = (attachment.name as NSString).pathExtension.lowercased()

        // 1. Images -> inlineData
        if let imgMime = imageMimeType(for: ext) {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)), data.count <= maxBinaryBytes {
                return [
                    .text("[附件图片: \(attachment.name)]"),
                    .inlineData(mimeType: imgMime, base64: data.base64EncodedString())
                ]
            }
            return [.text("[图片过大或无法读取: \(attachment.name)]")]
        }

        // 2. PDF -> inlineData if <= 15MB, else PDFKit text extraction
        if ext == "pdf" {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)), data.count <= maxBinaryBytes {
                return [
                    .text("[附件 PDF 文档: \(attachment.name)]"),
                    .inlineData(mimeType: "application/pdf", base64: data.base64EncodedString())
                ]
            }
            if let doc = PDFDocument(url: URL(fileURLWithPath: path)) {
                var buf = ""
                for i in 0..<doc.pageCount {
                    if let pageText = doc.page(at: i)?.string {
                        buf += pageText + "\n"
                        if buf.count >= maxTextChars { break }
                    }
                }
                return [.text(wrapTextFile(name: attachment.name, path: path, body: buf))]
            }
            return [.text("[无法读取 PDF 内容: \(attachment.name)]")]
        }

        // 3. Word / RTF / HTML via macOS textutil
        if ["doc", "docx", "rtf", "rtfd", "odt"].contains(ext) {
            if let extracted = runTextutil(path: path), !extracted.isEmpty {
                return [.text(wrapTextFile(name: attachment.name, path: path, body: extracted))]
            }
            return [.text("[无法解析文档 \(attachment.name)，请确认格式是否受支持]")]
        }

        // 4. Plain text / code / logs / markdown
        if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
            if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) {
                return [.text(wrapTextFile(name: attachment.name, path: path, body: text))]
            }
        }

        return [.text("[暂不支持直接解析此二进制文件: \(attachment.name) (\(attachment.sizeStr))]")]
    }

    private static func wrapTextFile(name: String, path: String, body: String) -> String {
        let truncated: String
        if body.count > maxTextChars {
            truncated = String(body.prefix(maxTextChars)) + "\n\n... [内容过长，已截断至前 \(maxTextChars) 字符]"
        } else {
            truncated = body
        }
        return "=== 文件: \(name) (\(path)) ===\n\(truncated)\n=== 文件结束 ==="
    }

    private static func imageMimeType(for ext: String) -> String? {
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        case "heic": return "image/heic"
        default: return nil
        }
    }

    private static func runTextutil(path: String) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
        proc.arguments = ["-convert", "txt", "-stdout", path]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
