import CoreGraphics
import Foundation
import WorkspaceManagerCore

enum DiagramLayoutTests {
    static func run() throws {
        // 1. Degenerate & invalid inputs
        let zero = ChineseTypography.planDiagramDisplay(naturalSize: .zero, containerWidth: 684, maxHeight: 620)
        expectEqual(zero.displaySize, .zero, "zero input yields zero display size")
        expect(!zero.canToggleActualSize, "zero input hides 1:1 toggle")

        let neg = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: -100, height: 200), containerWidth: 684, maxHeight: 620)
        expectEqual(neg.displaySize, .zero, "negative width yields zero display size")

        let nan = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: CGFloat.nan, height: 200), containerWidth: 684, maxHeight: 620)
        expectEqual(nan.displaySize, .zero, "NaN width yields zero display size")

        let inf = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: 400, height: CGFloat.infinity), containerWidth: 684, maxHeight: 620)
        expectEqual(inf.displaySize, .zero, "infinite height yields zero display size")

        let tinyContainer = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: 400, height: 200), containerWidth: 0, maxHeight: -10)
        expect(tinyContainer.displaySize.width <= 120 && tinyContainer.displaySize.height <= 120, "clamps degenerate container safely")
        print("  [PASS] diagram_degenerate_and_invalid_inputs")

        // 2. Small / compact diagrams never upscale
        for (name, size) in [("SMALL_LR", CGSize(width: 235, height: 77)),
                             ("COMPACT", CGSize(width: 400, height: 220)),
                             ("STAGE4_LR", CGSize(width: 651, height: 349))] {
            let plan = ChineseTypography.planDiagramDisplay(naturalSize: size, containerWidth: 684, maxHeight: 620)
            expectEqual(plan.displaySize, size, "\(name) preserves exact 1:1 natural size")
            expectEqual(plan.scale, 1.0, "\(name) is never upscaled")
            expect(!plan.canToggleActualSize, "\(name) hides 1:1 toggle")
        }
        print("  [PASS] diagram_small_never_upscaled")

        // 3. Exact boundary thresholds
        let exactW = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: 684, height: 300), containerWidth: 684, maxHeight: 620)
        expectEqual(exactW.displaySize, CGSize(width: 684, height: 300), "exact container width fits 1:1")
        expectEqual(exactW.scale, 1.0, "exact width scale == 1.0")

        let overW = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: 685, height: 300), containerWidth: 684, maxHeight: 620)
        expect(overW.displaySize.width == 684, "1px over width scales down cleanly")
        expect(overW.scale < 1.0, "1px over width has scale < 1.0")

        let exactH = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: 500, height: 620), containerWidth: 684, maxHeight: 620)
        expectEqual(exactH.displaySize, CGSize(width: 500, height: 620), "exact maxHeight fits 1:1")

        let overH = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: 500, height: 621), containerWidth: 684, maxHeight: 620)
        expect(overH.displaySize.height == 620, "1px over maxHeight clamps height strictly")

        expect(!ChineseTypography.shouldOfferActualSizeToggle(fitScale: 0.85), "0.85 threshold stays clean without toggle")
        expect(ChineseTypography.shouldOfferActualSizeToggle(fitScale: 0.849), "below 0.85 shows 1:1 toggle")
        print("  [PASS] diagram_boundary_thresholds")

        // 4. Real-world wide & ultra-wide strip scenarios
        let arqc = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: 1228, height: 248), containerWidth: 684, maxHeight: 620)
        expect(arqc.displaySize.width == 684, "ARQC fits card width completely")
        expect(arqc.displaySize.height >= 137 && arqc.displaySize.height <= 139, "ARQC keeps exact height without bloat")
        expect(arqc.canToggleActualSize, "ARQC offers 1:1 toggle")
        expectEqual(arqc.verticalPadding, 12, "medium height gets 12pt vertical padding")

        let dualStrip = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: 1501, height: 146), containerWidth: 684, maxHeight: 620)
        expect(dualStrip.displaySize.width == 684, "ultra-wide strip fits card width strictly")
        expect(dualStrip.displaySize.height == 66, "ultra-wide strip avoids giant white gap")
        expect(dualStrip.isUltraWide, "flags ultra-wide aspect ratio > 5.0")
        expectEqual(dualStrip.verticalPadding, 16, "ultra-wide strip gets balanced 16pt breathing room")
        expect(dualStrip.canToggleActualSize, "ultra-wide strip offers 1:1 toggle")
        print("  [PASS] diagram_wide_and_ultrawide_strips")

        // 5. Tall & skyscraper scenarios
        let f61 = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: 579, height: 1022), containerWidth: 684, maxHeight: 620)
        expect(f61.displaySize.height == 620, "F61 fits maxHeight strictly")
        expect(f61.displaySize.width == 351, "F61 preserves exact aspect ratio")
        expect(f61.canToggleActualSize, "F61 offers 1:1 toggle")
        expectEqual(f61.verticalPadding, 10, "tall diagram gets compact 10pt padding")

        let tcpTall = ChineseTypography.planDiagramDisplay(naturalSize: CGSize(width: 798, height: 1904), containerWidth: 684, maxHeight: 620)
        expect(tcpTall.displaySize.height == 620, "skyscraper diagram fits strictly without vertical clipping")
        expect(tcpTall.isUltraTall, "flags ultra-tall aspect ratio")
        expect(tcpTall.canToggleActualSize, "skyscraper diagram offers 1:1 scroll toggle")
        print("  [PASS] diagram_tall_and_skyscraper")

        // 6. Responsive width monotonicity (narrow pane -> normal -> wide reading mode)
        let sample = CGSize(width: 1200, height: 700)
        let widths: [CGFloat] = [320, 520, 684, 960, 1300]
        var prevW: CGFloat = 0
        for cw in widths {
            let p = ChineseTypography.planDiagramDisplay(naturalSize: sample, containerWidth: cw, maxHeight: 620)
            expect(p.displaySize.width >= prevW, "display width increases monotonically with container width")
            expect(p.displaySize.width <= cw && p.displaySize.height <= 620, "strictly bounded at width \(cw)")
            prevW = p.displaySize.width
        }
        print("  [PASS] diagram_responsive_monotonicity")

        // 7. 1:1 scroll viewport sizing
        expectEqual(ChineseTypography.actualDiagramViewportHeight(naturalHeight: 146, maxHeight: 620), 162, "small 1:1 viewport wraps content")
        expectEqual(ChineseTypography.actualDiagramViewportHeight(naturalHeight: 40, maxHeight: 620), 100, "tiny 1:1 viewport has sensible floor")
        expectEqual(ChineseTypography.actualDiagramViewportHeight(naturalHeight: 1904, maxHeight: 620), 620, "huge 1:1 viewport caps at maxHeight")
        print("  [PASS] diagram_actual_viewport_height")

        // 8. Snapshot point width prevents 4x Retina bitmap bloat
        let snap1x = ChineseTypography.snapshotPointWidth(rectWidth: 651, rectHeight: 349, backingScale: 1.0, targetPixelScale: 2.0)
        expectEqual(snap1x, 1302, "1x backing doubles point width for exact 2x pixels")

        let snap2x = ChineseTypography.snapshotPointWidth(rectWidth: 651, rectHeight: 349, backingScale: 2.0, targetPixelScale: 2.0)
        expectEqual(snap2x, 651, "2x backing keeps 1x point width for exact 2x pixels (not 4x)")

        let snapHuge = ChineseTypography.snapshotPointWidth(rectWidth: 795, rectHeight: 1885, backingScale: 2.0, targetPixelScale: 2.0, maxPixelDimension: 3200)
        let producedLongest = snapHuge * 2.0 * (1885.0 / 795.0)
        expect(producedLongest <= 3201.0, "huge diagram snapshot caps pixel dimension at 3200")
        print("  [PASS] diagram_snapshot_pixel_scale")

        // 9. Placeholder height estimator bounds
        expectEqual(ChineseTypography.estimateDiagramPlaceholderHeight(for: "flowchart LR\nA-->B"), 140, "LR flowchart gets compact placeholder")
        expectEqual(ChineseTypography.estimateDiagramPlaceholderHeight(for: "graph LR\nA-->B"), 140, "graph LR gets compact placeholder")
        expect(ChineseTypography.estimateDiagramPlaceholderHeight(for: "flowchart TD\nA-->B") >= 160, "short TD respects floor")
        let hugeCode = (0..<200).map { "N\($0) --> N\($0 + 1)" }.joined(separator: "\n")
        expectEqual(ChineseTypography.estimateDiagramPlaceholderHeight(for: hugeCode), 420, "huge TD caps placeholder cleanly")
        print("  [PASS] diagram_placeholder_height")

        // 10. Exhaustive property matrix across all 19 real-world geometries + synthetic aspect grid
        let realGeometries: [CGSize] = [
            CGSize(width: 848, height: 377),
            CGSize(width: 1329, height: 146),
            CGSize(width: 579, height: 1022),
            CGSize(width: 988, height: 905),
            CGSize(width: 872, height: 741),
            CGSize(width: 380, height: 617),
            CGSize(width: 380, height: 731),
            CGSize(width: 663, height: 582),
            CGSize(width: 1119, height: 100),
            CGSize(width: 1501, height: 146),
            CGSize(width: 1047, height: 100),
            CGSize(width: 1504, height: 921),
            CGSize(width: 651, height: 349),
            CGSize(width: 1228, height: 248),
            CGSize(width: 795, height: 1885),
            CGSize(width: 1039, height: 100),
            CGSize(width: 1102, height: 140),
            CGSize(width: 508, height: 1591),
            CGSize(width: 235, height: 77)
        ]
        let ws: [CGFloat] = [120, 280, 520, 684, 960, 1480]
        let hs: [CGFloat] = [60, 140, 320, 620, 1100, 2200]
        var allCases = realGeometries
        for w in ws {
            for h in hs { allCases.append(CGSize(width: w, height: h)) }
        }
        for cw in [CGFloat(280), 480, 684, 1024] {
            for g in allCases {
                let p = ChineseTypography.planDiagramDisplay(naturalSize: g, containerWidth: cw, maxHeight: 620)
                expect(p.displaySize.width >= 1 && p.displaySize.width <= cw, "width invariant failed for \(g) in \(cw)")
                expect(p.displaySize.height >= 1 && p.displaySize.height <= 620, "height invariant failed for \(g) in \(cw)")
                expect(p.displaySize.width <= g.width && p.displaySize.height <= g.height, "never upscale invariant failed for \(g)")
                expect(p.scale > 0 && p.scale <= 1.0 && p.scale.isFinite, "scale invariant failed for \(g)")
                let natAR = g.width / g.height
                let dispAR = p.displaySize.width / p.displaySize.height
                let relErr = abs(dispAR - natAR) / natAR
                expect(relErr < 0.04, "aspect ratio drift \(relErr) too high for \(g) in \(cw) -> \(p.displaySize)")
            }
        }
        print("  [PASS] diagram_exhaustive_invariants (\(allCases.count * 4) cases)")

        // 11. Streaming render gate & completion transition policy
        expect(!ChineseTypography.shouldAttemptMermaidRender(code: "", isStreaming: false), "empty mermaid code never renders")
        expect(!ChineseTypography.shouldAttemptMermaidRender(code: "   \n  ", isStreaming: false), "whitespace-only mermaid code never renders")
        expect(!ChineseTypography.shouldAttemptMermaidRender(code: "xychart-beta\n  title \"hi\"", isStreaming: true), "streaming message defers mermaid renders until completion")
        expect(ChineseTypography.shouldAttemptMermaidRender(code: "flowchart TD\n  A-->B", isStreaming: false), "completed message renders mermaid diagram")
        expect(ChineseTypography.shouldRetryMermaidOnTransition(wasStreaming: true, isStreaming: false, hasImage: false), "retries mermaid once streaming ends without cached image")
        expect(!ChineseTypography.shouldRetryMermaidOnTransition(wasStreaming: true, isStreaming: false, hasImage: true), "skips retry if image already cached when streaming ends")
        expect(!ChineseTypography.shouldRetryMermaidOnTransition(wasStreaming: false, isStreaming: false, hasImage: false), "no spurious transition retry when not streaming")
        expect(!ChineseTypography.shouldRetryMermaidOnTransition(wasStreaming: false, isStreaming: true, hasImage: false), "no retry when entering streaming")
        print("  [PASS] diagram_streaming_render_policy")
    }
}
