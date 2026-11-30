import Lenis from 'lenis';
import { gsap } from 'gsap';
import { ScrollTrigger } from 'gsap/ScrollTrigger';
import { mountManeki, type KittenSpec } from '../maneki/index';

gsap.registerPlugin(ScrollTrigger);

const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
const $ = <T extends Element = HTMLElement>(s: string, r: ParentNode = document) => r.querySelector(s) as T | null;
const $$ = <T extends Element = HTMLElement>(s: string, r: ParentNode = document) => Array.from(r.querySelectorAll(s)) as T[];
const STICKER = { border: 5, edge: 1.5, shadow: 12 };
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

/* ---------- smooth scroll ---------- */
if (!reduced) {
  const lenis = new Lenis({ lerp: 0.11, wheelMultiplier: 0.95 });
  lenis.on('scroll', ScrollTrigger.update);
  gsap.ticker.add((t) => lenis.raf(t * 1000));
  gsap.ticker.lagSmoothing(0);
  $$<HTMLAnchorElement>('a[href^="#"]').forEach((a) =>
    a.addEventListener('click', (e) => {
      const id = a.getAttribute('href')!;
      const el = id === '#top' ? document.body : $(id);
      if (!el) return;
      e.preventDefault();
      lenis.scrollTo(el as HTMLElement, { offset: -16, duration: 1.4 });
    }),
  );
}

/* ---------- copy keycaps ---------- */
$$<HTMLButtonElement>('[data-copy]').forEach((b) => {
  const label = $('[data-copy-label]', b)!;
  const original = label.innerHTML;
  b.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(b.dataset.copy!);
      label.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4.5 12.5l5 5 10-11"/></svg> Copied';
    } catch {
      label.textContent = 'Select and copy';
    }
    setTimeout(() => (label.innerHTML = original), 1800);
  });
});

/* ---------- the authored moment: stickers slap onto the sheet ---------- */
const slap = (el: Element, delay = 0) =>
  gsap.fromTo(
    el,
    { scale: el.getBoundingClientRect().width > innerWidth * 0.7 ? 1.04 : 1.16, y: -18, rotate: el.getBoundingClientRect().width > innerWidth * 0.7 ? '+=2' : '+=7', filter: 'drop-shadow(0 40px 30px rgb(74 38 6 / 0.25))' },
    { scale: 1, y: 0, rotate: el.getBoundingClientRect().width > innerWidth * 0.7 ? '-=2' : '-=7', filter: 'drop-shadow(0 0px 0px rgb(74 38 6 / 0))', duration: 0.9, delay, ease: 'expo.out', clearProps: 'filter,scale,y,translate' },
  );

if (!reduced) {
  const word = $('[data-slap]');
  if (word) slap(word, 0.1);
  gsap.from('[data-rise]', { y: 26, opacity: 0, duration: 1, stagger: 0.09, delay: 0.35, ease: 'expo.out' });
  gsap.from('.hero__cat', { y: 60, rotate: 6, opacity: 0, duration: 1.2, delay: 0.25, ease: 'expo.out' });
  gsap.from('.hero__try', { scale: 0.6, opacity: 0, duration: 0.8, delay: 1.1, ease: 'back.out(2.2)' });

  // every sticker further down slaps on as it arrives
  $$('.legend .sticker, .node, .how__code, .home__inner, .beat').forEach((el) => {
    ScrollTrigger.create({ trigger: el, start: 'top 88%', once: true, onEnter: () => slap(el) });
  });
}

/* ---------- bubbles ---------- */
type Card =
  | { kind: 'permission'; project: string; host: string; code: string; title: string; always: string }
  | { kind: 'question'; project: string; host: string; q: string; options: [string, string][] };

const RET = '<svg class="ret" viewBox="0 0 64 64" aria-hidden="true"><path d="M46 14V34H18M27 25l-9 9 9 9" fill="none" stroke="currentColor" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/></svg>';
const CHECK = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4.5 12.5l5 5 10-11"/></svg>';
const esc = (s: string) => s.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);

