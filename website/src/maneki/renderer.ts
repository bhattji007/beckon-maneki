// Port of app/Sources/Beckon/Cat/Renderer.swift. Everything is authored in the 1060 × 1114
// design space (y down); the caller sets a transform that maps the viewport onto the canvas.
// Art style: flat fills, no outlines on the cat; outlines only on the mouse and labels.
import * as KeyMap from './keymap';
import type { Pt, Rect } from './keymap';
import { CatPalette, withAlpha, type Coat } from './coats';
import { CatBrain, Rig, clamp, dist, type KittenPose } from './brain';

type Ctx = CanvasRenderingContext2D;
const P = (x: number, y: number): Pt => ({ x, y });

export const viewport: Rect = { x: 240, y: 15, w: 630, h: 625 };
/** Window points per design unit at size "1.0" in the app. */
export const pointsPerUnit = 0.5;

/** Key labels and "z": SF Rounded in the app. */
export const LABEL_FONT = 'bold 20px ui-rounded, "SF Pro Rounded", system-ui, -apple-system, sans-serif';
const KITTEN_LABEL_FONT = '600 22px system-ui, -apple-system, "Segoe UI", sans-serif';
const zFont = (size: number) => `bold ${size}px ui-rounded, "SF Pro Rounded", system-ui, -apple-system, sans-serif`;

/** (hidden centre, peeking centre, outward tilt) in the SIT pose. Hidden = only ear tips show. */
export const kittenSlots: [Pt, Pt, number][] = [
  [P(616, 322), P(706, 300), 0.28], // behind the right shoulder
  [P(500, 362), P(396, 350), -0.28], // behind the left flank
  [P(600, 142), P(664, 66), 0.22], // over the head, right
  [P(652, 470), P(772, 468), 0.18], // low on the right, under the tail
];
export const kittenScale = 0.38;

const slotOf = (k: KittenPose) => kittenSlots[((k.slot % kittenSlots.length) + kittenSlots.length) % kittenSlots.length];

/** Where a kitten's head is drawn right now (follows Maneki's lean and crouch). */
export function kittenCenter(b: CatBrain, k: KittenPose): Pt {
  const [h, pk] = slotOf(k);
  const base = k.slot === 2 ? P(h.x + b.headPos.x - Rig.headSit.x, h.y + b.headPos.y - Rig.headSit.y) : b.deform(h);
  return P(base.x + (pk.x - h.x) * k.peek, base.y + (pk.y - h.y) * k.peek);
}

// MARK: path helpers (each returns a Path2D, like the CGPath helpers)

function ellipse(c: Pt, rx: number, ry: number, rot = 0): Path2D {
  const p = new Path2D();
  p.ellipse(c.x, c.y, rx, ry, rot, 0, Math.PI * 2);
  return p;
}
function roundRect(r: Rect, rad: number): Path2D {
  const rw = Math.min(rad, r.w / 2), rh = Math.min(rad, r.h / 2), q = Math.min(rw, rh);
  const p = new Path2D();
  const x0 = r.x, y0 = r.y, x1 = r.x + r.w, y1 = r.y + r.h;
  p.moveTo(x0 + q, y0);
  p.arcTo(x1, y0, x1, y1, q);
  p.arcTo(x1, y1, x0, y1, q);
  p.arcTo(x0, y1, x0, y0, q);
  p.arcTo(x0, y0, x1, y0, q);
  p.closePath();
  return p;
}
/** Closed polygon with every corner rounded. */
function roundedPoly(pts: Pt[], r: number): Path2D {
  const p = new Path2D();
  const n = pts.length;
  p.moveTo((pts[n - 1].x + pts[0].x) / 2, (pts[n - 1].y + pts[0].y) / 2);
  for (let i = 0; i < n; i++) {
    const a = pts[i], b = pts[(i + 1) % n];
    p.arcTo(a.x, a.y, b.x, b.y, r);
  }
  p.closePath();
  return p;
}
/** Smooth open curve through points (quadratic midpoint spline). */
function smoothCurve(pts: Pt[]): Path2D {
  const p = new Path2D();
  if (pts.length < 2) return p;
  p.moveTo(pts[0].x, pts[0].y);
  if (pts.length === 2) { p.lineTo(pts[1].x, pts[1].y); return p; }
  for (let i = 1; i < pts.length - 1; i++) {
    const mid = P((pts[i].x + pts[i + 1].x) / 2, (pts[i].y + pts[i + 1].y) / 2);
    const to = i === pts.length - 2 ? pts[i + 1] : mid;
    p.quadraticCurveTo(pts[i].x, pts[i].y, to.x, to.y);
  }
  return p;
}
function polygon(pts: Pt[]): Path2D {
  const p = new Path2D();
  pts.forEach((q, i) => (i === 0 ? p.moveTo(q.x, q.y) : p.lineTo(q.x, q.y)));
  p.closePath();
  return p;
}
function fill(ctx: Ctx, path: Path2D, color: string) { ctx.fillStyle = color; ctx.fill(path); }

