import AppKit
import SwiftUI
import WorkspaceManagerCore

struct FollowUpSuggestionsBar: View {
    let suggestions: [String]
    let pal: ThemePalette
    let fontSize: CGFloat
    let onSelect: (String, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Color(hex: pal.accent))
                Text("猜你想问（点击填入可编辑 · ⌘点击直接发送）")
                    .font(.system(size: max(10.5, fontSize - 3), weight: .medium))
                    .foregroundColor(Color(hex: pal.textMuted))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(suggestions, id: \.self) { question in
                        Button {
                            let sendNow = NSApp.currentEvent?.modifierFlags.contains(.command) == true
                            onSelect(question, sendNow)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.turn.down.right")
                                    .font(.system(size: 10))
                                    .foregroundColor(Color(hex: pal.accent))
                                Text(question)
                                    .font(.system(size: max(11.5, fontSize - 2)))
                                    .foregroundColor(Color(hex: pal.text))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(hex: pal.bgCard))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color(hex: pal.accent).opacity(pal.isDark ? 0.38 : 0.25), lineWidth: 1)
                            )
                            .cornerRadius(14)
                        }
                        .buttonStyle(.plain)
                        .help("点击填入输入框编辑：\(question)")
                    }
                }
            }
        }
    }
}

struct FlowWrapChips: View {
    let attachments: [AIAttachment]
    let pal: ThemePalette
    let fontSize: CGFloat
    let removable: Bool
    let onRemove: (AIAttachment) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachments) { att in
                    let isImg = att.exists && AttachmentThumbnailHelper.isImageFile(att.path)
                    let thumb = isImg ? AttachmentThumbnailHelper.thumbnail(for: att.path, maxPixelSize: 96) : nil

                    HStack(spacing: 6) {
                        Button {
                            AttachmentPreviewPanelController.shared.preview(attachment: att)
                        } label: {
                            HStack(spacing: 7) {
                                if let thumb = thumb {
                                    Image(nsImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 34, height: 34)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5)
                                                .stroke(Color(hex: pal.borderLight), lineWidth: 1)
                                        )
                                } else if att.exists {
                                    Image(nsImage: AttachmentThumbnailHelper.fileIcon(for: att.path))
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 24, height: 24)
                                } else {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 14))
                                        .foregroundColor(Color(hex: pal.danger))
                                        .frame(width: 24, height: 24)
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(att.name)
                                        .font(.system(size: max(11, fontSize - 2), weight: .medium))
                                        .foregroundColor(Color(hex: att.exists ? pal.text : pal.danger))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(maxWidth: isImg ? 130 : 175, alignment: .leading)
                                    Text(att.exists ? (att.isDirectory ? "文件夹" : att.sizeStr) : "文件不存在")
                                        .font(.system(size: 10))
                                        .foregroundColor(Color(hex: att.exists ? pal.textMuted : pal.danger))
                                        .lineLimit(1)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!att.exists)

                        if removable {
                            Button {
                                onRemove(att)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(hex: pal.textMuted))
                            }
                            .buttonStyle(.plain)
                            .help("移除附件")
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(hex: pal.badgeBg))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: pal.borderLight), lineWidth: 1))
                    .cornerRadius(8)
                    .help(att.exists ? "点击预览：\(att.name)\n\(att.path)" : "文件不存在：\(att.path)")
                }
            }
        }
    }
}

struct ScrollPositionBridge: NSViewRepresentable {
    let onAttachScrollView: (NSScrollView) -> Void
    let onScrollChanged: (CGFloat, Bool) -> Void
    let onScrollUp: () -> Void
    let onDocumentHeightChanged: () -> Void
    var onScrollChangedWithView: ((NSScrollView, CGFloat, Bool) -> Void)? = nil
    var onUserScroll: (() -> Void)? = nil

