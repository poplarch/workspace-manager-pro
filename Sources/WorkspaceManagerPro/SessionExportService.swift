import AppKit
import Foundation
import UniformTypeIdentifiers
import WebKit
import WorkspaceManagerCore

enum SessionExportError: LocalizedError {
    case emptySession
    case renderFailed(String)
    case timeout

    var errorDescription: String? {
        switch self {
        case .emptySession:
            return "当前会话没有可导出的内容。"
        case .renderFailed(let detail):
            return detail.isEmpty ? "导出 PDF 失败，请重试。" : detail
        case .timeout:
            return "生成 PDF 超时，请稍后重试或改用导出 Markdown。"
        }
    }
}

@MainActor
enum SessionExportService {
    private static func showWarning(title: String, message: String, palette: ThemePalette) {
        AppAlertPresenter.show(
            palette: palette,
            config: AppAlertConfig(
                tone: .warning,
                title: title,
                message: message,
                buttons: [AppAlertButton("知道了", role: .primary)]
            )
        )
    }

    static func exportMarkdown(session: AIChatSession, state: AppState) {
        guard !session.messages.isEmpty else {
            showWarning(title: "无法导出", message: "当前会话没有可导出的内容。", palette: state.palette)
            return
        }
        let panel = NSSavePanel()
        panel.title = "导出为 Markdown"
        panel.nameFieldStringValue = AISessionExporter.suggestedFilename(title: session.title, format: .markdown)
        if let mdType = UTType(filenameExtension: "md") {
            panel.allowedContentTypes = [mdType, .plainText]
        } else {
            panel.allowedContentTypes = [.plainText]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let markdown = AISessionExporter.exportMarkdown(session: session, includeLocalPaths: false)
        do {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            state.statusMessage = "已导出 Markdown 到 \(url.lastPathComponent)"
        } catch {
            showWarning(title: "导出失败", message: error.localizedDescription, palette: state.palette)
        }
    }

    static func exportPDF(session: AIChatSession, state: AppState) {
        guard !session.messages.isEmpty else {
            showWarning(title: "无法导出", message: "当前会话没有可导出的内容。", palette: state.palette)
            return
        }
        let panel = NSSavePanel()
        panel.title = "导出为 PDF"
        panel.nameFieldStringValue = AISessionExporter.suggestedFilename(title: session.title, format: .pdf)
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        state.statusMessage = "正在生成 PDF（含图表与表格）…"
        Task { @MainActor in
            do {
                try await SessionPDFRenderer().render(session: session, to: url)
                state.statusMessage = "已导出 PDF 到 \(url.lastPathComponent)"
            } catch {
                state.statusMessage = "导出 PDF 失败"
                showWarning(title: "导出 PDF 失败", message: error.localizedDescription, palette: state.palette)
            }
        }
    }
}

/// Isolated single-use offscreen WKWebView renderer producing true paginated A4 vector PDFs
/// via NSPrintOperation without touching live DiagramRenderWorker.
@MainActor
private final class SessionPDFRenderer: NSObject, WKNavigationDelegate {
    private var window: NSWindow?
    private var webView: WKWebView?
    private var loadContinuation: CheckedContinuation<Void, Error>?
    private var printContinuation: CheckedContinuation<Void, Error>?
    private var timeoutTask: Task<Void, Never>?

