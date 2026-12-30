import CoreGraphics
import Foundation

public struct SavedWindowFrame: Equatable, Sendable {
    public var x: CGFloat?
    public var y: CGFloat?
    public var width: CGFloat
    public var height: CGFloat

    public init(x: CGFloat? = nil, y: CGFloat? = nil, width: CGFloat, height: CGFloat) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// Pure, deterministic window size/position policy.
/// Single source of truth used by both AppDelegate and automated tests.
public enum WindowGeometryPolicy {
    public static let minWidth: CGFloat = 900
    public static let minHeight: CGFloat = 580
    public static let defaultWidth: CGFloat = 1180
    public static let defaultHeight: CGFloat = 740
    public static let userDefaultsKey = "wmp_main_window_frame_v2"

    public static func shouldPersist(
        frame: CGRect,
        isVisible: Bool,
        isConfiguring: Bool
    ) -> Bool {
        guard isVisible, !isConfiguring else { return false }
        guard frame.origin.x.isFinite, frame.origin.y.isFinite,
              frame.size.width.isFinite, frame.size.height.isFinite else {
            return false
        }
        return frame.size.width >= minWidth && frame.size.height >= minHeight
    }

    public static func resolvedLaunchFrame(
        saved: SavedWindowFrame?,
        visibleScreenFrame screen: CGRect
    ) -> CGRect {
        let safeW = min(defaultWidth, max(minWidth, screen.width))
        let safeH = min(defaultHeight, max(minHeight, screen.height))
        guard let saved,
              saved.width.isFinite, saved.height.isFinite,
              saved.width >= minWidth, saved.height >= minHeight else {
            return centeredFrame(width: safeW, height: safeH, in: screen)
        }

        let targetW = min(screen.width, max(minWidth, saved.width))
        let targetH = min(screen.height, max(minHeight, saved.height))

        guard let sx = saved.x, let sy = saved.y, sx.isFinite, sy.isFinite else {
            return centeredFrame(width: targetW, height: targetH, in: screen)
        }

        let clampedX = min(max(screen.minX, sx), screen.maxX - targetW)
        let clampedY = min(max(screen.minY, sy), screen.maxY - targetH)
        return CGRect(x: clampedX, y: clampedY, width: targetW, height: targetH)
    }

    public static func isMaximized(
        frame: CGRect,
        visibleScreenFrame: CGRect,
        tolerance: CGFloat = 4
    ) -> Bool {
        abs(frame.width - visibleScreenFrame.width) <= tolerance
            && abs(frame.height - visibleScreenFrame.height) <= tolerance
    }

    public static func encodeFrame(_ frame: CGRect) -> String {
        let x = Int(frame.origin.x.rounded())
        let y = Int(frame.origin.y.rounded())
        let w = Int(frame.size.width.rounded())
        let h = Int(frame.size.height.rounded())
        return "\(x),\(y),\(w),\(h)"
    }

    public static func decodeFrame(_ raw: String?) -> SavedWindowFrame? {
        guard let raw, !raw.isEmpty else { return nil }
        let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 4,
              let x = Double(parts[0]),
              let y = Double(parts[1]),
              let w = Double(parts[2]),
              let h = Double(parts[3]),
              x.isFinite, y.isFinite, w.isFinite, h.isFinite else {
            return nil
        }
        return SavedWindowFrame(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h))
    }

    private static func centeredFrame(width: CGFloat, height: CGFloat, in screen: CGRect) -> CGRect {
        let w = min(screen.width, width)
        let h = min(screen.height, height)
        return CGRect(
            x: (screen.midX - w / 2).rounded(),
            y: (screen.midY - h / 2).rounded(),
            width: w,
            height: h
        )
    }
}

/// Pure eligibility descriptor so main-window selection and post-Keychain surfacing
/// are 100% unit-testable without spawning AppKit windows.
public struct WindowDescriptor: Equatable, Sendable {
    public let isPanel: Bool
    public let isTitled: Bool
    public let identifier: String?
    public let title: String

