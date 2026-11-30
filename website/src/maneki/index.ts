// Maneki for the web: a port of the Beckon desktop cat (CatBrain + Renderer + PetView) to Canvas2D.
import { CatBrain, Rig, type KittenPose } from './brain';
import { Renderer, viewport } from './renderer';
import { COATS, coatById, type Coat } from './coats';
import { codeToMac, modifierCodes } from './keymap';

export interface ManekiOptions {
  coat?: string;
  kittens?: boolean;
  reducedMotion?: boolean;
  listenKeys?: boolean; // default true
  /** Draw a die-cut sticker contour (white border + ink edge + soft lift shadow) around the cat, in CSS px.
   *  Drawn inside the canvas from tinted copies of the frame: far cheaper than stacked CSS drop-shadow filters,
   *  which re-filter the whole canvas every frame. The canvas keeps a margin so the contour is never clipped. */
  sticker?: { border: number; edge: number; shadow?: number } | false;
}
export interface KittenSpec { id: string; coat: string; peek: number; waving: boolean; happy: boolean; label?: string | null; slot: number }

export interface ManekiHandle {
  setCoat(id: string): void;
  setBeckoning(on: boolean): void; // raises right paw and waves (maneki-neko)
  setContent(seconds: number): void; // happy squint
  setKittens(k: KittenSpec[]): void; // caller animates peek; you just draw
  key(code: number, down: boolean): void; // mac virtual keycode
  pat(on: boolean): void;
  coats(): { id: string; name: string; body: string }[];
  destroy(): void;
}

export { COATS, coatById } from './coats';
export { codeToMac } from './keymap';

/** Elements whose keystrokes belong to the visitor, not the cat. */
function isEditable(t: EventTarget | null): boolean {
  const el = t as HTMLElement | null;
  if (!el || typeof el.closest !== 'function') return false;
  if (el.isContentEditable) return true;
  return !!el.closest('input, textarea, select, [contenteditable]:not([contenteditable="false"])');
}

