import AppKit
import SwiftUI
import WebKit
import WorkspaceManagerCore

enum WebPreviewCommand: Equatable {
    case back
    case forward
    case reload
}

@MainActor
final class WebPreviewPanelController: ObservableObject {
    static let shared = WebPreviewPanelController()

    @Published var url: URL?
    @Published var mobile = true
    @Published var pageTitle = ""
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var command: WebPreviewCommand?

    func show(url: URL, palette: ThemePalette) {
        guard let http = Self.webURL(url) else { return }
        _ = palette
        if self.url != http {
            pageTitle = http.host ?? http.absoluteString
        }
        self.url = http
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.delegate is AppDelegate }?.makeKeyAndOrderFront(nil)
    }

    func close() {
        url = nil
        command = nil
    }

    func owns(_ window: NSWindow?) -> Bool { false }

    func containsScreenPoint(_ point: NSPoint) -> Bool { false }

    private static func webURL(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }
}

struct WebPreviewDrawer: View {
    @ObservedObject var preview: WebPreviewPanelController
    let palette: ThemePalette

    var body: some View {
        if let url = preview.url {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button { preview.command = .back } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!preview.canGoBack)
                    Button { preview.command = .forward } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!preview.canGoForward)
                    Text(preview.pageTitle.isEmpty ? (url.host ?? url.absoluteString) : preview.pageTitle)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 0) {
                        WebPreviewModeButton(title: "手机", selected: preview.mobile, palette: palette) {
                            preview.mobile = true
                        }
                        WebPreviewModeButton(title: "桌面", selected: !preview.mobile, palette: palette) {
                            preview.mobile = false
                        }
                    }
                    .background(Color(hex: palette.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: palette.border), lineWidth: 1))
                    .cornerRadius(6)
                    Button { NSWorkspace.shared.open(preview.url ?? url) } label: {
                        Image(systemName: "safari")
                    }
                    .help("在浏览器中打开")
                    Button { preview.close() } label: {
                        Image(systemName: "xmark")
                    }
                    .help("关闭预览")
                }
                .buttonStyle(.plain)
                .foregroundColor(Color(hex: palette.text))
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Color(hex: palette.bgCard))

                WebPreviewRepresentable(
                    url: url,
                    mobile: preview.mobile,
                    command: preview.command,
                    onCommandConsumed: { preview.command = nil },
                    onNavigate: { title, back, forward, current in
                        preview.pageTitle = title
                        preview.canGoBack = back
                        preview.canGoForward = forward
                        if let current { preview.url = current }
                    }
                )
            }
            .frame(width: 420)
            .background(Color(hex: palette.bgWin))
            .overlay(alignment: .leading) {
                Rectangle().fill(Color(hex: palette.border)).frame(width: 1)
            }
            .transition(.move(edge: .trailing))
        }
    }
}

private struct WebPreviewModeButton: View {
    let title: String
    let selected: Bool
    let palette: ThemePalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .foregroundColor(Color(hex: selected ? palette.accentText : palette.textSec))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(selected ? Color(hex: palette.accentTint) : Color.clear)
                .cornerRadius(5)
        }
        .buttonStyle(.plain)
    }
}

private struct WebPreviewRepresentable: NSViewRepresentable {
    let url: URL
    let mobile: Bool
    let command: WebPreviewCommand?
    let onCommandConsumed: () -> Void
    let onNavigate: (String, Bool, Bool, URL?) -> Void

    static let mobileUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
    static let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

    func makeCoordinator() -> Coordinator { Coordinator(onNavigate: onNavigate) }

    func makeNSView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        web.customUserAgent = mobile ? Self.mobileUserAgent : Self.desktopUserAgent
        context.coordinator.lastURL = url
        context.coordinator.mobile = mobile
        web.load(URLRequest(url: url))
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        if context.coordinator.mobile != mobile {
            context.coordinator.mobile = mobile
            web.customUserAgent = mobile ? Self.mobileUserAgent : Self.desktopUserAgent
            if !mobile, let current = web.url, let desktop = Self.desktopHostURL(current), desktop != current {
                context.coordinator.lastURL = desktop
                web.load(URLRequest(url: desktop))
            } else {
                web.reload()
            }
        }
        if context.coordinator.lastURL != url {
            context.coordinator.lastURL = url
            web.load(URLRequest(url: url))
        }
        if let command {
            switch command {
            case .back where web.canGoBack: web.goBack()
            case .forward where web.canGoForward: web.goForward()
            case .reload: web.reload()
            default: break
            }
            DispatchQueue.main.async { onCommandConsumed() }
        }
    }

    /// `en.m.wikipedia.org` and `m.example.com` keep serving the phone page even with a desktop browser.
    private static func desktopHostURL(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = parts.host else { return nil }
        var labels = host.split(separator: ".").map(String.init)
        guard let index = labels.firstIndex(of: "m"), labels.count >= 3 else { return nil }
        labels.remove(at: index)
        parts.host = labels.joined(separator: ".")
        return parts.url
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var lastURL: URL?
        var mobile = true
        let onNavigate: (String, Bool, Bool, URL?) -> Void

        init(onNavigate: @escaping (String, Bool, Bool, URL?) -> Void) {
            self.onNavigate = onNavigate
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            preferences: WKWebpagePreferences,
            decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
        ) {
            preferences.preferredContentMode = mobile ? .mobile : .desktop
            decisionHandler(.allow, preferences)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let content = mobile ? "width=device-width, initial-scale=1" : "width=1200"
            let js = """
            (function(){
              var m = document.querySelector('meta[name="viewport"]');
              if (!m) { m = document.createElement('meta'); m.setAttribute('name','viewport'); (document.head || document.documentElement).appendChild(m); }
              m.setAttribute('content', '\(content)');
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
            let title = webView.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let shown = title.isEmpty ? (webView.url?.host ?? "") : title
            onNavigate(shown, webView.canGoBack, webView.canGoForward, webView.url)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }
    }
}
