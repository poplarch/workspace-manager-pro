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

final class MarkdownImageLoaderState: ObservableObject {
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

