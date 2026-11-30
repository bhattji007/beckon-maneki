import AppKit

/// Maneki: the cat that sits on your desktop as Claude's body.
/// - The session you last typed into is Maneki. She mirrors your own typing and mouse (Input Monitoring), and waves her paw
///   (maneki-neko) when that session needs you; the card pops up beside her.
/// - Every other live session is a kitten hiding behind her. Only the ear tips show until that session
///   needs you (it peeks out and waves) or finishes (a happy peek), then it hides again.
/// - Clicks go through everywhere except on the cats themselves.
final class ManekiController {
    static let shared = ManekiController()

    private enum Key {
        static let enabled = "maneki.enabled", coat = "maneki.coat", scale = "maneki.scale", x = "maneki.x", y = "maneki.y"
        static let locked = "maneki.locked", mirror = "maneki.mirrorTyping", music = "maneki.music"
    }
    private let d = UserDefaults.standard
    private var window: PetWindow!
    private(set) var view: PetView!
    private let tap = InputTap()
    private let purr = Purr()
    private let music = MusicListener()
    private var musicRetry: Timer?
    private var started = false

    var enabled: Bool { d.object(forKey: Key.enabled) as? Bool ?? true }
    var isShown: Bool { started && enabled && window.isVisible }
    var frame: NSRect? { isShown ? window.frame : nil }
    var coat: Coat { view?.coat ?? Coat.byId(d.string(forKey: Key.coat) ?? "tuxedo") }
    var scale: Double { d.object(forKey: Key.scale) as? Double ?? 0.7 }
    var locked: Bool { d.bool(forKey: Key.locked) }
    var mirrorTyping: Bool { d.object(forKey: Key.mirror) as? Bool ?? true }
    var reactToMusic: Bool { d.bool(forKey: Key.music) }
    var inputConnected: Bool { tap.connected }

    // kitten bookkeeping
    private var slotOf: [String: Int] = [:]
    private var peek: [String: CGFloat] = [:]
    private var peekV: [String: CGFloat] = [:]
    private var waitingSince: [String: Date] = [:]
    private var hoverSince: Double?
    private var lastFinishSeen = Date.distantPast
    private var qaFan = false
    private var lastBubbleLayout: Double = 0

    func start() {
        guard !started else { return }
        started = true
        let size = Self.size(scale)
        window = PetWindow(size: size)
        view = PetView(frame: CGRect(origin: .zero, size: size))
        view.coat = Coat.byId(d.string(forKey: Key.coat) ?? "tuxedo")
        view.locked = locked
        window.contentView = view
        restorePosition()

        view.onTick = { [weak self] dt in self?.sync(dt) }
        view.onPatChanged = { [weak self] on in on ? self?.purr.start() : self?.purr.stop() }
        view.onMoved = { [weak self] in self?.savePosition(); OverlayController.shared.relayout() }
        view.onRightClick = { [weak self] e in
            guard let self else { return }
            let m = NSMenu(); self.addMenuItems(to: m)
            NSMenu.popUpContextMenu(m, with: e, for: self.view)
        }
        view.onCatClick = { [weak self] in self?.catClicked() ?? false }
        view.onKittenClick = { [weak self] id in self?.kittenClicked(id) }

        let b = view.brain
        b.isKeyPhysicallyDown = { c in CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(c)) }
        tap.onKey = { b.key($0, down: $1) }
        tap.onMouseButton = { b.mouseButton($0, down: $1) }
        tap.onScroll = { b.scrolled($0) }
        tap.onAllKeysUp = { b.releaseModifiers() }
        tap.onHotkey = { [weak self] k in if k == "L" { self?.toggleLock() } }
        if mirrorTyping { tap.start() }
        music.onBeat = { b.beat($0) }
        music.onLevel = { b.setMusicLevel($0) }
        if reactToMusic { startMusic(alertOnFail: false) }

