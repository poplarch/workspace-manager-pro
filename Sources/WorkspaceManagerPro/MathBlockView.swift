import AppKit
import SwiftUI
import WebKit
import WorkspaceManagerCore

private final class CachedKaTeXEntry: NSObject {
    let latex: String
    let isDark: Bool
    let fontSize: CGFloat
    let height: CGFloat
    let image: NSImage?

    init(latex: String, isDark: Bool, fontSize: CGFloat, height: CGFloat, image: NSImage? = nil) {
        self.latex = latex
        self.isDark = isDark
        self.fontSize = fontSize
        self.height = height
        self.image = image
    }
}

private enum KaTeXRenderCache {
    static let cache: NSCache<NSString, CachedKaTeXEntry> = {
        let c = NSCache<NSString, CachedKaTeXEntry>()
        c.countLimit = 200
        return c
    }()

    static func key(latex: String, isDark: Bool, fontSize: CGFloat) -> NSString {
        "\(isDark ? 1 : 0)|\(Int(fontSize))|\(latex.count)|\(latex.hashValue)" as NSString
    }

    static func get(latex: String, isDark: Bool, fontSize: CGFloat) -> CachedKaTeXEntry? {
        guard let entry = cache.object(forKey: key(latex: latex, isDark: isDark, fontSize: fontSize)),
              entry.latex == latex,
              entry.isDark == isDark,
              Int(entry.fontSize) == Int(fontSize) else {
            return nil
        }
        return entry
    }

    static func set(latex: String, isDark: Bool, fontSize: CGFloat, height: CGFloat, image: NSImage?) {
        let entry = CachedKaTeXEntry(latex: latex, isDark: isDark, fontSize: fontSize, height: height, image: image)
        cache.setObject(entry, forKey: key(latex: latex, isDark: isDark, fontSize: fontSize))
    }
}

private final class MathBlockState: ObservableObject {
    @Published var renderedHeight: CGFloat = 60
    @Published var renderedImage: NSImage? = nil
    @Published var isLoading: Bool = false
    @Published var showSource: Bool = false
    @Published var renderFailed: Bool = false
    var loadedKey: String = ""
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
                let cached = KaTeXRenderCache.get(latex: latex, isDark: palette.isDark, fontSize: fontSize)
                let displayImage = state.renderedImage ?? cached?.image
                Group {
                    if let img = displayImage {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: img.size.width, alignment: .center)
                            .frame(maxWidth: .infinity, alignment: .center)
                    } else {
                        Text(InlineLaTeXFormatter.formatInline(latex))
                            .font(.system(size: max(13, fontSize), design: .serif).italic())
                            .foregroundColor(Color(hex: palette.textSec))
                            .padding(.vertical, 12)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .transaction { $0.animation = nil }
                .background(Color(hex: palette.isDark ? "#12151B" : "#FFFFFF"))
            }
        }
        .transaction { $0.animation = nil }
        .onAppear {
            triggerWorkerRenderIfNeeded()
        }
        .onChange(of: latex) { _ in
            state.renderFailed = false
            triggerWorkerRenderIfNeeded()
        }
        .onChange(of: palette.isDark) { _ in
            state.renderFailed = false
            triggerWorkerRenderIfNeeded()
        }
        .onChange(of: fontSize) { _ in
            triggerWorkerRenderIfNeeded()
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(hex: palette.borderLight), lineWidth: 1)
        )
    }

    private func triggerWorkerRenderIfNeeded() {
        let key = "\(palette.isDark ? 1 : 0)|\(Int(fontSize))|\(latex.hashValue)|\(latex.count)"
        // Avoid mutating @Published state on cache hits — body already renders the cached NSImage on frame 1.
        if KaTeXRenderCache.get(latex: latex, isDark: palette.isDark, fontSize: fontSize)?.image != nil {
            state.loadedKey = key
            return
        }
        if state.loadedKey == key && state.isLoading { return }
        state.loadedKey = key
        state.isLoading = true
        let latexSnap = latex
        let isDarkSnap = palette.isDark
        let fontSnap = fontSize
        Task { @MainActor in
            let res = await DiagramRenderWorker.shared.renderKaTeX(
                latex: latexSnap,
                isDark: isDarkSnap,
                fontSize: fontSnap
            )
            guard self.state.loadedKey == key else { return }
            self.state.isLoading = false
            if let res {
                KaTeXRenderCache.set(latex: latexSnap, isDark: isDarkSnap, fontSize: fontSnap, height: res.height, image: res.image)
                self.state.renderedImage = res.image
                self.state.renderedHeight = max(44, min(420, res.height))
                self.state.renderFailed = false
            } else {
                self.state.renderFailed = true
            }
        }
    }
}

struct KaTeXWebView: NSViewRepresentable {
    let latex: String
    let isDark: Bool
    let fontSize: CGFloat
    let onHeightChanged: (CGFloat) -> Void
    let onRenderFailed: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> VisibleWebContainer {
        let host = VisibleWebContainer()
        host.onVisible = {
            guard context.coordinator.webView == nil else { return nil }
            let ucc = WKUserContentController()
            ucc.add(context.coordinator, name: "katexBridge")
            let cfg = WKWebViewConfiguration()
            cfg.userContentController = ucc
            let webView = PassThroughScrollWKWebView(frame: .zero, configuration: cfg)
            webView.setValue(false, forKey: "drawsBackground")
            context.coordinator.webView = webView
            context.coordinator.parent.loadHTML(into: webView, context: context)
            return webView
        }
        return host
    }

    func updateNSView(_ host: VisibleWebContainer, context: Context) {
        context.coordinator.parent = self
        guard let webView = context.coordinator.webView else { return }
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

    static let cachedKatexAssets: (dir: URL, css: String, js: String)? = {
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

