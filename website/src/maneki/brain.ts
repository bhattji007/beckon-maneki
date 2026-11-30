// Port of app/Sources/Beckon/Cat/CatBrain.swift. All behaviour; coordinates are the
// 1060 × 1114 design space, y down. "L" / "R" = the paw on the VIEWER's left / right.
import * as KeyMap from './keymap';
import type { Pt } from './keymap';
import type { Coat } from './coats';

export type Mood = 'awake' | 'daydream' | 'sleep';

interface Vec { dx: number; dy: number }

export const dist = (a: Pt, b: Pt) => Math.hypot(a.x - b.x, a.y - b.y);
export const clamp = (v: number, lo: number, hi: number) => Math.min(Math.max(v, lo), hi);
export const lerpP = (a: Pt, b: Pt, t: number): Pt => ({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t });
const approachP = (p: Pt, t: Pt, dt: number, tau: number): Pt => lerpP(p, t, 1 - Math.exp(-dt / tau));
const approach = (x: number, t: number, dt: number, tau: number) => x + (t - x) * (1 - Math.exp(-dt / tau));
const easeInOut = (t: number) => t * t * (3 - 2 * t);
const clampLength = (v: Vec, m: number): Vec => {
  const l = Math.hypot(v.dx, v.dy);
  return l > m ? { dx: v.dx / l * m, dy: v.dy / l * m } : v;
};
const P = (x: number, y: number): Pt => ({ x, y });

/** Fixed rig measurements, all in the 1060 × 1114 design space, upright SIT pose. */
export const Rig = {
  headSit: P(548, 160), // head centre
  neckLocal: P(2, 90), // rotation pivot, head-local
  eyeLocal: [P(-71, -7), P(10, 8)], // viewer-left, viewer-right
  torsoTopY: 200, torsoBottomY: 512,
  shoulderSit: [P(522, 330), P(598, 330)],
  bone: 86,
  legLength: 200,
  stretch: 1.15,
  mouseRest: P(318, 546),
  mouseGrip: { dx: 4, dy: -26 },
  tailBase: P(672, 426),
  /** Rest direction (radians, y down) and length of the three tail segments. */
  tailSegs: [[-0.08, 58], [-1.02, 62], [-0.30, 46]] as [number, number][],
};

interface PoseParams {
  torsoDX: number; crouch: number;
  headDX: number; headDY: number;
  headRot: number; // degrees, spec convention (y-up, + = counter-clockwise)
  restL: Pt; restR: Pt;
}
const pose = (o: Partial<PoseParams> = {}): PoseParams => ({
  torsoDX: 0, crouch: 0, headDX: 0, headDY: 0, headRot: 0, restL: P(522, 500), restR: P(598, 500), ...o,
});
function mixPoses(ps: PoseParams[], w: number[]): PoseParams {
  const o = pose({ restL: P(0, 0), restR: P(0, 0) });
  ps.forEach((p, i) => {
    const k = w[i];
    o.torsoDX += p.torsoDX * k; o.crouch += p.crouch * k;
    o.headDX += p.headDX * k; o.headDY += p.headDY * k; o.headRot += p.headRot * k;
    o.restL.x += p.restL.x * k; o.restL.y += p.restL.y * k;
    o.restR.x += p.restR.x * k; o.restR.y += p.restR.y * k;
  });
  return o;
}

const PoseId = { sit: 0, mouse: 1, type: 2 } as const;
type PoseId = (typeof PoseId)[keyof typeof PoseId];

type PawState = 'rest' | 'reach' | 'down' | 'hover' | 'lower' | 'mouse';

/** One front paw. */
export class Paw {
  state: PawState = 'rest';
  from = P(0, 0); to = P(0, 0);
  t = 0; arc = 70;
  key: number | null = null;
  contactAt = -9;
  hoverSince = -9;
  hoverTarget = P(0, 0);
  lowerFrom = P(0, 0);
  constructor(public readonly side: number, public pos: Pt) {}
  get busy() { return this.state === 'reach' || this.state === 'down'; }
}

