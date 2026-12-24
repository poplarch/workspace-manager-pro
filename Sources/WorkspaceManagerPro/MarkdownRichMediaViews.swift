import AppKit
import SwiftUI
import WebKit
import WorkspaceManagerCore

// MARK: - Remote / Local Image Loader & Block View

private enum MarkdownImageCache {
    static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 80
        return c
    }()

    static func loadImage(from rawURL: String) async -> NSImage? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let cached = cache.object(forKey: trimmed as NSString) {
            return cached
        }

        if trimmed.hasPrefix("/") || trimmed.hasPrefix("file://") {
            let path = trimmed.hasPrefix("file://")
                ? (URL(string: trimmed)?.path ?? trimmed)
                : trimmed
            if let img = NSImage(contentsOfFile: path) {
                cache.setObject(img, forKey: trimmed as NSString)
                return img
            }
            return nil
        }

        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let img = NSImage(data: data) else {
                return nil
            }
            cache.setObject(img, forKey: trimmed as NSString)
            return img
        } catch {
            return nil
        }
    }
}

private final class MarkdownImageLoaderState: ObservableObject {
    @Published var image: NSImage? = nil
    @Published var isLoading: Bool = true
    @Published var failed: Bool = false
    private var loadedURL: String = ""

    func loadIfNeeded(url: String) {
        guard loadedURL != url else { return }
        loadedURL = url
        isLoading = true
        failed = false
        Task {
            let img = await MarkdownImageCache.loadImage(from: url)
            await MainActor.run {
                self.image = img
                self.isLoading = false
                self.failed = (img == nil)
            }
        }
    }
}

struct MarkdownImageBlockView: View {
    let alt: String
    let url: String
    let palette: ThemePalette
    let fontSize: CGFloat

    @StateObject private var loader = MarkdownImageLoaderState()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let img = loader.image {
                Button {
                    let parsedURL: URL? = url.hasPrefix("/") ? URL(fileURLWithPath: url) : URL(string: url)
                    AttachmentPreviewPanelController.shared.previewImage(
                        img,
                        title: alt.isEmpty ? (parsedURL?.lastPathComponent ?? "图片预览") : alt,
                        sourceURL: parsedURL
                    )
                } label: {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(
                            maxWidth: min(780, max(320, img.size.width)),
                            maxHeight: 560,
                            alignment: .leading
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color(hex: palette.borderLight), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help("点击查看大图")

                if !alt.isEmpty {
                    Text(alt)
                        .font(.system(size: max(11, fontSize - 2.5)))
                        .foregroundColor(Color(hex: palette.textMuted))
                }
            } else if loader.isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(alt.isEmpty ? "正在加载图片..." : "正在加载图片：\(alt)")
                        .font(.system(size: max(11.5, fontSize - 2)))
                        .foregroundColor(Color(hex: palette.textMuted))
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(hex: palette.bgCard))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: palette.borderLight), lineWidth: 1))
                .cornerRadius(8)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.system(size: 13))
                        .foregroundColor(Color(hex: palette.icon))
                    if let dest = URL(string: url) {
                        Link(alt.isEmpty ? url : alt, destination: dest)
                            .font(.system(size: max(12, fontSize - 1.5)))
                            .foregroundColor(Color(hex: palette.accent))
                            .lineLimit(1)
                    } else {
                        Text(alt.isEmpty ? url : "\(alt) (\(url))")
                            .font(.system(size: max(12, fontSize - 1.5)))
                            .foregroundColor(Color(hex: palette.textSec))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(hex: palette.bgCard))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: palette.borderLight), lineWidth: 1))
                .cornerRadius(8)
            }
        }
        .onAppear {
            loader.loadIfNeeded(url: url)
        }
        .onChange(of: url) { newURL in
            loader.loadIfNeeded(url: newURL)
        }
    }
}

// MARK: - Mermaid Flowchart / Diagram Renderer

private final class CachedMermaidSVG: NSObject {
    let code: String
    let isDark: Bool
    let svg: String
    let height: CGFloat

    init(code: String, isDark: Bool, svg: String, height: CGFloat) {
        self.code = code
        self.isDark = isDark
        self.svg = svg
        self.height = height
    }
}

private enum MermaidSVGCache {
    static let cache: NSCache<NSString, CachedMermaidSVG> = {
        let c = NSCache<NSString, CachedMermaidSVG>()
        c.countLimit = 120
        return c
    }()

