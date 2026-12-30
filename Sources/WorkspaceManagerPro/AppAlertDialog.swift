import AppKit
import SwiftUI
import WorkspaceManagerCore

enum AppAlertTone {
    case info
    case warning
    case destructive
    case accent

    func defaultSymbol() -> String {
        switch self {
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .destructive: return "trash.fill"
        case .accent: return "sparkles"
        }
    }

    func badgeColor(palette: ThemePalette) -> Color {
        switch self {
        case .info: return Color(hex: "#3B82F6")
        case .warning: return Color(hex: "#F59E0B")
        case .destructive: return Color(hex: "#EF4444")
        case .accent: return Color(hex: palette.accent)
        }
    }
}

enum AppAlertButtonRole {
    case cancel
    case secondary
    case primary
    case destructive
}

struct AppAlertButton: Identifiable {
    let id = UUID()
    let title: String
    let role: AppAlertButtonRole
    let action: () -> Void

    init(_ title: String, role: AppAlertButtonRole, action: @escaping () -> Void = {}) {
        self.title = title
        self.role = role
        self.action = action
    }
}

struct AppAlertConfig {
    let tone: AppAlertTone
    let symbol: String
    let title: String
    let message: String
    let detail: String?
    let width: CGFloat
    let buttons: [AppAlertButton]

    init(
        tone: AppAlertTone,
        symbol: String? = nil,
        title: String,
        message: String,
        detail: String? = nil,
        width: CGFloat = 410,
        buttons: [AppAlertButton]
    ) {
        self.tone = tone
        self.symbol = symbol ?? tone.defaultSymbol()
        self.title = title
        self.message = message
        self.detail = detail
        self.width = width
        self.buttons = buttons
    }
}

enum AppAlertPresenter {
    @MainActor private static var activeHolders: [ObjectIdentifier: AlertSessionHolder] = [:]