export function mountManeki(canvas: HTMLCanvasElement, opts: ManekiOptions = {}): ManekiHandle {
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('maneki: no 2d context');
  const brain = new CatBrain();
  const renderer = new Renderer();
  let coat: Coat = coatById(opts.coat ?? 'tuxedo');
  const kittensOn = opts.kittens ?? true;
  const listenKeys = opts.listenKeys ?? true;
  const reduced = opts.reducedMotion ?? (typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches);
  brain.still = reduced;

  if (!canvas.style.aspectRatio) canvas.style.aspectRatio = `${viewport.w} / ${viewport.h}`;

  let rectCache: DOMRect | null = null;
  // ---- sizing (devicePixelRatio aware; the page owns the CSS size)
  const fitBacking = () => {
    const dpr = window.devicePixelRatio || 1;
    const w = Math.max(1, Math.round(canvas.clientWidth * dpr));
    const h = Math.max(1, Math.round(canvas.clientHeight * dpr));
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; return true; }
    return false;
  };
  const ro = new ResizeObserver(() => { rectCache = null; if (fitBacking()) draw(); });
  ro.observe(canvas);
  fitBacking();

  // ---- input state
  let pointer: { x: number; y: number } | null = null; // client coords of the cursor, anywhere in the window
  let lastPointer: { x: number; y: number } | null = null;
  let lastActivity = performance.now();
  const down = new Set<number>(); // mac codes physically down (for isKeyPhysicallyDown)
  brain.isKeyPhysicallyDown = (c) => down.has(c);
  let patPointer = false, patApi = false;
  const syncPat = () => { brain.patting = patPointer || patApi; };

  const stk = opts.sticker || null;
  /** Margin (CSS px) kept free around the scene for the sticker contour and its shadow. */
  const PAD = stk ? stk.border + stk.edge + 2 : 0;
  const PAD_BOTTOM = stk ? PAD + (stk.shadow ?? 0) : 0;
  /** PetView.scale: CSS pixels per design unit. */
  const scale = (r: DOMRect) => Math.max(1, r.width - 2 * PAD) / viewport.w;
  // The canvas rect changes on scroll and resize; read it at most once per frame, only when it may have moved.
  const invalidateRect = () => { rectCache = null; };
  window.addEventListener('scroll', invalidateRect, { passive: true, capture: true });
  window.addEventListener('resize', invalidateRect, { passive: true });
  const rect = () => (rectCache ??= canvas.getBoundingClientRect());
  const toDesign = (cx: number, cy: number, r = rect()) => {
    const s = scale(r);
    return { x: (cx - r.left - PAD) / s + viewport.x, y: (cy - r.top - PAD) / s + viewport.y };
  };
  const isOnHead = (p0: { x: number; y: number }) => {
    const p = brain.toHeadLocal(p0);
    const dx = p.x / 110, dy = p.y / 95;
    return dx * dx + dy * dy <= 1;
  };

  const onPointerMove = (e: PointerEvent) => {
    pointer = { x: e.clientX, y: e.clientY };
    lastActivity = performance.now();
    wake();
  };
  const buttonOf = (e: PointerEvent) => (e.button === 0 ? 0 : e.button === 2 ? 1 : 2);
  const onPointerDown = (e: PointerEvent) => {
    pointer = { x: e.clientX, y: e.clientY };
    lastActivity = performance.now();
    if (e.pointerType === 'mouse') brain.mouseButton(buttonOf(e), true);
    wake();
  };
  const onPointerUp = (e: PointerEvent) => {
    if (e.pointerType === 'mouse') brain.mouseButton(buttonOf(e), false);
    if (patPointer) { patPointer = false; syncPat(); canvas.style.cursor = ''; }
    wake();
  };
  const onWheel = (e: WheelEvent) => { lastActivity = performance.now(); brain.scrolled(e.deltaY); wake(); };

  // pats: pointer events on the canvas only
  const onCanvasDown = (e: PointerEvent) => {
    if (e.button !== 0) return;
    const p = toDesign(e.clientX, e.clientY);
    if (isOnHead(p)) {
      patPointer = true; syncPat();
      canvas.style.cursor = 'grabbing';
      try { canvas.setPointerCapture(e.pointerId); } catch { /* ignore */ }
      e.preventDefault();
    }
  };
  const onCanvasMove = (e: PointerEvent) => {
    if (patPointer) return;
    canvas.style.cursor = isOnHead(toDesign(e.clientX, e.clientY)) ? 'grab' : '';
  };
  const onCanvasLeave = () => { if (!patPointer) canvas.style.cursor = ''; };

  // keys
  const press = (code: number, isDown: boolean) => {
    if (isDown) down.add(code); else down.delete(code);
    brain.key(code, isDown);
    lastActivity = performance.now();
    wake(true);
  };
  const onKeyDown = (e: KeyboardEvent) => {
    const code = codeToMac[e.code];
    if (code === undefined) return;
    if (code === 57) { capsTap(); return; }
    if (down.has(code) || e.repeat) { down.add(code); return; } // auto-repeat is not a new press
    if (isEditable(e.target)) return;
    press(code, true);
  };
  const onKeyUp = (e: KeyboardEvent) => {
    const code = codeToMac[e.code];
    if (code === undefined) return;
    if (code === 57) { capsTap(); return; }
    if (down.has(code)) press(code, false);
    // macOS browsers swallow key-ups of keys pressed while ⌘ is held
    if (code === 55 || code === 54) for (const c of [...down]) if (!modifierCodes.has(c)) press(c, false);
    if (!e.shiftKey && !e.ctrlKey && !e.altKey && !e.metaKey) {
      for (const c of [...down]) if (modifierCodes.has(c)) down.delete(c);
      brain.releaseModifiers();
    }
  };
  // caps lock: a tap each time it's pressed (the OS reports it as a toggle)
  let capsTimer: number | undefined;
  const capsTap = () => {
    brain.key(57, true);
    lastActivity = performance.now();
    window.clearTimeout(capsTimer);
    capsTimer = window.setTimeout(() => { brain.key(57, false); }, 150);
    wake(true);
  };
  const releaseAll = () => { down.clear(); brain.releaseAll(); if (patPointer) { patPointer = false; syncPat(); } };
  const onBlur = () => releaseAll();

  window.addEventListener('pointermove', onPointerMove, { passive: true });
  window.addEventListener('pointerdown', onPointerDown, { passive: true });
  window.addEventListener('pointerup', onPointerUp, { passive: true });
  window.addEventListener('pointercancel', onPointerUp, { passive: true });
  window.addEventListener('wheel', onWheel, { passive: true });
  window.addEventListener('blur', onBlur);
  canvas.addEventListener('pointerdown', onCanvasDown);
  canvas.addEventListener('pointermove', onCanvasMove);
  canvas.addEventListener('pointerleave', onCanvasLeave);
  if (listenKeys) {
    window.addEventListener('keydown', onKeyDown);
    window.addEventListener('keyup', onKeyUp);
  }

  // ---- loop (PetView.tick)
  let raf = 0, timer: number | undefined;
  let lastTick = performance.now();
  let sinceDraw = 0;
  let onScreen = true;
  let destroyed = false;
  const kittenPeek = new Map<string, number>();

  // offscreen buffers for the sticker contour: the scene, and the scene tinted white / ink, and a tiny blurred shadow
  const mk = () => document.createElement('canvas');
  const sceneC = stk ? mk() : null, whiteC = stk ? mk() : null, inkC = stk ? mk() : null, shadowC = stk ? mk() : null;
  const size = (c: HTMLCanvasElement, w: number, h: number) => { if (c.width !== w || c.height !== h) { c.width = w; c.height = h; } };
  const tint = (dst: HTMLCanvasElement, src: HTMLCanvasElement, color: string) => {
    const g = dst.getContext('2d')!;
    g.globalCompositeOperation = 'copy'; g.drawImage(src, 0, 0);
    g.globalCompositeOperation = 'source-in'; g.fillStyle = color; g.fillRect(0, 0, dst.width, dst.height);
    g.globalCompositeOperation = 'source-over';
  };
  const DIRS = Array.from({ length: 12 }, (_, i) => [Math.cos((i * Math.PI) / 6), Math.sin((i * Math.PI) / 6)]);

  function draw() {
    fitBacking();
    const W = canvas.width, H = canvas.height;
    const dpr = W / Math.max(1, canvas.clientWidth);
    const pad = PAD * dpr;
    const sx = (W - 2 * pad) / viewport.w; // backing pixels per design unit
    const target = stk ? sceneC!.getContext('2d')! : ctx!;
    if (stk) size(sceneC!, W, H);
    target.setTransform(1, 0, 0, 1, 0, 0);
    target.clearRect(0, 0, W, H);
    target.setTransform(sx, 0, 0, sx, pad - viewport.x * sx, pad - viewport.y * sx);
    renderer.draw(target, brain, coat);
    if (!stk) return;

    size(whiteC!, W, H); size(inkC!, W, H);
    tint(whiteC!, sceneC!, '#ffffff');
    tint(inkC!, sceneC!, '#1a1a1a');
    const m = ctx!;
    m.setTransform(1, 0, 0, 1, 0, 0);
    m.clearRect(0, 0, W, H);
    if (stk.shadow) {
      // a soft lift shadow: the ink silhouette shrunk 10x and scaled back up is already blurred
      const sw = Math.max(1, Math.round(W / 10)), sh = Math.max(1, Math.round(H / 10));
      size(shadowC!, sw, sh);
      const sg = shadowC!.getContext('2d')!;
      sg.clearRect(0, 0, sw, sh); sg.imageSmoothingQuality = 'high'; sg.drawImage(inkC!, 0, 0, sw, sh);
      m.globalAlpha = 0.3; m.imageSmoothingQuality = 'high';
      m.drawImage(shadowC!, 0, stk.shadow * dpr, W, H);
      m.globalAlpha = 1;
    }
    const re = (stk.border + stk.edge) * dpr, rw = stk.border * dpr;
    for (const [dx, dy] of DIRS) m.drawImage(inkC!, dx * re, dy * re);
    for (const [dx, dy] of DIRS) m.drawImage(whiteC!, dx * rw, dy * rw);
    m.drawImage(sceneC!, 0, 0);
  }

  function step(now: number): boolean {
    const dt = Math.max(0, (now - lastTick) / 1000);
    lastTick = now;
    const r = rect();
    const s = scale(r);
    // The cursor is tracked everywhere in the window, not only over the canvas.
    let d = { dx: 0, dy: 0 };
    if (pointer) {
      if (lastPointer) d = { dx: (pointer.x - lastPointer.x) / s, dy: (pointer.y - lastPointer.y) / s };
      lastPointer = { ...pointer };
      brain.cursor = toDesign(pointer.x, pointer.y, r);
    }
    brain.mouseMoved(d, dt);
    brain.idleSeconds = (now - lastActivity) / 1000;
    brain.update(dt);
    sinceDraw += dt;
    return d.dx !== 0 || d.dy !== 0;
  }

  const running = () => !destroyed && onScreen && document.visibilityState !== 'hidden';

  function frame(now: number) {
    raf = 0;
    if (!running()) return;
    const moving = step(now);
    // 60 fps while anything is moving, 30 fps when calm (15 asleep)
    const interval = brain.isActive || moving ? 0 : brain.mood === 'sleep' ? 1 / 15 : 1 / 30;
    if (sinceDraw + 0.002 >= interval) { sinceDraw = 0; draw(); }
    raf = requestAnimationFrame(frame);
  }

  function calmFrame() {
    timer = undefined;
    if (!running()) return;
    step(performance.now());
    draw();
    timer = window.setTimeout(calmFrame, 500);
  }

  let nudge: number | undefined;
  function wake(keyEvent = false) {
    if (!running()) return;
    if (reduced) {
      if (timer === undefined) { lastTick = performance.now(); calmFrame(); }
      // still follow keys: show the press shortly after it lands
      if (keyEvent && nudge === undefined) {
        nudge = window.setTimeout(() => { nudge = undefined; if (running()) { step(performance.now()); draw(); } }, 150);
      }
      return;
    }
    if (!raf) { lastTick = performance.now(); raf = requestAnimationFrame(frame); }
  }
  function sleep() {
    if (raf) cancelAnimationFrame(raf);
    raf = 0;
    if (timer !== undefined) window.clearTimeout(timer);
    timer = undefined;
  }

  const io = new IntersectionObserver((entries) => {
    onScreen = entries.some((e) => e.isIntersecting);
    if (onScreen) wake(); else sleep();
  });
  io.observe(canvas);
  const onVisibility = () => {
    if (document.visibilityState === 'hidden') { sleep(); releaseAll(); } else wake();
  };
  document.addEventListener('visibilitychange', onVisibility);

  // first frame right away (IntersectionObserver reports asynchronously)
  brain.update(1 / 60);
  draw();
  wake();

  return {
    setCoat(id) { coat = coatById(id); draw(); },
    setBeckoning(on) { brain.beckoning = on; wake(); },
    setContent(seconds) { brain.contentUntil = brain.time + seconds; wake(); },
    setKittens(specs) {
      const list: KittenPose[] = kittensOn ? specs.map((k) => {
        const prev = kittenPeek.get(k.id);
        kittenPeek.set(k.id, k.peek);
        return {
          id: k.id, slot: k.slot, coat: coatById(k.coat), peek: Math.max(0, k.peek),
          waving: k.waving, happy: k.happy, label: k.label ?? null,
          animating: k.waving || prev === undefined || Math.abs(prev - k.peek) > 0.001,
        };
      }) : [];
      const ids = new Set(specs.map((k) => k.id));
      for (const id of [...kittenPeek.keys()]) if (!ids.has(id)) kittenPeek.delete(id);
      brain.kittens = list;
      wake();
    },
    key(code, isDown) { press(code, isDown); },
    pat(on) { patApi = on; syncPat(); wake(); },
    coats() { return COATS.map((c) => ({ id: c.id, name: c.name, body: c.body })); },
    destroy() {
      destroyed = true;
      sleep();
      window.clearTimeout(capsTimer); window.clearTimeout(nudge);
      ro.disconnect(); io.disconnect();
      document.removeEventListener('visibilitychange', onVisibility);
      window.removeEventListener('pointermove', onPointerMove);
      window.removeEventListener('pointerdown', onPointerDown);
      window.removeEventListener('pointerup', onPointerUp);
      window.removeEventListener('pointercancel', onPointerUp);
      window.removeEventListener('wheel', onWheel);
      window.removeEventListener('blur', onBlur);
      window.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('keyup', onKeyUp);
      canvas.removeEventListener('pointerdown', onCanvasDown);
      canvas.removeEventListener('pointermove', onCanvasMove);
      canvas.removeEventListener('pointerleave', onCanvasLeave);
      canvas.style.cursor = '';
    },
  };
}

/** Exposed for hit-testing / layout around the cat (design coordinates). */
export const MANEKI_DESIGN = { width: 1060, height: 1114, viewport, headSit: Rig.headSit };
