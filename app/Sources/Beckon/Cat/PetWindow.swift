import AppKit

/// Borderless, transparent, non-activating panel that floats above everything,
/// on every Space, and next to fullscreen apps.
final class PetWindow: NSPanel {
    init(size: CGSize) {
        super.init(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true          // must come before `level` (it resets level to .floating)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class PetView: NSView {
    let brain = CatBrain()
    var coat = Coat.all[0] { didSet { needsDisplay = true } }
    var onRightClick: ((NSEvent) -> Void)?
    var onPatChanged: ((Bool) -> Void)?
    var onMoved: (() -> Void)?
    /// Called every frame before the brain steps (Beckon feeds Claude's state in here).
    var onTick: ((Double) -> Void)?
    /// Click on Maneki's body; return true when Beckon handled it (e.g. opened the waiting card) so it isn't a pat.
    var onCatClick: (() -> Bool)?
    var onKittenClick: ((String) -> Void)?
    /// Lock = always click-through. Unlocked, only the cat's own shape takes clicks; empty space passes through.
    var locked = false
    private(set) var mouseOverCat = false
    private let renderer = Renderer()
    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var lastMouse = NSEvent.mouseLocation
    private var sinceDraw: Double = 0

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = .clear
        resume()
    }
    required init?(coder: NSCoder) { fatalError() }

    func pause() { timer?.invalidate(); timer = nil }
    func resume() {
        guard timer == nil else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }

    /// Window points per design unit: one factor for everything (spec 12.3).
    private var scale: CGFloat { bounds.width / Renderer.viewport.width }
    private func toCanvas(_ v: CGPoint) -> CGPoint {
        CGPoint(x: v.x / scale + Renderer.viewport.minX, y: v.y / scale + Renderer.viewport.minY)
    }
    func canvasToScreen(_ c: CGPoint) -> CGPoint? {
        guard let w = window else { return nil }
        let v = CGPoint(x: (c.x - Renderer.viewport.minX) * scale, y: (c.y - Renderer.viewport.minY) * scale)
        return w.convertPoint(toScreen: convert(v, to: nil))
    }
    private func screenToCanvas(_ p: CGPoint) -> CGPoint? {
        guard let w = window else { return nil }
        return toCanvas(convert(w.convertPoint(fromScreen: p), from: nil))
    }

    /// QA only: pin a virtual cursor (design coords) and/or slow time down.
    var pinnedCursor: CGPoint?
    var pinnedUntil: Double = 0
    var timeScale: Double = 1
    var qaQuiet: Bool { pinnedCursor != nil && CACurrentMediaTime() < pinnedUntil }

    var coatCycle = false
    private var coatTimer: Double = 0
    var onCoatCycled: ((Coat) -> Void)?

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = now - lastTick
        lastTick = now

        // The cursor is tracked everywhere on screen, not only over the widget.
        let m = NSEvent.mouseLocation
        var d = CGVector(dx: (m.x - lastMouse.x) / scale, dy: -(m.y - lastMouse.y) / scale)
        lastMouse = m
        if let p = pinnedCursor, now < pinnedUntil {
            d = CGVector(dx: p.x - brain.cursor.x, dy: p.y - brain.cursor.y)
            brain.cursor = p
        } else if let c = screenToCanvas(m) { brain.cursor = c }
        // Click-through everywhere except on the cat itself (Claude's computer use and the apps below keep working).
        if let c = screenToCanvas(m) {
            mouseOverCat = hitsCat(c)
            let ignore = locked || (!mouseOverCat && dragStart == nil && !patting)
            if window?.ignoresMouseEvents != ignore { window?.ignoresMouseEvents = ignore }
        }
        onTick?(dt)
        brain.mouseMoved(by: d, dt: dt * timeScale)
        brain.idleSeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        brain.update(dt: dt * timeScale)
        brain.traceFrame()

        if coatCycle {
            coatTimer += dt
            if coatTimer >= 3.2 {       // instant palette swap; rig state untouched
                coatTimer -= 3.2
                let all = Coat.all
                let i = ((all.firstIndex { $0.id == coat.id } ?? 0) + 1) % all.count
                coat = all[i]
                onCoatCycled?(coat)
            }
        }

        // 60 fps while anything is moving (so the contact frame is always drawn), 30 fps when calm.
        sinceDraw += dt
        let moving = d.dx != 0 || d.dy != 0
        let interval: Double = brain.isActive || moving ? 0 : (brain.mood == .sleep ? 1.0 / 15.0 : 1.0 / 30.0)
        if sinceDraw + 0.002 >= interval {
            sinceDraw = 0
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -Renderer.viewport.minX, y: -Renderer.viewport.minY)
        renderer.draw(ctx, brain: brain, coat: coat)
        ctx.restoreGState()
    }

    // MARK: mouse on the cat

    private func isOnHead(_ p0: CGPoint) -> Bool {
        let p = p0.applying(brain.headTransform.inverted())
        let dx = p.x / 110, dy = p.y / 95
        return dx * dx + dy * dy <= 1
    }

    func kittenAt(_ p: CGPoint) -> KittenPose? {
        brain.kittens.filter { $0.peek > 0.25 }.first { dist(Renderer.kittenCenter(brain, $0), p) < 48 }
    }
    private func hitsCat(_ p: CGPoint) -> Bool {
        if isOnHead(p) || kittenAt(p) != nil { return true }
        if renderer.torsoPath(brain).contains(p) { return true }
        for paw in brain.paws where dist(paw.pos, p) < 34 { return true }
        if dist(brain.mouseCenter, p) < 40 { return true }
        let kb = CGRect(x: KeyMap.caseBottom.x0, y: KeyMap.caseTop.y, width: KeyMap.caseBottom.x1 - KeyMap.caseBottom.x0, height: KeyMap.caseBottom.y - KeyMap.caseTop.y)
        return kb.contains(p)
    }

    private var patting = false
    private var dragStart: NSPoint?
    private var windowStart: NSPoint = .zero

    override func mouseDown(with event: NSEvent) {
        let p = toCanvas(convert(event.locationInWindow, from: nil))
        if let k = kittenAt(p) { onKittenClick?(k.id); return }
        if (isOnHead(p) || renderer.torsoPath(brain).contains(p)), onCatClick?() == true { return }
        if isOnHead(p) {
            patting = true
            brain.patting = true
            onPatChanged?(true)
            NSCursor.closedHand.set()
        } else {
            dragStart = NSEvent.mouseLocation
            windowStart = window?.frame.origin ?? .zero
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let s = dragStart, let w = window else { return }
        let m = NSEvent.mouseLocation
        w.setFrameOrigin(NSPoint(x: windowStart.x + m.x - s.x, y: windowStart.y + m.y - s.y))
    }

    override func mouseUp(with event: NSEvent) {
        if patting { patting = false; brain.patting = false; onPatChanged?(false) }
        if dragStart != nil { dragStart = nil; onMoved?() }
        updateCursor(event)
    }

    override func mouseMoved(with event: NSEvent) { updateCursor(event) }
    override func mouseExited(with event: NSEvent) { if !patting { NSCursor.arrow.set() } }

    private func updateCursor(_ event: NSEvent) {
        guard !patting else { return }
        let p = toCanvas(convert(event.locationInWindow, from: nil))
        (isOnHead(p) ? NSCursor.openHand : NSCursor.arrow).set()
    }

    override func rightMouseDown(with event: NSEvent) { onRightClick?(event) }
}
