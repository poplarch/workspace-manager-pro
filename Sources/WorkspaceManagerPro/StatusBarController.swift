import AppKit
import WorkspaceManagerCore

final class StatusBarController: NSObject {
    private var statusItem: NSStatusItem?
    private weak var appState: AppState?

    init(appState: AppState) {
        self.appState = appState
        super.init()
        setupStatusItem()
    }

    private func buildMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            let strokeColor = NSColor.black
            strokeColor.setStroke()

            // Outer workspace window frame (matching app icon silhouette)
            let framePath = NSBezierPath(roundedRect: NSRect(x: 2, y: 3.5, width: 14, height: 11), xRadius: 2.5, yRadius: 2.5)
            framePath.lineWidth = 1.4
            framePath.stroke()

            // Sidebar divider
            let divPath = NSBezierPath()
            divPath.lineWidth = 1.3
            divPath.move(to: NSPoint(x: 6.5, y: 3.5))
            divPath.line(to: NSPoint(x: 6.5, y: 14.5))
            divPath.stroke()

            // File lines in content area
            let linesPath = NSBezierPath()
            linesPath.lineWidth = 1.3
            linesPath.lineCapStyle = .round
            linesPath.move(to: NSPoint(x: 8.5, y: 10.5))
            linesPath.line(to: NSPoint(x: 13.5, y: 10.5))
            linesPath.move(to: NSPoint(x: 8.5, y: 7.5))
            linesPath.line(to: NSPoint(x: 12.5, y: 7.5))
            linesPath.stroke()