/** Paw / foot: plain oval with a thin crescent of the darker tone along its bottom edge. */
function foot(ctx: Ctx, c: Pt, rx: number, ry: number, coat: Coat) {
  const o = ellipse(c, rx, ry);
  ctx.save();
  ctx.clip(o);
  fill(ctx, o, coat.footShadow);
  fill(ctx, ellipse(P(c.x, c.y - 4), rx + 1, ry), coat.paws);
  ctx.restore();
}

/** NSAttributedString.size(): advance width and line height (ascent + descent). */
function textSize(ctx: Ctx, text: string) {
  const m = ctx.measureText(text);
  const asc = m.fontBoundingBoxAscent ?? m.actualBoundingBoxAscent;
  const desc = m.fontBoundingBoxDescent ?? m.actualBoundingBoxDescent;
  return { w: m.width, h: asc + desc, asc };
}
/** NSAttributedString.draw(at:) in a flipped context: `top` is the top of the line box. */
function drawText(ctx: Ctx, text: string, x: number, top: number) {
  const s = textSize(ctx, text);
  ctx.textBaseline = 'alphabetic';
  ctx.textAlign = 'left';
  ctx.fillText(text, x, top + s.asc);
}

function headPath(): Path2D {
  const p = new Path2D();
  p.moveTo(0, -92);
  p.bezierCurveTo(50, -93, 90, -66, 100, -30);
  p.bezierCurveTo(110, 5, 110, 35, 96, 58);
  p.bezierCurveTo(78, 88, 40, 95, 0, 95);
  p.bezierCurveTo(-40, 95, -78, 88, -96, 58);
  p.bezierCurveTo(-110, 35, -110, 5, -100, -30);
  p.bezierCurveTo(-90, -66, -50, -93, 0, -92);
  p.closePath();
  return p;
}
const HEAD = headPath();

/** (outer base, tip, inner base) for each ear; the viewer-left ear sits higher (three-quarter turn). */
const ears: [Pt, Pt, Pt][] = [
  [P(-110, -26), P(-72, -128), P(-34, -86)],
  [P(112, -10), P(90, -112), P(42, -78)],
];

export class Renderer {
  /** Offscreen layer for the key labels (CGContext transparency layer). */
  private layer: HTMLCanvasElement | OffscreenCanvas | null = null;

  draw(ctx: Ctx, b: CatBrain, coat: Coat) {
    ctx.lineJoin = 'round';
    ctx.lineCap = 'round';
    for (const k of b.kittens) this.drawKitten(ctx, b, k);
    this.drawTail(ctx, b, coat);
    this.drawTorso(ctx, b, coat);
    this.drawHead(ctx, b, coat);
    for (const k of b.kittens) this.drawKittenPaws(ctx, b, k);
    this.drawHindFeet(ctx, coat);
    this.drawLabels(ctx, b);
    this.drawKeyboard(ctx, b, coat);
    this.drawMouse(ctx, b, coat);
    this.drawLeg(ctx, b, coat, 0);
    this.drawLeg(ctx, b, coat, 1);
    if (b.mood === 'sleep') this.drawZs(ctx, b);
    for (const k of b.kittens) if (k.label != null && k.peek > 0.55) this.drawKittenLabel(ctx, b, k);
  }

  // MARK: kittens