    static func key(code: String, isDark: Bool) -> NSString {
        "\(isDark ? 1 : 0)|\(code.count)|\(code.hashValue)" as NSString
    }

    static func get(code: String, isDark: Bool) -> CachedMermaidSVG? {
        guard let entry = cache.object(forKey: key(code: code, isDark: isDark)),
              entry.code == code,
              entry.isDark == isDark else {
            return nil
        }
        return entry
    }

    static func set(code: String, isDark: Bool, svg: String, height: CGFloat) {
        let entry = CachedMermaidSVG(code: code, isDark: isDark, svg: svg, height: height)
        cache.setObject(entry, forKey: key(code: code, isDark: isDark))
    }
}

private final class MermaidCardState: ObservableObject {
    @Published var showSource: Bool = false
    @Published var renderedHeight: CGFloat = 180
    @Published var renderFailed: Bool = false
    @Published var copied: Bool = false
}

struct MermaidDiagramCardView: View {
    let code: String
    let palette: ThemePalette
    let fontSize: CGFloat

    @StateObject private var state = MermaidCardState()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: palette.accent))
                Text("Mermaid 图表")
                    .font(.system(size: max(10.5, fontSize - 3), weight: .semibold))
                    .foregroundColor(Color(hex: palette.textSec))

                Spacer()

                if !state.renderFailed {
                    Button {
                        MermaidPreviewPanelController.shared.show(code: code, palette: palette)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 10))
                            Text("放大查看")
                        }
                        .font(.system(size: max(10.5, fontSize - 3)))
                        .foregroundColor(Color(hex: palette.textSec))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(hex: palette.bgWin).opacity(0.6))
                        .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help("在独立可缩放窗口中查看大图")
                }

                Button {
                    state.showSource.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: state.showSource ? "eye" : "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 10))
                        Text(state.showSource ? "查看图表" : "查看源码")
                    }
                    .font(.system(size: max(10.5, fontSize - 3)))
                    .foregroundColor(Color(hex: palette.textSec))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(hex: palette.bgWin).opacity(0.6))
                    .cornerRadius(5)
                }
                .buttonStyle(.plain)

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    state.copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        state.copied = false
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: state.copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10))
                        Text(state.copied ? "已复制" : "复制")
                    }
                    .font(.system(size: max(10.5, fontSize - 3)))
                    .foregroundColor(Color(hex: state.copied ? palette.accentText : palette.textSec))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(hex: palette.bgWin).opacity(0.6))
                    .cornerRadius(5)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(hex: palette.bgCard))

            Rectangle()
                .fill(Color(hex: palette.divider))
                .frame(height: 1)

            if state.showSource || state.renderFailed {
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(code)
                        .font(.system(size: max(11.5, fontSize - 1.5), design: .monospaced))
                        .foregroundColor(Color(hex: palette.text))
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Color(hex: palette.isDark ? "#12151B" : "#F8F9FB"))
            }

            let cachedHeight = MermaidSVGCache.get(code: code, isDark: palette.isDark)?.height
            MermaidWebView(
                code: code,
                isDark: palette.isDark,
                onHeightChanged: { h in
                    state.renderedHeight = max(120, min(2400, h))
                },
                onRenderFailed: { failed in
                    state.renderFailed = failed
                }
            )
            .frame(height: (state.showSource || state.renderFailed) ? 0 : (cachedHeight.map { max(120, min(2400, $0)) } ?? state.renderedHeight))
            .opacity((state.showSource || state.renderFailed) ? 0 : 1)
            .clipped()
            .background(Color(hex: palette.isDark ? "#12151B" : "#FFFFFF"))
        }
        .onChange(of: code) { _ in
            if state.renderFailed {
                state.renderFailed = false
            }
        }
        .onChange(of: palette.isDark) { _ in
            if state.renderFailed {
                state.renderFailed = false
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(hex: palette.borderLight), lineWidth: 1)
        )
    }
}

@MainActor
enum WebKitWarmup {
    private static var didWarmUp = false
    private static var warmupWebView: WKWebView?

