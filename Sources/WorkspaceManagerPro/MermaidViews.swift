import AppKit
import SwiftUI
import WebKit
import WorkspaceManagerCore

// MARK: - Mermaid Flowchart / Diagram Renderer

private final class CachedMermaidSVG: NSObject {
    let code: String
    let isDark: Bool
    let svg: String
    let height: CGFloat
    let image: NSImage?

    init(code: String, isDark: Bool, svg: String, height: CGFloat, image: NSImage? = nil) {
        self.code = code
        self.isDark = isDark
        self.svg = svg
        self.height = height
        self.image = image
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

    static func set(code: String, isDark: Bool, svg: String, height: CGFloat, image: NSImage? = nil) {
        let entry = CachedMermaidSVG(code: code, isDark: isDark, svg: svg, height: height, image: image)
        cache.setObject(entry, forKey: key(code: code, isDark: isDark))
    }
}

private final class MermaidCardState: ObservableObject {
    @Published var showSource: Bool = false
    @Published var actualSizeMode: Bool = false
    @Published var renderedHeight: CGFloat = 140
    @Published var renderedImage: NSImage? = nil
    @Published var isLoading: Bool = false
    @Published var renderFailed: Bool = false
    @Published var copied: Bool = false
    var loadedKey: String = ""
    // Non-@Published mirrors so SwiftUI onChange closures never read stale struct-captured `self.*` values.
    var latestCode: String = ""
    var latestIsDark: Bool = false
    var latestIsStreaming: Bool = false
}

struct MermaidDiagramCardView: View {
    let code: String
    let palette: ThemePalette
    let fontSize: CGFloat
    var availableWidth: CGFloat = 684
    var isStreaming: Bool = false

    @StateObject private var state = MermaidCardState()
    private static let maxInlineFitHeight: CGFloat = 620

    var body: some View {
        let _ = {
            state.latestCode = code
            state.latestIsDark = palette.isDark
            state.latestIsStreaming = isStreaming
        }()
        let cached = MermaidSVGCache.get(code: code, isDark: palette.isDark)
        let displayImage = state.renderedImage ?? cached?.image
        let plan: ChineseTypography.DiagramDisplayPlan? = displayImage.map {
            ChineseTypography.planDiagramDisplay(
                naturalSize: $0.size,
                containerWidth: max(200, availableWidth),
                maxHeight: Self.maxInlineFitHeight
            )
        }
        let canToggleActualSize = (plan?.canToggleActualSize == true) && !state.showSource && !state.renderFailed

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: palette.accent))
                Text("Mermaid 图表")
                    .font(.system(size: max(10.5, fontSize - 3), weight: .semibold))
                    .foregroundColor(Color(hex: palette.textSec))

                Spacer()