/** One kitten behind Maneki. `peek` 0 = hidden (ear tips only), 1 = head out; values above 1 lean further out. */
export interface KittenPose {
  id: string;
  slot: number;
  coat: Coat;
  peek: number;
  waving: boolean;
  happy: boolean;
  label: string | null;
  animating: boolean;
}

interface Hold { downAt: number; seen: number; raw: number }
export interface Label { text: string; opacity: number; startAt: number; releaseAt: number | null; order: number }

const POSES: PoseParams[] = [
  pose(), // SIT
  pose({ torsoDX: -100, crouch: 18, headDX: 12, headDY: 12, headRot: -6, restL: P(505, 500), restR: P(596, 500) }), // MOUSE
  pose({ torsoDX: 12, crouch: 45, headDX: 10, headDY: 0, headRot: 0, restL: P(526, 500), restR: P(596, 500) }), // TYPE
];
const BLEND_TIME = [1.2, 0.8, 0.35];

export class CatBrain {
  static readonly reachDur = 0.11;
  static readonly hoverHeight = 90;

  daydreamAfter = 25;
  sleepAfter = 60;
  privacyMode = false;
  /** Web port: freeze the tail and blinks (prefers-reduced-motion). */
  still = false;

  /** Raise the right paw and wave (maneki-neko). */
  beckoning = false;
  /** Eyes squeezed shut, content. */
  contentUntil = -9;
  kittens: KittenPose[] = [];

  time = 0;
  cursor = P(560, 600);
  idleSeconds = 0;
  patting = false;

  mood: Mood = 'awake';
  private forcedMood: Mood | null = null;
  private forcedUntil = 0;
  private lastInputTime = 0;

  // keys
  /** Asks whether a physical key is still down (raw key code). Null falls back to a timeout. */
  isKeyPhysicallyDown: ((code: number) => boolean) | null = null;
  private held = new Map<number, Hold>();
  private contactAt = new Map<number, number>();
  private upAt = new Map<number, number>();
  private labels = new Map<number, Label>();
  private pendingText = new Map<number, string>();
  private labelOrder = 0;
  lastKeyTime = -9;
  private lastKeyPos = P(604, 558);
  private lastUsed = [-9, -9];
  private demoQueue: [number, number, boolean][] = [];
  kbDip = 0;

  readonly paws = [new Paw(0, P(522, 500)), new Paw(1, P(598, 500))];
  get pawL() { return this.paws[0]; }
  get pawR() { return this.paws[1]; }

  // mouse
  private mouseButtons = new Set<number>();
  private lastMouseMove = -9;
  private lastSignificant: Pt | null = null;
  private cursorVel: Vec = { dx: 0, dy: 0 };
  mouseOffset: Vec = { dx: 0, dy: 0 };
  get mouseButtonDown() { return { l: this.mouseButtons.has(0), r: this.mouseButtons.has(1) }; }
  get mouseCenter(): Pt { return P(Rig.mouseRest.x + this.mouseOffset.dx, Rig.mouseRest.y + this.mouseOffset.dy); }

  // pose blend: critically damped spring per weight
  private w = [1, 0, 0];
  private wv = [0, 0, 0];
  poseTarget: PoseId = PoseId.sit as PoseId;
  labelOpacity(code: number) { return this.labels.get(code)?.opacity ?? 0; }
  get poseWeights() { return this.w; }

  pose: PoseParams = pose();
  private reachLean: Vec = { dx: 0, dy: 0 };

  // look-at
  gaze = P(560, 600);
  headPos = { ...Rig.headSit };
  headRot = 0; // radians, + = clockwise on screen
  pupilOffset: Vec[] = [{ dx: 0, dy: 0 }, { dx: 0, dy: 0 }];

  // blink
  private blinkT = -1;
  private nextBlink = 2.5;
  eyeScaleY = 1;
  get eyesClosed() { return this.mood === 'sleep' || this.patting || this.time < this.contentUntil; }

