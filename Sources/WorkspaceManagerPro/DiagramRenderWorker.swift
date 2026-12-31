import AppKit
import Foundation
import WebKit
import WorkspaceManagerCore

/// Single persistent headless WKWebView worker that compiles mermaid.min.js and katex.min.js ONCE
/// per app session, then renders all Mermaid diagrams and LaTeX blocks into crisp 2x Retina NSImages.
@MainActor
final class DiagramRenderWorker: NSObject, WKNavigationDelegate {
    static let shared = DiagramRenderWorker()
    static let windowIdentifier = WindowSelectionPolicy.workerWindowIdentifier

    struct MermaidResult {
        let svg: String
        let image: NSImage
        let height: CGFloat
    }

    struct KaTeXResult {
        let image: NSImage
        let height: CGFloat
    }

    private var window: NSWindow?
    private var webView: WKWebView?
    private var isReady = false
    private var isLoading = false
    private var readyWaiters: [CheckedContinuation<Bool, Never>] = []
    private var renderQueueRunning = false
    private var pendingJobs: [() async -> Void] = []

    private let workerWidth: CGFloat = 1800
    private let workerHeight: CGFloat = 2400

    func warmUpIfNeeded() {
        ensureLoaded()
    }

    func renderMermaid(
        code: String,
        isDark: Bool,
        initOptions: String,
        extraCSS: String,
        shouldRun: (@MainActor () -> Bool)? = nil
    ) async -> MermaidResult? {
        await enqueue {
            if let shouldRun, !shouldRun() { return nil }
            guard await self.waitUntilReady(), let wv = self.webView else {
                NSLog("[DiagramRenderWorker] Mermaid skipped: worker not ready")
                return nil
            }
            if let shouldRun, !shouldRun() { return nil }
            let bgHex = isDark ? "#12151B" : "#FFFFFF"
            let codeB64 = Data(code.utf8).base64EncodedString()
            let cssB64 = Data(extraCSS.utf8).base64EncodedString()
            let js = """
            return await window.__wmpRenderMermaid(codeB64, initOpts, cssB64, bgHex);
            """
            let args: [String: Any] = [
                "codeB64": codeB64,
                "initOpts": initOptions,
                "cssB64": cssB64,
                "bgHex": bgHex
            ]
            let rawObj: Any?
            do {
                rawObj = try await wv.callAsyncJavaScript(js, arguments: args, in: nil, contentWorld: .page)
            } catch {
                NSLog("[DiagramRenderWorker] Mermaid JS failed: %@", error.localizedDescription)
                return nil
            }
            guard let raw = rawObj as? [String: Any],
                  let svg = raw["svg"] as? String, !svg.isEmpty,
                  let wNum = raw["width"] as? Double,
                  let hNum = raw["height"] as? Double else {
                NSLog("[DiagramRenderWorker] Mermaid JS returned unexpected payload")
                return nil
            }
            let cropW = max(80, min(self.workerWidth, CGFloat(ceil(wNum))))
            let cropH = max(60, min(self.workerHeight, CGFloat(ceil(hNum))))
            guard let image = await self.takeSnapshotWithRetry(from: wv, rect: CGRect(x: 0, y: 0, width: cropW, height: cropH)) else {
                NSLog("[DiagramRenderWorker] Mermaid snapshot returned nil (%.0fx%.0f)", cropW, cropH)
                return nil
            }
            return MermaidResult(svg: svg, image: image, height: cropH)
        }
    }

