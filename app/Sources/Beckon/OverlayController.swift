import AppKit
import Combine
import SwiftUI

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Owns the single non-activating overlay panel that hosts the toast stack.
final class OverlayController {
    static let shared = OverlayController()
    private let store = Store.shared
    private var panel: OverlayPanel!
    private var hosting: NSHostingView<ToastStackView>!
    private var keyMonitor: Any?
    private var bag = Set<AnyCancellable>()
    static let panelWidth: CGFloat = 472   // 440 panel + 16 pt shadow margin each side

    private var resignObserver: NSObjectProtocol?

    /// Builds (or rebuilds) the card panel. A rebuild is the only reliable cure when the window server has
    /// pinned the panel to another Space: re-ordering it, even with .canJoinAllSpaces, leaves it there.
    private func makePanel() {
        if let old = panel { old.orderOut(nil); old.contentView = nil; old.close() }
        if let o = resignObserver { NotificationCenter.default.removeObserver(o) }
        panel = OverlayPanel(contentRect: NSRect(x: 0, y: 0, width: Self.panelWidth, height: 200),
                             styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.isMovableByWindowBackground = false
        panel.appearance = NSAppearance(named: .darkAqua)
        hosting = NSHostingView(rootView: ToastStackView(store: store))
        hosting.sizingOptions = [.intrinsicContentSize]
        panel.contentView = hosting
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self else { return }
            if self.store.focused { self.store.focused = false }
        }
    }