    static func warmUpIfNeeded() {
        guard !didWarmUp else { return }
        didWarmUp = true
        DispatchQueue.global(qos: .utility).async {
            _ = MermaidWebView.cachedMermaidJS
            _ = KaTeXWebView.cachedKatexAssets
        }
        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        wv.loadHTMLString("<!doctype html><html><body></body></html>", baseURL: nil)
        warmupWebView = wv
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            warmupWebView = nil
        }
    }
}

private final class PassThroughScrollWKWebView: WKWebView {
    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) {
            if let outer = enclosingScrollView {
                outer.scrollWheel(with: event)
                return
            }
            if let next = nextResponder {
                next.scrollWheel(with: event)
                return
            }
        }
        super.scrollWheel(with: event)
    }
}

private struct MermaidWebView: NSViewRepresentable {
    let code: String
    let isDark: Bool
    let onHeightChanged: (CGFloat) -> Void
    let onRenderFailed: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let ucc = WKUserContentController()
        ucc.add(context.coordinator, name: "mermaidBridge")

        let cfg = WKWebViewConfiguration()
        cfg.userContentController = ucc

        let webView = PassThroughScrollWKWebView(frame: .zero, configuration: cfg)
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView
        context.coordinator.scheduleLoad(code: code, isDark: isDark) {
            loadHTML(into: webView, context: context)
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastCode != code || context.coordinator.lastIsDark != isDark {
            context.coordinator.scheduleLoad(code: code, isDark: isDark) {
                loadHTML(into: webView, context: context)
            }
        }
    }

    fileprivate static func locateMermaidJS() -> URL? {
        if let bundled = Bundle.main.url(forResource: "mermaid.min", withExtension: "js") {
            return bundled
        }
        let devURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/mermaid.min.js")
        if FileManager.default.fileExists(atPath: devURL.path) {
            return devURL
        }
        let sourceRelURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/mermaid.min.js")
        if FileManager.default.fileExists(atPath: sourceRelURL.path) {
            return sourceRelURL
        }
        return nil
    }

    fileprivate static let cachedMermaidJS: String? = {
        guard let url = locateMermaidJS() else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }()

    fileprivate static func mermaidExtraCSS(isDark: Bool) -> String {
        let labelBg = isDark ? "rgba(18, 21, 27, 0.92)" : "rgba(255, 255, 255, 0.94)"
        let labelColor = isDark ? "#CBD5E1" : "#334155"
        return """
          #diagram .node rect, #diagram .node polygon {
            rx: 8px; ry: 8px;
          }
          #diagram .edgeLabel {
            font-size: 12px !important;
            color: \(labelColor) !important;
          }
          #diagram .labelBkg {
            background-color: \(labelBg) !important;
            border-radius: 6px !important;
          }
          #diagram .edgeLabel p {
            margin: 0 !important;
            padding: 0 !important;
            color: \(labelColor) !important;
          }
          #diagram .edgeLabel span {
            color: \(labelColor) !important;
          }
          #diagram .edgeLabel text, #diagram .edgeLabel tspan {
            fill: \(labelColor) !important;
          }
          #diagram .cluster rect {
            rx: 10px; ry: 10px;
          }
        """
    }

    fileprivate static func mermaidInitOptions(isDark: Bool) -> String {
        if isDark {
            return """
            {
              startOnLoad: false,
              theme: 'base',
              securityLevel: 'loose',
              flowchart: { curve: 'basis', padding: 14, nodeSpacing: 42, rankSpacing: 50, htmlLabels: true },
              themeVariables: {
                darkMode: true,
                background: '#12151B',
                fontFamily: '-apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif',
                fontSize: '13.5px',
                primaryColor: '#1E293B',
                primaryTextColor: '#E2E8F0',
                primaryBorderColor: '#475569',
                secondaryColor: '#172030',
                secondaryTextColor: '#CBD5E1',
                tertiaryColor: '#0F172A',
                tertiaryTextColor: '#CBD5E1',
                lineColor: '#94A3B8',
                textColor: '#E2E8F0',
                labelTextColor: '#CBD5E1',
                edgeLabelBackground: '#12151B',
                clusterBkg: '#161B22',
                clusterBorder: '#30363D'
              }
            }
            """
        } else {
            return """
            {
              startOnLoad: false,
              theme: 'base',
              securityLevel: 'loose',
              flowchart: { curve: 'basis', padding: 14, nodeSpacing: 42, rankSpacing: 50, htmlLabels: true },
              themeVariables: {
                darkMode: false,
                background: '#FFFFFF',
                fontFamily: '-apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif',
                fontSize: '13.5px',
                primaryColor: '#EFF6FF',
                primaryTextColor: '#1E293B',
                primaryBorderColor: '#60A5FA',
                secondaryColor: '#F8FAFC',
                secondaryTextColor: '#334155',
                tertiaryColor: '#F1F5F9',
                tertiaryTextColor: '#334155',
                lineColor: '#64748B',
                textColor: '#1E293B',
                labelTextColor: '#334155',
                edgeLabelBackground: '#FFFFFF',
                clusterBkg: '#F8FAFC',
                clusterBorder: '#CBD5E1'
              }
            }
            """
        }
    }

