import AppKit
import SwiftUI
import WorkspaceManagerCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var appState: AppState?
    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private var cmdHintWorkItem: DispatchWorkItem?
    var isConfiguringWindow = false
    var userExplicitlyHidWindow = false
    private var initialSurfaceWorkItems: [DispatchWorkItem] = []
    private var hasFinishedInitialFrameApply = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        UserDefaults.standard.set(HoverPreviewPolicy.toolTipDelayMs, forKey: "NSInitialToolTipDelay")
        NSApp.setActivationPolicy(.regular)
        if let iconURL = Bundle.main.url(forResource: "app_icon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
        DispatchQueue.main.async {
            if let win = self.resolveMainWindow() {
                self.configureWindow(win, forceFront: true)
            }
        }
        scheduleWebKitWarmup()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            Task { @MainActor in
                self.appState?.updateController.checkForUpdatesInBackgroundIfNeeded()
            }
        }
    }

    private func scheduleWebKitWarmup() {
        // Wait until the real main window exists so an offscreen worker window never steals initial focus
        // (e.g. while macOS is showing a Keychain password prompt on first launch after upgrade).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self else { return }
            if self.appState?.mainWindow != nil {
                WebKitWarmup.warmUpIfNeeded()
            } else {
                self.scheduleWebKitWarmup()
            }
        }
    }

    func resolveMainWindow() -> NSWindow? {
        NSApp.windows.first { Self.isEligibleMainWindow($0) }
    }

    static func isEligibleMainWindow(_ win: NSWindow) -> Bool {
        let desc = WindowDescriptor(
            isPanel: win is NSPanel,
            isTitled: win.styleMask.contains(.titled),
            identifier: win.identifier?.rawValue,
            title: win.title
        )
        return WindowSelectionPolicy.isEligibleMainWindow(desc)
    }

    func configureWindow(_ win: NSWindow, forceFront: Bool = false) {
        guard let state = appState, Self.isEligibleMainWindow(win) else { return }
        if state.mainWindow === win {
            return
        }
        isConfiguringWindow = true
        defer { isConfiguringWindow = false }

        state.mainWindow = win
        win.tabbingMode = .disallowed
        if win.tabGroup?.isTabBarVisible == true {
            win.toggleTabBar(nil)
        }
        if win.toolbar == nil {
            let tb = NSToolbar(identifier: "MainToolbar")
            tb.showsBaselineSeparator = false
            win.toolbar = tb
        }
        win.toolbarStyle = .unifiedCompact
        win.titlebarSeparatorStyle = .none
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.styleMask.insert(.fullSizeContentView)
        win.isMovableByWindowBackground = true
        win.minSize = NSSize(width: WindowGeometryPolicy.minWidth, height: WindowGeometryPolicy.minHeight)
        let tbH = win.frame.height - win.contentLayoutRect.height
        if tbH >= 28 && tbH <= 60 {
            state.titlebarHeight = tbH
        }

        // Single authoritative frame restore (avoids SwiftUI "main" vs NSWindow autosave conflicts).
        let targetFrame = resolveLaunchFrame(for: win, state: state)
        win.setFrame(targetFrame, display: true)
        win.setFrameAutosaveName("")
        win.delegate = self

        // Re-apply once after SwiftUI's initial Window layout pass before enabling live geometry writes.
        hasFinishedInitialFrameApply = false
        DispatchQueue.main.async { [weak self, weak win] in
            guard let self, let win else { return }
            self.isConfiguringWindow = true
            let current = win.frame
            if abs(current.origin.x - targetFrame.origin.x) > 2
                || abs(current.origin.y - targetFrame.origin.y) > 2
                || abs(current.width - targetFrame.width) > 2
                || abs(current.height - targetFrame.height) > 2 {
                win.setFrame(targetFrame, display: true)
            }
            self.isConfiguringWindow = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.hasFinishedInitialFrameApply = true
            }
        }

        state.refreshTheme()
        state.updateWindowTitle()
        if state.statusBarController == nil {
            state.statusBarController = StatusBarController(appState: state)
        }
        if state.quickChatController == nil {
            state.quickChatController = QuickChatPanelController(appState: state)
        }
        state.registerQuickChatHotkey()
        installKeyMonitor()
        installFlagsMonitor()
        if forceFront {
            // Explicitly surface and activate after first-launch Keychain prompts (SecurityAgent) dismiss.
            scheduleInitialWindowSurface()
        }
    }

    func cancelInitialWindowSurface() {
        for item in initialSurfaceWorkItems {
            item.cancel()
        }
        initialSurfaceWorkItems.removeAll()
    }

    private func scheduleInitialWindowSurface() {
        cancelInitialWindowSurface()
        userExplicitlyHidWindow = false
        bringInitialWindowForward()
        // macOS SecurityAgent can swallow a single synchronous activate call while dismissing the Keychain dialog.
        for delay in [0.25, 0.75, 1.4] {
            let item = DispatchWorkItem { [weak self] in
                guard let self, let state = self.appState else { return }
                let win = state.mainWindow ?? self.resolveMainWindow()
                if WindowSelectionPolicy.shouldRetryInitialSurface(
                    userExplicitlyHid: self.userExplicitlyHidWindow,
                    isWindowVisible: win?.isVisible == true,
                    isAppActive: NSApp.isActive
                ) {
                    self.bringInitialWindowForward()
                }
            }
            initialSurfaceWorkItems.append(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    private func bringInitialWindowForward() {
        guard let state = appState, !userExplicitlyHidWindow else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.unhide(nil)
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        if let win = state.mainWindow ?? resolveMainWindow() {
            if state.mainWindow == nil {
                state.mainWindow = win
            }
            if win.isMiniaturized {
                win.deminiaturize(nil)
            }
            win.orderFrontRegardless()
            win.makeKeyAndOrderFront(nil)
        }
        state.updateWindowTitle()
    }

    private func resolveLaunchFrame(for win: NSWindow, state: AppState) -> CGRect {
        let savedFromDefaults = WindowGeometryPolicy.decodeFrame(
            UserDefaults.standard.string(forKey: WindowGeometryPolicy.userDefaultsKey)
        )
        let savedFromConfig = SavedWindowFrame(
            x: state.repo.config.winX.map(CGFloat.init),
            y: state.repo.config.winY.map(CGFloat.init),
            width: CGFloat(state.repo.config.winW),
            height: CGFloat(state.repo.config.winH)
        )
        let candidate = savedFromDefaults ?? savedFromConfig
        let screens = NSScreen.screens.map(\.visibleFrame)
        let targetScreen: CGRect = {
            if let sx = candidate.x, let sy = candidate.y {
                let probe = CGRect(x: sx, y: sy, width: max(1, candidate.width), height: max(1, candidate.height))
                if let match = screens.first(where: { $0.intersects(probe) }) {
                    return match
                }
            }
            return win.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        }()
        return WindowGeometryPolicy.resolvedLaunchFrame(saved: candidate, visibleScreenFrame: targetScreen)
    }

    private func hideCommandHints() {
        cmdHintWorkItem?.cancel()
        cmdHintWorkItem = nil
        if appState?.showCommandHints == true {
            appState?.showCommandHints = false
        }
    }

    private func installFlagsMonitor() {
        guard flagsMonitor == nil else { return }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self = self, let state = self.appState else { return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let noModalOpen = !state.showSettingsSheet && !state.showHelpSheet && !state.showChangelogSheet && !state.showFeedbackSheet
                && state.noteEditorTargetPaths == nil && !state.saveHistorySheetActive
                && state.renameWorkspaceTarget == nil && state.inlineEditingWorkspaceName == nil && state.renameDiskFileTarget == nil
            if mods == .command && NSApp.isActive && noModalOpen {
                if self.cmdHintWorkItem == nil && !state.showCommandHints {
                    let work = DispatchWorkItem { [weak state] in
                        state?.showCommandHints = true
                    }
                    self.cmdHintWorkItem = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
                }
            } else {
                self.hideCommandHints()
            }
            return event
        }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, let state = self.appState else { return event }
            self.hideCommandHints()
            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])

            // Cmd+1..9 -> switch to AI session 1..9 (when in AI tab) or workspace 1..9
            if mods == .command,
               let chars = event.charactersIgnoringModifiers,
               chars.count == 1,
               let digit = Int(chars),
               (1...9).contains(digit) {
                if state.activeTab == .ai {
                    state.ai.selectSessionByIndex(digit - 1)
                } else {
                    state.selectWorkspaceByIndex(digit - 1)
                }
                return nil
            }

            // AI tab Up/Down session switching:
            // - Plain Up/Down when not in a field editor and (not in NSTextView OR composer is empty)
            // - Option+Cmd+Up/Down even while typing in composer (never Ctrl+Up/Down which are macOS system shortcuts)
            if state.activeTab == .ai && !state.showAIGlobalSearch && (event.keyCode == 126 || event.keyCode == 125) {
                let delta = (event.keyCode == 126) ? -1 : 1
                let frTextView = NSApp.keyWindow?.firstResponder as? NSTextView
                let inFieldEditor = frTextView?.isFieldEditor == true
                let inNonEmptyComposer = (frTextView != nil) && !(frTextView?.string.isEmpty ?? true)
                if (mods.isEmpty && !inFieldEditor && !inNonEmptyComposer) || mods == [.command, .option] {
                    state.ai.selectAdjacentSession(delta: delta)
                    return nil
                }
            }

            // Esc clears an active text field first. Only an empty field dismisses the window.
            if event.keyCode == 53 && mods.isEmpty {
                let activeTextView = NSApp.keyWindow?.firstResponder as? NSTextView
                let hasMarked = activeTextView?.hasMarkedText() ?? false
                if !hasMarked && state.showAIGlobalSearch {
                    state.showAIGlobalSearch = false
                    return nil
                }
                if !hasMarked && state.activeTab == .ai && state.aiFindBarVisible {
                    state.aiFindBarVisible = false
                    return nil
                }
                if let textView = activeTextView,
                   textView.hasMarkedText() || !textView.string.isEmpty {
                    return event
                }
                if WebPreviewPanelController.shared.url != nil {
                    WebPreviewPanelController.shared.close()
                    return nil
                }
                if QuickLookCoordinator.shared.isVisible || event.window === state.mainWindow {
                    state.handleEscapeKey()
                    return nil
                }
                return event
            }
            // Ctrl+Tab / Ctrl+Shift+Tab -> switch page
            if event.keyCode == 48 && (mods == .control || mods == [.control, .shift]) {
                let reverse = mods.contains(.shift)
                let nextTab: NavTab
                switch state.activeTab {
                case .workspaces: nextTab = reverse ? .ai : .history
                case .history: nextTab = reverse ? .workspaces : .ai
                case .ai: nextTab = reverse ? .history : .workspaces
                }
                state.switchTab(nextTab)
                return nil
            }
            // Option+Return -> rename single file (if file table focused) or current workspace
            if mods == .option && (event.keyCode == 36 || event.keyCode == 76) && !(NSApp.keyWindow?.firstResponder is NSTextView) {
                if NSApp.keyWindow?.firstResponder is InteractiveTableView {
                    return event
                }
                if !state.selectedWorkspaceName.isEmpty {
                    state.renameWorkspaceTarget = state.selectedWorkspaceName
                }
                return nil
            }
            // Option+Up / Option+Down -> move rows
            if mods == .option && (event.keyCode == 126 || event.keyCode == 125) && state.activeTab == .workspaces {
                state.moveWsRows(up: event.keyCode == 126)
                return nil
            }
            // Up / Down / Return in workspace sidebar (when focus is not in file table or text field)
            let noModalOpen = !state.showSettingsSheet && !state.showHelpSheet && !state.showChangelogSheet && !state.showFeedbackSheet
                && state.noteEditorTargetPaths == nil && !state.saveHistorySheetActive
                && state.renameWorkspaceTarget == nil && state.inlineEditingWorkspaceName == nil && state.renameDiskFileTarget == nil
            if noModalOpen && state.activeTab == .workspaces && state.wsSidebarVisible {
                let fr = NSApp.keyWindow?.firstResponder
                if !(fr is NSTextView) && !(fr is InteractiveTableView) {
                    if mods.isEmpty && (event.keyCode == 126 || event.keyCode == 125) {
                        state.selectAdjacentWorkspace(delta: event.keyCode == 126 ? -1 : 1)
                        return nil
                    }
                    if mods.isEmpty && (event.keyCode == 36 || event.keyCode == 76) && !state.selectedWorkspaceName.isEmpty {
                        state.launchSelectedWorkspaces()
                        return nil
                    }
                }
            }
            return event
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.prepareForQuit()
        removeInputMonitors()
    }

    private func removeInputMonitors() {
        cmdHintWorkItem?.cancel()
        cmdHintWorkItem = nil
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let flagsMonitor {
            NSEvent.removeMonitor(flagsMonitor)
            self.flagsMonitor = nil
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let state = appState, !userExplicitlyHidWindow else { return }
        if state.mainWindow?.isVisible != true {
            state.bringToFront()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        appState?.bringToFront()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let state = appState else { return true }
        if state.repo.config.minimizeOnClose {
            state.hideToBackground()
            return false
        }
        state.saveWindowGeometry()
        return true
    }

    func windowDidResize(_ notification: Notification) {
        guard !isConfiguringWindow, hasFinishedInitialFrameApply else { return }
        appState?.saveWindowGeometry()
    }

    func windowDidMove(_ notification: Notification) {
        guard !isConfiguringWindow, hasFinishedInitialFrameApply,
              let win = notification.object as? NSWindow,
              win === appState?.mainWindow else { return }
        appState?.saveWindowGeometry()
    }

    func windowDidResignKey(_ notification: Notification) {
        hideCommandHints()
    }
}

private struct MainWindowAccessor: NSViewRepresentable {
    let onResolveWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = WindowResolveNSView()
        view.onResolveWindow = onResolveWindow
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let v = nsView as? WindowResolveNSView {
            v.onResolveWindow = onResolveWindow
            if let win = v.window {
                onResolveWindow(win)
            }
        }
    }

    private final class WindowResolveNSView: NSView {
        var onResolveWindow: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let win = window {
                onResolveWindow?(win)
            }
        }
    }
}

