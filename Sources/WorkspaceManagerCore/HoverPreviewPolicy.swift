import CoreGraphics
import Foundation

/// Pure hover-preview timing, eligibility, and positioning policy.
/// Single source of truth modeled after snappy sidebar preview cards (Antigravity / Linear):
/// - App-wide system tooltips (`NSInitialToolTipDelay`) drop from ~1200ms to 350ms.
/// - First hover on a sidebar row waits 280ms so passing the pointer does not flash.
/// - Gliding directly between sibling rows within 450ms drops to 40ms (near-instant).
/// - Leaving a row grants a 90ms grace window to bridge narrow inter-row gaps smoothly.
public enum HoverPreviewPolicy {
    public static let toolTipDelayMs: Int = 350
    public static let coldShowDelay: TimeInterval = 0.28
    public static let warmShowDelay: TimeInterval = 0.04
    public static let warmWindow: TimeInterval = 0.45
    public static let hideGraceDelay: TimeInterval = 0.09
    public static let cardWidth: CGFloat = 256
    public static let sidebarGap: CGFloat = 10

    public static func showDelay(
        now: TimeInterval,
        lastHiddenAt: TimeInterval?,
        isCardVisible: Bool
    ) -> TimeInterval {
        if isCardVisible {
            return warmShowDelay
        }
        if let lastHiddenAt, now - lastHiddenAt >= 0, now - lastHiddenAt <= warmWindow {
            return warmShowDelay
        }
        return coldShowDelay
    }

    public static func shouldShow(
        isHovering: Bool,
        isWindowActive: Bool,
        isEditingOrDragging: Bool,
        hasModalSheet: Bool
    ) -> Bool {
        isHovering && isWindowActive && !isEditingOrDragging && !hasModalSheet
    }

    /// Ground-truth containment check used both right before showing a hover card and by
    /// the lightweight visible-only watchdog so missed AppKit `mouseExited` events
    /// (e.g. fast pointer sweep, WKWebView, window edge, app switch) can never leave a stuck card.
    public static func shouldRemainVisible(
        pointerLocation: CGPoint,
        rowFrameInScreen: CGRect,
        isWindowActive: Bool,
        hasModalSheet: Bool,
        tolerance: CGFloat = 2
    ) -> Bool {
        guard isWindowActive, !hasModalSheet, rowFrameInScreen.width > 0, rowFrameInScreen.height > 0 else {
            return false
        }
        return rowFrameInScreen.insetBy(dx: -tolerance, dy: -tolerance).contains(pointerLocation)
    }

    /// Prevents an out-of-order `mouseExited(previousRow)` from cancelling a newer row's pending show.
    public static func shouldCancelPendingShow(pendingId: String?, exitingId: String) -> Bool {
        pendingId == exitingId
    }

    /// Prevents an out-of-order `mouseExited(previousRow)` from hiding the currently visible card
    /// when a different row is already active or pending display.
    public static func shouldScheduleHide(
        isVisible: Bool,
        activeId: String?,
        pendingId: String?,
        exitingId: String
    ) -> Bool {
        guard isVisible, activeId == exitingId else { return false }
        if let pendingId, pendingId != exitingId { return false }
        return true
    }

    /// Ignores resign/close notifications from unrelated windows (e.g. offscreen workers, popovers, PDF renderers).
    public static func shouldDismissForWindowEvent(activeHostId: Int?, eventWindowId: Int?) -> Bool {
        guard let activeHostId, let eventWindowId else { return false }
        return activeHostId == eventWindowId
    }

    /// Recovers missed `mouseEntered` events (e.g. after scroll, click, or focus bounce) without spamming visible/pending rows.
    public static func shouldTriggerOnMouseMove(
        isVisible: Bool,
        activeId: String?,
        pendingId: String?,
        hoveredId: String
    ) -> Bool {
        if pendingId == hoveredId { return false }
        if isVisible && activeId == hoveredId { return false }
        return true
    }

    /// Computes a floating card frame aligned cleanly beside the sidebar (never covering rows below).
    /// Flips to the left side when there is insufficient room on the right edge of the screen.
    public static func cardFrame(
        cardSize: CGSize,
        rowFrameInScreen: CGRect,
        sidebarRightX: CGFloat,
        sidebarLeftX: CGFloat,
        visibleScreenFrame screen: CGRect,
        gap: CGFloat = sidebarGap
    ) -> CGRect {
        let rightCandidateX = sidebarRightX + gap
        let leftCandidateX = sidebarLeftX - gap - cardSize.width
        let x: CGFloat
        if rightCandidateX + cardSize.width <= screen.maxX - 8 {
            x = rightCandidateX
        } else if leftCandidateX >= screen.minX + 8 {
            x = leftCandidateX
        } else {
            x = max(screen.minX + 8, min(screen.maxX - cardSize.width - 8, rightCandidateX))
        }

        // Align card top close to the hovered row top (with slight upward breathe)
        let idealY = rowFrameInScreen.maxY - cardSize.height + 6
        let minY = screen.minY + 8
        let maxY = max(minY, screen.maxY - cardSize.height - 8)
        let y = min(max(minY, idealY), maxY).rounded()

        return CGRect(x: x.rounded(), y: y, width: cardSize.width, height: cardSize.height)
    }
}