                if canToggleActualSize {
                    Button {
                        state.actualSizeMode.toggle()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: state.actualSizeMode ? "arrow.down.right.and.arrow.up.left" : "1.square")
                                .font(.system(size: 10))
                            Text(state.actualSizeMode ? "适应卡片" : "1:1 原图")
                        }
                        .font(.system(size: max(10.5, fontSize - 3)))
                        .foregroundColor(Color(hex: state.actualSizeMode ? palette.accentText : palette.textSec))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(hex: state.actualSizeMode ? palette.accentTint : palette.bgWin).opacity(state.actualSizeMode ? 1 : 0.6))
                        .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help(state.actualSizeMode ? "适应卡片宽度" : "按 1:1 原图查看")
                }

                if state.renderFailed {
                    Button {
                        state.renderFailed = false
                        state.showSource = false
                        state.loadedKey = ""
                        triggerWorkerRenderIfNeeded(code: state.latestCode, isDark: state.latestIsDark, isStreaming: state.latestIsStreaming)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10))
                            Text("重试")
                        }
                        .font(.system(size: max(10.5, fontSize - 3)))
                        .foregroundColor(Color(hex: palette.accentText))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(hex: palette.accentTint))
                        .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help("重新渲染图表")
                } else {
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
                    .help("放大查看")
                }

                Button {
                    if state.renderFailed {
                        state.renderFailed = false
                        state.showSource = false
                        state.loadedKey = ""
                        triggerWorkerRenderIfNeeded(code: state.latestCode, isDark: state.latestIsDark, isStreaming: state.latestIsStreaming)
                    } else {
                        state.showSource.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: (state.showSource || state.renderFailed) ? "eye" : "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 10))
                        Text((state.showSource || state.renderFailed) ? "查看图表" : "查看源码")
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

            if !state.showSource && !state.renderFailed {
                Group {
                    if let img = displayImage, let plan {
                        let naturalW = plan.naturalSize.width
                        let naturalH = plan.naturalSize.height
                        if state.actualSizeMode {
                            let viewportH = ChineseTypography.actualDiagramViewportHeight(
                                naturalHeight: naturalH,
                                maxHeight: Self.maxInlineFitHeight
                            )
                            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                                Image(nsImage: img)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: naturalW, height: naturalH)
                                    .padding(8)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        MermaidPreviewPanelController.shared.show(code: code, palette: palette)
                                    }
                                    .help("可拖拽滚动，点击放大")
                            }
                            .frame(height: viewportH)
                        } else {
                            // Use exact computed dimensions so SwiftUI cannot compress or pad the diagram.
                            Image(nsImage: img)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: plan.displaySize.width, height: plan.displaySize.height)
                                .padding(.vertical, plan.verticalPadding)
                                .padding(.horizontal, 8)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .fixedSize(horizontal: false, vertical: true)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    MermaidPreviewPanelController.shared.show(code: code, palette: palette)
                                }
                                .help("点击放大")
                        }
                    } else {
                        let estH = ChineseTypography.estimateDiagramPlaceholderHeight(for: code)
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.75)
                            Text(isStreaming && displayImage == nil ? "正在生成图表…" : "正在渲染图表…")
                                .font(.system(size: max(11.5, fontSize - 2)))
                                .foregroundColor(Color(hex: palette.textMuted))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: estH)
                    }
                }
                .transaction { $0.animation = nil }
                .background(Color(hex: palette.isDark ? "#12151B" : "#FFFFFF"))
            }
        }
        .transaction { $0.animation = nil }
        .onAppear {
            state.latestCode = code
            state.latestIsDark = palette.isDark
            state.latestIsStreaming = isStreaming
            triggerWorkerRenderIfNeeded(code: code, isDark: palette.isDark, isStreaming: isStreaming)
        }
        .onChange(of: code) { newCode in
            state.latestCode = newCode
            state.renderFailed = false
            triggerWorkerRenderIfNeeded(code: newCode, isDark: state.latestIsDark, isStreaming: state.latestIsStreaming)
        }
        .onChange(of: palette.isDark) { newIsDark in
            state.latestIsDark = newIsDark
            state.renderFailed = false
            triggerWorkerRenderIfNeeded(code: state.latestCode, isDark: newIsDark, isStreaming: state.latestIsStreaming)
        }
        .onChange(of: isStreaming) { nowStreaming in
            state.latestIsStreaming = nowStreaming
            let hasImage = (state.renderedImage ?? MermaidSVGCache.get(code: state.latestCode, isDark: state.latestIsDark)?.image) != nil
            if ChineseTypography.shouldRetryMermaidOnTransition(wasStreaming: !nowStreaming, isStreaming: nowStreaming, hasImage: hasImage) {
                state.renderFailed = false
                state.loadedKey = ""
                triggerWorkerRenderIfNeeded(code: state.latestCode, isDark: state.latestIsDark, isStreaming: nowStreaming)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(hex: palette.borderLight), lineWidth: 1)
        )
    }

    private func triggerWorkerRenderIfNeeded(code codeSnap: String, isDark isDarkSnap: Bool, isStreaming streamingNow: Bool) {
        let key = "\(isDarkSnap ? 1 : 0)|\(codeSnap.hashValue)|\(codeSnap.count)"
        // Avoid mutating @Published state on cache hits — body already renders the cached NSImage on frame 1.
        if MermaidSVGCache.get(code: codeSnap, isDark: isDarkSnap)?.image != nil {
            state.loadedKey = key
            return
        }
        guard ChineseTypography.shouldAttemptMermaidRender(code: codeSnap, isStreaming: streamingNow) else {
            return
        }
        if state.loadedKey == key && state.isLoading { return }
        state.loadedKey = key
        state.isLoading = true
        let initOpts = MermaidWebView.mermaidInitOptions(isDark: isDarkSnap)
        let extraCSS = MermaidWebView.mermaidExtraCSS(isDark: isDarkSnap)
        let cardState = state
        Task { @MainActor [weak cardState] in
            let res = await DiagramRenderWorker.shared.renderMermaid(
                code: codeSnap,
                isDark: isDarkSnap,
                initOptions: initOpts,
                extraCSS: extraCSS,
                shouldRun: { [weak cardState] in
                    cardState?.loadedKey == key
                }
            )
            guard self.state.loadedKey == key else { return }
            self.state.isLoading = false
            if let res {
                MermaidSVGCache.set(code: codeSnap, isDark: isDarkSnap, svg: res.svg, height: res.height, image: res.image)
                self.state.renderedImage = res.image
                self.state.renderedHeight = max(80, min(2400, res.height))
                self.state.renderFailed = false
            } else {
                self.state.renderFailed = true
            }
        }
    }
}