  private drawEars(ctx: Ctx, coat: Coat) {
    for (const [o, t, i] of ears) {
      fill(ctx, roundedPoly([o, t, i], 12), coat.body);
      if (coat.earInner) {
        // smaller triangle, shifted toward the outer edge so a thick rim shows on the inner side
        const c = P((o.x + t.x + i.x) / 3, (o.y + t.y + i.y) / 3);
        const sh = { dx: (o.x - i.x) * 0.12, dy: (o.y - i.y) * 0.12 };
        const s = (q: Pt) => P(c.x + (q.x - c.x) * 0.55 + sh.dx, c.y + (q.y - c.y) * 0.55 + sh.dy - 6);
        fill(ctx, roundedPoly([s(o), s(t), s(i)], 6), coat.earInner);
      }
    }
  }

  private drawHeadMarkings(ctx: Ctx, coat: Coat) {
    ctx.save(); ctx.clip(HEAD);
    for (const m of coat.markings) {
      switch (m.kind) {
        case 'headPatchLeft': fill(ctx, ellipse(P(-82, -10), 62, 100, 0.15), m.color); break;
        case 'headPatchRight': fill(ctx, ellipse(P(62, -58), 58, 44, -0.3), m.color); break;
        case 'foreheadMarks':
          fill(ctx, ellipse(P(-50, -50), 5.5, 10, -0.35), m.color);
          fill(ctx, ellipse(P(-31, -56), 6, 13), m.color);
          fill(ctx, ellipse(P(-12, -50), 5.5, 10, 0.35), m.color);
          break;
        default: break;
      }
    }
    ctx.restore();
  }

  /** A kitten is a small Maneki, with two front paws hooked over her back. */
  private drawKitten(ctx: Ctx, b: CatBrain, k: KittenPose) {
    const c = kittenCenter(b, k);
    const outward = slotOf(k)[2];
    const tilt = outward * Math.min(k.peek, 1.2);
    const coat = k.coat;
    ctx.save();
    ctx.translate(c.x, c.y); ctx.rotate(tilt); ctx.scale(kittenScale, kittenScale);
    ctx.scale(1.04, 0.94); // a kitten's head is rounder
    this.drawEars(ctx, coat);
    fill(ctx, HEAD, coat.body);
    this.drawHeadMarkings(ctx, coat);
    // eyes: tilted irises with upright pupils, a touch bigger; content arcs when happy
    const blink = !k.happy && ((b.time + k.slot * 1.3) % 4.2) < 0.12;
    Rig.eyeLocal.forEach((e, i) => {
      const tiltE = (i === 0 ? 15 : -15) * Math.PI / 180;
      const irisColor = i === 0 ? (coat.leftIris ?? coat.iris) : coat.iris;
      ctx.save();
      ctx.translate(e.x, e.y); ctx.rotate(tiltE);
      if (k.happy || blink) {
        ctx.beginPath();
        ctx.moveTo(-26, -1); ctx.quadraticCurveTo(0, 11, 26, -1);
        ctx.strokeStyle = irisColor; ctx.lineWidth = 7; ctx.stroke();
      } else {
        const iris = ellipse(P(0, 0), 29, 35);
        fill(ctx, iris, irisColor);
        ctx.clip(iris);
        ctx.rotate(-tiltE);
        const look = { dx: clamp((b.cursor.x - c.x) * 0.03, -11, 11), dy: clamp((b.cursor.y - c.y) * 0.03, -11, 11) };
        fill(ctx, ellipse(P(look.dx, look.dy), 12, 20), CatPalette.pupil);
      }
      ctx.restore();
    });
    this.drawWhiskers(ctx, coat);
    ctx.restore();
  }