function fillBubble(b: HTMLElement, c: Card, paw: string) {
  b.style.setProperty('--paw', paw);
  $('[data-slot="project"]', b)!.textContent = c.project;
  $('[data-slot="host"]', b)!.textContent = c.host;
  $('[data-slot="hostcode"]', b)!.textContent = c.host === 'Ghostty' ? 'G' : c.host === 'VS Code' ? 'VS' : c.host === 'iTerm2' ? 'iT' : 'W';
  const content = $('[data-slot="content"]', b)!;
  if (c.kind === 'permission') {
    content.innerHTML = `<p class="bubble__title">${esc(c.title)}</p><code class="bubble__code">${esc(c.code)}</code>
      <div class="bubble__actions"><button class="bkey bkey--primary" data-act="allow">Allow ${RET}</button>
      <button class="bkey" data-act="always">Always <small>${esc(c.always)}</small></button>
      <button class="bkey bkey--light" data-act="deny">Deny</button></div>`;
  } else {
    content.innerHTML = `<p class="bubble__title">${esc(c.q)}</p><div style="display:grid;gap:6px">${c.options
      .map(([l, d], i) => `<button class="bopt" data-act="pick"><i>${i + 1}</i><b>${esc(l)}</b>${d ? `<span>${esc(d)}</span>` : ''}</button>`)
      .join('')}</div>`;
  }
}

function showBubble(b: HTMLElement) {
  b.dataset.state = 'shown';
  if (reduced) return;
  gsap.fromTo(b, { scale: 0.55, rotate: -6, opacity: 0 }, { scale: 1, rotate: 0, opacity: 1, duration: 0.7, ease: 'back.out(1.9)' });
}
async function hideBubble(b: HTMLElement, sent: string) {
  const content = $('[data-slot="content"]', b)!;
  content.innerHTML = `<p class="bsent">${CHECK} ${esc(sent)}</p>`;
  await wait(reduced ? 300 : 700);
  if (!reduced) await gsap.to(b, { scale: 0.7, rotate: 8, y: -24, opacity: 0, duration: 0.45, ease: 'power3.in' });
  b.dataset.state = 'hidden';
  gsap.set(b, { clearProps: 'all' });
}
function onAnswer(b: HTMLElement): Promise<string> {
  return new Promise((res) => {
    const h = (e: Event) => {
      const t = (e.target as HTMLElement).closest<HTMLElement>('[data-act]');
      if (!t) return;
      b.removeEventListener('click', h);
      res(t.dataset.act!);
    };
    b.addEventListener('click', h);
  });
}

/* ---------- 1. hero: Maneki + a real card loop ---------- */
const heroCanvas = $<HTMLCanvasElement>('#maneki-hero');
const heroBubble = $('#bubble-hero');
const cats: ReturnType<typeof mountManeki>[] = [];
if (heroCanvas && heroBubble) {
  const cat = mountManeki(heroCanvas, { coat: 'tuxedo', reducedMotion: reduced, sticker: STICKER });
  cats.push(cat);
  const cards: Card[] = [
    { kind: 'permission', project: 'storefront', host: 'Warp', title: 'Run a shell command', code: 'npm test -- --watch=false', always: 'npm test' },
    { kind: 'question', project: 'storefront', host: 'Warp', q: 'Which checkout layout should I keep?', options: [['One page', 'Cart, address and payment together'], ['Three steps', 'Cart, then address, then payment'], ['Keep both behind a flag', '']] },
    { kind: 'permission', project: 'storefront', host: 'Warp', title: 'Edit a file', code: 'src/checkout/Summary.tsx', always: 'Edit(src/**)' },
  ];
  (async () => {
    await wait(2600);
    for (let i = 0; ; i = (i + 1) % cards.length) {
      fillBubble(heroBubble, cards[i], '#141414');
      cat.setBeckoning(true);
      showBubble(heroBubble);
      const act = await Promise.race([onAnswer(heroBubble), wait(14000).then(() => 'timeout')]);
      cat.setBeckoning(false);
      await hideBubble(heroBubble, act === 'deny' ? 'Denied. Claude will try another way.' : act === 'timeout' ? 'Answered in the terminal.' : 'Sent to Claude');
      if (act !== 'timeout' && act !== 'deny') cat.setContent(1.8);
      await wait(6500);
    }
  })();
}

