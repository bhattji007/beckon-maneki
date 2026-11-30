# Changelog

## 0.10.0 — 2026-11-30 — Maneki (first public build)

- The card no longer gets stranded on another Space: if macOS pins it elsewhere, Beckon rebuilds it on the Space you are on.
- Question cards have an "Other" field for your own answer, like Claude's own prompt.
- Keyboard: ⌥Space focuses the card, ↑↓ move, Return chooses, Space ticks in multi-select, ↑ leaves the Other field, Esc closes. If macOS won't hand the card the keyboard, Beckon briefly claims just those keys and lets go when the card closes.
- Logs when ⌥Space can't be registered (another app owns it).
- Updates now come from GitHub releases; the download page is maneki.shubham.club.

- **Maneki**, a cat on your desktop for the Claude Code session you last typed into. She types while Claude works, waves her paw (maneki-neko) when that session needs you, and the card pops up beside her. Every other session is a kitten hiding behind her: only ear tips show until it needs you (it peeks out and waves) or finishes (a happy peek). Hover over Maneki to fan the kittens out with their project names; click a kitten to open its card or jump to its terminal. Clicks pass through everywhere except the cats. Coat, size, lock, "mirror my typing" (Input Monitoring) and "dance to music" (Screen Recording) are in the menu. Art and animation come from the Cat Pet project.
- Hook hardening, from lessons in other apps' public bug trackers (`docs/hook-lessons.md`):
  - The shim waits only on permission prompts and AskUserQuestion; every other event is send-and-exit, and connecting gives up after 250 ms. Claude is never slowed by Beckon on prompt submit, tool calls or exit.
  - Sessions end when their `claude` process exits, not only on `SessionEnd` (closed windows and crashes left ghosts). Pre-warmed sessions that never do anything and headless `claude -p` runs are ignored.
  - Subagents are tracked by `agent_id`; one finishing no longer marks the others as done, and a missed stop times out.
  - New `PostToolUse` / `PostToolUseFailure` hooks: a card answered in the terminal is cleared when the tool runs.
  - The hook command fails quietly if the shim is missing (EDR quarantine, deleted folder). Repair updates old commands in place and keeps your timeouts.
  - Uninstall removes only Beckon's own entry, not other hooks in the same group, and writes through a symlinked `settings.json`.
  - The global hotkey is claimed only while a card is waiting.
  - Beckon ignores SIGPIPE when a hook hangs up first.

## 0.9.2 — 2026-10-05

- Fix: after a day or two of uptime (display sleep / Space changes) the overlay panel could report itself visible while the window server had it off screen, so cards were held but never shown. The panel is now re-ordered front on every layout and after wake, Space and display changes; a `panel-stale` log entry records when the bad state was caught.
- `app/tests/smoke.sh` now asks the window server whether the panel is actually on screen while a card is held, and hidden again afterwards (10 checks).

## 0.9.1 — 2026-10-03

- New overlay design, "Smoked glass": one glass panel with an active item, a Waiting list that expands on hover, and a footer with key hints. Mint return-key brand mark, Familjen Grotesk + JetBrains Mono (bundled, OFL). See `app/DESIGN-BRIEF.md §6` and `app/Resources/brand/BRAND.md`.
- New app icon and menu-bar mark.
- "Always" shows the rule tail inline and the full rule in the footnote; file paths are shown relative to the project.
- Waiting rows can be promoted to active by clicking them.

## 0.9.0 — 2026-10-02 (public beta)

First release. Toast Stack overlay for Claude Code on macOS.

- Permission cards (Allow / Always / Deny) via the `PermissionRequest` hook; "Always" uses Claude's own suggested rules or a narrow exact-command / project-scoped rule.
- Question cards for `AskUserQuestion` (single-select, multi-select, several questions per call).
- "Finished" cards with a reply field that delivers through the session's messaging socket; no hold on Claude's turn.
- Informational cards for idle / waiting notices.
- Only-when-away rule: silent when the asking terminal is frontmost; hands back instantly when you switch to it.
- Non-focus-stealing overlay over fullscreen apps; ⌥Space to focus, ⌥1/2/3, ⏎, ⌥J "take me to Claude", Esc.
- One-click hook install/uninstall with backups; hooks hot-reload.
- Settings window, hotkey recorder, launch at login, notify-only update checker, diagnostics, uninstaller, log rotation.
- Universal binary (arm64 + x86_64), macOS 14+. C shim with 4 s / 590 s timeouts; instant passthrough when Beckon is absent.
