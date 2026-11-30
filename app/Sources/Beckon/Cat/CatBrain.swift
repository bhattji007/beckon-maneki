import CoreGraphics
import Foundation

enum Mood { case awake, daydream, sleep }

func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }
func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
func approach(_ p: CGPoint, _ t: CGPoint, _ dt: CGFloat, _ tau: CGFloat) -> CGPoint { lerp(p, t, 1 - exp(-dt / tau)) }
func approach(_ x: CGFloat, _ t: CGFloat, _ dt: CGFloat, _ tau: CGFloat) -> CGFloat { x + (t - x) * (1 - exp(-dt / tau)) }
func easeInOut(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }
func clampLength(_ v: CGVector, _ m: CGFloat) -> CGVector {
    let l = hypot(v.dx, v.dy)
    return l > m ? CGVector(dx: v.dx / l * m, dy: v.dy / l * m) : v
}

/// Fixed rig measurements, all in the 1060 × 1114 design space, upright SIT pose (spec 3.1).
enum Rig {
    static let headSit = CGPoint(x: 548, y: 160)          // head centre
    static let neckLocal = CGPoint(x: 2, y: 90)           // rotation pivot, head-local
    static let eyeLocal = [CGPoint(x: -71, y: -7), CGPoint(x: 10, y: 8)]   // viewer-left, viewer-right
    static let torsoTopY: CGFloat = 200, torsoBottomY: CGFloat = 512
    static let shoulderSit = [CGPoint(x: 522, y: 330), CGPoint(x: 598, y: 330)]
    static let bone: CGFloat = 86                         // bend radius: the leg is straight at the rest distance (172)
    static let legLength: CGFloat = 200                   // full extension
    static let stretch: CGFloat = 1.15                    // extra give on far keys → max reach 230
    static let mouseRest = CGPoint(x: 318, y: 546)
    static let mouseGrip = CGVector(dx: 4, dy: -26)       // paw centre relative to the prop centre
    static let tailBase = CGPoint(x: 672, y: 426)
    /// Rest direction (radians, y down) and length of the three tail segments.
    static let tailSegs: [(CGFloat, CGFloat)] = [(-0.08, 58), (-1.02, 62), (-0.30, 46)]
}

/// Everything one body pose stores (spec 10.9).
struct PoseParams {
    var torsoDX: CGFloat = 0, crouch: CGFloat = 0           // torso top shear and squash
    var headDX: CGFloat = 0, headDY: CGFloat = 0            // head offset on top of the torso motion
    var headRot: CGFloat = 0                                // degrees, spec convention (y-up, + = counter-clockwise)
    var restL = CGPoint(x: 522, y: 500), restR = CGPoint(x: 598, y: 500)

    static func mix(_ ps: [PoseParams], _ w: [CGFloat]) -> PoseParams {
        var o = PoseParams(restL: .zero, restR: .zero)
        for (p, k) in zip(ps, w) {
            o.torsoDX += p.torsoDX * k; o.crouch += p.crouch * k
            o.headDX += p.headDX * k; o.headDY += p.headDY * k; o.headRot += p.headRot * k
            o.restL.x += p.restL.x * k; o.restL.y += p.restL.y * k
            o.restR.x += p.restR.x * k; o.restR.y += p.restR.y * k
        }
        return o
    }
}

enum PoseId: Int { case sit = 0, mouse = 1, type = 2 }

/// One front paw (spec 11, layer B).
final class Paw {
    enum State { case rest, reach, down, hover, lower, mouse }
    let side: Int                       // 0 = viewer-left, 1 = viewer-right
    var state: State = .rest
    var pos: CGPoint
    var from = CGPoint.zero, to = CGPoint.zero
    var t: CGFloat = 0, arc: CGFloat = 70
    var key: Int?
    var contactAt: Double = -9
    var hoverSince: Double = -9
    var hoverTarget = CGPoint.zero
    var lowerFrom = CGPoint.zero
    init(side: Int, _ p: CGPoint) { self.side = side; pos = p }
    var busy: Bool { state == .reach || state == .down }
}