  // tail
  tailPoints: Pt[] = [];

  // music (no microphone on the web; kept so the physics stays identical)
  private musicLevel = 0;
  private lastBeatAt = -9;
  music = 0;
  private bob = 0;
  private bobV = 0;
  private sway = 0;
  private swaySide = 1;

  setMusicLevel(l: number) { this.musicLevel = l; }
  beat(strength: number) {
    this.lastBeatAt = this.time;
    this.bobV += 300 * strength;
    this.swaySide = -this.swaySide;
  }

  get isActive(): boolean {
    return this.time - this.lastInputTime < 2.5 || this.patting || this.beckoning || this.time < this.contentUntil
      || this.kittens.some((k) => k.animating) || this.music > 0.05 || this.held.size > 0 || this.labels.size > 0 || this.blinkT >= 0
      || this.paws.some((p) => p.state !== 'rest') || this.w[this.poseTarget] < 0.995;
  }

  // MARK: torso deformation (shared with the renderer)

  /** Maps a point drawn in the SIT pose onto the current, leaning / crouching torso. */
  deform = (p: Pt): Pt => {
    const s = clamp((Rig.torsoBottomY - p.y) / (Rig.torsoBottomY - Rig.torsoTopY), 0, 1);
    const sl = clamp((Rig.torsoBottomY - p.y) / (Rig.torsoBottomY - Rig.shoulderSit[0].y), 0, 1);
    return P(p.x + this.pose.torsoDX * s + this.reachLean.dx * sl,
      p.y + (this.pose.crouch + this.bob * 0.45) * s + this.reachLean.dy * sl);
  };
  shoulder(side: number) { return this.deform(Rig.shoulderSit[side]); }

  /** Head transform: translate(headPos) · translate(neck) · rotate(headRot) · translate(-neck). */
  applyHeadTransform(ctx: CanvasRenderingContext2D) {
    const n = Rig.neckLocal;
    ctx.translate(this.headPos.x + n.x, this.headPos.y + n.y);
    ctx.rotate(this.headRot);
    ctx.translate(-n.x, -n.y);
  }
  /** A design point mapped into head-local coordinates (headTransform.inverted()). */
  toHeadLocal(p: Pt): Pt {
    const n = Rig.neckLocal;
    const x = p.x - this.headPos.x - n.x, y = p.y - this.headPos.y - n.y;
    const c = Math.cos(-this.headRot), s = Math.sin(-this.headRot);
    return P(x * c - y * s + n.x, x * s + y * c + n.y);
  }

  // MARK: keys

  /** Key tint 0…1: starts on the paw's contact frame, held while down, fades 350 ms after. */
  keyTint(code: number): number {
    const c = this.contactAt.get(code);
    if (c === undefined) return 0;
    const h = this.held.get(code);
    if (h && h.downAt <= c) return 1;
    const t0 = Math.max(this.upAt.get(code) ?? c, c);
    return clamp(1 - (this.time - t0) / 0.35, 0, 1);
  }

  /** Labels oldest first, so the most recently pressed draws on top. */
  visibleLabels(): { code: number; label: Label }[] {
    return [...this.labels.entries()].filter(([, l]) => l.opacity > 0)
      .sort((a, b) => a[1].order - b[1].order).map(([code, label]) => ({ code, label }));
  }

  /** `label: false` taps a key without the floating key-name bubble. */
  key(code: number, down: boolean, label = true) {
    this.noteInput();
    const k = KeyMap.keyFor(code);
    if (!k) return;
    const shown = k.code;
    if (down) {
      const h = this.held.get(shown);
      if (h) { h.seen = this.time; return; } // already down (auto-repeat): no retrigger
      this.held.set(shown, { downAt: this.time, seen: this.time, raw: code });
      this.pendingText.set(shown, !label ? '' : this.privacyMode ? (KeyMap.leftHand.has(code) ? 'L' : 'R') : (KeyMap.labels.get(code) ?? '•'));
      this.lastKeyTime = this.time;
      this.lastKeyPos = KeyMap.center(k);
      this.assignPaw(code, shown, this.lastKeyPos);
    } else {
      if (!this.held.delete(shown)) return;
      this.keyReleased(shown);
    }
  }

