import AppKit
import SwiftUI
import WorkspaceManagerCore

final class ProseNSTextView: NSTextView {
    var quoteRanges: [NSRange] = []
    var dividerRanges: [NSRange] = []
    var h1Ranges: [NSRange] = []
    var inlineCodeRanges: [NSRange] = []
    var accentNSColor: NSColor = .controlAccentColor
    var dividerNSColor: NSColor = .separatorColor
    var quoteTintNSColor: NSColor = NSColor.labelColor.withAlphaComponent(0.03)
    var codePillNSColor: NSColor = NSColor.labelColor.withAlphaComponent(0.055)
    var isDarkMode: Bool = false

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        syncContainerWidth(newSize.width)
    }

    override func layout() {
        syncContainerWidth(bounds.width)
        super.layout()
    }

    private func syncContainerWidth(_ rawWidth: CGFloat) {
        guard let tc = textContainer, let lm = layoutManager else { return }
        let width = max(40, rawWidth)
        if abs(tc.containerSize.width - width) > 0.5 {
            tc.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
            lm.invalidateLayout(forCharacterRange: NSRange(location: 0, length: textStorage?.length ?? 0), actualCharacterRange: nil)
            needsDisplay = true
        }
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let lm = layoutManager, let tc = textContainer else { return }
        let storageLen = textStorage?.length ?? 0
        guard storageLen > 0 else { return }
        lm.ensureLayout(for: tc)

        // 1. Blockquotes: continuous 3pt vertical accent bar + soft background tint
        for range in quoteRanges where range.length > 0 && NSMaxRange(range) <= storageLen {
            let glyphRange = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { continue }
            let box = lm.boundingRect(forGlyphRange: glyphRange, in: tc)
            let drawRect = NSRect(
                x: 0,
                y: max(0, box.minY - 6),
                width: max(40, bounds.width),
                height: box.height + 12
            )
            if !drawRect.intersects(rect) { continue }
            let bgPath = NSBezierPath(roundedRect: drawRect, xRadius: 4, yRadius: 4)
            quoteTintNSColor.setFill()
            bgPath.fill()

            let barRect = NSRect(x: 0, y: drawRect.minY, width: 3, height: drawRect.height)
            accentNSColor.withAlphaComponent(isDarkMode ? 0.65 : 0.50).setFill()
            barRect.fill()
        }

        // 2. Full-width horizontal rules (---)
        for range in dividerRanges where range.length > 0 && NSMaxRange(range) <= storageLen {
            let glyphRange = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { continue }
            let box = lm.boundingRect(forGlyphRange: glyphRange, in: tc)
            let y = floor(box.midY) + 0.5
            let lineRect = NSRect(x: 0, y: y, width: bounds.width, height: 1)
            if !lineRect.intersects(rect) { continue }
            dividerNSColor.withAlphaComponent(0.65).setFill()
            lineRect.fill()
        }

        // 3. H1 subtle bottom hairline
        for range in h1Ranges where range.length > 0 && NSMaxRange(range) <= storageLen {
            let glyphRange = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { continue }
            let box = lm.boundingRect(forGlyphRange: glyphRange, in: tc)
            let y = ceil(box.maxY + 5) + 0.5
            let lineRect = NSRect(x: 0, y: y, width: bounds.width, height: 1)
            if !lineRect.intersects(rect) { continue }
            dividerNSColor.withAlphaComponent(0.75).setFill()
            lineRect.fill()
        }

        // 4. Inline code: tight rounded pills hugging glyph height (not tall lineSpacing boxes)
        if !inlineCodeRanges.isEmpty {
            codePillNSColor.setFill()
            for range in inlineCodeRanges where range.length > 0 && NSMaxRange(range) <= storageLen {
                let glyphRange = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                guard glyphRange.length > 0 else { continue }
                let font = (textStorage?.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont) ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
                let naturalH = ceil(font.ascender - font.descender) + 2
                lm.enumerateEnclosingRects(forGlyphRange: glyphRange, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: tc) { enclosing, _ in
                    let h = min(enclosing.height, naturalH)
                    let y = enclosing.minY + max(0, (enclosing.height - h) * 0.15)
                    let pillRect = NSRect(
                        x: enclosing.minX - 2.5,
                        y: y - 0.5,
                        width: enclosing.width + 5,
                        height: h + 1
                    )
                    if pillRect.intersects(rect) {
                        NSBezierPath(roundedRect: pillRect, xRadius: 3.5, yRadius: 3.5).fill()
                    }
                }
            }
        }
    }

    override var acceptsFirstResponder: Bool { true }
}