/// All behaviour. Coordinates are the 1060 × 1114 design space, y down.
/// "L" / "R" = the paw on the VIEWER's left / right. The viewer-left paw also works the mouse.
final class CatBrain {
    static let reachDur: CGFloat = 0.11
    static let hoverHeight: CGFloat = 90

    var daydreamAfter: Double = 25
    var sleepAfter: Double = 60
    var privacyMode = false

    // Beckon: Maneki is Claude's body on the desktop.
    /// Raise the right paw and wave (maneki-neko) while the current session needs the user.
    var beckoning = false
    /// Eyes squeezed shut, content (a task just finished).
    var contentUntil: Double = -9
    /// Kittens hiding behind Maneki, one per other Claude session. Set by ManekiController every frame.
    var kittens: [KittenPose] = []

    private(set) var time: Double = 0
    var cursor = CGPoint(x: 560, y: 600)
    var idleSeconds: Double = 0
    var patting = false

    private(set) var mood: Mood = .awake
    private var forcedMood: Mood?
    private var forcedUntil: Double = 0
    private var lastInputTime: Double = 0

    // keys
    private struct Hold { var downAt: Double; var seen: Double; var raw: Int }
    /// Asks whether a physical key is still down (raw key code). Set by the app; nil falls back to a timeout.
    var isKeyPhysicallyDown: ((Int) -> Bool)?
    private var held: [Int: Hold] = [:]
    private var contactAt: [Int: Double] = [:]
    private var upAt: [Int: Double] = [:]
    struct Label { var text: String; var opacity: CGFloat; var startAt: Double; var releaseAt: Double?; var order: Int }
    private var labels: [Int: Label] = [:]
    private var pendingText: [Int: String] = [:]
    private var labelOrder = 0
    private(set) var lastKeyTime: Double = -9
    private var lastKeyPos = CGPoint(x: 604, y: 558)
    private var lastUsed: [Double] = [-9, -9]
    private var demoQueue: [(Double, Int, Bool)] = []
    private(set) var kbDip: CGFloat = 0

    let paws = [Paw(side: 0, CGPoint(x: 522, y: 500)), Paw(side: 1, CGPoint(x: 598, y: 500))]
    var pawL: Paw { paws[0] }
    var pawR: Paw { paws[1] }

    // mouse
    private var mouseButtons: Set<Int> = []
    private var lastMouseMove: Double = -9
    private var lastSignificant: CGPoint?
    private var cursorVel = CGVector.zero
    private(set) var mouseOffset = CGVector.zero
    var mouseButtonDown: (l: Bool, r: Bool) { (mouseButtons.contains(0), mouseButtons.contains(1)) }
    var mouseCenter: CGPoint { CGPoint(x: Rig.mouseRest.x + mouseOffset.dx, y: Rig.mouseRest.y + mouseOffset.dy) }