    func renderKaTeX(latex: String, isDark: Bool, fontSize: CGFloat) async -> KaTeXResult? {
        await enqueue {
            guard await self.waitUntilReady(), let wv = self.webView else { return nil }
            let bgHex = isDark ? "#12151B" : "#FFFFFF"
            let fgHex = isDark ? "#E6EDF3" : "#1F2328"
            let latexB64 = Data(latex.utf8).base64EncodedString()
            let px = Int(max(13, fontSize))
            let js = """
            return await window.__wmpRenderKaTeX(latexB64, px, bgHex, fgHex);
            """
            let args: [String: Any] = [
                "latexB64": latexB64,
                "px": px,
                "bgHex": bgHex,
                "fgHex": fgHex
            ]
            guard let raw = try? await wv.callAsyncJavaScript(js, arguments: args, in: nil, contentWorld: .page) as? [String: Any],
                  let wNum = raw["width"] as? Double,
                  let hNum = raw["height"] as? Double else {
                return nil
            }
            let cropW = max(60, min(self.workerWidth, CGFloat(ceil(wNum))))
            let cropH = max(44, min(460, CGFloat(ceil(hNum))))
            guard let image = await self.takeSnapshot(from: wv, rect: CGRect(x: 0, y: 0, width: cropW, height: cropH)) else {
                return nil
            }
            return KaTeXResult(image: image, height: cropH)
        }
    }

    // MARK: - FIFO Serial Queue

    private func enqueue<T>(_ work: @escaping () async -> T?) async -> T? {
        await withCheckedContinuation { continuation in
            pendingJobs.append {
                let value = await work()
                continuation.resume(returning: value)
            }
            drainQueueIfNeeded()
        }
    }

    private func drainQueueIfNeeded() {
        guard !renderQueueRunning else { return }
        renderQueueRunning = true
        Task { @MainActor in
            while !self.pendingJobs.isEmpty {
                let job = self.pendingJobs.removeFirst()
                await job()
            }
            self.renderQueueRunning = false
        }
    }

    // MARK: - Persistent Offscreen WKWebView

    private func ensureLoaded() {
        if webView != nil || isLoading { return }
        isLoading = true

        let win = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: workerWidth, height: workerHeight),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.ignoresMouseEvents = true
        win.hasShadow = false
        win.isReleasedWhenClosed = false
        win.isExcludedFromWindowsMenu = true
        win.identifier = NSUserInterfaceItemIdentifier(Self.windowIdentifier)
        win.collectionBehavior = [.transient, .ignoresCycle, .stationary]

