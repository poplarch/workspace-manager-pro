import AppKit
import Combine
import SwiftUI
import WorkspaceManagerCore

enum NavTab: Int {
    case workspaces = 0
    case history = 1
    case ai = 2
}

enum FileSortColumn: String {
    case type, name, size, mtime, path
}

struct UndoRemoveItem {
    let workspace: String
    let removedPaths: [String]
    let previousOrder: [String]
    var trashUndo: TrashUndoRecord? = nil
}

final class AppState: ObservableObject {
    let repo: WorkspaceRepository
    let ai: AIController
    lazy var updateController: UpdateController = MainActor.assumeIsolated { UpdateController() }
    let hotkeyManager = GlobalHotkeyManager()
    let quickChatHotkeyManager = GlobalHotkeyManager()
    var statusBarController: StatusBarController?
    var quickChatController: QuickChatPanelController?
    weak var mainWindow: NSWindow?
    var preMaximizeFrame: NSRect? = nil

    @Published var activeTab: NavTab = .workspaces
    @Published var workspaces: [WorkspaceSummary] = []
    @Published var selectedWorkspaceName: String = ""
    @Published var selectedWorkspaceNames: Set<String> = []

    @Published var wsEntries: [FileEntry] = []
    @Published var filteredWsEntries: [FileEntry] = []
    @Published var selectedWsPaths: Set<String> = []
    @Published var wsFilterText: String = "" {
        didSet { applyWsFilter() }
    }

    @Published var historyEntries: [FileEntry] = []
    @Published var filteredHistoryEntries: [FileEntry] = []
    @Published var selectedHistoryPaths: Set<String> = []
    @Published var histFilterText: String = "" {
        didSet { scheduleHistoryFilter() }
    }
    @Published var historyCategory: HistoryFileCategory = {
        let raw = UserDefaults.standard.string(forKey: "WorkspaceManagerPro.historyCategory") ?? ""
        return HistoryFileCategory(rawValue: raw) ?? .documents
    }()
    var historyEntriesByCategory: [HistoryFileCategory: [FileEntry]] = [:]

    @Published var wsSidebarVisible: Bool = true
    @Published var histSidebarVisible: Bool = false
    @Published var autoOpenedSidebarForDrag: Bool = false
    @Published var sidebarWidth: CGFloat = 250
    @Published var titlebarHeight: CGFloat = 40
    var activeDraggedPaths: [String] = []

    @Published var sortPreviewActive: Bool = false
    @Published var sortColumn: FileSortColumn?
    @Published var sortAscending: Bool = true
    @Published var isGlobalWsSearchActive: Bool = false
    @Published var globalWsFallbackCount: Int = 0

    @Published var effectiveTheme: String = "light"
    @Published var statusMessage: String = "就绪 | 按 ⌘? 查看帮助 | 支持拖拽文件或 ⌘V 粘贴路径"

    @Published var showSettingsSheet: Bool = false
    @Published var settingsInitialPage: Int? = nil
    @Published var showHelpSheet: Bool = false
    @Published var showChangelogSheet: Bool = false
    @Published var showFeedbackSheet: Bool = false
    @Published var noteEditorTargetPaths: [String]? = nil
    @Published var noteEditorInitialText: String = ""
    @Published var saveHistorySheetActive: Bool = false
    @Published var renameWorkspaceTarget: String? = nil
    @Published var inlineEditingWorkspaceName: String? = nil
    @Published var renameDiskFileTarget: String? = nil
    @Published var focusFilterTrigger: Int = 0
    @Published var focusWsTableTrigger: Int = 0
    @Published var focusNewWorkspaceTrigger: Int = 0
    @Published var aiSidebarVisible: Bool = true
    @Published var aiComposerFocusTrigger: Int = 0
    @Published var quickChatFocusTrigger: Int = 0
    @Published var showCommandHints: Bool = false
    @Published var showAIGlobalSearch: Bool = false
    @Published var aiFindBarVisible: Bool = false
    @Published var aiFindQuery: String = ""
    @Published var aiFindFocusTrigger: Int = 0
    @Published var aiJumpToMessageId: UUID? = nil