    // pose blend: critically damped spring per weight
    private static let poses: [PoseParams] = [
        PoseParams(),                                                           // SIT
        PoseParams(torsoDX: -100, crouch: 18, headDX: 12, headDY: 12, headRot: -6,  // MOUSE
                   restL: CGPoint(x: 505, y: 500), restR: CGPoint(x: 596, y: 500)),
        PoseParams(torsoDX: 12, crouch: 45, headDX: 10, headDY: 0, headRot: 0,       // TYPE
                   restL: CGPoint(x: 526, y: 500), restR: CGPoint(x: 596, y: 500)),
    ]
    private static let blendTime: [CGFloat] = [1.2, 0.8, 0.35]
    private var w: [CGFloat] = [1, 0, 0], wv: [CGFloat] = [0, 0, 0]
    private(set) var poseTarget: PoseId = .sit
    func labelOpacity(_ code: Int) -> CGFloat { labels[code]?.opacity ?? 0 }
    // QA: per-frame trace of one key (written to catpet-frames.txt when it ends)
    var traceCode: Int?, traceUntil: Double = 0, traceLog = ""
    var poseWeights: [CGFloat] { w }
    func traceFrame() {
        guard let c = traceCode else { return }
        let lj = [legJoints(0), legJoints(1)]
        let gap = (0..<2).map { dist(lj[$0].2, paws[$0].pos) }
        let k = KeyMap.byCode[c].map { KeyMap.center(of: $0) } ?? .zero
        traceLog += String(format: "t=%.3f L:%@ (%.1f,%.1f) R:%@ (%.1f,%.1f) gap=%.1f/%.1f key=(%.1f,%.1f) tint=%.2f dip=%.2f label=%.2f lean=%.0f,%.0f mouseOff=%.1f,%.1f w=%.2f/%.2f/%.2f pose=%@\n",
            time, "\(pawL.state)", pawL.pos.x, pawL.pos.y, "\(pawR.state)", pawR.pos.x, pawR.pos.y, gap[0], gap[1], k.x, k.y,
            keyTint(c), kbDip, labelOpacity(c), reachLean.dx, reachLean.dy, mouseOffset.dx, mouseOffset.dy, w[0], w[1], w[2], "\(poseTarget)")
        if time > traceUntil {
            try? traceLog.write(toFile: NSTemporaryDirectory() + "catpet-frames.txt", atomically: true, encoding: .utf8)
            traceCode = nil; traceLog = ""
        }
    }
    private(set) var pose = PoseParams()
    private var reachLean = CGVector.zero

    // look-at
    private(set) var gaze = CGPoint(x: 560, y: 600)
    private(set) var headPos = Rig.headSit
    private(set) var headRot: CGFloat = 0        // radians, + = clockwise on screen
    private(set) var pupilOffset = [CGVector.zero, CGVector.zero]

    // blink
    private var blinkT: Double = -1, nextBlink: Double = 2.5
    private(set) var eyeScaleY: CGFloat = 1
    var eyesClosed: Bool { mood == .sleep || patting || time < contentUntil }

    // tail
    private(set) var tailPoints: [CGPoint] = []

    // music: loudness and beats from MusicListener
    private var musicLevel: CGFloat = 0
    private var lastBeatAt: Double = -9
    private(set) var music: CGFloat = 0          // 0…1, "music is playing"
    private var bob: CGFloat = 0, bobV: CGFloat = 0
    private var sway: CGFloat = 0, swaySide: CGFloat = 1

    func setMusicLevel(_ l: CGFloat) { musicLevel = l }
    func beat(_ strength: CGFloat) {
        lastBeatAt = time
        bobV += 300 * strength          // head dips, body bounces, then springs back
        swaySide = -swaySide            // head sways to alternate sides on each beat
    }

    var isActive: Bool {
        time - lastInputTime < 2.5 || patting || beckoning || time < contentUntil || kittens.contains(where: { $0.animating }) || music > 0.05 || !held.isEmpty || !labels.isEmpty || blinkT >= 0
            || paws.contains { $0.state != .rest } || w[poseTarget.rawValue] < 0.995
    }

    // MARK: torso deformation (shared with the renderer)

    /// Maps a point drawn in the SIT pose onto the current, leaning / crouching torso.
    func deform(_ p: CGPoint) -> CGPoint {
        let s = clamp((Rig.torsoBottomY - p.y) / (Rig.torsoBottomY - Rig.torsoTopY), 0, 1)
        // reach lean: hips stay put, everything from the shoulders up moves by the full lean
        let sl = clamp((Rig.torsoBottomY - p.y) / (Rig.torsoBottomY - Rig.shoulderSit[0].y), 0, 1)
        return CGPoint(x: p.x + pose.torsoDX * s + reachLean.dx * sl, y: p.y + (pose.crouch + bob * 0.45) * s + reachLean.dy * sl)
    }
    func shoulder(_ side: Int) -> CGPoint { deform(Rig.shoulderSit[side]) }

    var headTransform: CGAffineTransform {
        let n = Rig.neckLocal
        return CGAffineTransform(translationX: headPos.x, y: headPos.y)
            .translatedBy(x: n.x, y: n.y).rotated(by: headRot).translatedBy(x: -n.x, y: -n.y)
    }

    // MARK: keys