  /** Front paws hooked over Maneki's back: drawn after her body. One waves while asking. */
  private drawKittenPaws(ctx: Ctx, b: CatBrain, k: KittenPose) {
    const c = kittenCenter(b, k);
    const outward = slotOf(k)[2];
    const coat = k.coat;
    ctx.save();
    ctx.translate(c.x, c.y); ctx.scale(kittenScale, kittenScale);
    const side = outward >= 0 ? -1 : 1; // toward Maneki
    const reveal = clamp(k.peek, 0, 1);
    if (reveal > 0.45) {
      ctx.globalAlpha = clamp((reveal - 0.45) / 0.25, 0, 1);
      const overHead = k.slot === 2;
      foot(ctx, P(side * (overHead ? 46 : 96), overHead ? 112 : 70), 40, 28, coat);
      if (k.waving) {
        const w = Math.sin(b.time * 2 * Math.PI * 1.5);
        foot(ctx, P(-side * 128, 6 + 38 * w), 40, 32, coat);
      } else {
        foot(ctx, P(side * (overHead ? -46 : 90), overHead ? 112 : 128), 40, 28, coat);
      }
    }
    ctx.restore();
  }

  private drawKittenLabel(ctx: Ctx, b: CatBrain, k: KittenPose) {
    const text = k.label;
    if (text == null) return;
    const c = kittenCenter(b, k);
    ctx.save();
    ctx.font = KITTEN_LABEL_FONT;
    const ts = textSize(ctx, text);
    // Beside the kitten, on the side away from Maneki, so it never covers her face.
    const outward = slotOf(k)[2] >= 0;
    const w = ts.w + 24, h = ts.h + 10;
    const vp = viewport;
    let r: Rect = { x: c.x + (outward ? 30 : -30) - w / 2, y: c.y - 66 - h, w, h };
    if (r.y < vp.y + 4) r = { x: outward ? c.x + 52 : c.x - 52 - w, y: c.y - 30 - h / 2, w, h };
    r.x = Math.min(Math.max(r.x, vp.x + 4), vp.x + vp.w - w - 4);
    r.y = Math.max(r.y, vp.y + 4);
    ctx.globalAlpha = clamp((k.peek - 0.55) / 0.3, 0, 1);
    const box = roundRect(r, r.h / 2);
    fill(ctx, box, CatPalette.labelFill);
    ctx.strokeStyle = CatPalette.labelInk; ctx.lineWidth = 2.5; ctx.stroke(box);
    ctx.fillStyle = CatPalette.labelInk;
    drawText(ctx, text, r.x + r.w / 2 - ts.w / 2, r.y + r.h / 2 - ts.h / 2);
    ctx.restore();
  }

  // MARK: tail

  private drawTail(ctx: Ctx, b: CatBrain, coat: Coat) {
    ctx.strokeStyle = coat.tail; ctx.lineWidth = 28;
    ctx.stroke(smoothCurve(b.tailPoints));
  }

  // MARK: torso

  torsoPath(b: CatBrain): Path2D {
    const D = b.deform;
    const p = new Path2D();
    const m = (x: number, y: number) => { const q = D(P(x, y)); p.moveTo(q.x, q.y); };
    const l = (x: number, y: number) => { const q = D(P(x, y)); p.lineTo(q.x, q.y); };
    const cv = (x: number, y: number, c1x: number, c1y: number, c2x: number, c2y: number) => {
      const a = D(P(c1x, c1y)), bb = D(P(c2x, c2y)), e = D(P(x, y));
      p.bezierCurveTo(a.x, a.y, bb.x, bb.y, e.x, e.y);
    };
    m(563, 196);
    cv(652, 290, 615, 196, 645, 240);
    cv(690, 445, 660, 345, 692, 395);
    cv(640, 508, 688, 492, 668, 508);
    l(486, 508);
    cv(436, 445, 458, 508, 434, 492);
    cv(474, 290, 434, 395, 466, 345);
    cv(563, 196, 481, 240, 511, 196);
    p.closePath();
    return p;
  }