    func render(session: AIChatSession, to destinationURL: URL) async throws {
        defer { cleanup() }

        let resourcesRoot = Self.locateResourcesRoot()
        let katexDir = Self.locateKatexDir(root: resourcesRoot)

        let mermaidScript: String
        if let root = resourcesRoot,
           let js = try? String(contentsOf: root.appendingPathComponent("mermaid.min.js"), encoding: .utf8) {
            mermaidScript = "<script>\(js)</script>"
        } else {
            mermaidScript = ""
        }

        let katexCSS: String
        let katexJS: String
        if let katexDir,
           let css = try? String(contentsOf: katexDir.appendingPathComponent("katex.min.css"), encoding: .utf8),
           let js = try? String(contentsOf: katexDir.appendingPathComponent("katex.min.js"), encoding: .utf8) {
            katexCSS = "<style>\(css)</style>"
            katexJS = "<script>\(js)</script>"
        } else {
            katexCSS = ""
            katexJS = ""
        }

        let html = AISessionExporter.exportHTML(
            session: session,
            mermaidScriptTag: mermaidScript,
            katexStyleTag: katexCSS,
            katexScriptTag: katexJS
        )

        // Lay out at A4-proportional width (794px) so Mermaid diagrams and multi-column tables flow naturally before pagination.
        let win = NSWindow(
            contentRect: NSRect(x: -22000, y: -22000, width: 794, height: 1123),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = true
        win.backgroundColor = .white
        win.ignoresMouseEvents = true
        win.hasShadow = false
        win.isReleasedWhenClosed = false
        win.isExcludedFromWindowsMenu = true
        win.identifier = NSUserInterfaceItemIdentifier(WindowSelectionPolicy.workerWindowIdentifier)
        win.collectionBehavior = [.transient, .ignoresCycle, .stationary]

        let cfg = WKWebViewConfiguration()
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 794, height: 1123), configuration: cfg)
        wv.navigationDelegate = self
        win.contentView = wv
        win.orderFrontRegardless()

        self.window = win
        self.webView = wv

        let baseURL = katexDir ?? resourcesRoot ?? URL(fileURLWithPath: "/")
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.loadContinuation = cont
            self.timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if Task.isCancelled { return }
                self?.finishLoad(with: .failure(SessionExportError.timeout))
            }
            wv.loadHTMLString(html, baseURL: baseURL)
        }

        do {
            _ = try await wv.callAsyncJavaScript(
                "return await window.__wmpPrepareExport();",
                arguments: [:],
                in: nil,
                contentWorld: .page
            )
        } catch {
            NSLog("[SessionExportService] __wmpPrepareExport warning: %@", error.localizedDescription)
        }

        guard let printInfo = NSPrintInfo.shared.copy() as? NSPrintInfo else {
            throw SessionExportError.renderFailed("无法初始化 PDF 打印配置。")
        }
        printInfo.paperSize = NSSize(width: 595.28, height: 841.89) // A4 in points
        printInfo.topMargin = 46
        printInfo.bottomMargin = 46
        printInfo.leftMargin = 42
        printInfo.rightMargin = 42
        printInfo.isHorizontallyCentered = true
        printInfo.isVerticallyCentered = false
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destinationURL

        let op = wv.printOperation(with: printInfo)
        op.showsPrintPanel = false
        op.showsProgressPanel = false

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.printContinuation = cont
            op.runModal(
                for: win,
                delegate: self,
                didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
                contextInfo: nil
            )
        }

        let bookmarks = AISessionExporter.buildBookmarks(for: session)
        let injected = AISessionExporter.injectPDFBookmarks(pdfURL: destinationURL, bookmarks: bookmarks)
        if !bookmarks.isEmpty && injected < bookmarks.count {
            NSLog("[SessionExportService] PDF bookmarks injected: %d/%d", injected, bookmarks.count)
        }
    }

    @objc private func printOperationDidRun(_ op: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        guard let cont = printContinuation else { return }
        printContinuation = nil
        if success {
            cont.resume()
        } else {
            cont.resume(throwing: SessionExportError.renderFailed("生成分页 PDF 失败，请重试。"))
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoad(with: .success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finishLoad(with: .failure(SessionExportError.renderFailed(error.localizedDescription)))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finishLoad(with: .failure(SessionExportError.renderFailed(error.localizedDescription)))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finishLoad(with: .failure(SessionExportError.renderFailed("渲染进程意外终止，请重试导出。")))
        if let cont = printContinuation {
            printContinuation = nil
            cont.resume(throwing: SessionExportError.renderFailed("渲染进程意外终止，请重试导出。"))
        }
    }

    private func finishLoad(with result: Result<Void, Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        guard let cont = loadContinuation else { return }
        loadContinuation = nil
        cont.resume(with: result)
    }

    private func cleanup() {
        timeoutTask?.cancel()
        timeoutTask = nil
        loadContinuation = nil
        printContinuation = nil
        webView?.navigationDelegate = nil
        webView = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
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

    private static func locateKatexDir(root: URL?) -> URL? {
        guard let root else { return nil }
        let katex = root.appendingPathComponent("katex", isDirectory: true)
        return FileManager.default.fileExists(atPath: katex.appendingPathComponent("katex.min.js").path) ? katex : nil
    }
}