    /// Key tint 0…1: starts on the paw's contact frame, held while down, fades 350 ms after.
    func keyTint(_ code: Int) -> CGFloat {
        guard let c = contactAt[code] else { return 0 }
        if let h = held[code], h.downAt <= c { return 1 }
        let t0 = max(upAt[code] ?? c, c)
        return CGFloat(clamp(1 - (time - t0) / 0.35, 0, 1))
    }

    /// Labels oldest first, so the most recently pressed draws on top.
    func visibleLabels() -> [(code: Int, label: Label)] {
        labels.filter { $0.value.opacity > 0 }.sorted { $0.value.order < $1.value.order }.map { ($0.key, $0.value) }
    }

    /// `label: false` taps a key without the floating key-name bubble (Maneki typing on Claude's behalf).
    func key(_ code: Int, down: Bool, label: Bool = true) {
        noteInput()
        guard let k = KeyMap.key(for: code) else { return }
        let shown = k.code
        if down {
            if held[shown] != nil { held[shown]?.seen = time; return }      // already down (auto-repeat): no retrigger
            held[shown] = Hold(downAt: time, seen: time, raw: code)
            pendingText[shown] = !label ? "" : privacyMode ? (KeyMap.leftHand.contains(code) ? "L" : "R") : (KeyMap.labels[code] ?? "•")
            lastKeyTime = time
            lastKeyPos = KeyMap.center(of: k)
            assignPaw(code: code, shown: shown, target: lastKeyPos)
        } else {
            guard held.removeValue(forKey: shown) != nil else { return }
            keyReleased(shown)
        }
    }

    private func keyReleased(_ shown: Int) {
        upAt[shown] = time
        if var l = labels[shown] { l.releaseAt = max(time, l.startAt + 0.17); labels[shown] = l }
    }

    private func assignPaw(code: Int, shown: Int, target: CGPoint) {
        let mousing = pawL.state == .mouse && time - lastMouseMove < 0.5
        var paw: Paw
        if mousing { paw = pawR }
        else if code == 49 {   // space: both paws rise, a free one presses
            paw = pawR.busy && !pawL.busy ? pawL : pawR
            let other = paws[1 - paw.side]
            if !other.busy && other.state != .mouse {
                other.state = .hover; other.hoverSince = time
                other.hoverTarget = CGPoint(x: other.pos.x, y: other.pos.y - 60)
            }
        } else {
            paw = KeyMap.leftHand.contains(code) ? pawR : pawL   // board is mirrored
        }
        // A paw already pressing a held key stays on it; the other paw takes this key.
        if paw.state == .down, let k = paw.key, held[k] != nil, k != shown {
            let other = paws[1 - paw.side]
            if !(other.state == .down && other.key.map { held[$0] != nil } == true) && !(other === pawL && mousing) { paw = other }
        }
        // A press still in flight gets its contact now, so no key goes without feedback.
        if paw.state == .reach, let k = paw.key, k != shown { contact(k) }
        lastUsed[paw.side] = time
        paw.from = paw.pos
        paw.to = target
        paw.t = 0
        paw.key = shown
        paw.arc = clamp(70 - max(0, target.y - paw.pos.y - 46), 20, 70)
        paw.state = .reach
    }

    /// The paw touched the key: tint, dip and (1–2 frames later) the label.
    private func contact(_ code: Int) {
        contactAt[code] = time
        kbDip = 3.5
        labelOrder += 1
        let start = time + 0.025
        let text = pendingText[code] ?? labels[code]?.text ?? "•"
        if text.isEmpty { return }
        let release: Double? = held[code] == nil ? start + 0.17 : nil
        labels[code] = Label(text: text, opacity: labels[code]?.opacity ?? 0, startAt: start, releaseAt: release, order: labelOrder)
    }

    func releaseModifiers() {
        for c in held.keys where KeyMap.modifierCodes.contains(c) {
            held[c] = nil; keyReleased(c)
        }
    }

    // MARK: mouse

