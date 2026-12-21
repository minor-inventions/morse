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

For the latest published beta, use this command instead once the
[tap](https://github.com/minor-inventions/homebrew-tap) lists `morse@beta`:

```bash
brew install --cask minor-inventions/tap/morse@beta
```

Both casks install the same app. If Homebrew manages your current copy, quit Morse
and uninstall that cask before switching. Pick **Beta** in **Settings → Updates**
to keep receiving beta builds.

You need macOS 15 (Sequoia) or later on Apple Silicon. On first launch Morse downloads its
speech model (Parakeet Clean, about 440 MB) and walks you through setup. It checks for
updates about once a day and asks before installing one ([update channels](docs/guide.md#beta-updates)).

Dictation is free and open source. No account or subscription is needed. During setup
you can try polishing a practice draft locally or use your own ChatGPT plan or API key.
Online providers may charge for usage. You choose whether to enable cleanup afterward.

Setup asks for two permissions:

| Permission | Why |
|---|---|
| Microphone | To hear you, only while you hold the key or have tapped it on |
| Accessibility | To press ⌘V for you, to notice a modifier key pressed alone, and to check the app in front before pasting. Without it, Morse copies the text and you paste it |

Screen Recording is asked for only when you first use Do it, which looks at the screen while
a request runs.

This README describes `main`, which runs ahead of the latest release. Do it, below, isn't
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

Open Morse from the menu bar. **Dictation** has a switch beside the title. Click the keys to
record your own shortcut, or click the arrow for suggestions. Switching it off frees its keys
and keeps your settings and history.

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

**Speech models on your Mac.** Parakeet Clean runs on the Neural Engine and is
the default. Cohere Nano (a 570 MB download, only if you pick it) keeps up better when you
talk fast. Parakeet Verbatim keeps fillers and repeats. Parakeet Ultra includes English and
Multilingual modes in one download.

**Cleanup, if you want it.** Off by default. In **Settings → Cleanup**, choose Apple
Intelligence where available, download Gemma 4 E2B (about 3.6 GB), or connect a provider.
You can also [use your ChatGPT plan](docs/guide.md#providers-and-cleanup)
without an API key. If the reply is slow or changes a number, a "without" or a
file name, Morse pastes what you said instead.

**Do it.** By default, hold ⌃⇧Space and say “open Claude Code” to open the Code composer in Claude Desktop.
Turn on **Settings → Assistant → Search this Mac** and download EmbeddingGemma 2 to find apps by description,
like “open the tool for annotating PDFs”. Morse handles these requests on your Mac.

**Find files.** Ask Morse to find a file or go to **Settings → Assistant → Search settings…**.
Review the suggested folders, developer projects and Apple Photos, uncheck any you
want to leave out and confirm your choices. Photos requires separate permission.
Try “find my invoice from last month” or “find the project I was working on yesterday”.
Pick a match to reveal it in Finder or open it in Photos. Search by name, document words or screenshot
text without a model download. With EmbeddingGemma 2, try “find a photo of a dog on the beach”
or “find the recording where we discussed pricing”. Choose **Play at** to start
a video or audio recording at the matching scene or sound segment.

Outside Live, try “Draw three servers behind a load balancer”. Click the drawing in
chat to expand it, drag its title to float it, or use **•••** to copy or save a PNG.

For a task like “reply on my way to this message”, Morse looks at the screen,
asks your assistant's model for the steps and carries each out as it
arrives, in the background through the bundled
[Cua Driver](https://cua.ai/docs/cua-driver) or, in Drive mode, with your pointer and
keyboard. Each step shows in the same pill as dictation, and what Morse says is read aloud
unless you turn that off. Sending, deleting and paying wait on a 3-second countdown you can
stop with **×** or, outside a Live session, Esc.
New on `main`.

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
pipeline, the assistant and its computer-use agent. Speech and language models sit behind protocols, so
adding an engine doesn't touch the app. [docs/development.md](docs/development.md#where-things-live)
has the map.

## Privacy

Dictation and single Assistant requests are transcribed on your Mac. The mic is on only
while you hold a key or have explicitly started a recording or Live session.
Morse never saves your voice
([details](docs/guide.md#privacy)). History
(up to 500 entries from the last 7 days) stays on the Mac, and you can turn it off or clear
it. What you say never goes into logs.

Morse goes online for these, and nothing else:

- Downloading models, each pinned to a fixed version on Hugging Face and checked against
  hashes built into the app.
- Optional **Live Mode** in Assistant settings streams your microphone and main display to
  OpenAI or Google during a session. Computer requests use the regular Assistant and the
  Live provider receives the result. Press the Assistant shortcut to start. Sharing continues
  after release. Press again or choose **End Live** to stop. Esc stays with the app in front.
- A daily update check.
- Provider sign-in and fetching the models available to your account.
- Features you turn on, sent only to the provider you picked: cleanup (the text) and, while
  a Do it request runs, what you asked, a picture of the screen, the app's controls and the
  steps so far, to the model you chose for it.

The full list, with what each call sends, is in [the guide](docs/guide.md#privacy), and
`scripts/network-guard.sh` (part of `just check`) fails a change that adds a network call
without changing that list. What Morse defends against is
in [the threat model](docs/security/threat-model.md).

## Develop

You need Xcode 27.1 or later, plus:

```bash
brew install xcodegen just
xcodebuild -downloadComponent MetalToolchain
```

Then, from a clone:

```bash
just run     # build a signed Debug app and launch it
just test    # unit tests, a few seconds, no permissions needed
just check   # everything GitHub checks on a pull request
```

The project signs with Savi's Apple Development team by default. To run your own build, set
`DEVELOPMENT_TEAM` in `project.yml` to yours; without an identity, `just check --unsigned`
does a compile-only build. For daily use, `just install` puts a Release build in
/Applications as "Morse Dev", a separate app from the downloaded Morse: Debug transcribes 2 to
4 times slower.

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
- [Gemma 4 E2B](https://huggingface.co/google/gemma-4-E2B-it) (Apache-2.0), in
  [mlx-community's 4-bit build](https://huggingface.co/mlx-community/gemma-4-e2b-it-4bit), run locally
  through [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm) for optional cleanup.
- [EmbeddingGemma 2](https://huggingface.co/google/embeddinggemma-2) (Apache-2.0), in
  [Minor Inventions’ 8-bit build](https://huggingface.co/minor-inventions/embeddinggemma-2-mlx-8bit)
  based on [MLX Community’s conversion](https://huggingface.co/mlx-community/embeddinggemma-2-8bit),
  for local app, document, image, video and audio search.
- [Cohere Transcribe Nano](https://huggingface.co/mlx-community/cohere-transcribe-2.0-nano-8bit)
  (Apache-2.0), run through [MLX Swift](https://github.com/ml-explore/mlx-swift) and
  [mlx-audio-swift](https://github.com/Neywa-Labs/mlx-audio-swift) (MIT).
- The voice [Kokoro](https://huggingface.co/FluidInference/kokoro-82m-coreml) (Apache-2.0).
- [WebRTC](https://github.com/stasel/WebRTC) for Live voice and screen sharing.
- [Cua Driver](https://cua.ai/docs/cua-driver) for Do it, shipped with its licence.
- [Sparkle](https://github.com/sparkle-project/Sparkle) for updates,
  and [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) for the key picker.

<details>
<summary>Provider icon sources</summary>

- [OpenAI API](https://platform.openai.com/favicon-platform.png)
- [Anthropic](https://anthropic.com/images/icons/favicon-32x32.png)
- [Gemini](https://www.gstatic.com/lamda/images/gemini_sparkle_4g_512_lt_f94943af3be039176192d.png)
- [Ollama](https://ollama.com/public/icon-64x64.png)
- [OpenRouter](https://openrouter.ai/favicon/glyph.png)
- [LM Studio](https://lmstudio.ai/assets/marketing/logo-192x192.png)
- [Groq](https://groq.com/apple-touch-icon.png)
- [ChatGPT](https://chatgpt.com/cdn/assets/startup-v2/optimized/assets/favicon-48x48.7d42b2e65f.png)

</details>