  private drawTorso(ctx: Ctx, b: CatBrain, coat: Coat) {
    const path = this.torsoPath(b);
    fill(ctx, path, coat.body);
    if (coat.markings.length === 0) return;
    const D = b.deform;
    ctx.save(); ctx.clip(path);
    for (const m of coat.markings) {
      switch (m.kind) {
        case 'flankStripes': {
          ctx.strokeStyle = m.color; ctx.lineWidth = 6;
          const left: [Pt, Pt, Pt][] = [
            [P(438, 300), P(462, 304), P(482, 322)],
            [P(432, 342), P(458, 344), P(480, 360)],
            [P(432, 386), P(456, 386), P(476, 398)],
            [P(436, 428), P(456, 428), P(472, 436)],
          ];
          ctx.beginPath();
          for (const [a, k, z] of left) {
            for (const mirror of [false, true]) {
              const f = (q: Pt) => (mirror ? D(P(1126 - q.x, q.y)) : D(q));
              const fa = f(a), fk = f(k), fz = f(z);
              ctx.moveTo(fa.x, fa.y); ctx.quadraticCurveTo(fk.x, fk.y, fz.x, fz.y);
            }
          }
          ctx.stroke();
          break;
        }
        case 'flankPatch':
          fill(ctx, ellipse(D(P(668, 392)), 50, 64, 0.2), m.color);
          break;
        default: break;
      }
    }
    ctx.restore();
  }

  private drawHindFeet(ctx: Ctx, coat: Coat) {
    for (const c of [P(478, 500), P(648, 500)]) foot(ctx, c, 22.5, 15, coat);
  }

  // MARK: head (head-local coords: origin = head centre)

  private drawHead(ctx: Ctx, b: CatBrain, coat: Coat) {
    ctx.save();
    b.applyHeadTransform(ctx);
    this.drawEars(ctx, coat);
    fill(ctx, HEAD, coat.body);
    this.drawHeadMarkings(ctx, coat);
    for (let i = 0; i < 2; i++) this.drawEye(ctx, b, coat, i);
    this.drawWhiskers(ctx, coat);
    ctx.restore();
  }

  private drawEye(ctx: Ctx, b: CatBrain, coat: Coat, i: number) {
    const e = Rig.eyeLocal[i];
    const tilt = (i === 0 ? 15 : -15) * Math.PI / 180; // tops lean toward each other
    const sy = b.eyesClosed ? 0 : b.eyeScaleY;
    const irisColor = i === 0 ? (coat.leftIris ?? coat.iris) : coat.iris;
    ctx.save();
    ctx.translate(e.x, e.y); ctx.rotate(tilt);
    if (sy < 0.15) {
      // closed: a thin downward-curving arc in the iris colour
      ctx.beginPath();
      ctx.moveTo(-23, -1); ctx.quadraticCurveTo(0, 9, 23, -1);
      ctx.strokeStyle = irisColor; ctx.lineWidth = 4; ctx.stroke();
    } else {
      ctx.scale(1, sy);
      const iris = ellipse(P(0, 0), 25, 31);
      fill(ctx, iris, irisColor);
      ctx.clip(iris);
      ctx.rotate(-tilt); // pupils stay upright
      const o = b.pupilOffset[i];
      fill(ctx, ellipse(P(o.dx, o.dy), 9, 16), CatPalette.pupil);
    }
    ctx.restore();
  }

  private drawWhiskers(ctx: Ctx, coat: Coat) {
    const strokes: [Pt, Pt][] = [
      [P(-84, 36), P(-128, 30)],
      [P(-84, 44), P(-127, 47)],
      [P(-85, 52), P(-123, 64)],
      [P(16, 52), P(54, 56)],
      [P(16, 58), P(51, 71)],
      [P(15, 64), P(45, 86)],
    ];
    ctx.beginPath();
    for (const [a, z] of strokes) {
      ctx.moveTo(a.x, a.y);
      ctx.quadraticCurveTo((a.x + z.x) / 2, (a.y + z.y) / 2 - 2, z.x, z.y);
    }
    ctx.strokeStyle = coat.whiskers; ctx.lineWidth = 2; ctx.stroke();
  }

  // MARK: front legs + paws