    var palette: ThemePalette { ThemePalette.forTheme(effectiveTheme) }
    var fontSize: CGFloat { CGFloat(max(12, min(20, repo.config.fontSize))) }

    var missingPathsInCurrentWs: [String] {
        wsEntries.filter { !$0.exists }.map { $0.path }
    }

    var sidebarVisible: Bool {
        switch activeTab {
        case .workspaces: return wsSidebarVisible
        case .history: return histSidebarVisible
        case .ai: return aiSidebarVisible
        }
    }

    var undoStack: [UndoRemoveItem] = []
    var wsEntriesCache: [String: [FileEntry]] = [:]
    var configSaveWork: DispatchWorkItem?
    var workspaceLoadGeneration: [String: Int] = [:]
    var historyScanGeneration = 0
    var historyScanInFlight = false
    var autoSaveTimer: Timer?
    var historyTimer: Timer?
    var themeTimer: Timer?
    var filterDebounceWork: DispatchWorkItem?
    var appearanceObserver: NSKeyValueObservation?

    init() {
        let appDir = Bundle.main.bundleURL.deletingLastPathComponent()
        let repository = WorkspaceRepository(appDir: appDir)
        self.repo = repository
        self.ai = AIController(sessionDir: repository.sessionDir)
        self.sidebarWidth = CGFloat(max(160, min(600, repo.config.sidebarWidth)))
        self.ai.onOpenAISettingsRequested = { [weak self] in
            guard let self = self else { return }
            self.settingsInitialPage = SettingsTab.accounts.rawValue
            self.showSettingsSheet = true
            self.bringToFront()
        }
        self.ai.paletteProvider = { [weak self] in
            self?.palette ?? ThemePalette.forTheme("light")
        }
        seedDemoIfEmpty()
        refreshTheme()
        refreshWorkspaceList()
        if !repo.config.lastWorkspace.isEmpty, workspaces.contains(where: { $0.name == repo.config.lastWorkspace }) {
            selectWorkspace(repo.config.lastWorkspace)
        } else if let first = workspaces.first {
            selectWorkspace(first.name)
        }
        refreshHistoryTab(silent: true)
        setupTimers()
        registerGlobalHotkey()
        observeSystemAppearance()
    }

    private func observeSystemAppearance() {
        appearanceObserver = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.refreshTheme()
            }
        }
    }

    private func setupTimers() {
        let intervalMin = max(1, repo.config.autoSaveInterval)
        autoSaveTimer?.invalidate()
        autoSaveTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(intervalMin * 60), repeats: true) { [weak self] _ in
            self?.autoSaveSession()
        }

        historyTimer?.invalidate()
        historyTimer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            self?.refreshHistoryTab(silent: true)
        }

        themeTimer?.invalidate()
        themeTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.refreshTheme()
        }
    }

    func reconfigureTimers() {
        setupTimers()
    }

    func refreshTheme() {
        let isDarkSystem: () -> Bool = {
            let match = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua
        }
        let next = resolveEffectiveTheme(
            mode: repo.config.themeMode,
            darkStart: repo.config.darkStartHour,
            darkEnd: repo.config.darkEndHour,
            systemIsDark: isDarkSystem
        )
        if next != effectiveTheme {
            effectiveTheme = next
        }
        if let win = mainWindow {
            win.appearance = NSAppearance(named: next == "dark" ? .darkAqua : .aqua)
        }
    }

    func registerGlobalHotkey() {
        let hk = repo.config.globalHotkey
        _ = hotkeyManager.register(hotkey: hk) { [weak self] in
            self?.toggleMainWindow()
        }
    }

    func registerQuickChatHotkey() {
        let hk = ai.config.quickChatHotkey
        _ = quickChatHotkeyManager.register(hotkey: hk) { [weak self] in
            self?.quickChatController?.toggle()
        }
    }

    func sendFilesToAI(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        _ = ai.createNewSession(withPaths: paths)
        activeTab = .ai
        aiComposerFocusTrigger += 1
        bringToFront()
        updateWindowTitle()
    }

    private func seedDemoIfEmpty() {
        if repo.listWorkspaces().isEmpty {
            let demoURL = repo.wsURL("示例工作区")
            repo.saveFileList(url: demoURL, paths: [])
        }
    }
}

