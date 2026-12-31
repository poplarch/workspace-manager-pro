import CoreGraphics
import Foundation
import WorkspaceManagerCore

enum SessionScrollPolicyTests {
    static func run() throws {
        // 1. First entry after launch / restart always anchors to bottom
        expectEqual(
            SessionScrollPolicy.restoreAction(for: nil),
            .scrollToBottom,
            "missing scroll memory defaults to bottom"
        )
        expectEqual(
            SessionScrollPolicy.restoreAction(for: SessionScrollPosition(y: 420, atBottom: true)),
            .scrollToBottom,
            "saved atBottom session still anchors to bottom"
        )
        expectEqual(
            SessionScrollPolicy.restoreAction(for: SessionScrollPosition(y: 420, atBottom: false)),
            .scrollToOffset(420),
            "saved mid-session offset restores exact position"
        )
        expectEqual(
            SessionScrollPolicy.restoreAction(for: SessionScrollPosition(y: 0, atBottom: false)),
            .scrollToOffset(0),
            "explicitly scrolled-to-top session is remembered during app run"
        )
        print("  [PASS] scroll_restore_action_policy")

        // 2. Degenerate & invalid values sanitized safely
        let neg = SessionScrollPosition(y: -150, atBottom: false)
        expectEqual(neg.y, 0, "negative y clamped to 0")
        let nan = SessionScrollPosition(y: .nan, atBottom: false)
        expectEqual(nan.y, 0, "NaN y sanitized to 0")
        let inf = SessionScrollPosition(y: .infinity, atBottom: false)
        expectEqual(inf.y, 0, "Inf y sanitized to 0")

        expectEqual(
            SessionScrollPolicy.clampedOffset(targetY: 900, documentHeight: 500, viewportHeight: 700),
            0,
            "short document clamps to 0"
        )
        expectEqual(
            SessionScrollPolicy.clampedOffset(targetY: 900, documentHeight: 1500, viewportHeight: 700),
            800,
            "overflow offset clamps to maxY"
        )
        expectEqual(
            SessionScrollPolicy.clampedOffset(targetY: 420, documentHeight: 1500, viewportHeight: 700),
            420,
            "in-bounds offset stays exact"
        )
        expectEqual(
            SessionScrollPolicy.clampedOffset(targetY: .nan, documentHeight: 1500, viewportHeight: 700),
            0,
            "NaN target clamps safely to 0"
        )
        print("  [PASS] scroll_clamp_and_sanitization")

        // 3. Bottom tolerance boundary checks
        expect(SessionScrollPolicy.isAtBottom(y: 776, documentHeight: 1500, viewportHeight: 700), "within 24pt counts as bottom")
        expect(!SessionScrollPolicy.isAtBottom(y: 775, documentHeight: 1500, viewportHeight: 700), "25pt above bottom is not bottom")
        expect(SessionScrollPolicy.isAtBottom(y: 0, documentHeight: 400, viewportHeight: 700), "short doc counts as bottom")
        print("  [PASS] scroll_bottom_tolerance")

        // 4. Write-guard prevents stale/mount events from overwriting remembered offsets
        expect(
            !SessionScrollPolicy.shouldRecordScroll(isRestoring: true, hasPendingRestore: false, matchesActiveScrollView: true),
            "blocks recording while restoring"
        )
        expect(
            !SessionScrollPolicy.shouldRecordScroll(isRestoring: false, hasPendingRestore: true, matchesActiveScrollView: true),
            "blocks recording while pending restore active"
        )
        expect(
            !SessionScrollPolicy.shouldRecordScroll(isRestoring: false, hasPendingRestore: false, matchesActiveScrollView: false),
            "blocks recording from stale detached scroll view"
        )
        expect(
            SessionScrollPolicy.shouldRecordScroll(isRestoring: false, hasPendingRestore: false, matchesActiveScrollView: true),
            "allows recording genuine user scroll on active scroll view"
        )
        print("  [PASS] scroll_record_guards")

        // 5. End-to-end session switch + restart simulation
        var memory: [UUID: SessionScrollPosition] = [:]
        let sessionA = UUID()
        let sessionB = UUID()

        // First launch: both open at bottom
        expectEqual(SessionScrollPolicy.restoreAction(for: memory[sessionA]), .scrollToBottom, "A opens at bottom on launch")
        // User scrolls A to mid-page
        memory[sessionA] = SessionScrollPosition(y: 640, atBottom: false)
        // User switches to B (first visit after launch -> bottom)
        expectEqual(SessionScrollPolicy.restoreAction(for: memory[sessionB]), .scrollToBottom, "B opens at bottom on first visit")
        memory[sessionB] = SessionScrollPosition(y: 1200, atBottom: true)
        // User switches back to A -> exact remembered offset
        expectEqual(SessionScrollPolicy.restoreAction(for: memory[sessionA]), .scrollToOffset(640), "A restores remembered offset")
        // User switches back to B -> bottom
        expectEqual(SessionScrollPolicy.restoreAction(for: memory[sessionB]), .scrollToBottom, "B stays anchored to bottom")
        // Simulate app restart (in-memory dict cleared) -> both open at bottom again
        memory.removeAll()
        expectEqual(SessionScrollPolicy.restoreAction(for: memory[sessionA]), .scrollToBottom, "A resets to bottom after restart")
        expectEqual(SessionScrollPolicy.restoreAction(for: memory[sessionB]), .scrollToBottom, "B resets to bottom after restart")
        print("  [PASS] scroll_switch_and_restart_lifecycle")

        // 6. Sliding bottom-anchor grace handles cold-start multi-diagram waves up to hard cap
        expectEqual(SessionScrollPolicy.nextRestoreExpiryDelay(elapsed: 0.0, isBottomAnchor: true), 1.8, "initial bottom grace covers slow first render")
        expectEqual(SessionScrollPolicy.nextRestoreExpiryDelay(elapsed: 1.5, isBottomAnchor: true), 1.8, "late diagram at 1.5s extends idle grace")
        let nearCap = SessionScrollPolicy.nextRestoreExpiryDelay(elapsed: 5.2, isBottomAnchor: true) ?? -1
        expect(abs(nearCap - 0.8) < 0.001, "clamps grace to remaining hard cap (got \(nearCap))")
        expectEqual(SessionScrollPolicy.nextRestoreExpiryDelay(elapsed: 6.0, isBottomAnchor: true), nil, "expires cleanly at 6.0s hard cap")
        expectEqual(SessionScrollPolicy.nextRestoreExpiryDelay(elapsed: 0.0, isBottomAnchor: false), 0.9, "offset restore uses tighter grace")
        expectEqual(SessionScrollPolicy.nextRestoreExpiryDelay(elapsed: 2.5, isBottomAnchor: false), nil, "offset restore expires at 2.5s cap")
        print("  [PASS] scroll_sliding_bottom_anchor_grace")
    }
}
