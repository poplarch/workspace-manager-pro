import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WorkspaceManagerCore

final class QuickChatPanelController: NSObject, NSWindowDelegate {
    private var panel: QuickChatPanel?
    weak var appState: AppState?
    private var isProgrammaticResize = false
    private var lastExpandedState: Bool? = nil
    private var outsideClickMonitor: Any?
    private var insideClickMonitor: Any?

    init(appState: AppState) {
        self.appState = appState
        super.init()
    }

    deinit {
        removeOutsideClickMonitor()
    }

    func toggle() {
        if let p = panel, p.isVisible {
            close()
        } else {
            show()
        }
    }

    func show() {
        guard let state = appState else { return }
        Task { @MainActor in
            WebKitWarmup.warmUpIfNeeded()
        }
        let expanded = !state.ai.quickMessages.isEmpty || state.ai.quickStreaming || state.ai.quickError != nil
        let hasAttachments = !state.ai.quickAttachments.isEmpty
        if panel == nil {
            let w = CGFloat(max(560, state.ai.config.quickChatWidth))
            let h: CGFloat = expanded ? CGFloat(max(380, state.ai.config.quickChatHeight)) : (hasAttachments ? 218 : 168)
            let p = QuickChatPanel(
                contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                styleMask: [.titled, .fullSizeContentView, .closable, .resizable, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.delegate = self
            p.minSize = NSSize(width: 560, height: 168)
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.isMovableByWindowBackground = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.standardWindowButton(.closeButton)?.isHidden = true
            p.standardWindowButton(.miniaturizeButton)?.isHidden = true
            p.standardWindowButton(.zoomButton)?.isHidden = true
            p.onEscapePressed = { [weak self] in
                self?.close()
            }
            let view = QuickChatPanelView(
                state: state,
                onClose: { [weak self] in self?.close() },
                onOpenInMain: { [weak self] in
                    self?.close()
                    state.ai.promoteQuickChatToMain()
                    state.activeTab = .ai
                    state.bringToFront()
                },
                onExpandedStateChanged: { [weak self] isExpanded in
                    self?.updatePanelExpansion(isExpanded)
                }
            )
            p.contentView = NSHostingView(rootView: view)
            self.panel = p
            self.lastExpandedState = expanded
        }

        if let p = panel {
            updatePanelExpansion(expanded, animated: false)
            let mouseLoc = NSEvent.mouseLocation
            let activeScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) }) ?? NSScreen.main
            if let screen = activeScreen {
                let vf = screen.visibleFrame
                let x = vf.midX - p.frame.width / 2
                let topMargin = min(170, vf.height * 0.15)
                let topAnchor = vf.maxY - topMargin
                let y = max(vf.minY + 24, topAnchor - p.frame.height)
                p.setFrameOrigin(NSPoint(x: x, y: y))
            }
            p.orderFrontRegardless()
            p.makeKeyAndOrderFront(nil)
            state.quickChatFocusTrigger += 1
            installOutsideClickMonitor()
        }
    }

    func close() {
        removeOutsideClickMonitor()
        panel?.orderOut(nil)
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.hideIfBlurShouldDismiss()
            }
        }
        insideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            Task { @MainActor in
                self?.hideIfPointerOutsideQuickChat()
            }
            return event
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        if let monitor = insideClickMonitor {
            NSEvent.removeMonitor(monitor)
            insideClickMonitor = nil
        }
    }

    @MainActor
    private func hideIfBlurShouldDismiss() {
        guard let state = appState,
              state.ai.config.quickChatHideOnBlur,
              panel?.isVisible == true else { return }
        close()
    }

    @MainActor
    private func hideIfPointerOutsideQuickChat() {
        guard let state = appState,
              state.ai.config.quickChatHideOnBlur,
              let panel, panel.isVisible else { return }
        let point = NSEvent.mouseLocation
        if panel.frame.contains(point) { return }
        if Self.pointerIsInPreview(point) { return }
        close()
    }

    @MainActor
    private static func keyWindowIsPreview(_ window: NSWindow?) -> Bool {
        AttachmentPreviewPanelController.shared.owns(window)
            || MermaidPreviewPanelController.shared.owns(window)
            || MediaPlayerPanelController.shared.owns(window)
            || WebPreviewPanelController.shared.owns(window)
    }

    @MainActor
    private static func pointerIsInPreview(_ point: NSPoint) -> Bool {
        AttachmentPreviewPanelController.shared.containsScreenPoint(point)
            || MermaidPreviewPanelController.shared.containsScreenPoint(point)
            || MediaPlayerPanelController.shared.containsScreenPoint(point)
            || WebPreviewPanelController.shared.containsScreenPoint(point)
    }

    private func updatePanelExpansion(_ expanded: Bool, animated: Bool = true) {
        guard let p = panel, let state = appState else { return }
        if lastExpandedState == expanded && animated { return }
        lastExpandedState = expanded

        let screen = p.screen ?? NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = QuickChatLayoutPolicy.panelSize(
            expanded: expanded,
            hasAttachments: !state.ai.quickAttachments.isEmpty,
            needsSetupCard: !state.ai.geminiReady && !state.ai.grokReady,
            desiredWidth: CGFloat(state.ai.config.quickChatWidth),
            desiredExpandedHeight: CGFloat(state.ai.config.quickChatHeight),
            visibleScreenSize: vf.size
        )
        let targetW = size.width
        let targetH = size.height
        var frame = p.frame
        let topY = frame.maxY
        frame.size = NSSize(width: targetW, height: targetH)
        frame.origin.y = topY - targetH
        if frame.minY < vf.minY + 20 {
            frame.origin.y = vf.minY + 20
        }
        isProgrammaticResize = true
        p.setFrame(frame, display: true, animate: animated)
        isProgrammaticResize = false
    }

    func windowDidResize(_ notification: Notification) {
        guard !isProgrammaticResize,
              let p = panel,
              let state = appState,
              lastExpandedState == true else { return }
        state.ai.saveQuickChatPanelSize(width: Double(p.frame.width), height: Double(p.frame.height))
    }

    func windowDidResignKey(_ notification: Notification) {
        guard appState?.ai.config.quickChatHideOnBlur == true else { return }
        Task { @MainActor in
            guard let state = self.appState,
                  state.ai.config.quickChatHideOnBlur,
                  let panel = self.panel,
                  panel.isVisible else { return }
            let key = NSApp.keyWindow
            if key === panel || Self.keyWindowIsPreview(key) { return }
            self.close()
        }
    }
}

