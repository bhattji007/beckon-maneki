# Product

<!-- impeccable:product-schema 1 -->

## Platform

web (this record covers the marketing website in `website/`; the product itself is a native macOS app in `app/`)

## Stack

Astro (static) + GSAP ScrollTrigger + Lenis smooth scroll, with a live canvas rendering of Maneki. Chosen by the user on 2026-11-30. Hosting: a new subdomain (for example maneki.shubham.club) on Cloudflare, like the earlier site; the old beckon.shubham.club page stays up for now.

## Users

Developers on macOS who run Claude Code, often several sessions at once across terminals (Warp, Ghostty, iTerm2, Terminal), the VS Code / JetBrains extensions and Claude Desktop. While Claude works they switch away (browser, docs, chat, a fullscreen app) and miss permission prompts, questions and "finished" moments, so sessions sit idle waiting for them.

## Product Purpose

Beckon gives Claude Code a body on the desktop. Maneki, a cat, sits on the screen and mirrors the user's own typing and mouse. When a session needs the user (permission prompt, AskUserQuestion, finished task) the cat raises her paw and beckons, and a speech bubble with the question appears beside her; the user answers there and focus returns to their work. Success: no session waits unnoticed, and the user never has to hunt for the right terminal.

## Positioning

A companion, not a panel. Competing tools (notch panels such as Vibe Island and xIsland) show status bars and cards. Beckon is a single cat: the session you last typed into is Maneki; every other session is a kitten hiding behind her with only its ear tips showing, which peeks out and waves only when its session needs you, then hides again. The screen footprint never grows with more sessions. The name is literal: the maneki-neko is the beckoning cat.

## Operating Context

- Installs hooks into `~/.claude/settings.json` with one click; keeps the user's own hooks, backs the file up, "Remove hooks" undoes it.
- If Beckon is not running, the hook exits in about a millisecond and Claude Code behaves exactly as before.
- Permission cards: Allow / Always / Deny; Always writes a narrow rule. Question cards: single and multi-select. Finished cards: summary plus a reply field that sends a follow-up into the session.
- ⌥Space focuses the bubble for keyboard use; Esc returns to the previous app.
- Clicks pass through everywhere except the cats themselves.
- Hover over Maneki to fan the kittens out with their project names; click a kitten to open its card or jump to its terminal.
- Optional permissions: Input Monitoring (mirror typing, on by default), Screen Recording (dance to music, off by default).

## Capabilities and Constraints

- Native Swift app, macOS 14+, no Electron. Universal binary (arm64 + x86_64).
- Coats: several cat coats (tuxedo, orange tabby, and others in `app/Sources/Beckon/Cat/Coats.swift`); kittens take a coat that contrasts with Maneki.
- Up to four kittens are shown at once.
- Distribution today: build from source (`./install.sh`). There is no signed or notarized release of the Maneki version yet; the repository `bhattji007/beckon-maneki` is private as of 2026-11-30 and must be made public before "build from source" links work for visitors.
- Pricing: none decided. Do not state a price. MIT licensed.

## Brand Commitments

- Product name: **Beckon**. The cat's name: **Maneki**. The other sessions: **kittens**.
- Maneki's art style is binding: flat fills, no outlines on the cat, ink outlines only on props and labels; cream key-label paper (#FFFDF0), label ink (#1A1A1A), keyboard keycaps (#FBFCF3, #DEDBC7), the orange accent key (#EAA75A), the dark keyboard case (#1E1D1E). The app's speech bubble uses these. Source of truth: `app/Sources/Beckon/Cat/Renderer.swift`, `Coats.swift`, `app/Sources/Beckon/ToastStackView.swift`.
- Voice: warm, plain, a little playful; never cutesy to the point of hiding what the tool does.

## Evidence on Hand

- Real renders of Maneki and the kittens can be produced from the app (`BECKON_QA=1` snapshot hook) and the cat renderer can be ported to the browser.
- Real card UI: `app/Sources/Beckon/ToastStackView.swift`.
- Hook engineering notes: `docs/SPEC.md`, `docs/hook-lessons.md`.
- No testimonials, user counts, press or benchmarks exist. Do not fabricate any.

## Product Principles

1. Never make Claude Code worse: Beckon fails silent and fast, and stepping out of the way is always an option.
2. One cat, not a dashboard: more sessions must not mean more screen.
3. Speak only when needed: kittens hide until their session needs you.
4. Honest about permissions: say exactly what is installed and why each macOS permission is asked for.

## Accessibility & Inclusion

The site must respect `prefers-reduced-motion` (the cat still appears, static or minimally animated) and remain fully usable by keyboard and screen reader; all motion is decoration over real content.
