# Design

Documented from the built website (`website/`) and the app's cat and card (`app/Sources/Beckon/Cat/`, `ToastStackView.swift`), 2026-11-30. The website and the app share one world: Maneki's.

## World: a die-cut sticker sheet

The page is one kiss-cut sticker sheet. The backing is the keyboard's orange accent key, drenched. Every block of content is a sticker on it: cream label paper, a thick white die-cut border, a thin ink edge, a soft lift shadow. Dashed outlines on the backing mark where stickers were peeled off. One sheet is the dark keyboard case. Buttons are keycaps.

## Color

| Token | Hex | Role |
|---|---|---|
| `--backing` | #EAA75A | The sheet (page ground). The app's accent key and the primary button. |
| `--backing-deep` | #D98F3F | Scrollbar track, the underside of a peel. |
| `--backing-ink` | #5A3410 | Secondary text on the backing, tinted from the hue, never gray. |
| `--paper` | #FFFDF0 | Sticker and bubble paper (the app's key-label fill). |
| `--ink` | #1A1A1A | All primary text, edges, keycap lips. |
| `--ink-2` | #5E5849 | Secondary text on paper. |
| `--key-alpha` / `--key-mod` | #FBFCF3 / #DEDBC7 | Keycaps (letter keys / modifier keys). |
| `--case` | #1E1D1E | The dark sheet, terminal and code stickers. |
| `--case-ink` / `--case-ink-2` | #F6F2E2 / #B9B4A2 | Text on the case. |
| `--deny` | #B2342C | Deny hover only. |

Strategy: drenched. The orange owns the page; paper and ink carry content; the case appears once as a full sheet.

## Type

- Display: Bricolage Grotesque Variable, 800, `wdth` 85–92, tracking -0.04em, line-height 0.86–0.9. The wordmark is a two-layer sticker: a white 0.2em stroked back layer with the lift shadow, ink letters on top.
- Body: Onest Variable, 16–19px fluid, line-height 1.55, measure ≤ 62ch.
- Code only: JetBrains Mono Variable.
- The bubble (a copy of the app's card) uses `ui-rounded` / SF Pro Rounded, as the app does.

## Components

- **Sticker** (`.sticker`): paper, radius 30 (20–24 for small ones), `0 0 0 6px #fff` die-cut, `0 0 0 7.5px ink` edge, soft offset lift shadow; `--r` gives each one its own rotation (-3° to 3°). `.sticker--peel` lifts on hover and curls its bottom-right corner.
- **Keycap** (`.keycap`): 2px ink border, radius 14, 5px ink lip that shortens on hover and disappears on press. `.cmd` is the long copyable install keycap.
- **Cat sticker** (`.cat-sticker canvas`): the live canvas cat with a die-cut contour made from stacked zero-blur drop-shadows (white, then ink) plus the lift shadow, so the border follows her silhouette.
- **Bubble** (`Bubble.astro`): the app's speech bubble — paper, 2.5px ink outline, radius 20, a curled tail, keycap buttons, the paw mark in the asking cat's coat colour.
- **Slit** (`.slit`): dashed outline on the backing where a sticker used to be.

## Motion

One authored moment: stickers **slap** onto the sheet (scale 1.16 → 1, a few degrees of rotation settling, expo-out, 0.9s) on load and as each arrives. The pinned beckon story steps by scroll; the hook line draws itself with scroll; kittens peek with the app's spring (k 140, damping ratio 0.62). Lenis smooth scroll. `prefers-reduced-motion`: no slap, no smooth scroll, cats draw one calm frame every 500 ms.

## Do / don't

- Do keep Maneki's art untouched: flat fills, no outlines on the cats themselves; outlines belong to props, labels and stickers.
- Don't add gradients, glass or glow; the only gradient is the peel's underside.
- Don't introduce gray text on orange; tint it from the orange.