private final class QuickChatLocalState: ObservableObject {
    @Published var inputHeight: CGFloat = 24
    @Published var isDropTargeted: Bool = false
    @Published var isAtTop: Bool = true
    @Published var isAtBottom: Bool = true
    @Published var showJumpControls: Bool = false
    @Published var isHoveringJumpButtons: Bool = false
    @Published var hoveredJumpButton: String? = nil
    var jumpHideWorkItem: DispatchWorkItem? = nil

    func triggerJumpControlsAutoHide() {
        jumpHideWorkItem?.cancel()
        if !showJumpControls {
            showJumpControls = true
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isHoveringJumpButtons else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.showJumpControls = false
            }
        }
        jumpHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }
}

struct QuickChatPanelView: View {
    @ObservedObject var state: AppState
    @ObservedObject var ai: AIController
    let onClose: () -> Void
    let onOpenInMain: () -> Void
    let onExpandedStateChanged: (Bool) -> Void

    @StateObject private var local = QuickChatLocalState()

    init(
        state: AppState,
        onClose: @escaping () -> Void,
        onOpenInMain: @escaping () -> Void,
        onExpandedStateChanged: @escaping (Bool) -> Void
    ) {
        self.state = state
        self.ai = state.ai
        self.onClose = onClose
        self.onOpenInMain = onOpenInMain
        self.onExpandedStateChanged = onExpandedStateChanged
    }