  private keyReleased(shown: number) {
    this.upAt.set(shown, this.time);
    const l = this.labels.get(shown);
    if (l) l.releaseAt = Math.max(this.time, l.startAt + 0.17);
  }

  private isHeld(k: number | null) { return k !== null && this.held.has(k); }

  private assignPaw(code: number, shown: number, target: Pt) {
    const { pawL, pawR } = this;
    const mousing = pawL.state === 'mouse' && this.time - this.lastMouseMove < 0.5;
    let paw: Paw;
    if (mousing) paw = pawR;
    else if (code === 49) { // space: both paws rise, a free one presses
      paw = pawR.busy && !pawL.busy ? pawL : pawR;
      const other = this.paws[1 - paw.side];
      if (!other.busy && other.state !== 'mouse') {
        other.state = 'hover'; other.hoverSince = this.time;
        other.hoverTarget = P(other.pos.x, other.pos.y - 60);
      }
    } else {
      paw = KeyMap.leftHand.has(code) ? pawR : pawL; // board is mirrored
    }
    // A paw already pressing a held key stays on it; the other paw takes this key.
    if (paw.state === 'down' && paw.key !== null && this.held.has(paw.key) && paw.key !== shown) {
      const other = this.paws[1 - paw.side];
      if (!(other.state === 'down' && this.isHeld(other.key)) && !(other === pawL && mousing)) paw = other;
    }
    // A press still in flight gets its contact now, so no key goes without feedback.
    if (paw.state === 'reach' && paw.key !== null && paw.key !== shown) this.contact(paw.key);
    this.lastUsed[paw.side] = this.time;
    paw.from = { ...paw.pos };
    paw.to = { ...target };
    paw.t = 0;
    paw.key = shown;
    paw.arc = clamp(70 - Math.max(0, target.y - paw.pos.y - 46), 20, 70);
    paw.state = 'reach';
  }

  /** The paw touched the key: tint, dip and (1–2 frames later) the label. */
  private contact(code: number) {
    this.contactAt.set(code, this.time);
    this.kbDip = 3.5;
    this.labelOrder += 1;
    const start = this.time + 0.025;
    const text = this.pendingText.get(code) ?? this.labels.get(code)?.text ?? '•';
    if (text === '') return;
    const release = this.held.has(code) ? null : start + 0.17;
    this.labels.set(code, { text, opacity: this.labels.get(code)?.opacity ?? 0, startAt: start, releaseAt: release, order: this.labelOrder });
  }

  releaseModifiers() {
    for (const c of [...this.held.keys()]) {
      if (KeyMap.modifierCodes.has(c)) { this.held.delete(c); this.keyReleased(c); }
    }
  }

  /** Web port: release every held key (window blur). */
  releaseAll() {
    for (const c of [...this.held.keys()]) { this.held.delete(c); this.keyReleased(c); }
    this.mouseButtons.clear();
  }

  // MARK: mouse

  /** `d` is the cursor motion this tick in design units. */
  mouseMoved(d: Vec, dt: number) {
    const s = Math.max(dt, 0.001);
    const a = 1 - Math.exp(-s / 0.06);
    this.cursorVel.dx += (d.dx / s - this.cursorVel.dx) * a;
    this.cursorVel.dy += (d.dy / s - this.cursorVel.dy) * a;
    if (!this.lastSignificant) { this.lastSignificant = { ...this.cursor }; return; }
    if (dist(this.cursor, this.lastSignificant) > 4) {
      this.lastSignificant = { ...this.cursor };
      this.mouseActivity(true);
    }
  }

