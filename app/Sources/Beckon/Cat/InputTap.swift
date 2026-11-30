import AppKit
import CoreGraphics

/// Listen-only, system-wide event tap. Needs Input Monitoring permission.
/// Key codes go straight to the brain to light up the picture; nothing is stored or logged.
final class InputTap {
    var onKey: ((Int, Bool) -> Void)?          // (keycode, isDown)
    var onMouseButton: ((Int, Bool) -> Void)?  // (0 left / 1 right / 2 other, isDown)
    var onScroll: ((CGFloat) -> Void)?
    var onAllKeysUp: (() -> Void)?
    var onHotkey: ((Character) -> Void)?   // ⌘⌥L lock, ⌘⌥P privacy
    private(set) var running = false
    private var tap: CFMachPort?
    private var retryTimer: Timer?

    static var hasPermission: Bool { CGPreflightListenEventAccess() }

    /// True only if we have a live tap AND permission is still granted.
    var connected: Bool {
        if running && !CGPreflightListenEventAccess() {
            running = false
            if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
            start()
        }
        return running
    }

    func start() {
        if tryCreate() { return }
        _ = CGRequestListenEventAccess()
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if self.tryCreate() { t.invalidate() }
        }
    }

    func stop() {
        retryTimer?.invalidate(); retryTimer = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        tap = nil; running = false
    }

    private func tryCreate() -> Bool {
        guard !running else { return true }
        guard CGPreflightListenEventAccess() else { return false }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged,
                                    .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                    .otherMouseDown, .otherMouseUp, .scrollWheel]
        var mask: CGEventMask = 0
        for t in types { mask |= CGEventMask(1) << CGEventMask(t.rawValue) }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                          options: .listenOnly, eventsOfInterest: mask,
                                          callback: { _, type, event, refcon in
            if let refcon {
                Unmanaged<InputTap>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: refcon) else { return false }
        self.tap = tap
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        running = true
        return true
    }

    /// Which modifier flag belongs to which physical key.
    private static let modifierFlag: [Int: CGEventFlags] = [
        56: .maskShift, 60: .maskShift,
        59: .maskControl, 62: .maskControl,
        58: .maskAlternate, 61: .maskAlternate,
        55: .maskCommand, 54: .maskCommand,
        63: .maskSecondaryFn, 179: .maskSecondaryFn,
    ]
    // Device-dependent bits distinguish left/right modifiers.
    private static let deviceBit: [Int: UInt64] = [
        56: 0x02, 60: 0x04, 59: 0x01, 62: 0x2000, 58: 0x20, 61: 0x40, 55: 0x08, 54: 0x10,
    ]

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .keyDown:
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            let f = event.flags
            if f.contains(.maskCommand) && f.contains(.maskAlternate) && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                if code == 37 { onHotkey?("L") }
                if code == 35 { onHotkey?("P") }
            }
            // auto-repeat is not a new press: every key (letters, Esc, Enter, arrows, F-keys…) is held, not re-tapped
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { onKey?(code, true) }
        case .keyUp:
            onKey?(Int(event.getIntegerValueField(.keyboardEventKeycode)), false)
        case .flagsChanged:
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags
            if code == 57 {               // caps lock: a tap each time it's pressed
                onKey?(57, true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.onKey?(57, false) }
            } else if let bit = Self.deviceBit[code] {
                onKey?(code, flags.rawValue & bit != 0)
            } else if let f = Self.modifierFlag[code] {
                onKey?(code, flags.contains(f))
            }
            if flags.intersection([.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn]).isEmpty {
                onAllKeysUp?()
            }
        case .leftMouseDown: onMouseButton?(0, true)
        case .leftMouseUp: onMouseButton?(0, false)
        case .rightMouseDown: onMouseButton?(1, true)
        case .rightMouseUp: onMouseButton?(1, false)
        case .otherMouseDown: onMouseButton?(2, true)
        case .otherMouseUp: onMouseButton?(2, false)
        case .scrollWheel:
            let dy = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            onScroll?(CGFloat(dy))
        default: break
        }
    }
}