    private func loadHTML(into webView: WKWebView, context: Context) {
        let codeSnapshot = code
        let isDarkSnapshot = isDark
        context.coordinator.lastCode = codeSnapshot
        context.coordinator.lastIsDark = isDarkSnapshot
        context.coordinator.activeRenderID += 1
        let renderID = context.coordinator.activeRenderID

        let bgHex = isDark ? "#12151B" : "#FFFFFF"
        let extraCSS = Self.mermaidExtraCSS(isDark: isDark)

        // Fast path: reuse cached SVG without loading/executing 3.4 MB mermaid.min.js
        if let cached = MermaidSVGCache.get(code: code, isDark: isDark) {
            let cachedHTML = """
            <!doctype html>
            <html>
            <head>
            <meta charset="utf-8">
            <style>
              html, body {
                margin: 0; padding: 14px 16px;
                background: \(bgHex);
                overflow-x: auto; overflow-y: hidden;
                font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
              }
              #diagram { display: flex; justify-content: center; }
              #diagram svg { max-width: 100%; height: auto; }
              \(extraCSS)
            </style>
            </head>
            <body>
            <div id="diagram">\(cached.svg)</div>
            </body>
            </html>
            """
            webView.loadHTMLString(cachedHTML, baseURL: nil)
            let h = cached.height
            DispatchQueue.main.async {
                self.onRenderFailed(false)
                self.onHeightChanged(h)
            }
            return
        }

        let base64Code = Data(code.utf8).base64EncodedString()
        let initOptions = Self.mermaidInitOptions(isDark: isDark)

        let scriptTag: String
        if let jsSource = Self.cachedMermaidJS {
            scriptTag = "<script>\(jsSource)</script>"
        } else {
            scriptTag = #"<script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>"#
        }

        let html = """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
          html, body {
            margin: 0; padding: 14px 16px;
            background: \(bgHex);
            overflow-x: auto; overflow-y: hidden;
            font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
          }
          #diagram { display: flex; justify-content: center; }
          #diagram svg { max-width: 100%; height: auto; }
          \(extraCSS)
        </style>
        \(scriptTag)
        </head>
        <body>
        <div id="diagram"></div>
        <script>
        (async function() {
          try {
            if (typeof mermaid === 'undefined') {
              window.webkit.messageHandlers.mermaidBridge.postMessage({ type: 'error' });
              return;
            }
            const bin = atob('\(base64Code)');
            const bytes = new Uint8Array(bin.length);
            for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
            const raw = new TextDecoder('utf-8').decode(bytes);
            mermaid.initialize(\(initOptions));
            const { svg } = await mermaid.render('mmd_' + Date.now(), raw);
            document.getElementById('diagram').innerHTML = svg;
            requestAnimationFrame(() => {
              const h = Math.ceil(document.body.scrollHeight);
              window.webkit.messageHandlers.mermaidBridge.postMessage({ type: 'height', value: h, svg: svg, renderID: \(renderID) });
            });
          } catch (e) {
            window.webkit.messageHandlers.mermaidBridge.postMessage({ type: 'error', renderID: \(renderID) });
          }
        })();
        </script>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var parent: MermaidWebView
        weak var webView: WKWebView?
        var lastCode: String = ""
        var lastIsDark: Bool = false
        var activeRenderID: Int = 0
        private var pendingWork: DispatchWorkItem?

        init(_ parent: MermaidWebView) {
            self.parent = parent
        }

        func scheduleLoad(code: String, isDark: Bool, action: @escaping () -> Void) {
            pendingWork?.cancel()
            activeRenderID += 1
            lastCode = code
            lastIsDark = isDark
            if MermaidSVGCache.get(code: code, isDark: isDark) != nil {
                action()
                return
            }
            let work = DispatchWorkItem(block: action)
            pendingWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String else { return }
            let msgRenderID = dict["renderID"] as? Int
            DispatchQueue.main.async {
                if let rid = msgRenderID, rid != self.activeRenderID {
                    return
                }
                let code = self.parent.code
                let isDark = self.parent.isDark
                if type == "height", let val = dict["value"] as? Double {
                    let h = CGFloat(val)
                    if let svg = dict["svg"] as? String, !svg.isEmpty {
                        MermaidSVGCache.set(code: code, isDark: isDark, svg: svg, height: h)
                    }
                    self.parent.onRenderFailed(false)
                    self.parent.onHeightChanged(h)
                } else if type == "error" {
                    self.parent.onRenderFailed(true)
                }
            }
        }
    }
}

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

private final class CachedKaTeXHeight: NSObject {
    let latex: String
    let isDark: Bool
    let fontSize: CGFloat
    let height: CGFloat

    init(latex: String, isDark: Bool, fontSize: CGFloat, height: CGFloat) {
        self.latex = latex
        self.isDark = isDark
        self.fontSize = fontSize
        self.height = height
    }
}

private enum KaTeXHeightCache {
    static let cache: NSCache<NSString, CachedKaTeXHeight> = {
        let c = NSCache<NSString, CachedKaTeXHeight>()
        c.countLimit = 200
        return c
    }()

    static func key(latex: String, isDark: Bool, fontSize: CGFloat) -> NSString {
        "\(isDark ? 1 : 0)|\(Int(fontSize))|\(latex.count)|\(latex.hashValue)" as NSString
    }

    static func get(latex: String, isDark: Bool, fontSize: CGFloat) -> CGFloat? {
        guard let entry = cache.object(forKey: key(latex: latex, isDark: isDark, fontSize: fontSize)),
              entry.latex == latex,
              entry.isDark == isDark,
              Int(entry.fontSize) == Int(fontSize) else {
            return nil
        }
        return entry.height
    }

    static func set(latex: String, isDark: Bool, fontSize: CGFloat, height: CGFloat) {
        let entry = CachedKaTeXHeight(latex: latex, isDark: isDark, fontSize: fontSize, height: height)
        cache.setObject(entry, forKey: key(latex: latex, isDark: isDark, fontSize: fontSize))
    }
}

private final class MathBlockState: ObservableObject {
    @Published var renderedHeight: CGFloat = 68
    @Published var showSource: Bool = false
    @Published var renderFailed: Bool = false
}

struct MathBlockCardView: View {
    let latex: String
    let palette: ThemePalette
    let fontSize: CGFloat

    @StateObject private var state = MathBlockState()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: "function")
                        .font(.system(size: max(10, fontSize - 3)))
                    Text("LaTeX 公式")
                        .font(.system(size: max(10.5, fontSize - 3), weight: .medium))
                }
                .foregroundColor(Color(hex: palette.textMuted))

                Spacer()

                Button {
                    state.showSource.toggle()
                } label: {
                    Label(state.showSource ? "公式视图" : "源码", systemImage: state.showSource ? "eye" : "curlybraces")
                        .font(.system(size: max(10.5, fontSize - 3)))
                        .foregroundColor(Color(hex: state.showSource ? palette.accentText : palette.textSec))
                }
                .buttonStyle(.plain)

                CopyActionButton(
                    title: "复制",
                    copiedTitle: "已复制",
                    icon: "doc.on.doc",
                    palette: palette,
                    fontSize: max(10.5, fontSize - 3)
                ) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(latex, forType: .string)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(hex: palette.bgCard))

            Rectangle()
                .fill(Color(hex: palette.divider))
                .frame(height: 1)

            if state.showSource || state.renderFailed {
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(latex)
                        .font(.system(size: max(11.5, fontSize - 1.5), design: .monospaced))
                        .foregroundColor(Color(hex: palette.text))
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Color(hex: palette.isDark ? "#161B22" : "#F6F8FA"))
            } else {
                let cachedHeight = KaTeXHeightCache.get(latex: latex, isDark: palette.isDark, fontSize: fontSize)
                KaTeXWebView(
                    latex: latex,
                    isDark: palette.isDark,
                    fontSize: fontSize,
                    onHeightChanged: { h in
                        let clamped = max(52, min(420, h))
                        KaTeXHeightCache.set(latex: latex, isDark: palette.isDark, fontSize: fontSize, height: clamped)
                        state.renderedHeight = clamped
                    },
                    onRenderFailed: { failed in
                        state.renderFailed = failed
                    }
                )
                .frame(height: cachedHeight ?? state.renderedHeight)
                .background(Color(hex: palette.isDark ? "#12151B" : "#FFFFFF"))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(hex: palette.borderLight), lineWidth: 1)
        )
    }
}

private struct KaTeXWebView: NSViewRepresentable {
    let latex: String
    let isDark: Bool
    let fontSize: CGFloat
    let onHeightChanged: (CGFloat) -> Void
    let onRenderFailed: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let ucc = WKUserContentController()
        ucc.add(context.coordinator, name: "katexBridge")

        let cfg = WKWebViewConfiguration()
        cfg.userContentController = ucc

        let webView = PassThroughScrollWKWebView(frame: .zero, configuration: cfg)
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView
        loadHTML(into: webView, context: context)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastLatex != latex || context.coordinator.lastIsDark != isDark {
            loadHTML(into: webView, context: context)
        }
    }

    private static func locateKatexDir() -> URL? {
        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("katex", isDirectory: true),
           FileManager.default.fileExists(atPath: resURL.appendingPathComponent("katex.min.js").path) {
            return resURL
        }
        let devURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/katex", isDirectory: true)
        if FileManager.default.fileExists(atPath: devURL.appendingPathComponent("katex.min.js").path) {
            return devURL
        }
        let sourceRelURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/katex", isDirectory: true)
        if FileManager.default.fileExists(atPath: sourceRelURL.appendingPathComponent("katex.min.js").path) {
            return sourceRelURL
        }
        return nil
    }

    fileprivate static let cachedKatexAssets: (dir: URL, css: String, js: String)? = {
        guard let dir = locateKatexDir(),
              let css = try? String(contentsOf: dir.appendingPathComponent("katex.min.css"), encoding: .utf8),
              let js = try? String(contentsOf: dir.appendingPathComponent("katex.min.js"), encoding: .utf8) else {
            return nil
        }
        return (dir, css, js)
    }()

    private func loadHTML(into webView: WKWebView, context: Context) {
        context.coordinator.lastLatex = latex
        context.coordinator.lastIsDark = isDark

        let base64Latex = Data(latex.utf8).base64EncodedString()
        let bgHex = isDark ? "#12151B" : "#FFFFFF"
        let fgHex = isDark ? "#E6EDF3" : "#1F2328"

        let katexDir = Self.cachedKatexAssets?.dir
        let cssTag: String
        let scriptTag: String
        if let assets = Self.cachedKatexAssets {
            cssTag = "<style>\(assets.css)</style>"
            scriptTag = "<script>\(assets.js)</script>"
        } else {
            cssTag = #"<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css">"#
            scriptTag = #"<script src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js"></script>"#
        }

        let html = """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        \(cssTag)
        <style>
          html, body {
            margin: 0; padding: 10px 14px;
            background: \(bgHex);
            color: \(fgHex);
            font-size: \(Int(max(13, fontSize)))px;
            overflow-x: auto; overflow-y: hidden;
            font-family: -apple-system, BlinkMacSystemFont, sans-serif;
          }
          #math { display: flex; justify-content: center; }
          .katex-display { margin: 0.25em 0; }
        </style>
        \(scriptTag)
        </head>
        <body>
        <div id="math"></div>
        <script>
        (function() {
          try {
            if (typeof katex === 'undefined') {
              window.webkit.messageHandlers.katexBridge.postMessage({ type: 'error' });
              return;
            }
            const bin = atob('\(base64Latex)');
            const bytes = new Uint8Array(bin.length);
            for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
            const raw = new TextDecoder('utf-8').decode(bytes);
            const el = document.getElementById('math');
            katex.render(raw, el, { displayMode: true, throwOnError: false, strict: false });
            requestAnimationFrame(() => {
              const h = Math.ceil(document.body.scrollHeight);
              window.webkit.messageHandlers.katexBridge.postMessage({ type: 'height', value: h });
            });
          } catch (e) {
            window.webkit.messageHandlers.katexBridge.postMessage({ type: 'error' });
          }
        })();
        </script>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: katexDir)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var parent: KaTeXWebView
        weak var webView: WKWebView?
        var lastLatex: String = ""
        var lastIsDark: Bool = false