  /** Filled tapered column along a quadratic curve; `w0` at the shoulder, `w1` at the wrist. */
  private taper(s: Pt, c: Pt, p: Pt, w0: number, w1: number): [Path2D, [Pt, { dx: number; dy: number }, number][]] {
    const l: Pt[] = [], r: Pt[] = [];
    const samples: [Pt, { dx: number; dy: number }, number][] = [];
    const n = 16;
    for (let i = 0; i <= n; i++) {
      const t = i / n, u = 1 - t;
      const pt = P(u * u * s.x + 2 * u * t * c.x + t * t * p.x, u * u * s.y + 2 * u * t * c.y + t * t * p.y);
      const d = { dx: 2 * u * (c.x - s.x) + 2 * t * (p.x - c.x), dy: 2 * u * (c.y - s.y) + 2 * t * (p.y - c.y) };
      const m = Math.max(0.001, Math.hypot(d.dx, d.dy));
      const nrm = { dx: -d.dy / m, dy: d.dx / m };
      const hw = (w0 + (w1 - w0) * t) / 2;
      l.push(P(pt.x + nrm.dx * hw, pt.y + nrm.dy * hw));
      r.push(P(pt.x - nrm.dx * hw, pt.y - nrm.dy * hw));
      samples.push([pt, nrm, hw]);
    }
    return [polygon([...l, ...r.reverse()]), samples];
  }

  /** A continuous tapered column (50 → 44) with round ends, the paw on its end, and one crease. */
  private drawLeg(ctx: Ctx, b: CatBrain, coat: Coat, side: number) {
    const [s0, bow, wrist] = b.legJoints(side);
    // root the column a little higher so it merges into the chest
    const d = Math.max(dist(s0, wrist), 0.001);
    const s = P(s0.x - (wrist.x - s0.x) / d * 18, s0.y - (wrist.y - s0.y) / d * 18);
    const w0 = 50, w1 = 44;
    const [leg, samples] = this.taper(s, bow, wrist, w0, w1);
    for (const part of [leg, ellipse(s, w0 / 2, w0 / 2), ellipse(wrist, w1 / 2, w1 / 2)]) fill(ctx, part, coat.body);

    // crease on the side facing the body: ~4.8 wide near the paw, tapering to nothing toward the shoulder
    const centre = b.deform(P(560, 360));
    const mid = samples[Math.floor(samples.length / 2)];
    const towardBody = (centre.x - mid[0].x) * mid[1].dx + (centre.y - mid[0].y) * mid[1].dy;
    const sgn = towardBody >= 0 ? 1 : -1;
    const a: Pt[] = [], z: Pt[] = [];
    const first = Math.floor(samples.length * 0.22);
    samples.forEach(([pt, nrm, hw], k) => {
      if (k < first) return;
      const u = (k - first) / (samples.length - 1 - first);
      const th = 4.8 * Math.pow(u, 1.2);
      a.push(P(pt.x + nrm.dx * sgn * (hw - th), pt.y + nrm.dy * sgn * (hw - th)));
      z.push(P(pt.x + nrm.dx * sgn * hw, pt.y + nrm.dy * sgn * hw));
    });
    fill(ctx, polygon([...a, ...z.reverse()]), coat.crease);

    foot(ctx, wrist, 29, 21, coat);
  }

  // MARK: labels

  private layerCtx(ctx: Ctx): Ctx | null {
    const W = ctx.canvas.width, H = ctx.canvas.height;
    if (!this.layer) {
      this.layer = typeof OffscreenCanvas !== 'undefined' ? new OffscreenCanvas(W, H) : Object.assign(document.createElement('canvas'), { width: W, height: H });
    }
    if (this.layer.width !== W || this.layer.height !== H) { this.layer.width = W; this.layer.height = H; }
    const lc = this.layer.getContext('2d') as Ctx | null;
    if (!lc) return null;
    lc.setTransform(1, 0, 0, 1, 0, 0);
    lc.clearRect(0, 0, W, H);
    lc.setTransform(ctx.getTransform());
    lc.lineJoin = 'round'; lc.lineCap = 'round';
    return lc;
  }

  private drawLabel(c: Ctx, text: string, a: Pt) {
    c.font = LABEL_FONT;
    const ts = textSize(c, text);
    let size: { w: number; h: number };
    switch (text) {
      case 'space': size = { w: 78, h: 34 }; break;
      case '⇧': size = { w: 50, h: 36 }; break;
      default: size = [...text].length === 1 ? { w: 40, h: 40 } : { w: Math.max(40, ts.w + 22), h: 36 };
    }
    const r: Rect = { x: a.x - size.w / 2, y: a.y - size.h / 2, w: size.w, h: size.h };
    const box = roundRect(r, 9);
    fill(c, box, CatPalette.labelFill);
    c.strokeStyle = CatPalette.labelInk; c.lineWidth = 3; c.stroke(box);
    c.fillStyle = CatPalette.labelInk;
    drawText(c, text, r.x + r.w / 2 - ts.w / 2, r.y + r.h / 2 - ts.h / 2);
  }

