import AppKit
import SwiftUI
import WorkspaceManagerCore

struct SidebarHoverMetaItem: Identifiable, Equatable {
    let id: String
    let symbol: String
    let text: String

    init(symbol: String, text: String) {
        self.id = "\(symbol)|\(text)"
        self.symbol = symbol
        self.text = text
    }
}

struct SidebarHoverContent: Equatable {
    let id: String
    let title: String
    let metadata: [SidebarHoverMetaItem]
}

/// Non-interactive floating hover preview card modeled after Antigravity's sidebar popover.
/// Floats beside the sidebar (never obscures rows below), fades in crisply, and uses
/// warm-glide timing so moving across adjacent rows feels instant.
@MainActor
final class SidebarHoverCardPresenter {
    static let shared = SidebarHoverCardPresenter()

    private var panel: NSPanel?
    private var hosting: NSHostingView<SidebarHoverCardView>?
    private var showWorkItem: DispatchWorkItem?
    private var hideWorkItem: DispatchWorkItem?
    private var watchdogTimer: Timer?
    private var activeId: String?
    private var pendingId: String?
    private var activeRowFrameInScreen: CGRect = .zero
    private weak var activeHostWindow: NSWindow?
    private weak var activeAnchorView: SidebarHoverAnchorNSView?
    private var lastHiddenAt: TimeInterval?
    private var isVisible: Bool = false
    private var globalObserverInstalled = false
    private var eventMonitor: Any?

    private init() {}

    func shouldRequestOnMouseMove(id: String) -> Bool {
        HoverPreviewPolicy.shouldTriggerOnMouseMove(
            isVisible: isVisible,
            activeId: activeId,
            pendingId: pendingId,
            hoveredId: id
        )
    }

    func requestShow(
        content: SidebarHoverContent,
        palette: ThemePalette,
        anchorView: SidebarHoverAnchorNSView,
        rowFrameInScreen: CGRect,
        sidebarLeftX: CGFloat,
        sidebarRightX: CGFloat,
        hostWindow: NSWindow
    ) {
        installGlobalDismissHooks()
        guard HoverPreviewPolicy.shouldShow(
            isHovering: true,
            isWindowActive: hostWindow.isKeyWindow && NSApp.isActive,
            isEditingOrDragging: false,
            hasModalSheet: hostWindow.attachedSheet != nil
        ) else {
            hideImmediately()
            return
        }

        hideWorkItem?.cancel()
        hideWorkItem = nil

        if isVisible && activeId == content.id {
            pendingId = nil
            showWorkItem?.cancel()
            showWorkItem = nil
            activeAnchorView = anchorView
            activeRowFrameInScreen = rowFrameInScreen
            activeHostWindow = hostWindow
            positionCard(
                content: content,
                palette: palette,
                rowFrameInScreen: rowFrameInScreen,
                sidebarLeftX: sidebarLeftX,
                sidebarRightX: sidebarRightX,
                hostWindow: hostWindow
            )
            return
        }

        showWorkItem?.cancel()
        pendingId = content.id
        let now = Date().timeIntervalSince1970
        let delay = HoverPreviewPolicy.showDelay(
            now: now,
            lastHiddenAt: lastHiddenAt,
            isCardVisible: isVisible
        )

        let item = DispatchWorkItem { [weak self, weak hostWindow, weak anchorView] in
            MainActor.assumeIsolated {
                guard let self, let hostWindow, self.pendingId == content.id else { return }
                let liveRowFrame = anchorView?.currentScreenFrame() ?? rowFrameInScreen
                let stillValid = HoverPreviewPolicy.shouldRemainVisible(
                    pointerLocation: NSEvent.mouseLocation,
                    rowFrameInScreen: liveRowFrame,
                    isWindowActive: hostWindow.isVisible && hostWindow.isKeyWindow && NSApp.isActive,
                    hasModalSheet: hostWindow.attachedSheet != nil
                )
                guard stillValid else {
                    self.pendingId = nil
                    self.showWorkItem = nil
                    if self.isVisible {
                        self.hideImmediately()
                    }
                    return
                }
                self.pendingId = nil
                self.showWorkItem = nil
                self.activeAnchorView = anchorView
                self.present(
                    content: content,
                    palette: palette,
                    rowFrameInScreen: liveRowFrame,
                    sidebarLeftX: sidebarLeftX,
                    sidebarRightX: sidebarRightX,
                    hostWindow: hostWindow
                )
            }
        }
        showWorkItem = item
        if delay <= 0.005 {
            item.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    func requestHide(id: String) {
        if HoverPreviewPolicy.shouldCancelPendingShow(pendingId: pendingId, exitingId: id) {
            showWorkItem?.cancel()
            showWorkItem = nil
            pendingId = nil
        }
        guard HoverPreviewPolicy.shouldScheduleHide(
            isVisible: isVisible,
            activeId: activeId,
            pendingId: pendingId,
            exitingId: id
        ) else {
            return
        }
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self,
                      HoverPreviewPolicy.shouldScheduleHide(
                          isVisible: self.isVisible,
                          activeId: self.activeId,
                          pendingId: self.pendingId,
                          exitingId: id
                      ) else { return }
                self.hideImmediately()
            }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + HoverPreviewPolicy.hideGraceDelay, execute: item)
    }

