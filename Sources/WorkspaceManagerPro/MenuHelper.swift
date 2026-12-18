import AppKit
import SwiftUI

enum MenuHelper {
    /// 生成带单色 SF Symbol 图标（或等宽空白占位）的 NSMenuItem 富文本标题，绕过 macOS 26/27 对低部署目标隐藏 NSMenuItem.image 的限制，
    /// 并通过固定 16×14 画布确保所有菜单项文字左边缘像素级对齐。
    static func attributedTitle(_ title: String, symbol: String?) -> NSAttributedString {
        let str = NSMutableAttributedString()
        let boxW: CGFloat = 16
        let boxH: CGFloat = 14
        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        if let symbol = symbol, !symbol.isEmpty,
           let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
            let canvas = NSImage(size: NSSize(width: boxW, height: boxH), flipped: false) { _ in
                let sz = sym.size
                let scale = min(boxW / max(1, sz.width), boxH / max(1, sz.height), 1.0)
                let drawW = sz.width * scale
                let drawH = sz.height * scale
                let x = (boxW - drawW) / 2
                let y = (boxH - drawH) / 2
                sym.draw(
                    in: NSRect(x: x, y: y, width: drawW, height: drawH),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0
                )
                return true
            }
            canvas.isTemplate = true
            let att = NSTextAttachment()
            att.image = canvas
            att.bounds = CGRect(x: 0, y: -2.5, width: boxW, height: boxH)
            str.append(NSAttributedString(attachment: att))
            str.append(NSAttributedString(string: "  "))
        } else {
            let blank = NSImage(size: NSSize(width: boxW, height: boxH))
            let att = NSTextAttachment()
            att.image = blank
            att.bounds = CGRect(x: 0, y: -2.5, width: boxW, height: boxH)
            str.append(NSAttributedString(attachment: att))
            str.append(NSAttributedString(string: "  "))
        }
        str.append(NSAttributedString(string: title))
        return str
    }

    static func attributedTitleTrailing(_ title: String, symbol: String) -> NSAttributedString {
        let str = NSMutableAttributedString(string: title)
        let boxW: CGFloat = 14
        let boxH: CGFloat = 12
        let cfg = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
            let canvas = NSImage(size: NSSize(width: boxW, height: boxH), flipped: false) { _ in
                let sz = sym.size
                let scale = min(boxW / max(1, sz.width), boxH / max(1, sz.height), 1.0)
                let drawW = sz.width * scale
                let drawH = sz.height * scale
                let x = (boxW - drawW) / 2
                let y = (boxH - drawH) / 2
                sym.draw(
                    in: NSRect(x: x, y: y, width: drawW, height: drawH),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0
                )
                return true
            }
            canvas.isTemplate = true
            let att = NSTextAttachment()
            att.image = canvas
            att.bounds = CGRect(x: 0, y: -1.5, width: boxW, height: boxH)
            str.append(NSAttributedString(string: "  "))
            str.append(NSAttributedString(attachment: att))
        }
        return str
    }

    static func item(
        _ title: String,
        symbol: String? = nil,
        reserveIconSpace: Bool = false,
        target: AnyObject? = nil,
        action: Selector? = nil,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags = []
    ) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        mi.target = target
        mi.keyEquivalentModifierMask = modifiers
        if symbol != nil || reserveIconSpace {
            mi.attributedTitle = attributedTitle(title, symbol: symbol)
        }
        return mi
    }
}

final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(
        _ title: String,
        symbol: String? = nil,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags = [],
        handler: @escaping () -> Void
    ) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: keyEquivalent)
        self.target = self
        self.keyEquivalentModifierMask = modifiers
        if let symbol = symbol {
            self.attributedTitle = MenuHelper.attributedTitle(title, symbol: symbol)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func invoke() {
        handler()
    }
}

/// 仅拦截右键点击以弹出原生 NSMenu，左键点击与拖拽透传给下层 SwiftUI 视图。
struct RightClickMenuOverlay: NSViewRepresentable {
    let buildMenu: () -> NSMenu

    func makeNSView(context: Context) -> RightClickMenuNSView {
        let v = RightClickMenuNSView()
        v.buildMenu = buildMenu
        return v
    }

    func updateNSView(_ nsView: RightClickMenuNSView, context: Context) {
        nsView.buildMenu = buildMenu
    }
}

final class RightClickMenuNSView: NSView {
    var buildMenu: (() -> NSMenu)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let ev = NSApp.currentEvent else { return nil }
        let isRightClick = ev.type == .rightMouseDown
            || ev.type == .rightMouseUp
            || (ev.type == .leftMouseDown && ev.modifierFlags.contains(.control))
        guard isRightClick else { return nil }
        let localPt = convert(point, from: superview)
        return bounds.contains(localPt) ? self : nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        buildMenu?()
    }
}