  private drawLabels(ctx: Ctx, b: CatBrain) {
    for (const { code, label: l } of b.visibleLabels()) {
      const k = KeyMap.byCode.get(code);
      if (!k) continue;
      const a = KeyMap.labelAnchor(k);
      if (l.opacity >= 1) { ctx.save(); this.drawLabel(ctx, l.text, a); ctx.restore(); continue; }
      // transparency layer: the label is composited as one image at its opacity
      const lc = this.layerCtx(ctx);
      if (!lc) continue;
      this.drawLabel(lc, l.text, a);
      ctx.save();
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.globalAlpha = l.opacity;
      ctx.drawImage(this.layer as CanvasImageSource, 0, 0);
      ctx.restore();
    }
  }

  // MARK: keyboard

  private drawKeyboard(ctx: Ctx, b: CatBrain, coat: Coat) {
    ctx.save();
    ctx.translate(0, b.kbDip);
    const t = KeyMap.caseTop, bo = KeyMap.caseBottom;
    const shell = roundedPoly([P(t.x0, t.y), P(t.x1, t.y), P(bo.x1, bo.y), P(bo.x0, bo.y)], 14);
    fill(ctx, shell, CatPalette.kbCase);
    for (const k of KeyMap.keys) {
      const path = roundRect(KeyMap.rect(k), 5);
      const base = k.kind === 'alpha' ? CatPalette.keyAlpha : k.kind === 'mod' ? CatPalette.keyMod : CatPalette.keyAccent;
      fill(ctx, path, base);
      const tint = b.keyTint(k.code);
      if (tint > 0) fill(ctx, path, withAlpha(coat.iris, tint));
    }
    ctx.restore();
  }

  // MARK: mouse prop

  private drawMouse(ctx: Ctx, b: CatBrain, coat: Coat) {
    const c = b.mouseCenter;
    const body = ellipse(c, 38, 35, -0.35);
    fill(ctx, body, CatPalette.mouseFill);
    const down = b.mouseButtonDown;
    if (down.l || down.r) {
      ctx.save(); ctx.clip(body);
      ctx.fillStyle = withAlpha(coat.iris, 0.45);
      if (down.r) ctx.fillRect(c.x - 40, c.y - 40, 40, 38); // board faces the cat: mirrored
      if (down.l) ctx.fillRect(c.x, c.y - 40, 40, 38);
      ctx.restore();
    }
    ctx.strokeStyle = CatPalette.mouseInk; ctx.lineWidth = 3; ctx.stroke(body);
    // scroll wheel: orange dash above a black dash, slanted
    ctx.lineCap = 'butt';
    ctx.beginPath();
    ctx.moveTo(c.x - 3.5, c.y - 12); ctx.lineTo(c.x - 5, c.y - 4.5);
    ctx.strokeStyle = CatPalette.keyAccent; ctx.lineWidth = 5.5; ctx.stroke();
    ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.moveTo(c.x - 5.4, c.y - 1.5); ctx.lineTo(c.x - 7.6, c.y + 7.5);
    ctx.strokeStyle = CatPalette.mouseInk; ctx.lineWidth = 3.6; ctx.stroke();
  }

  // MARK: sleep

  private drawZs(ctx: Ctx, b: CatBrain) {
    for (let i = 0; i < 3; i++) {
      const ph = (b.time * 0.28 + i / 3) % 1;
      const p = P(b.headPos.x + 110 + ph * 50, b.headPos.y - 90 - ph * 80);
      ctx.save();
      ctx.font = zFont(24 + ph * 14);
      ctx.fillStyle = withAlpha(CatPalette.zColor, 0.85 * Math.sin(ph * Math.PI));
      drawText(ctx, 'z', p.x, p.y);
      ctx.restore();
    }
  }
}