    /// `d` is the cursor motion this tick in design units.
    func mouseMoved(by d: CGVector, dt: Double) {
        let s = CGFloat(max(dt, 0.001))
        let a = 1 - exp(-s / 0.06)
        cursorVel.dx += (d.dx / s - cursorVel.dx) * a
        cursorVel.dy += (d.dy / s - cursorVel.dy) * a
        guard let last = lastSignificant else { lastSignificant = cursor; return }
        if dist(cursor, last) > 4 {
            lastSignificant = cursor
            mouseActivity(weak: true)
        }
    }

    private func mouseActivity(weak: Bool) {
        noteInput(weak: weak)
        lastMouseMove = time
        let holdingKey = pawL.state == .down && pawL.key.map { held[$0] != nil } == true
        if !holdingKey && pawL.state != .reach { pawL.state = .mouse }
    }

    func mouseButton(_ b: Int, down: Bool) {
        if down { mouseButtons.insert(b) } else { mouseButtons.remove(b) }
        mouseActivity(weak: false)
    }

    func scrolled(_ dy: CGFloat) { mouseActivity(weak: false) }

    private func noteInput(weak: Bool = false) {
        lastInputTime = time
        if weak && forcedMood != nil { return }
        if mood == .sleep { mood = .awake }
        forcedMood = nil
    }

    func force(_ m: Mood, seconds: Double) { forcedMood = m; forcedUntil = time + seconds; mood = m }

    func demoReach() {
        demoQueue.removeAll()
        let codes = [0, 37, 12, 41, 6, 56, 49, 1, 38, 14]
        var t = time + 0.3
        for c in codes {
            demoQueue.append((t, c, true)); demoQueue.append((t + 0.3, c, false))
            t += 0.55
        }
    }

    // MARK: frame update

    func update(dt realDt: Double) {
        var remaining = min(realDt, 0.25)
        while remaining > 0 {
            let h = min(remaining, 1.0 / 120.0)
            time += h
            physics(CGFloat(h))
            remaining -= h
        }
    }

