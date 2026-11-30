// Port of app/Sources/Beckon/Cat/KeyMap.swift, plus a KeyboardEvent.code -> macOS virtual key code table.

export interface Pt { x: number; y: number }
export interface Rect { x: number; y: number; w: number; h: number }

export type KeyKind = 'alpha' | 'mod' | 'accent';

/** A key in PHYSICAL layout units (row 0 = number row ... row 4 = space row, x from the physical left). */
export interface MiniKey {
  code: number; // macOS virtual key code
  row: number;
  x: number; // left edge, units
  w: number; // width, units
  kind: KeyKind;
}

/**
 * 60 % board rotated 180° so it faces the cat (spec 2.4). All geometry is in the
 * 1060 × 1114 design space. Space-bar row on top (nearest the cat), number row at the
 * bottom, Enter on the viewer's left, Esc bottom-right.
 */
export const pitch = 30.6;
/** Design x of the physical left edge of the board (A centre = 767). */
export const x0 = 835.85;

export const rowY = [595, 572, 558, 543, 530];
/** Key face bands (top, bottom). */
export const rowBand: [number, number][] = [[579.5, 608], [565, 579.5], [550.5, 565], [536.5, 550.5], [523.5, 536.5]];
export const labelY = [485, 461, 449, 437, 422];
export const rowShift = [3, 3.4, 0, -1.7, 0];

/** Case: trapezoid, wider at the bottom. */
export const caseTop = { x0: 372, x1: 845, y: 520 };
export const caseBottom = { x0: 361, x1: 858, y: 631 };

export const keys: MiniKey[] = (() => {
  const out: MiniKey[] = [];
  const row = (r: number, items: [number, number, KeyKind][]) => {
    let x = 0;
    for (const [code, w, kind] of items) { out.push({ code, row: r, x, w, kind }); x += w; }
  };
  const a: KeyKind = 'alpha', m: KeyKind = 'mod', o: KeyKind = 'accent';
  const alphas = (cs: number[]) => cs.map((c): [number, number, KeyKind] => [c, 1, a]);
  row(0, [[53, 1, o], ...alphas([18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24]), [51, 2, m]]);
  row(1, [[48, 1.5, m], ...alphas([12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30]), [42, 1.5, m]]);
  row(2, [[57, 1.75, m], ...alphas([0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39]), [36, 2.25, o]]);
  row(3, [[56, 2.25, m], ...alphas([6, 7, 8, 9, 11, 45, 46, 43, 47, 44]), [60, 2.75, m]]);
  // space bar spans design x 500–712; three mods each side
  const left = (x0 - 712) / pitch, sp = (712 - 500) / pitch, right = 15 - left - sp;
  row(4, [[59, left / 3, m], [58, left / 3, m], [55, left / 3, m], [49, sp, a],
    [54, right / 3, m], [61, right / 3, m], [124, right / 3, m]]);
  return out;
})();

/** Codes that light up an existing key. */
export const aliases: Map<number, number> = (() => {
  const a = new Map<number, number>([
    [50, 53], // ` -> esc
    [123, 124], [125, 124], [126, 124], // arrows -> the arrow key
    [117, 51], [115, 51], [119, 51], // fwd delete / home / end -> backspace
    [116, 42], [121, 42], // page up/down -> \
    [62, 61], // right ctrl -> right opt
    [76, 36], // keypad enter -> return
    [63, 59], [179, 59], // fn / globe -> ctrl
  ]);
  const fkeys = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111];
  const numRow = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24];
  fkeys.forEach((f, i) => a.set(f, numRow[i]));
  return a;
})();

export const byCode: Map<number, MiniKey> = (() => {
  const m = new Map<number, MiniKey>();
  for (const k of keys) if (!m.has(k.code)) m.set(k.code, k);
  return m;
})();

export function keyFor(code: number): MiniKey | undefined {
  const k = byCode.get(code);
  if (k) return k;
  const al = aliases.get(code);
  return al === undefined ? undefined : byCode.get(al);
}

/** Measured centres that override the layout. */
const measuredX = new Map<number, number>([[56, 798], [49, 604]]);

/** Key centre: where the paw lands, the tint sits and the label is centred. */
export function center(k: MiniKey): Pt {
  const x = measuredX.get(k.code) ?? (x0 - (k.x + k.w / 2) * pitch + rowShift[k.row]);
  return { x, y: rowY[k.row] };
}

/** Key face rect (drawn). */
export function rect(k: MiniKey): Rect {
  const w = k.w * pitch, band = rowBand[k.row];
  const cx = k.code === 49 ? 606 : center(k).x;
  return { x: cx - w / 2 - 0.2, y: band[0] - 0.2, w: w + 0.4, h: band[1] - band[0] + 0.4 };
}

export function labelAnchor(k: MiniKey): Pt { return { x: center(k).x, y: labelY[k.row] }; }