  private mouseActivity(weak: boolean) {
    this.noteInput(weak);
    this.lastMouseMove = this.time;
    const holdingKey = this.pawL.state === 'down' && this.isHeld(this.pawL.key);
    if (!holdingKey && this.pawL.state !== 'reach') this.pawL.state = 'mouse';
  }

  mouseButton(b: number, down: boolean) {
    if (down) this.mouseButtons.add(b); else this.mouseButtons.delete(b);
    this.mouseActivity(false);
  }

  scrolled(_dy: number) { this.mouseActivity(false); }

  private noteInput(weak = false) {
    this.lastInputTime = this.time;
    if (weak && this.forcedMood !== null) return;
    if (this.mood === 'sleep') this.mood = 'awake';
    this.forcedMood = null;
  }

  force(m: Mood, seconds: number) { this.forcedMood = m; this.forcedUntil = this.time + seconds; this.mood = m; }

  demoReach() {
    this.demoQueue = [];
    const codes = [0, 37, 12, 41, 6, 56, 49, 1, 38, 14];
    let t = this.time + 0.3;
    for (const c of codes) {
      this.demoQueue.push([t, c, true], [t + 0.3, c, false]);
      t += 0.55;
    }
  }

  // MARK: frame update

  update(realDt: number) {
    let remaining = Math.min(realDt, 0.25);
    while (remaining > 0) {
      const h = Math.min(remaining, 1 / 120);
      this.time += h;
      this.physics(h);
      remaining -= h;
    }
  }