    func makeNSView(context: Context) -> NSView {
        let view = ScrollDetectNSView()
        view.onAttachScrollView = onAttachScrollView
        view.onScrollChanged = onScrollChanged
        view.onScrollUp = onScrollUp
        view.onDocumentHeightChanged = onDocumentHeightChanged
        view.onScrollChangedWithView = onScrollChangedWithView
        view.onUserScroll = onUserScroll
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let v = nsView as? ScrollDetectNSView else { return }
        v.onAttachScrollView = onAttachScrollView
        v.onScrollChanged = onScrollChanged
        v.onScrollUp = onScrollUp
        v.onDocumentHeightChanged = onDocumentHeightChanged
        v.onScrollChangedWithView = onScrollChangedWithView
        v.onUserScroll = onUserScroll
    }

    private final class ScrollDetectNSView: NSView {
        var onAttachScrollView: ((NSScrollView) -> Void)?
        var onScrollChanged: ((CGFloat, Bool) -> Void)?
        var onScrollUp: (() -> Void)?
        var onDocumentHeightChanged: (() -> Void)?
        var onScrollChangedWithView: ((NSScrollView, CGFloat, Bool) -> Void)?
        var onUserScroll: (() -> Void)?
        private var wheelMonitor: Any?
        private var boundsObserver: NSObjectProtocol?
        private var docFrameObserver: NSObjectProtocol?
        private var lastDocHeight: CGFloat = 0

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                // Attach synchronously when available to eliminate the 1-frame flash at y = 0.
                attachScrollViewIfNeeded()
                DispatchQueue.main.async { [weak self] in
                    self?.attachScrollViewIfNeeded()
                }
                if wheelMonitor == nil {
                    wheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] ev in
                        guard let self = self,
                              let win = self.window,
                              ev.window === win,
                              abs(ev.scrollingDeltaY) > 0.5 else {
                            return ev
                        }
                        let pt = self.convert(ev.locationInWindow, from: nil)
                        if self.bounds.contains(pt) {
                            let scrolledUp = ev.scrollingDeltaY > 2
                            DispatchQueue.main.async {
                                self.onUserScroll?()
                                if scrolledUp {
                                    self.onScrollUp?()
                                }
                            }
                        }
                        return ev
                    }
                }
            } else {
                cleanup()
            }
        }

        private func attachScrollViewIfNeeded() {
            guard let sv = enclosingScrollView else { return }
            let firstAttach = (boundsObserver == nil)
            if firstAttach {
                onAttachScrollView?(sv)
                sv.contentView.postsBoundsChangedNotifications = true
                boundsObserver = NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification,
                    object: sv.contentView,
                    queue: .main
                ) { [weak self, weak sv] _ in
                    guard let self = self, let sv = sv, let docView = sv.documentView else { return }
                    let y = sv.contentView.bounds.origin.y
                    let atBottom = SessionScrollPolicy.isAtBottom(
                        y: y,
                        documentHeight: docView.bounds.height,
                        viewportHeight: sv.contentView.bounds.height
                    )
                    DispatchQueue.main.async {
                        self.onScrollChanged?(y, atBottom)
                        self.onScrollChangedWithView?(sv, y, atBottom)
                    }
                }
            }
            if docFrameObserver == nil, let docView = sv.documentView {
                docView.postsFrameChangedNotifications = true
                lastDocHeight = docView.bounds.height
                docFrameObserver = NotificationCenter.default.addObserver(
                    forName: NSView.frameDidChangeNotification,
                    object: docView,
                    queue: .main
                ) { [weak self, weak docView] _ in
                    guard let self = self, let docView = docView else { return }
                    let h = docView.bounds.height
                    if abs(h - self.lastDocHeight) > 4 {
                        self.lastDocHeight = h
                        self.onDocumentHeightChanged?()
                    }
                }
            }
        }

        private func cleanup() {
            if let m = wheelMonitor {
                NSEvent.removeMonitor(m)
                wheelMonitor = nil
            }
            if let obs = boundsObserver {
                NotificationCenter.default.removeObserver(obs)
                boundsObserver = nil
            }
            if let obs = docFrameObserver {
                NotificationCenter.default.removeObserver(obs)
                docFrameObserver = nil
            }
        }

        deinit {
            cleanup()
        }
    }
}