            return true
        }
        img.isTemplate = true
        return img
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = buildMenuBarIcon()
            button.toolTip = "工作区管理器 Pro"
        }
        self.statusItem = item
        rebuildMenu()
    }

    func rebuildMenu() {
        guard let appState = appState else { return }
        let menu = NSMenu()

        let hk = appState.repo.config.globalHotkey.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedHK = Self.parseMenuShortcut(hk)
        let toggleItem = MenuHelper.item(
            "显示 / 隐藏主界面",
            symbol: "macwindow",
            target: self,
            action: #selector(handleToggleMain),
            keyEquivalent: parsedHK?.key ?? "",
            modifiers: parsedHK?.mods ?? []
        )
        menu.addItem(toggleItem)

        let aiHK = appState.ai.config.quickChatHotkey.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedAIHK = Self.parseMenuShortcut(aiHK)
        let quickChatItem = MenuHelper.item(
            "快速提问 (AI)",
            symbol: "sparkles",
            target: self,
            action: #selector(handleToggleQuickChat),
            keyEquivalent: parsedAIHK?.key ?? "",
            modifiers: parsedAIHK?.mods ?? []
        )
        menu.addItem(quickChatItem)

        menu.addItem(.separator())

        let hasPinned = appState.workspaces.contains { $0.isPinned }

        // 快速启动工作区 (N)
        let quickMenu = NSMenu()
        if appState.workspaces.isEmpty {
            let empty = NSMenuItem(title: "(无可用工作区)", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            quickMenu.addItem(empty)
        } else {
            for ws in appState.workspaces {
                let mi = MenuHelper.item(
                    "\(ws.name)  (\(ws.fileCount) 项)",
                    symbol: ws.isPinned ? "pin.fill" : nil,
                    reserveIconSpace: hasPinned,
                    target: self,
                    action: #selector(handleLaunchWorkspace(_:))
                )
                mi.representedObject = ws.name
                quickMenu.addItem(mi)
            }
        }
        let quickRoot = MenuHelper.item("快速启动工作区 (\(appState.workspaces.count))", symbol: "play.fill")
        quickRoot.submenu = quickMenu
        menu.addItem(quickRoot)

        // 切换至工作区
        let switchMenu = NSMenu()
        if appState.workspaces.isEmpty {
            let empty = NSMenuItem(title: "(无可用工作区)", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            switchMenu.addItem(empty)
        } else {
            for ws in appState.workspaces {
                let mi = NSMenuItem(title: ws.name, action: #selector(handleSwitchWorkspace(_:)), keyEquivalent: "")
                mi.target = self
                mi.representedObject = ws.name
                if ws.isPinned {
                    mi.attributedTitle = MenuHelper.attributedTitleTrailing(ws.name, symbol: "pin.fill")
                }
                if ws.name == appState.selectedWorkspaceName {
                    mi.state = .on
                }
                switchMenu.addItem(mi)
            }
        }
        let switchRoot = MenuHelper.item("切换至工作区", symbol: "sidebar.left")
        switchRoot.submenu = switchMenu
        menu.addItem(switchRoot)

        let restoreItem = MenuHelper.item(
            "恢复最近会话",
            symbol: "bolt.fill",
            target: self,
            action: #selector(handleRestoreLast)
        )
        menu.addItem(restoreItem)

        menu.addItem(.separator())

        let settingsItem = MenuHelper.item(
            "设置...",
            symbol: "gearshape",
            target: self,
            action: #selector(handleOpenSettings)
        )
        menu.addItem(settingsItem)

        // 更多选项
        let moreMenu = NSMenu()
        let openDirItem = MenuHelper.item(
            "打开数据目录",
            symbol: "folder",
            target: self,
            action: #selector(handleOpenDataDir)
        )
        moreMenu.addItem(openDirItem)

        let autoItem = MenuHelper.item(
            "开机自启动",
            reserveIconSpace: true,
            target: self,
            action: #selector(handleToggleAutostart)
        )
        autoItem.state = AutostartHelper.isEnabled() ? .on : .off
        moreMenu.addItem(autoItem)

        moreMenu.addItem(.separator())

        let restartItem = MenuHelper.item(
            "重启应用",
            symbol: "arrow.clockwise",
            target: self,
            action: #selector(handleRestart)
        )
        moreMenu.addItem(restartItem)

        let moreRoot = MenuHelper.item("更多选项", symbol: "ellipsis.circle")
        moreRoot.submenu = moreMenu
        menu.addItem(moreRoot)

        menu.addItem(.separator())

        let quitItem = MenuHelper.item(
            "退出软件",
            symbol: "power",
            target: self,
            action: #selector(handleQuit),
            keyEquivalent: "q",
            modifiers: [.command]
        )
        menu.addItem(quitItem)

        statusItem?.menu = menu
    }

    private static func parseMenuShortcut(_ raw: String) -> (key: String, mods: NSEvent.ModifierFlags)? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s != "禁用" else { return nil }
        let parts = s.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        var mods: NSEvent.ModifierFlags = []
        var keyStr: String?
        for tok in parts {
            switch tok {
            case "ctrl", "control": mods.insert(.control)
            case "cmd", "command", "win", "super": mods.insert(.command)
            case "alt", "option": mods.insert(.option)
            case "shift": mods.insert(.shift)
            case "space": keyStr = " "
            default:
                if tok.count == 1 {
                    keyStr = tok
                }
            }
        }
        guard let k = keyStr, !mods.isEmpty else { return nil }
        return (k, mods)
    }

    @objc private func handleToggleMain() {
        appState?.toggleMainWindow()
    }

    @objc private func handleToggleQuickChat() {
        appState?.quickChatController?.toggle()
    }

    @objc private func handleLaunchWorkspace(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        appState?.launchWorkspace(named: name)
    }

    @objc private func handleSwitchWorkspace(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        appState?.selectWorkspace(name)
        appState?.activeTab = .workspaces
        appState?.bringToFront()
    }

    @objc private func handleRestoreLast() {
        appState?.bringToFront()
        appState?.restoreAutosavedSession()
    }

    @objc private func handleOpenSettings() {
        appState?.bringToFront()
        appState?.showSettingsSheet = true
    }

    @objc private func handleOpenDataDir() {
        guard let dir = appState?.repo.sessionDir else { return }
        NSWorkspace.shared.open(dir)
    }

    @objc private func handleToggleAutostart() {
        AutostartHelper.toggle()
        rebuildMenu()
    }

    @objc private func handleRestart() {
        let bundleURL = Bundle.main.bundleURL
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-n", bundleURL.path]
        try? task.run()
        appState?.quitApp()
    }

    @objc private func handleQuit() {
        appState?.quitApp()
    }
}

enum AutostartHelper {
    private static let label = "com.yangfan.workspacemanager.pro"
    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static func isEnabled() -> Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func toggle() {
        let fm = FileManager.default
        if isEnabled() {
            try? fm.removeItem(at: plistURL)
            return
        }
        guard let exe = Bundle.main.executablePath else { return }
        try? fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [exe],
            "RunAtLoad": true
        ]
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: plistURL)
        }
    }
}