        init(_ parent: KaTeXWebView) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "katexBridge",
                  let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String else { return }
            DispatchQueue.main.async {
                if type == "height", let val = dict["value"] as? Double {
                    self.parent.onRenderFailed(false)
                    self.parent.onHeightChanged(CGFloat(val))
                } else if type == "error" {
                    self.parent.onRenderFailed(true)
                }
            }
        }
    }
}

// InlineLaTeXFormatter and CalloutKind are provided by WorkspaceManagerCore.

struct CalloutBlockView: View {
    let kind: CalloutKind
    let title: String?
    let lines: [String]
    let palette: ThemePalette
    let fontSize: CGFloat

    var body: some View {
        let accent = Color(hex: kind.accentHex(isDark: palette.isDark))
        let displayTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? title!
            : kind.defaultTitle

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: kind.icon)
                    .font(.system(size: max(12, fontSize - 1)))
                Text(displayTitle)
                    .font(.system(size: max(12.5, fontSize - 0.5), weight: .semibold))
            }
            .foregroundColor(accent)

            let bodyText = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !bodyText.isEmpty {
                MarkdownTextView(
                    text: bodyText,
                    palette: palette,
                    fontSize: max(12.5, fontSize - 0.5)
                )
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(palette.isDark ? 0.11 : 0.06))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(accent)
                .frame(width: 3.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(accent.opacity(0.28), lineWidth: 1)
        )
    }
}

