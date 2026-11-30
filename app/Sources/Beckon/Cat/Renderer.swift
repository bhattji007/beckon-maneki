import AppKit

/// Draws the scene. Everything is authored in the reference's 1060 × 1114 design space;
/// the view multiplies by one scale factor and shows only `viewport` (cat + keyboard + mouse).
/// Art style (spec 15.1): flat fills, no outlines on the cat; outlines only on the mouse and labels.
struct Renderer {
    static let viewport = CGRect(x: 240, y: 15, width: 630, height: 625)
    /// Window points per design unit at size "1.0".
    static let pointsPerUnit: CGFloat = 0.5

    func draw(_ ctx: CGContext, brain b: CatBrain, coat: Coat) {
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        for k in b.kittens { drawKitten(ctx, b, k) }
        drawTail(ctx, b, coat)
        drawTorso(ctx, b, coat)
        drawHead(ctx, b, coat)
        for k in b.kittens { drawKittenPaws(ctx, b, k) }
        drawHindFeet(ctx, b, coat)
        drawLabels(ctx, b)
        drawKeyboard(ctx, b, coat)
        drawMouse(ctx, b, coat)
        drawLeg(ctx, b, coat, side: 0)
        drawLeg(ctx, b, coat, side: 1)
        if b.mood == .sleep { drawZs(ctx, b) }
        for k in b.kittens where k.label != nil && k.peek > 0.55 { drawKittenLabel(ctx, b, k) }
    }

    // MARK: kittens (Beckon: one per other Claude session, hiding behind Maneki)

    /// (hidden centre, peeking centre, outward tilt) in the SIT pose. Hidden = only ear tips show.
    static let kittenSlots: [(CGPoint, CGPoint, CGFloat)] = [
        (CGPoint(x: 616, y: 322), CGPoint(x: 706, y: 300), 0.28),     // behind the right shoulder
        (CGPoint(x: 500, y: 362), CGPoint(x: 396, y: 350), -0.28),    // behind the left flank
        (CGPoint(x: 600, y: 142), CGPoint(x: 664, y: 66), 0.22),      // over the head, right
        (CGPoint(x: 652, y: 470), CGPoint(x: 772, y: 468), 0.18),     // low on the right, under the tail
    ]
    static let kittenScale: CGFloat = 0.38

    /// Where a kitten's head is drawn right now (follows Maneki's lean and crouch).
    static func kittenCenter(_ b: CatBrain, _ k: KittenPose) -> CGPoint {
        let (h, pk, _) = kittenSlots[k.slot % kittenSlots.count]
        let base = k.slot == 2 ? CGPoint(x: h.x + b.headPos.x - Rig.headSit.x, y: h.y + b.headPos.y - Rig.headSit.y) : b.deform(h)
        return CGPoint(x: base.x + (pk.x - h.x) * k.peek, y: base.y + (pk.y - h.y) * k.peek)
    }

