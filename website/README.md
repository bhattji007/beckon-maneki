# website

The Beckon + Maneki product site. Astro (static) + GSAP + Lenis, with a live Maneki ported from the app's renderer.

```sh
npm install
npm run dev        # http://localhost:4321
npm run build      # -> dist/
npx wrangler deploy   # serves dist/ at maneki.shubham.club (see wrangler.jsonc)
```

- `src/maneki/` is a faithful TypeScript port of `app/Sources/Beckon/Cat/` (brain, renderer, keymap, coats). If the app's cat changes, port the change here. `demo.html` + `npx esbuild index.ts --bundle --format=iife --global-name=Maneki --outfile=demo.bundle.js` gives a test page.
- `src/components/Bubble.astro` mirrors the app's card (`app/Sources/Beckon/ToastStackView.swift`).
- Design rules: `../DESIGN.md`. Product facts and what must not be claimed: `../PRODUCT.md`.