    func hideImmediately() {
        showWorkItem?.cancel()
        showWorkItem = nil
        hideWorkItem?.cancel()
        hideWorkItem = nil
        watchdogTimer?.invalidate()
        watchdogTimer = nil
        pendingId = nil
        if isVisible {
            lastHiddenAt = Date().timeIntervalSince1970
        }
        isVisible = false
        activeId = nil
        activeRowFrameInScreen = .zero
        activeHostWindow = nil
        activeAnchorView = nil
        panel?.orderOut(nil)
    }

    private func startWatchdogIfNeeded() {
        guard watchdogTimer == nil else { return }
        let timer = Timer(timeInterval: 0.10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isVisible else {
                    self?.watchdogTimer?.invalidate()
                    self?.watchdogTimer = nil
                    return
                }
                let host = self.activeHostWindow
                let isActive = (host?.isVisible ?? false) && (host?.isKeyWindow ?? false) && NSApp.isActive
                let hasSheet = host?.attachedSheet != nil
                let liveFrame = self.activeAnchorView?.currentScreenFrame() ?? self.activeRowFrameInScreen
                let keep = HoverPreviewPolicy.shouldRemainVisible(
                    pointerLocation: NSEvent.mouseLocation,
                    rowFrameInScreen: liveFrame,
                    isWindowActive: isActive,
                    hasModalSheet: hasSheet
                )
                if !keep {
                    self.hideImmediately()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdogTimer = timer
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: HoverPreviewPolicy.cardWidth, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.level = .popUpMenu
        p.collectionBehavior = [.transient, .fullScreenAuxiliary]
        panel = p
        return p
    }

    private func present(
        content: SidebarHoverContent,
        palette: ThemePalette,
        rowFrameInScreen: CGRect,
        sidebarLeftX: CGFloat,
        sidebarRightX: CGFloat,
        hostWindow: NSWindow
    ) {
        let wasVisible = isVisible
        activeId = content.id
        activeRowFrameInScreen = rowFrameInScreen
        activeHostWindow = hostWindow
        isVisible = true
        positionCard(
            content: content,
            palette: palette,
            rowFrameInScreen: rowFrameInScreen,
            sidebarLeftX: sidebarLeftX,
            sidebarRightX: sidebarRightX,
            hostWindow: hostWindow
        )
        startWatchdogIfNeeded()
        guard let panel else { return }
        if !wasVisible {
            panel.alphaValue = 0
            panel.orderFront(nil)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.11
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        } else {
            panel.alphaValue = 1
            panel.orderFront(nil)
        }
    }

    private func positionCard(
        content: SidebarHoverContent,
        palette: ThemePalette,
        rowFrameInScreen: CGRect,
        sidebarLeftX: CGFloat,
        sidebarRightX: CGFloat,
        hostWindow: NSWindow
    ) {
        let panel = ensurePanel()
        let view = SidebarHoverCardView(content: content, palette: palette)
        if let hosting {
            hosting.rootView = view
        } else {
            let h = NSHostingView(rootView: view)
            panel.contentView = h
            hosting = h
        }
        hosting?.layoutSubtreeIfNeeded()
        let fit = hosting?.fittingSize ?? NSSize(width: HoverPreviewPolicy.cardWidth, height: 72)
        let cardSize = CGSize(width: HoverPreviewPolicy.cardWidth, height: max(48, fit.height))
        let visible = hostWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let target = HoverPreviewPolicy.cardFrame(
            cardSize: cardSize,
            rowFrameInScreen: rowFrameInScreen,
            sidebarRightX: sidebarRightX,
            sidebarLeftX: sidebarLeftX,
            visibleScreenFrame: visible
        )
        panel.setFrame(target, display: true)
        panel.invalidateShadow()
    }

    private func installGlobalDismissHooks() {
        guard !globalObserverInstalled else { return }
        globalObserverInstalled = true

        let nc = NotificationCenter.default
        for name in [
            NSApplication.willResignActiveNotification,
            NSApplication.didResignActiveNotification,
            NSApplication.didHideNotification
        ] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.hideImmediately()
                }
            }
        }
        for name in [
            NSWindow.didResignKeyNotification,
            NSWindow.willCloseNotification
        ] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let eventWinNumber = (note.object as? NSWindow)?.windowNumber
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if HoverPreviewPolicy.shouldDismissForWindowEvent(
                        activeHostId: self.activeHostWindow?.windowNumber,
                        eventWindowId: eventWinNumber
                    ) {
                        self.hideImmediately()
                    }
                }
            }
        }

        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                self?.hideImmediately()
            }
            return event
        }
    }
}

