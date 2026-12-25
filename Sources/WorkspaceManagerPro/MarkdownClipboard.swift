import AppKit
import SwiftUI
import WorkspaceManagerCore

enum MarkdownClipboardHelper {
    static func copyMarkdown(_ markdown: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
    }

    static func copyRichText(_ markdown: String, fontSize: CGFloat = 14) {
        let attr = buildNSAttributedString(markdown, fontSize: fontSize)
        let pb = NSPasteboard.general
        pb.clearContents()
        if let rtf = try? attr.data(
            from: NSRange(location: 0, length: attr.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        ) {
            pb.setData(rtf, forType: .rtf)
        }
        pb.setString(attr.string, forType: .string)
    }

    private static func buildNSAttributedString(_ raw: String, fontSize: CGFloat) -> NSAttributedString {
        let blocks = MarkdownTextView.parseBlocks(raw)
        let out = NSMutableAttributedString()
        let baseColor = NSColor(srgbRed: 0.12, green: 0.14, blue: 0.16, alpha: 1.0)
        let mutedColor = NSColor(srgbRed: 0.42, green: 0.46, blue: 0.50, alpha: 1.0)
        let codeBg = NSColor(srgbRed: 0.95, green: 0.96, blue: 0.97, alpha: 1.0)
        let linkColor = NSColor(srgbRed: 0.04, green: 0.41, blue: 0.85, alpha: 1.0)

        for (idx, b) in blocks.enumerated() {
            if idx > 0 {
                out.append(NSAttributedString(string: "\n\n"))
            }
            switch b {
            case .heading(_, let level, let title):
                let delta: CGFloat = level == 1 ? 5 : (level == 2 ? 3 : 1.5)
                out.append(inlineNS(title, size: fontSize + delta, bold: true, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .paragraph(_, let text):
                out.append(inlineNS(text, size: fontSize, bold: false, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .taskItem(_, let checked, let text, let indent):
                let pad = String(repeating: "  ", count: indent)
                out.append(NSAttributedString(string: "\(pad)\(checked ? "☑" : "☐") ", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
                    .foregroundColor: mutedColor
                ]))
                out.append(inlineNS(text, size: fontSize, bold: false, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .listItem(_, let marker, let text, let indent):
                let pad = String(repeating: "  ", count: indent)
                out.append(NSAttributedString(string: "\(pad)\(marker) ", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
                    .foregroundColor: mutedColor
                ]))
                out.append(inlineNS(text, size: fontSize, bold: false, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .callout(_, let kind, let title, let lines):
                let head = "[\(title ?? kind.defaultTitle)] "
                out.append(NSAttributedString(string: head, attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                    .foregroundColor: linkColor
                ]))
                out.append(inlineNS(lines.joined(separator: "\n"), size: fontSize, bold: false, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .details(_, let summary, let body):
                out.append(NSAttributedString(string: "\(summary)\n", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                    .foregroundColor: baseColor
                ]))
                out.append(inlineNS(body, size: fontSize, bold: false, color: baseColor, codeBg: codeBg, linkColor: linkColor))
            case .mathBlock(_, let latex):
                out.append(NSAttributedString(string: latex, attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: max(11.5, fontSize - 1), weight: .regular),
                    .foregroundColor: baseColor,
                    .backgroundColor: codeBg
                ]))
            case .quote(_, let lines):
                out.append(inlineNS(lines.joined(separator: "\n"), size: fontSize, bold: false, color: mutedColor, codeBg: codeBg, linkColor: linkColor))
            case .code(_, _, let code):
                out.append(NSAttributedString(string: code, attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: max(11.5, fontSize - 1), weight: .regular),
                    .foregroundColor: baseColor,
                    .backgroundColor: codeBg
                ]))
            case .table(_, let headers, let rows):
                let allRows = [headers] + rows
                let cleanCell: (String) -> String = { cell in
                    cell.replacingOccurrences(of: #"<br\s*/?>"#, with: " ", options: [.regularExpression, .caseInsensitive])
                }
                let text = allRows.map { $0.map(cleanCell).joined(separator: "\t") }.joined(separator: "\n")
                out.append(NSAttributedString(string: text, attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize),
                    .foregroundColor: baseColor
                ]))
            case .image(_, let alt, let url):
                let label = alt.isEmpty ? url : "\(alt) (\(url))"
                out.append(NSAttributedString(string: label, attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize),
                    .foregroundColor: linkColor
                ]))
            case .media(_, let media):
                out.append(NSAttributedString(string: "\(media.title) (\(media.originalURL))", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize),
                    .foregroundColor: linkColor
                ]))
            case .divider:
                out.append(NSAttributedString(string: "---", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize),
                    .foregroundColor: mutedColor
                ]))
            }
        }
        return out
    }

    private static func inlineNS(
        _ raw: String,
        size: CGFloat,
        bold: Bool,
        color: NSColor,
        codeBg: NSColor,
        linkColor: NSColor
    ) -> NSAttributedString {
        let out = NSMutableAttributedString()
        var idx = raw.startIndex
        var buf = ""

        func flush() {
            guard !buf.isEmpty else { return }
            let font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
            out.append(NSAttributedString(string: buf, attributes: [.font: font, .foregroundColor: color]))
            buf.removeAll(keepingCapacity: true)
        }

        while idx < raw.endIndex {
            let ch = raw[idx]
            if ch == "`" {
                let after = raw.index(after: idx)
                if let close = raw[after...].firstIndex(of: "`"), close > after {
                    flush()
                    let code = String(raw[after..<close])
                    out.append(NSAttributedString(string: code, attributes: [
                        .font: NSFont.monospacedSystemFont(ofSize: max(11, size - 1), weight: .regular),
                        .foregroundColor: color,
                        .backgroundColor: codeBg
                    ]))
                    idx = raw.index(after: close)
                    continue
                }
            }
            if let urlRange = markdownBareURLRange(in: raw, from: idx), let url = URL(string: String(raw[urlRange])) {
                flush()
                let font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
                out.append(NSAttributedString(string: String(raw[urlRange]), attributes: [
                    .font: font,
                    .foregroundColor: linkColor,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .link: url
                ]))
                idx = urlRange.upperBound
                continue
            }
            if ch == "[", let closeB = raw[raw.index(after: idx)...].firstIndex(of: "]") {
                let afterB = raw.index(after: closeB)
                if afterB < raw.endIndex, raw[afterB] == "(",
                   let closeP = raw[raw.index(after: afterB)...].firstIndex(of: ")") {
                    let title = String(raw[raw.index(after: idx)..<closeB])
                    let urlStr = String(raw[raw.index(after: afterB)..<closeP]).trimmingCharacters(in: .whitespaces)
                    if let url = URL(string: urlStr), !title.isEmpty {
                        flush()
                        out.append(NSAttributedString(string: title, attributes: [
                            .font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular),
                            .foregroundColor: linkColor,
                            .link: url
                        ]))
                        idx = raw.index(after: closeP)
                        continue
                    }
                }
            }
            if (ch == "*" || ch == "_"),
               let second = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
               second < raw.endIndex, raw[second] == ch {
                let delim = String([ch, ch])
                let after = raw.index(after: second)
                if after < raw.endIndex, let close = raw[after...].range(of: delim), close.lowerBound > after {
                    flush()
                    let inner = String(raw[after..<close.lowerBound])
                    out.append(inlineNS(inner, size: size, bold: true, color: color, codeBg: codeBg, linkColor: linkColor))
                    idx = close.upperBound
                    continue
                }
            }
            buf.append(ch)
            idx = raw.index(after: idx)
        }
        flush()
        return out
    }
}