    private func physics(_ dt: CGFloat) {
        while let f = demoQueue.first, f.0 <= time { demoQueue.removeFirst(); key(f.1, down: f.2) }
        // Safety release only for keys that are physically up (a missed key-up); auto-repeat never matters.
        for (c, h) in held where time - h.downAt > 0.5 {
            let up: Bool
            if let q = isKeyPhysicallyDown { up = !q(h.raw) && time - h.seen > 0.5 }
            else { up = time - h.seen > (KeyMap.modifierCodes.contains(c) ? 30 : 2.5) }
            if up { held[c] = nil; keyReleased(c) }
        }

        // --- mood
        if let f = forcedMood, time < forcedUntil { mood = f }
        else {
            forcedMood = nil
            let idle = min(idleSeconds, time - lastInputTime)
            if patting || beckoning || !held.isEmpty || music > 0.3 { mood = .awake }
            else if idle > sleepAfter { mood = .sleep }
            else if idle > daydreamAfter { mood = mood == .sleep ? .sleep : .daydream }
            else { mood = .awake }
        }

        // --- mouse paw leaves ~1.4 s after the pointer goes still
        if pawL.state == .mouse && time - lastMouseMove > 1.4 && mouseButtons.isEmpty {
            if time - lastKeyTime < 1.0 {
                pawL.state = .hover; pawL.hoverSince = time
                pawL.hoverTarget = CGPoint(x: pose.restL.x + 6, y: pose.restL.y - Self.hoverHeight)
            } else { pawL.state = .rest }
        }

        // --- pose target and blend
        let typing = time - lastKeyTime < 1.4 || paws.contains { $0.busy || $0.state == .hover }
        poseTarget = pawL.state == .mouse ? .mouse : (typing ? .type : .sit)
        let omega = 4.7 / Self.blendTime[poseTarget.rawValue]
        for i in 0..<3 {
            let target: CGFloat = i == poseTarget.rawValue ? 1 : 0
            wv[i] += (omega * omega * (target - w[i]) - 2 * omega * wv[i]) * dt
            w[i] = clamp(w[i] + wv[i] * dt, 0, 1)
        }
        let sum = max(w.reduce(0, +), 0.001)
        pose = PoseParams.mix(Self.poses, w.map { $0 / sum })

        // --- far keys: lean the upper body (shoulders and head move together) just enough for the
        //     leg to reach. Prefer a sideways lean; dip the shoulders only for keys too far below.
        var leanT = CGVector.zero
        for p in paws where p.busy {
            let R = maxReach(p.side) - 4
            let s0 = CGPoint(x: Rig.shoulderSit[p.side].x + pose.torsoDX * 0.583, y: Rig.shoulderSit[p.side].y + pose.crouch * 0.583)
            guard dist(s0, p.to) > R else { continue }
            var vy = p.to.y - s0.y, dy: CGFloat = 0
            if abs(vy) > 0.9 * R { dy = clamp(vy - 0.9 * R, 0, 60); vy -= dy }
            let hx = sqrt(max(0, R * R - vy * vy))
            let gapX = p.to.x - s0.x
            let dx = abs(gapX) > hx ? (gapX - (gapX > 0 ? hx : -hx)) : 0
            leanT.dx += dx; leanT.dy = max(leanT.dy, dy)
        }
        leanT.dx = clamp(leanT.dx, -190, 190)
        // A paw on the mouse never gets dragged off it: limit the lean to what that leg can still reach.
        if pawL.state == .mouse {
            let g = CGPoint(x: mouseCenter.x + Rig.mouseGrip.dx, y: mouseCenter.y + Rig.mouseGrip.dy)
            let R = Rig.legLength * Rig.stretch - 6
            let s0 = CGPoint(x: Rig.shoulderSit[0].x + pose.torsoDX * 0.583, y: Rig.shoulderSit[0].y + pose.crouch * 0.583)
            let vy = g.y - (s0.y + leanT.dy)
            let hx = sqrt(max(0, R * R - vy * vy))
            leanT.dx = clamp(leanT.dx, g.x - hx - s0.x, g.x + hx - s0.x)
        }
        reachLean.dx = approach(reachLean.dx, leanT.dx, dt, 0.035)    // leads the 110 ms reach
        reachLean.dy = approach(reachLean.dy, leanT.dy, dt, 0.035)

        // --- paws
        for p in paws {
            updatePaw(p, dt: dt)
            // the paw is always on the end of its leg: never further than the leg can reach
            let sh = shoulder(p.side), d = dist(sh, p.pos), m = maxReach(p.side)
            if d > m { p.pos = CGPoint(x: sh.x + (p.pos.x - sh.x) / d * m, y: sh.y + (p.pos.y - sh.y) / d * m) }
        }
        kbDip *= exp(-dt / 0.025)          // 3.5 down on contact, back within ~75 ms

        // --- music: playing = loud enough with beats recently
        let playing = musicLevel > 0.006 && time - lastBeatAt < 2.5
        music = approach(music, playing ? 1 : 0, dt, playing ? 0.4 : 0.8)
        bobV += (-260 * bob - 2 * 0.45 * sqrt(260) * bobV) * dt
        bob += bobV * dt
        sway = approach(sway, music * swaySide * 3.5, dt, 0.12)

        // --- look-at: gaze eases toward the cursor (or the last key while typing with both paws)
        let bothPaws = time - lastUsed[0] < 1 && time - lastUsed[1] < 1
        var target = (poseTarget == .type && bothPaws) ? lastKeyPos : cursor
        if mood == .daydream { target = CGPoint(x: headPos.x + 40, y: headPos.y - 400) }
        gaze = approach(gaze, target, dt, 0.15)

        let base = CGPoint(x: Rig.headSit.x + pose.torsoDX + reachLean.dx + pose.headDX,
                           y: Rig.headSit.y + pose.crouch + reachLean.dy + pose.headDY + bob + (mood == .sleep ? 14 : 0))
        let gx = gaze.x - base.x, gy = gaze.y - base.y
        // Spec angles are measured y-up (counter-clockwise +); converted here to screen rotation.
        let lookDeg = clamp(-0.013 * gx - 0.012 * gy, -10, 10)
        let off = clampLength(CGVector(dx: 0.02 * gx, dy: 0.03 * gy), 12)
        headPos = CGPoint(x: base.x + off.dx, y: base.y + off.dy)
        let rotDeg = mood == .sleep ? 4 : -(pose.headRot + lookDeg) + sway
        headRot = rotDeg * .pi / 180

        // pupils: toward the gaze, up to 10, computed in head space
        let gl = gaze.applying(headTransform.inverted())
        for i in 0..<2 {
            let e = Rig.eyeLocal[i]
            let v = CGVector(dx: gl.x - e.x, dy: gl.y - e.y)
            let m = max(hypot(v.dx, v.dy), 0.001)
            let s = min(10, m * 0.03)
            pupilOffset[i] = CGVector(dx: v.dx / m * s, dy: v.dy / m * s)
        }

        // --- blink: scaleY 1 → 0.08 (75 ms) → 0.08 (140 ms) → 1 (240 ms), every 2.5–5.5 s
        if blinkT < 0 && time > nextBlink {
            blinkT = 0; nextBlink = time + Double.random(in: 2.5...5.5)
        }
        eyeScaleY = 1
        if blinkT >= 0 {
            blinkT += Double(dt)
            let t = CGFloat(blinkT)
            if t < 0.075 { let u = t / 0.075; eyeScaleY = 1 - 0.92 * u * u }
            else if t < 0.14 { eyeScaleY = 0.08 }
            else if t < 0.24 { let u = (t - 0.14) / 0.10; eyeScaleY = 0.08 + 0.92 * (1 - (1 - u) * (1 - u)) }
            else { blinkT = -1 }
        }

        // --- tail: 5.7 s sway + ~1 Hz ripple over three joints; always running
        let amps: [CGFloat] = [2, 3, 4].map { $0 * (1 + 1.6 * music) * .pi / 180 }
        var p = deform(Rig.tailBase)
        var ang: CGFloat = 0
        tailPoints = [p]
        for (k, seg) in Rig.tailSegs.enumerated() {
            let ph = 2 * Double.pi * 0.175 * (time - 0.15 * Double(k)) + 0.5
            let rel = seg.0 - (k == 0 ? 0 : Rig.tailSegs[k - 1].0)
            ang += rel + amps[k] * CGFloat(sin(ph)) + 0.25 * amps[k] * CGFloat(sin(2 * Double.pi * 0.99 * time))
            p = CGPoint(x: p.x + cos(ang) * seg.1, y: p.y + sin(ang) * seg.1)
            tailPoints.append(p)
        }

        // --- mouse prop: pushed by cursor velocity, springs back (tau 0.2 s)
        let tx = clamp(cursorVel.dx * 0.04, -27, 11)
        let ty = clamp(cursorVel.dy * 0.04, -9, 9)
        mouseOffset.dx = approach(mouseOffset.dx, tx, dt, 0.2)
        mouseOffset.dy = approach(mouseOffset.dy, ty, dt, 0.2)

        // --- labels: fade in 170 ms (from 1–2 frames after contact), out 450 ms
        for (c, l) in labels {
            var n = l
            let down = time >= n.startAt && (n.releaseAt.map { time < $0 } ?? true)
            if down { n.opacity = min(1, n.opacity + dt / 0.17) }
            else if time >= n.startAt { n.opacity = max(0, n.opacity - dt / 0.45) }
            labels[c] = (n.releaseAt != nil && time >= n.releaseAt! && n.opacity <= 0) ? nil : n
        }
        upAt = upAt.filter { time - $0.value < 1 }
        contactAt = contactAt.filter { held[$0.key] != nil || keyTint($0.key) > 0 || time - $0.value < 0.5 }
    }

