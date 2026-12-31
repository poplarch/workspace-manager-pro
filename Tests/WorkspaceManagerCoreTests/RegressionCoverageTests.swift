import CoreGraphics
import Foundation
import WorkspaceManagerCore

/// Dedicated regression suite covering every recurring defect from real usage:
/// 1. First-launch main window selection vs offscreen DiagramRenderWorker / panels
/// 2. Post-Keychain initial surface retry guards
/// 3. Window geometry INI round-trip (x, y, w, h) + multi-monitor disconnect + corrupted 900x458
/// 4. Quick Chat collapsed/expanded heights (prevents stray bottom gray bar)
/// 5. Multi-session interleaved scroll memory + tab switching + restart reset
/// 6. Table anti-clipping proportional column fitting across widths & column counts
/// 7. ACP auth-required error variations triggering Terminal login
/// 8. Changelog unmatched-backtick hygiene & proxy env detection edge cases
enum RegressionCoverageTests {
    static func run() throws {
        // 1. Main window selection never picks offscreen worker, NSPanel, borderless, or Mermaid preview
        let windows = [
            WindowDescriptor(isPanel: false, isTitled: false, identifier: WindowSelectionPolicy.workerWindowIdentifier, title: ""),
            WindowDescriptor(isPanel: true, isTitled: true, identifier: nil, title: "Quick Chat"),
            WindowDescriptor(isPanel: false, isTitled: true, identifier: nil, title: WindowSelectionPolicy.mermaidPreviewTitle),
            WindowDescriptor(isPanel: false, isTitled: true, identifier: "main", title: "工作区管理器 Pro")
        ]
        expectEqual(WindowSelectionPolicy.selectMainWindowIndex(in: windows), 3, "skips worker, panel, and preview to select real main window")
        expectEqual(WindowSelectionPolicy.selectMainWindowIndex(in: Array(windows.prefix(3))), nil, "returns nil when only auxiliary windows exist")
        expect(!WindowSelectionPolicy.isEligibleMainWindow(WindowDescriptor(isPanel: false, isTitled: false, identifier: nil, title: "Random")), "rejects borderless window")
        print("  [PASS] regression_main_window_selection")

        // 2. Post-Keychain initial surface retry policy
        expect(WindowSelectionPolicy.shouldRetryInitialSurface(userExplicitlyHid: false, isWindowVisible: false, isAppActive: true), "retries when window hidden by SecurityAgent")
        expect(WindowSelectionPolicy.shouldRetryInitialSurface(userExplicitlyHid: false, isWindowVisible: true, isAppActive: false), "retries when app left inactive after Keychain prompt")
        expect(!WindowSelectionPolicy.shouldRetryInitialSurface(userExplicitlyHid: false, isWindowVisible: true, isAppActive: true), "stops retrying once visible and active")
        expect(!WindowSelectionPolicy.shouldRetryInitialSurface(userExplicitlyHid: true, isWindowVisible: false, isAppActive: false), "never resurfaces window after user explicitly hid it")
        print("  [PASS] regression_post_keychain_surface_retry")

        // 3. Repository INI persistence round-trip for x, y, w, h (isolated temp dir)
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("wmp-geom-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let repo1 = WorkspaceRepository(appDir: tmpDir)
        repo1.config.winX = 164
        repo1.config.winY = 88
        repo1.config.winW = 1320
        repo1.config.winH = 820
        repo1.config.sidebarWidth = 280
        repo1.saveConfig()

        let repo2 = WorkspaceRepository(appDir: tmpDir)
        expectEqual(repo2.config.winX, 164, "INI persists winX")
        expectEqual(repo2.config.winY, 88, "INI persists winY")
        expectEqual(repo2.config.winW, 1320, "INI persists winW")
        expectEqual(repo2.config.winH, 820, "INI persists winH")
        expectEqual(repo2.config.sidebarWidth, 280, "INI persists sidebarWidth")

        // Legacy INI with missing x/y still decodes cleanly and centers at launch
        let legacyFrame = SavedWindowFrame(x: nil, y: nil, width: 1240, height: 760)
        let laptop = CGRect(x: 0, y: 38, width: 1512, height: 910)
        let legacyLaunch = WindowGeometryPolicy.resolvedLaunchFrame(saved: legacyFrame, visibleScreenFrame: laptop)
        expectEqual(legacyLaunch.size, CGSize(width: 1240, height: 760), "legacy INI keeps valid size")
        expect(abs(legacyLaunch.midX - laptop.midX) <= 1 && abs(legacyLaunch.midY - laptop.midY) <= 1, "legacy INI without x/y centers")

        // Multi-monitor negative-origin secondary display
        let leftExternal = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let onLeft = SavedWindowFrame(x: -1600, y: 120, width: 1280, height: 800)
        let restoredLeft = WindowGeometryPolicy.resolvedLaunchFrame(saved: onLeft, visibleScreenFrame: leftExternal)
        expectEqual(restoredLeft, CGRect(x: -1600, y: 120, width: 1280, height: 800), "preserves negative origin on left external display")

        // Live-resize from transient tiny frame must not persist
        expect(!WindowGeometryPolicy.shouldPersist(frame: CGRect(x: 0, y: 490, width: 900, height: 458), isVisible: true, isConfiguring: false), "blocks 900x458 regression write")
        expect(!WindowGeometryPolicy.shouldPersist(frame: CGRect(x: 100, y: 100, width: 899, height: 700), isVisible: true, isConfiguring: false), "blocks width < 900")
        expect(!WindowGeometryPolicy.shouldPersist(frame: CGRect(x: 100, y: 100, width: 1200, height: 579), isVisible: true, isConfiguring: false), "blocks height < 580")
        print("  [PASS] regression_window_geometry_ini_and_multiscreen")

        // 4. Quick Chat layout heights prevent stray bottom gray strip
        let screen = CGSize(width: 1512, height: 910)
        let collapsedClean = QuickChatLayoutPolicy.panelSize(
            expanded: false, hasAttachments: false, needsSetupCard: false,
            desiredWidth: 680, desiredExpandedHeight: 520, visibleScreenSize: screen
        )
        expectEqual(collapsedClean, CGSize(width: 680, height: 92), "tight 2-row collapsed height eliminates gray strip")

        let collapsedAtt = QuickChatLayoutPolicy.panelSize(
            expanded: false, hasAttachments: true, needsSetupCard: false,
            desiredWidth: 680, desiredExpandedHeight: 520, visibleScreenSize: screen
        )
        expectEqual(collapsedAtt.height, 144, "collapsed height with attachments stays compact")

        let collapsedSetup = QuickChatLayoutPolicy.panelSize(
            expanded: false, hasAttachments: false, needsSetupCard: true,
            desiredWidth: 680, desiredExpandedHeight: 520, visibleScreenSize: screen
        )
        expectEqual(collapsedSetup.height, 168, "setup state reserves room for configuration card")

        let expandedClamped = QuickChatLayoutPolicy.panelSize(
            expanded: true, hasAttachments: false, needsSetupCard: false,
            desiredWidth: 2000, desiredExpandedHeight: 2000, visibleScreenSize: screen
        )
        expect(expandedClamped.width <= screen.width - 40, "expanded width clamped to visible screen")
        expect(expandedClamped.height <= screen.height * 0.70 + 1, "expanded height capped at 70% of screen")

        let tinyDesired = QuickChatLayoutPolicy.panelSize(
            expanded: true, hasAttachments: false, needsSetupCard: false,
            desiredWidth: 100, desiredExpandedHeight: 100, visibleScreenSize: screen
        )
        expectEqual(tinyDesired, CGSize(width: 560, height: 380), "expanded panel enforces minimum readable size")
        print("  [PASS] regression_quick_chat_layout_policy")

        // 5. Multi-session interleaved scroll memory + tab switch + restart reset
        var mem: [UUID: SessionScrollPosition] = [:]
        let s1 = UUID(), s2 = UUID(), s3 = UUID()
        expectEqual(SessionScrollPolicy.restoreAction(for: mem[s1]), .scrollToBottom, "existing session s1 opens at bottom after launch")
        mem[s1] = SessionScrollPosition(y: 480, atBottom: false)
        expectEqual(SessionScrollPolicy.restoreAction(for: mem[s2]), .scrollToBottom, "first visit to s2 opens at bottom")
        mem[s2] = SessionScrollPosition(y: 0, atBottom: false) // user explicitly scrolled s2 to top
        expectEqual(SessionScrollPolicy.restoreAction(for: mem[s3]), .scrollToBottom, "first visit to s3 opens at bottom")
        mem[s3] = SessionScrollPosition(y: 1900, atBottom: true)
        // Return across switches
        expectEqual(SessionScrollPolicy.restoreAction(for: mem[s1]), .scrollToOffset(480), "s1 remembers mid offset")
        expectEqual(SessionScrollPolicy.restoreAction(for: mem[s2]), .scrollToOffset(0), "s2 remembers explicit top")
        expectEqual(SessionScrollPolicy.restoreAction(for: mem[s3]), .scrollToBottom, "s3 stays at bottom")
        // Simulate stale scrollView event during restore: must be rejected
        expect(!SessionScrollPolicy.shouldRecordScroll(isRestoring: true, hasPendingRestore: true, matchesActiveScrollView: false), "triple guard blocks stale mount overwrite")
        // Simulate restart: memory cleared -> all existing sessions open at bottom again
        mem.removeAll()
        for s in [s1, s2, s3] {
            expectEqual(SessionScrollPolicy.restoreAction(for: mem[s]), .scrollToBottom, "after restart all sessions open at bottom")
        }
        print("  [PASS] regression_multi_session_scroll_matrix")

        // 6. Table anti-clipping across column counts & container widths
        for cw in [CGFloat(360), 520, 684, 960] {
            for cols in [
                [CGFloat(220), 260],
                [CGFloat(190), 170, 420],
                [CGFloat(180), 220, 200, 380]
            ] {
                let fitted = ChineseTypography.fittedTableColumnWidths(preferredWidths: cols, containerWidth: cw, allowHorizontalScroll: false)
                expectEqual(fitted.count, cols.count, "preserves column count")
                expect(fitted.reduce(0, +) <= cw, "\(cols.count)-col table fits strictly inside \(cw)")
                expect(fitted.allSatisfy { $0 > 0 }, "all column widths stay positive")
            }
        }
        print("  [PASS] regression_table_anti_clipping_matrix")

        // 7. ACP auth-required error classification variations (first-time login trigger)
        for msg in [
            "Error: unauthenticated request",
            "Unauthorized: please sign in",
            "Auth required to access this session",
            "Login required: run agy acp --login"
        ] {
            expectEqual(ACPErrorClassifier.classify(code: nil, message: msg), .authRequired, "classifies auth error: \(msg)")
        }
        expectEqual(ACPErrorClassifier.classify(code: 429, message: "too many requests"), .quotaExceeded, "classifies HTTP 429 as quota")
        print("  [PASS] regression_acp_auth_and_quota_classification")

        // 8. Changelog hygiene: zero accidental unmatched backticks across all release notes
        for entry in CHANGELOG_ENTRIES {
            for item in entry.items {
                let tickCount = item.filter { $0 == "`" }.count
                expect(tickCount % 2 == 0, "changelog v\(entry.version) has balanced backticks in: \(item)")
            }
        }
        // Env proxy mixed-case fallback
        let lowerOnly = UXDisplayHelpers.detectEnvironmentProxy(from: ["all_proxy": "socks5://127.0.0.1:1080"])
        expectEqual(lowerOnly?.key, "all_proxy", "falls back to lowercase all_proxy")
        expectEqual(lowerOnly?.value, "socks5://127.0.0.1:1080", "preserves socks5 URL verbatim")
        print("  [PASS] regression_changelog_and_proxy_hygiene")

        // 9. AlertHostPolicy prevents queueing alerts behind active short sheets (RecentlyDeleted ~203pt, Quick Chat ~92pt)
        let mainOnly = [
            AlertHostCandidate(id: 0, isVisible: true, isWorker: false, isAlertPanel: false, width: 1180, height: 740, attachedSheetId: nil)
        ]
        expectEqual(AlertHostPolicy.decide(candidates: mainOnly), .attachSheet(hostId: 0), "normal main window attaches sheet")

        // Exact regression case: 1-row RecentlyDeletedSessionsSheet (560x203) is keyWindow over mainWindow (1180x740)
        let shortSheetFirst = [
            AlertHostCandidate(id: 1, isVisible: true, isWorker: false, isAlertPanel: false, width: 560, height: 203, attachedSheetId: nil),
            AlertHostCandidate(id: 0, isVisible: true, isWorker: false, isAlertPanel: false, width: 1180, height: 740, attachedSheetId: 1)
        ]
        expectEqual(AlertHostPolicy.decide(candidates: shortSheetFirst), .floatingCentered(anchorId: 1), "short sheet NEVER falls back to mainWindow behind it")

        // Even when parent mainWindow appears first in list, attachedSheet traversal reaches the short sheet
        let parentFirstWithShortSheet = [
            AlertHostCandidate(id: 0, isVisible: true, isWorker: false, isAlertPanel: false, width: 1180, height: 740, attachedSheetId: 1),
            AlertHostCandidate(id: 1, isVisible: true, isWorker: false, isAlertPanel: false, width: 560, height: 203, attachedSheetId: nil)
        ]
        expectEqual(AlertHostPolicy.decide(candidates: parentFirstWithShortSheet), .floatingCentered(anchorId: 1), "walks attachedSheet to top-most short sheet")

        // Tall sheet (e.g. 5-row RecentlyDeleted or SettingsDialogView 800x560) gets a nested sheet on the sheet itself
        let parentWithTallSheet = [
            AlertHostCandidate(id: 0, isVisible: true, isWorker: false, isAlertPanel: false, width: 1180, height: 740, attachedSheetId: 2),
            AlertHostCandidate(id: 2, isVisible: true, isWorker: false, isAlertPanel: false, width: 800, height: 560, attachedSheetId: nil)
        ]
        expectEqual(AlertHostPolicy.decide(candidates: parentWithTallSheet), .attachSheet(hostId: 2), "tall sheet receives nested sheet, never queued on mainWindow")

        // Collapsed Quick Chat (680x92) opens floating centered above Quick Chat
        let quickChatCollapsed = [
            AlertHostCandidate(id: 3, isVisible: true, isWorker: false, isAlertPanel: false, width: 680, height: 92, attachedSheetId: nil),
            AlertHostCandidate(id: 0, isVisible: true, isWorker: false, isAlertPanel: false, width: 1180, height: 740, attachedSheetId: nil)
        ]
        expectEqual(AlertHostPolicy.decide(candidates: quickChatCollapsed), .floatingCentered(anchorId: 3), "collapsed Quick Chat uses floating alert")

        // Worker / alert / hidden windows are ignored
        let auxOnly = [
            AlertHostCandidate(id: 10, isVisible: true, isWorker: true, isAlertPanel: false, width: 1200, height: 800),
            AlertHostCandidate(id: 11, isVisible: true, isWorker: false, isAlertPanel: true, width: 410, height: 180),
            AlertHostCandidate(id: 12, isVisible: false, isWorker: false, isAlertPanel: false, width: 1180, height: 740)
        ]
        expectEqual(AlertHostPolicy.decide(candidates: auxOnly), .floatingCentered(anchorId: nil), "ignores worker, alert, and hidden windows")

        // Cycle protection in attachedSheet chain
        let cyclic = [
            AlertHostCandidate(id: 1, isVisible: true, isWorker: false, isAlertPanel: false, width: 560, height: 203, attachedSheetId: 2),
            AlertHostCandidate(id: 2, isVisible: true, isWorker: false, isAlertPanel: false, width: 560, height: 203, attachedSheetId: 1)
        ]
        expectEqual(AlertHostPolicy.decide(candidates: cyclic), .floatingCentered(anchorId: 2), "cyclic sheet references terminate cleanly")

        // Centered anchor frame clamps inside visible screen bounds
        let visible = CGRect(x: 0, y: 38, width: 1512, height: 910)
        let centered = AlertHostPolicy.centeredFrame(
            panelSize: CGSize(width: 410, height: 170),
            anchorFrame: CGRect(x: 476, y: 390, width: 560, height: 203),
            visibleScreenFrame: visible
        )
        expectEqual(centered.midX, 756, "centers horizontally over anchor sheet")
        expect(abs(centered.midY - 491.5) <= 0.5, "centers vertically over anchor sheet")

        let edgeClamped = AlertHostPolicy.centeredFrame(
            panelSize: CGSize(width: 410, height: 170),
            anchorFrame: CGRect(x: 1400, y: 0, width: 560, height: 203),
            visibleScreenFrame: visible
        )
        expect(edgeClamped.maxX <= visible.maxX && edgeClamped.minY >= visible.minY, "clamps floating alert inside visible screen")

        // Duplicate suppression guard
        expect(AlertHostPolicy.shouldSuppressDuplicate(activeSignature: "清空最近删除|确定", incomingSignature: "清空最近删除|确定"), "suppresses identical active alert")
        expect(!AlertHostPolicy.shouldSuppressDuplicate(activeSignature: "清空最近删除|确定", incomingSignature: "彻底删除会话|确定"), "allows distinct alert")
        expect(!AlertHostPolicy.shouldSuppressDuplicate(activeSignature: nil, incomingSignature: "清空最近删除|确定"), "allows alert when none active")
        print("  [PASS] regression_alert_host_policy_and_nested_sheets")

        // 10. HoverPreviewPolicy timing, eligibility, and Antigravity-style side placement
        expect(HoverPreviewPolicy.toolTipDelayMs >= 200 && HoverPreviewPolicy.toolTipDelayMs <= 450, "global tooltip delay is snappy vs 1200ms macOS default")
        expectEqual(HoverPreviewPolicy.showDelay(now: 10.0, lastHiddenAt: nil, isCardVisible: false), HoverPreviewPolicy.coldShowDelay, "first hover uses cold delay")
        expectEqual(HoverPreviewPolicy.showDelay(now: 10.0, lastHiddenAt: 9.7, isCardVisible: false), HoverPreviewPolicy.warmShowDelay, "gliding within warmWindow uses near-instant delay")
        expectEqual(HoverPreviewPolicy.showDelay(now: 10.0, lastHiddenAt: 9.0, isCardVisible: false), HoverPreviewPolicy.coldShowDelay, "hover after warmWindow resets to cold delay")
        expectEqual(HoverPreviewPolicy.showDelay(now: 10.0, lastHiddenAt: nil, isCardVisible: true), HoverPreviewPolicy.warmShowDelay, "switching rows while card visible stays instant")

        expect(HoverPreviewPolicy.shouldShow(isHovering: true, isWindowActive: true, isEditingOrDragging: false, hasModalSheet: false), "shows on active idle hovered row")
        expect(!HoverPreviewPolicy.shouldShow(isHovering: true, isWindowActive: false, isEditingOrDragging: false, hasModalSheet: false), "hides when window inactive")
        expect(!HoverPreviewPolicy.shouldShow(isHovering: true, isWindowActive: true, isEditingOrDragging: true, hasModalSheet: false), "hides while renaming or dragging")
        expect(!HoverPreviewPolicy.shouldShow(isHovering: true, isWindowActive: true, isEditingOrDragging: false, hasModalSheet: true), "hides when modal sheet open")

        let hpScreen = CGRect(x: 0, y: 38, width: 1440, height: 862)
        let rightCard = HoverPreviewPolicy.cardFrame(
            cardSize: CGSize(width: 256, height: 84),
            rowFrameInScreen: CGRect(x: 14, y: 500, width: 250, height: 30),
            sidebarRightX: 264,
            sidebarLeftX: 14,
            visibleScreenFrame: hpScreen
        )
        expectEqual(rightCard.minX, 274, "positions card cleanly to the right of sidebar")
        expect(rightCard.minX >= 264, "never obscures sidebar rows")

        let flippedLeft = HoverPreviewPolicy.cardFrame(
            cardSize: CGSize(width: 256, height: 84),
            rowFrameInScreen: CGRect(x: 1180, y: 500, width: 250, height: 30),
            sidebarRightX: 1430,
            sidebarLeftX: 1180,
            visibleScreenFrame: hpScreen
        )
        expect(flippedLeft.maxX <= 1170, "flips to left when insufficient space on right edge")

        let bottomClamped = HoverPreviewPolicy.cardFrame(
            cardSize: CGSize(width: 256, height: 120),
            rowFrameInScreen: CGRect(x: 14, y: 40, width: 250, height: 30),
            sidebarRightX: 264,
            sidebarLeftX: 14,
            visibleScreenFrame: hpScreen
        )
        expect(bottomClamped.minY >= hpScreen.minY + 8, "clamps card inside visible screen bottom")

        // Watchdog containment guards prevent stuck hover cards after missed mouseExited / app switch
        let rowFrame = CGRect(x: 14, y: 500, width: 250, height: 30)
        expect(HoverPreviewPolicy.shouldRemainVisible(pointerLocation: CGPoint(x: 120, y: 515), rowFrameInScreen: rowFrame, isWindowActive: true, hasModalSheet: false), "stays visible while pointer inside row")
        expect(HoverPreviewPolicy.shouldRemainVisible(pointerLocation: CGPoint(x: 12, y: 515), rowFrameInScreen: rowFrame, isWindowActive: true, hasModalSheet: false), "tolerates 2pt edge jitter")
        expect(!HoverPreviewPolicy.shouldRemainVisible(pointerLocation: CGPoint(x: 350, y: 515), rowFrameInScreen: rowFrame, isWindowActive: true, hasModalSheet: false), "hides immediately when pointer moved onto chat pane")
        expect(!HoverPreviewPolicy.shouldRemainVisible(pointerLocation: CGPoint(x: 120, y: 515), rowFrameInScreen: rowFrame, isWindowActive: false, hasModalSheet: false), "hides immediately when window loses focus")
        expect(!HoverPreviewPolicy.shouldRemainVisible(pointerLocation: CGPoint(x: 120, y: 515), rowFrameInScreen: rowFrame, isWindowActive: true, hasModalSheet: true), "hides immediately when modal sheet opens")
        expect(!HoverPreviewPolicy.shouldRemainVisible(pointerLocation: CGPoint(x: 120, y: 515), rowFrameInScreen: .zero, isWindowActive: true, hasModalSheet: false), "hides on invalid empty row frame")

        // Out-of-order mouseExited(row3) after mouseEntered(row4) must NEVER cancel row4's pending show or hide row4
        expect(!HoverPreviewPolicy.shouldCancelPendingShow(pendingId: "row4", exitingId: "row3"), "late exit on row3 does not cancel row4 pending show")
        expect(HoverPreviewPolicy.shouldCancelPendingShow(pendingId: "row4", exitingId: "row4"), "exit on row4 cancels row4 pending show")
        expect(!HoverPreviewPolicy.shouldScheduleHide(isVisible: true, activeId: "row3", pendingId: "row4", exitingId: "row3"), "exit on row3 does not flash-hide while row4 is pending")
        expect(!HoverPreviewPolicy.shouldScheduleHide(isVisible: true, activeId: "row4", pendingId: nil, exitingId: "row3"), "late exit on row3 does not hide active row4")
        expect(HoverPreviewPolicy.shouldScheduleHide(isVisible: true, activeId: "row4", pendingId: nil, exitingId: "row4"), "exit on active row4 schedules hide")

        // Unrelated/offscreen windows closing or resigning key must NOT kill the main window's hover card
        expect(!HoverPreviewPolicy.shouldDismissForWindowEvent(activeHostId: 100, eventWindowId: 205), "worker/popover window event ignored")
        expect(!HoverPreviewPolicy.shouldDismissForWindowEvent(activeHostId: nil, eventWindowId: 100), "no-op when no active host window")
        expect(HoverPreviewPolicy.shouldDismissForWindowEvent(activeHostId: 100, eventWindowId: 100), "host window resign/close dismisses card")

        // Pointer movement inside a row recovers missed mouseEntered after scroll/click/focus bounce
        expect(HoverPreviewPolicy.shouldTriggerOnMouseMove(isVisible: false, activeId: nil, pendingId: nil, hoveredId: "row2"), "recovers hover when hidden and not pending")
        expect(!HoverPreviewPolicy.shouldTriggerOnMouseMove(isVisible: false, activeId: nil, pendingId: "row2", hoveredId: "row2"), "does not re-queue already pending row on move")
        expect(!HoverPreviewPolicy.shouldTriggerOnMouseMove(isVisible: true, activeId: "row2", pendingId: nil, hoveredId: "row2"), "does not spam already visible row on move")
        expect(HoverPreviewPolicy.shouldTriggerOnMouseMove(isVisible: true, activeId: "row1", pendingId: nil, hoveredId: "row2"), "switches card when moving onto another row")
        print("  [PASS] regression_hover_preview_policy")

        // 11. TableColumnAutoFitPolicy divider hit-testing & clamping
        let colRects = [
            CGRect(x: 0, y: 0, width: 290, height: 28),
            CGRect(x: 290, y: 0, width: 96, height: 28),
            CGRect(x: 386, y: 0, width: 176, height: 28),
            CGRect(x: 562, y: 0, width: 320, height: 28)
        ]
        expectEqual(TableColumnAutoFitPolicy.hitColumnIndex(atX: 562, columnRects: colRects), 2, "hits mtime|path divider exactly")
        expectEqual(TableColumnAutoFitPolicy.hitColumnIndex(atX: 556.5, columnRects: colRects), 2, "hits inside left tolerance")
        expectEqual(TableColumnAutoFitPolicy.hitColumnIndex(atX: 567.5, columnRects: colRects), 2, "hits inside right tolerance")
        expectEqual(TableColumnAutoFitPolicy.hitColumnIndex(atX: 470, columnRects: colRects), nil, "middle of header leaves normal sort click intact")
        expectEqual(TableColumnAutoFitPolicy.hitColumnIndex(atX: 882, columnRects: colRects), 3, "last column divider is also fittable")

        // Width fitting respects header, content, min, and max bounds
        expectEqual(TableColumnAutoFitPolicy.fittedWidth(contentWidth: 194.2, headerWidth: 72, minWidth: 152, maxWidth: 280), 199, "fits full timestamp cleanly")
        expectEqual(TableColumnAutoFitPolicy.fittedWidth(contentWidth: 40, headerWidth: 72, minWidth: 152, maxWidth: 280), 152, "never shrinks below minWidth")
        expectEqual(TableColumnAutoFitPolicy.fittedWidth(contentWidth: 900, headerWidth: 72, minWidth: 180, maxWidth: 640), 640, "caps runaway widths at maxWidth")
        expectEqual(TableColumnAutoFitPolicy.fittedWidth(contentWidth: 80, headerWidth: 180.3, minWidth: 84, maxWidth: 280), 185, "fits wide header title cleanly")

        // Floating row action pill stays pinned inside visible viewport even when columns overflow right edge
        expectEqual(TableColumnAutoFitPolicy.actionTrailingConstant(rowMaxX: 880, visibleMaxX: 880), -14, "normal fit keeps 14pt inset")
        expectEqual(TableColumnAutoFitPolicy.actionTrailingConstant(rowMaxX: 1120, visibleMaxX: 880), -254, "overflow pulls pill back into visible viewport")
        expectEqual(TableColumnAutoFitPolicy.actionTrailingConstant(rowMaxX: 700, visibleMaxX: 880), -14, "narrow row keeps 14pt inset")
        print("  [PASS] regression_table_column_autofit_policy")

        // 12. Release Gate: WCAG contrast, hover timing invariants, 3-level sheets & source hygiene
        func relativeLuminance(_ hex: String) -> Double {
            let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            var rgb: UInt64 = 0
            Scanner(string: clean).scanHexInt64(&rgb)
            func chan(_ shift: UInt64) -> Double {
                let s = Double((rgb >> shift) & 0xFF) / 255.0
                return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * chan(16) + 0.7152 * chan(8) + 0.0722 * chan(0)
        }
        func contrastRatio(_ a: String, _ b: String) -> Double {
            let la = relativeLuminance(a), lb = relativeLuminance(b)
            return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
        }
        for pal in [ThemePalette.githubLight, ThemePalette.ideaDark] {
            let iconContrast = contrastRatio(pal.icon, pal.bgCard)
            let strongContrast = contrastRatio(pal.textStrong, pal.bgCard)
            let hoverFill = pal.isDark ? pal.bgHover : pal.accentTint
            let hoverIconContrast = contrastRatio(pal.accentText, hoverFill)
            expect(iconContrast >= 4.5, "\(pal.name) row action icon contrast >= 4.5 (got \(String(format: "%.2f", iconContrast)))")
            expect(strongContrast >= 7.0, "\(pal.name) strong text contrast >= 7.0 (got \(String(format: "%.2f", strongContrast)))")
            expect(hoverIconContrast >= 4.0, "\(pal.name) hover button icon contrast >= 4.0 (got \(String(format: "%.2f", hoverIconContrast)))")
        }

        // Hover timing ordering invariant
        expect(HoverPreviewPolicy.warmShowDelay < HoverPreviewPolicy.hideGraceDelay, "warm glide faster than hide grace")
        expect(HoverPreviewPolicy.hideGraceDelay < HoverPreviewPolicy.coldShowDelay, "hide grace shorter than cold hover")
        expect(HoverPreviewPolicy.coldShowDelay < Double(HoverPreviewPolicy.toolTipDelayMs) / 1000.0, "custom card faster than system tooltip")

        // 3-level nested sheet chain: main -> settings (tall) -> confirm (short)
        let threeLevel = [
            AlertHostCandidate(id: 0, isVisible: true, isWorker: false, isAlertPanel: false, width: 1180, height: 740, attachedSheetId: 1),
            AlertHostCandidate(id: 1, isVisible: true, isWorker: false, isAlertPanel: false, width: 800, height: 560, attachedSheetId: 2),
            AlertHostCandidate(id: 2, isVisible: true, isWorker: false, isAlertPanel: false, width: 560, height: 203, attachedSheetId: nil)
        ]
        expectEqual(AlertHostPolicy.decide(candidates: threeLevel), .floatingCentered(anchorId: 2), "3-level sheet chain resolves to top-most short sheet")

        // Source-level release hygiene gate (resolves repo root from #filePath for local & CI reliability)
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // WorkspaceManagerCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
        let proDir = repoRoot.appendingPathComponent("Sources/WorkspaceManagerPro")
        let fm = FileManager.default
        let proFiles = (try? fm.contentsOfDirectory(at: proDir, includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "swift" } ?? []
        expect(!proFiles.isEmpty, "locates WorkspaceManagerPro swift sources for release gate")
        for url in proFiles {
            let content = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            expect(!content.contains("NSAlert("), "\(url.lastPathComponent) must use AppAlertPresenter instead of raw NSAlert")
            expect(!content.contains("@State private var"), "\(url.lastPathComponent) must use @StateObject instead of @State macro (CLT compatibility)")
        }
        let menuFiles = [
            "FileTableContextMenu.swift",
            "WorkspaceSidebarView.swift",
            "AIAssistantSidebar.swift",
            "AIAssistantMessages.swift"
        ]
        for name in menuFiles {
            let content = (try? String(contentsOf: proDir.appendingPathComponent(name), encoding: .utf8)) ?? ""
            expect(!content.contains("...\""), "\(name) must use typographic ellipsis … instead of ASCII ...")
        }
        // Numeric steppers must never clear numbers on Esc (Esc should cancel/close Settings)
        let settingsControls = (try? String(contentsOf: proDir.appendingPathComponent("SettingsControls.swift"), encoding: .utf8)) ?? ""
        expect(!settingsControls.contains("clearInputOnEscape"), "SettingsControls.swift numeric steppers must not swallow Esc with clearInputOnEscape")
        // DiagramRenderWorker must recover from WebContent crashes/failures and clean leaked Mermaid error nodes
        let workerSource = (try? String(contentsOf: proDir.appendingPathComponent("DiagramRenderWorker.swift"), encoding: .utf8)) ?? ""
        expect(workerSource.contains("webViewWebContentProcessDidTerminate"), "DiagramRenderWorker.swift must recover when WebContent terminates")
        expect(workerSource.contains("resetWorker()"), "DiagramRenderWorker.swift must reset dead webView so future renders can recover")
        expect(workerSource.contains("'d' + id"), "DiagramRenderWorker.swift must remove leaked Mermaid error DOM nodes (#d<id>)")
        // MermaidDiagramCardView must defer renders during streaming, pass explicit new values from onChange, and offer retry
        let mermaidSource = (try? String(contentsOf: proDir.appendingPathComponent("MermaidViews.swift"), encoding: .utf8)) ?? ""
        expect(mermaidSource.contains("shouldAttemptMermaidRender"), "MermaidViews.swift must gate renders while streaming")
        expect(mermaidSource.contains("Text(\"重试\")"), "MermaidViews.swift must provide a Retry button when renderFailed")
        expect(mermaidSource.contains("triggerWorkerRenderIfNeeded(code:"), "MermaidViews.swift must pass explicit (code:isDark:isStreaming:) to avoid stale SwiftUI onChange self reads")
        expect(mermaidSource.contains("state.latestIsStreaming = nowStreaming"), "MermaidViews.swift must sync latestIsStreaming inside onChange")
        // CHANGELOG.md top header matches APP_VERSION
        let changelogURL = repoRoot.appendingPathComponent("CHANGELOG.md")
        let changelogText = (try? String(contentsOf: changelogURL, encoding: .utf8)) ?? ""
        expect(changelogText.contains("## v\(APP_VERSION) ("), "CHANGELOG.md top section includes v\(APP_VERSION)")
        print("  [PASS] regression_ui_hygiene_and_contrast_gate")
    }
}