  private physics(dt: number) {
    const time = this.time;
    while (this.demoQueue.length && this.demoQueue[0][0] <= time) {
      const f = this.demoQueue.shift()!;
      this.key(f[1], f[2]);
    }
    // Safety release only for keys that are physically up (a missed key-up); auto-repeat never matters.
    for (const [c, h] of [...this.held.entries()]) {
      if (!(time - h.downAt > 0.5)) continue;
      let up: boolean;
      const q = this.isKeyPhysicallyDown;
      if (q) up = !q(h.raw) && time - h.seen > 0.5;
      else up = time - h.seen > (KeyMap.modifierCodes.has(c) ? 30 : 2.5);
      if (up) { this.held.delete(c); this.keyReleased(c); }
    }

    // --- mood
    if (this.forcedMood !== null && time < this.forcedUntil) this.mood = this.forcedMood;
    else {
      this.forcedMood = null;
      const idle = Math.min(this.idleSeconds, time - this.lastInputTime);
      if (this.patting || this.beckoning || this.held.size > 0 || this.music > 0.3) this.mood = 'awake';
      else if (idle > this.sleepAfter) this.mood = 'sleep';
      else if (idle > this.daydreamAfter) this.mood = this.mood === 'sleep' ? 'sleep' : 'daydream';
      else this.mood = 'awake';
    }

    const { pawL } = this;
    // --- mouse paw leaves ~1.4 s after the pointer goes still
    if (pawL.state === 'mouse' && time - this.lastMouseMove > 1.4 && this.mouseButtons.size === 0) {
      if (time - this.lastKeyTime < 1.0) {
        pawL.state = 'hover'; pawL.hoverSince = time;
        pawL.hoverTarget = P(this.pose.restL.x + 6, this.pose.restL.y - CatBrain.hoverHeight);
      } else pawL.state = 'rest';
    }

    // --- pose target and blend
    const typing = time - this.lastKeyTime < 1.4 || this.paws.some((p) => p.busy || p.state === 'hover');
    this.poseTarget = pawL.state === 'mouse' ? PoseId.mouse : (typing ? PoseId.type : PoseId.sit);
    const omega = 4.7 / BLEND_TIME[this.poseTarget];
    for (let i = 0; i < 3; i++) {
      const target = i === this.poseTarget ? 1 : 0;
      this.wv[i] += (omega * omega * (target - this.w[i]) - 2 * omega * this.wv[i]) * dt;
      this.w[i] = clamp(this.w[i] + this.wv[i] * dt, 0, 1);
    }
    const sum = Math.max(this.w[0] + this.w[1] + this.w[2], 0.001);
    this.pose = mixPoses(POSES, this.w.map((x) => x / sum));

    // --- far keys: lean the upper body just enough for the leg to reach.
    const leanT: Vec = { dx: 0, dy: 0 };
    for (const p of this.paws) {
      if (!p.busy) continue;
      const R = this.maxReach(p.side) - 4;
      const s0 = P(Rig.shoulderSit[p.side].x + this.pose.torsoDX * 0.583, Rig.shoulderSit[p.side].y + this.pose.crouch * 0.583);
      if (!(dist(s0, p.to) > R)) continue;
      let vy = p.to.y - s0.y, dy = 0;
      if (Math.abs(vy) > 0.9 * R) { dy = clamp(vy - 0.9 * R, 0, 60); vy -= dy; }
      const hx = Math.sqrt(Math.max(0, R * R - vy * vy));
      const gapX = p.to.x - s0.x;
      const dx = Math.abs(gapX) > hx ? (gapX - (gapX > 0 ? hx : -hx)) : 0;
      leanT.dx += dx; leanT.dy = Math.max(leanT.dy, dy);
    }
    leanT.dx = clamp(leanT.dx, -190, 190);
    // A paw on the mouse never gets dragged off it.
    if (pawL.state === 'mouse') {
      const mc = this.mouseCenter;
      const g = P(mc.x + Rig.mouseGrip.dx, mc.y + Rig.mouseGrip.dy);
      const R = Rig.legLength * Rig.stretch - 6;
      const s0 = P(Rig.shoulderSit[0].x + this.pose.torsoDX * 0.583, Rig.shoulderSit[0].y + this.pose.crouch * 0.583);
      const vy = g.y - (s0.y + leanT.dy);
      const hx = Math.sqrt(Math.max(0, R * R - vy * vy));
      leanT.dx = clamp(leanT.dx, g.x - hx - s0.x, g.x + hx - s0.x);
    }
    this.reachLean.dx = approach(this.reachLean.dx, leanT.dx, dt, 0.035);
    this.reachLean.dy = approach(this.reachLean.dy, leanT.dy, dt, 0.035);

    // --- paws
    for (const p of this.paws) {
      this.updatePaw(p, dt);
      const sh = this.shoulder(p.side), d = dist(sh, p.pos), m = this.maxReach(p.side);
      if (d > m) p.pos = P(sh.x + (p.pos.x - sh.x) / d * m, sh.y + (p.pos.y - sh.y) / d * m);
    }
    this.kbDip *= Math.exp(-dt / 0.025);

    // --- music
    const playing = this.musicLevel > 0.006 && time - this.lastBeatAt < 2.5;
    this.music = approach(this.music, playing ? 1 : 0, dt, playing ? 0.4 : 0.8);
    this.bobV += (-260 * this.bob - 2 * 0.45 * Math.sqrt(260) * this.bobV) * dt;
    this.bob += this.bobV * dt;
    this.sway = approach(this.sway, this.music * this.swaySide * 3.5, dt, 0.12);

    // --- look-at
    const bothPaws = time - this.lastUsed[0] < 1 && time - this.lastUsed[1] < 1;
    let target = (this.poseTarget === PoseId.type && bothPaws) ? this.lastKeyPos : this.cursor;
    if (this.mood === 'daydream') target = P(this.headPos.x + 40, this.headPos.y - 400);
    this.gaze = approachP(this.gaze, target, dt, 0.15);

    const base = P(Rig.headSit.x + this.pose.torsoDX + this.reachLean.dx + this.pose.headDX,
      Rig.headSit.y + this.pose.crouch + this.reachLean.dy + this.pose.headDY + this.bob + (this.mood === 'sleep' ? 14 : 0));
    const gx = this.gaze.x - base.x, gy = this.gaze.y - base.y;
    const lookDeg = clamp(-0.013 * gx - 0.012 * gy, -10, 10);
    const off = clampLength({ dx: 0.02 * gx, dy: 0.03 * gy }, 12);
    this.headPos = P(base.x + off.dx, base.y + off.dy);
    const rotDeg = this.mood === 'sleep' ? 4 : -(this.pose.headRot + lookDeg) + this.sway;
    this.headRot = rotDeg * Math.PI / 180;

    // pupils: toward the gaze, up to 10, computed in head space
    const gl = this.toHeadLocal(this.gaze);
    for (let i = 0; i < 2; i++) {
      const e = Rig.eyeLocal[i];
      const v = { dx: gl.x - e.x, dy: gl.y - e.y };
      const m = Math.max(Math.hypot(v.dx, v.dy), 0.001);
      const s = Math.min(10, m * 0.03);
      this.pupilOffset[i] = { dx: v.dx / m * s, dy: v.dy / m * s };
    }

    // --- blink: scaleY 1 → 0.08 (75 ms) → 0.08 (140 ms) → 1 (240 ms), every 2.5–5.5 s
    if (this.still) { this.blinkT = -1; this.nextBlink = time + 2.5; }
    if (this.blinkT < 0 && time > this.nextBlink) {
      this.blinkT = 0; this.nextBlink = time + 2.5 + Math.random() * 3;
    }
    this.eyeScaleY = 1;
    if (this.blinkT >= 0) {
      this.blinkT += dt;
      const t = this.blinkT;
      if (t < 0.075) { const u = t / 0.075; this.eyeScaleY = 1 - 0.92 * u * u; }
      else if (t < 0.14) this.eyeScaleY = 0.08;
      else if (t < 0.24) { const u = (t - 0.14) / 0.10; this.eyeScaleY = 0.08 + 0.92 * (1 - (1 - u) * (1 - u)); }
      else this.blinkT = -1;
    }

    // --- tail: 5.7 s sway + ~1 Hz ripple over three joints; always running (frozen when `still`)
    const tt = this.still ? 0 : time;
    const amps = [2, 3, 4].map((a) => a * (1 + 1.6 * this.music) * Math.PI / 180);
    let p = this.deform(Rig.tailBase);
    let ang = 0;
    this.tailPoints = [p];
    Rig.tailSegs.forEach((seg, k) => {
      const ph = 2 * Math.PI * 0.175 * (tt - 0.15 * k) + 0.5;
      const rel = seg[0] - (k === 0 ? 0 : Rig.tailSegs[k - 1][0]);
      ang += rel + amps[k] * Math.sin(ph) + 0.25 * amps[k] * Math.sin(2 * Math.PI * 0.99 * tt);
      p = P(p.x + Math.cos(ang) * seg[1], p.y + Math.sin(ang) * seg[1]);
      this.tailPoints.push(p);
    });

    // --- mouse prop: pushed by cursor velocity, springs back (tau 0.2 s)
    const tx = clamp(this.cursorVel.dx * 0.04, -27, 11);
    const ty = clamp(this.cursorVel.dy * 0.04, -9, 9);
    this.mouseOffset.dx = approach(this.mouseOffset.dx, tx, dt, 0.2);
    this.mouseOffset.dy = approach(this.mouseOffset.dy, ty, dt, 0.2);

    // --- labels: fade in 170 ms (from 1–2 frames after contact), out 450 ms
    for (const [c, n] of [...this.labels.entries()]) {
      const down = time >= n.startAt && (n.releaseAt === null || time < n.releaseAt);
      if (down) n.opacity = Math.min(1, n.opacity + dt / 0.17);
      else if (time >= n.startAt) n.opacity = Math.max(0, n.opacity - dt / 0.45);
      if (n.releaseAt !== null && time >= n.releaseAt && n.opacity <= 0) this.labels.delete(c);
    }
    for (const [c, v] of [...this.upAt.entries()]) if (!(time - v < 1)) this.upAt.delete(c);
    for (const [c, v] of [...this.contactAt.entries()]) {
      if (!(this.held.has(c) || this.keyTint(c) > 0 || time - v < 0.5)) this.contactAt.delete(c);
    }
  }

