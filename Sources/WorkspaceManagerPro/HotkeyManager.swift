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
            "Ctrl": "⌃",
            "Control": "⌃",
            "Cmd": "⌘",
            "Command": "⌘",
            "Shift": "⇧",
            "Alt": "⌥",
            "Option": "⌥",
            "Meta": "⌘",
            "Return": "↩",
            "Delete": "⌫",
            "Up": "↑",
            "Down": "↓"
        ]
        let out: [String] = parts.map { p in
            let cap = p.prefix(1).uppercased() + p.dropFirst().lowercased()
            return map[p] ?? map[cap] ?? p
        }
        let mods = Set(["⌘", "⇧", "⌥", "⌃"])
        if out.count > 1 && out.dropLast().allSatisfy({ mods.contains($0) }) {
            return out.joined()
        }
        return out.joined(separator: "+")
    }

    public static func canonicalHotkey(_ hotkeyStr: String) -> String {
        hotkeyStr.split(separator: "+")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
            .map { tok in
                switch tok {
                case "control": return "ctrl"
                case "option": return "alt"
                case "command", "meta", "win": return "cmd"
                case "enter": return "return"
                default: return tok
                }
            }
            .sorted()
            .joined(separator: "+")
    }

    public static func checkConflict(_ hotkeyStr: String, otherHotkey: String? = nil) -> (level: String, message: String) {
        let trimmed = hotkeyStr.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "禁用" || trimmed.lowercased() == "none" {
            return ("ok", "已禁用全局唤醒")
        }
        let norm = trimmed.split(separator: "+")
            .map { $0.trimmingCharacters(in: .whitespaces).capitalized }
            .filter { !$0.isEmpty }
            .joined(separator: "+")
        let low = norm.lowercased()

        if let other = otherHotkey {
            let c1 = canonicalHotkey(trimmed)
            let c2 = canonicalHotkey(other)
            if !c1.isEmpty && c1 == c2 {
                return ("error", "冲突：与另一个全局快捷键重复")
            }
        }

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

    private static let keyNamesByCode: [UInt16: String] = [
        UInt16(kVK_ANSI_A): "A", UInt16(kVK_ANSI_S): "S", UInt16(kVK_ANSI_D): "D",
        UInt16(kVK_ANSI_F): "F", UInt16(kVK_ANSI_H): "H", UInt16(kVK_ANSI_G): "G",
        UInt16(kVK_ANSI_Z): "Z", UInt16(kVK_ANSI_X): "X", UInt16(kVK_ANSI_C): "C",
        UInt16(kVK_ANSI_V): "V", UInt16(kVK_ANSI_B): "B", UInt16(kVK_ANSI_Q): "Q",
        UInt16(kVK_ANSI_W): "W", UInt16(kVK_ANSI_E): "E", UInt16(kVK_ANSI_R): "R",
        UInt16(kVK_ANSI_Y): "Y", UInt16(kVK_ANSI_T): "T", UInt16(kVK_ANSI_1): "1",
        UInt16(kVK_ANSI_2): "2", UInt16(kVK_ANSI_3): "3", UInt16(kVK_ANSI_4): "4",
        UInt16(kVK_ANSI_6): "6", UInt16(kVK_ANSI_5): "5", UInt16(kVK_ANSI_9): "9",
        UInt16(kVK_ANSI_7): "7", UInt16(kVK_ANSI_8): "8", UInt16(kVK_ANSI_0): "0",
        UInt16(kVK_ANSI_O): "O", UInt16(kVK_ANSI_U): "U", UInt16(kVK_ANSI_I): "I",
        UInt16(kVK_ANSI_P): "P", UInt16(kVK_ANSI_L): "L", UInt16(kVK_ANSI_J): "J",
        UInt16(kVK_ANSI_K): "K", UInt16(kVK_ANSI_N): "N", UInt16(kVK_ANSI_M): "M",
        UInt16(kVK_Return): "Return", UInt16(kVK_Tab): "Tab", UInt16(kVK_Space): "Space",
        UInt16(kVK_F1): "F1", UInt16(kVK_F2): "F2", UInt16(kVK_F3): "F3",
        UInt16(kVK_F4): "F4", UInt16(kVK_F5): "F5", UInt16(kVK_F6): "F6",
        UInt16(kVK_F7): "F7", UInt16(kVK_F8): "F8", UInt16(kVK_F9): "F9",
        UInt16(kVK_F10): "F10", UInt16(kVK_F11): "F11", UInt16(kVK_F12): "F12",
        UInt16(kVK_LeftArrow): "Left", UInt16(kVK_RightArrow): "Right",
        UInt16(kVK_DownArrow): "Down", UInt16(kVK_UpArrow): "Up"
    ]

    public static func formatEventToHotkeyString(_ event: NSEvent) -> String? {
        guard let keyName = keyNamesByCode[event.keyCode] else { return nil }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var parts: [String] = []
        if flags.contains(.control) { parts.append("Ctrl") }
        if flags.contains(.option) { parts.append("Alt") }
        if flags.contains(.shift) { parts.append("Shift") }
        if flags.contains(.command) { parts.append("Cmd") }

        let isFunctionKey = keyName.hasPrefix("F") && Int(keyName.dropFirst()) != nil
        guard !parts.isEmpty || isFunctionKey else { return nil }
        parts.append(keyName)
        return parts.joined(separator: "+")
    }
}