private struct SidebarHoverCardView: View {
    let content: SidebarHoverContent
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(content.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textStrong))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            if !content.metadata.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(content.metadata) { meta in
                        HStack(spacing: 6) {
                            Image(systemName: meta.symbol)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color(hex: palette.textMuted))
                                .frame(width: 13, alignment: .center)
                            Text(meta.text)
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(Color(hex: palette.textSec))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(width: HoverPreviewPolicy.cardWidth, alignment: .leading)
        .background(Color(hex: palette.bgCard))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(hex: palette.borderLight), lineWidth: 1)
        )
        .preferredColorScheme(palette.isDark ? .dark : .light)
    }
}

/// Passive hover tracking overlay that never intercepts clicks, drags, or right-clicks.
struct SidebarHoverAnchorOverlay: NSViewRepresentable {
    let content: SidebarHoverContent
    let palette: ThemePalette
    let sidebarWidth: CGFloat
    let enabled: Bool

    func makeNSView(context: Context) -> SidebarHoverAnchorNSView {
        let v = SidebarHoverAnchorNSView()
        v.content = content
        v.palette = palette
        v.sidebarWidth = sidebarWidth
        v.enabled = enabled
        return v
    }

    func updateNSView(_ nsView: SidebarHoverAnchorNSView, context: Context) {
        nsView.content = content
        nsView.palette = palette
        nsView.sidebarWidth = sidebarWidth
        nsView.enabled = enabled
        if !enabled {
            nsView.forceHide()
        }
    }
}

final class SidebarHoverAnchorNSView: NSView {
    var content: SidebarHoverContent?
    var palette: ThemePalette = ThemePalette.forTheme("light")
    var sidebarWidth: CGFloat = 250
    var enabled: Bool = true
    private var tracking: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Always pass through all clicks, drags, and context-menu events!
        nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    func currentScreenFrame() -> CGRect {
        guard let win = window else { return .zero }
        let rectInWindow = convert(bounds, to: nil)
        return win.convertToScreen(rectInWindow)
    }

    private func triggerShow() {
        guard enabled, let content, let win = window else { return }
        let rowFrameInScreen = currentScreenFrame()
        // Compute sidebar horizontal edges using window content origin + sidebar width (padded 14pt outer margin + 12pt card padding)
        let sidebarLeftX = win.frame.minX + 14
        let sidebarRightX = sidebarLeftX + sidebarWidth
        MainActor.assumeIsolated {
            SidebarHoverCardPresenter.shared.requestShow(
                content: content,
                palette: palette,
                anchorView: self,
                rowFrameInScreen: rowFrameInScreen,
                sidebarLeftX: sidebarLeftX,
                sidebarRightX: sidebarRightX,
                hostWindow: win
            )
        }
    }

    override func mouseEntered(with event: NSEvent) {
        triggerShow()
    }

    override func mouseMoved(with event: NSEvent) {
        guard enabled, let id = content?.id else { return }
        let shouldTrigger = MainActor.assumeIsolated {
            SidebarHoverCardPresenter.shared.shouldRequestOnMouseMove(id: id)
        }
        if shouldTrigger {
            triggerShow()
        }
    }

    override func mouseExited(with event: NSEvent) {
        guard let id = content?.id else { return }
        MainActor.assumeIsolated {
            SidebarHoverCardPresenter.shared.requestHide(id: id)
        }
    }

    func forceHide() {
        guard let id = content?.id else { return }
        MainActor.assumeIsolated {
            SidebarHoverCardPresenter.shared.requestHide(id: id)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            forceHide()
        }
    }
}

enum HoverTimestampFormatter {
    private static let todayFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let fullFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    static func format(_ timestamp: TimeInterval) -> String {
        guard timestamp > 0 else { return "未知" }
        let date = Date(timeIntervalSince1970: timestamp)
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return todayFmt.string(from: date)
        }
        if cal.isDateInYesterday(date) {
            return "昨天 \(todayFmt.string(from: date))"
        }
        return fullFmt.string(from: date)
    }
}
