// Port of app/Sources/Beckon/Cat/Coats.swift. Colours are sRGB hex, exactly as in the app.

/** Scene colours that never change with the coat (spec 2.4, 6, 15.5). */
export const CatPalette = {
  kbCase: '#1E1D1E',
  keyAlpha: '#FBFCF3',
  keyMod: '#DEDBC7',
  keyAccent: '#EAA75A',
  labelFill: '#FFFDF0',
  labelInk: '#1A1A1A',
  mouseFill: '#FBFCF3',
  mouseInk: '#161516',
  pupil: '#000000',
  zColor: '#6E6A80',
} as const;

/** One marking layer, drawn clipped to the part it belongs to. */
export type Marking =
  | { kind: 'foreheadMarks'; color: string } // three tilted ovals between the eyes
  | { kind: 'flankStripes'; color: string } // curved strokes on both flanks
  | { kind: 'headPatchLeft'; color: string } // patch over the viewer-left half of the face
  | { kind: 'headPatchRight'; color: string } // patch over the viewer-right side / above the right eye
  | { kind: 'flankPatch'; color: string }; // patch on the viewer-right flank

export interface Coat {
  id: string;
  name: string;
  body: string;
  crease: string; // leg crease lines
  paws: string; // front paws + hind feet
  footShadow: string; // crescent along the bottom of paws and feet
  earInner: string | null; // null = not visible on this coat
  iris: string; // also the key-tint accent
  whiskers: string;
  tail: string;
  markings: Marking[];
  /** Viewer-left iris (and its closed-eye arc) when it sits on a patch that hides the normal iris. */
  leftIris?: string | null;
}

const fm = (color: string): Marking => ({ kind: 'foreheadMarks', color });
const fs = (color: string): Marking => ({ kind: 'flankStripes', color });
const hl = (color: string): Marking => ({ kind: 'headPatchLeft', color });
const hr = (color: string): Marking => ({ kind: 'headPatchRight', color });
const fp = (color: string): Marking => ({ kind: 'flankPatch', color });

export const COATS: Coat[] = [
  { id: 'tuxedo', name: 'Tuxedo',
    body: '#141414', crease: '#7A7A78', paws: '#F4F4EC',
    footShadow: '#2E2E2C', earInner: null, iris: '#DCB43C',
    whiskers: '#C8C8C4', tail: '#141414', markings: [] },
  { id: 'orangeTabby', name: 'Orange tabby',
    body: '#DC8C3C', crease: '#8A4A16', paws: '#FBE6D2',
    footShadow: '#8A4A16', earInner: null, iris: '#548C34',
    whiskers: '#FFF2E0', tail: '#DC8C3C',
    markings: [fm('#B0601E'), fs('#A8581C')] },
  { id: 'brownTabby', name: 'Brown tabby',
    body: '#947C64', crease: '#443424', paws: '#947C64',
    footShadow: '#443424', earInner: '#CC9C94', iris: '#86B83A',
    whiskers: '#F2ECE4', tail: '#947C64',
    markings: [fm('#443424'), fs('#443424')] },
  { id: 'calico', name: 'Calico',
    body: '#F4F4EC', crease: '#B8B4A8', paws: '#F4F4EC',
    footShadow: '#A8A498', earInner: '#ECACA4', iris: '#BC942C',
    whiskers: '#9C9C98', tail: '#1C1C1C',
    markings: [hl('#DC8C3C'), hr('#1C1C1C'), fp('#DC8C3C')],
    leftIris: '#8A7A1E' },
  { id: 'siamese', name: 'Siamese',
    body: '#EFE2C8', crease: '#B49C78', paws: '#5A3E2E',
    footShadow: '#3A2618', earInner: '#5A3E2E', iris: '#6AA6DC',
    whiskers: '#8A7460', tail: '#5A3E2E', markings: [] },
  { id: 'black', name: 'Black',
    body: '#1A1A1A', crease: '#6E6E6C', paws: '#1A1A1A',
    footShadow: '#050505', earInner: null, iris: '#D8B032',
    whiskers: '#BDBDB8', tail: '#1A1A1A', markings: [] },
  { id: 'white', name: 'White',
    body: '#F7F6EF', crease: '#BDBAB0', paws: '#F7F6EF',
    footShadow: '#B4B0A6', earInner: '#EDB0B0', iris: '#6EA8D8',
    whiskers: '#A8A8A4', tail: '#F7F6EF', markings: [] },
  { id: 'blueGray', name: 'Blue-gray',
    body: '#7C8C9C', crease: '#46525E', paws: '#7C8C9C',
    footShadow: '#46525E', earInner: '#C09AA4', iris: '#D49C38',
    whiskers: '#DDE2E8', tail: '#7C8C9C', markings: [] },
  { id: 'grayWhite', name: 'Gray & white',
    body: '#6C747C', crease: '#3C4248', paws: '#F4F4EC',
    footShadow: '#3C4248', earInner: '#B88A96', iris: '#D49C38',
    whiskers: '#D8DCE0', tail: '#6C747C', markings: [] },
  { id: 'orangeWhite', name: 'Orange & white',
    body: '#DC8C3C', crease: '#8A4A16', paws: '#FCF4E4',
    footShadow: '#8A4A16', earInner: '#E4A494', iris: '#549C34',
    whiskers: '#FFF2E0', tail: '#DC8C3C', markings: [] },
  { id: 'tortoiseshell', name: 'Tortoiseshell',
    body: '#1C1C1C', crease: '#6E6A68', paws: '#1C1C1C',
    footShadow: '#050505', earInner: '#AC7C74', iris: '#D8A830',
    whiskers: '#E8E8E4', tail: '#1C1C1C',
    markings: [hl('#BC542C'), hr('#7C4424'), fp('#BC542C')] },
  { id: 'cream', name: 'Cream',
    body: '#ECDCAC', crease: '#B89C68', paws: '#FCECDC',
    footShadow: '#B89C68', earInner: '#E49C94', iris: '#B4642C',
    whiskers: '#FFF8EC', tail: '#ECDCAC',
    markings: [fm('#D4B47C'), fs('#D4B47C')] },
  { id: 'silver', name: 'Silver',
    body: '#D4D4DC', crease: '#9494A0', paws: '#F4F4F4',
    footShadow: '#9494A0', earInner: '#DCA4AC', iris: '#4CAC5C',
    whiskers: '#8C8C96', tail: '#D4D4DC', markings: [] },
];

export function coatById(id: string): Coat {
  return COATS.find((c) => c.id === id) ?? COATS[0];
}

/** `#RRGGBB` plus an alpha 0…1 as an rgba() string (NSColor.withAlphaComponent). */
export function withAlpha(hex: string, a: number): string {
  const n = parseInt(hex.slice(1), 16);
  return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${a})`;
}