@MainActor
enum WebKitWarmup {
    private static var didWarmUp = false
    private static var warmupWebView: WKWebView?

    static func warmUpIfNeeded() {
        guard !didWarmUp else { return }
        didWarmUp = true
        DiagramRenderWorker.shared.warmUpIfNeeded()
    }
}

final class PassThroughScrollWKWebView: WKWebView {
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

final class VisibleWebContainer: NSView {
    var onVisible: (() -> NSView?)?
    private var mounted = false
    private var boundsObserver: NSObjectProtocol?
    private weak var observedClipView: NSClipView?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attachBoundsObserverIfNeeded()
        mountIfVisible()
        DispatchQueue.main.async { [weak self] in
            self?.attachBoundsObserverIfNeeded()
            self?.mountIfVisible()
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if superview == nil {
            detachBoundsObserver()
        } else {
            attachBoundsObserverIfNeeded()
            mountIfVisible()
        }
    }

    override func layout() {
        super.layout()
        subviews.first?.frame = bounds
        if !mounted {
            attachBoundsObserverIfNeeded()
            mountIfVisible()
        }
    }

    deinit {
        detachBoundsObserver()
    }

    private func detachBoundsObserver() {
        if let boundsObserver {
            NotificationCenter.default.removeObserver(boundsObserver)
            self.boundsObserver = nil
        }
        observedClipView = nil
    }

    private func attachBoundsObserverIfNeeded() {
        guard !mounted, let clip = ancestorClipView() else { return }
        if observedClipView === clip, boundsObserver != nil { return }
        detachBoundsObserver()
        clip.postsBoundsChangedNotifications = true
        observedClipView = clip
        boundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: clip,
            queue: .main
        ) { [weak self] _ in
            self?.mountIfVisible()
        }
    }

    private func ancestorClipView() -> NSClipView? {
        if let clip = enclosingScrollView?.contentView { return clip }
        var view = superview
        while let current = view {
            if let clip = current as? NSClipView { return clip }
            if let scroll = current as? NSScrollView { return scroll.contentView }
            view = current.superview
        }
        return nil
    }

    private func mountIfVisible() {
        guard !mounted, bounds.width > 1, bounds.height > 1, let window, let content = window.contentView else { return }
        let viewRect = convert(bounds, to: nil)
        let visibleRect = content.convert(content.bounds, to: nil).insetBy(dx: -8, dy: -320)
        guard viewRect.intersects(visibleRect), let web = onVisible?() else { return }
        mounted = true
        detachBoundsObserver()
        web.frame = bounds
        web.autoresizingMask = [.width, .height]
        addSubview(web)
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

    func makeNSView(context: Context) -> VisibleWebContainer {
        let host = VisibleWebContainer()
        host.onVisible = {
            guard context.coordinator.webView == nil else { return nil }
            let ucc = WKUserContentController()
            ucc.add(context.coordinator, name: "mermaidBridge")
            let cfg = WKWebViewConfiguration()
            cfg.userContentController = ucc
            let webView = PassThroughScrollWKWebView(frame: .zero, configuration: cfg)
            webView.setValue(false, forKey: "drawsBackground")
            context.coordinator.webView = webView
            context.coordinator.scheduleLoad(code: context.coordinator.parent.code, isDark: context.coordinator.parent.isDark) {
                context.coordinator.parent.loadHTML(into: webView, context: context)
            }
            return webView
        }
        return host
    }

    func updateNSView(_ host: VisibleWebContainer, context: Context) {
        context.coordinator.parent = self
        guard let webView = context.coordinator.webView else { return }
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
              flowchart: { curve: 'basis', padding: 10, nodeSpacing: 26, rankSpacing: 34, htmlLabels: true, useMaxWidth: false },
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
              flowchart: { curve: 'basis', padding: 10, nodeSpacing: 26, rankSpacing: 34, htmlLabels: true, useMaxWidth: false },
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