public final class GlobalHotkeyManager {
    private static let tableLock = NSLock()
    private static var nextHotkeyId: UInt32 = 1
    private static var activeManagers: [WeakManagerBox] = []
    private static var isSuspended: Bool = false

    private final class WeakManagerBox {
        weak var value: GlobalHotkeyManager?
        init(_ value: GlobalHotkeyManager) { self.value = value }
    }

    public static func suspendAll() {
        let managers: [GlobalHotkeyManager] = tableLock.withLock {
            isSuspended = true
            activeManagers.removeAll { $0.value == nil }
            return activeManagers.compactMap(\.value)
        }
        for manager in managers {
            manager.unregisterHardwareHotkeyOnly()
        }
    }

    public static func resumeAll() {
        let pending: [(GlobalHotkeyManager, String, () -> Void)] = tableLock.withLock {
            isSuspended = false
            activeManagers.removeAll { $0.value == nil }
            return activeManagers.compactMap { box in
                guard let manager = box.value,
                      !manager.registeredHotkeyString.isEmpty,
                      let callback = manager.onTrigger else { return nil }
                return (manager, manager.registeredHotkeyString, callback)
            }
        }
        for (manager, hotkey, callback) in pending {
            _ = manager.register(hotkey: hotkey, onTrigger: callback)
        }
    }

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var onTrigger: (() -> Void)?
    private var registeredHotkeyString: String = ""
    private let assignedHotKeyID: UInt32

    public init() {
        self.assignedHotKeyID = Self.tableLock.withLock {
            let id = Self.nextHotkeyId
            Self.nextHotkeyId += 1
            return id
        }
        Self.tableLock.withLock {
            Self.activeManagers.append(WeakManagerBox(self))
        }
    }

    deinit {
        unregister()
        Self.tableLock.withLock {
            Self.activeManagers.removeAll { $0.value == nil || $0.value === self }
        }
    }

    public func register(hotkey: String, onTrigger: @escaping () -> Void) -> Bool {
        unregisterHardwareHotkeyOnly()
        self.onTrigger = onTrigger
        self.registeredHotkeyString = hotkey

        let suspended = Self.tableLock.withLock { Self.isSuspended }
        if suspended {
            return HotkeyHelper.parseCarbonHotkey(hotkey) != nil
        }

        guard let parsed = HotkeyHelper.parseCarbonHotkey(hotkey) else {
            return false
        }

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let statusHandler = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData = userData, let event = event else {
                    return OSStatus(eventNotHandledErr)
                }
                var firedID = EventHotKeyID()
                let paramStatus = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &firedID
                )
                guard paramStatus == noErr else {
                    return OSStatus(eventNotHandledErr)
                }
                let mgr = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                guard firedID.signature == 0x574D5052 && firedID.id == mgr.assignedHotKeyID else {
                    return OSStatus(eventNotHandledErr)
                }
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

        let hotKeyID = EventHotKeyID(signature: 0x574D5052, id: assignedHotKeyID) // 'WMPR'
        let regStatus = RegisterEventHotKey(
            parsed.keyCode,
            parsed.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if regStatus != noErr {
            unregisterHardwareHotkeyOnly()
            return false
        }
        return true
    }

    public func unregister() {
        registeredHotkeyString = ""
        onTrigger = nil
        unregisterHardwareHotkeyOnly()
    }

    private func unregisterHardwareHotkeyOnly() {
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