    private func restTarget(_ p: Paw) -> CGPoint { p.side == 0 ? pose.restL : pose.restR }

    private func updatePaw(_ p: Paw, dt: CGFloat) {
        switch p.state {
        case .reach:
            p.t += dt / Self.reachDur
            let u = min(p.t, 1)
            let base = lerp(p.from, p.to, easeInOut(u))
            let lift = p.arc * sin(.pi * pow(u, 0.7))     // apex ~40 ms in: quick lift, then descend
            p.pos = CGPoint(x: base.x, y: base.y - lift)
            // contact only once the paw is really on the key (the lean may need a few more ms)
            let sh = shoulder(p.side)
            let onKey = dist(sh, p.to) <= maxReach(p.side) + 6
            if p.t >= 1 && (onKey || p.t >= 1.6) {
                p.state = .down; p.pos = p.to; p.contactAt = time
                if let k = p.key { contact(k) }
            }
        case .down:
            p.pos = p.to
            let stillHeld = p.key.map { held[$0] != nil } ?? false
            if !stillHeld && time - p.contactAt > 0.05 {
                p.state = .hover; p.hoverSince = time
                p.hoverTarget = CGPoint(x: p.to.x, y: p.to.y - Self.hoverHeight)
            }
        case .hover:
            p.pos = approach(p.pos, p.hoverTarget, dt, 0.08)
            if time - p.hoverSince > 0.8 { p.state = .lower; p.lowerFrom = p.pos; p.t = 0 }
        case .lower:
            p.t += dt / 0.25
            p.pos = lerp(p.lowerFrom, restTarget(p), easeInOut(min(p.t, 1)))
            if p.t >= 1 { p.state = .rest }
        case .rest:
            if beckoning && p.side == 1 {
                // Maneki-neko wave: paw up beside the face, curling down toward the viewer and back, ~1.4 Hz.
                let sh = shoulder(1)
                let w = CGFloat(sin(time * 2 * .pi * 1.4))
                p.pos = approach(p.pos, CGPoint(x: sh.x + 40 + 6 * w, y: sh.y - 100 + 30 * w), dt, 0.06)
            } else {
                p.pos = approach(p.pos, restTarget(p), dt, 0.12)
            }
        case .mouse:
            let g = CGPoint(x: mouseCenter.x + Rig.mouseGrip.dx, y: mouseCenter.y + Rig.mouseGrip.dy)
            p.pos = approach(p.pos, g, dt, 0.08)
        }
    }

