import CoreGraphics
import Foundation
import WorkspaceManagerCore

enum WindowGeometryPolicyTests {
    static func run() throws {
        let laptop = CGRect(x: 0, y: 38, width: 1512, height: 910)

        // 1. Corrupted / missing saved frames fall back cleanly to centered 1180x740
        let missing = WindowGeometryPolicy.resolvedLaunchFrame(saved: nil, visibleScreenFrame: laptop)
        expectEqual(missing.size, CGSize(width: 1180, height: 740), "nil saved frame uses default size")
        expect(abs(missing.midX - laptop.midX) <= 1, "default frame horizontally centered")
        expect(abs(missing.midY - laptop.midY) <= 1, "default frame vertically centered")

        // Exact regression test for the real bug seen in workspace_manager_config.ini (900x458)
        let corruptedShort = SavedWindowFrame(x: 0, y: 490, width: 900, height: 458)
        let recovered = WindowGeometryPolicy.resolvedLaunchFrame(saved: corruptedShort, visibleScreenFrame: laptop)
        expectEqual(recovered.size, CGSize(width: 1180, height: 740), "corrupted 900x458 falls back to 1180x740")
        expect(abs(recovered.midX - laptop.midX) <= 1, "recovered frame centered horizontally")

        let nanFrame = SavedWindowFrame(x: .nan, y: 100, width: .infinity, height: 700)
        let recoveredNaN = WindowGeometryPolicy.resolvedLaunchFrame(saved: nanFrame, visibleScreenFrame: laptop)
        expectEqual(recoveredNaN.size, CGSize(width: 1180, height: 740), "non-finite frame falls back cleanly")
        print("  [PASS] window_corrupted_and_default_fallback")

        // 2. Valid saved size + position restored verbatim
        let saved = SavedWindowFrame(x: 180, y: 120, width: 1240, height: 780)
        let restored = WindowGeometryPolicy.resolvedLaunchFrame(saved: saved, visibleScreenFrame: laptop)
        expectEqual(restored, CGRect(x: 180, y: 120, width: 1240, height: 780), "valid saved frame restores exact size and origin")
        print("  [PASS] window_exact_size_and_position_restore")

        // 3. Valid saved size without origin centers with remembered size
        let sizeOnly = SavedWindowFrame(x: nil, y: nil, width: 1280, height: 800)
        let restoredSizeOnly = WindowGeometryPolicy.resolvedLaunchFrame(saved: sizeOnly, visibleScreenFrame: laptop)
        expectEqual(restoredSizeOnly.size, CGSize(width: 1280, height: 800), "size-only keeps remembered dimensions")
        expect(abs(restoredSizeOnly.midX - laptop.midX) <= 1, "size-only centers horizontally")
        print("  [PASS] window_size_only_centers")

        // 4. External monitor disconnect / smaller screen clamping
        let offRight = SavedWindowFrame(x: 2400, y: 200, width: 1200, height: 760)
        let clampedRight = WindowGeometryPolicy.resolvedLaunchFrame(saved: offRight, visibleScreenFrame: laptop)
        expect(clampedRight.maxX <= laptop.maxX, "off-screen right origin clamped inside laptop")
        expect(clampedRight.minX >= laptop.minX, "clamped origin stays >= minX")

        let huge = SavedWindowFrame(x: -50, y: -100, width: 2560, height: 1440)
        let clampedHuge = WindowGeometryPolicy.resolvedLaunchFrame(saved: huge, visibleScreenFrame: laptop)
        expectEqual(clampedHuge.size, laptop.size, "oversized frame clamps to visible screen size")
        expectEqual(clampedHuge.origin, laptop.origin, "negative origin clamps to visible screen origin")
        print("  [PASS] window_screen_bounds_clamping")

        // 5. Persistence guards (blocks transient startup/hidden/collapsed writes)
        expect(!WindowGeometryPolicy.shouldPersist(frame: CGRect(x: 0, y: 490, width: 900, height: 458), isVisible: true, isConfiguring: false), "rejects undersized frame")
        expect(!WindowGeometryPolicy.shouldPersist(frame: CGRect(x: 100, y: 100, width: 1200, height: 760), isVisible: false, isConfiguring: false), "rejects hidden window frame")
        expect(!WindowGeometryPolicy.shouldPersist(frame: CGRect(x: 100, y: 100, width: 1200, height: 760), isVisible: true, isConfiguring: true), "rejects frame during startup configuration")
        expect(!WindowGeometryPolicy.shouldPersist(frame: CGRect(x: CGFloat.nan, y: 100, width: 1200, height: 760), isVisible: true, isConfiguring: false), "rejects NaN frame")
        expect(WindowGeometryPolicy.shouldPersist(frame: CGRect(x: 100, y: 100, width: 1200, height: 760), isVisible: true, isConfiguring: false), "persists genuine user geometry")
        print("  [PASS] window_persist_guards")

        // 6. Encode / decode round-trip
        let orig = CGRect(x: 145, y: 92, width: 1300, height: 810)
        let encoded = WindowGeometryPolicy.encodeFrame(orig)
        let decoded = WindowGeometryPolicy.decodeFrame(encoded)
        expectEqual(decoded, SavedWindowFrame(x: 145, y: 92, width: 1300, height: 810), "round-trips exact frame string")
        expectEqual(WindowGeometryPolicy.decodeFrame("bad-data"), nil, "malformed string returns nil")
        expectEqual(WindowGeometryPolicy.decodeFrame("1,2,3"), nil, "short tuple returns nil")
        expectEqual(WindowGeometryPolicy.decodeFrame(nil), nil, "nil string returns nil")
        print("  [PASS] window_encode_decode")

        // 7. Maximize detection tolerance
        expect(WindowGeometryPolicy.isMaximized(frame: laptop, visibleScreenFrame: laptop), "exact visible frame is maximized")
        expect(WindowGeometryPolicy.isMaximized(frame: laptop.insetBy(dx: 2, dy: 2), visibleScreenFrame: laptop), "within 4pt tolerance counts as maximized")
        expect(!WindowGeometryPolicy.isMaximized(frame: CGRect(x: 100, y: 100, width: 1180, height: 740), visibleScreenFrame: laptop), "normal window is not maximized")
        print("  [PASS] window_maximize_detection")
    }
}