  private restTarget(p: Paw) { return p.side === 0 ? this.pose.restL : this.pose.restR; }

  private updatePaw(p: Paw, dt: number) {
    const time = this.time;
    switch (p.state) {
      case 'reach': {
        p.t += dt / CatBrain.reachDur;
        const u = Math.min(p.t, 1);
        const base = lerpP(p.from, p.to, easeInOut(u));
        const lift = p.arc * Math.sin(Math.PI * Math.pow(u, 0.7)); // apex ~40 ms in
        p.pos = P(base.x, base.y - lift);
        // contact only once the paw is really on the key (the lean may need a few more ms)
        const sh = this.shoulder(p.side);
        const onKey = dist(sh, p.to) <= this.maxReach(p.side) + 6;
        if (p.t >= 1 && (onKey || p.t >= 1.6)) {
          p.state = 'down'; p.pos = { ...p.to }; p.contactAt = time;
          if (p.key !== null) this.contact(p.key);
        }
        break;
      }
      case 'down': {
        p.pos = { ...p.to };
        const stillHeld = this.isHeld(p.key);
        if (!stillHeld && time - p.contactAt > 0.05) {
          p.state = 'hover'; p.hoverSince = time;
          p.hoverTarget = P(p.to.x, p.to.y - CatBrain.hoverHeight);
        }
        break;
      }
      case 'hover':
        p.pos = approachP(p.pos, p.hoverTarget, dt, 0.08);
        if (time - p.hoverSince > 0.8) { p.state = 'lower'; p.lowerFrom = { ...p.pos }; p.t = 0; }
        break;
      case 'lower':
        p.t += dt / 0.25;
        p.pos = lerpP(p.lowerFrom, this.restTarget(p), easeInOut(Math.min(p.t, 1)));
        if (p.t >= 1) p.state = 'rest';
        break;
      case 'rest':
        if (this.beckoning && p.side === 1) {
          // Maneki-neko wave: paw up beside the face, curling down toward the viewer and back, ~1.4 Hz.
          const sh = this.shoulder(1);
          const w = Math.sin(time * 2 * Math.PI * 1.4);
          p.pos = approachP(p.pos, P(sh.x + 40 + 6 * w, sh.y - 100 + 30 * w), dt, 0.06);
        } else {
          p.pos = approachP(p.pos, this.restTarget(p), dt, 0.12);
        }
        break;
      case 'mouse': {
        const mc = this.mouseCenter;
        const g = P(mc.x + Rig.mouseGrip.dx, mc.y + Rig.mouseGrip.dy);
        p.pos = approachP(p.pos, g, dt, 0.08);
        break;
      }
    }
  }