func markdownBareURLRange(in raw: String, from idx: String.Index) -> Range<String.Index>? {
        let rest = raw[idx...]
        guard rest.hasPrefix("https://") || rest.hasPrefix("http://") else { return nil }
        var end = idx
        while end < raw.endIndex {
            let ch = raw[end]
            if ch.isWhitespace || "<>\"'，。；、）)】".contains(ch) { break }
            end = raw.index(after: end)
        }
        while end > idx {
            let prev = raw.index(before: end)
            if ".,;:!?".contains(raw[prev]) {
                end = prev
            } else {
                break
            }
        }
        guard end > idx else { return nil }
        let urlStr = String(raw[idx..<end])
        guard let url = URL(string: urlStr), url.host != nil else { return nil }
        return idx..<end
}

private final class CopyFeedbackState: ObservableObject {
    @Published var copied: Bool = false
}

struct CopyActionButton: View {
    let title: String
    let copiedTitle: String
    let icon: String
    let palette: ThemePalette
    var fontSize: CGFloat = 11
    let action: () -> Void

    @StateObject private var local = CopyFeedbackState()

    var body: some View {
        Button {
            action()
            local.copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                local.copied = false
            }
        } label: {
            Label(local.copied ? copiedTitle : title, systemImage: local.copied ? "checkmark" : icon)
                .font(.system(size: fontSize, weight: local.copied ? .semibold : .regular))
                .foregroundColor(Color(hex: local.copied ? palette.accentText : palette.textSec))
        }
        .buttonStyle(.plain)
    }
}