    private init() {
        makePanel()

        store.onItemsChanged = { [weak self] in self?.relayout() }
        store.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.relayout() } }.store(in: &bag)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.panel.isKeyWindow else { return e }
            return self.handleKey(e) ? nil : e
        }
        // Wake / display-config changes can leave the panel ordered out while cards are pending; re-layout.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.relayout() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.relayout() }
        Hotkey.shared.onPress = { [weak self] in self?.toggleFocus() }
        Hotkey.shared.onGrabbedKey = { [weak self] code, chars in
            guard let self, let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: 0, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { return }
            if !self.handleKey(e), code == 53 { self.unfocus() }
            // Picking "Other" needs real typing: hand keys back and make the panel key on the user's click.
            if let top = self.store.items.first, top.editingOther { Hotkey.shared.releaseCardKeys() }
            self.syncHotkey()
        }
        // Clicking into another app ends the keyboard session so grabbed keys never outlive it.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, Hotkey.shared.isGrabbing,
                  let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            self.store.focused = false; Hotkey.shared.releaseCardKeys(); self.relayout()
        }
    }

    // MARK: layout

    /// The global hotkey is claimed only while a card is waiting, so it never swallows keys in other apps.
    private func syncHotkey() {
        let want = !store.items.isEmpty
        if !want || !store.focused || panel.isKeyWindow { Hotkey.shared.releaseCardKeys() }
        if want != Hotkey.shared.isRegistered { want ? Hotkey.shared.registerFromPrefs() : Hotkey.shared.unregister() }
    }

    func relayout() {
        syncHotkey()
        guard !store.items.isEmpty else { panel.orderOut(nil); return }
        hosting.invalidateIntrinsicContentSize(); hosting.layoutSubtreeIfNeeded()
        var h = hosting.intrinsicContentSize.height
        if !(h > 0) || h == NSView.noIntrinsicMetric { h = hosting.fittingSize.height }
        var sf = screen.visibleFrame
        var origin: NSPoint
        var height = max(80, min(h, sf.height - 24))
        let pad = Bubble.tailLength + 6            // vertical padding around the bubble; the tail lives in it
        var tail: BubbleLayout.Edge = .none
        if let cat = ManekiController.shared.frame, let head = ManekiController.shared.speakerHead(for: store.items.first?.session.id) {
            // A speech bubble from the cat who is asking: above her head when there is room, else beside her.
            sf = (NSScreen.screens.first { $0.frame.intersects(cat) } ?? screen).visibleFrame
            height = max(80, min(h, sf.height - 24))
            let w = Self.panelWidth
            if sf.maxY - head.top.y >= height - 6 {
                origin = NSPoint(x: head.top.x - w * 0.68, y: head.top.y - 6)
                origin.x = min(max(origin.x, sf.minX), sf.maxX - w)
                tail = .bottom(x: head.top.x - (origin.x + 16))
            } else {
                let leftX = head.center.x - 60 - w, rightX = head.center.x + 60
                let onLeft = leftX >= sf.minX
                origin = NSPoint(x: onLeft ? leftX : rightX, y: head.center.y - height / 2)
                origin.y = min(max(origin.y, sf.minY), sf.maxY - height)
                let yInBubble = (origin.y + height - pad) - head.center.y
                tail = onLeft ? .right(y: yInBubble) : .left(y: yInBubble)
            }
            origin.y = min(max(origin.y, sf.minY), sf.maxY - height)
        } else {
            origin = NSPoint(x: sf.maxX - Self.panelWidth - 4, y: sf.maxY - height - 6)
        }
        if BubbleLayout.shared.tail != tail { BubbleLayout.shared.tail = tail }
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: Self.panelWidth, height: height)), display: true)
        // Always re-order: after display sleep / Space changes the panel can report isVisible while the
        // window server has it off screen, and the old `if !isVisible` guard then never showed a card.
        panel.orderFrontRegardless()
        if !panel.isOnActiveSpace {
            // Stuck on another Space (seen after the panel was made key, then the user switched Spaces): rebuild it here.
            Log.event(["kind": "panel-rebuilt", "note": "card panel was on another Space"])
            let frame = panel.frame
            makePanel()
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
            if store.focused { panel.makeKey() }
        }
        snapshotIfRequested()
    }

    /// Dev aid: BECKON_SNAPSHOT_DIR=/some/dir makes every relayout write a PNG of the overlay window.
    private func snapshotIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["BECKON_SNAPSHOT_DIR"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
            let stamp = Int(Date().timeIntervalSince1970 * 1000) % 10_000_000
            let url = URL(fileURLWithPath: dir).appendingPathComponent("overlay-\(stamp).png")
            if let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(panel.windowNumber), [.boundsIgnoreFraming, .bestResolution]), cg.width > 1 {
                let rep = NSBitmapImageRep(cgImage: cg)
                try? rep.representation(using: .png, properties: [:])?.write(to: url); return
            }
            let renderer = ImageRenderer(content: ToastStackView(store: store).frame(width: Self.panelWidth).background(Color.gray))
            renderer.scale = 2
            if let cg = renderer.cgImage { try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: url) }
        }
    }

    private var screen: NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    // MARK: focus

    func toggleFocus() { store.focused ? unfocus() : focus() }

    func focus() {
        guard !store.items.isEmpty else { return }
        store.focused = true
        // A non-activating panel can take keys without stealing activation from the terminal; on macOS 14+
        // NSApp.activate(ignoringOtherApps:) is a no-op anyway, so make the panel key directly.
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        panel.makeKeyAndOrderFront(nil)
        relayout()
        if !panel.isKeyWindow { panel.makeKey() }
        // Give the window server a beat; if the panel still has no keys, claim the card keys instead.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.store.focused, !self.store.items.isEmpty else { return }
            Log.event(["kind": "focus", "key": self.panel.isKeyWindow])
            if !self.panel.isKeyWindow { Hotkey.shared.grabCardKeys() }
        }
    }

    func unfocus() {
        store.focused = false
        Hotkey.shared.releaseCardKeys()
        if panel.isKeyWindow { panel.resignKey() }
        if let prev = store.previousApp, prev.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            prev.activate(options: [])
        } else {
            NSApp.hide(nil)
        }
        relayout()
    }

    // MARK: keys (only while the panel is key)

    private func handleKey(_ e: NSEvent) -> Bool {
        guard let top = store.items.first else { return false }
        if case .question = top.kind, top.cursor < 0 { top.cursor = 0 }
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isTyping = panel.firstResponder is NSTextView
        if e.keyCode == 53 {                                                    // Esc: leave the Other field, else the card
            if isTyping, case .question = top.kind { top.editingOther = false; panel.makeFirstResponder(nil); return true }
            unfocus(); return true
        }
        // In the Other field, ↑ goes back up to the options (Esc does the same); ↓ stays put.
        if isTyping, case .question(let qs, _) = top.kind, qs.indices.contains(top.currentQuestion), e.keyCode == 126 || e.keyCode == 125 {
            if e.keyCode == 126 {
                top.editingOther = false; panel.makeFirstResponder(nil)
                top.cursor = max(0, qs[top.currentQuestion].options.count - 1)
            }
            return true
        }
        // ↑/↓ move the highlight over the options (and onto the Other field); Space ticks in multi-select.
        if case .question(let qs, _) = top.kind, qs.indices.contains(top.currentQuestion), !isTyping {
            let q = qs[top.currentQuestion]
            switch e.keyCode {
            case 125: top.cursor = min(top.cursor + 1, q.options.count); if top.cursor == q.options.count { top.editingOther = true }; return true
            case 126: top.cursor = max(top.cursor - 1, 0); return true
            case 49 where q.multiSelect && top.cursor < q.options.count: store.choose(top, option: top.cursor); return true
            default: break
            }
        }
        if flags.contains(.option), e.charactersIgnoringModifiers?.lowercased() == "j" { store.jump(to: top); return true }   // ⌥J take me to Claude
        if flags.contains(.option), let n = Int(e.charactersIgnoringModifiers ?? ""), (1...9).contains(n) {
            return numberAction(top, n)
        }
        // Plain digits are shortcuts only when there is no text field to type into.
        var hasReplyField = false
        if case .finished = top.kind, top.session.canReceiveMessages, !top.sent { hasReplyField = true }
        if !isTyping, !hasReplyField, flags.isEmpty, let n = Int(e.charactersIgnoringModifiers ?? ""), (1...9).contains(n) {
            return numberAction(top, n)
        }
        if e.keyCode == 36 || e.keyCode == 76 {                                 // Return / Enter
            switch top.kind {
            case .permission: store.allow(top, always: false); return true
            case .question(let qs, _):
                guard qs.indices.contains(top.currentQuestion), !isTyping else { return false }   // the Other field submits itself
                let q = qs[top.currentQuestion]
                if q.multiSelect {
                    if !(top.answers[top.currentQuestion] ?? []).isEmpty { store.advanceQuestion(top) }
                } else if q.options.indices.contains(top.cursor) { store.choose(top, option: top.cursor) }
                return true
            case .finished: if isTyping { return false }; if top.session.canReceiveMessages { store.sendReply(top) } else { store.jump(to: top) }; return true
            case .info: store.dismiss(top); return true
            }
        }
        return false
    }

    private func numberAction(_ top: PendingItem, _ n: Int) -> Bool {
        switch top.kind {
        case .permission:
            if n == 1 { store.allow(top, always: false) } else if n == 2 { store.allow(top, always: true) } else if n == 3 { store.deny(top) } else { return false }
            return true
        case .question(let qs, _):
            guard qs.indices.contains(top.currentQuestion) else { return false }
            let q = qs[top.currentQuestion]
            if n - 1 == q.options.count { top.cursor = n - 1; top.editingOther = true; return true }   // the Other field
            guard q.options.indices.contains(n - 1) else { return false }
            top.cursor = n - 1; store.choose(top, option: n - 1); return true
        case .finished:
            if top.session.canReceiveMessages { if n == 1 { store.dismiss(top); return true }; return false }
            if n == 1 { store.jump(to: top); return true }
            if n == 2 { store.dismiss(top); return true }
            return false
        case .info:
            if n == 1 { store.jump(to: top); return true }
            if n == 2 { store.dismiss(top); return true }
            return false
        }
    }
}
