import AppKit
import Carbon
import Foundation

/// Global hotkey via Carbon — works without Accessibility permission. Default ⌥Space.
final class Hotkey {
    static let shared = Hotkey()
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var onPress: (() -> Void)?
    var isRegistered: Bool { ref != nil }
    /// Card keys claimed while a card is focused but macOS would not make the panel key (cooperative
    /// activation since macOS 14 keeps Warp in front). Carbon hotkeys swallow them system-wide, so they are
    /// held only while focused and released the moment the card closes, loses focus, or the panel gets keys.
    private var grabbed: [UInt32: EventHotKeyRef] = [:]   // hotkey id -> ref
    private var grabbedKeys: [UInt32: (code: UInt16, chars: String)] = [:]
    var onGrabbedKey: ((UInt16, String) -> Void)?
    var isGrabbing: Bool { !grabbed.isEmpty }

    func registerFromPrefs() { register(keyCode: Prefs.hotkeyKeyCode, modifiers: Prefs.hotkeyModifiers) }

    /// Human-readable form of a Carbon key code + modifier mask, e.g. "⌥Space".
    static func describe(keyCode: UInt32, modifiers: UInt32) -> String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        let names: [UInt32: String] = [49: "Space", 36: "Return", 48: "Tab", 53: "Esc", 51: "Delete", 123: "←", 124: "→", 125: "↓", 126: "↑",
                                       122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 50: "`"]
        if let n = names[keyCode] { return s + n }
        // letters/digits via the current keyboard layout
        if let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
           let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) {
            let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
            var dead: UInt32 = 0; var len = 0; var chars = [UniChar](repeating: 0, count: 4)
            let ok = data.withUnsafeBytes { raw -> OSStatus in
                UCKeyTranslate(raw.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self), UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), UInt32(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &len, &chars)
            }
            if ok == noErr, len > 0 { return s + String(utf16CodeUnits: chars, count: len).uppercased() }
        }
        return s + "key\(keyCode)"
    }
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        return m
    }

    func register(keyCode: UInt32 = UInt32(kVK_Space), modifiers: UInt32 = UInt32(optionKey)) {
        unregister()
        installHandler()
        let id = EventHotKeyID(signature: OSType(0x42434B4E) /* BCKN */, id: 1)
        let status = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
        if status == noErr { Log.event(["kind": "hotkey-registered", "key": Self.describe(keyCode: keyCode, modifiers: modifiers)]) }
        if status != noErr {
            // Usually another app owns the same shortcut (eventHotKeyExistsErr = -9878). Cards still work by click.
            ref = nil
            Log.event(["kind": "hotkey-failed", "status": Int(status), "key": Self.describe(keyCode: keyCode, modifiers: modifiers)])
        }
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref); self.ref = nil }
        if grabbed.isEmpty, let handler { RemoveEventHandler(handler); self.handler = nil }
    }

    /// One handler for every Beckon hotkey; id 1 is the summon key, the rest are grabbed card keys.
    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return noErr }
            let me = Unmanaged<Hotkey>.fromOpaque(userData).takeUnretainedValue()
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async {
                if id == 1 { Log.event(["kind": "hotkey-press"]); me.onPress?() } else if let k = me.grabbedKeys[id] { me.onGrabbedKey?(k.code, k.chars) }
            }
            return noErr
        }, 1, &spec, selfPtr, &handler)
    }

    func grabCardKeys() {
        guard grabbed.isEmpty else { return }
        installHandler()
        // ↓ ↑ Return Enter Esc Space, then 1–9
        var keys: [(UInt16, String)] = [(125, ""), (126, ""), (36, "\r"), (76, "\r"), (53, "\u{1b}"), (49, " ")]
        for (i, code) in [18, 19, 20, 21, 23, 22, 26, 28, 25].enumerated() { keys.append((UInt16(code), String(i + 1))) }
        for (n, k) in keys.enumerated() {
            let id = UInt32(100 + n)
            var r: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(k.0), 0, EventHotKeyID(signature: OSType(0x42434B4E), id: id), GetApplicationEventTarget(), 0, &r) == noErr, let r {
                grabbed[id] = r; grabbedKeys[id] = (k.0, k.1)
            }
        }
        Log.event(["kind": "keys-grabbed", "count": grabbed.count])
    }

    func releaseCardKeys() {
        guard !grabbed.isEmpty else { return }
        for r in grabbed.values { UnregisterEventHotKey(r) }
        grabbed.removeAll(); grabbedKeys.removeAll()
        if ref == nil, let handler { RemoveEventHandler(handler); self.handler = nil }
    }
}