    static func show(palette: ThemePalette, config: AppAlertConfig) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                showOnMain(palette: palette, config: config)
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    showOnMain(palette: palette, config: config)
                }
            }
        }
    }

    @MainActor
    private static func showOnMain(palette: ThemePalette, config: AppAlertConfig) {
        let signature = "\(config.title)|\(config.message)|\(config.detail ?? "")"
        if activeHolders.values.contains(where: {
            AlertHostPolicy.shouldSuppressDuplicate(activeSignature: $0.signature, incomingSignature: signature)
        }) {
            return
        }

        let (mode, windowsById) = resolvePresentation()
        let hostWindow: NSWindow?
        let anchorWindow: NSWindow?
        switch mode {
        case .attachSheet(let hostId):
            hostWindow = windowsById[hostId]
            anchorWindow = nil
        case .floatingCentered(let anchorId):
            hostWindow = nil
            anchorWindow = anchorId.flatMap { windowsById[$0] }
        }

        let panel = AppAlertPanel(
            contentRect: NSRect(x: 0, y: 0, width: config.width, height: 180),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.level = .modalPanel
        panel.collectionBehavior = [.transient, .fullScreenAuxiliary]

        let holder = AlertSessionHolder(
            panel: panel,
            host: hostWindow,
            anchor: anchorWindow,
            signature: signature
        )
        let key = ObjectIdentifier(panel)
        activeHolders[key] = holder

        let rootView = AppAlertDialogView(
            palette: palette,
            config: config,
            onSelect: { button in
                holder.dismiss {
                    activeHolders.removeValue(forKey: key)
                    button.action()
                }
            }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let finalSize = NSSize(
            width: config.width,
            height: max(150, fitting.height)
        )
        panel.setContentSize(finalSize)
        panel.invalidateShadow()

        holder.onEscape = {
            if let cancelBtn = config.buttons.first(where: { $0.role == .cancel }) {
                holder.dismiss {
                    activeHolders.removeValue(forKey: key)
                    cancelBtn.action()
                }
            } else if config.buttons.count == 1 {
                let only = config.buttons[0]
                holder.dismiss {
                    activeHolders.removeValue(forKey: key)
                    only.action()
                }
            }
        }

        if let hostWindow {
            hostWindow.beginSheet(panel) { _ in }
        } else {
            let screen = anchorWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first
            let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            let targetFrame = AlertHostPolicy.centeredFrame(
                panelSize: finalSize,
                anchorFrame: anchorWindow?.frame,
                visibleScreenFrame: visible
            )
            panel.setFrame(targetFrame, display: true)
            if let anchorWindow {
                anchorWindow.addChildWindow(panel, ordered: .above)
                holder.observeAnchorClose {
                    activeHolders.removeValue(forKey: key)
                }
            }
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Convenience for single-button informational/warning alerts.
    static func info(
        palette: ThemePalette,
        tone: AppAlertTone = .info,
        symbol: String? = nil,
        title: String,
        message: String,
        detail: String? = nil,
        buttonTitle: String = "确定",
        onDismiss: @escaping () -> Void = {}
    ) {
        show(
            palette: palette,
            config: AppAlertConfig(
                tone: tone,
                symbol: symbol,
                title: title,
                message: message,
                detail: detail,
                buttons: [AppAlertButton(buttonTitle, role: .primary, action: onDismiss)]
            )
        )
    }

    /// Convenience for standard Cancel + Confirm/Destructive dialogs.
    static func confirm(
        palette: ThemePalette,
        tone: AppAlertTone,
        symbol: String? = nil,
        title: String,
        message: String,
        detail: String? = nil,
        width: CGFloat = 410,
        cancelTitle: String = "取消",
        confirmTitle: String,
        isDestructive: Bool = false,
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        show(
            palette: palette,
            config: AppAlertConfig(
                tone: tone,
                symbol: symbol,
                title: title,
                message: message,
                detail: detail,
                width: width,
                buttons: [
                    AppAlertButton(cancelTitle, role: .cancel, action: onCancel),
                    AppAlertButton(confirmTitle, role: isDestructive ? .destructive : .primary, action: onConfirm)
                ]
            )
        )
    }

    @MainActor
    private static func resolvePresentation() -> (AlertPresentationMode, [Int: NSWindow]) {
        var ordered: [NSWindow] = []
        var seen = Set<ObjectIdentifier>()
        let rawList: [NSWindow?] = [NSApp.keyWindow, NSApp.mainWindow] + NSApp.windows.map { Optional($0) }
        for item in rawList {
            guard let win = item else { continue }
            let oid = ObjectIdentifier(win)
            if seen.insert(oid).inserted {
                ordered.append(win)
            }
            // Ensure any attachedSheet chain is also registered even if absent from NSApp.windows order
            var child = win.attachedSheet
            while let sheet = child {
                let sOid = ObjectIdentifier(sheet)
                if seen.insert(sOid).inserted {
                    ordered.append(sheet)
                }
                child = sheet.attachedSheet
            }
        }

        var idByOid: [ObjectIdentifier: Int] = [:]
        var winById: [Int: NSWindow] = [:]
        for (idx, win) in ordered.enumerated() {
            idByOid[ObjectIdentifier(win)] = idx
            winById[idx] = win
        }

        let descriptors = ordered.enumerated().map { idx, win in
            AlertHostCandidate(
                id: idx,
                isVisible: win.isVisible,
                isWorker: win.identifier?.rawValue == WindowSelectionPolicy.workerWindowIdentifier,
                isAlertPanel: win is AppAlertPanel,
                width: win.frame.width,
                height: win.frame.height,
                attachedSheetId: win.attachedSheet.flatMap { idByOid[ObjectIdentifier($0)] },
                frame: win.frame
            )
        }
        return (AlertHostPolicy.decide(candidates: descriptors), winById)
    }
}

private final class AppAlertPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

@MainActor
private final class AlertSessionHolder {
    let panel: AppAlertPanel
    weak var host: NSWindow?
    weak var anchor: NSWindow?
    let signature: String
    private var dismissed = false
    private var closeObserver: NSObjectProtocol?
    var onEscape: (() -> Void)? {
        didSet { panel.onEscape = onEscape }
    }

    init(panel: AppAlertPanel, host: NSWindow?, anchor: NSWindow?, signature: String) {
        self.panel = panel
        self.host = host
        self.anchor = anchor
        self.signature = signature
    }

    func observeAnchorClose(onClosed: @escaping () -> Void) {
        guard let anchor else { return }
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: anchor,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.dismissed else { return }
                self.dismiss {
                    onClosed()
                }
            }
        }
    }

    func dismiss(completion: @escaping () -> Void) {
        guard !dismissed else { return }
        dismissed = true
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
            self.closeObserver = nil
        }
        if let host, host.sheets.contains(panel) {
            host.endSheet(panel)
            DispatchQueue.main.async {
                completion()
            }
        } else {
            if let anchor {
                anchor.removeChildWindow(panel)
            }
            panel.orderOut(nil)
            DispatchQueue.main.async {
                completion()
            }
        }
    }
}