// MARK: - Collapsible <details> Block View

private final class CollapsibleBlockState: ObservableObject {
    @Published var isExpanded: Bool = false
}

struct CollapsibleMarkdownBlockView: View {
    let summary: String
    let bodyMarkdown: String
    let palette: ThemePalette
    let fontSize: CGFloat

    @StateObject private var state = CollapsibleBlockState()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    state.isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: state.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: max(10.5, fontSize - 3), weight: .semibold))
                        .foregroundColor(Color(hex: palette.textMuted))
                    Text(summary.isEmpty ? "展开详情" : summary)
                        .font(.system(size: max(12.5, fontSize - 0.5), weight: .medium))
                        .foregroundColor(Color(hex: palette.textStrong))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if state.isExpanded {
                Rectangle()
                    .fill(Color(hex: palette.divider))
                    .frame(height: 1)

                MarkdownTextView(
                    text: bodyMarkdown,
                    palette: palette,
                    fontSize: max(12.5, fontSize - 0.5)
                )
                .padding(12)
            }
        }
        .background(Color(hex: palette.bgElevated))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(hex: palette.borderLight), lineWidth: 1)
        )
    }
}

// MARK: - Standalone Zoomable Mermaid Preview Window

@MainActor
final class MermaidPreviewPanelController: NSObject, NSWindowDelegate {
    static let shared = MermaidPreviewPanelController()