@main
struct WorkspaceManagerMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var state = AppState()

    init() {
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    var body: some Scene {
        Window("工作区管理器 Pro", id: "main") {
            MainWindowView(state: state)
                .background(
                    MainWindowAccessor { win in
                        delegate.appState = state
                        delegate.configureWindow(win, forceFront: true)
                    }
                )
                .onAppear {
                    delegate.appState = state
                    if let win = delegate.resolveMainWindow(), state.mainWindow !== win {
                        delegate.configureWindow(win, forceFront: true)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 740)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("设置...") {
                    state.showSettingsSheet = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button(state.activeTab == .ai ? "新建 AI 对话" : "新建工作区") {
                    if state.activeTab == .ai {
                        _ = state.ai.createNewSession()
                        state.aiComposerFocusTrigger += 1
                    } else {
                        state.focusNewWorkspaceInput()
                    }
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("添加文件…") {
                    state.browseAndAddFiles()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button(state.activeTab == .history ? "存为新工作区…" : "另存为工作区…") {
                    state.saveHistorySheetActive = true
                }
                .keyboardShortcut("s", modifiers: .command)

                Divider()

                Button("恢复上次会话") {
                    state.restoreAutosavedSession()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .undoRedo) {
                Button(state.activeTab == .ai ? "撤销 / 恢复会话" : "撤销移除") {
                    if let fr = NSApp.keyWindow?.firstResponder as? NSTextView {
                        if fr.undoManager?.canUndo == true {
                            NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                        } else if state.activeTab == .ai, let restored = state.ai.undoLastDeletedSession() {
                            state.statusMessage = "已恢复会话「\(restored.title)」"
                        }
                    } else if state.activeTab == .ai {
                        if let restored = state.ai.undoLastDeletedSession() {
                            state.statusMessage = "已恢复会话「\(restored.title)」"
                        }
                    } else {
                        state.undoLastRemove()
                    }
                }
                .keyboardShortcut("z", modifiers: .command)
            }

            CommandGroup(after: .pasteboard) {
                Button("粘贴文件或路径") {
                    if !(NSApp.keyWindow?.firstResponder is NSTextView) {
                        state.pasteFilesFromPasteboard()
                    }
                }
                .keyboardShortcut("v", modifiers: .command)
            }

            CommandGroup(after: .sidebar) {
                Button("全局搜索 AI 会话") {
                    state.openAIGlobalSearch()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("页内搜索") {
                    state.focusSearch()
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("聚焦文件列表") {
                    state.focusWorkspaceTable()
                }
                .keyboardShortcut("l", modifiers: .command)

                Button("工作区管理") {
                    state.switchTab(.workspaces)
                }
                .keyboardShortcut("1", modifiers: [.command, .shift])

                Button("最近历史") {
                    state.switchTab(.history)
                }
                .keyboardShortcut("2", modifiers: [.command, .shift])

                Button("AI 助手") {
                    state.switchTab(.ai)
                }
                .keyboardShortcut("3", modifiers: [.command, .shift])

                Divider()

                Button("切换侧边栏") {
                    state.toggleSidebar()
                }
                .keyboardShortcut("b", modifiers: .command)

                Button("刷新当前视图") {
                    if state.activeTab == .workspaces {
                        state.loadCurrentWorkspaceFiles()
                    } else if state.activeTab == .history {
                        state.refreshHistoryTab()
                    } else {
                        Task { _ = try? await state.ai.refreshRemoteModels() }
                    }
                }
                .keyboardShortcut("r", modifiers: .command)
            }

            CommandGroup(replacing: .help) {
                Button("使用帮助") {
                    state.showHelpSheet = true
                }
                .keyboardShortcut("?", modifiers: .command)

                Button("更新日志") {
                    state.showChangelogSheet = true
                }

                Divider()

                Button("反馈问题…") {
                    state.showFeedbackSheet = true
                }
            }
        }
    }
}