private struct AppAlertDialogView: View {
    let palette: ThemePalette
    let config: AppAlertConfig
    let onSelect: (AppAlertButton) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Body (matches SettingsDialogView / UpdateDialogView / HelpDialogView / RecentlyDeleted)
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: config.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .background(config.tone.badgeColor(palette: palette))
                    .cornerRadius(9)

                VStack(alignment: .leading, spacing: 5) {
                    Text(config.title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textStrong))
                        .fixedSize(horizontal: false, vertical: true)

                    Text(config.message)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(hex: palette.textSec))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)

                    if let detail = config.detail, !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(detail)
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(Color(hex: palette.textSec))
                            .lineSpacing(2.5)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: palette.bgCard))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color(hex: palette.borderLight), lineWidth: 1)
                            )
                            .cornerRadius(8)
                            .padding(.top, 3)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 18)

            Rectangle()
                .fill(Color(hex: palette.divider))
                .frame(height: 1)

            HStack(spacing: 8) {
                if config.buttons.count >= 3, let cancelBtn = config.buttons.first(where: { $0.role == .cancel }) {
                    renderButton(cancelBtn)
                    Spacer(minLength: 8)
                    ForEach(config.buttons.filter { $0.role != .cancel }) { btn in
                        renderButton(btn)
                    }
                } else {
                    Spacer(minLength: 8)
                    ForEach(config.buttons) { btn in
                        renderButton(btn)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Color(hex: palette.bgCard))
        }
        .frame(width: config.width)
        .background(Color(hex: palette.isDark ? palette.bgCard : "#FAFAFB"))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(hex: palette.borderLight), lineWidth: 1)
        )
        .preferredColorScheme(palette.isDark ? .dark : .light)
    }

    @ViewBuilder
    private func renderButton(_ button: AppAlertButton) -> some View {
        switch button.role {
        case .cancel:
            Button(button.title) { onSelect(button) }
                .buttonStyle(CardButtonStyle(palette: palette, fontSize: 12.5, height: 28))
                .keyboardShortcut(.cancelAction)
        case .secondary:
            Button(button.title) { onSelect(button) }
                .buttonStyle(CardButtonStyle(palette: palette, fontSize: 12.5, height: 28))
        case .primary:
            Button(button.title) { onSelect(button) }
                .buttonStyle(PrimaryButtonStyle(palette: palette, fontSize: 12.5, height: 28))
                .keyboardShortcut(.defaultAction)
        case .destructive:
            Button(button.title) { onSelect(button) }
                .buttonStyle(SolidDangerButtonStyle(palette: palette, fontSize: 12.5, height: 28))
        }
    }
}