struct SelectableMarkdownProseView: NSViewRepresentable {
    let attributedString: NSAttributedString
    let decorations: ProseDecoration
    let palette: ThemePalette
    let onOpenURL: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onOpenURL: onOpenURL)
    }

    func makeNSView(context: Context) -> ProseNSTextView {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(containerSize: NSSize(width: 680, height: CGFloat.greatestFiniteMagnitude))
        // Keep widthTracksTextView false so SwiftUI proposal width and container width never fight.
        container.widthTracksTextView = false
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)

        let tv = ProseNSTextView(frame: .zero, textContainer: container)
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.textContainerInset = .zero
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.delegate = context.coordinator
        tv.linkTextAttributes = [
            .foregroundColor: NSColor.wmpFromHex(palette.accent),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]
        tv.selectedTextAttributes = [
            .backgroundColor: NSColor.selectedTextBackgroundColor,
            .foregroundColor: NSColor.selectedTextColor
        ]
        applyContent(to: tv)
        return tv
    }

    func updateNSView(_ nsView: ProseNSTextView, context: Context) {
        context.coordinator.onOpenURL = onOpenURL
        nsView.linkTextAttributes = [
            .foregroundColor: NSColor.wmpFromHex(palette.accent),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]
        let paletteChanged = nsView.isDarkMode != palette.isDark
        let textChanged = !(nsView.textStorage?.isEqual(to: attributedString) ?? false)
        let decoChanged = nsView.quoteRanges != decorations.quoteRanges
            || nsView.dividerRanges != decorations.dividerRanges
            || nsView.h1Ranges != decorations.h1Ranges
            || nsView.inlineCodeRanges != decorations.inlineCodeRanges
        if paletteChanged || textChanged || decoChanged {
            applyContent(to: nsView)
            nsView.invalidateIntrinsicContentSize()
            nsView.needsDisplay = true
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ProseNSTextView, context: Context) -> CGSize? {
        // Always measure the incoming prop directly (never stale nsView.textStorage).
        let width = max(40, proposal.width ?? 680)
        let height = MarkdownProseLayoutEngine.measureHeight(
            attributed: attributedString,
            width: width,
            decorations: decorations
        )
        return CGSize(width: width, height: height)
    }

    private func applyContent(to tv: ProseNSTextView) {
        tv.isDarkMode = palette.isDark
        tv.accentNSColor = NSColor.wmpFromHex(palette.accent)
        tv.dividerNSColor = NSColor.wmpFromHex(palette.divider)
        tv.quoteTintNSColor = NSColor.wmpFromHex(palette.text).withAlphaComponent(palette.isDark ? 0.045 : 0.024)
        tv.codePillNSColor = palette.isDark
            ? NSColor(white: 1.0, alpha: 0.10)
            : NSColor(white: 0.0, alpha: 0.045)
        tv.quoteRanges = decorations.quoteRanges
        tv.dividerRanges = decorations.dividerRanges
        tv.h1Ranges = decorations.h1Ranges
        tv.inlineCodeRanges = decorations.inlineCodeRanges
        tv.textStorage?.setAttributedString(attributedString)
        if let tc = tv.textContainer {
            tv.layoutManager?.ensureLayout(for: tc)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onOpenURL: (URL) -> Void

        init(onOpenURL: @escaping (URL) -> Void) {
            self.onOpenURL = onOpenURL
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            if let url = link as? URL {
                onOpenURL(url)
                return true
            }
            if let str = link as? String, let url = URL(string: str) {
                onOpenURL(url)
                return true
            }
            return false
        }
    }
}