    /// How far a paw can reach. While the other paw holds the mouse the body can't lean, so the
    /// reaching leg stretches much further instead (the long reach in pose-reach-far-key.png).
    func maxReach(_ side: Int) -> CGFloat {
        paws[1 - side].state == .mouse ? 390 : Rig.legLength * Rig.stretch
    }

    /// Leg from shoulder to paw: a straight column up to its full length (200, +15 % stretch),
    /// with a slight outward bow only when the paw is closer than the rest distance.
    /// Returns (shoulder, bow control point, wrist); the wrist is always the paw centre.
    func legJoints(_ side: Int) -> (CGPoint, CGPoint, CGPoint) {
        let s = shoulder(side)
        var wrist = paws[side].pos
        var d = max(dist(s, wrist), 0.001)
        let m = maxReach(side)
        if d > m { wrist = CGPoint(x: s.x + (wrist.x - s.x) / d * m, y: s.y + (wrist.y - s.y) / d * m); d = m }
        let dir = CGVector(dx: (wrist.x - s.x) / d, dy: (wrist.y - s.y) / d)
        let h = sqrt(max(0, Rig.bone * Rig.bone - (d / 2) * (d / 2)))
        let out: CGFloat = side == 0 ? -1 : 1                  // bows away from the body centre
        var nx = -dir.dy, ny = dir.dx
        if nx * out < 0 { nx = -nx; ny = -ny }
        let mid = CGPoint(x: (s.x + wrist.x) / 2 + nx * h, y: (s.y + wrist.y) / 2 + ny * h)
        return (s, mid, wrist)
    }
}


/// One kitten behind Maneki. `peek` 0 = hidden (ear tips only), 1 = head out; values above 1 lean further out.
struct KittenPose {
    var id: String
    var slot: Int
    var coat: Coat
    var peek: CGFloat
    var waving: Bool
    var happy: Bool
    var label: String?
    var animating: Bool
}