        let cfg = WKWebViewConfiguration()
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: workerWidth, height: workerHeight), configuration: cfg)
        wv.navigationDelegate = self
        wv.setValue(false, forKey: "drawsBackground")
        win.contentView = wv
        win.orderFrontRegardless()

        self.window = win
        self.webView = wv

        let html = buildWorkerHTML()
        let baseURL = Self.locateKatexDir() ?? Self.locateResourcesRoot() ?? URL(fileURLWithPath: "/")
        wv.loadHTMLString(html, baseURL: baseURL)
    }

    private func waitUntilReady() async -> Bool {
        if isReady { return true }
        ensureLoaded()
        return await withCheckedContinuation { cont in
            if self.isReady {
                cont.resume(returning: true)
            } else {
                self.readyWaiters.append(cont)
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        isLoading = false
        let waiters = readyWaiters
        readyWaiters.removeAll()
        for w in waiters { w.resume(returning: true) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        NSLog("[DiagramRenderWorker] navigation failed: %@", error.localizedDescription)
        resetWorker()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        NSLog("[DiagramRenderWorker] provisional navigation failed: %@", error.localizedDescription)
        resetWorker()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        NSLog("[DiagramRenderWorker] WebContent process terminated; resetting worker")
        resetWorker()
    }

    private func resetWorker() {
        isReady = false
        isLoading = false
        webView?.navigationDelegate = nil
        webView = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
        let waiters = readyWaiters
        readyWaiters.removeAll()
        for w in waiters { w.resume(returning: false) }
    }

    private func takeSnapshotWithRetry(from webView: WKWebView, rect: CGRect) async -> NSImage? {
        if let first = await takeSnapshot(from: webView, rect: rect) {
            return first
        }
        try? await Task.sleep(nanoseconds: 60_000_000)
        return await takeSnapshot(from: webView, rect: rect)
    }

    private func takeSnapshot(from webView: WKWebView, rect: CGRect) async -> NSImage? {
        let cfg = WKSnapshotConfiguration()
        cfg.rect = rect
        // WKSnapshotConfiguration.snapshotWidth is in logical points, not pixels.
        // Account for backingScaleFactor so 2x Retina displays get exact 2x (never 4x oversized bitmaps).
        let backing = max(1.0, self.window?.backingScaleFactor ?? 1.0)
        let snapPts = ChineseTypography.snapshotPointWidth(
            rectWidth: rect.width,
            rectHeight: rect.height,
            backingScale: backing,
            targetPixelScale: 2.0,
            maxPixelDimension: 3200
        )
        cfg.snapshotWidth = NSNumber(value: Double(snapPts))
        cfg.afterScreenUpdates = true
        return await withCheckedContinuation { cont in
            webView.takeSnapshot(with: cfg) { image, error in
                if let error {
                    NSLog("[DiagramRenderWorker] takeSnapshot error: %@", error.localizedDescription)
                }
                if let image {
                    // Keep logical point size at 1x while retaining crisp Retina pixel buffer.
                    image.size = rect.size
                }
                cont.resume(returning: image)
            }
        }
    }

    private static func locateResourcesRoot() -> URL? {
        if let resURL = Bundle.main.resourceURL,
           FileManager.default.fileExists(atPath: resURL.appendingPathComponent("mermaid.min.js").path) {
            return resURL
        }
        let devURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources", isDirectory: true)
        if FileManager.default.fileExists(atPath: devURL.appendingPathComponent("mermaid.min.js").path) {
            return devURL
        }
        let relURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources", isDirectory: true)
        if FileManager.default.fileExists(atPath: relURL.appendingPathComponent("mermaid.min.js").path) {
            return relURL
        }
        return nil
    }

    private static func locateKatexDir() -> URL? {
        guard let root = locateResourcesRoot() else { return nil }
        let katex = root.appendingPathComponent("katex", isDirectory: true)
        return FileManager.default.fileExists(atPath: katex.appendingPathComponent("katex.min.js").path) ? katex : nil
    }

    private func buildWorkerHTML() -> String {
        let root = Self.locateResourcesRoot()
        let katexDir = Self.locateKatexDir()

        let mermaidScript: String
        if let root,
           let js = try? String(contentsOf: root.appendingPathComponent("mermaid.min.js"), encoding: .utf8) {
            mermaidScript = "<script>\(js)</script>"
        } else {
            mermaidScript = #"<script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>"#
        }

        let katexCSS: String
        let katexJS: String
        if let katexDir,
           let css = try? String(contentsOf: katexDir.appendingPathComponent("katex.min.css"), encoding: .utf8),
           let js = try? String(contentsOf: katexDir.appendingPathComponent("katex.min.js"), encoding: .utf8) {
            katexCSS = "<style>\(css)</style>"
            katexJS = "<script>\(js)</script>"
        } else {
            katexCSS = #"<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css">"#
            katexJS = #"<script src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js"></script>"#
        }

        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        \(katexCSS)
        <style id="wmp-extra"></style>
        <style>
          html, body {
            margin: 0; padding: 0;
            background: transparent;
            overflow: hidden;
            font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif;
          }
          #stage {
            display: inline-block;
            box-sizing: border-box;
            padding: 14px 16px;
          }
          #diagram svg { display: block; height: auto; }
          .katex-display { margin: 0.15em 0; }
        </style>
        \(mermaidScript)
        \(katexJS)
        </head>
        <body>
        <div id="stage"><div id="diagram"></div><div id="math"></div></div>
        <script>
        window.__wmpSeq = 0;
        function b64Decode(str) {
          const bin = atob(str);
          const bytes = new Uint8Array(bin.length);
          for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
          return new TextDecoder('utf-8').decode(bytes);
        }
        async function flushLayout() {
          // Use setTimeout instead of requestAnimationFrame (display link is paused for offscreen windows).
          void document.body.offsetHeight;
          await new Promise(r => setTimeout(r, 20));
          void document.body.offsetHeight;
        }
        window.__wmpRenderMermaid = async function(codeB64, initOptsStr, cssB64, bgHex) {
          if (typeof mermaid === 'undefined') throw new Error('mermaid unavailable');
          const raw = b64Decode(codeB64);
          const extraCSS = b64Decode(cssB64);
          document.getElementById('wmp-extra').textContent = extraCSS;
          const stage = document.getElementById('stage');
          const diagram = document.getElementById('diagram');
          const math = document.getElementById('math');
          math.style.display = 'none';
          math.innerHTML = '';
          diagram.style.display = 'inline-block';
          stage.style.display = 'inline-block';
          stage.style.background = bgHex;
          stage.style.padding = '10px 12px';
          document.body.style.background = bgHex;
          const opts = eval('(' + initOptsStr + ')');
          if (opts.flowchart) { opts.flowchart.useMaxWidth = false; }
          if (opts.sequence) { opts.sequence.useMaxWidth = false; }
          if (opts.state) { opts.state.useMaxWidth = false; }
          mermaid.initialize(opts);
          const id = 'mmd_' + (++window.__wmpSeq);
          let svg = '';
          try {
            const res = await mermaid.render(id, raw);
            svg = res.svg;
          } finally {
            const orphan = document.getElementById('d' + id);
            if (orphan && orphan.parentNode) orphan.parentNode.removeChild(orphan);
          }
          diagram.innerHTML = svg;
          const svgEl = diagram.querySelector('svg');
          if (svgEl) {
            svgEl.style.maxWidth = 'none';
            svgEl.removeAttribute('width');
            // Tighten skewed/negative Mermaid viewBoxes around actual drawn ink bbox (eliminates dead margins).
            try {
              const b = svgEl.getBBox();
              if (b && b.width > 0 && b.height > 0) {
                const pad = 10;
                const vx = Math.floor(b.x - pad);
                const vy = Math.floor(b.y - pad);
                const vw = Math.ceil(b.width + pad * 2);
                const vh = Math.ceil(b.height + pad * 2);
                svgEl.setAttribute('viewBox', `${vx} ${vy} ${vw} ${vh}`);
              }
            } catch (_) {}
            const vb = svgEl.viewBox && svgEl.viewBox.baseVal;
            if (vb && vb.width > 0 && vb.height > 0) {
              const maxW = 1480;
              const maxH = 2200;
              const scale = Math.min(1.0, maxW / vb.width, maxH / vb.height);
              const targetW = Math.ceil(vb.width * scale);
              const targetH = Math.ceil(vb.height * scale);
              svgEl.style.width = targetW + 'px';
              svgEl.style.height = targetH + 'px';
            }
          }
          await flushLayout();
          const rect = stage.getBoundingClientRect();
          return { svg: svg, width: Math.ceil(rect.width), height: Math.ceil(rect.height) };
        };
        window.__wmpRenderKaTeX = async function(latexB64, px, bgHex, fgHex) {
          if (typeof katex === 'undefined') throw new Error('katex unavailable');
          const raw = b64Decode(latexB64);
          document.getElementById('wmp-extra').textContent = '';
          const stage = document.getElementById('stage');
          const diagram = document.getElementById('diagram');
          const math = document.getElementById('math');
          diagram.style.display = 'none';
          diagram.innerHTML = '';
          math.style.display = 'block';
          stage.style.background = bgHex;
          stage.style.color = fgHex;
          stage.style.fontSize = px + 'px';
          stage.style.padding = '12px 18px';
          document.body.style.background = bgHex;
          katex.render(raw, math, { displayMode: true, throwOnError: false, strict: false });
          if (document.fonts && document.fonts.ready) {
            await Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 80))]);
          }
          await flushLayout();
          const rect = stage.getBoundingClientRect();
          return { width: Math.ceil(rect.width), height: Math.ceil(rect.height) };
        };
        </script>
        </body>
        </html>
        """
    }
}
