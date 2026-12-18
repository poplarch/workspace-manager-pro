import Carbon
import AppKit

public enum HotkeyHelper {
    private static let keyCodes: [String: UInt32] = [
        "a": UInt32(kVK_ANSI_A), "s": UInt32(kVK_ANSI_S), "d": UInt32(kVK_ANSI_D),
        "f": UInt32(kVK_ANSI_F), "h": UInt32(kVK_ANSI_H), "g": UInt32(kVK_ANSI_G),
        "z": UInt32(kVK_ANSI_Z), "x": UInt32(kVK_ANSI_X), "c": UInt32(kVK_ANSI_C),
        "v": UInt32(kVK_ANSI_V), "b": UInt32(kVK_ANSI_B), "q": UInt32(kVK_ANSI_Q),
        "w": UInt32(kVK_ANSI_W), "e": UInt32(kVK_ANSI_E), "r": UInt32(kVK_ANSI_R),
        "y": UInt32(kVK_ANSI_Y), "t": UInt32(kVK_ANSI_T), "1": UInt32(kVK_ANSI_1),
        "2": UInt32(kVK_ANSI_2), "3": UInt32(kVK_ANSI_3), "4": UInt32(kVK_ANSI_4),
        "6": UInt32(kVK_ANSI_6), "5": UInt32(kVK_ANSI_5), "9": UInt32(kVK_ANSI_9),
        "7": UInt32(kVK_ANSI_7), "8": UInt32(kVK_ANSI_8), "0": UInt32(kVK_ANSI_0),
        "o": UInt32(kVK_ANSI_O), "u": UInt32(kVK_ANSI_U), "i": UInt32(kVK_ANSI_I),
        "p": UInt32(kVK_ANSI_P), "l": UInt32(kVK_ANSI_L), "j": UInt32(kVK_ANSI_J),
        "k": UInt32(kVK_ANSI_K), "n": UInt32(kVK_ANSI_N), "m": UInt32(kVK_ANSI_M),
        "enter": UInt32(kVK_Return), "return": UInt32(kVK_Return),
        "tab": UInt32(kVK_Tab), "space": UInt32(kVK_Space),
        "f1": UInt32(kVK_F1), "f2": UInt32(kVK_F2), "f3": UInt32(kVK_F3),
        "f4": UInt32(kVK_F4), "f5": UInt32(kVK_F5), "f6": UInt32(kVK_F6),
        "f7": UInt32(kVK_F7), "f8": UInt32(kVK_F8), "f9": UInt32(kVK_F9),
        "f10": UInt32(kVK_F10), "f11": UInt32(kVK_F11), "f12": UInt32(kVK_F12),
        "left": UInt32(kVK_LeftArrow), "right": UInt32(kVK_RightArrow),
        "down": UInt32(kVK_DownArrow), "up": UInt32(kVK_UpArrow)
    ]

    public static func formatShortcut(_ seq: String) -> String {
        let parts = seq.split(separator: "+").map(String.init)
        let map: [String: String] = [
            "Ctrl": "⌘",
            "Cmd": "⌘",
            "Command": "⌘",
            "Shift": "⇧",
            "Alt": "⌥",
            "Option": "⌥",
            "Meta": "^",
            "Control": "^",
            "Return": "↩",
            "Delete": "⌫",
            "Up": "↑",
            "Down": "↓"
        ]
        // Note: In PyQt5 config, "Ctrl+Cmd+W" means Control + Command + W (in hotkey_manager.py).
        // For display in UI tooltips, if "Cmd" is present, "Ctrl" means Control (^).
        let hasCmd = parts.contains { $0.caseInsensitiveCompare("Cmd") == .orderedSame || $0.caseInsensitiveCompare("Command") == .orderedSame }
        let out: [String] = parts.map { p in
            if hasCmd && p.caseInsensitiveCompare("Ctrl") == .orderedSame {
                return "^"
            }
            return map[p] ?? p
        }
        let mods = Set(["⌘", "⇧", "⌥", "^"])
        if out.count > 1 && out.dropLast().allSatisfy({ mods.contains($0) }) {
            return out.joined()
        }
        return out.joined(separator: "+")
    }