  /** How far a paw can reach. While the other paw holds the mouse the reaching leg stretches much further. */
  maxReach(side: number) {
    return this.paws[1 - side].state === 'mouse' ? 390 : Rig.legLength * Rig.stretch;
  }

  /** Leg from shoulder to paw. Returns (shoulder, bow control point, wrist). */
  legJoints(side: number): [Pt, Pt, Pt] {
    const s = this.shoulder(side);
    let wrist = this.paws[side].pos;
    let d = Math.max(dist(s, wrist), 0.001);
    const m = this.maxReach(side);
    if (d > m) { wrist = P(s.x + (wrist.x - s.x) / d * m, s.y + (wrist.y - s.y) / d * m); d = m; }
    const dir = { dx: (wrist.x - s.x) / d, dy: (wrist.y - s.y) / d };
    const h = Math.sqrt(Math.max(0, Rig.bone * Rig.bone - (d / 2) * (d / 2)));
    const out = side === 0 ? -1 : 1; // bows away from the body centre
    let nx = -dir.dy, ny = dir.dx;
    if (nx * out < 0) { nx = -nx; ny = -ny; }
    const mid = P((s.x + wrist.x) / 2 + nx * h, (s.y + wrist.y) / 2 + ny * h);
    return [s, mid, wrist];
  }
}