        if enabled { window.orderFrontRegardless() } else { view.pause() }
        // Dev aid (BECKON_QA=1): `snapshot:/path.png`, `beckon:on|off`, `fan:on|off` posted as club.shubham.beckon.qa.
        if ProcessInfo.processInfo.environment["BECKON_QA"] != nil {
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name("club.shubham.beckon.qa"), object: nil, queue: .main) { [weak self] n in
                guard let self, let cmd = n.object as? String else { return }
                if cmd.hasPrefix("snapshot:") { self.snapshot(to: URL(fileURLWithPath: String(cmd.dropFirst(9)))) }
                if cmd == "fan:on" { self.qaFan = true }; if cmd == "fan:off" { self.qaFan = false }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.keepOnScreen() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.enabled else { return }
            self.window.orderFrontRegardless()
        }
    }

    static func size(_ s: Double) -> CGSize {
        CGSize(width: Renderer.viewport.width * Renderer.pointsPerUnit * s, height: Renderer.viewport.height * Renderer.pointsPerUnit * s)
    }

    // MARK: - Claude → cat

    private func sync(_ dt: Double) {
        let store = Store.shared
        let b = view.brain
        let main = store.currentSession
        let kittenSessions = Array(store.visibleSessions.filter { $0.id != main?.id }.prefix(Renderer.kittenSlots.count))
        let kittenIds = Set(kittenSessions.map(\.id))
        let asking = store.items.filter { $0.kind.needsAnswer }
        // A silenced card (its terminal was in front) still counts: the cat waves until Claude moves on.
        let askingIds = Set(asking.map(\.session.id)).union(store.visibleSessions.filter { $0.waitingSince != nil }.map(\.id))

        // Maneki waves for her own session and for anything that has no kitten to show it.
        b.beckoning = askingIds.contains { !kittenIds.contains($0) }
        if let f = main?.finishedAt, f > lastFinishSeen {
            lastFinishSeen = f
            if Date().timeIntervalSince(f) < 3 { b.contentUntil = b.time + 1.8 }
        }

        // Keep the speech bubble's tail on the cat who is asking while she moves (4 Hz is plenty).
        if !store.items.isEmpty, b.time - lastBubbleLayout > 0.25 { lastBubbleLayout = b.time; OverlayController.shared.relayout() }

        // Slots: a kitten keeps its hiding place for as long as its session lives.
        for id in slotOf.keys where !kittenIds.contains(id) { slotOf[id] = nil; peek[id] = nil; peekV[id] = nil; waitingSince[id] = nil }
        for s in kittenSessions where slotOf[s.id] == nil {
            let used = Set(slotOf.values)
            slotOf[s.id] = (0..<Renderer.kittenSlots.count).first { !used.contains($0) } ?? 0
        }
        if view.mouseOverCat || qaFan { hoverSince = hoverSince ?? b.time } else { hoverSince = nil }
        let fanned = hoverSince.map { b.time - $0 > 0.45 } ?? false

        let now = Date()
        let mainCoat = view.coat.id
        b.kittens = kittenSessions.map { s in
            let waiting = askingIds.contains(s.id)
            if waiting { waitingSince[s.id] = waitingSince[s.id] ?? now } else { waitingSince[s.id] = nil }
            let ignored = waitingSince[s.id].map { now.timeIntervalSince($0) > 30 } ?? false
            let happy = s.finishedAt.map { now.timeIntervalSince($0) < 4 } ?? false
            let target: CGFloat = waiting ? (ignored ? 1.25 : 1) : happy ? 0.9 : fanned ? 0.8 : 0
            // springy peek: quick out, a small overshoot, settles
            var p = peek[s.id] ?? 0, v = peekV[s.id] ?? 0
            let k: CGFloat = 140, damp: CGFloat = 2 * 0.62 * sqrt(k)
            v += (k * (target - p) - damp * v) * CGFloat(dt); p += v * CGFloat(dt)
            peek[s.id] = p; peekV[s.id] = v
            return KittenPose(id: s.id, slot: slotOf[s.id] ?? 0, coat: Self.kittenCoat(for: s.id, avoiding: mainCoat), peek: max(0, p),
                              waving: waiting, happy: happy && !waiting, label: (waiting || fanned) ? s.projectName : nil,
                              animating: abs(target - p) > 0.01 || abs(v) > 0.01 || waiting)
        }
    }

    /// Screen point of the head of the cat that owns this session (a peeking kitten, else Maneki), and its top.
    func speakerHead(for sessionId: String?) -> (center: CGPoint, top: CGPoint)? {
        guard isShown, let v = view else { return nil }
        let b = v.brain
        if let id = sessionId, let k = b.kittens.first(where: { $0.id == id && $0.peek > 0.5 }) {
            let c = Renderer.kittenCenter(b, k)
            guard let sc = v.canvasToScreen(c), let st = v.canvasToScreen(CGPoint(x: c.x, y: c.y - 50)) else { return nil }
            return (sc, st)
        }
        guard let sc = v.canvasToScreen(b.headPos), let st = v.canvasToScreen(CGPoint(x: b.headPos.x, y: b.headPos.y - 120)) else { return nil }
        return (sc, st)
    }
    /// The coat of the cat that speaks for a session (for the card's paw mark).
    func coatColor(for sessionId: String) -> NSColor {
        // Deterministic, so the card is right even on the frame before the kitten appears.
        if !isShown || sessionId == Store.shared.currentSession?.id || !Store.shared.visibleSessions.contains(where: { $0.id == sessionId }) { return coat.body }
        return Self.kittenCoat(for: sessionId, avoiding: coat.id).body
    }

    static func kittenCoat(for id: String, avoiding: String) -> Coat {
        // Kittens must stand out against Maneki: skip coats whose body is close to hers in brightness.
        func lum(_ c: NSColor) -> CGFloat { let r = c.usingColorSpace(.sRGB) ?? c; return 0.2126 * r.redComponent + 0.7152 * r.greenComponent + 0.0722 * r.blueComponent }
        let mine = lum(Coat.byId(avoiding).body)
        var pool = Coat.all.filter { $0.id != avoiding && abs(lum($0.body) - mine) > 0.25 }
        if pool.isEmpty { pool = Coat.all.filter { $0.id != avoiding } }
        var h: UInt64 = 1469598103934665603
        for b in id.utf8 { h ^= UInt64(b); h = h &* 1099511628211 }
        return pool[Int(h % UInt64(pool.count))]
    }

    // MARK: - clicks

    private func catClicked() -> Bool {
        let store = Store.shared
        let kittenIds = Set(view.brain.kittens.map(\.id))
        if let it = store.items.first(where: { !kittenIds.contains($0.session.id) }) {
            store.promote(it); OverlayController.shared.focus(); return true
        }
        return false
    }

    private func kittenClicked(_ id: String) {
        let store = Store.shared
        if let it = store.items.first(where: { $0.session.id == id }) { store.promote(it); OverlayController.shared.focus(); return }
        store.jump(toSession: id)
    }

    // MARK: - menu

    func addMenuItems(to m: NSMenu) {
        m.addItem(item(enabled ? "Hide Maneki" : "Show Maneki", #selector(toggleShown)))
        let coatMenu = NSMenu()
        for c in Coat.all { coatMenu.addItem(item(c.name, #selector(pickCoat(_:)), state: c.id == coat.id, rep: c.id)) }
        let coatItem = NSMenuItem(title: "Maneki's coat", action: nil, keyEquivalent: ""); coatItem.submenu = coatMenu; m.addItem(coatItem)
        let sizeMenu = NSMenu()
        for (name, s) in [("Small", 0.5), ("Medium", 0.7), ("Large", 0.95), ("Huge", 1.3)] {
            sizeMenu.addItem(item(name, #selector(pickScale(_:)), state: abs(scale - s) < 0.01, rep: s))
        }
        let sizeItem = NSMenuItem(title: "Maneki's size", action: nil, keyEquivalent: ""); sizeItem.submenu = sizeMenu; m.addItem(sizeItem)
        m.addItem(item("Lock Maneki in place (click-through)", #selector(toggleLock), state: locked))
        m.addItem(item(mirrorTyping && !tap.connected ? "Maneki mirrors my typing (allow Input Monitoring…)" : "Maneki mirrors my typing", #selector(toggleMirror), state: mirrorTyping))
        m.addItem(item(reactToMusic && !music.running ? "Maneki dances to music (waiting for permission)" : "Maneki dances to music", #selector(toggleMusic), state: reactToMusic))
        m.addItem(item("Reset Maneki's position", #selector(resetPosition)))
    }

    private func item(_ title: String, _ sel: Selector, state: Bool = false, rep: Any? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        i.target = self; i.state = state ? .on : .off; i.representedObject = rep
        return i
    }

    @objc private func toggleShown() {
        d.set(!enabled, forKey: Key.enabled)
        if enabled { view.resume(); window.orderFrontRegardless() } else { window.orderOut(nil); view.pause() }
        OverlayController.shared.relayout()
    }
    @objc private func pickCoat(_ s: NSMenuItem) {
        guard let id = s.representedObject as? String else { return }
        view.coat = Coat.byId(id); d.set(id, forKey: Key.coat)
    }
    @objc private func pickScale(_ s: NSMenuItem) {
        guard let v = s.representedObject as? Double else { return }
        d.set(v, forKey: Key.scale)
        let f = window.frame, size = Self.size(v)
        window.setFrame(CGRect(origin: CGPoint(x: f.midX - size.width / 2, y: f.minY), size: size), display: true)
        view.frame = CGRect(origin: .zero, size: size)
        keepOnScreen(); savePosition(); OverlayController.shared.relayout()
    }
    @objc private func toggleLock() { d.set(!locked, forKey: Key.locked); view.locked = locked }
    @objc private func toggleMirror() {
        if mirrorTyping && !tap.connected { openInputMonitoring(); return }     // on but not allowed yet: help allow it
        d.set(!mirrorTyping, forKey: Key.mirror)
        if mirrorTyping {
            tap.start()
            if !InputTap.hasPermission { openInputMonitoring() }
        } else { tap.stop() }
    }
    private func openInputMonitoring() {
        _ = CGRequestListenEventAccess()
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") { NSWorkspace.shared.open(u) }
    }
    @objc private func toggleMusic() {
        if reactToMusic { d.set(false, forKey: Key.music); music.stop() } else { d.set(true, forKey: Key.music); startMusic(alertOnFail: true) }
    }
    private func startMusic(alertOnFail: Bool) {
        if musicRetry == nil {
            musicRetry = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
                guard let self, self.reactToMusic, !self.music.running else { return }
                self.music.start { _ in }
            }
        }
        music.start { err in
            guard err != nil, alertOnFail else { return }
            let a = NSAlert()
            a.messageText = "Maneki needs Screen Recording permission to hear your music"
            a.informativeText = "macOS only lets apps hear system audio through Screen Recording. Beckon analyses the sound in memory to find the beat; nothing is recorded or saved.\n\nTurn on Beckon in System Settings › Privacy & Security › Screen & System Audio Recording."
            a.addButton(withTitle: "Open System Settings"); a.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if a.runModal() == .alertFirstButtonReturn, let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(u) }
        }
    }

    // MARK: - position

    private func restorePosition() {
        if let x = d.object(forKey: Key.x) as? Double, let y = d.object(forKey: Key.y) as? Double {
            window.setFrameOrigin(NSPoint(x: x, y: y)); keepOnScreen()
        } else { resetPosition() }
    }
    @objc private func resetPosition() {
        guard let s = NSScreen.main?.visibleFrame else { return }
        window.setFrameOrigin(NSPoint(x: s.maxX - window.frame.width - 24, y: s.minY + 12))
        savePosition(); OverlayController.shared.relayout()
    }
    private func savePosition() {
        d.set(Double(window.frame.minX), forKey: Key.x); d.set(Double(window.frame.minY), forKey: Key.y)
    }
    private func keepOnScreen() {
        let f = window.frame
        if NSScreen.screens.contains(where: { $0.frame.intersects(f.insetBy(dx: f.width * 0.3, dy: f.height * 0.3)) }) { return }
        resetPosition()
    }

    /// Dev aid: render the cat view into a PNG (no Screen Recording permission needed).
    func snapshot(to url: URL) {
        guard let v = view, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
