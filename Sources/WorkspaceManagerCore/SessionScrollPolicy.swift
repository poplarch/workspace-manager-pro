import CoreGraphics
import Foundation

/// In-memory scroll position remembered for a chat session during the current app process lifetime.
public struct SessionScrollPosition: Equatable, Sendable {
    public var y: CGFloat
    public var atBottom: Bool

    public init(y: CGFloat, atBottom: Bool) {
        self.y = max(0, y.isFinite ? y : 0)
        self.atBottom = atBottom
    }
}

/// Deterministic action when entering or switching to an AI chat session.
public enum SessionScrollRestoreAction: Equatable, Sendable {
    case scrollToBottom
    case scrollToOffset(CGFloat)
}

/// Pure scroll restoration policy for AI chat sessions:
/// - First entry after launch/restart (no saved position) always lands at the bottom.
/// - Returning to a session during the same app run restores its exact remembered position.
public enum SessionScrollPolicy {
    public static func restoreAction(for saved: SessionScrollPosition?) -> SessionScrollRestoreAction {
        guard let saved else { return .scrollToBottom }
        if saved.atBottom { return .scrollToBottom }
        return .scrollToOffset(max(0, saved.y.isFinite ? saved.y : 0))
    }

    public static func clampedOffset(
        targetY: CGFloat,
        documentHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> CGFloat {
        let safeDoc = documentHeight.isFinite ? documentHeight : 0
        let safeViewport = viewportHeight.isFinite ? viewportHeight : 0
        let maxY = max(0, safeDoc - safeViewport)
        let safeTarget = targetY.isFinite ? targetY : 0
        return min(maxY, max(0, safeTarget))
    }

    public static func isAtBottom(
        y: CGFloat,
        documentHeight: CGFloat,
        viewportHeight: CGFloat,
        tolerance: CGFloat = 24
    ) -> Bool {
        let safeDoc = documentHeight.isFinite ? documentHeight : 0
        let safeViewport = viewportHeight.isFinite ? viewportHeight : 0
        let safeY = y.isFinite ? y : 0
        let maxY = max(0, safeDoc - safeViewport)
        return (maxY - safeY) <= max(0, tolerance)
    }

    public static func shouldRecordScroll(
        isRestoring: Bool,
        hasPendingRestore: Bool,
        matchesActiveScrollView: Bool
    ) -> Bool {
        matchesActiveScrollView && !isRestoring && !hasPendingRestore
    }
}