    public init(isPanel: Bool, isTitled: Bool, identifier: String?, title: String) {
        self.isPanel = isPanel
        self.isTitled = isTitled
        self.identifier = identifier
        self.title = title
    }
}

public enum WindowSelectionPolicy {
    public static let workerWindowIdentifier = "wmp.diagramRenderWorker"
    public static let mermaidPreviewTitle = "Mermaid 图表预览"

    public static func isEligibleMainWindow(_ w: WindowDescriptor) -> Bool {
        guard !w.isPanel else { return false }
        guard w.isTitled else { return false }
        guard w.identifier != workerWindowIdentifier else { return false }
        guard w.title != mermaidPreviewTitle else { return false }
        return true
    }

    public static func selectMainWindowIndex(in windows: [WindowDescriptor]) -> Int? {
        windows.firstIndex(where: isEligibleMainWindow)
    }

    /// True when the startup retry timer should re-activate and surface the main window
    /// (e.g. after macOS SecurityAgent dismisses a first-launch Keychain password prompt).
    public static func shouldRetryInitialSurface(
        userExplicitlyHid: Bool,
        isWindowVisible: Bool,
        isAppActive: Bool
    ) -> Bool {
        guard !userExplicitlyHid else { return false }
        return !isWindowVisible || !isAppActive
    }
}

/// Pure panel height calculation for Quick Chat so collapsed height matches its 2-row
/// content tightly without exposing a stray gray bottom strip.
public enum QuickChatLayoutPolicy {
    public static let collapsedBaseHeight: CGFloat = 92
    public static let collapsedWithAttachmentsHeight: CGFloat = 144
    public static let setupCardHeight: CGFloat = 168
    public static let setupCardWithAttachmentsHeight: CGFloat = 218
    public static let minExpandedHeight: CGFloat = 380
    public static let minWidth: CGFloat = 560

    public static func panelSize(
        expanded: Bool,
        hasAttachments: Bool,
        needsSetupCard: Bool,
        desiredWidth: CGFloat,
        desiredExpandedHeight: CGFloat,
        visibleScreenSize: CGSize
    ) -> CGSize {
        let maxW = max(minWidth, visibleScreenSize.width - 40)
        let targetW = min(maxW, max(minWidth, desiredWidth.isFinite ? desiredWidth : minWidth))
        let targetH: CGFloat
        if expanded {
            let safeExpanded = max(minExpandedHeight, desiredExpandedHeight.isFinite ? desiredExpandedHeight : minExpandedHeight)
            targetH = min(max(minExpandedHeight, visibleScreenSize.height * 0.70), safeExpanded)
        } else if needsSetupCard {
            targetH = hasAttachments ? setupCardWithAttachmentsHeight : setupCardHeight
        } else {
            targetH = hasAttachments ? collapsedWithAttachmentsHeight : collapsedBaseHeight
        }
        return CGSize(width: targetW, height: targetH)
    }
}

public struct AlertHostCandidate: Equatable, Sendable {
    public let id: Int
    public let isVisible: Bool
    public let isWorker: Bool
    public let isAlertPanel: Bool
    public let width: CGFloat
    public let height: CGFloat
    public let attachedSheetId: Int?
    public let frame: CGRect

    public init(
        id: Int,
        isVisible: Bool,
        isWorker: Bool,
        isAlertPanel: Bool,
        width: CGFloat,
        height: CGFloat,
        attachedSheetId: Int? = nil,
        frame: CGRect = .zero
    ) {
        self.id = id
        self.isVisible = isVisible
        self.isWorker = isWorker
        self.isAlertPanel = isAlertPanel
        self.width = width
        self.height = height
        self.attachedSheetId = attachedSheetId
        self.frame = frame
    }
}

public enum AlertPresentationMode: Equatable, Sendable {
    case attachSheet(hostId: Int)
    case floatingCentered(anchorId: Int?)
}