    /// A kitten is a small Maneki: her head, ears, markings, eyes and whiskers, drawn in her flat style,
    /// with two front paws hooked over her back so it reads as peeking out from behind her.
    private func drawKitten(_ ctx: CGContext, _ b: CatBrain, _ k: KittenPose) {
        let c = Self.kittenCenter(b, k)
        let outward: CGFloat = Self.kittenSlots[k.slot % Self.kittenSlots.count].2
        let tilt = outward * min(k.peek, 1.2)
        let coat = k.coat
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y); ctx.rotate(by: tilt); ctx.scaleBy(x: Self.kittenScale, y: Self.kittenScale)
        // a kitten's head is rounder: squash Maneki's head a little
        ctx.scaleBy(x: 1.04, y: 0.94)
        for (o, t, i) in Self.ears {
            fill(ctx, roundedPoly([o, t, i], 12), coat.body)
            let cc = CGPoint(x: (o.x + t.x + i.x) / 3, y: (o.y + t.y + i.y) / 3)
            let sh = CGVector(dx: (o.x - i.x) * 0.12, dy: (o.y - i.y) * 0.12)
            let sc: (CGPoint) -> CGPoint = { CGPoint(x: cc.x + ($0.x - cc.x) * 0.55 + sh.dx, y: cc.y + ($0.y - cc.y) * 0.55 + sh.dy - 6) }
            if let pink = coat.earInner { fill(ctx, roundedPoly([sc(o), sc(t), sc(i)], 6), pink) }
        }
        let head = Self.headPath()
        fill(ctx, head, coat.body)
        ctx.saveGState(); ctx.addPath(head); ctx.clip()
        for m in coat.markings {
            switch m {
            case .headPatchLeft(let col): fill(ctx, ellipse(CGPoint(x: -82, y: -10), 62, 100, rot: 0.15), col)
            case .headPatchRight(let col): fill(ctx, ellipse(CGPoint(x: 62, y: -58), 58, 44, rot: -0.3), col)
            case .foreheadMarks(let col):
                fill(ctx, ellipse(CGPoint(x: -50, y: -50), 5.5, 10, rot: -0.35), col)
                fill(ctx, ellipse(CGPoint(x: -31, y: -56), 6, 13), col)
                fill(ctx, ellipse(CGPoint(x: -12, y: -50), 5.5, 10, rot: 0.35), col)
            default: break
            }
        }
        ctx.restoreGState()
        // eyes: Maneki's tilted irises with upright pupils, a touch bigger (kitten); content arcs when happy
        let blink = !k.happy && (b.time + Double(k.slot) * 1.3).truncatingRemainder(dividingBy: 4.2) < 0.12
        for (i, e) in Rig.eyeLocal.enumerated() {
            let tiltE: CGFloat = (i == 0 ? 15 : -15) * .pi / 180
            let irisColor = i == 0 ? (coat.leftIris ?? coat.iris) : coat.iris
            ctx.saveGState()
            ctx.translateBy(x: e.x, y: e.y); ctx.rotate(by: tiltE)
            if k.happy || blink {
                ctx.move(to: CGPoint(x: -26, y: -1)); ctx.addQuadCurve(to: CGPoint(x: 26, y: -1), control: CGPoint(x: 0, y: 11))
                ctx.setStrokeColor(irisColor.cgColor); ctx.setLineWidth(7); ctx.strokePath()
            } else {
                let iris = ellipse(.zero, 29, 35)
                fill(ctx, iris, irisColor)
                ctx.addPath(iris); ctx.clip()
                ctx.rotate(by: -tiltE)
                let look = CGVector(dx: clamp((b.cursor.x - c.x) * 0.03, -11, 11), dy: clamp((b.cursor.y - c.y) * 0.03, -11, 11))
                fill(ctx, ellipse(CGPoint(x: look.dx, y: look.dy), 12, 20), CatPalette.pupil)
            }
            ctx.restoreGState()
        }
        drawWhiskers(ctx, coat)
        ctx.restoreGState()
    }

    /// Front paws hooked over Maneki's back: drawn after her body so they sit in front of it. One waves while asking.
    private func drawKittenPaws(_ ctx: CGContext, _ b: CatBrain, _ k: KittenPose) {
        let c = Self.kittenCenter(b, k)
        let outward: CGFloat = Self.kittenSlots[k.slot % Self.kittenSlots.count].2
        let coat = k.coat
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y); ctx.scaleBy(x: Self.kittenScale, y: Self.kittenScale)
        let side: CGFloat = outward >= 0 ? -1 : 1           // toward Maneki
        let reveal = clamp(k.peek, 0, 1)
        if reveal > 0.45 {
            ctx.setAlpha(clamp((reveal - 0.45) / 0.25, 0, 1))
            // both paws lean toward Maneki, gripping her outline; the outer one waves while asking
            let overHead = k.slot == 2
            foot(ctx, CGPoint(x: side * (overHead ? 46 : 96), y: overHead ? 112 : 70), 40, 28, coat)
            if k.waving {
                let w = CGFloat(sin(b.time * 2 * .pi * 1.5))
                foot(ctx, CGPoint(x: -side * 128, y: 6 + 38 * w), 40, 32, coat)
            } else {
                foot(ctx, CGPoint(x: side * (overHead ? -46 : 90), y: overHead ? 112 : 128), 40, 28, coat)
            }
        }
        ctx.restoreGState()
    }

    private func drawKittenLabel(_ ctx: CGContext, _ b: CatBrain, _ k: KittenPose) {
        guard let text = k.label else { return }
        let c = Self.kittenCenter(b, k)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 22, weight: .semibold), .foregroundColor: CatPalette.labelInk]
        let str = NSAttributedString(string: text, attributes: attrs)
        let ts = str.size()
        // Beside the kitten, on the side away from Maneki, so it never covers her face.
        let outward = Self.kittenSlots[k.slot % Self.kittenSlots.count].2 >= 0
        let w = ts.width + 24, h = ts.height + 10
        // Above the kitten, nudged outward; beside it when there is no room above (the slot over Maneki's head).
        var r = CGRect(x: c.x + (outward ? 30 : -30) - w / 2, y: c.y - 66 - h, width: w, height: h)
        if r.minY < Self.viewport.minY + 4 { r = CGRect(x: outward ? c.x + 52 : c.x - 52 - w, y: c.y - 30 - h / 2, width: w, height: h) }
        r.origin.x = min(max(r.minX, Self.viewport.minX + 4), Self.viewport.maxX - w - 4)
        r.origin.y = max(r.minY, Self.viewport.minY + 4)
        ctx.saveGState()
        ctx.setAlpha(clamp((k.peek - 0.55) / 0.3, 0, 1))
        let box = roundRect(r, r.height / 2)
        fill(ctx, box, CatPalette.labelFill)
        ctx.addPath(box); ctx.setStrokeColor(CatPalette.labelInk.cgColor); ctx.setLineWidth(2.5); ctx.strokePath()
        str.draw(at: CGPoint(x: r.midX - ts.width / 2, y: r.midY - ts.height / 2))
        ctx.restoreGState()
    }

    // MARK: helpers

    private func fill(_ ctx: CGContext, _ path: CGPath, _ c: NSColor) {
        ctx.addPath(path); ctx.setFillColor(c.cgColor); ctx.fillPath()
    }
    private func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, rot: CGFloat = 0) -> CGPath {
        var t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: rot)
        return CGPath(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2), transform: &t)
    }
    private func roundRect(_ r: CGRect, _ rad: CGFloat) -> CGPath {
        CGPath(roundedRect: r, cornerWidth: min(rad, r.width / 2), cornerHeight: min(rad, r.height / 2), transform: nil)
    }
    /// Closed polygon with every corner rounded.
    private func roundedPoly(_ pts: [CGPoint], _ r: CGFloat) -> CGPath {
        let p = CGMutablePath()
        let n = pts.count
        let m0 = CGPoint(x: (pts[n - 1].x + pts[0].x) / 2, y: (pts[n - 1].y + pts[0].y) / 2)
        p.move(to: m0)
        for i in 0..<n {
            p.addArc(tangent1End: pts[i], tangent2End: pts[(i + 1) % n], radius: r)
        }
        p.closeSubpath()
        return p
    }
    /// Smooth open curve through points (quadratic midpoint spline).
    private func smoothCurve(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        guard pts.count > 1 else { return p }
        p.move(to: pts[0])
        if pts.count == 2 { p.addLine(to: pts[1]); return p }
        for i in 1..<(pts.count - 1) {
            let mid = CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2)
            p.addQuadCurve(to: i == pts.count - 2 ? pts[i + 1] : mid, control: pts[i])
        }
        return p
    }
    /// Paw / foot: plain oval with a thin crescent of the darker tone along its bottom edge.
    private func foot(_ ctx: CGContext, _ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ coat: Coat) {
        let o = ellipse(c, rx, ry)
        ctx.saveGState()
        ctx.addPath(o); ctx.clip()
        fill(ctx, o, coat.footShadow)
        fill(ctx, ellipse(CGPoint(x: c.x, y: c.y - 4), rx + 1, ry), coat.paws)
        ctx.restoreGState()
    }

    // MARK: tail

    private func drawTail(_ ctx: CGContext, _ b: CatBrain, _ coat: Coat) {
        ctx.addPath(smoothCurve(b.tailPoints))
        ctx.setStrokeColor(coat.tail.cgColor); ctx.setLineWidth(28); ctx.strokePath()
    }

    // MARK: torso

    func torsoPath(_ b: CatBrain) -> CGPath {
        let D = b.deform
        let p = CGMutablePath()
        p.move(to: D(CGPoint(x: 563, y: 196)))
        p.addCurve(to: D(CGPoint(x: 652, y: 290)), control1: D(CGPoint(x: 615, y: 196)), control2: D(CGPoint(x: 645, y: 240)))
        p.addCurve(to: D(CGPoint(x: 690, y: 445)), control1: D(CGPoint(x: 660, y: 345)), control2: D(CGPoint(x: 692, y: 395)))
        p.addCurve(to: D(CGPoint(x: 640, y: 508)), control1: D(CGPoint(x: 688, y: 492)), control2: D(CGPoint(x: 668, y: 508)))
        p.addLine(to: D(CGPoint(x: 486, y: 508)))
        p.addCurve(to: D(CGPoint(x: 436, y: 445)), control1: D(CGPoint(x: 458, y: 508)), control2: D(CGPoint(x: 434, y: 492)))
        p.addCurve(to: D(CGPoint(x: 474, y: 290)), control1: D(CGPoint(x: 434, y: 395)), control2: D(CGPoint(x: 466, y: 345)))
        p.addCurve(to: D(CGPoint(x: 563, y: 196)), control1: D(CGPoint(x: 481, y: 240)), control2: D(CGPoint(x: 511, y: 196)))
        p.closeSubpath()
        return p
    }

    private func drawTorso(_ ctx: CGContext, _ b: CatBrain, _ coat: Coat) {
        let path = torsoPath(b)
        fill(ctx, path, coat.body)
        guard !coat.markings.isEmpty else { return }
        let D = b.deform
        ctx.saveGState(); ctx.addPath(path); ctx.clip()
        for m in coat.markings {
            switch m {
            case .flankStripes(let c):
                ctx.setStrokeColor(c.cgColor); ctx.setLineWidth(6)
                let left: [(CGPoint, CGPoint, CGPoint)] = [
                    (CGPoint(x: 438, y: 300), CGPoint(x: 462, y: 304), CGPoint(x: 482, y: 322)),
                    (CGPoint(x: 432, y: 342), CGPoint(x: 458, y: 344), CGPoint(x: 480, y: 360)),
                    (CGPoint(x: 432, y: 386), CGPoint(x: 456, y: 386), CGPoint(x: 476, y: 398)),
                    (CGPoint(x: 436, y: 428), CGPoint(x: 456, y: 428), CGPoint(x: 472, y: 436)),
                ]
                for (a, k, z) in left {
                    for mirror in [false, true] {
                        let f: (CGPoint) -> CGPoint = { mirror ? D(CGPoint(x: 1126 - $0.x, y: $0.y)) : D($0) }
                        ctx.move(to: f(a)); ctx.addQuadCurve(to: f(z), control: f(k))
                    }
                }
                ctx.strokePath()
            case .flankPatch(let c):
                fill(ctx, ellipse(D(CGPoint(x: 668, y: 392)), 50, 64, rot: 0.2), c)
            default: break
            }
        }
        ctx.restoreGState()
    }

    private func drawHindFeet(_ ctx: CGContext, _ b: CatBrain, _ coat: Coat) {
        for c in [CGPoint(x: 478, y: 500), CGPoint(x: 648, y: 500)] { foot(ctx, c, 22.5, 15, coat) }
    }

    // MARK: head (head-local coords: origin = head centre)

    static func headPath() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: -92))
        p.addCurve(to: CGPoint(x: 100, y: -30), control1: CGPoint(x: 50, y: -93), control2: CGPoint(x: 90, y: -66))
        p.addCurve(to: CGPoint(x: 96, y: 58), control1: CGPoint(x: 110, y: 5), control2: CGPoint(x: 110, y: 35))
        p.addCurve(to: CGPoint(x: 0, y: 95), control1: CGPoint(x: 78, y: 88), control2: CGPoint(x: 40, y: 95))
        p.addCurve(to: CGPoint(x: -96, y: 58), control1: CGPoint(x: -40, y: 95), control2: CGPoint(x: -78, y: 88))
        p.addCurve(to: CGPoint(x: -100, y: -30), control1: CGPoint(x: -110, y: 35), control2: CGPoint(x: -110, y: 5))
        p.addCurve(to: CGPoint(x: 0, y: -92), control1: CGPoint(x: -90, y: -66), control2: CGPoint(x: -50, y: -93))
        p.closeSubpath()
        return p
    }

    /// (outer base, tip, inner base) for each ear; the viewer-left ear sits higher (three-quarter turn).
    private static let ears: [(CGPoint, CGPoint, CGPoint)] = [
        (CGPoint(x: -110, y: -26), CGPoint(x: -72, y: -128), CGPoint(x: -34, y: -86)),
        (CGPoint(x: 112, y: -10), CGPoint(x: 90, y: -112), CGPoint(x: 42, y: -78)),
    ]

    private func drawHead(_ ctx: CGContext, _ b: CatBrain, _ coat: Coat) {
        ctx.saveGState()
        ctx.concatenate(b.headTransform)
        for (o, t, i) in Self.ears {
            fill(ctx, roundedPoly([o, t, i], 12), coat.body)
            if let pink = coat.earInner {
                // smaller triangle, shifted toward the outer edge so a thick rim shows on the inner side
                let c = CGPoint(x: (o.x + t.x + i.x) / 3, y: (o.y + t.y + i.y) / 3)
                let sh = CGVector(dx: (o.x - i.x) * 0.12, dy: (o.y - i.y) * 0.12)
                let s: (CGPoint) -> CGPoint = { CGPoint(x: c.x + ($0.x - c.x) * 0.55 + sh.dx, y: c.y + ($0.y - c.y) * 0.55 + sh.dy - 6) }
                fill(ctx, roundedPoly([s(o), s(t), s(i)], 6), pink)
            }
        }
        let head = Self.headPath()
        fill(ctx, head, coat.body)
        ctx.saveGState(); ctx.addPath(head); ctx.clip()
        for m in coat.markings {
            switch m {
            case .headPatchLeft(let c):
                fill(ctx, ellipse(CGPoint(x: -82, y: -10), 62, 100, rot: 0.15), c)
            case .headPatchRight(let c):
                fill(ctx, ellipse(CGPoint(x: 62, y: -58), 58, 44, rot: -0.3), c)
            case .foreheadMarks(let c):
                fill(ctx, ellipse(CGPoint(x: -50, y: -50), 5.5, 10, rot: -0.35), c)
                fill(ctx, ellipse(CGPoint(x: -31, y: -56), 6, 13), c)
                fill(ctx, ellipse(CGPoint(x: -12, y: -50), 5.5, 10, rot: 0.35), c)
            default: break
            }
        }
        ctx.restoreGState()
        for i in 0..<2 { drawEye(ctx, b, coat, i) }
        drawWhiskers(ctx, coat)
        ctx.restoreGState()
    }

    private func drawEye(_ ctx: CGContext, _ b: CatBrain, _ coat: Coat, _ i: Int) {
        let e = Rig.eyeLocal[i]
        let tilt: CGFloat = (i == 0 ? 15 : -15) * .pi / 180      // tops lean toward each other
        let sy = b.eyesClosed ? 0 : b.eyeScaleY
        let irisColor = i == 0 ? (coat.leftIris ?? coat.iris) : coat.iris
        ctx.saveGState()
        ctx.translateBy(x: e.x, y: e.y); ctx.rotate(by: tilt)
        if sy < 0.15 {
            // closed: a thin downward-curving arc in the iris colour
            ctx.move(to: CGPoint(x: -23, y: -1)); ctx.addQuadCurve(to: CGPoint(x: 23, y: -1), control: CGPoint(x: 0, y: 9))
            ctx.setStrokeColor(irisColor.cgColor); ctx.setLineWidth(4); ctx.strokePath()
        } else {
            ctx.scaleBy(x: 1, y: sy)
            let iris = ellipse(.zero, 25, 31)
            fill(ctx, iris, irisColor)
            ctx.addPath(iris); ctx.clip()
            ctx.rotate(by: -tilt)                                 // pupils stay upright
            let o = b.pupilOffset[i]
            fill(ctx, ellipse(CGPoint(x: o.dx, y: o.dy), 9, 16), CatPalette.pupil)
        }
        ctx.restoreGState()
    }

    private func drawWhiskers(_ ctx: CGContext, _ coat: Coat) {
        let strokes: [(CGPoint, CGPoint)] = [
            (CGPoint(x: -84, y: 36), CGPoint(x: -128, y: 30)),
            (CGPoint(x: -84, y: 44), CGPoint(x: -127, y: 47)),
            (CGPoint(x: -85, y: 52), CGPoint(x: -123, y: 64)),
            (CGPoint(x: 16, y: 52), CGPoint(x: 54, y: 56)),
            (CGPoint(x: 16, y: 58), CGPoint(x: 51, y: 71)),
            (CGPoint(x: 15, y: 64), CGPoint(x: 45, y: 86)),
        ]
        for (a, z) in strokes {
            ctx.move(to: a)
            ctx.addQuadCurve(to: z, control: CGPoint(x: (a.x + z.x) / 2, y: (a.y + z.y) / 2 - 2))
        }
        ctx.setStrokeColor(coat.whiskers.cgColor); ctx.setLineWidth(2); ctx.strokePath()
    }

    // MARK: front legs + paws

    /// Filled tapered column along a quadratic curve; `w0` at the shoulder, `w1` at the wrist.
    private func taper(_ s: CGPoint, _ c: CGPoint, _ p: CGPoint, _ w0: CGFloat, _ w1: CGFloat) -> (CGPath, [(CGPoint, CGVector, CGFloat)]) {
        var l: [CGPoint] = [], r: [CGPoint] = []
        var samples: [(CGPoint, CGVector, CGFloat)] = []
        let n = 16
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n), u = 1 - t
            let pt = CGPoint(x: u * u * s.x + 2 * u * t * c.x + t * t * p.x, y: u * u * s.y + 2 * u * t * c.y + t * t * p.y)
            let d = CGVector(dx: 2 * u * (c.x - s.x) + 2 * t * (p.x - c.x), dy: 2 * u * (c.y - s.y) + 2 * t * (p.y - c.y))
            let m = max(0.001, hypot(d.dx, d.dy))
            let nrm = CGVector(dx: -d.dy / m, dy: d.dx / m)
            let hw = (w0 + (w1 - w0) * t) / 2
            l.append(CGPoint(x: pt.x + nrm.dx * hw, y: pt.y + nrm.dy * hw))
            r.append(CGPoint(x: pt.x - nrm.dx * hw, y: pt.y - nrm.dy * hw))
            samples.append((pt, nrm, hw))
        }
        let path = CGMutablePath()
        path.addLines(between: l + r.reversed())
        path.closeSubpath()
        return (path, samples)
    }

    /// One code path for every reach: a continuous tapered column (50 → 44) with round ends,
    /// the paw drawn on the leg's end, and one crease flush with the body-facing edge.
    private func drawLeg(_ ctx: CGContext, _ b: CatBrain, _ coat: Coat, side: Int) {
        let (s0, bow, wrist) = b.legJoints(side)
        // root the column a little higher so it merges into the chest
        let d = max(dist(s0, wrist), 0.001)
        let s = CGPoint(x: s0.x - (wrist.x - s0.x) / d * 18, y: s0.y - (wrist.y - s0.y) / d * 18)
        let w0: CGFloat = 50, w1: CGFloat = 44
        let (leg, samples) = taper(s, bow, wrist, w0, w1)
        for part in [leg, ellipse(s, w0 / 2, w0 / 2), ellipse(wrist, w1 / 2, w1 / 2)] { fill(ctx, part, coat.body) }

        // crease on the side facing the body: ~4.8 wide near the paw, tapering to nothing toward the shoulder
        let centre = b.deform(CGPoint(x: 560, y: 360))
        let mid = samples[samples.count / 2]
        let towardBody = (centre.x - mid.0.x) * mid.1.dx + (centre.y - mid.0.y) * mid.1.dy
        let sgn: CGFloat = towardBody >= 0 ? 1 : -1
        var a: [CGPoint] = [], z: [CGPoint] = []
        let first = Int(CGFloat(samples.count) * 0.22)
        for (k, (pt, nrm, hw)) in samples.enumerated() where k >= first {
            let u = CGFloat(k - first) / CGFloat(samples.count - 1 - first)   // 0 toward the shoulder, 1 at the paw
            let th = 4.8 * pow(u, 1.2)
            a.append(CGPoint(x: pt.x + nrm.dx * sgn * (hw - th), y: pt.y + nrm.dy * sgn * (hw - th)))
            z.append(CGPoint(x: pt.x + nrm.dx * sgn * hw, y: pt.y + nrm.dy * sgn * hw))
        }
        let crease = CGMutablePath()
        crease.addLines(between: a + z.reversed()); crease.closeSubpath()
        fill(ctx, crease, coat.crease)

        foot(ctx, wrist, 29, 21, coat)
    }

    // MARK: labels

    private static let labelFont: NSFont = {
        let f = NSFont.systemFont(ofSize: 20, weight: .bold)
        if let d = f.fontDescriptor.withDesign(.rounded), let r = NSFont(descriptor: d, size: 20) { return r }
        return f
    }()

    private func drawLabels(_ ctx: CGContext, _ b: CatBrain) {
        for (code, l) in b.visibleLabels() {
            guard let k = KeyMap.byCode[code] else { continue }
            let a = KeyMap.labelAnchor(of: k)
            let attrs: [NSAttributedString.Key: Any] = [.font: Self.labelFont, .foregroundColor: CatPalette.labelInk]
            let str = NSAttributedString(string: l.text, attributes: attrs)
            let ts = str.size()
            var size: CGSize
            switch l.text {
            case "space": size = CGSize(width: 78, height: 34)
            case "⇧": size = CGSize(width: 50, height: 36)
            default: size = l.text.count == 1 ? CGSize(width: 40, height: 40) : CGSize(width: max(40, ts.width + 22), height: 36)
            }
            let r = CGRect(x: a.x - size.width / 2, y: a.y - size.height / 2, width: size.width, height: size.height)
            ctx.saveGState()
            ctx.setAlpha(l.opacity)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            let box = roundRect(r, 9)
            fill(ctx, box, CatPalette.labelFill)
            ctx.addPath(box); ctx.setStrokeColor(CatPalette.labelInk.cgColor); ctx.setLineWidth(3); ctx.strokePath()
            str.draw(at: CGPoint(x: r.midX - ts.width / 2, y: r.midY - ts.height / 2))
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
    }

    // MARK: keyboard

    private func drawKeyboard(_ ctx: CGContext, _ b: CatBrain, _ coat: Coat) {
        ctx.saveGState()
        ctx.translateBy(x: 0, y: b.kbDip)
        let t = KeyMap.caseTop, bo = KeyMap.caseBottom
        let shell = roundedPoly([CGPoint(x: t.x0, y: t.y), CGPoint(x: t.x1, y: t.y),
                                 CGPoint(x: bo.x1, y: bo.y), CGPoint(x: bo.x0, y: bo.y)], 14)
        fill(ctx, shell, CatPalette.kbCase)
        for k in KeyMap.keys {
            let r = KeyMap.rect(of: k)
            let path = roundRect(r, 5)
            let base: NSColor
            switch k.kind { case .alpha: base = CatPalette.keyAlpha; case .mod: base = CatPalette.keyMod; case .accent: base = CatPalette.keyAccent }
            fill(ctx, path, base)
            let tint = b.keyTint(k.code)
            if tint > 0 { fill(ctx, path, coat.iris.withAlphaComponent(tint)) }
        }
        ctx.restoreGState()
    }

    // MARK: mouse prop

    private func drawMouse(_ ctx: CGContext, _ b: CatBrain, _ coat: Coat) {
        let c = b.mouseCenter
        let body = ellipse(c, 38, 35, rot: -0.35)
        fill(ctx, body, CatPalette.mouseFill)
        let down = b.mouseButtonDown
        if down.l || down.r {
            ctx.saveGState(); ctx.addPath(body); ctx.clip()
            ctx.setFillColor(coat.iris.withAlphaComponent(0.45).cgColor)
            if down.r { ctx.fill(CGRect(x: c.x - 40, y: c.y - 40, width: 40, height: 38)) }   // board faces the cat: mirrored
            if down.l { ctx.fill(CGRect(x: c.x, y: c.y - 40, width: 40, height: 38)) }
            ctx.restoreGState()
        }
        ctx.addPath(body); ctx.setStrokeColor(CatPalette.mouseInk.cgColor); ctx.setLineWidth(3); ctx.strokePath()
        // scroll wheel: orange dash above a black dash, slanted
        ctx.setLineCap(.butt)
        ctx.move(to: CGPoint(x: c.x - 3.5, y: c.y - 12)); ctx.addLine(to: CGPoint(x: c.x - 5, y: c.y - 4.5))
        ctx.setStrokeColor(CatPalette.keyAccent.cgColor); ctx.setLineWidth(5.5); ctx.strokePath()
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: c.x - 5.4, y: c.y - 1.5)); ctx.addLine(to: CGPoint(x: c.x - 7.6, y: c.y + 7.5))
        ctx.setStrokeColor(CatPalette.mouseInk.cgColor); ctx.setLineWidth(3.6); ctx.strokePath()
    }

    // MARK: sleep

    private func drawZs(_ ctx: CGContext, _ b: CatBrain) {
        for i in 0..<3 {
            let ph = CGFloat((b.time * 0.28 + Double(i) / 3).truncatingRemainder(dividingBy: 1))
            let p = CGPoint(x: b.headPos.x + 110 + ph * 50, y: b.headPos.y - 90 - ph * 80)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 24 + ph * 14, weight: .bold),
                .foregroundColor: CatPalette.zColor.withAlphaComponent(0.85 * sin(ph * .pi)),
            ]
            NSAttributedString(string: "z", attributes: attrs).draw(at: p)
        }
    }
}