    var body: some View {
        let pal = state.palette
        let readFontSize = max(13.5, state.fontSize)
        let isExpanded = !ai.quickMessages.isEmpty || ai.quickStreaming || ai.quickError != nil
        let needsSetupCard = !ai.geminiReady && !ai.grokReady

        VStack(spacing: 0) {
            // Top bar: Search/Ask input
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(hex: pal.accent))

                MultilineChatInputView(
                    text: $ai.quickPrompt,
                    measuredHeight: $local.inputHeight,
                    placeholder: UXDisplayHelpers.quickChatPlaceholder,
                    fontSize: max(14.5, state.fontSize + 0.5),
                    textColorHex: pal.textStrong,
                    placeholderColorHex: pal.textMuted,
                    minHeight: 24,
                    maxHeight: 96,
                    focusTrigger: state.quickChatFocusTrigger,
                    onSubmit: {
                        ai.sendQuickChat()
                    },
                    onEscape: {
                        if ai.quickPrompt.isEmpty {
                            onClose()
                        } else {
                            ai.quickPrompt = ""
                        }
                    },
                    onPasteFiles: { paths in
                        ai.appendQuickAttachments(paths)
                    }
                )
                .frame(height: local.inputHeight)

                if ai.quickStreaming {
                    Button {
                        ai.stopQuickChat()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(Color(hex: pal.danger))
                    }
                    .buttonStyle(.plain)
                    .help("停止生成")
                } else {
                    HStack(spacing: 4) {
                        ForEach(AIProvider.allCases.filter { provider in ai.chatModelChoices.contains(where: { $0.provider == provider }) }, id: \.self) { provider in
                            let selected = provider == ai.config.provider
                            Button {
                                guard let first = ai.chatModelChoices.first(where: { $0.provider == provider }) else { return }
                                let current = provider == .grok ? ai.config.grokModelId : ai.activeGeminiModelId(for: nil)
                                let modelId = ai.chatModelChoices.contains(where: { $0.provider == provider && $0.modelId == current }) ? current : first.modelId
                                ai.selectChatModel(provider: provider, modelId: modelId)
                            } label: {
                                Text(provider.displayName)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(Color(hex: selected ? pal.accentText : pal.textSec))
                                    .padding(.horizontal, 6)
                                    .frame(height: 18)
                                    .background(Color(hex: selected ? pal.accentTint : pal.bgElevated))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(provider.displayName)
                        }
                    }
                    Picker("", selection: Binding(
                        get: {
                            let provider = ai.config.provider
                            let modelId = provider == .grok ? ai.config.grokModelId : ai.activeGeminiModelId(for: nil)
                            return "\(provider.rawValue)|\(modelId)"
                        },
                        set: { raw in
                            let parts = raw.split(separator: "|", maxSplits: 1).map(String.init)
                            guard parts.count == 2, let provider = AIProvider(rawValue: parts[0]) else { return }
                            ai.selectChatModel(provider: provider, modelId: parts[1])
                        }
                    )) {
                        ForEach(ai.chatModelChoices.filter { $0.provider == ai.config.provider }) { choice in
                            Text(choice.displayName).tag(choice.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 175)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(hex: pal.bgCard))

            if !ai.quickAttachments.isEmpty {
                FlowWrapChips(
                    attachments: ai.quickAttachments,
                    pal: pal,
                    fontSize: state.fontSize,
                    removable: true
                ) { att in
                    ai.removeQuickAttachment(att.id)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                .background(Color(hex: pal.bgCard))
            }

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1)

            // Body: Only shown when expanded (or when AI setup is needed)
            if isExpanded || needsSetupCard {
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 12) {
                        Color.clear.frame(height: 1).id("QC_TOP")
                        if let err = ai.quickError {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(Color(hex: pal.danger))
                                Text(err)
                                    .font(.system(size: max(12.5, state.fontSize - 1)))
                                    .foregroundColor(Color(hex: pal.danger))
                                    .textSelection(.enabled)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: pal.dangerBg))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.dangerBorder), lineWidth: 1))
                            .cornerRadius(8)
                        }