/** Touch-typing hand for each key (board is mirrored: these are pressed by the viewer-right paw). */
export const leftHand = new Set<number>([
  50, 18, 19, 20, 21, 23,
  48, 12, 13, 14, 15, 17,
  57, 0, 1, 2, 3, 5,
  56, 6, 7, 8, 9, 11,
  63, 59, 58, 55, 179,
  53, 122, 120, 99, 118, 96, 97,
]);
export const modifierCodes = new Set<number>([56, 60, 59, 62, 58, 61, 55, 54, 63, 179]);

/** Label shown in the floating keycap (US layout names). */
export const labels: Map<number, string> = (() => {
  const d: Record<number, string> = {
    0: 'A', 11: 'B', 8: 'C', 2: 'D', 14: 'E', 3: 'F', 5: 'G', 4: 'H', 34: 'I', 38: 'J', 40: 'K', 37: 'L', 46: 'M', 45: 'N', 31: 'O', 35: 'P',
    12: 'Q', 15: 'R', 1: 'S', 17: 'T', 32: 'U', 9: 'V', 13: 'W', 7: 'X', 16: 'Y', 6: 'Z',
    18: '1', 19: '2', 20: '3', 21: '4', 23: '5', 22: '6', 26: '7', 28: '8', 25: '9', 29: '0',
    50: '`', 27: '-', 24: '=', 33: '[', 30: ']', 42: '\\', 41: ';', 39: "'", 43: ',', 47: '.', 44: '/',
    51: '⌫', 117: '⌦', 36: '↩', 76: '↩', 48: '⇥', 57: '⇪', 56: '⇧', 60: '⇧', 59: '⌃', 62: '⌃', 58: '⌥', 61: '⌥', 55: '⌘', 54: '⌘',
    63: 'fn', 179: '🌐', 49: 'space', 53: 'esc', 123: '←', 124: '→', 125: '↓', 126: '↑',
    115: 'home', 119: 'end', 116: 'pg↑', 121: 'pg↓',
  };
  const m = new Map<number, string>(Object.entries(d).map(([k, v]) => [Number(k), v]));
  [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].forEach((c, i) => m.set(c, `F${i + 1}`));
  return m;
})();

/**
 * KeyboardEvent.code -> macOS virtual key code (Carbon kVK_* values, ANSI layout).
 * Covers letters, digits, punctuation, modifiers, editing / navigation keys, arrows,
 * F1–F20 and the keypad. Codes without a mini-keyboard key are still passed through
 * (the brain ignores them like the app does).
 */
export const codeToMac: Record<string, number> = {
  KeyA: 0, KeyS: 1, KeyD: 2, KeyF: 3, KeyH: 4, KeyG: 5, KeyZ: 6, KeyX: 7, KeyC: 8, KeyV: 9,
  IntlBackslash: 10, KeyB: 11, KeyQ: 12, KeyW: 13, KeyE: 14, KeyR: 15, KeyY: 16, KeyT: 17,
  Digit1: 18, Digit2: 19, Digit3: 20, Digit4: 21, Digit6: 22, Digit5: 23, Equal: 24, Digit9: 25,
  Digit7: 26, Minus: 27, Digit8: 28, Digit0: 29, BracketRight: 30, KeyO: 31, KeyU: 32,
  BracketLeft: 33, KeyI: 34, KeyP: 35, Enter: 36, KeyL: 37, KeyJ: 38, Quote: 39, KeyK: 40,
  Semicolon: 41, Backslash: 42, Comma: 43, Slash: 44, KeyN: 45, KeyM: 46, Period: 47,
  Tab: 48, Space: 49, Backquote: 50, Backspace: 51, Escape: 53,
  MetaRight: 54, MetaLeft: 55, OSRight: 54, OSLeft: 55,
  ShiftLeft: 56, CapsLock: 57, AltLeft: 58, ControlLeft: 59, ShiftRight: 60, AltRight: 61,
  ControlRight: 62, Fn: 63, FnLock: 63,
  F17: 64, NumpadDecimal: 65, NumpadMultiply: 67, NumpadAdd: 69, NumLock: 71, NumpadClear: 71,
  AudioVolumeUp: 72, AudioVolumeDown: 73, AudioVolumeMute: 74, VolumeUp: 72, VolumeDown: 73, VolumeMute: 74,
  NumpadDivide: 75, NumpadEnter: 76, NumpadSubtract: 78, F18: 79, F19: 80, NumpadEqual: 81,
  Numpad0: 82, Numpad1: 83, Numpad2: 84, Numpad3: 85, Numpad4: 86, Numpad5: 87, Numpad6: 88, Numpad7: 89,
  F20: 90, Numpad8: 91, Numpad9: 92, IntlYen: 93, IntlRo: 94, NumpadComma: 95,
  F5: 96, F6: 97, F7: 98, F3: 99, F8: 100, F9: 101, Lang2: 102, F11: 103, Lang1: 104,
  F13: 105, F16: 106, F14: 107, F10: 109, ContextMenu: 110, F12: 111, F15: 113,
  Help: 114, Insert: 114, Home: 115, PageUp: 116, Delete: 117, F4: 118, End: 119, F2: 120,
  PageDown: 121, F1: 122, ArrowLeft: 123, ArrowRight: 124, ArrowDown: 125, ArrowUp: 126,
};
