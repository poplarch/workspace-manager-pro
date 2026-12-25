import AppKit
import SwiftUI
import WebKit
import WorkspaceManagerCore

// MARK: - Streaming Media (YouTube / Bilibili) Preview Card & On-Demand Player

// MediaProvider, ParsedMediaLink, and MediaLinkParser are provided by WorkspaceManagerCore.

struct MediaPreviewCardView: View {
    let media: ParsedMediaLink
    let palette: ThemePalette
    let fontSize: CGFloat

    @StateObject private var thumbLoader = MarkdownImageLoaderState()

    var body: some View {
        HStack(spacing: 12) {
            Button {
                MediaPlayerPanelController.shared.play(media: media)
            } label: {
                ZStack {
                    if let img = thumbLoader.image {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: media.provider == .youtube
                                ? [Color(hex: "#282828"), Color(hex: "#141414")]
                                : [Color(hex: "#1E2D3D"), Color(hex: "#111A24")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }

                    Circle()
                        .fill(Color.black.opacity(0.62))
                        .frame(width: 34, height: 34)
                    Image(systemName: "play.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.white)
                        .offset(x: 1)
                }
                .frame(width: 140, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: palette.borderLight), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("点击在浮窗中播放")

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(media.provider.rawValue)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(media.provider == .youtube ? Color.red : Color(hex: palette.accentText))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            (media.provider == .youtube ? Color.red.opacity(0.12) : Color(hex: palette.accentTint))
                        )
                        .cornerRadius(4)

                    Text(media.videoId)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(Color(hex: palette.textMuted))
                }

                Text(media.title)
                    .font(.system(size: max(12.5, fontSize - 1), weight: .semibold))
                    .foregroundColor(Color(hex: palette.textStrong))
                    .lineLimit(2)

                HStack(spacing: 10) {
                    Button {
                        MediaPlayerPanelController.shared.play(media: media)
                    } label: {
                        Label("浮窗播放", systemImage: "play.rectangle.fill")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(Color(hex: palette.accentText))
                    }
                    .buttonStyle(.plain)

                    if let dest = URL(string: media.originalURL) {
                        Button {
                            NSWorkspace.shared.open(dest)
                        } label: {
                            Label("浏览器打开", systemImage: "safari")
                                .font(.system(size: 11.5))
                                .foregroundColor(Color(hex: palette.textSec))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color(hex: palette.bgCard))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color(hex: palette.borderLight), lineWidth: 1))
        .cornerRadius(9)
        .onAppear {
            if let thumb = media.thumbnailURL {
                thumbLoader.loadIfNeeded(url: thumb)
            }
        }
    }
}

final class MediaPlayerPanelController: NSObject, NSWindowDelegate {
    static let shared = MediaPlayerPanelController()

    private var panel: NSPanel?
    private var webView: WKWebView?
    private var titleLabel: NSTextField?
    private var currentURL: URL?

    var isPanelVisible: Bool {
        panel?.isVisible == true
    }

    func owns(_ window: NSWindow?) -> Bool {
        guard let window, let panel else { return false }
        return window === panel
    }

    func containsScreenPoint(_ point: NSPoint) -> Bool {
        guard let panel, panel.isVisible else { return false }
        return panel.frame.contains(point)
    }

    func play(media: ParsedMediaLink) {
        currentURL = URL(string: media.originalURL)
        ensurePanel()
        titleLabel?.stringValue = "\(media.provider.rawValue) · \(media.title)"
        switch media.provider {
        case .youtube:
            if let watchURL = URL(string: media.originalURL) {
                webView?.load(URLRequest(url: watchURL))
            }
        case .bilibili:
            let html = """
            <!doctype html>
            <html>
            <head>
            <meta charset="utf-8">
            <meta name="referrer" content="strict-origin-when-cross-origin">
            <style>
              html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
              iframe { width: 100%; height: 100%; border: 0; }
            </style>
            </head>
            <body>
            <iframe
              src="\(media.embedURL)"
              referrerpolicy="strict-origin-when-cross-origin"
              allow="autoplay; fullscreen"
              allowfullscreen>
            </iframe>
            </body>
            </html>
            """
            webView?.loadHTMLString(html, baseURL: URL(string: "https://www.bilibili.com"))
        }
        if let p = panel {
            if !p.isVisible { p.center() }
            p.orderFrontRegardless()
            p.makeKeyAndOrderFront(nil)
        }
    }

    private func ensurePanel() {
        if panel != nil { return }
        let p = MediaEscPanel(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 560),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.title = "视频预览"
        p.minSize = NSSize(width: 480, height: 320)
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.delegate = self

        let root = NSView(frame: p.contentView?.bounds ?? .zero)
        root.autoresizingMask = [.width, .height]

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: "")
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false

        let browserBtn = NSButton(title: "在浏览器打开", target: self, action: #selector(openInBrowser))
        browserBtn.bezelStyle = .rounded
        browserBtn.controlSize = .small
        browserBtn.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(label)
        header.addSubview(browserBtn)

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        let cfg = WKWebViewConfiguration()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"
        wv.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(header)
        root.addSubview(divider)
        root.addSubview(wv)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 40),

            label.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: browserBtn.leadingAnchor, constant: -10),

            browserBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),
            browserBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            divider.topAnchor.constraint(equalTo: header.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            wv.topAnchor.constraint(equalTo: divider.bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            wv.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        p.contentView = root
        self.panel = p
        self.webView = wv
        self.titleLabel = label
    }

    @objc private func openInBrowser() {
        guard let url = currentURL else { return }
        NSWorkspace.shared.open(url)
    }

    func windowWillClose(_ notification: Notification) {
        webView?.loadHTMLString("", baseURL: nil)
    }
}

private final class MediaEscPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}


// MARK: - LaTeX Math Block View (KaTeX Offline WKWebView)

