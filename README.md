<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/wordmark-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/brand/wordmark-light.png">
    <img src="docs/brand/wordmark-light.png" width="240" alt="Morse">
  </picture>
</p>

<p align="center">
  Dictation for talking to AI tools on a Mac. Hold ⌥Space, talk, let go.<br>
  Speech becomes text on your Mac, spelled the way a developer would type it.
</p>

<p align="center">
  <a href="https://github.com/minor-inventions/morse-releases/releases/latest/download/Morse.dmg"><strong>Download</strong></a> ·
  <a href="docs/guide.md">Guide</a> ·
  <a href="docs/development.md">Build from source</a> ·
  <a href="docs/README.md">Docs</a>
</p>

<p align="center">
  <a href="https://github.com/minor-inventions/morse-releases/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/minor-inventions/morse-releases?label=release"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/github/license/minor-inventions/morse"></a>
  <img alt="macOS 15 or later, Apple Silicon" src="https://img.shields.io/badge/macOS-15%2B%20·%20Apple%20Silicon-black">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138">
</p>

<p align="center">
  <img src="docs/images/pill.gif" width="360" alt="Morse's pill at the bottom of the screen: sound bars while you hold the key, three dots while it works, then a hands-free take and Morse speaking an answer">
</p>

Morse is a menu bar app. You hold a key and say what you want, and the text is pasted into
the app you started in. In a terminal or a code editor it writes "use effect" as
`useEffect` and "app model dot swift" as `AppModel.swift`, including the file and function
names of the project you have open. Nothing you say leaves the Mac unless you turn on a
cloud feature and pick the provider.

It's early and open source (MIT). Where it's headed is in [VISION.md](VISION.md); what's
being built now is in [SCOPE.md](SCOPE.md).

## Install

