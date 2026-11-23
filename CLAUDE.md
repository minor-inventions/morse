# Morse

Open-source Mac dictation for talking to AI tools. Hold ⌥Space, talk, let go; the text is
pasted into the app in front. Everything runs on the user's Mac. Owner: Savi Singh
(product). Claude acts as CTO: builds, and gives honest product advice.

## What we're building, and what we're not

**The bet:** general dictation is solved and crowded (Superwhisper, Wispr Flow, MacWhisper,
VoiceInk, Handy). Nobody is great at speaking *to AI tools*. Morse wins there:

1. Code-aware text: "use effect" → `useEffect`, file and function names from the project
   you're in, CLI and library names spelled right.
2. Knows where you are (Claude Code, Cursor, ChatGPT, terminal) and formats for it.
3. Turns a ramble into a clean prompt, without changing what you asked for.

Later: grow into an assistant. Dictation is the way in.

**Not now:** Windows/Linux, accounts, cloud sync, servers, meeting notes, a settings screen
full of toggles, anything that costs money per user.

**Goals, in order:** real people using it every day, then recognition (stars, builders on X).
Every feature should be judged by "does this make someone use it daily?"

## Rules

- **Local only.** No network calls except downloading models. No telemetry unless Savi
  decides on an opt-in one.
- **Speed is the product.** Measure from key release to text pasted. Don't ship a change
  that makes it slower without saying so.
- **Minimal UI.** Menu bar mark (`·–` idle, `●` listening, `…` working) and a small status
  window. No onboarding wizard, no badges.
- **Commits:** plain messages, no `Co-Authored-By` or session trailers.
- **Writing** anyone will read (README, release notes, PRs) goes through the
  `write-like-a-person` skill (user-level) before publishing.
- Build logs about this work go on Savi's site (savi.fyi/notes) through the `debrief`
  skill. Never mention job interviews there.

## Stack

Tauri 2 (Rust + a small Vite/TypeScript window), whisper.cpp via `whisper-rs` with Metal,
`cpal` for the mic, `arboard` + a synthetic ⌘V (CoreGraphics) to paste. Bundle id
`fyi.savi.morse`. macOS 13+, Apple Silicon first.

| Path | What |
|---|---|
| `src-tauri/src/lib.rs` | App wiring: hotkey, menu bar mark, state, model loading |
| `src-tauri/src/audio.rs` | Mic capture on its own thread; resample to 16 kHz mono |
| `src-tauri/src/transcribe.rs` | Model download, Whisper, output cleanup, vocabulary |
| `src-tauri/src/paste.rs` | Clipboard + ⌘V, Accessibility permission check |
| `src/` | The status window |
| `src-tauri/Info.plist` | Mic permission text, no Dock icon |

Models and `vocabulary.txt` live in `~/Library/Application Support/fyi.savi.morse/`.

## Commands

| Command | What |
|---|---|
| `npm run tauri dev` | Run the app (macOS asks for mic + Accessibility for your terminal) |
| `npm run check` | Type-check, clippy with warnings as errors, unit tests. Must pass before commit |
| `cd src-tauri && cargo test --release -- --ignored --nocapture` | End-to-end: `say` speaks a prompt, Whisper transcribes it, prints time |
| `npm run tauri build` | Build `Morse.app` and a `.dmg` (signing and notarizing not set up yet) |

The npm cache on Savi's Mac has root-owned files; if `npm install` fails with EACCES, run
`sudo chown -R 501:20 ~/.npm` once.

## Known gaps

- No code-aware formatting yet (the whole point; next up).
- ⌘V uses key code 9, which is V on QWERTY only.
- Hotkey is fixed at ⌥Space. Whisper model is fixed at `base.en`.
- Not signed or notarized, so other people can't install a build yet.