    private var window: NSWindow?
    private weak var webView: WKWebView?
    private weak var zoomLabel: NSTextField?
    private var zoomScale: CGFloat = 1.0

    var isPanelVisible: Bool {
        window?.isVisible == true
    }

    func owns(_ window: NSWindow?) -> Bool {
        guard let window, let preview = self.window else { return false }
        return window === preview
    }

    func containsScreenPoint(_ point: NSPoint) -> Bool {
        guard let window, window.isVisible else { return false }
        return window.frame.contains(point)
    }

    func show(code: String, palette: ThemePalette) {
        let win: NSWindow
        if let existing = window {
            win = existing
        } else {
            win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 960, height: 720),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            win.title = "Mermaid 图表预览"
            win.isReleasedWhenClosed = false
            win.minSize = NSSize(width: 480, height: 360)
            win.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            win.delegate = self
            win.center()
            self.window = win
        }

        let container = NSView(frame: win.contentView?.bounds ?? NSRect(x: 0, y: 0, width: 960, height: 720))
        container.autoresizingMask = [.width, .height]

        let toolbar = NSView(frame: NSRect(x: 0, y: container.bounds.height - 40, width: container.bounds.width, height: 40))
        toolbar.autoresizingMask = [.width, .minYMargin]
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor(hex: palette.bgCard).cgColor