[Download Morse.dmg](https://github.com/minor-inventions/morse-releases/releases/latest/download/Morse.dmg),
open it and drag Morse to Applications. Or with Homebrew:

```bash
brew install --cask minor-inventions/tap/morse
```

You need macOS 15 (Sequoia) or later on Apple Silicon. On first launch Morse downloads its
speech model (Parakeet Clean, about 440 MB) and walks you through setup. It checks for
updates about once a day and asks before installing one. To get betas, turn on **Get beta
updates** under **Settings → Updates** ([how](docs/guide.md#beta-updates)).

Setup asks for two permissions:

| Permission | Why |
|---|---|
| Microphone | To hear you, only while you hold the key or have tapped it on |
| Accessibility | To press ⌘V for you, to notice a modifier key pressed alone, and to check the app in front before pasting. Without it, Morse copies the text and you paste it |

Screen Recording is asked for only if you turn on sending a picture of the window to an
assistant, or window pictures in Control.

This README describes `main`, which runs ahead of the latest release. Control, below, isn't
in a release yet. Each release's notes on
[morse-releases](https://github.com/minor-inventions/morse-releases/releases) say what it has.

## What it does

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/home-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/images/home-light.png">
    <img src="docs/images/home-light.png" width="720" alt="The Dictation tab with its switch, shortcut and history grouped by day">
  </picture>
</p>

Open Morse from the menu bar. **Dictation** and **Assistant** each have a switch
beside the title. Click the keys to record your own shortcut, or click the arrow
for suggestions. You can use either feature on its own. Switching one off frees its keys and keeps
your settings and history.

**Dictation.** Hold ⌥Space and talk, or tap it to talk hands-free and tap again to finish.
You can change the key, or use a modifier on its own like Right ⌥ or Fn. If you switched
apps while talking, Morse copies the text instead of pasting it somewhere you didn't mean,
and tells you why. Nothing said into a password field is kept, and if the app changes during
a private take, Morse throws the text away.

**Your words.** About 200 developer words are built in. In terminals, code editors and the
Claude and ChatGPT apps, Morse also learns the names in the project you're in (from Claude
Code's folder, the shell's git repository, or the file an editor's window shows) and the
code names near your cursor. Add your own in **Dictionary**, or right-click a dictation and
choose **Fix a Word…** to correct one.

**Two speech models, both on your Mac.** Parakeet Clean runs on the Neural Engine and is
the default. Cohere Nano (a 570 MB download, only if you pick it) keeps up better when you
talk fast. Parakeet Ultra is there on trial.

**Cleanup, if you want it.** Off by default. In **Settings → Cleanup**, choose Apple
Intelligence where available, download Qwen3 (about 926 MB), or connect a provider.
In local builds you can [use your ChatGPT plan](docs/guide.md#providers-and-cleanup)
without an API key. If the reply is slow or changes a number, a "without" or a
file name, Morse pastes what you said instead.

**Ask about the screen.** Off until you pick an assistant. Press ⌥⇧Space and ask; Morse
reads the window in front, speaks the answer with an on-Mac voice, and can circle or point
at what it's talking about. Works with your OpenAI or Anthropic key, a local server that
speaks OpenAI's API, or the Codex, Claude Code or Antigravity CLI you already have signed
in. It can also walk you through a task one checked step at a time, and hand a coding task
to Claude Code or Codex for a reviewed one-file edit.

**Control.** Hold ⌃⇧Space and say "turn on Line Numbers then turn on Wrap Lines". Morse
finds the controls through Accessibility, acts through the bundled
[Cua Driver](https://cua.ai/docs/cua-driver), and checks each result before moving on. It
asks when a match is unclear and leaves sending, buying, deleting and account changes to
you. New on `main`.

The full guide, with every setting, is in [docs/guide.md](docs/guide.md).

## How it works

```
key down → record from the mic, 16 kHz mono
key up   → too quiet? stop here: silence never reaches a model
         → speech to text on this Mac (Parakeet or Cohere Nano)
         → spelling: built-in words, project names, your words
         → text rules like localhost:3000 (code places only)
         → optional cleanup, with checks on the reply
         → same app still in front? press ⌘V
```

On Savi's Mac mini (M4 Pro), release 0.3.5 took a median 220 ms from letting go of the key
to the text being pasted, 254 ms at p95, without cleanup. Every release gets a row in
[the scoreboard](docs/quality/scoreboard.md), measured the same way.

The app is a thin SwiftUI layer over `Packages/MorseKit`, a set of Swift packages that each
test without the app: audio, speech engines, context, code words, pasting, keys, the
pipeline, the assistant and Control. Speech and language models sit behind protocols, so
adding an engine doesn't touch the app. [docs/development.md](docs/development.md#where-things-live)
has the map.

## Privacy

Speech is turned into text on your Mac. The mic is on only while you hold the key, from a
tap until the next tap, or while Control's mic is open. Your voice is never kept. The one exception is
the wake word, still behind a test switch: while it's on, the mic stays open and Morse holds
the last 3 seconds in memory ([details](docs/guide.md#privacy)). History
(up to 500 entries from the last 7 days) stays on the Mac, and you can turn it off or clear
it. What you say never goes into logs.

Morse goes online for these, and nothing else:

- Downloading models, each pinned to a fixed version on Hugging Face and checked against
  hashes built into the app.
- A daily update check.
- Provider sign-in and fetching the models available to your account.
- Features you turn on, sent only to the provider you picked: cleanup (the text), the
  assistant (your question and the window's text, plus a picture if you allow it), a cloud
  voice, web search, and sharing a task with an assistant from Control.

The full list, with what each call sends, is in [the guide](docs/guide.md#privacy). Every
network call has a decision record in [docs/adr](docs/adr/README.md), and
`just network-guard` fails a change that adds a call without one. What Morse defends against is
in [the threat model](docs/security/threat-model.md).

## Develop

You need Xcode 27.1 or later, plus:

```bash
brew install xcodegen just
xcodebuild -downloadComponent MetalToolchain
```

Then, from a clone:

```bash
just setup   # once: every git push runs `just check` first
just run     # build a signed Debug app and launch it
just test    # unit tests, a few seconds, no permissions needed
just check   # everything a PR must pass
```

The project signs with Savi's Apple Development team by default. To run your own build, set
`DEVELOPMENT_TEAM` in `project.yml` to yours; without an identity, `just check --unsigned`
does a compile-only build. For daily use, `just install` puts a Release build in
/Applications: Debug transcribes 2 to 4 times slower.

[docs/development.md](docs/development.md) has every recipe and how a dictation moves
through the code. [AGENTS.md](AGENTS.md) has the rules, and most of the code is written by
AI agents working from it.

## Contributing

Issues help most right now: what you said, what Morse typed, and which app you were in. For
code, read [CONTRIBUTING.md](CONTRIBUTING.md) and check [SCOPE.md](SCOPE.md) first; ideas
we've said no to are in [.out-of-scope/](.out-of-scope/README.md), each with the reason.
GitHub runs `just check --unsigned` on every pull request.

Found a security problem? Please don't open an issue. See [SECURITY.md](SECURITY.md).

## License

Morse’s code uses the [MIT license](LICENSE). Provider marks belong to their
respective owners and are excluded from the MIT license. Morse bundles the icons locally for identification.

Morse includes [Allo 1.2.5](https://github.com/joshpuckett/allo/releases/tag/v1.2.5)
by Josh Puckett under the [SIL Open Font License 1.1](App/Fonts/OFL.txt).
You don’t need to install the font. Code and diffs keep their fixed-width type.

## Acknowledgements

Morse runs on other people's models and code:

- [Parakeet](https://huggingface.co/FluidInference/bark-3.0-coreml) speech models in
  FluidInference's Core ML builds (CC-BY-4.0), run through
  [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache-2.0).
- [Qwen3 1.7B](https://huggingface.co/Qwen/Qwen3-1.7B-MLX-4bit), run locally through
  [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm) for optional cleanup and spoken questions.
- [Cohere Transcribe Nano](https://huggingface.co/mlx-community/cohere-transcribe-2.0-nano-8bit)
  (Apache-2.0), run through [MLX Swift](https://github.com/ml-explore/mlx-swift) and
  [mlx-audio-swift](https://github.com/Neywa-Labs/mlx-audio-swift) (MIT).
- The "hey Jarvis" wake word from [LiveKit WakeWord](https://github.com/livekit/livekit-wakeword)
  (Apache-2.0), and [Smart Turn](https://github.com/pipecat-ai/smart-turn) v3.2 by Daily
  (BSD-2-Clause), which hears when a question is finished. Both ship in the app with their
  licences.
- The voices [Kokoro](https://huggingface.co/FluidInference/kokoro-82m-coreml) and Gradium's
  Phonon, and the echo canceller [LocalVQE](https://huggingface.co/FluidInference/localvqe-coreml),
  all Apache-2.0.
- [Cua Driver](https://cua.ai/docs/cua-driver) for Control, shipped with its licence.
- [Sparkle](https://github.com/sparkle-project/Sparkle) for updates,
  [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) for the key picker,
  and [ONNX Runtime](https://github.com/microsoft/onnxruntime) for the wake word and Smart
  Turn.

<details>
<summary>Provider icon sources</summary>

- [Claude Code](https://claude.com/icon.png)
- [OpenAI API](https://platform.openai.com/favicon-platform.png)
- [Anthropic](https://anthropic.com/images/icons/favicon-32x32.png)
- [Gemini](https://www.gstatic.com/lamda/images/gemini_sparkle_4g_512_lt_f94943af3be039176192d.png)
- [Antigravity](https://antigravity.google/assets/image/antigravity-logo.png)
- [Fish Audio](https://fish.audio/favicon-96x96.png)
- [Exa](https://exa.ai/apple-touch-icon.png?v=2026-12-01)
- [Ollama](https://ollama.com/public/icon-64x64.png)
- [OpenRouter](https://openrouter.ai/favicon/glyph.png)
- [LM Studio](https://lmstudio.ai/assets/marketing/logo-192x192.png)
- [Groq](https://groq.com/apple-touch-icon.png)
- [ChatGPT](https://chatgpt.com/cdn/assets/startup-v2/optimized/assets/favicon-48x48.7d42b2e65f.png)

</details>