/// Pure policy deciding how modal alerts attach without ever queueing behind an active sheet.
/// Prevents the AppKit bug where calling `beginSheet` on a parent window while a short sheet
/// (e.g. a 1-row RecentlyDeleted sheet ~203pt or collapsed Quick Chat ~92pt) is active causes
/// the alert to delay or disappear behind the active sheet.
public enum AlertHostPolicy {
    public static let minSheetHostWidth: CGFloat = 420
    public static let minSheetHostHeight: CGFloat = 260

    public static func decide(candidates: [AlertHostCandidate]) -> AlertPresentationMode {
        let byId = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0) })
        guard let initial = candidates.first(where: {
            $0.isVisible && !$0.isWorker && !$0.isAlertPanel
        }) else {
            return .floatingCentered(anchorId: nil)
        }

        var topMost = initial
        var visited = Set<Int>([topMost.id])
        while let sheetId = topMost.attachedSheetId,
              let child = byId[sheetId],
              child.isVisible,
              !child.isAlertPanel,
              !visited.contains(child.id) {
            visited.insert(child.id)
            topMost = child
        }

        if topMost.width >= minSheetHostWidth && topMost.height >= minSheetHostHeight {
            return .attachSheet(hostId: topMost.id)
        }
        return .floatingCentered(anchorId: topMost.id)
    }

    public static func centeredFrame(
        panelSize: CGSize,
        anchorFrame: CGRect?,
        visibleScreenFrame screen: CGRect
    ) -> CGRect {
        let baseX: CGFloat
        let baseY: CGFloat
        if let anchor = anchorFrame, anchor.width > 0, anchor.height > 0 {
            baseX = anchor.midX - panelSize.width / 2
            baseY = anchor.midY - panelSize.height / 2
        } else {
            baseX = screen.midX - panelSize.width / 2
            baseY = screen.midY - panelSize.height / 2 + 40
        }
        let maxX = max(screen.minX, screen.maxX - panelSize.width)
        let maxY = max(screen.minY, screen.maxY - panelSize.height)
        let x = min(max(screen.minX, baseX), maxX).rounded()
        let y = min(max(screen.minY, baseY), maxY).rounded()
        return CGRect(x: x, y: y, width: panelSize.width, height: panelSize.height)
    }

    public static func shouldSuppressDuplicate(
        activeSignature: String?,
        incomingSignature: String
    ) -> Bool {
        guard let activeSignature else { return false }
        return activeSignature == incomingSignature
    }
}

/// Pure divider hit-testing and width-clamping helper for double-clicking
/// file table column separators (Workspaces & History) to auto-fit column widths.
public enum TableColumnAutoFitPolicy {
    public static let dividerHitTolerance: CGFloat = 6.0
    public static let safetyPadding: CGFloat = 4.0

    /// Returns the column index whose trailing divider is within `tolerance` of `x`.
    /// Clicking in the middle of a header returns `nil` so normal column sorting still runs.
    public static func hitColumnIndex(
        atX x: CGFloat,
        columnRects: [CGRect],
        tolerance: CGFloat = dividerHitTolerance
    ) -> Int? {
        for (idx, rect) in columnRects.enumerated() {
            if abs(x - rect.maxX) <= tolerance {
                return idx
            }
        }
        return nil
    }

    public static func fittedWidth(
        contentWidth: CGFloat,
        headerWidth: CGFloat,
        minWidth: CGFloat,
        maxWidth: CGFloat
    ) -> CGFloat {
        let safeContent = contentWidth.isFinite ? contentWidth : 0
        let safeHeader = headerWidth.isFinite ? headerWidth : 0
        let raw = max(safeContent, safeHeader) + safetyPadding
        let upper = max(minWidth, maxWidth)
        return min(upper, max(minWidth, raw)).rounded(.up)
    }

    /// Computes the negative trailing constant for a row's floating quick-action pill
    /// so it stays pinned inside the visible scroll viewport even when table columns overflow.
    public static func actionTrailingConstant(
        rowMaxX: CGFloat,
        visibleMaxX: CGFloat,
        inset: CGFloat = 14
    ) -> CGFloat {
        let effectiveRight = min(rowMaxX, visibleMaxX)
        let overflow = max(0, rowMaxX - effectiveRight)
        return -(overflow + inset)
    }
}