                        if ai.quickMessages.isEmpty && !ai.quickStreaming && ai.quickError == nil {
                            if needsSetupCard {
                                HStack(spacing: 8) {
                                    Label("尚未配置可用的 AI 连接", systemImage: "exclamationmark.triangle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Color(hex: pal.danger))
                                    Spacer()
                                    Button("前往配置") {
                                        onClose()
                                        state.settingsInitialPage = SettingsTab.accounts.rawValue
                                        state.showSettingsSheet = true
                                    }
                                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 11.5, height: 24))
                                }
                                .padding(10)
                                .background(Color(hex: pal.dangerBg))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.dangerBorder), lineWidth: 1))
                                .cornerRadius(8)
                            }
                        } else {
                            ForEach(ai.quickMessages) { msg in
                                Group {
                                    if msg.role == .user {
                                    HStack {
                                        Spacer(minLength: 48)
                                        VStack(alignment: .trailing, spacing: 6) {
                                            if !msg.attachments.isEmpty {
                                                FlowWrapChips(
                                                    attachments: msg.attachments,
                                                    pal: pal,
                                                    fontSize: state.fontSize,
                                                    removable: false
                                                ) { _ in }
                                            }
                                            Text(msg.content)
                                                .font(.system(size: readFontSize))
                                                .foregroundColor(Color(hex: pal.textStrong))
                                                .textSelection(.enabled)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Color(hex: pal.accentTint))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10)
                                                .stroke(Color(hex: pal.accent).opacity(pal.isDark ? 0.45 : 0.30), lineWidth: 1)
                                        )
                                        .cornerRadius(10)
                                    }
                                } else {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if !msg.thinking.isEmpty {
                                            let grokSummary = msg.modelId.lowercased().contains("grok")
                                            let live = msg.id == ai.quickMessages.last?.id && ai.quickStreaming && msg.content.isEmpty
                                            let title = live
                                                ? "\(grokSummary ? "思考摘要" : "思考中")（\(msg.thinking.count) 字）..."
                                                : "\(grokSummary ? "思考摘要" : "思考过程")（\(msg.thinking.count) 字）"
                                            DisclosureGroup(title) {
                                                MarkdownTextView(
                                                    text: msg.thinking,
                                                    palette: pal,
                                                    fontSize: max(12, readFontSize - 1.5),
                                                    textColorHex: pal.textSec,
                                                    isStreaming: live
                                                )
                                                .padding(.top, 4)
                                            }
                                            .font(.system(size: max(12, readFontSize - 1.5), weight: .medium))
                                            .foregroundColor(Color(hex: pal.textSec))
                                            .padding(8)
                                            .background(Color(hex: pal.bgWin))
                                            .cornerRadius(8)
                                        }

                                        if msg.content.isEmpty && ai.quickStreaming {
                                            Text("正在思考...")
                                                .font(.system(size: readFontSize))
                                                .foregroundColor(Color(hex: pal.textSec))
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        } else {
                                            MarkdownTextView(
                                                text: msg.content,
                                                palette: pal,
                                                fontSize: readFontSize,
                                                textColorHex: pal.isDark ? nil : "#2B3038",
                                                isStreaming: msg.id == ai.quickMessages.last?.id && ai.quickStreaming
                                            )
                                        }

                                        if !msg.sources.isEmpty {
                                            ScrollView(.horizontal, showsIndicators: false) {
                                                HStack(spacing: 6) {
                                                    ForEach(msg.sources) { src in
                                                        if let url = URL(string: src.url) {
                                                            Button {
                                                                WebPreviewPanelController.shared.show(url: url, palette: pal)
                                                            } label: {
                                                                HStack(spacing: 4) {
                                                                    Image(systemName: "globe")
                                                                        .font(.system(size: 10))
                                                                    Text(src.title)
                                                                        .lineLimit(1)
                                                                }
                                                                .font(.system(size: 11))
                                                                .foregroundColor(Color(hex: pal.accentText))
                                                                .padding(.horizontal, 7)
                                                                .padding(.vertical, 3)
                                                                .background(Color(hex: pal.accentTint))
                                                                .cornerRadius(5)
                                                            }
                                                            .buttonStyle(.plain)
                                                        }
                                                    }
                                                }
                                            }
                                            .padding(.top, 2)
                                        }
                                    }
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color(hex: pal.isDark ? pal.bgCard : "#FBFBF8"))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                                    .cornerRadius(10)

                                    if msg.id == ai.quickMessages.last?.id && !ai.quickStreaming {
                                        if ai.isGeneratingQuickFollowUps {
                                            HStack(spacing: 6) {
                                                ProgressView()
                                                    .controlSize(.small)
                                                    .scaleEffect(0.7)
                                                Text("正在生成猜你想问...")
                                                    .font(.system(size: max(11, state.fontSize - 2.5)))
                                                    .foregroundColor(Color(hex: pal.textMuted))
                                            }
                                            .padding(.top, 4)
                                        } else if !ai.quickFollowUpSuggestions.isEmpty {
                                            FollowUpSuggestionsBar(
                                                suggestions: ai.quickFollowUpSuggestions,
                                                pal: pal,
                                                fontSize: state.fontSize
                                            ) { question, sendNow in
                                                ai.applySuggestedQuestion(question, toQuickChat: true, sendImmediately: sendNow)
                                                if !sendNow {
                                                    state.quickChatFocusTrigger += 1
                                                }
                                            }
                                            .padding(.top, 4)
                                        }
                                    }
                                }
                                }
                                .id(msg.id)
                            }
                        }

                        Color.clear.frame(height: 1).id("QC_BOTTOM")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        ScrollPositionBridge(
                            onAttachScrollView: { _ in },
                            onScrollChanged: { y, atBottom in
                                let atTop = y <= 24
                                if local.isAtTop != atTop { local.isAtTop = atTop }
                                if local.isAtBottom != atBottom { local.isAtBottom = atBottom }
                                local.triggerJumpControlsAutoHide()
                            },
                            onScrollUp: {},
                            onDocumentHeightChanged: {}
                        )
                    )
                }

                    if !ai.quickMessages.isEmpty {
                        let showTopBtn = !local.isAtTop && (local.showJumpControls || local.isHoveringJumpButtons)
                        let showBottomBtn = !local.isAtBottom && (local.showJumpControls || local.isHoveringJumpButtons)

                        if showTopBtn || showBottomBtn {
                            VStack(alignment: .trailing, spacing: 8) {
                                if showTopBtn {
                                    HStack(spacing: 6) {
                                        if local.hoveredJumpButton == "top" {
                                            Text("回到顶部")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundColor(Color(hex: pal.textStrong))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Color(hex: pal.bgCard).opacity(0.96))
                                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                                                .cornerRadius(6)
                                                .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
                                                .allowsHitTesting(false)
                                                .transition(.opacity)
                                        }
                                        Button {
                                            withAnimation(.easeOut(duration: 0.2)) {
                                                proxy.scrollTo("QC_TOP", anchor: .top)
                                            }
                                        } label: {
                                            Image(systemName: "arrow.up.to.line")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundColor(Color(hex: local.hoveredJumpButton == "top" ? pal.accentText : pal.textSec))
                                                .frame(width: 28, height: 28)
                                                .background(Color(hex: pal.bgCard).opacity(0.94))
                                                .overlay(Circle().stroke(Color(hex: local.hoveredJumpButton == "top" ? pal.accent : pal.border), lineWidth: 1))
                                                .clipShape(Circle())
                                                .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
                                        }
                                        .buttonStyle(.plain)
                                        .onHover { hovering in
                                            local.hoveredJumpButton = hovering ? "top" : (local.hoveredJumpButton == "top" ? nil : local.hoveredJumpButton)
                                        }
                                        .help("回到顶部")
                                    }
                                }

                                if showBottomBtn {
                                    HStack(spacing: 6) {
                                        if local.hoveredJumpButton == "bottom" {
                                            Text("回到底部")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundColor(Color(hex: pal.textStrong))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Color(hex: pal.bgCard).opacity(0.96))
                                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: pal.border), lineWidth: 1))
                                                .cornerRadius(6)
                                                .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
                                                .allowsHitTesting(false)
                                                .transition(.opacity)
                                        }
                                        Button {
                                            withAnimation(.easeOut(duration: 0.2)) {
                                                proxy.scrollTo("QC_BOTTOM", anchor: .bottom)
                                            }
                                        } label: {
                                            Image(systemName: "arrow.down.to.line")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundColor(Color(hex: local.hoveredJumpButton == "bottom" ? pal.accentText : pal.textSec))
                                                .frame(width: 28, height: 28)
                                                .background(Color(hex: pal.bgCard).opacity(0.94))
                                                .overlay(Circle().stroke(Color(hex: local.hoveredJumpButton == "bottom" ? pal.accent : pal.border), lineWidth: 1))
                                                .clipShape(Circle())
                                                .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
                                        }
                                        .buttonStyle(.plain)
                                        .onHover { hovering in
                                            local.hoveredJumpButton = hovering ? "bottom" : (local.hoveredJumpButton == "bottom" ? nil : local.hoveredJumpButton)
                                        }
                                        .help("回到底部")
                                    }
                                }
                            }
                            .onHover { hovering in
                                local.isHoveringJumpButtons = hovering
                                if !hovering {
                                    local.hoveredJumpButton = nil
                                    local.triggerJumpControlsAutoHide()
                                }
                            }
                            .padding(.trailing, 24)
                            .padding(.bottom, 16)
                            .transition(.opacity)
                        }
                    }
                }
                .onChange(of: ai.quickMessages.count) { _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        guard let userMsgId = ai.quickMessages.last(where: { $0.role == .user })?.id else { return }
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(userMsgId, anchor: .top)
                        }
                    }
                }
            }
            .background(Color(hex: pal.isDark ? pal.bgWin : "#F4F5F6"))

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1)
            } // end if isExpanded || needsSetupCard

            // Footer
            HStack(spacing: 10) {
                let qcProvider = ai.config.provider
                let qcModelId = qcProvider == .grok ? ai.config.grokModelId : ai.activeGeminiModelId(for: nil)
                let qcThinkingChoices = ai.supportedThinkingLevels(for: qcProvider, modelId: qcModelId)
                if !qcThinkingChoices.isEmpty {
                    Picker("思考", selection: Binding(
                        get: {
                            let cur = qcProvider == .grok ? ai.config.grokThinkingLevel : ai.config.thinkingLevel
                            return cur.clamped(to: qcThinkingChoices)
                        },
                        set: { ai.setDefaultThinkingLevel($0) }
                    )) {
                        ForEach(qcThinkingChoices) { lvl in
                            Text("思考: \(lvl.displayName)").tag(lvl)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 108)
                }

                Button {
                    ai.setWebSearchEnabled(!ai.config.webSearchEnabled)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                            .font(.system(size: 11))
                        Text("联网")
                            .font(.system(size: 12, weight: ai.config.webSearchEnabled ? .semibold : .regular))
                    }
                    .foregroundColor(Color(hex: ai.config.webSearchEnabled ? pal.accentText : pal.textSec))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: ai.config.webSearchEnabled ? pal.accentTint : pal.bgWin))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(hex: ai.config.webSearchEnabled ? pal.accent : pal.borderLight).opacity(ai.config.webSearchEnabled ? 0.5 : 1), lineWidth: 1)
                    )
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help("联网搜索开关")

                Spacer()

                if ai.quickMessages.isEmpty {
                    Text("⌘V 粘贴 · ↩ 发送 · Esc 隐藏")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: pal.textMuted))
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    Button("清空") {
                        ai.clearQuickChat()
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                }

                if let lastReply = ai.quickMessages.last(where: { $0.role == .assistant && !$0.content.isEmpty })?.content {
                    Button("复制富文本") {
                        MarkdownClipboardHelper.copyRichText(lastReply, fontSize: max(13.5, state.fontSize))
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))

                    Button("复制 Markdown") {
                        MarkdownClipboardHelper.copyMarkdown(lastReply)
                    }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 26))
                }

                Button("在主窗口继续") {
                    onOpenInMain()
                }
                .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12, height: 26))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(hex: pal.bgCard))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: (isExpanded || needsSetupCard) ? pal.bgWin : pal.bgCard))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(hex: pal.accent), lineWidth: local.isDropTargeted ? 2 : 0)
        )
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(pal.isDark ? .dark : .light)
        .onDrop(of: [UTType.fileURL], isTargeted: $local.isDropTargeted) { providers in
            handleFileDrop(providers: providers)
            return true
        }
        .onAppear {
            DispatchQueue.main.async {
                state.quickChatFocusTrigger += 1
            }
        }
        .onChange(of: isExpanded) { expanded in
            onExpandedStateChanged(expanded)
        }
        .onChange(of: ai.quickAttachments.isEmpty) { _ in
            onExpandedStateChanged(isExpanded)
        }
    }

    private func handleFileDrop(providers: [NSItemProvider]) {
        for provider in providers {
            guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { continue }
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let direct = item as? URL {
                    url = direct
                } else if let str = item as? String {
                    url = URL(string: str)
                }
                guard let path = url?.path else { return }
                DispatchQueue.main.async {
                    ai.appendQuickAttachments([path])
                }
            }
        }
    }
}
