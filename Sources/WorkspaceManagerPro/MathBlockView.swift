import AppKit
import SwiftUI
import WebKit
import WorkspaceManagerCore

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