        let hint = NSTextField(labelWithString: "支持双指捏合 / 滚动浏览")
        hint.font = NSFont.systemFont(ofSize: 12)
        hint.textColor = NSColor(hex: palette.textSec)
        hint.frame = NSRect(x: 14, y: 11, width: 200, height: 18)
        toolbar.addSubview(hint)

        let zoomOutBtn = NSButton(title: "−", target: self, action: #selector(zoomOut))
        zoomOutBtn.bezelStyle = .rounded
        zoomOutBtn.frame = NSRect(x: container.bounds.width - 210, y: 7, width: 34, height: 26)
        zoomOutBtn.autoresizingMask = [.minXMargin]
        toolbar.addSubview(zoomOutBtn)

        let label = NSTextField(labelWithString: "100%")
        label.alignment = .center
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        label.textColor = NSColor(hex: palette.textStrong)
        label.frame = NSRect(x: container.bounds.width - 174, y: 11, width: 52, height: 18)
        label.autoresizingMask = [.minXMargin]
        toolbar.addSubview(label)
        self.zoomLabel = label

        let zoomInBtn = NSButton(title: "+", target: self, action: #selector(zoomIn))
        zoomInBtn.bezelStyle = .rounded
        zoomInBtn.frame = NSRect(x: container.bounds.width - 120, y: 7, width: 34, height: 26)
        zoomInBtn.autoresizingMask = [.minXMargin]
        toolbar.addSubview(zoomInBtn)

        let resetBtn = NSButton(title: "100%", target: self, action: #selector(resetZoom))
        resetBtn.bezelStyle = .rounded
        resetBtn.frame = NSRect(x: container.bounds.width - 80, y: 7, width: 64, height: 26)
        resetBtn.autoresizingMask = [.minXMargin]
        toolbar.addSubview(resetBtn)

        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: container.bounds.width, height: container.bounds.height - 40))
        wv.autoresizingMask = [.width, .height]
        wv.allowsMagnification = true
        wv.magnification = 1.0
        self.zoomScale = 1.0
        self.webView = wv

        container.addSubview(wv)
        container.addSubview(toolbar)
        win.contentView = container

        let base64Code = Data(code.utf8).base64EncodedString()
        let initOptions = MermaidWebView.mermaidInitOptions(isDark: palette.isDark)
        let extraCSS = MermaidWebView.mermaidExtraCSS(isDark: palette.isDark)
        let bgHex = palette.isDark ? "#12151B" : "#FFFFFF"
        let scriptTag: String
        if let jsSource = MermaidWebView.cachedMermaidJS {
            scriptTag = "<script>\(jsSource)</script>"
        } else {
            scriptTag = #"<script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>"#
        }

        let html = """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
          html, body {
            margin: 0; padding: 20px;
            background: \(bgHex);
            font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
          }
          #diagram { display: flex; justify-content: center; min-width: max-content; }
          \(extraCSS)
        </style>
        \(scriptTag)
        </head>
        <body>
        <div id="diagram"></div>
        <script>
        (async function() {
          try {
            const bin = atob('\(base64Code)');
            const bytes = new Uint8Array(bin.length);
            for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
            const raw = new TextDecoder('utf-8').decode(bytes);
            mermaid.initialize(\(initOptions));
            const { svg } = await mermaid.render('mmd_preview_' + Date.now(), raw);
            document.getElementById('diagram').innerHTML = svg;
          } catch (e) {}
        })();
        </script>
        </body>
        </html>
        """
        wv.loadHTMLString(html, baseURL: nil)
        win.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        win.orderFrontRegardless()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func zoomIn() {
        applyZoom(min(3.0, zoomScale + 0.25))
    }

    @objc private func zoomOut() {
        applyZoom(max(0.5, zoomScale - 0.25))
    }

    @objc private func resetZoom() {
        applyZoom(1.0)
    }

    private func applyZoom(_ scale: CGFloat) {
        zoomScale = scale
        webView?.setMagnification(scale, centeredAt: NSPoint(x: (webView?.bounds.midX ?? 0), y: (webView?.bounds.midY ?? 0)))
        zoomLabel?.stringValue = "\(Int((scale * 100).rounded()))%"
    }
}
