import AppKit
import Quartz
import SwiftUI
import WorkspaceManagerCore

enum AttachmentThumbnailHelper {
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "gif", "heic", "bmp", "tiff", "tif"
    ]
    private static let thumbCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 120
        return c
    }()
    private static let iconCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 120
        return c
    }()

    static func isImageFile(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        return imageExtensions.contains(ext)
    }

    static func thumbnail(for path: String, maxPixelSize: CGFloat = 96) -> NSImage? {
        let key = "\(path)#\(Int(maxPixelSize))" as NSString
        if let cached = thumbCache.object(forKey: key) {
            return cached
        }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let url = URL(fileURLWithPath: path) as CFURL
        guard let src = CGImageSourceCreateWithURL(url, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            return nil
        }
        let img = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
        thumbCache.setObject(img, forKey: key)
        return img
    }

    static func fileIcon(for path: String) -> NSImage {
        let key = path as NSString
        if let cached = iconCache.object(forKey: key) {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 32, height: 32)
        iconCache.setObject(icon, forKey: key)
        return icon
    }
}

final class AttachmentPreviewPanelController: NSObject, NSWindowDelegate {
    static let shared = AttachmentPreviewPanelController()

    private var panel: NSPanel?
    private var contentContainer: NSView?
    private var activePreviewView: QLPreviewView?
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

    func preview(attachment: AIAttachment) {
        let url = URL(fileURLWithPath: attachment.path)
        guard FileManager.default.fileExists(atPath: attachment.path) else {
            NSSound.beep()
            return
        }
        currentURL = url
        ensurePanel()
        titleLabel?.stringValue = "\(attachment.name)  (\(attachment.isDirectory ? "文件夹" : attachment.sizeStr))"

        if let panel = panel {
            if !panel.isVisible {
                panel.center()
            }
            panel.orderFrontRegardless()
            panel.makeKeyAndOrderFront(nil)
        }

        loadContent(for: url, isImage: AttachmentThumbnailHelper.isImageFile(attachment.path))
    }

    func previewImage(_ image: NSImage, title: String, sourceURL: URL? = nil) {
        currentURL = sourceURL
        ensurePanel()
        titleLabel?.stringValue = title

        if let panel = panel {
            if !panel.isVisible {
                panel.center()
            }
            panel.orderFrontRegardless()
            panel.makeKeyAndOrderFront(nil)
        }

        guard let container = contentContainer else { return }
        clearContent()
        let imageView = NSImageView()
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyDown
        imageView.imageAlignment = .alignCenter
        imageView.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            imageView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            imageView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12)
        ])
    }

    private func loadContent(for url: URL, isImage: Bool) {
        guard let container = contentContainer else { return }
        clearContent()

        if isImage, let image = NSImage(contentsOf: url) {
            let imageView = NSImageView()
            imageView.image = image
            imageView.imageScaling = .scaleProportionallyDown
            imageView.imageAlignment = .alignCenter
            imageView.translatesAutoresizingMaskIntoConstraints = false

            container.addSubview(imageView)
            NSLayoutConstraint.activate([
                imageView.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
                imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
                imageView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
                imageView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12)
            ])
            return
        }

        // Create a fresh QLPreviewView each time so a previously deactivated instance is never reused
        if let ql = QLPreviewView(frame: container.bounds, style: .normal) {
            ql.autostarts = true
            ql.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(ql)
            NSLayoutConstraint.activate([
                ql.topAnchor.constraint(equalTo: container.topAnchor),
                ql.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                ql.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                ql.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
            ql.previewItem = url as NSURL
            activePreviewView = ql
        }
    }

    private func clearContent() {
        if let ql = activePreviewView {
            ql.removeFromSuperview()
            activePreviewView = nil
        }
        contentContainer?.subviews.forEach { $0.removeFromSuperview() }
    }

    private func ensurePanel() {
        if panel != nil { return }

        let p = PreviewEscPanel(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 580),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.title = "附件预览"
        p.minSize = NSSize(width: 420, height: 320)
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

        let finderBtn = NSButton(title: "在 Finder 中显示", target: self, action: #selector(revealInFinder))
        finderBtn.bezelStyle = .rounded
        finderBtn.controlSize = .small
        finderBtn.translatesAutoresizingMaskIntoConstraints = false

        let openBtn = NSButton(title: "默认应用打开", target: self, action: #selector(openWithDefaultApp))
        openBtn.bezelStyle = .rounded
        openBtn.controlSize = .small
        openBtn.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(label)
        header.addSubview(finderBtn)
        header.addSubview(openBtn)

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(header)
        root.addSubview(divider)
        root.addSubview(container)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 42),

            label.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: finderBtn.leadingAnchor, constant: -10),

            openBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),
            openBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            finderBtn.trailingAnchor.constraint(equalTo: openBtn.leadingAnchor, constant: -8),
            finderBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            divider.topAnchor.constraint(equalTo: header.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            container.topAnchor.constraint(equalTo: divider.bottomAnchor),
            container.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        p.contentView = root
        self.panel = p
        self.contentContainer = container
        self.titleLabel = label
    }

    @objc private func revealInFinder() {
        guard let url = currentURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func openWithDefaultApp() {
        guard let url = currentURL else { return }
        NSWorkspace.shared.open(url)
    }

    func windowWillClose(_ notification: Notification) {
        clearContent()
    }
}

private final class PreviewEscPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}