/* ---------- 2. the beckon story, pinned ---------- */
const storyCanvas = $<HTMLCanvasElement>('#maneki-story');
const storyBubble = $('#bubble-story');
const term = $('[data-term]');
const beats = $('[data-beats]');
if (storyCanvas && storyBubble && term && beats) {
  const cat = mountManeki(storyCanvas, { coat: 'tuxedo', reducedMotion: reduced, sticker: STICKER });
  cats.push(cat);
  fillBubble(storyBubble, { kind: 'permission', project: 'payments-api', host: 'Ghostty', title: 'Run a shell command', code: 'npm run build && npm test', always: 'npm run build' }, '#141414');
  const lines = [
    '<b>> </b>retry failed webhooks with exponential backoff',
    '',
    '● Reading src/webhooks/send.ts',
    '● Writing src/webhooks/retry.ts',
    '● Updating src/webhooks/send.ts',
  ];
  const lineWait = '\n<span class="wait">? Run npm run build && npm test</span>\n  Waiting for permission…';
  const lineOk = '\n<span class="ok">✓ build passed · 42 tests passed</span>\n● Done. Failed webhooks retry up to 5 times.';
  let state = -1;
  const setBeat = (n: number) => {
    if (n === state) return;
    state = n;
    beats.setAttribute('data-active', String(n));
    $$('.beat', beats).forEach((b, i) => b.classList.toggle('is-active', i === n));
    if (n === 0) { term.innerHTML = lines.join('\n'); cat.setBeckoning(false); storyBubble.dataset.state = 'hidden'; }
    if (n === 1) { term.innerHTML = lines.join('\n') + lineWait; cat.setBeckoning(true); if (storyBubble.dataset.state !== 'shown') showBubble(storyBubble); }
    if (n === 2) {
      term.innerHTML = lines.join('\n') + lineOk;
      cat.setBeckoning(false); cat.setContent(1.6);
      if (storyBubble.dataset.state === 'shown') {
        if (reduced) storyBubble.dataset.state = 'hidden';
        else gsap.to(storyBubble, { scale: 0.7, y: -20, opacity: 0, duration: 0.4, ease: 'power3.in', onComplete: () => { storyBubble.dataset.state = 'hidden'; gsap.set(storyBubble, { clearProps: 'all' }); } });
      }
    }
  };
  setBeat(0);
  storyBubble.addEventListener('click', (e) => { if ((e.target as HTMLElement).closest('[data-act]')) setBeat(2); });
  const mm = gsap.matchMedia();
  mm.add('(min-width: 901px)', () => {
    ScrollTrigger.create({
      // Trigger on the pinned block itself: the section's padding used to push it 80–140px down while locked.
      trigger: '.beckons__pin', start: 'top top', end: '+=180%', pin: true, scrub: true,
      onUpdate: (st) => setBeat(st.progress < 0.33 ? 0 : st.progress < 0.7 ? 1 : 2),
    });
  });
  mm.add('(max-width: 900px)', () => {
    // Single column: the cards come before the stage, so step through the story while the stage itself is on screen.
    ScrollTrigger.create({
      trigger: '.beckons__stage', start: 'top 75%', end: 'bottom 25%',
      onUpdate: (st) => setBeat(st.progress < 0.25 ? 0 : st.progress < 0.7 ? 1 : 2),
      onLeaveBack: () => setBeat(0),
    });
  });
}

/* ---------- 3. kittens ---------- */
const kitCanvas = $<HTMLCanvasElement>('#maneki-kittens');
if (kitCanvas) {
  const cat = mountManeki(kitCanvas, { coat: 'tuxedo', reducedMotion: reduced, sticker: STICKER });
  cats.push(cat);
  const pickCoats = ['orangeTabby', 'blueGray', 'cream', 'calico'];
  // like the app, kittens never wear Maneki's coat: a kitten whose coat matches hers borrows a spare one
  let manekiCoat = 'tuxedo';
  const spare = ['silver', 'grayWhite', 'brownTabby', 'white', 'siamese'];
  const coatFor = (k: { coat: string }) => (k.coat === manekiCoat ? spare.find((c) => c !== manekiCoat)! : k.coat);
  addEventListener('maneki:coat', (e) => {
    manekiCoat = (e as CustomEvent<string>).detail;
    ks.forEach((k) => $(`[data-kdot="${k.id}"]`)?.style.setProperty('--kd', bodies[coatFor(k)] ?? '#888'));
  });
  const ids = $$<HTMLButtonElement>('[data-kitten]').map((b) => b.dataset.kitten!);
  type K = { id: string; slot: number; coat: string; peek: number; v: number; waving: boolean; happyUntil: number };
  const ks: K[] = ids.map((id, i) => ({ id, slot: i, coat: pickCoats[i], peek: 0, v: 0, waving: false, happyUntil: 0 }));
  const bodies = Object.fromEntries(cat.coats().map((c) => [c.id, c.body]));
  ks.forEach((k) => $(`[data-kdot="${k.id}"]`)?.style.setProperty('--kd', bodies[k.coat] ?? '#888'));
  let hover = false;
  const stage = $('[data-kitten-stage]')!;
  // when the section arrives, the kittens come out once to say hello, then hide
  ScrollTrigger.create({ trigger: stage, start: 'top 65%', once: true, onEnter: () => { hover = true; setTimeout(() => (hover = false), 2200); } });
  stage.addEventListener('pointerenter', () => (hover = true));
  stage.addEventListener('pointerleave', () => (hover = false));
  $$<HTMLButtonElement>('[data-kitten]').forEach((b) =>
    b.addEventListener('click', () => {
      const k = ks.find((x) => x.id === b.dataset.kitten)!;
      if (k.waving) { k.waving = false; k.happyUntil = performance.now() + 2600; }
      else k.waving = true;
      b.setAttribute('aria-pressed', String(k.waving));
    }),
  );
  // a kitten that has been asking for a while finishes on its own, so the demo keeps breathing
  setInterval(() => {
    const asking = ks.filter((k) => k.waving);
    if (!asking.length && !reduced && Math.random() < 0.35) {
      const k = ks[Math.floor(Math.random() * ks.length)];
      k.happyUntil = performance.now() + 2400;
    }
  }, 4000);
  let last = performance.now();
  const step = (now: number) => {
    const dt = Math.min(0.05, (now - last) / 1000); last = now;
    const specs: KittenSpec[] = ks.map((k) => {
      const happy = now < k.happyUntil;
      const target = k.waving ? 1 : happy ? 0.9 : hover ? 0.8 : 0;
      if (reduced) { k.peek = target; k.v = 0; }
      else { const K = 140, D = 2 * 0.62 * Math.sqrt(K); k.v += (K * (target - k.peek) - D * k.v) * dt; k.peek += k.v * dt; }
      return { id: k.id, coat: coatFor(k), slot: k.slot, peek: Math.max(0, k.peek), waving: k.waving, happy: happy && !k.waving, label: k.waving || hover ? k.id : null };
    });
    cat.setKittens(specs);
    requestAnimationFrame(step);
  };
  requestAnimationFrame(step);
}

