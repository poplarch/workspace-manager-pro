import CoreGraphics
import Foundation

/// Pure typography rules for Chinese & CJK-Latin mixed Markdown rendering.
public enum ChineseTypography {
    /// Returns true if the text contains Han ideographs, Kana, Hangul, or CJK punctuation.
    public static func containsCJK(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) ||      // CJK Unified Ideographs
               (0x3400...0x4DBF).contains(v) ||      // CJK Extension A
               (0x3000...0x303F).contains(v) ||      // CJK Symbols and Punctuation
               (0x3040...0x30FF).contains(v) ||      // Hiragana & Katakana
               (0xAC00...0xD7AF).contains(v) ||      // Hangul Syllables
               (0xFF00...0xFFEF).contains(v) {       // Fullwidth Forms
                return true
            }
        }
        return false
    }

    /// PingFang SC has no true italic face; synthetic oblique blurs strokes and hurts legibility.
    /// Apply italic only to non-CJK runs (e.g., pure Latin emphasis).
    public static func shouldApplyItalic(to text: String, requestedItalic: Bool) -> Bool {
        requestedItalic && !containsCJK(text)
    }

    /// Visual line spacing tuned for ~1.7x–1.75x reading rhythm on macOS PingFang SC.
    public static func lineSpacing(for fontSize: CGFloat) -> CGFloat {
        let clamped = max(11, fontSize)
        return (clamped * 0.52).rounded()
    }

    /// Subtle letter-spacing for Chinese body text so dense ideographs breathe comfortably.
    public static func tracking(for fontSize: CGFloat) -> CGFloat {
        fontSize >= 13 ? 0.25 : 0.15
    }

    /// Top-heavy heading spacing following Gestalt proximity ("上大下小").
    public static func headingSpacing(level: Int, isFirstBlock: Bool) -> (top: CGFloat, bottom: CGFloat) {
        let bottom: CGFloat
        let baseTop: CGFloat
        switch level {
        case 1:
            baseTop = 24
            bottom = 4
        case 2:
            baseTop = 22
            bottom = 3
        case 3:
            baseTop = 15
            bottom = 2
        default:
            baseTop = 10
            bottom = 0
        }
        return (isFirstBlock ? 0 : baseTop, bottom)
    }

    /// Calm block-level vertical gap for long-form reading.
    public static let blockSpacing: CGFloat = 12

    /// Comfortable gap between consecutive list items so dense bullet walls breathe.
    public static let listItemSpacing: CGFloat = 8

    /// Slightly scaled-down inline code font size so monospace spans sit optically level with CJK body text.
    public static func inlineCodeFontSize(for bodySize: CGFloat) -> CGFloat {
        max(11, (bodySize * 0.88).rounded())
    }

    /// Comfortable reading measure in points for ~36–42 Chinese characters per line.
    public static let comfortableReadingWidth: CGFloat = 740

    /// Returns true when a list marker is numeric (e.g. "1.", "12.").
    public static func isOrderedMarker(_ marker: String) -> Bool {
        guard marker.hasSuffix("."), marker.count >= 2 else { return false }
        return marker.dropLast().allSatisfy { $0.isNumber }
    }

    /// Computes horizontal column width for list markers so wrapped lines stay strictly aligned.
    public static func markerColumnWidth(for marker: String, fontSize: CGFloat) -> CGFloat {
        if isOrderedMarker(marker) {
            return max(22, CGFloat(marker.count) * (fontSize * 0.58) + 4)
        }
        return 14
    }

    /// Adjusts table column width weights to give long prose columns more breathing room.
    public static func tableColumnWidth(
        preferredWidth: CGFloat,
        isLongTextColumn: Bool,
        minWidth: CGFloat = 88
    ) -> CGFloat {
        let maxW: CGFloat = isLongTextColumn ? 420 : 280
        return min(maxW, max(minWidth, preferredWidth))
    }

    /// Complete, deterministic display plan for a Markdown table with optional 1:1 natural width toggle.
    public struct TableDisplayPlan: Equatable {
        public let columnWidths: [CGFloat]
        public let usesHorizontalScroll: Bool
        public let canToggleActualWidth: Bool
        public let cellHorizontalPadding: CGFloat
    }

    /// Computes table column widths defaulting to adaptive page-fit (no horizontal drag),
    /// offering a 1:1 natural-width scroll toggle whenever fitting noticeably compresses columns.
    public static func planTableDisplay(
        preferredWidths: [CGFloat],
        containerWidth: CGFloat,
        forceActualWidth: Bool
    ) -> TableDisplayPlan {
        guard !preferredWidths.isEmpty else {
            return TableDisplayPlan(
                columnWidths: [],
                usesHorizontalScroll: false,
                canToggleActualWidth: false,
                cellHorizontalPadding: 14
            )
        }
        let safeContainer = max(240, containerWidth.isFinite ? containerWidth : 684)
        let naturalTotal = preferredWidths.reduce(0, +)
        let overflows = naturalTotal > safeContainer + 8

        let minReadable: CGFloat = preferredWidths.count >= 5
            ? min(56, floor(safeContainer / CGFloat(preferredWidths.count)))
            : min(84, floor(safeContainer / CGFloat(preferredWidths.count)))

        let fitted: [CGFloat]
        if overflows {
            let overflow = naturalTotal - safeContainer
            let slack = preferredWidths.map { max(0, $0 - minReadable) }
            let totalSlack = slack.reduce(0, +)
            if totalSlack > 0 {
                fitted = zip(preferredWidths, slack).map { width, colSlack in
                    let cut = overflow * (colSlack / totalSlack)
                    return max(minReadable, floor(width - cut))
                }
            } else {
                let equal = floor(safeContainer / CGFloat(preferredWidths.count))
                fitted = preferredWidths.map { _ in max(1, equal) }
            }
        } else {
            fitted = preferredWidths
        }

        let fitScale = naturalTotal > 0 ? min(1.0, safeContainer / naturalTotal) : 1.0
        let minFitted = fitted.min() ?? 999
        let canToggle = overflows && (fitScale < 0.92 || (preferredWidths.count >= 5 && minFitted < 104))

        if forceActualWidth && canToggle {
            return TableDisplayPlan(
                columnWidths: preferredWidths,
                usesHorizontalScroll: true,
                canToggleActualWidth: true,
                cellHorizontalPadding: 14
            )
        }
        let compactPad: CGFloat = (overflows || preferredWidths.count >= 5) ? 10 : 14
        return TableDisplayPlan(
            columnWidths: fitted,
            usesHorizontalScroll: false,
            canToggleActualWidth: canToggle,
            cellHorizontalPadding: compactPad
        )
    }

    /// Proportionally fits table columns inside `containerWidth` so 2–4 column tables never clip horizontally.
    public static func fittedTableColumnWidths(
        preferredWidths: [CGFloat],
        containerWidth: CGFloat,
        allowHorizontalScroll: Bool
    ) -> [CGFloat] {
        guard !preferredWidths.isEmpty else { return [] }
        if allowHorizontalScroll { return preferredWidths }
        let total = preferredWidths.reduce(0, +)
        guard containerWidth > 0, total > containerWidth else { return preferredWidths }

        let minReadable: CGFloat = min(84, floor(containerWidth / CGFloat(preferredWidths.count)))
        let overflow = total - containerWidth
        let slack = preferredWidths.map { max(0, $0 - minReadable) }
        let totalSlack = slack.reduce(0, +)
        guard totalSlack > 0 else {
            let equal = floor(containerWidth / CGFloat(preferredWidths.count))
            return preferredWidths.map { _ in equal }
        }
        return zip(preferredWidths, slack).map { width, colSlack in
            let cut = overflow * (colSlack / totalSlack)
            return max(minReadable, floor(width - cut))
        }
    }

    /// Complete, deterministic display plan for an inline diagram card.
    public struct DiagramDisplayPlan: Equatable {
        public let displaySize: CGSize
        public let naturalSize: CGSize
        public let scale: CGFloat
        public let verticalPadding: CGFloat
        public let canToggleActualSize: Bool
        public let isUltraWide: Bool
        public let isUltraTall: Bool
    }

    /// Computes crisp, unclipped inline display sizing for Mermaid / diagram cards.
    /// Fits the entire diagram strictly inside `(maxWidth, maxHeight)` preserving aspect ratio and never upscaling.
    public static func fittedDiagramSize(
        naturalSize: CGSize,
        maxWidth: CGFloat,
        maxHeight: CGFloat
    ) -> (size: CGSize, scale: CGFloat) {
        let plan = planDiagramDisplay(
            naturalSize: naturalSize,
            containerWidth: maxWidth,
            maxHeight: maxHeight
        )
        return (plan.displaySize, plan.scale)
    }

    /// Builds a deterministic, strictly bounded display plan for any diagram geometry.
    public static func planDiagramDisplay(
        naturalSize: CGSize,
        containerWidth: CGFloat,
        maxHeight: CGFloat
    ) -> DiagramDisplayPlan {
        let nw = naturalSize.width
        let nh = naturalSize.height
        guard nw.isFinite, nh.isFinite, nw > 0, nh > 0 else {
            return DiagramDisplayPlan(
                displaySize: .zero,
                naturalSize: .zero,
                scale: 1.0,
                verticalPadding: 12,
                canToggleActualSize: false,
                isUltraWide: false,
                isUltraTall: false
            )
        }
        let safeMaxW = max(120, containerWidth.isFinite ? containerWidth : 684)
        let safeMaxH = max(120, maxHeight.isFinite ? maxHeight : 620)
        let rawScale = min(1.0, min(safeMaxW / nw, safeMaxH / nh))
        // Floor dimensions so strict invariants displayW <= maxWidth and displayH <= maxHeight always hold.
        let dispW = max(1, min(safeMaxW, floor(nw * rawScale)))
        let dispH = max(1, min(safeMaxH, floor(nh * rawScale)))
        let ratio = nw / nh
        let isUltraWide = ratio > 5.0
        let isUltraTall = ratio < 0.45
        let vPad: CGFloat
        if dispH < 90 {
            vPad = 16
        } else if dispH < 240 {
            vPad = 12
        } else {
            vPad = 10
        }
        return DiagramDisplayPlan(
            displaySize: CGSize(width: dispW, height: dispH),
            naturalSize: CGSize(width: nw, height: nh),
            scale: rawScale,
            verticalPadding: vPad,
            canToggleActualSize: shouldOfferActualSizeToggle(fitScale: rawScale),
            isUltraWide: isUltraWide,
            isUltraTall: isUltraTall
        )
    }

    /// Computes viewport height for 1:1 scrollable diagram inspection.
    public static func actualDiagramViewportHeight(
        naturalHeight: CGFloat,
        maxHeight: CGFloat,
        padding: CGFloat = 16
    ) -> CGFloat {
        guard naturalHeight.isFinite, naturalHeight > 0 else { return 120 }
        let safeMaxH = max(120, maxHeight.isFinite ? maxHeight : 620)
        return min(safeMaxH, max(100, ceil(naturalHeight + padding)))
    }

    /// Computes WKSnapshotConfiguration.snapshotWidth (in logical points!) to obtain crisp exact-Retina pixels
    /// without accidentally producing 4x oversized bitmaps on 2x displays.
    public static func snapshotPointWidth(
        rectWidth: CGFloat,
        rectHeight: CGFloat,
        backingScale: CGFloat,
        targetPixelScale: CGFloat = 2.0,
        maxPixelDimension: CGFloat = 3200
    ) -> CGFloat {
        guard rectWidth.isFinite, rectHeight.isFinite, rectWidth > 0, rectHeight > 0 else { return 1 }
        let safeBacking = max(1.0, backingScale.isFinite ? backingScale : 1.0)
        let longest = max(rectWidth, rectHeight)
        let effectivePixelScale = min(targetPixelScale, max(1.0, maxPixelDimension / longest))
        return max(1, rectWidth * (effectivePixelScale / safeBacking))
    }

    /// Returns true when inline fit scales a diagram down enough that offering a 1:1 scroll toggle helps.
    public static func shouldOfferActualSizeToggle(fitScale: CGFloat) -> Bool {
        fitScale < 0.85
    }

    /// Deterministic placeholder height for Mermaid cards before the first snapshot completes.
    public static func estimateDiagramPlaceholderHeight(for code: String) -> CGFloat {
        let lower = code.lowercased()
        let lines = code.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if lower.contains("flowchart lr") || lower.contains("graph lr") {
            return 140
        }
        return max(160, min(420, CGFloat(lines.count) * 18 + 60))
    }

    /// Defers Mermaid WebKit renders until streaming finishes to avoid partial-syntax floods and stale DOM nodes.
    public static func shouldAttemptMermaidRender(code: String, isStreaming: Bool) -> Bool {
        guard !isStreaming else { return false }
        return !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Triggers a single final Mermaid render when a message finishes streaming and has no cached image yet.
    public static func shouldRetryMermaidOnTransition(
        wasStreaming: Bool,
        isStreaming: Bool,
        hasImage: Bool
    ) -> Bool {
        wasStreaming && !isStreaming && !hasImage
    }
}
