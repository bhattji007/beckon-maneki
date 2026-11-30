# Beckon, with Maneki

A cat for Claude Code on your Mac.

**Maneki** sits on your desktop and mirrors your typing. When a Claude Code session needs you (a permission prompt, a question, a finished task), she raises her paw and beckons, and a speech bubble pops up beside her. Answer it there; your focus goes straight back to your work.

Every other session you have running is a **kitten** hiding behind her. Only the ear tips show, until that session needs you: then it peeks out and waves. Hover over Maneki and they all come out with their project names.

- Works with every terminal, the VS Code and JetBrains extensions, and Claude Desktop.
- One click to install the hooks into `~/.claude/settings.json`; your own hooks are kept, a backup is saved, and "Remove hooks" undoes it.
- If Beckon isn't running, the hook exits in about a millisecond and Claude Code behaves exactly as before.
- Clicks pass through everywhere except the cats.
- Native Swift, no Electron.

## Repository

| Path | What |
|---|---|
| `app/` | The macOS app (Swift + a tiny C hook shim). `app/build.sh` builds it with Command Line Tools only. |
| `app/Sources/Beckon/Cat/` | Maneki and the kittens: renderer, brain (pose, paws, eyes, tail), coats, input tap. |
| `website/` | The product website. |
| `docs/` | `SPEC.md` (architecture and verified Claude Code hook facts), `hook-lessons.md` (edge cases learned from public bug trackers). |
| `release/`, `.github/workflows/` | Build, sign, notarize, publish. |

## Build and run

```sh
./install.sh          # builds app/, copies it to /Applications, launches it
```

or `cd app && ./build.sh --run` for a dev build. macOS asks for Input Monitoring so Maneki can mirror your keys; that's optional.

## Lineage

Beckon started as a toast overlay (`bhattji007/beckon`, v0.9.x). Maneki's art and animation come from the Cat Pet project. This repository is where both continue.

MIT licensed.