/* ---------- 4. the hook line draws itself ---------- */
const hook = $<SVGPathElement>('[data-hookline]');
if (hook && !reduced) {
  const len = hook.getTotalLength();
  hook.style.strokeDasharray = `${len}`;
  hook.style.strokeDashoffset = `${len}`;
  gsap.to(hook, { strokeDashoffset: 0, ease: 'none', scrollTrigger: { trigger: '.how__track', start: 'top 75%', end: 'bottom 70%', scrub: 0.6 } });
}

/* ---------- 5. works-with marquee ---------- */
const row = $('[data-marquee]');
if (row && !reduced) {
  const tween = gsap.to(row, { xPercent: -50, duration: 38, ease: 'none', repeat: -1 });
  row.addEventListener('pointerenter', () => tween.timeScale(0.25));
  row.addEventListener('pointerleave', () => tween.timeScale(1));
}

/* ---------- 6. coats: a cat right here wears whatever you pick (and so do the others on the page) ---------- */
const coatsRow = $('[data-coats]');
const coatCanvas = $<HTMLCanvasElement>('#maneki-coats');
if (coatCanvas) cats.push(mountManeki(coatCanvas, { coat: 'tuxedo', reducedMotion: reduced, sticker: STICKER, kittens: false }));
const coatName = $('[data-coat-name]');
if (coatsRow && cats.length) {
  const list = cats[0].coats();
  const render = (sel: string) => {
    coatsRow.innerHTML = list
      .map((c) => `<button class="coat" type="button" aria-pressed="${c.id === sel}" data-coat="${c.id}" style="--c:${c.body}"><i></i>${esc(c.name)}</button>`)
      .join('');
  };
  render('tuxedo');
  coatsRow.addEventListener('click', (e) => {
    const b = (e.target as HTMLElement).closest<HTMLElement>('[data-coat]');
    if (!b) return;
    const id = b.dataset.coat!;
    cats.forEach((c) => c.setCoat(id));
    dispatchEvent(new CustomEvent('maneki:coat', { detail: id }));
    render(id);
    const coatCat = cats[cats.length - 1];
    coatCat.setContent(1.2);
    if (coatName) coatName.textContent = list.find((c) => c.id === id)?.name ?? id;
    if (!reduced) {
      slap($(`[data-coat="${id}"] i`, coatsRow)!);
      gsap.fromTo('.coats__cat', { scale: 0.92, rotate: -3 }, { scale: 1, rotate: 0, duration: 0.8, ease: 'elastic.out(1, 0.45)' });
      if (coatName) slap(coatName);
    }
  });
}

/* Web fonts change line heights after load; re-measure every scroll trigger once they settle. */
document.fonts?.ready.then(() => ScrollTrigger.refresh());