    public static func checkConflict(_ hotkeyStr: String) -> (level: String, message: String) {
        let trimmed = hotkeyStr.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "禁用" || trimmed.lowercased() == "none" {
            return ("ok", "已禁用全局唤醒")
        }
        let norm = trimmed.split(separator: "+")
            .map { $0.trimmingCharacters(in: .whitespaces).capitalized }
            .filter { !$0.isEmpty }
            .joined(separator: "+")
        let low = norm.lowercased()

        let osConflicts: [String: String] = [
            "cmd+space": "与 MacOS 聚焦搜索 (Spotlight) 冲突",
            "cmd+q": "与 MacOS 系统退出应用快捷键冲突",
            "cmd+w": "与 MacOS 关闭窗口快捷键冲突",
            "cmd+h": "与 MacOS 隐藏窗口快捷键冲突",
            "cmd+m": "与 MacOS 最小化快捷键冲突",
            "cmd+tab": "与 MacOS 切换应用快捷键冲突",
            "ctrl+space": "可能与 MacOS 输入法切换快捷键冲突"
        ]
        if let msg = osConflicts[low] {
            return ("error", "系统冲突：\(msg)")
        }

        let appShortcuts: Set<String> = [
            "f1", "f2", "f5", "ctrl+f", "ctrl+o", "ctrl+s", "ctrl+r",
            "ctrl+b", "ctrl+l", "ctrl+c", "ctrl+v", "ctrl+a", "ctrl+q",
            "cmd+f", "cmd+o", "cmd+s", "cmd+r", "cmd+b", "cmd+l",
            "cmd+c", "cmd+v", "cmd+a"
        ]
        if appShortcuts.contains(low) {
            return ("warn", "提示：与软件内部快捷键相同，建议加上 Shift 或改用 Option")
        }
        return ("ok", "可用：\(norm)")
    }

    static func parseCarbonHotkey(_ hotkeyStr: String) -> (keyCode: UInt32, modifiers: UInt32)? {
        let trimmed = hotkeyStr.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "禁用" || trimmed.lowercased() == "none" {
            return nil
        }
        var mods: UInt32 = 0
        var keyCode: UInt32?
        for raw in trimmed.split(separator: "+") {
            let tok = raw.trimmingCharacters(in: .whitespaces).lowercased()
            switch tok {
            case "ctrl", "control": mods |= UInt32(controlKey)
            case "alt", "option": mods |= UInt32(optionKey)
            case "shift": mods |= UInt32(shiftKey)
            case "cmd", "command", "win", "meta": mods |= UInt32(cmdKey)
            default:
                if let kc = keyCodes[tok] {
                    keyCode = kc
                }
            }
        }
        guard let kc = keyCode else { return nil }
        return (kc, mods)
    }
}

public final class GlobalHotkeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var onTrigger: (() -> Void)?

    public init() {}

    deinit {
        unregister()
    }

    public func register(hotkey: String, onTrigger: @escaping () -> Void) -> Bool {
        unregister()
        self.onTrigger = onTrigger
        guard let parsed = HotkeyHelper.parseCarbonHotkey(hotkey) else {
            return false
        }

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let statusHandler = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData -> OSStatus in
                guard let userData = userData else { return noErr }
                let mgr = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    mgr.onTrigger?()
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
        guard statusHandler == noErr else { return false }

        let hotKeyID = EventHotKeyID(signature: 0x574D5052, id: 1) // 'WMPR'
        let regStatus = RegisterEventHotKey(
            parsed.keyCode,
            parsed.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        return regStatus == noErr
    }

    public func unregister() {
        if let hk = hotKeyRef {
            UnregisterEventHotKey(hk)
            hotKeyRef = nil
        }
        if let eh = eventHandlerRef {
            RemoveEventHandler(eh)
            eventHandlerRef = nil
        }
    }
}
