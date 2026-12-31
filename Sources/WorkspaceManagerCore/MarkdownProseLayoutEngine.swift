import AppKit
import Foundation

public struct ProseDecoration: Equatable {
    public let quoteRanges: [NSRange]
    public let dividerRanges: [NSRange]
    public let h1Ranges: [NSRange]
    public let inlineCodeRanges: [NSRange]

    public init(
        quoteRanges: [NSRange] = [],
        dividerRanges: [NSRange] = [],
        h1Ranges: [NSRange] = [],
        inlineCodeRanges: [NSRange] = []
    ) {
        self.quoteRanges = quoteRanges
        self.dividerRanges = dividerRanges
        self.h1Ranges = h1Ranges
        self.inlineCodeRanges = inlineCodeRanges
    }

    public static let empty = ProseDecoration()
}

public func markdownBareURLRange(in raw: String, from idx: String.Index) -> Range<String.Index>? {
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

public extension NSColor {
    static func wmpFromHex(_ hex: String) -> NSColor {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else {
            return .labelColor
        }
        let r = CGFloat((val >> 16) & 0xFF) / 255.0
        let g = CGFloat((val >> 8) & 0xFF) / 255.0
        let b = CGFloat(val & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}

/// Pure AppKit TextKit 1 builder and deterministic height measurer for Markdown prose.
/// Keeps SwiftUI out of WorkspaceManagerCore so every layout invariant is unit-testable.
public enum MarkdownProseLayoutEngine {
    public struct BuildOutput {
        public let attributed: NSAttributedString
        public let decorations: ProseDecoration
        public let plainText: String
    }

    public struct LayoutMetrics {
        public let height: CGFloat
        public let maxGlyphBottom: CGFloat
        public let maxDecorationBottom: CGFloat
        public let quoteRects: [NSRect]
        public let dividerRects: [NSRect]
        public let h1LineRects: [NSRect]
    }

    private final class HeightCacheBox: NSObject {
        let value: CGFloat
        init(_ value: CGFloat) { self.value = value }
    }

    private static let heightCache: NSCache<NSString, HeightCacheBox> = {
        let c = NSCache<NSString, HeightCacheBox>()
        c.countLimit = 512
        return c
    }()

    public static let inlineCodeAttributeKey = NSAttributedString.Key("wmpInlineCode")

    public static func build(
        blocks: [MarkdownBlock],
        palette: ThemePalette,
        fontSize: CGFloat,
        baseColorHex: String,
        searchQuery: String = "",
        activeOccurrenceIndex: Int? = nil,
        isAtMessageStart: Bool = true
    ) -> BuildOutput {
        let result = NSMutableAttributedString()
        var quoteRanges: [NSRange] = []
        var dividerRanges: [NSRange] = []
        var h1Ranges: [NSRange] = []
        var inlineCodeRanges: [NSRange] = []

        let bodyLineSpacing = ChineseTypography.lineSpacing(for: fontSize)
        let bodyTracking = ChineseTypography.tracking(for: fontSize)
        let baseColor = NSColor.wmpFromHex(baseColorHex)
        let strongColor = NSColor.wmpFromHex(palette.textStrong)
        let secColor = NSColor.wmpFromHex(palette.textSec)
        let mutedColor = NSColor.wmpFromHex(palette.textMuted)
        let accentColor = NSColor.wmpFromHex(palette.accent)
        let codeInk = NSColor.wmpFromHex(palette.isDark ? "#CBD5E1" : "#475467")

        func makeParagraphStyle(
            lineSpacing: CGFloat = bodyLineSpacing,
            spacingBefore: CGFloat = 0,
            spacingAfter: CGFloat = 0,
            firstLineHeadIndent: CGFloat = 0,
            headIndent: CGFloat = 0,
            tailIndent: CGFloat = 0,
            tabStop: CGFloat? = nil
        ) -> NSParagraphStyle {
            let p = NSMutableParagraphStyle()
            p.lineSpacing = lineSpacing
            p.paragraphSpacingBefore = spacingBefore
            p.paragraphSpacing = spacingAfter
            p.firstLineHeadIndent = firstLineHeadIndent
            p.headIndent = headIndent
            p.tailIndent = tailIndent
            p.lineBreakMode = .byWordWrapping
            if let tabStop {
                p.tabStops = [NSTextTab(textAlignment: .left, location: tabStop)]
                p.defaultTabInterval = tabStop
            }
            return p
        }

        // Track last paragraph style so the separating newline never introduces a mismatched font height.
        var lastStyle: NSParagraphStyle = makeParagraphStyle()
        func appendSeparatorNewline() {
            if result.length > 0 {
                result.append(NSAttributedString(string: "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize),
                    .paragraphStyle: lastStyle
                ]))
            }
        }

        func parseInline(
            _ rawInput: String,
            size: CGFloat,
            bold: Bool,
            italic: Bool,
            strike: Bool,
            color: NSColor,
            paragraphStyle: NSParagraphStyle,
            tracking: CGFloat = bodyTracking
        ) -> NSAttributedString {
            let raw = normalizeHTMLBreaks(rawInput)
            let out = NSMutableAttributedString()
            var idx = raw.startIndex
            var buffer = ""

            func flushBuffer() {
                guard !buffer.isEmpty else { return }
                let useItalic = ChineseTypography.shouldApplyItalic(to: buffer, requestedItalic: italic)
                let baseFont = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
                let font: NSFont = useItalic
                    ? NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)
                    : baseFont
                var attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: bold ? strongColor : color,
                    .paragraphStyle: paragraphStyle,
                    .kern: tracking
                ]
                if strike {
                    attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                }
                out.append(NSAttributedString(string: buffer, attributes: attrs))
                buffer.removeAll(keepingCapacity: true)
            }

            while idx < raw.endIndex {
                let ch = raw[idx]

                if ch == "\\", let next = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex), next < raw.endIndex {
                    buffer.append(raw[next])
                    idx = raw.index(after: next)
                    continue
                }

                // Inline code `...` — pill background drawn tightly in drawBackground(in:) to avoid tall boxy highlights.
                if ch == "`" {
                    let afterOpen = raw.index(after: idx)
                    if let closeIdx = raw[afterOpen...].firstIndex(of: "`"), closeIdx > afterOpen {
                        flushBuffer()
                        let codeText = String(raw[afterOpen..<closeIdx])
                        out.append(NSAttributedString(string: codeText, attributes: [
                            .font: NSFont.monospacedSystemFont(ofSize: ChineseTypography.inlineCodeFontSize(for: size), weight: .regular),
                            .foregroundColor: codeInk,
                            Self.inlineCodeAttributeKey: true,
                            .paragraphStyle: paragraphStyle
                        ]))
                        idx = raw.index(after: closeIdx)
                        continue
                    }
                }

                // Footnote [^id]
                if ch == "[",
                   let nextIdx = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
                   nextIdx < raw.endIndex,
                   raw[nextIdx] == "^" {
                    let idStart = raw.index(after: nextIdx)
                    if let closeBracket = raw[idStart...].firstIndex(of: "]"), closeBracket > idStart {
                        let afterClose = raw.index(after: closeBracket)
                        if afterClose == raw.endIndex || raw[afterClose] != ":" {
                            let fid = String(raw[idStart..<closeBracket]).trimmingCharacters(in: .whitespaces)
                            if !fid.isEmpty, !fid.contains(" ") {
                                flushBuffer()
                                var attrs: [NSAttributedString.Key: Any] = [
                                    .font: NSFont.monospacedSystemFont(ofSize: max(10, size - 2.5), weight: .semibold),
                                    .foregroundColor: NSColor.wmpFromHex(palette.accentText),
                                    .paragraphStyle: paragraphStyle,
                                    .baselineOffset: 3
                                ]
                                if let encoded = fid.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed),
                                   let url = URL(string: "mdfootnote://\(encoded)") {
                                    attrs[.link] = url
                                }
                                out.append(NSAttributedString(string: "[\(fid)]", attributes: attrs))
                                idx = afterClose
                                continue
                            }
                        }
                    }
                }

                // Inline LaTeX \( ... \)
                if ch == "\\",
                   let nextIdx = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
                   nextIdx < raw.endIndex,
                   raw[nextIdx] == "(" {
                    let mathStart = raw.index(after: nextIdx)
                    if let closeRange = raw[mathStart...].range(of: "\\)"), closeRange.lowerBound > mathStart {
                        let formatted = InlineLaTeXFormatter.formatInline(String(raw[mathStart..<closeRange.lowerBound]))
                        flushBuffer()
                        let baseSerif = NSFont(name: "Georgia-Italic", size: size) ?? NSFont.systemFont(ofSize: size)
                        out.append(NSAttributedString(string: formatted, attributes: [
                            .font: baseSerif,
                            .foregroundColor: strongColor,
                            .paragraphStyle: paragraphStyle
                        ]))
                        idx = closeRange.upperBound
                        continue
                    }
                }

                // Inline LaTeX $...$
                if ch == "$" {
                    let afterOpen = raw.index(after: idx)
                    if afterOpen < raw.endIndex,
                       raw[afterOpen] != "$",
                       raw[afterOpen] != " ",
                       let closeIdx = raw[afterOpen...].firstIndex(of: "$"),
                       closeIdx > afterOpen {
                        let beforeClose = raw.index(before: closeIdx)
                        if raw[beforeClose] != " " && raw[beforeClose] != "\\" {
                            let rawLatex = String(raw[afterOpen..<closeIdx])
                            if !rawLatex.contains("\n") {
                                let formatted = InlineLaTeXFormatter.formatInline(rawLatex)
                                flushBuffer()
                                let baseSerif = NSFont(name: "Georgia-Italic", size: size) ?? NSFont.systemFont(ofSize: size)
                                out.append(NSAttributedString(string: formatted, attributes: [
                                    .font: baseSerif,
                                    .foregroundColor: strongColor,
                                    .paragraphStyle: paragraphStyle
                                ]))
                                idx = raw.index(after: closeIdx)
                                continue
                            }
                        }
                    }
                }

                // Bare http(s) URL
                if let urlRange = markdownBareURLRange(in: raw, from: idx) {
                    let urlStr = String(raw[urlRange])
                    if let url = URL(string: urlStr) {
                        flushBuffer()
                        out.append(NSAttributedString(string: urlStr, attributes: [
                            .font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular),
                            .foregroundColor: accentColor,
                            .link: url,
                            .paragraphStyle: paragraphStyle
                        ]))
                        idx = urlRange.upperBound
                        continue
                    }
                }

                // Link [title](url)
                if ch == "[" {
                    let afterOpen = raw.index(after: idx)
                    if let closeBracket = raw[afterOpen...].firstIndex(of: "]"),
                       raw.index(after: closeBracket) < raw.endIndex,
                       raw[raw.index(after: closeBracket)] == "(" {
                        let urlStart = raw.index(after: raw.index(after: closeBracket))
                        if let closeParen = raw[urlStart...].firstIndex(of: ")") {
                            let title = String(raw[afterOpen..<closeBracket])
                            let urlStr = String(raw[urlStart..<closeParen]).trimmingCharacters(in: .whitespaces)
                            if let url = URL(string: urlStr), !title.isEmpty {
                                flushBuffer()
                                let linkAttr = NSMutableAttributedString(attributedString: parseInline(
                                    title,
                                    size: size,
                                    bold: bold,
                                    italic: italic,
                                    strike: strike,
                                    color: accentColor,
                                    paragraphStyle: paragraphStyle,
                                    tracking: tracking
                                ))
                                linkAttr.addAttribute(.link, value: url, range: NSRange(location: 0, length: linkAttr.length))
                                out.append(linkAttr)
                                idx = raw.index(after: closeParen)
                                continue
                            }
                        }
                    }
                }

                // Bold **...** or __...__
                if (ch == "*" || ch == "_"),
                   let second = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
                   second < raw.endIndex,
                   raw[second] == ch {
                    let delim = String([ch, ch])
                    let afterOpen = raw.index(after: second)
                    if afterOpen < raw.endIndex,
                       let closeRange = raw[afterOpen...].range(of: delim),
                       closeRange.lowerBound > afterOpen {
                        flushBuffer()
                        let inner = String(raw[afterOpen..<closeRange.lowerBound])
                        out.append(parseInline(
                            inner,
                            size: size,
                            bold: true,
                            italic: italic,
                            strike: strike,
                            color: color,
                            paragraphStyle: paragraphStyle,
                            tracking: tracking
                        ))
                        idx = closeRange.upperBound
                        continue
                    }
                }

                // Strikethrough ~~...~~
                if ch == "~",
                   let second = raw.index(idx, offsetBy: 1, limitedBy: raw.endIndex),
                   second < raw.endIndex,
                   raw[second] == "~" {
                    let afterOpen = raw.index(after: second)
                    if afterOpen < raw.endIndex,
                       let closeRange = raw[afterOpen...].range(of: "~~"),
                       closeRange.lowerBound > afterOpen {
                        flushBuffer()
                        let inner = String(raw[afterOpen..<closeRange.lowerBound])
                        out.append(parseInline(
                            inner,
                            size: size,
                            bold: bold,
                            italic: italic,
                            strike: true,
                            color: color,
                            paragraphStyle: paragraphStyle,
                            tracking: tracking
                        ))
                        idx = closeRange.upperBound
                        continue
                    }
                }

                // Italic *...*
                if ch == "*" {
                    let afterOpen = raw.index(after: idx)
                    if afterOpen < raw.endIndex,
                       raw[afterOpen] != " ",
                       raw[afterOpen] != "*",
                       let closeIdx = raw[afterOpen...].firstIndex(of: "*"),
                       closeIdx > afterOpen {
                        flushBuffer()
                        let inner = String(raw[afterOpen..<closeIdx])
                        out.append(parseInline(
                            inner,
                            size: size,
                            bold: bold,
                            italic: true,
                            strike: strike,
                            color: color,
                            paragraphStyle: paragraphStyle,
                            tracking: tracking
                        ))
                        idx = raw.index(after: closeIdx)
                        continue
                    }
                }

                buffer.append(ch)
                idx = raw.index(after: idx)
            }

            flushBuffer()
            return out
        }

        func appendListBlock(
            markerText: String,
            markerFont: NSFont,
            markerColor: NSColor,
            content: String,
            firstIndent: CGFloat,
            headIndent: CGFloat,
            strike: Bool,
            textColor: NSColor,
            spacingBefore: CGFloat,
            finalAfter: CGFloat
        ) {
            appendSeparatorNewline()
            let rawLines = content.components(separatedBy: "\n")
            let firstLine = rawLines.first ?? ""
            var segments: [(text: String, gapAfter: CGFloat)] = []
            for idx in 1..<rawLines.count {
                let t = rawLines[idx].trimmingCharacters(in: .whitespaces)
                if t.isEmpty {
                    if let lastIdx = segments.indices.last {
                        segments[lastIdx].gapAfter = 6
                    }
                    continue
                }
                segments.append((text: t, gapAfter: 3))
            }
            let firstAfter: CGFloat = {
                if segments.isEmpty { return finalAfter }
                if rawLines.count > 1 && rawLines[1].trimmingCharacters(in: .whitespaces).isEmpty {
                    return 6
                }
                return 3
            }()
            var activeStyle = makeParagraphStyle(
                spacingBefore: spacingBefore,
                spacingAfter: firstAfter,
                firstLineHeadIndent: firstIndent,
                headIndent: headIndent,
                tabStop: headIndent
            )
            lastStyle = activeStyle
            result.append(NSAttributedString(string: "\(markerText)\t", attributes: [
                .font: markerFont,
                .foregroundColor: markerColor,
                .paragraphStyle: activeStyle
            ]))
            result.append(parseInline(
                firstLine,
                size: fontSize,
                bold: false,
                italic: false,
                strike: strike,
                color: textColor,
                paragraphStyle: activeStyle
            ))
            for (segIdx, seg) in segments.enumerated() {
                let segAfter = (segIdx == segments.count - 1) ? finalAfter : seg.gapAfter
                let contStyle = makeParagraphStyle(
                    spacingBefore: 0,
                    spacingAfter: segAfter,
                    firstLineHeadIndent: headIndent,
                    headIndent: headIndent,
                    tabStop: headIndent
                )
                result.append(NSAttributedString(string: "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize),
                    .paragraphStyle: activeStyle
                ]))
                activeStyle = contStyle
                lastStyle = contStyle
                result.append(parseInline(
                    seg.text,
                    size: fontSize,
                    bold: false,
                    italic: false,
                    strike: strike,
                    color: textColor,
                    paragraphStyle: contStyle
                ))
            }
        }

        for (index, block) in blocks.enumerated() {
            let prev: MarkdownBlock? = index > 0 ? blocks[index - 1] : nil
            let next: MarkdownBlock? = index + 1 < blocks.count ? blocks[index + 1] : nil
            let isLast = next == nil
            let isPrevList: Bool = {
                guard let prev else { return false }
                if case .listItem = prev { return true }
                if case .taskItem = prev { return true }
                return false
            }()
            let isNextList: Bool = {
                guard let next else { return false }
                if case .listItem = next { return true }
                if case .taskItem = next { return true }
                return false
            }()

            switch block {
            case .heading(_, let level, let content):
                let sizeDelta: CGFloat = level == 1 ? 5.5 : (level == 2 ? 4.0 : (level == 3 ? 1.8 : 0.5))
                let sp = ChineseTypography.headingSpacing(level: level, isFirstBlock: isAtMessageStart && index == 0)
                appendSeparatorNewline()
                let style = makeParagraphStyle(
                    lineSpacing: max(4, bodyLineSpacing - 2),
                    spacingBefore: sp.top,
                    spacingAfter: isLast ? (level == 1 ? 10 : 4) : (level == 1 ? 12 : sp.bottom + 5)
                )
                lastStyle = style
                let start = result.length
                result.append(parseInline(
                    content,
                    size: fontSize + sizeDelta,
                    bold: true,
                    italic: false,
                    strike: false,
                    color: strongColor,
                    paragraphStyle: style,
                    tracking: 0.15
                ))
                if level == 1 && result.length > start {
                    h1Ranges.append(NSRange(location: start, length: result.length - start))
                }

            case .paragraph(_, let content):
                appendSeparatorNewline()
                let style = makeParagraphStyle(
                    spacingBefore: isPrevList ? 4 : 0,
                    spacingAfter: isLast ? 2 : 10
                )
                lastStyle = style
                result.append(parseInline(
                    content,
                    size: fontSize,
                    bold: false,
                    italic: false,
                    strike: false,
                    color: baseColor,
                    paragraphStyle: style
                ))

            case .listItem(_, let marker, let content, let indent):
                let displayMarker = (indent > 0 && marker == "•") ? "◦" : marker
                let markerWidth = ChineseTypography.markerColumnWidth(for: marker, fontSize: fontSize)
                let firstIndent = CGFloat(indent) * 20
                let headIndent = firstIndent + markerWidth + 5
                let isOrdered = ChineseTypography.isOrderedMarker(marker)
                let markerFont = isOrdered
                    ? NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold)
                    : NSFont.systemFont(ofSize: fontSize, weight: .bold)
                appendListBlock(
                    markerText: displayMarker,
                    markerFont: markerFont,
                    markerColor: secColor,
                    content: content,
                    firstIndent: firstIndent,
                    headIndent: headIndent,
                    strike: false,
                    textColor: baseColor,
                    spacingBefore: isPrevList ? 0 : 2,
                    finalAfter: isLast ? 2 : (isNextList ? 7 : 10)
                )

            case .taskItem(_, let checked, let content, let indent):
                let firstIndent = CGFloat(indent) * 20
                let headIndent = firstIndent + 22
                appendListBlock(
                    markerText: checked ? "☑" : "☐",
                    markerFont: NSFont.systemFont(ofSize: fontSize, weight: .medium),
                    markerColor: checked ? NSColor.wmpFromHex(palette.accentText) : mutedColor,
                    content: content,
                    firstIndent: firstIndent,
                    headIndent: headIndent,
                    strike: checked,
                    textColor: checked ? mutedColor : baseColor,
                    spacingBefore: isPrevList ? 0 : 2,
                    finalAfter: isLast ? 2 : (isNextList ? 7 : 10)
                )

            case .quote(_, let lines):
                appendSeparatorNewline()
                let style = makeParagraphStyle(
                    spacingBefore: 8,
                    spacingAfter: isLast ? 8 : 12,
                    firstLineHeadIndent: 15,
                    headIndent: 15,
                    tailIndent: -12
                )
                lastStyle = style
                let start = result.length
                for (qIdx, qLine) in lines.enumerated() {
                    if qIdx > 0 {
                        result.append(NSAttributedString(string: "\n", attributes: [
                            .font: NSFont.systemFont(ofSize: fontSize),
                            .paragraphStyle: style
                        ]))
                    }
                    result.append(parseInline(
                        qLine,
                        size: fontSize,
                        bold: false,
                        italic: false,
                        strike: false,
                        color: secColor,
                        paragraphStyle: style
                    ))
                }
                if result.length > start {
                    quoteRanges.append(NSRange(location: start, length: result.length - start))
                }

            case .divider:
                appendSeparatorNewline()
                let style = makeParagraphStyle(
                    lineSpacing: 0,
                    spacingBefore: 8,
                    spacingAfter: isLast ? 6 : 12
                )
                lastStyle = style
                let start = result.length
                result.append(NSAttributedString(string: " ", attributes: [
                    .font: NSFont.systemFont(ofSize: 4),
                    .foregroundColor: NSColor.clear,
                    .paragraphStyle: style
                ]))
                dividerRanges.append(NSRange(location: start, length: 1))

            case .code, .mathBlock, .callout, .details, .table, .image, .media:
                break
            }
        }

        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let plain = result.string
        if !trimmedQuery.isEmpty && !plain.isEmpty {
            let normalBg = NSColor.wmpFromHex(palette.isDark ? "#CA8A04" : "#FDE047").withAlphaComponent(palette.isDark ? 0.36 : 0.45)
            let activeBg = NSColor.wmpFromHex(palette.isDark ? "#EA580C" : "#F97316")
            var searchStart = plain.startIndex
            var matchIndex = 0
            while searchStart < plain.endIndex,
                  let range = plain.range(of: trimmedQuery, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<plain.endIndex) {
                let nsRange = NSRange(range, in: plain)
                if matchIndex == activeOccurrenceIndex {
                    result.addAttribute(.backgroundColor, value: activeBg, range: nsRange)
                    result.addAttribute(.foregroundColor, value: NSColor.white, range: nsRange)
                } else {
                    result.addAttribute(.backgroundColor, value: normalBg, range: nsRange)
                }
                matchIndex += 1
                searchStart = range.upperBound
            }
        }

        // Collect exact inline code ranges after all block appends finish.
        result.enumerateAttribute(Self.inlineCodeAttributeKey, in: NSRange(location: 0, length: result.length)) { value, range, _ in
            if (value as? Bool) == true && range.length > 0 {
                inlineCodeRanges.append(range)
            }
        }

        return BuildOutput(
            attributed: result,
            decorations: ProseDecoration(
                quoteRanges: quoteRanges,
                dividerRanges: dividerRanges,
                h1Ranges: h1Ranges,
                inlineCodeRanges: inlineCodeRanges
            ),
            plainText: plain
        )
    }

    public static func computeLayoutMetrics(
        attributed: NSAttributedString,
        width: CGFloat,
        decorations: ProseDecoration
    ) -> LayoutMetrics {
        guard attributed.length > 0 else {
            return LayoutMetrics(
                height: 0,
                maxGlyphBottom: 0,
                maxDecorationBottom: 0,
                quoteRects: [],
                dividerRects: [],
                h1LineRects: []
            )
        }
        let safeWidth = max(40, width)
        let storage = NSTextStorage(attributedString: attributed)
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(containerSize: NSSize(width: safeWidth, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = false
        tc.lineFragmentPadding = 0
        lm.addTextContainer(tc)
        lm.ensureLayout(for: tc)

        let used = lm.usedRect(for: tc)
        var maxGlyphBottom = used.maxY
        let totalGlyphs = lm.numberOfGlyphs
        if totalGlyphs > 0 {
            lm.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: totalGlyphs)) { rect, _, _, _, _ in
                if rect.maxY > maxGlyphBottom {
                    maxGlyphBottom = rect.maxY
                }
            }
        }

        let len = storage.length
        var quoteRects: [NSRect] = []
        var dividerRects: [NSRect] = []
        var h1LineRects: [NSRect] = []
        var maxDecoBottom: CGFloat = 0

        for range in decorations.quoteRanges where range.length > 0 && NSMaxRange(range) <= len {
            let gr = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard gr.length > 0 else { continue }
            let box = lm.boundingRect(forGlyphRange: gr, in: tc)
            let r = NSRect(x: 0, y: max(0, box.minY - 6), width: safeWidth, height: box.height + 12)
            quoteRects.append(r)
            if r.maxY > maxDecoBottom { maxDecoBottom = r.maxY }
        }

        for range in decorations.dividerRanges where range.length > 0 && NSMaxRange(range) <= len {
            let gr = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard gr.length > 0 else { continue }
            let box = lm.boundingRect(forGlyphRange: gr, in: tc)
            let r = NSRect(x: 0, y: floor(box.midY) + 0.5, width: safeWidth, height: 1)
            dividerRects.append(r)
            if r.maxY > maxDecoBottom { maxDecoBottom = r.maxY }
        }

        for range in decorations.h1Ranges where range.length > 0 && NSMaxRange(range) <= len {
            let gr = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard gr.length > 0 else { continue }
            let box = lm.boundingRect(forGlyphRange: gr, in: tc)
            let r = NSRect(x: 0, y: ceil(box.maxY + 5) + 0.5, width: safeWidth, height: 1)
            h1LineRects.append(r)
            if r.maxY > maxDecoBottom { maxDecoBottom = r.maxY }
        }

        let height = ceil(max(maxGlyphBottom, maxDecoBottom) + 4)
        return LayoutMetrics(
            height: height,
            maxGlyphBottom: maxGlyphBottom,
            maxDecorationBottom: maxDecoBottom,
            quoteRects: quoteRects,
            dividerRects: dividerRects,
            h1LineRects: h1LineRects
        )
    }

    public static func measureHeight(
        attributed: NSAttributedString,
        width: CGFloat,
        decorations: ProseDecoration
    ) -> CGFloat {
        guard attributed.length > 0 else { return 0 }
        let quantizedW = (max(40, width) * 2).rounded() / 2
        let f0 = (attributed.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize ?? 0
        let fMid = (attributed.attribute(.font, at: attributed.length / 2, effectiveRange: nil) as? NSFont)?.pointSize ?? 0
        let key = "\(f0)_\(fMid)_\(attributed.string.hashValue)_\(attributed.length)_\(decorations.quoteRanges.count)_\(decorations.h1Ranges.count)_\(decorations.dividerRanges.count)_\(quantizedW)" as NSString
        if let cached = heightCache.object(forKey: key) {
            return cached.value
        }
        let h = computeLayoutMetrics(attributed: attributed, width: quantizedW, decorations: decorations).height
        heightCache.setObject(HeightCacheBox(h), forKey: key)
        return h
    }

    public static func normalizeHTMLBreaks(_ raw: String) -> String {
        guard raw.contains("<") else { return raw }
        var out = ""
        out.reserveCapacity(raw.count)
        var i = raw.startIndex
        var inInlineCode = false
        while i < raw.endIndex {
            let ch = raw[i]
            if ch == "`" {
                inInlineCode.toggle()
                out.append(ch)
                i = raw.index(after: i)
                continue
            }
            if !inInlineCode && ch == "<" {
                let rem = raw[i...]
                if let match = rem.range(of: #"^<br\s*/?>"#, options: [.regularExpression, .caseInsensitive]) {
                    out.append("\n")
                    i = match.upperBound
                    continue
                }
            }
            out.append(ch)
            i = raw.index(after: i)
        }
        return out
    }
}
